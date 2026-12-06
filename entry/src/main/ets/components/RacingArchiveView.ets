import { CalendarRoundCard } from './CalendarRoundCard';
import { calendarRoundStatus } from '../domain/CalendarRoundStatus';
import { WeekendItinerary } from './WeekendItinerary';
import { WeekendSlot } from '../domain/WeekendSessions';
import { F1Names } from '../common/F1Names';
import { detailSheet } from '../common/DetailSheet';
import { DetailSheetBody } from './DetailSheetBody';
import { roundName } from '../data/RoundNames';
import { EventTrackModel } from './EventTrackModel';
import { RaceSession } from '../domain/F1Models';
import { RaceInsights } from '../domain/RaceInsights';
import { DisplayTime } from '../common/DisplayTime';
import { palette, raceTime } from '../common/Theme';
import { ArchiveRound, RacingArchive } from '../data/RacingArchive';

@Component
export struct RacingRoundList {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop wide: boolean = false;
  @Prop rounds: ArchiveRound[] = [];
  @Prop identity: string = '';
  @State weekendOpen: boolean = false;
  @State selectedKey: string = '';
  @Prop dark: boolean = true;
  @Prop timeZone: string = '';
  onSource: (source: string) => void = () => {};

  private futureCircuit(item: ArchiveRound): string {
    const race = RacingArchive.publishedF1Weekends().find(r => r.date === item.dates.slice(-10));
    return race ? F1Names.circuit(race.circuitId, race.circuit) : '';
  }
  private sprint(item: ArchiveRound): boolean {
    if (!this.identity.startsWith('F1:')) { return false; }
    if (item.sessions?.some((s: RaceSession): boolean => s.type === 'sprint')) {
      return item.sessions.some((s: RaceSession): boolean => s.type === 'sprint' && !s.cancelled);
    }
    return item.name.includes('（冲刺）') || RacingArchive.upcoming('F1').some((published: ArchiveRound): boolean =>
      published.dates.slice(-10) === item.dates.slice(-10) && published.name.includes('（冲刺）'));
  }

  @Builder
  private weekendSheet() {
    DetailSheetBody() {
      ForEach(this.rounds.filter((item: ArchiveRound): boolean => this.identity + ':' + item.round === this.selectedKey), (item: ArchiveRound) => {
        EventTrackModel({ eventKey: this.identity.split(':').slice(0, 2).join(':') + ':' + item.round, heading: roundName(item.name, this.identity), dates: item.dates, dark: this.dark })
        WeekendItinerary({ dark: this.dark, zone: DisplayTime.zoneLabel(this.timeZone),
          slots: RaceInsights.sessions(item.sessions || []).map((s: RaceSession): WeekendSlot => ({
            key: s.id, label: s.label, cancelled: s.cancelled, dateNumber: raceTime(s.startAtUtc, this.timeZone).split(' ')[0].split('/')[1],
            weekday: DisplayTime.weekday(s.startAtUtc, this.timeZone), detail: raceTime(s.startAtUtc, this.timeZone).split(' ')[1] || '时间待定' })) })
        ForEach(item.classification || item.winners, (winner: string) => {
          Text(winner).fontSize(13).fontColor(palette(this.dark).text).width('100%')
        })
      }, (item: ArchiveRound) => this.identity + ':' + item.round)
    }
  }

  build() {
    GridRow({ columns: this.wide ? 2 : 1, gutter: 16 }) {
      ForEach(this.rounds, (item: ArchiveRound) => {
        GridCol() {
        CalendarRoundCard({ eventKey: this.identity.split(':').slice(0, 2).join(':') + ':' + item.round, number: item.round,
          title: item.name.replace('（冲刺）', ''), sprint: this.sprint(item), date: item.dates, dark: this.dark,
          circuit: this.identity.startsWith('F1:') ? this.futureCircuit(item) : '', startAtUtc: item.startAtUtc || item.sessions?.find(s => /race/.test(s.id) && !s.cancelled)?.startAtUtc || '',
          timeZone: this.timeZone, status: calendarRoundStatus('', !!item.winners.length, item.dates.slice(-10), item.startAtUtc || '', Date.now()), onOpen: () => {
            if (this.identity) { this.selectedKey = this.identity + ':' + item.round; this.weekendOpen = true; }
          } })
        }
      }, (item: ArchiveRound) => this.identity + JSON.stringify(item))
    }.width('100%')
      .bindSheet($$this.weekendOpen, this.weekendSheet, detailSheet(this.dark, '比赛周末'))
  }
}
