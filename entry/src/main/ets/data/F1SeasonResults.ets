import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { ChampionshipHistory, HistorySeason } from '../domain/ChampionshipHistory';
import { ResultUpdates } from './ResultUpdates';
import { requestF1History } from './F1HistoryRequest';

export async function loadF1SeasonResults(context: common.Context, year: string, network: boolean,
  show: (season: HistorySeason) => void, visit: boolean = true): Promise<void> {
  let baseline = '{}';
  let previous: HistorySeason | undefined;
  let parsedBody = '';
  let parsed: HistorySeason | undefined;
  const decode = (body: string, allowEmpty: boolean = false): HistorySeason => {
    if (!parsed || body !== parsedBody) {
      parsed = ChampionshipHistory.read(body, 'F1', year, allowEmpty);
      parsedBody = body;
    }
    return parsed;
  };
  const present = (body: string, reviewed: string[] = []): void => {
    const next = decode(body, reviewed.length > 0);
    if (previous === next && !reviewed.length) { return; }
    for (const round of next.rounds) {
      if (reviewed.includes(String(round.number))) { round.reviewed = true; }
    }
    if (previous) {
      ChampionshipHistory.keepBundledPractice(next, previous);
    }
    previous = next; show(next);
  };
  try {
    baseline = new util.TextDecoder().decodeToString(await context.resourceManager.getRawFileContent('racing-history/f1-' + year + '.json'));
    present(baseline);
  } catch { /* A newly published season can arrive in the delta feed first. */ }
  try {
    await ResultUpdates.load(context,'history/f1/' + year,baseline,network,present,
      (body: string, withdrawn: string[] = []): boolean => !!decode(body, withdrawn.length > 0),visit);
  } catch {
    if (!previous && network) { present(await requestF1History(year)); }
  }
}
