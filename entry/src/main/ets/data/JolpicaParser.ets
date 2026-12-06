import { DriverStanding, DriverTeamSpell, RaceSession, RaceWeekend, TeamStanding } from '../domain/F1Models';

/** Official Ergast-compatible response schemas; API numeric values are strings. */
interface JolpicaEnvelope {
  MRData: JolpicaMRData;
}
interface JolpicaMRData {
  series: string;
  limit: string;
  offset: string;
  total: string;
  RaceTable?: JolpicaRaceTable;
  StandingsTable?: JolpicaStandingsTable;
}
interface JolpicaRaceTable {
  season: string;
  Races: JolpicaRace[];
}
interface JolpicaCircuit {
  circuitId: string;
  circuitName: string;
  Location: JolpicaLocation;
}
interface JolpicaLocation {
  country: string;
}
interface JolpicaSession {
  date: string;
  time?: string;
}
interface JolpicaRace {
  season: string;
  round: string;
  raceName: string;
  date: string;
  time?: string;
  Circuit: JolpicaCircuit;
  FirstPractice?: JolpicaSession;
  SecondPractice?: JolpicaSession;
  ThirdPractice?: JolpicaSession;
  Qualifying?: JolpicaSession;
  Sprint?: JolpicaSession;
  SprintQualifying?: JolpicaSession;
  SprintShootout?: JolpicaSession;
}
interface JolpicaStandingsTable {
  season: string;
  round?: string;
  StandingsLists: JolpicaStandingsList[];
}
interface JolpicaStandingsList {
  season: string;
  round: string;
  DriverStandings?: JolpicaDriverRow[];
  ConstructorStandings?: JolpicaTeamRow[];
}
interface JolpicaDriver {
  driverId: string;
  givenName: string;
  familyName: string;
  code?: string;
  permanentNumber?: string;
}
interface JolpicaConstructor {
  constructorId: string;
  name: string;
}
interface JolpicaDriverRow {
  position?: string;
  points: string;
  wins: string;
  Driver: JolpicaDriver;
  Constructors: JolpicaConstructor[];
}
interface JolpicaTeamRow {
  position?: string;
  points: string;
  wins: string;
  Constructor: JolpicaConstructor;
}

export interface JolpicaPagination {
  limit: number;
  offset: number;
  total: number;
}
export interface JolpicaRacePage {
  pagination: JolpicaPagination;
  races: RaceWeekend[];
}
export interface JolpicaDriverPage {
  pagination: JolpicaPagination;
  round: number;
  drivers: DriverStanding[];
}
export interface JolpicaTeamPage {
  pagination: JolpicaPagination;
  round: number;
  teams: TeamStanding[];
}

/** Parsing is independent of networking so the integrity checks run in Node. */
export class JolpicaParser {
  static racePage(body: string, season: number, offset: number): JolpicaRacePage {
    const data: JolpicaMRData = JolpicaParser.envelope(body);
    const table: JolpicaRaceTable | undefined = data.RaceTable;
    if (table === undefined || table === null || JolpicaParser.integer(table.season, '赛季', 1950) !== season ||
      !Array.isArray(table.Races)) {
      throw new Error('Jolpica：赛历结构或赛季不匹配');
    }
    const pagination: JolpicaPagination = JolpicaParser.pagination(data, offset, table.Races.length);
    const races: RaceWeekend[] = table.Races.map((race: JolpicaRace): RaceWeekend => JolpicaParser.race(race, season));
    return { pagination: pagination, races: races };
  }

  static driverPage(body: string, season: number, offset: number, expectedRound: number = 0): JolpicaDriverPage {
    const data: JolpicaMRData = JolpicaParser.envelope(body);
    const list: JolpicaStandingsList = JolpicaParser.standings(data, season, expectedRound);
    const rows: JolpicaDriverRow[] | undefined = list.DriverStandings;
    if (!Array.isArray(rows)) {
      throw new Error('Jolpica：缺少车手积分榜');
    }
    const pagination: JolpicaPagination = JolpicaParser.pagination(data, offset, rows.length);
    const drivers: DriverStanding[] = rows.map((row: JolpicaDriverRow): DriverStanding => JolpicaParser.driver(row));
    return { pagination: pagination, round: JolpicaParser.integer(list.round, '站次', 1), drivers: drivers };
  }

  static teamPage(body: string, season: number, offset: number, expectedRound: number = 0): JolpicaTeamPage {
    const data: JolpicaMRData = JolpicaParser.envelope(body);
    const list: JolpicaStandingsList = JolpicaParser.standings(data, season, expectedRound);
    const rows: JolpicaTeamRow[] | undefined = list.ConstructorStandings;
    if (!Array.isArray(rows)) {
      throw new Error('Jolpica：缺少车队积分榜');
    }
    const pagination: JolpicaPagination = JolpicaParser.pagination(data, offset, rows.length);
    const teams: TeamStanding[] = rows.map((row: JolpicaTeamRow): TeamStanding => JolpicaParser.team(row));
    return { pagination: pagination, round: JolpicaParser.integer(list.round, '站次', 1), teams: teams };
  }

  /** Date-only records stay unpublished; never turn them into a midnight start. */
  static utc(date: string, time: string | undefined): string {
    if (typeof date !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(date)) {
      throw new Error('Jolpica：比赛日期无效');
    }
    const dateOnly: Date = new Date(`${date}T00:00:00Z`);
    if (!Number.isFinite(dateOnly.getTime()) || dateOnly.toISOString().slice(0, 10) !== date) {
      throw new Error('Jolpica：比赛日期无效');
    }
    if (time === undefined || time === null || time === '') {
      return '';
    }
    if (typeof time !== 'string' || !/^\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/.test(time)) {
      throw new Error('Jolpica：比赛时间必须为 UTC');
    }
    const iso: string = `${date}T${time}`;
    const parsed: Date = new Date(iso);
    if (!Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0, 19) !== iso.slice(0, 19)) {
      throw new Error('Jolpica：比赛时间无效');
    }
    return parsed.toISOString();
  }

  static teamColor(id: string): string {
    // App presentation colors, not an assertion of official team brand assets.
    switch (id) {
      case 'mclaren': return '#FF8700';
      case 'ferrari': return '#E8002D';
      case 'mercedes': return '#27F4D2';
      case 'red_bull': return '#3671C6';
      case 'williams': return '#64C4FF';
      case 'aston_martin': return '#229971';
      case 'alpine': return '#FF87BC';
      case 'rb':
      case 'racing_bulls':
      case 'alphatauri': return '#6692FF';
      case 'haas': return '#B6BABD';
      case 'sauber':
      case 'audi': return '#F50537';
      case 'cadillac': return '#A4AAB4';
      default: return '#8793A6';
    }
  }

  private static envelope(body: string): JolpicaMRData {
    if (typeof body !== 'string' || body.length === 0 || body.length > 1000000) {
      throw new Error('Jolpica：响应内容为空或超过限制');
    }
    let envelope: JolpicaEnvelope;
    try {
      envelope = JSON.parse(body) as JolpicaEnvelope;
    } catch (error) {
      throw new Error('Jolpica：服务返回了无效 JSON');
    }
    if (envelope === undefined || envelope === null || envelope.MRData === undefined || envelope.MRData === null ||
      envelope.MRData.series !== 'f1') {
      throw new Error('Jolpica：响应不是 F1 数据');
    }
    return envelope.MRData;
  }

  private static pagination(data: JolpicaMRData, offset: number, rowCount: number): JolpicaPagination {
    const limit: number = JolpicaParser.integer(data.limit, '分页大小', 1);
    const reportedOffset: number = JolpicaParser.integer(data.offset, '分页起点', 0);
    const total: number = JolpicaParser.integer(data.total, '条目总数', 0);
    if (reportedOffset !== offset || limit > 100 || total > 500 || rowCount > limit || offset + rowCount > total ||
      (rowCount === 0 && offset < total)) {
      throw new Error('Jolpica：分页不完整或不匹配，请重新同步');
    }
    return { limit: limit, offset: reportedOffset, total: total };
  }

  private static standings(data: JolpicaMRData, season: number, expectedRound: number): JolpicaStandingsList {
    const table: JolpicaStandingsTable | undefined = data.StandingsTable;
    if (table === undefined || table === null || JolpicaParser.integer(table.season, '赛季', 1950) !== season ||
      !Array.isArray(table.StandingsLists)) {
      throw new Error('Jolpica：积分榜结构或赛季不匹配');
    }
    if (table.StandingsLists.length !== 1) {
      throw new Error('Jolpica：本赛季积分榜暂不可用');
    }
    const list: JolpicaStandingsList = table.StandingsLists[0];
    if (list === undefined || list === null || JolpicaParser.integer(list.season, '赛季', 1950) !== season) {
      throw new Error('Jolpica：积分榜赛季不匹配');
    }
    const round: number = JolpicaParser.integer(list.round, '站次', 1);
    if ((expectedRound > 0 && round !== expectedRound) ||
      (table.round !== undefined && JolpicaParser.integer(table.round, '站次', 1) !== round)) {
      throw new Error('Jolpica：积分榜站次不同步，请重新同步');
    }
    return list;
  }

  private static race(raw: JolpicaRace, season: number): RaceWeekend {
    if (raw === undefined || raw === null || JolpicaParser.integer(raw.season, '赛季', 1950) !== season ||
      raw.Circuit === undefined || raw.Circuit === null || raw.Circuit.Location === undefined || raw.Circuit.Location === null) {
      throw new Error('Jolpica：分站数据无效');
    }
    const round: number = JolpicaParser.integer(raw.round, '站次', 1);
    const id: string = `${season}-${round}`;
    const sessions: RaceSession[] = [];
    JolpicaParser.addSession(sessions, id, 'fp1', '练习赛 1', 'practice', raw.FirstPractice);
    JolpicaParser.addSession(sessions, id, 'fp2', '练习赛 2', 'practice', raw.SecondPractice);
    JolpicaParser.addSession(sessions, id, 'fp3', '练习赛 3', 'practice', raw.ThirdPractice);
    JolpicaParser.addSession(sessions, id, 'sq', '冲刺排位', 'sprintQualifying', raw.SprintQualifying === undefined ? raw.SprintShootout : raw.SprintQualifying);
    JolpicaParser.addSession(sessions, id, 'sprint', '冲刺赛', 'sprint', raw.Sprint);
    JolpicaParser.addSession(sessions, id, 'quali', '排位赛', 'qualifying', raw.Qualifying);
    const startAtUtc: string = JolpicaParser.utc(raw.date, raw.time);
    sessions.push({ id: `${id}-race`, label: '正赛', type: 'race', startAtUtc: startAtUtc });
    sessions.sort((first: RaceSession, second: RaceSession): number => {
      if (first.startAtUtc === '') { return second.startAtUtc === '' ? 0 : 1; }
      if (second.startAtUtc === '') { return -1; }
      return Date.parse(first.startAtUtc) - Date.parse(second.startAtUtc);
    });
    const race: RaceWeekend = {
      id: id,
      name: JolpicaParser.text(raw.raceName, '分站名称'),
      country: JolpicaParser.text(raw.Circuit.Location.country, '国家'),
      circuit: JolpicaParser.text(raw.Circuit.circuitName, '赛道名称'),
      circuitId: JolpicaParser.text(raw.Circuit.circuitId, '赛道 ID'),
      date: raw.date,
      round: round,
      season: season,
      startAtUtc: startAtUtc,
      sessions: sessions
    };
    return race;
  }

  private static addSession(sessions: RaceSession[], raceId: string, suffix: string, label: string,
    type: string, raw: JolpicaSession | undefined): void {
    if (raw === undefined || raw === null) {
      return;
    }
    sessions.push({ id: `${raceId}-${suffix}`, label: label, type: type, startAtUtc: JolpicaParser.utc(raw.date, raw.time) });
  }

  private static driver(row: JolpicaDriverRow): DriverStanding {
    if (row === undefined || row === null || row.Driver === undefined || row.Driver === null ||
      !Array.isArray(row.Constructors) || row.Constructors.length === 0) {
      throw new Error('Jolpica：车手记录无效');
    }
    const constructors: JolpicaConstructor[] = row.Constructors;
    const teamNames: string[] = constructors.map((team: JolpicaConstructor): string => {
      if (team === undefined || team === null) { throw new Error('Jolpica：车手车队记录无效'); }
      JolpicaParser.text(team.constructorId, '车队 ID');
      return JolpicaParser.text(team.name, '车队名称');
    });
    // The API lists every constructor a driver represented during the season.
    // A multi-team list is not a current-team assignment: do not infer its order.
    const teamId: string = constructors.length === 1 ? constructors[0].constructorId : '';
    const familyName: string = JolpicaParser.text(row.Driver.familyName, '车手姓氏');
    const driver: DriverStanding = {
      id: JolpicaParser.text(row.Driver.driverId, '车手 ID'),
      name: `${JolpicaParser.text(row.Driver.givenName, '车手名称')} ${familyName}`,
      code: row.Driver.code === undefined ? familyName.slice(0, 3).toUpperCase() : JolpicaParser.text(row.Driver.code, '车手简称'),
      teamId: teamId,
      teamName: teamNames.join(' / '),
      color: JolpicaParser.teamColor(teamId),
      position: JolpicaParser.integer(row.position, '排名', 1),
      points: JolpicaParser.points(row.points),
      wins: JolpicaParser.integer(row.wins, '获胜次数', 0),
      spells: constructors.map((team: JolpicaConstructor): DriverTeamSpell => ({
        teamId: team.constructorId, teamName: team.name, rounds: []
      }))
    };
    const number = row.Driver.permanentNumber;
    if (typeof number === 'string' && /^\d{1,3}$/.test(number)) { driver.number = number; }
    return driver;
  }

  private static team(row: JolpicaTeamRow): TeamStanding {
    if (row === undefined || row === null || row.Constructor === undefined || row.Constructor === null) {
      throw new Error('Jolpica：车队记录无效');
    }
    const id: string = JolpicaParser.text(row.Constructor.constructorId, '车队 ID');
    return {
      id: id,
      name: JolpicaParser.text(row.Constructor.name, '车队名称'),
      color: JolpicaParser.teamColor(id),
      position: JolpicaParser.integer(row.position, '排名', 1),
      points: JolpicaParser.points(row.points),
      wins: JolpicaParser.integer(row.wins, '获胜次数', 0)
    };
  }

  private static text(value: string | undefined, label: string): string {
    if (typeof value !== 'string' || value.trim().length === 0 || value.length > 200) {
      throw new Error(`Jolpica：${label}无效`);
    }
    return value.trim();
  }

  private static integer(value: string | undefined, label: string, minimum: number): number {
    if (typeof value !== 'string' || !/^\d+$/.test(value)) {
      throw new Error(`Jolpica：${label}无效`);
    }
    const parsed: number = Number(value);
    if (!Number.isSafeInteger(parsed) || parsed < minimum || parsed > 100000) {
      throw new Error(`Jolpica：${label}无效`);
    }
    return parsed;
  }

  private static points(value: string): number {
    if (typeof value !== 'string' || !/^\d+(\.\d+)?$/.test(value)) {
      throw new Error('Jolpica：积分无效');
    }
    const points: number = Number(value);
    if (!Number.isFinite(points) || points < 0 || points > 100000) {
      throw new Error('Jolpica：积分无效');
    }
    return points;
  }
}
