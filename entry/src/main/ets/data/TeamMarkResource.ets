import { F1MediaCatalog } from './F1MediaCatalog';
import { MARK_PRESENTATION } from './TeamMarkIndex';

export function teamMarkResource(key: string, dark: boolean): Resource | undefined {
  if (key.startsWith('fe-manufacturers/')) {
    return $rawfile(dark && !key.endsWith('/lola.webp') ? key.replace('.webp', '-dark.webp') : key);
  }
  const style = MARK_PRESENTATION[key];
  if (dark ? style === 'dark-detail' || style === 'single-ink' : style === 'light-detail') {
    const file = key.startsWith('team-marks/') ? key.slice('team-marks/'.length) : key + '.webp';
    return $rawfile('team-contours/' + file);
  }
  if (key.startsWith('team-marks/')) { return $rawfile(key); }
  return F1MediaCatalog.standingsMark(key, dark) || F1MediaCatalog.resource(key);
}
