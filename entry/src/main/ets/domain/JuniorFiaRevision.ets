export interface FiaSlotId { id?: string; }
export interface FiaSheetStamp extends FiaSlotId {
  classificationStatus?: string;
  source?: string;
  fiaDocument?: number;
  fiaPublishedAt?: number;
  calendarSource?: string;
  sessionKey?: string;
  sessions?: FiaSlotId[];
}
export interface JuniorFiaRevision {
  venue: string;
  session: string;
  document: number;
  amended: number;
  version: number;
  published: number;
}

export function juniorFiaRevision(scope: string, key: string, sheet: FiaSheetStamp): JuniorFiaRevision | undefined {
  if (sheet.classificationStatus !== 'final' || !Number.isSafeInteger(sheet.fiaDocument) || !(sheet.fiaDocument! > 0) ||
    !Number.isSafeInteger(sheet.fiaPublishedAt) || !(sheet.fiaPublishedAt! > 0)) { return undefined; }
  const feed = /^(practice|series)\/(f[23])\/(\d{4})$/i.exec(scope);
  const source = (sheet.source || '').replace(/qualifying_-_group_/i, 'qualifying_group_');
  const pdf = /^https:\/\/www\.fia\.com\/system\/files\/decision-document\/(\d{4})_([a-z0-9_-]+)_event_-_(f[23])_(race_\d+_(?:sprint|feature)(?:_[12])?|(?:free_)?practice(?:_[12])?|qualifying(?:_(?:group_)?[ab12])?)_(?:-_)?(?:(amended|revised)_)?(final_)?classification(?:_v?(\d+))?\.pdf$/i.exec(source);
  if (!feed || !pdf || pdf[1] !== feed[3] || pdf[3].toLowerCase() !== feed[2].toLowerCase()) { return undefined; }
  const series = feed[2].toLowerCase();
  const venue = pdf[2].toLowerCase().replace(/_/g, '-');
  const kind = pdf[4].toLowerCase();
  if (!pdf[6] && !kind.includes('practice')) { return undefined; }
  const session = kind.replace(/^race_\d+_(sprint|feature)/, '$1_race').replace(/^free_/, '').replace('_group_', '_').replace(/_/g, '-');
  if (feed[1] === 'practice') {
    if (key !== series + '-' + feed[3] + '-' + venue || sheet.sessionKey !== session) { return undefined; }
  } else {
    const event = key.toLowerCase().split(':');
    const slot = sheet.sessions?.length === 1 ? sheet.sessions[0].id : '';
    if (sheet.id !== key || event[0] !== series || event[1] !== feed[3] || !slot ||
      slot.replace(/-ii$/, '-2').replace(/-i$/, '-1') !== session || (sheet.sessionKey && sheet.sessionKey !== session)) { return undefined; }
    const calendar = 'https://www.fiaformula' + series.slice(1) + '.com/en/racing/' + feed[3] + '/' + venue;
    if (sheet.calendarSource && sheet.calendarSource !== calendar) { return undefined; }
    if (event[2] === 'wiki' ? sheet.calendarSource !== calendar : event.length !== 4 || event[2] !== venue || event[3] !== slot) { return undefined; }
  }
  return { venue: venue, session: session, document: sheet.fiaDocument!, amended: pdf[5] ? 1 : 0,
    version: Number(pdf[7] || 1), published: sheet.fiaPublishedAt! };
}

export function newerJuniorFia(next: JuniorFiaRevision, prior: JuniorFiaRevision): boolean {
  if (next.venue !== prior.venue || next.session !== prior.session) { return false; }
  if (next.document !== prior.document) { return next.document > prior.document; }
  if (next.amended !== prior.amended) { return next.amended > prior.amended; }
  if (next.version !== prior.version) { return next.version > prior.version; }
  return next.published > prior.published;
}

export function juniorEventRevision(event?: FiaSheetStamp): JuniorFiaRevision | undefined {
  if (!event?.id || !event.fiaDocument) { return undefined; }
  const id = event.id.split(':');
  return juniorFiaRevision('series/' + id[0] + '/' + id[1], event.id, event);
}
