import { rememberMeetingSources } from './ViewedSources';
import { util } from '@kit.ArkTS';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { GridWalkHttp, responseHeader } from './GridWalkHttp';
import { common } from '@kit.AbilityKit';
import { feSeasonNumber, officialJuniorFinal, parseSeriesMeeting, sameJuniorResult, ArchivedRaceDate, SeriesEvent, SeriesMeeting } from '../domain/SeriesMeeting';
import { MeetingRecord, SeriesMeetingCache } from './SeriesMeetingCache';
import { ResultUpdates, retainResults } from './ResultUpdates';
import { EvidenceSeason, restoreManufacturerEvidence } from '../domain/CachedManufacturerEvidence';
import { juniorRaceTiming } from '../domain/JuniorRaceTiming';
import { juniorEventRevision, newerJuniorFia } from '../domain/JuniorFiaRevision';

interface ClockEntry { date: string; sessions: ArchivedRaceDate[]; }
let seed: Record<string,ClockEntry> | undefined;
const DOMAIN: number = 0xF1A3;
const TAG: string = 'GridWalkSeries';

export function seriesCode(series: string): string {
  if (series === 'F2' || series === 'F3') { return series.toLowerCase(); }
  if (series === 'FE') { return 'fe'; }
  if (series === 'WEC') { return 'wec'; }
  if (series === 'IndyCar') { return 'indycar'; }
  return '';
}

export function meetingKey(series: string, season: string): string {
  const code = seriesCode(series);
  if (code.length === 0 || !/^\d{4}(-\d{4})?$/.test(season)) {
    throw new Error('系列或年份无效');
  }
  return code + '/' + (code === 'fe' ? `season-${feSeasonNumber(season)}` : season);
}

interface MeetingReply extends MeetingRecord {
  stale: boolean | undefined;
}

function secondsHeader(header: Object | undefined, name: string): number | undefined {
  const raw = responseHeader(header, name);
  const value = Number(raw);
  return /^\d+$/.test(raw) && Number.isSafeInteger(value) ? value : undefined;
}

async function requestMeeting(key: string): Promise<MeetingReply> {
  const response = await GridWalkHttp.season('/series/' + key);
  if (response.responseCode !== 200 || typeof response.result !== 'string') {
    throw new Error('赛历服务暂不可用');
  }
  const fetched = secondsHeader(response.header, 'x-gridwalk-fetched-at') || 0;
  const marker = responseHeader(response.header, 'x-gridwalk-cache');
  let stale: boolean | undefined = undefined;
  if (marker === 'fresh' || marker === 'stale') {
    stale = marker === 'stale';
  } else {
    const ttl = secondsHeader(response.header, 'x-gridwalk-ttl');
    const age = secondsHeader(response.header, 'x-gridwalk-age');
    if (ttl !== undefined && (age !== undefined || fetched > 0)) {
      stale = (age === undefined ? Date.now() / 1000 - fetched : age) >= ttl;
    }
  }
  return { body: response.result, fetched: fetched, stale: stale };
}

export async function loadSeriesMeeting(context: common.Context, series: string, season: string,
  current: () => boolean, render: (meeting: SeriesMeeting) => void, network: boolean = true, visit: boolean = false,
  includeWecEntries: boolean = false): Promise<string> {
  if (!seed) {
    try {
      const raw = await context.resourceManager.getRawFileContent('session-clock-seed.json');
      seed = JSON.parse(new util.TextDecoder().decodeToString(raw)) as Record<string,ClockEntry>;
    } catch { /* Older resource sets may have no timetable supplement. */ }
  }
  const juniorArchive = new Map<string,SeriesEvent>();
  const display = (meeting: SeriesMeeting, reviewed: string[] = []): void => {
    if (reviewed.length) {
      meeting.reviewedKeys = reviewed;
      meeting.withdrawnSessions = Array.from(juniorArchive.values()).filter((e: SeriesEvent): boolean =>
        reviewed.includes(e.id) && !meeting.events.some(item => item.id === e.id || sameJuniorResult(item, e)));
    }
    for (const event of meeting.events) {
      if (reviewed.includes(event.id)) { event.reviewed = true; continue; }
      const archived = juniorArchive.get(event.id) || (juniorArchive.size ?
        Array.from(juniorArchive.values()).find((candidate: SeriesEvent): boolean => sameJuniorResult(candidate, event)) : undefined);
      if (archived && archived !== event && (!event.date || !archived.date || archived.date === event.date) && event.status === 'completed' &&
        archived.classificationStatus !== 'provisional' && event.classificationStatus !== 'provisional') {
        const before = archived.fiaDocument ? juniorEventRevision(archived) : undefined;
        const active = event.fiaDocument ? juniorEventRevision(event) : undefined;
        if (before ? !active || newerJuniorFia(before, active) :
          !active && officialJuniorFinal(archived.classificationStatus, archived.source) && !officialJuniorFinal(event.classificationStatus, event.source)) {
          event.classification = archived.classification;
          event.classificationStatus = archived.classificationStatus;
          event.source = archived.source;
          event.fiaDocument = archived.fiaDocument; event.fiaPublishedAt = archived.fiaPublishedAt;
        } else if (!active && !before) {
          event.classification = juniorRaceTiming(event.classification, archived.classification);
        }
        if (!event.date && archived.date) { event.date = archived.date; }
      }
      const record = seed?.[event.id];
      if (!record || record.date !== event.date || event.status === 'cancelled') { continue; }
      const dates = event.raceSchedule || [];
      for (const time of record.sessions) {
        const known = dates.find(r => r.id === time.id);
        const session = event.sessions.find(s => s.id === time.id);
        if (session?.status === 'cancelled' || session?.startAtUtc) { continue; }
        if (!known) { dates.push(time); }
        else if (!known.startAtUtc && known.date === time.date) { known.startAtUtc = time.startAtUtc; known.timeSource = time.timeSource; }
      }
      event.raceSchedule = dates;
    }
    rememberMeetingSources(series, season, meeting);
    render(meeting);
  };
  const key = meetingKey(series, season);
  const fe = series === 'FE' ? feSeasonNumber(season) : undefined;
  const decode = (body: string, reviewed: string[] = []): SeriesMeeting | undefined => {
    const parsed = parseSeriesMeeting(body, fe, includeWecEntries, reviewed);
    return parsed?.series === series.toLowerCase() && parsed.season === Number(season.slice(-4)) ? parsed : undefined;
  };
  let savedAt = 0;
  let savedCalendar = false;
  let savedBody: string | undefined = undefined;
  try {
    const saved = await SeriesMeetingCache.read(context, key) || await SeriesMeetingCache.read(context, key + '/calendar');
    if (saved && current()) {
      const parsed = decode(saved.body);
      if (parsed) {
        display(parsed);
        savedBody = saved.body;
        savedAt = saved.fetched;
        savedCalendar = parsed.coverage === 'published-calendar';
      }
    }
  } catch (error) { hilog.warn(DOMAIN, TAG, 'local season cache read failed'); }
  if (!current()) { return ''; }
  let bundled = false;
  {
    try {
      const bytes = await context.resourceManager.getRawFileContent('offline/series-' + series.toLowerCase() + '-' + season + '.json');
      if (!current()) { return ''; }
      const body = new util.TextDecoder().decodeToString(bytes);
      const archived = decode(body);
      if (archived?.events.length) {
        if (series === 'F2' || series === 'F3') {
          for (const event of archived.events) { juniorArchive.set(event.id, event); }
        }
        const previous = savedBody ? decode(savedBody) : undefined;
        const valid = (value: string, withdrawn: string[] = [], reviewed: string[] = []): boolean => {
          const meeting = decode(value, reviewed);
          return !!meeting && (!previous || previous.events.every((event: SeriesEvent): boolean => withdrawn.includes(event.id) || !event.classification.length ||
            meeting.events.some((item: SeriesEvent): boolean => (item.id === event.id ||
              ((series === 'F2' || series === 'F3') && sameJuniorResult(item, event))) && (item.status === 'cancelled' ||
              reviewed.includes(item.id) || officialJuniorFinal(item.classificationStatus, item.source) ||
              item.classification.length >= event.classification.length || (event.classificationStatus === 'provisional' &&
              item.classification.length > 0 && item.classificationStatus !== 'provisional')))));
        };
        bundled = true;
        if (!previous || savedCalendar) { display(archived); }
        else if (savedBody) {
          const indexed = new Map<string,SeriesEvent>();
          const seedData = JSON.parse(body) as SeriesMeeting;
          for (const event of seedData.events) { indexed.set(event.id,event); }
          const local = JSON.parse(savedBody) as SeriesMeeting;
          let filled = false;
          for (const event of local.events) {
            const origin = indexed.get(event.id);
            if (!origin || event.date !== origin.date || event.status === 'cancelled' || !origin.raceSchedule?.length) { continue; }
            const dates = event.raceSchedule || [];
            for (const time of origin.raceSchedule) {
              if (!time.startAtUtc) { continue; }
              const row = dates.find(t => t.id === time.id);
              if (!row) { dates.push(time); filled = true; }
              else if (!row.startAtUtc && (!row.date || row.date === time.date)) {
                row.startAtUtc = time.startAtUtc; row.timeSource = time.timeSource; filled = true;
              }
            }
            event.raceSchedule = dates;
          }
          if (filled || juniorArchive.size > 0) {
            const enriched = decode(JSON.stringify(local));
            if (enriched) { display(enriched); }
          }
        }
        let shownBody = (!previous || savedCalendar) ? body : savedBody;
        if (previous && !savedCalendar && savedBody && ['FE', 'WEC', 'IndyCar'].includes(series)) {
          const local = JSON.parse(savedBody) as EvidenceSeason;
          if (restoreManufacturerEvidence(JSON.parse(body) as EvidenceSeason, local)) {
            const restored = JSON.stringify(local);
            const meeting = decode(restored);
            if (meeting) { display(meeting); shownBody = restored; }
          }
        }
        const status = await ResultUpdates.load(context, 'series/' + series.toLowerCase() + '/' + season, body, network,
          (value: string, reviewed: string[] = []): void => {
            const updated = decode(value, reviewed);
            if (current() && updated && (reviewed.length > 0 || (value !== body && value !== shownBody))) {
              display(updated, reviewed); shownBody = value;
            }
          }, valid, visit);
        return network ? status || '' : '';
      }
    } catch (error) {
      if (bundled) { return network ? '同步失败，显示本地数据' : ''; }
      // Newly announced years without an installed baseline use the full season feed.
    }
  }
  if (!current()) { return ''; }
  // Unbundled seasons use the same event store. A legacy full response can seed it offline.
  let foundSeason = false;
  try {
    const status = await ResultUpdates.load(context,'series/' + series.toLowerCase() + '/' + season,
      savedBody || '{}',network,(value: string, reviewed: string[] = []): void => {
        const meeting = decode(value, reviewed);
        if (meeting && current()) { foundSeason = true; display(meeting, reviewed); }
      },(value: string): boolean => !!decode(value),visit);
    if (foundSeason && (!savedBody || !savedCalendar)) { return status; }
  } catch { /* The full endpoint can still provide the first calendar. */ }
  if (!network || !PrivacyAccess.networkAllowed()) {
    return bundled ? '' : savedAt ? '未联网，显示上次保存的数据' : '未同意隐私声明，未联网';
  }
  // A published calendar may be replaced by a full results table. Keep checking it.
  if (visit && savedBody && !savedCalendar && savedAt > 0) {
    const age = Date.now() / 1000 - savedAt;
    if (age >= 0 && age < 60) { return ''; }
  }
  try {
    const response = await requestMeeting(key);
    if (!current()) { return ''; }
    if (savedBody && response.body !== savedBody) {
      const prior = JSON.parse(savedBody) as SeriesMeeting;
      const next = JSON.parse(response.body) as SeriesMeeting;
      if (prior.series === next.series && prior.season === next.season && Array.isArray(next.events) && Array.isArray(prior.events)) {
        const old = new Map<string,SeriesEvent>();
        prior.events.forEach(e => old.set(e.id,e));
        next.events = next.events.map(e => retainResults('series/' + series.toLowerCase() + '/' + season, e.id, old.get(e.id), e) as SeriesEvent);
        response.body = JSON.stringify(next);
      }
    }
    let calendar = savedCalendar;
    if (response.body !== savedBody) {
      const parsed = decode(response.body);
      if (!parsed) { throw new Error('赛季数据不匹配'); }
      calendar = parsed.coverage === 'published-calendar';
      if (bundled && calendar) { return ''; }
      if (savedAt && ((!savedCalendar && calendar) || (savedCalendar === calendar && response.fetched < savedAt))) {
        return '当前显示上次保存的较新数据';
      }
      display(parsed);
    }
    if (response.body !== savedBody) {
      try { await SeriesMeetingCache.save(context, calendar ? key + '/calendar' : key, response); } catch (error) {
        hilog.warn(DOMAIN, TAG, 'local season cache write failed');
      }
    }
    if (response.fetched < savedAt && response.body === savedBody) { return '当前显示上次保存的较新数据'; }
    if (response.stale === undefined) { return calendar ? '' : '服务未提供数据时效'; }
    return response.stale ? '数据可能不是最新' : '';
  } catch (error) {
    return bundled ? '' : savedAt ? '更新失败，显示上次保存的数据' : '这个赛季的数据暂时无法读取';
  }
}
