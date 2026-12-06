import { rememberJuniorPortrait } from './RosterArtwork';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { GridWalkHttp } from './GridWalkHttp';
import { SeriesMeetingCache } from './SeriesMeetingCache';
import { PrivacyAccess } from '../common/PrivacyAccess';

export interface JuniorEntrant { name: string; team: string; number: string; source?: string; hash?: string; image?: string; }
interface Directory { series: string; year: number; drivers: JuniorEntrant[]; }

export class JuniorRoster {
  private static pending: Map<string, Promise<JuniorEntrant[]>> = new Map();

  static read(context: common.Context, series: string, year: number, network: boolean): Promise<JuniorEntrant[]> {
    if (series !== 'F2' && series !== 'F3') { return Promise.resolve([]); }
    const scope = series + '/' + year;
    const key = scope + '/' + network;
    const pending = JuniorRoster.pending.get(scope + '/true') || JuniorRoster.pending.get(key);
    if (pending) { return pending; }
    const task = JuniorRoster.load(context, series, year, network).finally((): void => { JuniorRoster.pending.delete(key); });
    JuniorRoster.pending.set(key, task);
    return task;
  }

  private static async load(context: common.Context, series: string, year: number, network: boolean): Promise<JuniorEntrant[]> {
    const key = 'junior-rosters/headshots/' + series.toLowerCase() + '/' + year;
    const cached = await SeriesMeetingCache.read(context, key);
    let body = cached?.body || '';
    if (network && PrivacyAccess.networkAllowed() && year === new Date().getFullYear() &&
      (!cached || Date.now() - cached.fetched > 7 * 24 * 60 * 60 * 1000)) {
      try {
        const response = await GridWalkHttp.season('/rosters/' + series.toLowerCase() + '/' + year + '.json');
        if (response.responseCode === 200 && typeof response.result === 'string') {
          const doc = JSON.parse(response.result) as Directory;
          if (doc.series === series.toLowerCase() && doc.year === year && Array.isArray(doc.drivers) &&
            doc.drivers.length >= 10 && doc.drivers.every((r: JuniorEntrant): boolean => !!r.name && !!r.team && /^\d{1,3}$/.test(r.number))) {
            body = response.result;
            await SeriesMeetingCache.save(context, key, { body: body, fetched: Date.now() });
          }
        }
      } catch { /* The last verified directory remains available offline. */ }
    }
    if (!body) {
      try {
        const bytes = await context.resourceManager.getRawFileContent('junior-entries/' + series.toLowerCase() + '-' + year + '.json');
        body = new util.TextDecoder().decodeToString(bytes);
      } catch { return []; }
    }
    const drivers = (JSON.parse(body) as Directory).drivers;
    for (const row of drivers) {
      if (series.toUpperCase() === 'F3' && !row.source?.includes('/c_thumb,g_face,')) { continue; }
      if (!row.image || !row.hash || !/^[a-f0-9]{64}$/.test(row.hash) || row.image.length > 40000) { continue; }
      const path = context.filesDir + '/junior-' + row.hash + '.webp';
      try {
        if (!fileIo.accessSync(path)) {
          const bytes = new util.Base64Helper().decodeSync(row.image);
          const temp = path + '.' + Date.now() + '.' + Math.random().toString(36).slice(2);
          const file = fileIo.openSync(temp, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
          try { fileIo.writeSync(file.fd, bytes.buffer); } finally { fileIo.closeSync(file); }
          fileIo.renameSync(temp, path);
        }
        rememberJuniorPortrait(series, year, row.name, fileUri.getUriFromPath(path));
      } catch { /* A single unavailable portrait must not hide the participant. */ }
    }
    return drivers;
  }
}
