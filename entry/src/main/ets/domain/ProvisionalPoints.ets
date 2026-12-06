import { DirectoryDriver, DriverDirectory } from './DriverDirectory';
import { JuniorFiaRevision } from './JuniorFiaRevision';

export interface RaceAward { estimated?: boolean; knownDistance?: boolean; standardDistance?: boolean; finish?: string; name: string; group: string; team: string; teamRef?: string; points: number; }
export interface ScoringSession { id: string; round: number; label: string; awards: RaceAward[]; fiaRevision?: JuniorFiaRevision; reviewed?: boolean; }

export function juniorSessionId(session: string): string {
  return session.toLowerCase().replace('races-', 'race-').replace(/-ii$/, '-2').replace(/-i$/, '-1');
}

export function juniorSessionKey(round: number, session: string): string {
  return round + '/' + juniorSessionId(session);
}

/** Rebuild from the official baseline on every read. No provisional totals enter the official store. */
export function projectSessions(drivers: DirectoryDriver[], baseline: number, sessions: ScoringSession[], covered?: string[], applied?: ScoringSession[]): string {
  if (baseline < 0) { return ''; }
  const seen = new Set<string>();
  const labels: string[] = [];
  const groups = new Set<string>();
  for (const s of sessions) {
    if (s.round < baseline || (s.round === baseline && (!covered || covered.includes(s.id.replace(/-pole$/, '')))) ||
      seen.has(s.id) || !s.awards.length) { continue; }
    const unique = new Map<string, RaceAward>();
    const ambiguous = new Set<string>();
    for (const award of s.awards) {
      const driver = DriverDirectory.match(drivers, award.group, award.name);
      if (!driver || !Number.isFinite(award.points) || (award.estimated && award.points < 0)) { continue; }
      if (unique.has(driver.id)) { ambiguous.add(driver.id); }
      else { unique.set(driver.id, award); }
    }
    ambiguous.forEach((id: string): void => { unique.delete(id); });
    if (!unique.size) { continue; }
    seen.add(s.id);
    const accepted = Array.from(unique.values());
    applied?.push({ id: s.id, round: s.round, label: s.label, awards: accepted });
    const byPlace = accepted.some((a): boolean => !!a.estimated);
    const standard = accepted.some((a): boolean => !!a.estimated && !!a.standardDistance && a.points > 0);
    labels.push('R' + s.round + ' ' + s.label + (standard ? '（按常规距离暂计）' : byPlace ? '（名次暂计）' : ''));
    drivers.forEach((driver: DirectoryDriver): void => {
      const award = unique.get(driver.id);
      if (!award) { return; }
      driver.score = { points: (driver.score?.points || 0) + award.points, position: driver.score?.position || 0, provisional: true };
      groups.add(driver.group);
    });
  }
  groups.forEach((group: string): void => {
    const rows = drivers.filter((r: DirectoryDriver): boolean => r.group === group && !!r.score)
      .sort((a: DirectoryDriver, b: DirectoryDriver): number => b.score!.points - a.score!.points || a.score!.position - b.score!.position);
    let rank = 0;
    rows.forEach((r: DirectoryDriver, i: number): void => {
      if (!i || r.score!.points !== rows[i - 1].score!.points) { rank = i + 1; }
      r.score!.position = rank;
      r.score!.provisional = true;
    });
  });
  return labels.join('、');
}
