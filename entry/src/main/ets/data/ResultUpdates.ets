import { FormulaRaceDistance } from '../domain/FormulaPlacePoints';
import { FiaSheetStamp, juniorFiaRevision, newerJuniorFia } from '../domain/JuniorFiaRevision';
import { juniorRaceTiming } from '../domain/JuniorRaceTiming';
import { officialJuniorFinal, SeriesClassificationRow } from '../domain/SeriesMeeting';
import { EvidenceSeason, restoreManufacturerEvidence, retainManufacturerRace } from '../domain/CachedManufacturerEvidence';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { GridWalkHttp } from './GridWalkHttp';
import { SeriesMeetingCache } from './SeriesMeetingCache';
import { PrivacyAccess } from '../common/PrivacyAccess';

interface SeasonRecord { format: number; rows: Record<string,SavedChange>; }
interface Change { reviewed?: boolean; deleted?: boolean; key: string; version: string; value: Object; }
interface Reply { scope: string; changes: Change[]; }
interface SavedChange { reviewed?: boolean; incomplete?: boolean; deleted?: boolean; base: string; version: string; value: Object; }
interface ArchiveOrder { fields: Record<string,Object>; order: string[]; }
interface CachedFinish {
  number: string; className: string; laps?: number; result?: string; drivers: string[];
  position: number;
}
interface ResultItem extends FiaSheetStamp {
  round?: number;
  classificationStatus?: string;
  id?: string; number?: number; date?: string; status?: string; classification?: Object[];
  startAtUtc?: string; endAtUtc?: string; localTime?: string; timeSource?: string; raceSchedule?: ResultItem[];
  distance?: FormulaRaceDistance; gridSource?: string; scheduledLaps?: number;
  qualifyingClassification?: Object[]; qualifyingSource?: string; sessions?: ResultItem[]; rows?: Object[];
  standings?: ResultItem[]; title?: string; source?: string; sessionKey?: string;
}

// The server sorts object keys. ArkTS can also add optional, undefined properties
// while retaining a field. Neither difference changes the persisted JSON.
function sameResultData(left: Object | undefined, right: Object | undefined): boolean {
  if (left === right) { return true; }
  if (!left || !right || typeof left !== 'object' || typeof right !== 'object') { return false; }
  if (Array.isArray(left) || Array.isArray(right)) {
    if (!Array.isArray(left) || !Array.isArray(right) || left.length !== right.length) { return false; }
    return left.every((v: Object, i: number): boolean => sameResultData(v, right[i]));
  }
  const a = left as Record<string,Object>;
  const b = right as Record<string,Object>;
  const keys = Object.keys(a).filter(k => a[k] !== undefined);
  return keys.length === Object.keys(b).filter(k => b[k] !== undefined).length &&
    keys.every(k => sameResultData(a[k],b[k]));
}

function retainDistance(a: ResultItem, b: ResultItem): void {
  const scheduled = a.distance?.scheduledLaps;
  if (!scheduled || b.distance?.scheduledLaps !== undefined) { return; }
  const rows = (b.rows || b.classification || []) as CachedFinish[];
  const winner = rows.find((r: CachedFinish): boolean => Number(r.position) === 1);
  const distance: FormulaRaceDistance = b.distance || {};
  distance.scheduledLaps = scheduled;
  if (distance.completedLaps === undefined && typeof winner?.laps === 'number') { distance.completedLaps = winner.laps; }
  b.distance = distance;
}

function provisionalResult(item: ResultItem): boolean {
  return item.classificationStatus === 'provisional' ||
    (item.classification as CachedFinish[] || []).some(row => !!row.result && row.result.includes('暂定成绩'));
}

// A verified FIA revision replaces only its own table. Zero leaves unversioned results to the normal merge.
function fiaChoice(scope: string, key: string, prior: ResultItem, next: ResultItem): number {
  if (!/^(practice|series)\/f[23]\//i.test(scope) ||
    (!prior.fiaDocument && !prior.fiaPublishedAt && !next.fiaDocument && !next.fiaPublishedAt)) { return 0; }
  const old = juniorFiaRevision(scope, key, prior);
  const candidate = juniorFiaRevision(scope, key, next);
  if (!candidate) { return old || next.fiaDocument || next.fiaPublishedAt ? -1 : 0; }
  if (!(next.rows?.length || next.classification?.length) || (prior.date && next.date && prior.date !== next.date) ||
    (prior.round && next.round && prior.round !== next.round) || (prior.calendarSource && next.calendarSource &&
      prior.calendarSource !== next.calendarSource)) { return -1; }
  return !old || newerJuniorFia(candidate, old) ? 1 : -1;
}

function retainMeasuredRows(old: Object[], next: Object[]): Object[] {
  const byEntry = new Map<string,Record<string,Object>>();
  const repeated = new Set<string>();
  const identify = (row: Record<string,Object>, includeGroup: boolean = true): string => {
    const driver = row['driverId'] || row['id'] || row['drivers'] || row['driver'] || row['name'];
    const group = includeGroup ? row['className'] || row['group'] || '' : '';
    return driver || row['number'] ? JSON.stringify([driver || '', row['number'] || '', group]) : '';
  };
  let sameOrder = old.length === next.length;
  for (let i = 0; i < old.length; i++) {
    const row = old[i] as Record<string,Object>;
    const id = identify(row);
    const incoming = next[i] as Record<string,Object>;
    if (!id || !incoming || identify(incoming) !== id || String(row['position']) !== String(incoming['position'])) { sameOrder = false; }
    const withoutGroup = identify(row, false);
    for (const entry of id === withoutGroup ? [id] : [id, withoutGroup]) {
      if (byEntry.has(entry)) { repeated.add(entry); }
      if (entry) { byEntry.set(entry,row); }
    }
  }
  return next.map((item: Object): Object => {
    const row = item as Record<string,Object>;
    const id = identify(row);
    const prior = byEntry.get(id);
    if (prior && !repeated.has(id)) {
      const classification = row['result'] || row['status'];
      const priorStatus = prior['result'] || prior['status'];
      const sameFinish = String(row['position']) === String(prior['position']) &&
        (!classification || !priorStatus || classification === priorStatus);
      const fields = ['startAtUtc','className','group'];
      if (!classification || !priorStatus || classification === priorStatus) { fields.push('bestLap','laps'); }
      if (sameFinish) { fields.push('points','time'); }
      if (sameFinish && (!row['time'] || !prior['time'] || row['time'] === prior['time'])) {
        fields.push('q1','q2','q3','groupTime','superPole','quarter','semi','final');
      }
      if (sameOrder && sameFinish) { fields.push('gap','interval'); }
      for (const field of fields) {
        if ((row[field] === undefined || row[field] === null || row[field] === '') && prior[field] !== undefined) {
          row[field] = prior[field];
        }
      }
    }
    return row;
  });
}

function keepTables(previous: ResultItem[], next: ResultItem[], byTitle: boolean): ResultItem[] {
  const rows = next.slice();
  for (const prior of previous) {
    const i = rows.findIndex((r: ResultItem): boolean => byTitle ? r.title === prior.title : r.id === prior.id);
    if (i < 0) { rows.push(prior); }
    else if ((prior.classificationStatus === 'final' && provisionalResult(rows[i])) ||
      ((rows[i].rows?.length || 0) < (prior.rows?.length || 0) &&
        !(rows[i].rows?.length && provisionalResult(prior) && !provisionalResult(rows[i])))) { rows[i] = prior; }
    else {
      if (rows[i].rows && prior.rows) { rows[i].rows = retainMeasuredRows(prior.rows,rows[i].rows!); }
      if (!byTitle) { retainDistance(prior, rows[i]); }
    }
  }
  return rows;
}

function keepClockRows(previous: ResultItem[], next: ResultItem[]): ResultItem[] {
  const rows = next.slice();
  for (const old of previous) {
    if (!old.startAtUtc && !old.localTime) { continue; }
    const row = rows.find(r => r.id === old.id);
    if (!row) { rows.push(old); continue; }
    if (row.status === 'cancelled' || (row.date && old.date && row.date !== old.date)) { continue; }
    if (!row.startAtUtc && (!row.localTime || row.localTime === old.localTime)) {
      row.startAtUtc = old.startAtUtc; row.endAtUtc = row.endAtUtc || old.endAtUtc;
      row.localTime = old.localTime; row.timeSource = old.timeSource;
    }
  }
  return rows;
}

export function retainResults(scope: string, key: string, old: Object | undefined, next: Object): Object {
  if (!old || key === '@') { return next; }
  if (scope.startsWith('practice/')) {
    const sheets = JSON.parse(JSON.stringify(next)) as ResultItem[];
    for (const sheet of old as ResultItem[]) {
      const match = sheets.findIndex((item: ResultItem): boolean => (!item.sessionKey && !sheet.sessionKey && item.source === sheet.source) ||
        (!!item.sessionKey && (item.sessionKey === sheet.sessionKey ||
          (!sheet.sessionKey && item.sessionKey === 'practice' && /^practice\/f[23]\//.test(scope)))));
      if (match < 0) { sheets.push(sheet); }
      else {
        const choice = fiaChoice(scope, key, sheet, sheets[match]);
        if (choice > 0) { continue; }
        if (choice < 0) { sheets[match] = sheet; continue; }
        if (((sheets[match].rows?.length || 0) < (sheet.rows?.length || 0) &&
        !(provisionalResult(sheet) && sheets[match].classificationStatus === 'final' && sheets[match].rows?.length)) ||
        (sheet.classificationStatus === 'final' && provisionalResult(sheets[match]))) { sheets[match] = sheet; }
        else if (sheet.rows && sheets[match].rows) {
          sheets[match].rows = retainMeasuredRows(sheet.rows,sheets[match].rows!);
        }
      }
    }
    return sheets;
  }
  const a = old as ResultItem;
  const b = JSON.parse(JSON.stringify(next)) as ResultItem;
  if (scope.startsWith('series/')) {
    const decision = fiaChoice(scope, key, a, b);
    if (decision < 0 && b.status !== 'cancelled') {
      if (a.id !== b.id || a.date && b.date && a.date !== b.date || a.round && b.round && a.round !== b.round) { return a; }
      b.classification = a.classification; b.classificationStatus = a.classificationStatus;
      b.fiaDocument = a.fiaDocument; b.fiaPublishedAt = a.fiaPublishedAt; b.sessionKey = a.sessionKey;
      b.source = a.source; b.status = a.status; b.calendarSource = a.calendarSource;
    }
    if (!decision && a.id === b.id && !!a.date && a.date === b.date && (!b.gridSource || a.gridSource === b.gridSource)) {
      retainDistance(a, b);
      if (b.scheduledLaps === undefined) { b.scheduledLaps = a.scheduledLaps; }
    }
    if (a.id === b.id && b.status !== 'cancelled' && (!b.date || a.date === b.date)) {
      if (!b.date && a.date) { b.date = a.date; }
      if (!b.startAtUtc && a.startAtUtc) { b.startAtUtc = a.startAtUtc; }
      if (!b.endAtUtc && a.endAtUtc) { b.endAtUtc = a.endAtUtc; }
      if (a.sessions?.length) { b.sessions = keepClockRows(a.sessions,b.sessions || []); }
      if (a.raceSchedule?.length) { b.raceSchedule = keepClockRows(a.raceSchedule,b.raceSchedule || []); }
    }
    if (!decision && b.status !== 'cancelled') {
      const junior = /^series\/f[23](?:\/|$)/.test(scope);
      const oldFinal = junior && !!a.source && officialJuniorFinal(a.classificationStatus, a.source);
      const newFinal = junior && !!b.source && officialJuniorFinal(b.classificationStatus, b.source);
      const promoted = !!b.classification?.length && (newFinal || (provisionalResult(a) && !provisionalResult(b)));
      const regressed = (a.classificationStatus === 'final' && provisionalResult(b)) || (oldFinal && !newFinal);
      if (regressed || (!promoted && (a.classification?.length || 0) > (b.classification?.length || 0))) {
        b.classificationStatus = a.classificationStatus;
        if (regressed) { b.source = a.source; }
        b.classification = a.classification;
        if (a.status === 'completed') { b.status = a.status; }
      }
      if (a.classification && b.classification && a.classification !== b.classification && !promoted && !regressed) {
        b.classification = retainMeasuredRows(a.classification,b.classification);
        if (junior && !provisionalResult(a) && !provisionalResult(b) &&
          a.id === b.id && (!a.date || !b.date || a.date === b.date)) {
          b.classification = juniorRaceTiming(b.classification as SeriesClassificationRow[], a.classification as SeriesClassificationRow[]);
        }
      }
      if (a.qualifyingClassification && b.qualifyingClassification && a.qualifyingClassification.length <= b.qualifyingClassification.length) {
        const previous = a.qualifyingClassification;
        if (a.qualifyingSource && !b.qualifyingSource && previous.length === b.qualifyingClassification.length &&
          b.qualifyingClassification.every((value: Object, i: number): boolean => {
            const row = value as Record<string,Object>;
            const old = previous[i] as Record<string,Object>;
            return Object.keys(row).every(field => row[field] === undefined || row[field] === null || row[field] === '' ||
              sameResultData(row[field], old[field]));
          })) { b.qualifyingSource = a.qualifyingSource; }
        b.qualifyingClassification = retainMeasuredRows(a.qualifyingClassification,b.qualifyingClassification);
      }
      if ((a.qualifyingClassification?.length || 0) > (b.qualifyingClassification?.length || 0)) {
        b.qualifyingClassification = a.qualifyingClassification;
        b.qualifyingSource = a.qualifyingSource;
      }
    }
  } else if (a.date === b.date) {
    b.sessions = keepTables(a.sessions || [], b.sessions || [], false);
    b.standings = keepTables(a.standings || [], b.standings || [], true);
  }
  return b;
}

export class ResultUpdates {
  // Data and version overlays are persistent. This timestamp only coalesces repeat visits.
  private static verified: Map<string, number> = new Map();
  static onSaved?: (scope: string) => void;
  private static manifest: Promise<Record<string,Record<string,string>>> | undefined = undefined;

  private static async versions(context: common.Context): Promise<Record<string,Record<string,string>>> {
    const bytes = await context.resourceManager.getRawFileContent('result-versions.json');
    return JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string,Record<string,string>>;
  }

  private static assemble(scope: string, body: string, patches: Record<string,SavedChange>): string {
    if (!Object.keys(patches).length) { return body; }
    const doc = JSON.parse(body) as Record<string,Object>;
    const practice = scope.startsWith('practice/');
    const history = scope.startsWith('history/');
    const field = history ? 'rounds' : 'events';
    const entries: Record<string,Object> = {};

    for (const key of Object.keys(patches)) {
      if (key !== '@' && !patches[key].deleted) { entries[key] = patches[key].value; }
    }
    if (practice) { return JSON.stringify(entries); }
    const meta = patches['@']?.value as ArchiveOrder | undefined;
    const result: Record<string,Object> = {};
    const fields = meta ? JSON.parse(JSON.stringify(meta.fields)) as Record<string,Object> : doc;
    for (const key of Object.keys(fields)) { if (key !== field) { result[key] = fields[key]; } }
    const keys = Object.keys(entries);
    const order = meta?.order || keys;
    const sorted = order.filter((k: string): boolean => !!entries[k]);
    const remaining = keys.filter((k: string): boolean => !sorted.includes(k));
    const all = sorted.concat(remaining);
    if (history) { all.sort((a: string,b: string): number => Number(a)-Number(b)); }
    result[field] = all.map((k: string): Object => entries[k]);
    if (/^series\/(fe|indycar|wec)\//.test(scope)) {
      restoreManufacturerEvidence(doc as Object as EvidenceSeason, result as Object as EvidenceSeason,
        (id: string): boolean => patches[id]?.reviewed === true);
    }
    return JSON.stringify(result);
  }

  private static records(scope: string, body: string, base: Record<string,string>): Record<string,SavedChange> {
    const doc = JSON.parse(body) as Record<string,Object>;
    const rows: Record<string,SavedChange> = {};
    const put = (key: string, value: Object): void => {
      rows[key] = {base: base[key] || '', version: base[key] || '', value: value};
    };
    if (scope.startsWith('practice/')) {
      Object.keys(doc).forEach(k => put(k,doc[k]));
    } else {
      const field = scope.startsWith('history/') ? 'rounds' : 'events';
      const order: string[] = [];
      for (const row of (doc[field] || []) as ResultItem[]) {
        const id = field === 'rounds' ? String(row.number) : String(row.id);
        order.push(id); put(id,row);
      }
      if (doc[field]) {
        const fields: Record<string,Object> = {};
        Object.keys(doc).filter(k => k !== field).forEach(k => { fields[k] = doc[k]; });
        const metadata: ArchiveOrder = {fields:fields,order:order};
        put('@',metadata);
      }
    }
    return rows;
  }

  private static openRows(scope: string, body: string, stored: string, base: Record<string,string>): Record<string,SavedChange> {
    const rows = ResultUpdates.records(scope,body,base);
    if (!stored) { return rows; }
    const record = JSON.parse(stored) as SeasonRecord;
    const previous = record.format === 2 ? record.rows : JSON.parse(stored) as Record<string,SavedChange>;
    for (const id of Object.keys(previous)) {
      const row = previous[id];
      if (row.reviewed === true) { rows[id] = row; continue; }
      if (row.base !== (base[id] || '')) { continue; }
      if (!rows[id] || row.deleted || (record.format === 2 && !/^series\/f[23]\//.test(scope))) { rows[id] = row; }
      else { rows[id] = {base:row.base,version:row.version,value:retainResults(scope,id,rows[id].value,row.value)}; }
    }
    return rows;
  }

  static async load(context: common.Context, scope: string, body: string, network: boolean,
    show: (value: string, reviewed?: string[]) => void,
    valid: (value: string, withdrawn?: string[], reviewed?: string[]) => boolean, visit: boolean = false): Promise<string> {
    if (!ResultUpdates.manifest) { ResultUpdates.manifest = ResultUpdates.versions(context); }
    let manifest: Record<string,Record<string,string>>;
    try { manifest = await ResultUpdates.manifest; } catch (error) { ResultUpdates.manifest = undefined; throw error as Error; }
    const base = manifest[scope] || {};
    const key = 'result-updates/v1/' + scope;
    let stored = (await SeriesMeetingCache.read(context,key))?.body || '';
    let rows = ResultUpdates.openRows(scope,body,stored,base);
    const local = stored ? ResultUpdates.assemble(scope,body,rows) : body;
    const removed = (): string[] => Object.keys(rows).filter(id => !!rows[id].deleted);
    const reviewedKeys = (): string[] => Object.keys(rows).filter(id => rows[id].reviewed === true).sort();
    const initialReviews = reviewedKeys();
    const usable = (local !== '{}' || initialReviews.length > 0) && valid(local,removed(),initialReviews);
    if (usable) { show(local,initialReviews); }
    if (!network || !PrivacyAccess.networkAllowed()) { return '未联网，显示本地数据'; }
    const now = Date.now();
    const ageLimit = Number(scope.slice(-4)) < new Date(now).getFullYear() ? 86400000 : 60000;
    const last = ResultUpdates.verified.get(scope) || 0;
    if (visit && usable && now >= last && now - last < ageLimit) { return ''; }
    const known: Record<string,string> = {};
    Object.keys(rows).forEach(id => { if (rows[id].version) { known[id] = rows[id].version; } });
    const response = await GridWalkHttp.resultChanges(scope,known);
    if (response.responseCode !== 200 || typeof response.result !== 'string') { throw new Error('更新接口暂不可用'); }
    const reply = JSON.parse(response.result) as Reply;
    if (reply.scope !== scope || !Array.isArray(reply.changes)) { throw new Error('赛果更新范围不符'); }
    if (!reply.changes.length) { if (usable) { ResultUpdates.verified.set(scope,now); } return ''; }
    for (let attempt = 0; attempt < 4; attempt++) {
      let changed = false;
      let contentChanged = false;
      for (const change of reply.changes) {
        if (!change.key || ['__proto__','constructor','prototype'].includes(change.key) ||
          !/^[a-f0-9]{64}$/.test(change.version) || (!change.value && !change.deleted) ||
          ((change.deleted || change.reviewed) && change.key === '@') ||
          (change.reviewed !== undefined && typeof change.reviewed !== 'boolean')) { throw new Error('赛果版本无效'); }
        const prior = rows[change.key];
        if ((prior?.version || '') !== (known[change.key] || '')) { continue; }
        if (prior?.reviewed && !change.reviewed) { continue; }
        if (prior && !prior.deleted && !change.deleted && !change.reviewed && /^series\/(fe|indycar|wec)\//.test(scope) && change.key !== '@') {
          retainManufacturerRace(prior.value,change.value);
        }
        if (prior?.version === change.version) { continue; }
        const incoming = change.deleted ? '' : JSON.stringify(change.value);
        const value = change.deleted ? '' : change.reviewed ? change.value :
          retainResults(scope,change.key,prior?.deleted ? undefined : prior?.value,change.value);
        const saved = change.deleted ? '' : JSON.stringify(value);
        rows[change.key] = {base:base[change.key] || '',version:change.version,deleted:change.deleted,
          reviewed:change.reviewed, incomplete:saved !== incoming, value:value};
        if (!prior || !!prior.reviewed !== !!change.reviewed || !!prior.deleted !== !!change.deleted ||
          (!change.deleted && !sameResultData(prior.value,value))) { contentChanged = true; }
        changed = true;
      }
      const next = ResultUpdates.assemble(scope,body,rows);
      const reviewed = reviewedKeys();
      if (!valid(next,removed(),reviewed)) { throw new Error('赛果更新未通过校验'); }
      const newerLocal = attempt > 0 && (!usable || !sameResultData(initialReviews,reviewed) || !sameResultData(JSON.parse(local),JSON.parse(next)));
      if (!changed) {
        if (newerLocal) { show(next,reviewed); }
        return '';
      }
      const ordered: Record<string,SavedChange> = {};
      Object.keys(rows).sort().forEach(id => { ordered[id] = rows[id]; });
      const record: SeasonRecord = {format:2,rows:ordered};
      const pending = JSON.stringify(record);
      if (await SeriesMeetingCache.replacePatch(context,key,stored,pending)) {
        ResultUpdates.verified.set(scope,now);
        if (contentChanged || newerLocal) { show(next,reviewed); }
        if (contentChanged) { ResultUpdates.onSaved?.(scope); }
        return '';
      }
      stored = (await SeriesMeetingCache.read(context,key))?.body || '';
      rows = ResultUpdates.openRows(scope,body,stored,base);
    }
    throw new Error('赛果已更新，请重新读取');
  }
}
