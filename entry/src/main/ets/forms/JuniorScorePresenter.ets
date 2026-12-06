import { SeasonWindow } from '../domain/SeasonWindow';
import { WidgetConfig } from '../domain/F1Models';
import { JuniorStandings, JuniorStandingsSnapshot } from '../domain/JuniorStandings';
import { WidgetPresenter, WidgetViewData } from './WidgetPresenter';
import { rosterArtwork } from '../data/RosterArtwork';
import { teamArtwork } from '../data/TeamArtwork';

/** No invented wins, team affiliations, F1 artwork or cross-season identities. */
export class JuniorScorePresenter {
  static supported(config: WidgetConfig): boolean {
    return (config.series === 'F2' || config.series === 'F3') && SeasonWindow.contains(config.series, config.season) &&
      (config.kind === 'driver' || config.kind === 'team') && config.entityId.length > 0;
  }

  static hasEntity(snapshot: JuniorStandingsSnapshot, config: WidgetConfig): boolean {
    return JuniorScorePresenter.supported(config) && snapshot.series === config.series && snapshot.season === config.season &&
      JuniorStandings.valid(snapshot, snapshot.series, snapshot.season) &&
      (config.kind === 'driver' ? snapshot.drivers : snapshot.teams).some((row): boolean => row.id === config.entityId);
  }

  static present(snapshot: JuniorStandingsSnapshot | undefined, config: WidgetConfig, systemDark: boolean = false): WidgetViewData {
    const view = WidgetPresenter.empty(config, systemDark);
    view.heading = `${config.series || ''} · ${config.kind === 'team' ? '车队' : '车手'}积分`;
    view.title = '暂无该赛季积分';
    view.subtitle = `${config.season} 赛季`;
    if (!snapshot || !JuniorScorePresenter.hasEntity(snapshot, config)) {
      if (snapshot && snapshot.series === config.series && snapshot.season === config.season) { view.title = '请选择榜单中的对象'; }
      return view;
    }
    const row = (config.kind === 'driver' ? snapshot.drivers : snapshot.teams).find((item): boolean => item.id === config.entityId);
    if (!row) { return view; }
    view.focusResolved = true;
    const archive = JuniorStandings.isArchive(snapshot);
    view.title = row.name;
    if (config.kind === 'driver') { view.driverCode = WidgetPresenter.shortCode(row.name, snapshot.series); }
    view.artworkKey = config.kind === 'driver' ? rosterArtwork(snapshot.series, String(snapshot.season), row.name) :
      teamArtwork(snapshot.series, snapshot.season, row.name);
    view.position = row.position;
    const ahead = (config.kind === 'driver' ? snapshot.drivers : snapshot.teams).find(r => r.position === row.position - 1);
    if (ahead && ahead.points >= row.points) { view.gapAhead = Number((ahead.points - row.points).toFixed(3)); }
    view.metric = row.points.toString(); view.metricUnit = '积分';
    view.secondary = `${snapshot.season} · P${row.position} · ${archive ? '年终' : `R${snapshot.round}`}`;
    view.detailLine1 = archive ? '年终积分' : `积分截至第 ${snapshot.round} 站`;
    const leader = (config.kind === 'driver' ? snapshot.drivers : snapshot.teams)[0];
    view.detailLine2 = row.position === 1 ? '领跑积分榜' : `距榜首 ${Math.round(Math.max(0, leader.points - row.points) * 1000000) / 1000000} 分`;
    view.posterSeries = snapshot.series; view.posterLabel = String(snapshot.season);
    if (config.kind === 'team') {
      view.posterKind = 'teams';
      view.posterDriverOrder = snapshot.drivers.slice().sort((a,b): number => b.points - a.points || a.position - b.position).map(d => d.name);
      view.subtitle = ''; view.detailLine2 = '';
    }
    view.accentColor = row.color;
    WidgetPresenter.driverStyle(view, snapshot.series, '', row.color);
    view.badge = archive ? '终榜' : '积分';
    view.footer = archive ? '赛季最终排名' : `获取 ${snapshot.fetchedAt}`;
    return view;
  }
}
