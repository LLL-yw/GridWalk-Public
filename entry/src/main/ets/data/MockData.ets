import { DriverStanding, RaceSession, RaceWeekend, SeasonSnapshot, TeamStanding } from '../domain/F1Models';

export const DEMO_SEASON: number = 2026;
export const DEMO_SOURCE: string = '2026 演示数据 · 赛历、阵容及积分均为虚构';

interface DemoRaceSeed {
  id: string;
  name: string;
  country: string;
  circuit: string;
  round: number;
  startAtUtc: string;
  sprint: boolean;
}

function atOffset(startAtUtc: string, hours: number): string {
  return new Date(Date.parse(startAtUtc) + hours * 60 * 60 * 1000).toISOString();
}

function createRace(seed: DemoRaceSeed): RaceWeekend {
  const sessions: RaceSession[] = [
    { id: `${seed.id}-fp1`, label: '练习赛 1', type: 'practice', startAtUtc: atOffset(seed.startAtUtc, -50) }
  ];
  if (seed.sprint) {
    sessions.push({ id: `${seed.id}-sq`, label: '冲刺排位', type: 'sprintQualifying', startAtUtc: atOffset(seed.startAtUtc, -46) });
    sessions.push({ id: `${seed.id}-sprint`, label: '冲刺赛', type: 'sprint', startAtUtc: atOffset(seed.startAtUtc, -28) });
  } else {
    sessions.push({ id: `${seed.id}-fp2`, label: '练习赛 2', type: 'practice', startAtUtc: atOffset(seed.startAtUtc, -46) });
    sessions.push({ id: `${seed.id}-fp3`, label: '练习赛 3', type: 'practice', startAtUtc: atOffset(seed.startAtUtc, -28) });
  }
  sessions.push({ id: `${seed.id}-quali`, label: '排位赛', type: 'qualifying', startAtUtc: atOffset(seed.startAtUtc, -24) });
  sessions.push({ id: `${seed.id}-race`, label: '正赛', type: 'race', startAtUtc: seed.startAtUtc });
  const race: RaceWeekend = {
    id: seed.id,
    name: seed.name,
    circuitId: seed.id,
    country: seed.country,
    circuit: seed.circuit,
    date: seed.startAtUtc.slice(0, 10),
    round: seed.round,
    season: DEMO_SEASON,
    startAtUtc: seed.startAtUtc,
    sessions: sessions
  };
  return race;
}

/** Fictional fixture: never display it without the isDemo/source label. */
export function createDemoSnapshot(): SeasonSnapshot {
  const seeds: DemoRaceSeed[] = [
    { id: 'demo-shanghai', name: 'Chinese Grand Prix', country: '中国', circuit: '上海国际赛车场', round: 1, startAtUtc: '2026-03-22T07:00:00Z', sprint: true },
    { id: 'demo-suzuka', name: 'Japanese Grand Prix', country: '日本', circuit: '铃鹿赛道', round: 2, startAtUtc: '2026-04-12T05:00:00Z', sprint: false },
    { id: 'demo-monaco', name: 'Monaco Grand Prix', country: '摩纳哥', circuit: '蒙特卡洛街道赛道', round: 3, startAtUtc: '2026-05-24T13:00:00Z', sprint: false },
    { id: 'demo-silverstone', name: 'British Grand Prix', country: '英国', circuit: '银石赛道', round: 4, startAtUtc: '2026-07-12T14:00:00Z', sprint: false },
    { id: 'demo-austin', name: 'United States Grand Prix', country: '美国', circuit: '美洲赛道', round: 5, startAtUtc: '2026-10-18T19:00:00Z', sprint: true },
    { id: 'demo-mexico', name: 'Mexico City Grand Prix', country: '墨西哥', circuit: '罗德里格斯兄弟赛道', round: 6, startAtUtc: '2026-11-01T20:00:00Z', sprint: false },
    { id: 'demo-lusail', name: 'Qatar Grand Prix', country: '卡塔尔', circuit: '卢赛尔国际赛道', round: 7, startAtUtc: '2026-11-22T17:00:00Z', sprint: true },
    { id: 'demo-yas-marina', name: 'Abu Dhabi Grand Prix', country: '阿联酋', circuit: '亚斯码头赛道', round: 8, startAtUtc: '2026-12-06T13:00:00Z', sprint: false }
  ];
  const races: RaceWeekend[] = seeds.map((seed: DemoRaceSeed): RaceWeekend => createRace(seed));
  const drivers: DriverStanding[] = [
    { id: 'norris', name: 'Lando Norris', code: 'NOR', teamId: 'mclaren', teamName: 'McLaren', color: '#FF8700', position: 1, points: 88, wins: 2 },
    { id: 'piastri', name: 'Oscar Piastri', code: 'PIA', teamId: 'mclaren', teamName: 'McLaren', color: '#FF8700', position: 2, points: 79, wins: 1 },
    { id: 'verstappen', name: 'Max Verstappen', code: 'VER', teamId: 'red_bull', teamName: 'Red Bull Racing', color: '#3671C6', position: 3, points: 70, wins: 1 },
    { id: 'leclerc', name: 'Charles Leclerc', code: 'LEC', teamId: 'ferrari', teamName: 'Ferrari', color: '#E8002D', position: 4, points: 60, wins: 0 },
    { id: 'russell', name: 'George Russell', code: 'RUS', teamId: 'mercedes', teamName: 'Mercedes', color: '#27F4D2', position: 5, points: 43, wins: 0 },
    { id: 'hamilton', name: 'Lewis Hamilton', code: 'HAM', teamId: 'ferrari', teamName: 'Ferrari', color: '#E8002D', position: 6, points: 40, wins: 0 },
    { id: 'antonelli', name: 'Kimi Antonelli', code: 'ANT', teamId: 'mercedes', teamName: 'Mercedes', color: '#27F4D2', position: 7, points: 28, wins: 0 },
    { id: 'tsunoda', name: 'Yuki Tsunoda', code: 'TSU', teamId: 'red_bull', teamName: 'Red Bull Racing', color: '#3671C6', position: 8, points: 18, wins: 0 }
  ];
  const teams: TeamStanding[] = [
    { id: 'mclaren', name: 'McLaren', color: '#FF8700', position: 1, points: 167, wins: 3 },
    { id: 'ferrari', name: 'Ferrari', color: '#E8002D', position: 2, points: 100, wins: 0 },
    { id: 'red_bull', name: 'Red Bull Racing', color: '#3671C6', position: 3, points: 88, wins: 1 },
    { id: 'mercedes', name: 'Mercedes', color: '#27F4D2', position: 4, points: 71, wins: 0 }
  ];
  const snapshot: SeasonSnapshot = {
    season: DEMO_SEASON,
    version: 1,
    source: DEMO_SOURCE,
    fetchedAt: new Date().toISOString(),
    isDemo: true,
    races: races,
    drivers: drivers,
    teams: teams
  };
  return snapshot;
}
