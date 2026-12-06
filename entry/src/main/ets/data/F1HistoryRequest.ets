import { GridWalkHttp } from './GridWalkHttp';

export async function requestF1History(season: string): Promise<string> {
  const response = await GridWalkHttp.history(season);
  if (response.responseCode !== 200 || typeof response.result !== 'string') { throw new Error('历史档案暂不可用'); }
  return response.result;
}
