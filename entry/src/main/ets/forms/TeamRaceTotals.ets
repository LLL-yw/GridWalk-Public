import { HistoryResult } from '../domain/ChampionshipHistory';
import { SeriesTeamPoster } from './SeriesTeamPoster';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { archiveStats, classifiedDriverRows } from './F1ArchiveStats';
import { WidgetViewData } from './WidgetPresenter';

export class TeamRaceTotals {
  static async fill(context: common.Context, view: WidgetViewData): Promise<void> {
    if (view.posterSeries && !view.isDemo) {
      await SeriesTeamPoster.fill(context, view);
      return;
    }
    const season = view.resultSeason;
    if (!season || view.isDemo) { return; }
    const poleEntries = new Map<number,HistoryResult[]>();
    const qualifyingLeaders = new Map<number,HistoryResult>();
    try { await archiveStats(context, view, poleEntries, qualifyingLeaders); } catch { /* Award records remain independent of classifications. */ }
    const through = Math.max(view.resultThrough || 0, ...Array.from(poleEntries.keys()));
    if (!season || !through || through < 1 || through > 40 || !view.entityId || view.isDemo) { return; }
    const teamKey = (name: string): string => {
      const key = name.normalize('NFKD').toLowerCase().replace(/f1 team/g, '').replace(/[^a-z0-9]/g, '');
      return key === 'racingbulls' ? 'rb' : key;
    };
    try {
      const bytes = await context.resourceManager.getRawFileContent(view.kind === 'driver' ? 'f1-awarded-driver-poles.json' : 'f1-awarded-poles.json');
      const calendar = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, (string | null)[]>;
      const awards = (calendar[season.toString()] || []).slice(0, through);
      if (awards && view.kind !== 'driver' && (awards.length < through || awards.some(name => !name))) {
        try {
          const bytes = await context.resourceManager.getRawFileContent('f1-awarded-driver-poles.json');
          const drivers = (JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string,(string | null)[]>)[season.toString()] || [];
          for (let i = 0; i < through; i++) {
            const driver = drivers[i];
            if (awards[i] || !driver) { continue; }
            const entrants = poleEntries.get(i + 1) || [];
            const teams = new Set<string>(classifiedDriverRows(entrants, driver).map(r => teamKey(r.team)).filter(t => !!t));
            if (teams.size === 1) { awards[i] = Array.from(teams)[0]; }
          }
        } catch { /* Keep only independently confirmed team awards. */ }
      }
      qualifyingLeaders.forEach((leader: HistoryResult, round: number): void => {
        if (!awards[round - 1]) { awards[round - 1] = view.kind === 'driver' ? leader.name : leader.team; }
      });
      if (awards.length) {
        const target = teamKey(view.kind === 'driver' ? view.resultDriverName || '' : view.entityId);
        const complete = awards.filter((name: string | null): boolean => !!name).length === through;
        const confirmed = awards.filter((name: string | null, index: number): boolean => {
          if (!name) { return false; }
          if (teamKey(name) === target) { return true; }
          if (view.kind !== 'driver') { return false; }
          const entrants = poleEntries.get(index + 1) || [];
          const award = classifiedDriverRows(entrants, name);
          const selected = classifiedDriverRows(entrants, view.resultDriverName || '', view.resultDriverId || view.entityId);
          return selected.some(row => award.includes(row));
        }).length;
        if (target && (complete || confirmed > 0)) {
          view.poles = confirmed;

        }
      }
    } catch { /* An unavailable award does not affect the independently sourced podiums. */ }
  }
}
