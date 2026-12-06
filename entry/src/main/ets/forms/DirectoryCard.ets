import { driverCarColor } from '../data/SeriesTeamCar';
import { SeasonSnapshot, WidgetConfig } from '../domain/F1Models';
import { WidgetCompetitor, RegionalWidget } from './RegionalWidget';
import { WidgetPresenter, WidgetViewData } from './WidgetPresenter';
import { f1DriverArtwork, rosterArtwork } from '../data/RosterArtwork';

export class DirectoryCard {
  static style(view: WidgetViewData, config: WidgetConfig, row?: WidgetCompetitor): void {
    if (!row || row.kind !== 'drivers') { return; }
    const series = config.series || 'F1';
    if (!view.driverCode) { view.driverCode = WidgetPresenter.shortCode(row.name, series); }
    const paint = driverCarColor(series, config.season, row.team || '', row.number || '');
    WidgetPresenter.driverStyle(view, series, row.number, series === 'IndyCar' ? paint : row.color || paint);
  }

  static applyStanding(view: WidgetViewData, row?: WidgetCompetitor): void {
    if (!row?.provisional) { return; }
    if (view.position !== row.position || view.metric !== String(row.points)) { view.gapAhead = -1; }
    if (row.kind === 'manufacturers') { view.title = row.name; view.subtitle = row.group || '厂商积分'; view.focusResolved = true; }
    view.metric = String(row.points);
    view.position = row.position;
    view.metricUnit = '积分';
    view.secondary = 'P' + row.position;
    view.detailLine1 = view.secondary;
  }

  static present(row: WidgetCompetitor | undefined, config: WidgetConfig, dark: boolean, snapshot?: SeasonSnapshot): WidgetViewData {
    const view = WidgetPresenter.empty(config, dark);
    const series = config.series || 'F1';
    const label = RegionalWidget.label(series, config.season);
    if (!row) { return view; }
    view.focusResolved = true;
    view.title = row.name;
    view.badge = series + ' · ' + label;
    view.heading = series + ' · 车手';
    view.subtitle = row.team || row.group || '车手积分';
    view.footer = view.badge;
    view.artworkKey = series === 'F1' ? f1DriverArtwork(config.season, row.aliases?.find((id: string): boolean =>
      !id.startsWith('driver:') && !id.startsWith('[')) || '', row.name) : rosterArtwork(series, label, row.name);
    if (series !== 'F1') {
      view.posterSeries = series; view.posterLabel = label; view.posterGroup = row.group;
    } else {
      const season = snapshot && !snapshot.isDemo && snapshot.season === config.season ? snapshot : undefined;
      const driver = season?.drivers.find(d => row.aliases?.includes(d.id) || d.name === row.name);
      view.resultSeason = config.season; view.resultThrough = season?.standingsRound;
      view.resultDriverName = row.name;
      if (driver) {
        view.resultDriverName = driver.name; view.resultDriverId = driver.id; view.wins = driver.wins;
      }
    }
    view.position = row.pending ? 0 : row.position;
    view.metric = row.pending ? '—' : String(row.points);
    view.metricUnit = row.pending ? '' : '积分';
    view.secondary = row.pending ? '积分待公布' : 'P' + row.position;
    view.detailLine1 = view.secondary;
    view.detailLine2 = row.group;
    DirectoryCard.style(view, config, row);
    return view;
  }
}
