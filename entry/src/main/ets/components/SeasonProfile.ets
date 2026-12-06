import { StandingRowView } from '../domain/StandingRowView';
import { WidgetCompetitor } from '../forms/RegionalWidget';
import { StandingProfile } from './StandingProfile';
import { CompetitorRecord } from './CompetitorRecord';
import { rosterArtwork, f1DriverArtwork } from '../data/RosterArtwork';
import { teamArtwork } from '../data/TeamArtwork';
import { driverCarColor, teamCardColor } from '../data/SeriesTeamCar';
import { WidgetSessionText } from '../forms/WidgetSessionText';

export function seasonProfileRow(series: string, season: string, entity: WidgetCompetitor, fallbackColor: string): StandingRowView {
  const year = Number(season.slice(-4));
  const driver = entity.kind === 'drivers';
  const maker = series.toUpperCase() === 'FE' ? 'femaker' : series.toUpperCase() === 'WEC' ? 'wecmaker' : 'indyengine';
  const art = driver ? (series.toUpperCase() === 'F1' ? f1DriverArtwork(year, entity.id, entity.name) :
    rosterArtwork(series, season, entity.name)) : teamArtwork(entity.kind === 'manufacturers' ? maker : series, year, entity.name) ||
    teamArtwork(series, year, entity.id) || teamArtwork(series, year, entity.name);
  const team = driver ? entity.team || '' : entity.name;
  return { id: entity.id, name: driver ? entity.name : WidgetSessionText.teamLabel(series, entity.name), originalName: entity.name,
    number: entity.number, subtitle: [series.toUpperCase() === 'WEC' && entity.kind === 'teams' && entity.number ? '#' + entity.number : '',
      entity.group, entity.team].filter((s): boolean => !!s).join(' · '),
    portrait: driver, code: '', points: entity.points, position: entity.position, positionLabel: entity.positionLabel, pending: entity.pending, provisional: entity.provisional,
    color: entity.color || driverCarColor(series, year, team, entity.number || '') || teamCardColor(team) || fallbackColor,
    artworkKey: art, teamMark: driver ? teamArtwork(series, year, team) : '' };
}

@Component
export struct SeasonProfile {
  @Prop row: StandingRowView | undefined = undefined;
  @Prop series: string = '';
  @Prop season: string = '';
  @Prop kind: string = 'teams';
  @Prop group: string = '';
  @Prop wins: number = 0;
  @Prop seeds: WidgetCompetitor[] = [];
  @Prop dark: boolean = true;
  onLink?: (entity: WidgetCompetitor) => void;

  build() {
    Column({ space: 14 }) {
      ForEach(this.row ? [this.row] : [], (item: StandingRowView) => {
        StandingProfile({ row: item, caption: [this.series.toUpperCase() === 'INDYCAR' ? 'IndyCar' : this.series.toUpperCase(),
          this.season, this.kind === 'drivers' ? '车手' : this.kind === 'manufacturers' ? '厂商' : '车队'].filter((s): boolean => !!s).join(' · '),
          wins: this.wins, ranked: this.series.toLowerCase() !== 'indycar' || this.kind !== 'teams', dark: this.dark })
      }, (item: StandingRowView): string => JSON.stringify([this.series, this.season, this.kind, item]))
      if (this.row && this.season) {
        CompetitorRecord({ series: this.series, season: this.season, kind: this.kind, group: this.group,
          name: this.row.originalName || this.row.name, entryNumber: this.kind === 'teams' ? this.row.number || '' : '',
          standing: this.row, dark: this.dark, seeds: this.seeds, onLink: this.onLink })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
