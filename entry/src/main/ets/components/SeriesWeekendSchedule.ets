import { WeekendItinerary } from './WeekendItinerary';
import { DisplayTime } from '../common/DisplayTime';
import { palette } from '../common/Theme';
import { WeekendRows, WeekendResults, WeekendTable } from './WeekendResults';
import { WeekendSlot, sessionTitle } from '../domain/WeekendSessions';
import { SeriesEvent, SeriesSession, meetingSlots } from '../domain/SeriesMeeting';
import { calendarRoundStatus } from '../domain/CalendarRoundStatus';
import { juniorEventRevision } from '../domain/JuniorFiaRevision';

export function regionalWeekendSlots(event: SeriesEvent, timeZone: string, now: number = Date.now()): WeekendSlot[] {
  return meetingSlots(event).map((published): WeekendSlot => {
    const slot: WeekendSlot = {key:published.id,label:published.label,calendarDate:published.date,cancelled:published.status === 'cancelled',
      statusText:calendarRoundStatus(published.status, false, published.date || '', published.startAtUtc || '', now),detail:''};
    const start = published.startAtUtc;
    const date = published.date;
    if (start) {
      slot.startAtUtc = start;
      const timing = DisplayTime.format(start, timeZone).split(' ');
      slot.dateNumber = timing[0].split('/')[1];
      slot.weekday = DisplayTime.weekday(start, timeZone);
      slot.detail = timing[1] || slot.detail;
    } else if (date && /^\d{4}-\d{2}-\d{2}$/.test(date)) {
      slot.dateNumber = date.slice(-2);
      slot.weekday = DisplayTime.weekday(date + 'T12:00:00Z', 'UTC');
      slot.detail = published?.localTime ? published.localTime + ' · 赛道当地时间' : date;
    }
    return slot;
  });
}

export function regionalWeekendTables(event: SeriesEvent): WeekendTable[] {
  const race = event.sessions.find((s: SeriesSession): boolean => /race|sprint|feature/i.test(s.id));
  const qualifying = event.qualifyingClassification || [];
  const datedFolder = event.qualifyingSource?.match(/^https:\/\/d112sbqg9gqc2x\.cloudfront\.net\/formula-e\/files\/results\/.*\/(\d{4})(\d{2})(\d{2})\d{4}_[^/]+\/[^/]+$/i);
  const qualifyingDate = datedFolder ? datedFolder[1] + '-' + datedFolder[2] + '-' + datedFolder[3] : undefined;
  const firstGroup = qualifying.find(row => !!row.group)?.group;
  const combined = event.id.startsWith('fe:') && (/\/90_[^/]*Classification[^/]*\.csv$/i.test(event.qualifyingSource || '') || qualifying.some(row =>
    !!row.groupTime || !!row.superPole || !!row.quarter || !!row.semi || !!row.final ||
    (!!row.group && row.group !== firstGroup)));
  return [{ key: race?.id || 'race', label: sessionTitle(race?.label || '正赛'), rows: event.classification, provisional: event.classificationStatus === 'provisional', reviewed: event.reviewed,
    fiaRevision: event.fiaDocument ? juniorEventRevision(event) : undefined },
    { key: 'qualifying', label: combined ? '排位总成绩' : '排位赛', calendarDate: qualifyingDate, qualifying: true, rows: qualifying, reviewed: event.reviewed }];
}

@Component
export struct SeriesWeekendSchedule {
  @Prop event: SeriesEvent;
  @Prop series: string;
  @Prop season: string;
  @Prop dark: boolean = true;
  @Prop now: number = Date.now();
  onRefreshSeason: () => void = () => {};
  @Prop timeZone: string = '';

  @LocalBuilder
  private itinerary(rows: WeekendRows) {
    WeekendItinerary({ slots: rows.slots, dark: this.dark, zone: rows.slots.some((slot: WeekendSlot): boolean => !!slot.startAtUtc) ? DisplayTime.zoneLabel(this.timeZone) : '', accent: palette(this.dark).accent,
      onSelect: rows.select, onRemind: rows.remind })
  }

  build() {
    WeekendResults({ now: this.now, onRefreshSeason: this.onRefreshSeason, itinerary: this.itinerary, series: this.series, season: this.season, eventKey: this.event.id,
      dark: this.dark, schedule: regionalWeekendSlots(this.event, this.timeZone, this.now), tables: regionalWeekendTables(this.event) })
  }
}
