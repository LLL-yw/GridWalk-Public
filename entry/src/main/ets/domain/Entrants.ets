import { DriverStanding, DriverTeamSpell } from './F1Models';

export interface RoundEntry {
  round: number;
  driverId: string;
  name: string;
  code: string;
  teamId: string;
  teamName: string;
  number: string;
}

export interface SeasonEntrant {
  driverId: string;
  name: string;
  code: string;
  spells: DriverTeamSpell[];
  numbers: string[];
}

export interface FollowState {
  driverId: string;
  present: boolean;
  teamId: string;
  hint: string;
}

/** Entrants come from per-round rows, keyed by driverId. Rosters are not fixed. */
export class Entrants {
  static fromRounds(rows: RoundEntry[]): SeasonEntrant[] {
    const order: string[] = [];
    const byId: Map<string, SeasonEntrant> = new Map();
    const sorted = rows.slice().sort((left: RoundEntry, right: RoundEntry): number => left.round - right.round);
    for (let index = 0; index < sorted.length; index++) {
      const row = sorted[index];
      if (row.driverId.length === 0 || !Number.isInteger(row.round)) { continue; }
      let entrant = byId.get(row.driverId);
      if (entrant === undefined) {
        entrant = { driverId: row.driverId, name: row.name, code: row.code, spells: [], numbers: [] };
        byId.set(row.driverId, entrant);
        order.push(row.driverId);
      }
      if (row.name.length > 0) { entrant.name = row.name; }
      if (row.code.length > 0) { entrant.code = row.code; }
      Entrants.addSpell(entrant, row.teamId, row.teamName, row.round);
      if (row.number.length > 0 && entrant.numbers.indexOf(row.number) < 0) { entrant.numbers.push(row.number); }
    }
    const result: SeasonEntrant[] = [];
    for (let index = 0; index < order.length; index++) {
      const entrant = byId.get(order[index]);
      if (entrant !== undefined) { result.push(entrant); }
    }
    return result;
  }

  static fromStandings(drivers: DriverStanding[], round: number): SeasonEntrant[] {
    const rows: RoundEntry[] = [];
    for (let index = 0; index < drivers.length; index++) {
      const driver = drivers[index];
      const spells = driver.spells;
      if (spells !== undefined && spells.length > 0) {
        for (let spellIndex = 0; spellIndex < spells.length; spellIndex++) {
          const spell = spells[spellIndex];
          rows.push({ round: round, driverId: driver.id, name: driver.name, code: driver.code,
            teamId: spell.teamId, teamName: spell.teamName, number: driver.number || '' });
        }
      } else {
        rows.push({ round: round, driverId: driver.id, name: driver.name, code: driver.code,
          teamId: driver.teamId, teamName: driver.teamName, number: driver.number || '' });
      }
    }
    return Entrants.fromRounds(rows);
  }

  static roster(entrants: SeasonEntrant[], teamId: string): string[] {
    const ids: string[] = [];
    for (let index = 0; index < entrants.length; index++) {
      const entrant = entrants[index];
      for (let spellIndex = 0; spellIndex < entrant.spells.length; spellIndex++) {
        if (entrant.spells[spellIndex].teamId === teamId && ids.indexOf(entrant.driverId) < 0) {
          ids.push(entrant.driverId);
        }
      }
    }
    return ids;
  }

  static follow(driverId: string, entrants: SeasonEntrant[]): FollowState {
    if (driverId.length === 0) {
      return { driverId: '', present: false, teamId: '', hint: '尚未关注车手，概览显示当前榜首' };
    }
    for (let index = 0; index < entrants.length; index++) {
      const entrant = entrants[index];
      if (entrant.driverId !== driverId) { continue; }
      const latest = entrant.spells.length === 0 ? '' : entrant.spells[entrant.spells.length - 1].teamId;
      return { driverId: driverId, present: true, teamId: latest, hint: '' };
    }
    return { driverId: driverId, present: false, teamId: '', hint: '关注的车手本季未出场，选择仍保留' };
  }

  private static addSpell(entrant: SeasonEntrant, teamId: string, teamName: string, round: number): void {
    if (teamId.length === 0) { return; }
    const spells = entrant.spells;
    const last = spells.length === 0 ? undefined : spells[spells.length - 1];
    if (last !== undefined && last.teamId === teamId) {
      if (last.rounds.indexOf(round) < 0) { last.rounds.push(round); }
      return;
    }
    spells.push({ teamId: teamId, teamName: teamName, rounds: [round] });
  }
}
