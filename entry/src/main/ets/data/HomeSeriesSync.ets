import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { ResultUpdates } from './ResultUpdates';
import { loadSeriesMeeting } from './SeriesMeetingClient';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { fusionSeries } from '../domain/FusionWeekend';

export async function refreshHomeArchives(context: common.Context, year: number): Promise<string[]> {
  if (!PrivacyAccess.networkAllowed()) { return fusionSeries.slice(); }
  const failed: string[] = [];
  const sync = async (series: string): Promise<void> => {
    let complete = true;
    const code = series.toLowerCase();
    const seasons = series === 'FE' ? [(year-1) + '-' + year, year + '-' + (year+1)] : [String(year)];
    const f1 = series === 'F1';
    for (const season of seasons) {
      if (!f1) {
        try {
          const message = await loadSeriesMeeting(context,series,season,(): boolean => true,(): void => {},true,false);
          if (message) { complete = false; }
        } catch { complete = false; }
      }
      try {
        const folder = f1 ? 'racing-history' : 'practice-archive';
        const scope = (f1 ? 'history/' : 'practice/') + code + '/' + season;
        let body = '{}';
        try {
          body = new util.TextDecoder().decodeToString(await context.resourceManager.getRawFileContent(folder + '/' + code + '-' + season + '.json'));
        } catch { /* New seasons may only exist on the server. */ }
        const status = await ResultUpdates.load(context, scope, body, true, (): void => {},
          (value: string): boolean => {
            const doc = JSON.parse(value) as Record<string,Object>;
            return f1 ? Array.isArray(doc['rounds']) : Object.keys(doc).every(key => Array.isArray(doc[key]));
          });
        if (status) { complete = false; }
      } catch { complete = false; }
    }
    if (!complete) { failed.push(series); }
  };
  for (let i = 0; i < fusionSeries.length; i += 2) {
    await Promise.all(fusionSeries.slice(i, i + 2).map(sync));
  }
  return failed;
}
