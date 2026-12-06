import { OverviewWeekendLayout } from './OverviewWeekendLayout';
import { regionalRoundWinner } from '../domain/RoundWinner';
import { calendarRoundStatus } from '../domain/CalendarRoundStatus';
import { OverviewRoundLink } from './OverviewRoundLink';
import { Typography } from '../common/Typography';
import { juniorSessionId } from '../domain/ProvisionalPoints';
import { DetailSheetBody } from './DetailSheetBody';
import { circuitVenueName, publishedVenue } from '../data/CircuitVenueNames';
import { RoundSelector } from './RoundSelector';
import { detailSheet } from '../common/DetailSheet';
import { common } from '@kit.AbilityKit';
import { ArchiveSeries, ArchiveRound, RacingArchive } from '../data/RacingArchive';
import { JuniorCalendar } from '../data/JuniorCalendar';
import { JuniorRound } from '../domain/JuniorModels';
import { SessionTime } from '../domain/SessionTime';
import { SeriesMeeting, SeriesEvent, SeriesSession } from '../domain/SeriesMeeting';
import { loadSeriesMeeting } from '../data/SeriesMeetingClient';
import { palette } from '../common/Theme';
import { RaceHero } from './RaceHero';
import { WeekendPanel } from './WeekendPanel';
import { SnapshotStatus, SeasonProgress } from './SnapshotStatus';
import { WeekendCalendarSource } from '../domain/WeekendCalendar';
import { RaceSession, RaceWeekend } from '../domain/F1Models';
import { roundName } from '../data/RoundNames';
import { homeCover } from '../data/HomeCoverArtwork';

export interface HomeRoundTarget { series: ArchiveSeries; season: string; key: string; resultsOnly?: boolean; }

export interface HomeCalendarItem { series: ArchiveSeries; season: string; key: string; track: string; name: string; venue: string; date: string; startAtUtc: string; round: number; done: boolean; next: boolean; winner: string; }

interface HomeWeekend {
  key: string;
  title: string;
  venue: string;
  start: string;
  end: string;
  season: string;
  round: number;
  track: string;
  times?: SessionTime[];
  events?: SeriesEvent[];
  source: string;
  completed: boolean;
}

@Component
export struct SeriesHomeWeekend {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('load') series: ArchiveSeries = 'F2';
  @Prop now: number = Date.now();
  @Prop wide: boolean = false;
  @Prop dark: boolean = true;
  @Prop @Watch('load') timeZone: string = '';
  @Link @Watch('sheetChanged') opened: boolean;
  @BuilderParam roundContent: (target: HomeRoundTarget) => void;
  @State private detailRound?: HomeWeekend = undefined;
  private sheetChanged(): void { if (!this.opened) { this.detailRound = undefined; } }
  private showRound(round: HomeWeekend): void { this.detailRound = round; this.opened = true; }
  private recent(): HomeWeekend | undefined {
    return this.candidates.slice().reverse().find((round: HomeWeekend): boolean => round.completed);
  }
  onShare: (source: WeekendCalendarSource) => void = () => {};
  @Link @Watch('openRequested') calendarRequest: string;
  onCalendar: (items: HomeCalendarItem[]) => void = () => {};
  private openRequested(): void {
    const item = this.candidates.find((r: HomeWeekend): boolean => r.key === this.calendarRequest);
    if (item) { this.showRound(item); this.calendarRequest = ''; }
  }
  onReady: (ready: boolean) => void = () => {};
  @Prop @Watch('load') refreshVersion: number = 0;
  @Prop @Watch('load') foreground: number = 0;
  onLoaded: (version: number, status: string) => void = () => {};
  @State private browsedKey: string = '';
  @State private candidates: HomeWeekend[] = [];
  private revision: number = 0;
  aboutToAppear(): void { this.load(); }
  aboutToDisappear(): void { this.revision++; }
  private next(): HomeWeekend | undefined {
    const today = new Date(this.now).toISOString().slice(0, 10);
    return this.candidates.find((r: HomeWeekend): boolean => !r.completed && r.end >= today);
  }
  private juniorStatus(round: HomeWeekend, events: SeriesEvent[]): string {
    const planned = (round.times || []).filter((session: SessionTime): boolean => !session.cancelled && /race/.test(session.id));
    if (!planned.length) { return 'scheduled'; }
    const weekend = events.filter((event: SeriesEvent): boolean => {
      const date = event.weekendStartDate || event.date;
      return event.round === round.round && (!date || (round.start <= date && date <= round.end));
    });
    const states = planned.map((session: SessionTime): string => {
      const matches = weekend.filter((event: SeriesEvent): boolean =>
        event.sessions.some((item: SeriesSession): boolean => juniorSessionId(item.id) === juniorSessionId(session.id)));
      // Bundled and corrected feeds can retain different IDs for the same session.
      const terminal = matches.filter((e: SeriesEvent): boolean => e.status === 'completed' || e.status === 'cancelled');
      if (!terminal.length || terminal.some((e: SeriesEvent): boolean => e.status !== terminal[0].status)) { return 'scheduled'; }
      return terminal[0].status;
    });
    if (states.every((status: string): boolean => status === 'cancelled')) { return 'cancelled'; }
    return states.every((status: string): boolean => status === 'completed' || status === 'cancelled') ? 'completed' : 'scheduled';
  }
  private load(): void {
    const revision = ++this.revision;

    const year = new Date(this.now).getFullYear();
    const series = this.series;
    const base: HomeWeekend[] = RacingArchive.upcoming(series).map((r: ArchiveRound): HomeWeekend => ({
      completed: false, key: series + ':' + r.dates + ':' + r.round, title: r.name, venue: '', start: r.dates.slice(0,10), end: r.dates.slice(-10),
      season: series === 'FE' ? (Number(r.dates.slice(0,4))-1) + '-' + r.dates.slice(0,4) : r.dates.slice(0,4), round: r.round, track: series + ':' + r.dates.slice(0,4) + ':round:' + r.round,
      source: r.source, times: r.sessions || []
    }));
    const stored: Map<string, HomeWeekend[]> = new Map();
    const juniorRounds: Map<string, HomeWeekend[]> = new Map();
    const decided: Map<string, SeriesEvent[]> = new Map();
    const publish = (): void => {
      if (revision !== this.revision) { return; }
      const weekends: HomeWeekend[] = [];
      stored.forEach((entries: HomeWeekend[]) => { weekends.push(...entries); });
      base.forEach((r: HomeWeekend) => {
        const events = decided.get(r.season.slice(-4)) || [];
        if (events.some((e: SeriesEvent): boolean => (r.round > 0 && e.round === r.round) ||
          (e.status === 'cancelled' && (e.weekendStartDate || e.date) <= r.end && (e.weekendEndDate || e.date) >= r.start))) { return; }
        if (!weekends.some((w: HomeWeekend): boolean => w.start <= r.end && w.end >= r.start)) { weekends.push(r); }
      });
      this.candidates = weekends.sort((a: HomeWeekend,b: HomeWeekend): number => a.start.localeCompare(b.start) || a.round-b.round);
      const next = this.next();
      this.onCalendar(this.seasonRounds().map((r: HomeWeekend): HomeCalendarItem => ({ series: series, season: r.season, key: r.key, track: r.track,
        name: r.title, venue: r.venue, round: r.round, date: r.start === r.end ? r.start : r.start + ' – ' + r.end,
        startAtUtc: this.race(r).startAtUtc, done: r.completed, next: next?.key === r.key,
        winner: regionalRoundWinner(series, r.events || []) })));
      this.onReady(this.candidates.length > 0);
    };
    if (series === 'F2' || series === 'F3') {
      [year, year + 1].forEach((y: number) => {
        const cal = JuniorCalendar.getSeason(series, y);
        if (!cal) { return; }
        const rounds = cal.rounds.filter((r: JuniorRound): boolean => r.status !== 'cancelled')
          .map((r: JuniorRound): HomeWeekend => ({ completed: false, key: r.id, title: r.name, venue: r.circuit, start: r.startDate,
            end: r.endDate, season: y.toString(), round: r.round, track: series + ':' + y + ':round:' + r.round,
            source: r.sourceUrl, times: r.sessions }));
        juniorRounds.set(y.toString(), rounds);
        stored.set(y.toString(), rounds);
      });
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const version = this.refreshVersion;
    const years = [year, year + 1];
    const jobs = years.map((y: number): Promise<string> => {
      const season = series === 'FE' ? (y-1) + '-' + y : y.toString();
      return loadSeriesMeeting(context, series, season, (): boolean => this.revision === revision, (m: SeriesMeeting) => {
        decided.set(y.toString(), m.events);
        const timetable = juniorRounds.get(season);
        if (timetable) {
          const rounds = timetable.filter((round: HomeWeekend): boolean => {
            round.events = m.events.filter((e: SeriesEvent): boolean => {
              const date = e.weekendStartDate || e.date;
              return e.round === round.round && (!date || (round.start <= date && date <= round.end));
            });
            const status = this.juniorStatus(round, m.events);
            round.completed = status === 'completed';
            return status !== 'cancelled';
          });
          stored.set(season, rounds);
        } else {
          const events = m.events.filter((e: SeriesEvent): boolean =>
            e.status !== 'cancelled' && !!(e.weekendStartDate || e.date || e.weekendEndDate));
          stored.set(season, events.map((e: SeriesEvent): HomeWeekend => ({
            events: [e], completed: e.status === 'completed', key: e.id, title: e.name, venue: e.circuit,
            start: e.weekendStartDate || e.date || e.weekendEndDate || '', end: e.weekendEndDate || e.date || e.weekendStartDate || '',
            source: e.source || m.calendarSource || m.article || m.source, season: season, round: e.round, track: e.id
          })));
        }
        publish();
      }).catch((): string => '同步失败，显示本地数据');
    });
    Promise.all(jobs).then((reports: string[]): void => {
      if (this.revision !== revision) { return; }
      const season = this.progressSeason() || year.toString();
      this.onLoaded(version, reports[Math.max(0, years.indexOf(Number(season.slice(-4))))]);
    });
    publish();
  }
  private selected(): HomeWeekend | undefined {
    return this.candidates.find((r: HomeWeekend): boolean => r.key === this.browsedKey) ||
      this.next() || this.candidates[this.candidates.length-1];
  }
  private selectedIndex(): number {
    const selected = this.selected();
    return selected ? Math.max(0, this.candidates.findIndex((r: HomeWeekend): boolean => r.key === selected.key)) : 0;
  }
  private focusLabel(round: HomeWeekend): string {
    return calendarRoundStatus('', round.completed, round.end, this.race(round).startAtUtc, this.now);
  }
  private race(r: HomeWeekend): RaceWeekend {
    const sessions = new Map<string,RaceSession>();
    for (const time of r.times || []) {
      sessions.set(juniorSessionId(time.id), { id: juniorSessionId(time.id), type: time.id, label: time.label, startAtUtc: time.startAtUtc, endAtUtc: time.endAtUtc, cancelled: time.cancelled });
    }
    for (const e of r.events || []) {
      for (const item of e.sessions || []) {
        const id = juniorSessionId(item.id);
        const prev = sessions.get(id);
        sessions.set(id, { id: id, type: id, label: prev?.label || item.label || id,
          startAtUtc: item.startAtUtc || prev?.startAtUtc || '', endAtUtc: item.endAtUtc || prev?.endAtUtc,
          cancelled: item.status === 'cancelled' || prev?.cancelled });
      }
      for (const time of e.raceSchedule || []) {
        const id = juniorSessionId(time.id);
        const prev = sessions.get(id);
        sessions.set(id, { id: id, type: id, label: prev?.label || time.alias || id, startAtUtc: time.startAtUtc || prev?.startAtUtc || '',
          endAtUtc: time.endAtUtc || prev?.endAtUtc, cancelled: prev?.cancelled });
      }
    }
    const times = Array.from(sessions.values());
    return { id: r.key, name: r.title, circuit: r.venue, country: '', season: Number(r.season.slice(-4)),
      round: this.series === 'IndyCar' ? this.candidates.filter((w: HomeWeekend): boolean => w.season === r.season).findIndex((w: HomeWeekend): boolean => w.key === r.key)+1 : r.round,
      date: r.end, startAtUtc: times.find((s: RaceSession): boolean => !s.cancelled && !!s.startAtUtc && /^(feature-race|race)(?:-[123])?$/.test(s.id))?.startAtUtc || '', sessions: times };
  }
  private progressSeason(): string {
    const today = new Date(this.now).toISOString().slice(0, 10);
    return this.candidates.slice().reverse().find((r: HomeWeekend): boolean => r.start <= today)?.season || this.next()?.season || '';
  }

  private seasonRounds(): HomeWeekend[] {
    const season = this.progressSeason();
    return this.candidates.filter((r: HomeWeekend): boolean => r.season === season);
  }

  private share(r: HomeWeekend): void {
    this.onShare({ series: this.series, season: Number(r.season.slice(-4)), seasonLabel: r.season, round: r.round, weekendId: r.key,
      name: roundName(r.title, r.track), circuit: r.venue, dates: r.start === r.end ? r.start : r.start + ' – ' + r.end,
      startDate: r.start, endDate: r.end, historical: r.completed, demo: false, provenance: r.source, sessions: this.race(r).sessions, notes: [] });
  }

  private completedRounds(): number {
    return this.seasonRounds().filter((r: HomeWeekend): boolean => r.completed).length;
  }

  @Builder
  private card(r: HomeWeekend) {
    RaceHero({ race: this.race(r), dark: this.dark, series: this.series, seasonLabel: r.season, now: this.now,
      placeTitle: homeCover(r.track)[0] || r.title, track: homeCover(r.track)[1] || '',
      caption: (this.series === 'IndyCar' ? '' : publishedVenue(r.track) || circuitVenueName(homeCover(r.track)[1] || '')) || r.venue || roundName(r.title, r.track), timeZone: this.timeZone, completed: r.completed,
      dates: this.race(r).startAtUtc ? '' : r.start === r.end ? r.start : r.start + ' – ' + r.end.slice(5),
      focusLabel: this.focusLabel(r),
      onOpen: () => { this.showRound(r); } })
  }
  @Builder
  private weekend() {
    DetailSheetBody() {
      if (this.detailRound || this.selected()) {
        this.roundContent({ series: this.series, season: (this.detailRound || this.selected()!).season,
          key: (this.detailRound || this.selected()!).key })
      }
    }
  }
  @LocalBuilder
  private overviewCover() {
    if (this.series === 'IndyCar') {
      Swiper() {
        ForEach(this.candidates, (r: HomeWeekend) => { this.card(r) },
          (r: HomeWeekend): string => r.key + ':' + r.start + ':' + r.end + ':' + r.completed)
      }.width('100%').indicator(false).loop(false).index(this.selectedIndex())
        .onChange((index: number) => { this.browsedKey = this.candidates[index]?.key || ''; })
    } else {
    ForEach([this.selected()!], (r: HomeWeekend) => { this.card(r) },
      (r: HomeWeekend): string => JSON.stringify([r.key, r.start, r.end, this.race(r).startAtUtc, this.focusLabel(r)]))

    }
    RoundSelector({ index: this.selectedIndex(), count: this.candidates.length, dark: this.dark,
      onMove: (index: number) => { this.browsedKey = this.candidates[index].key; } })
    if (this.recent() && this.recent()!.key !== this.selected()!.key) {
      OverviewRoundLink({ label: '最近完赛', title: roundName(this.recent()!.title, this.recent()!.track),
        results: true, dark: this.dark, onOpen: () => this.showRound(this.recent()!) })
    }
  }

  @LocalBuilder
  private overviewPanel() {
    ForEach([this.selected()!], (r: HomeWeekend) => {
      WeekendPanel({ race: this.race(r), dark: this.dark, timeZone: this.timeZone, now: this.now, pendingDate: r.completed ? '' : r.start, onShare: () => this.share(r) })
    }, (r: HomeWeekend): string => r.key + JSON.stringify(this.race(r).sessions))
  }

  build() {
    Column({ space: 8 }) {
      if (this.selected()) {
        OverviewWeekendLayout({ wide: this.wide, coverContent: this.overviewCover, panelContent: this.overviewPanel })
        SnapshotStatus({ caption: this.series + ' · ' + this.progressSeason(), dark: this.dark })
        SeasonProgress({ done: this.completedRounds(), total: this.seasonRounds().length, dark: this.dark })
      } else {
        Text(this.series + ' 暂无已公布的下一站').fontColor(palette(this.dark).secondary)
      }
    }.width('100%').bindSheet($$this.opened, this.weekend, detailSheet(this.dark, this.series + ' · 比赛周末'))
  }
}
