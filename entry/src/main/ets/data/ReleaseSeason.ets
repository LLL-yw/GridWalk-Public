import { SeasonSnapshot } from '../domain/F1Models';

// A screen state only. The repository persists fetched snapshots separately.
export function pendingF1Snapshot(season: number): SeasonSnapshot {
  return { season: season, version: 0, source: '', fetchedAt: '', isDemo: false, races: [], drivers: [], teams: [] };
}
