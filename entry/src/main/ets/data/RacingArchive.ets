import { RaceSession, RaceWeekend } from '../domain/F1Models';

export type ArchiveSeries = 'F1' | 'F2' | 'F3' | 'WEC' | 'FE' | 'IndyCar';
export type RegionalSeries = 'WEC' | 'FE' | 'IndyCar';

export interface ArchiveRound {
  round: number;
  name: string;
  dates: string;
  winners: string[];
  source: string;
  startAtUtc?: string;
  sessions?: RaceSession[];
  classification?: string[];
}

export interface ArchiveStanding {
  position: number;
  name: string;
  points: number;
  subtitle?: string;
}

export interface ArchiveBook {
  title: string;
  source: string;
  rows: ArchiveStanding[];
}

const F1_2027 = 'https://corp.formula1.com/2027-calendar-announced-with-10-sprint-events/';
const JUNIOR_2027 = 'https://www.fia.com/news/fia-formula-2-and-formula-3-championships-announce-2027-calendars';
const WEC_2026 = 'https://www.fiawec.com/en/season/2026';
const WEC_2027 = 'https://www.fiawec.com/en/news/fia-wec-reveals-nine-round-2027-calendar-as-series-expands/13598';
const FE_RESULTS = 'https://www.fiaformulae.com/en/results-and-standings?season=12';
const FE_2027 = 'https://www.fiaformulae.com/en/results-and-standings';
const INDY_2026 = 'https://www.indycar.com/schedule/?year=2026';
const INDY_2027 = 'https://www.indycar.com/news/2026/10/10-23-2027-schedule-phase-two';

// Dates are calendar dates at the venue. A missing session time is never represented as midnight.
const NEXT_F1 = [
  '03-12/14|巴林 · 萨基尔（冲刺）', '03-19/21|沙特 · 吉达', '04-02/04|澳大利亚 · 墨尔本（冲刺）',
  '04-09/11|日本 · 铃鹿（冲刺）', '04-16/18|中国 · 上海', '04-30/05-02|迈阿密',
  '05-21/23|加拿大 · 蒙特利尔（冲刺）', '06-04/06|摩纳哥（冲刺）', '06-18/20|葡萄牙 · 波尔蒂芒',
  '07-02/04|英国 · 银石（冲刺）', '07-09/11|奥地利 · 施皮尔贝格', '07-23/25|比利时 · 斯帕',
  '07-30/08-01|匈牙利 · 布达佩斯', '09-03/05|意大利 · 蒙扎（冲刺）', '09-10/12|西班牙 · 马德里',
  '09-24/26|阿塞拜疆 · 巴库', '10-01/03|土耳其 · 伊斯坦布尔（待赛道认证）', '10-08/10|新加坡',
  '10-22/24|美国 · 奥斯汀', '10-29/31|墨西哥城', '11-05/07|巴西 · 圣保罗（冲刺）',
  '11-18/20|拉斯维加斯', '12-03/05|卡塔尔 · 卢赛尔（冲刺）', '12-10/12|阿布扎比 · 亚斯码头（冲刺）'
];
// Circuit identity and handwritten cover title for the published F1 calendar above.
const F1_VENUES: Record<string,string[]> = {
  '萨基尔': ['bahrain', 'Bahrain'], '吉达': ['jeddah', 'Saudi Arabia'], '墨尔本': ['albert_park', 'Australia'],
  '铃鹿': ['suzuka', 'Japan'], '上海': ['shanghai', 'China'], '迈阿密': ['miami', 'Miami'],
  '蒙特利尔': ['villeneuve', 'Canada'], '摩纳哥': ['monaco', 'Monaco'], '波尔蒂芒': ['portimao', 'Portugal'],
  '银石': ['silverstone', 'Great Britain'], '施皮尔贝格': ['red_bull_ring', 'Austria'],
  '斯帕': ['spa', 'Belgium'], '布达佩斯': ['hungaroring', 'Hungary'], '蒙扎': ['monza', 'Italy'],
  '马德里': ['madring', 'Spain'], '巴库': ['baku', 'Azerbaijan'], '伊斯坦布尔': ['istanbul', 'Türkiye'],
  '新加坡': ['marina_bay', 'Singapore'], '奥斯汀': ['americas', 'United States'],
  '墨西哥城': ['rodriguez', 'Mexico City'], '圣保罗': ['interlagos', 'São Paulo'],
  '拉斯维加斯': ['vegas', 'Las Vegas'], '卢赛尔': ['losail', 'Qatar'], '亚斯码头': ['yas_marina', 'Abu Dhabi']
};
const NEXT_JUNIOR = [
  '03-12/14|巴林 · 萨基尔', '03-19/21|沙特 · 吉达', '04-02/04|澳大利亚 · 墨尔本',
  '05-20/23|加拿大 · 蒙特利尔', '06-03/06|摩纳哥', '07-02/04|英国 · 银石',
  '07-09/11|奥地利 · 施皮尔贝格', '09-03/05|意大利 · 蒙扎', '09-10/12|西班牙 · 马德里'
];
const NEXT_WEC = [
  '03-25/27|卡塔尔 1812 公里', '04-09/11|伊莫拉 6 小时', '04-23/25|银石 6 小时',
  '05-13/15|斯帕 6 小时', '06-09/13|勒芒 24 小时', '07-09/11|圣保罗 6 小时',
  '09-10/12|孤星勒芒 · 奥斯汀', '09-24/26|富士 6 小时', '11-04/06|巴林 8 小时'
];
const NEXT_FE = [
  '01-16|墨西哥城', '02-06|奥斯汀', '02-20|迈阿密', '03-13|圣保罗', '04-03|三亚',
  '04-16|吉达 1', '04-17|吉达 2', '05-01|摩纳哥 1', '05-02|摩纳哥 2', '05-08|柏林 1',
  '05-09|柏林 2', '05-29|伦敦 1', '05-30|伦敦 2', '06-18|赞德沃特 1', '06-19|赞德沃特 2',
  '06-26|马德里 1', '06-27|马德里 2', '07-10|上海 1', '07-11|上海 2', '07-24|东京 1', '07-25|东京 2'
];
const NEXT_INDY = [
  '03-07|圣彼得堡街道赛', '03-13|凤凰城', '03-21|阿灵顿街道赛', '04-04|巴伯',
  '04-18|长滩街道赛', '05-15|印第安纳波利斯公路赛', '05-30|印第安纳波利斯 500',
  '06-06|底特律街道赛', '06-13|圣路易斯', '06-27|Road America', '07-04|Mid-Ohio',
  '07-18|巴塞罗那', '08-01|波特兰', '08-15|万锦街道赛', '08-28|密尔沃基 1',
  '08-29|密尔沃基 2', '09-05|拉古纳塞卡'
];

const LAST_WEC = [
  '04-17/19|伊莫拉 6 小时|Hypercar · #8 Toyota Racing|LMGT3 · #69 Team WRT|6-hours-of-imola-2026',
  '05-07/09|斯帕 6 小时|Hypercar · #20 BMW M Team WRT|LMGT3 · #10 Garage 59|totalenergies-6-hours-of-spa-francorchamps-2026',
  '06-10/14|勒芒 24 小时|Hypercar · #7 Toyota Racing|LMP2 · Inter Europol Competition|LMGT3 · #33 TF Sport|24-hours-of-le-mans-2026',
  '07-10/12|圣保罗 6 小时|Hypercar · #15 BMW M Team WRT|LMGT3 · #34 Racing Team Turkey by TF|rolex-6-hours-of-sao-paulo-2026',
  '09-04/06|孤星勒芒 · 奥斯汀|Hypercar · #50 Ferrari AF Corse|LMGT3 · #27 Heart of Racing Team|lone-star-le-mans-2026',
  '09-25/27|富士 6 小时|Hypercar · #8 Toyota Racing|LMGT3 · #32 Team WRT|6-hours-of-fuji-2026',
  '10-16/18|巴塞罗那 6 小时|Hypercar · #8 Toyota Racing|LMGT3 · #92 The Bend Manthey|6-hours-of-barcelona-2026',
  '11-06/08|蒙扎 6 小时|Hypercar · #38 Cadillac Hertz Team JOTA|LMGT3 · #92 The Bend Manthey|6-hours-of-monza-2026'
];
const LAST_FE = [
  '2025-12-06|圣保罗|Jake Dennis|sao-paulo', '01-10|墨西哥城|Nick Cassidy|ciudad-de-mexico',
  '01-31|迈阿密|Mitch Evans|miami', '02-13|吉达 1|Pascal Wehrlein|jeddah',
  '02-14|吉达 2|António Félix da Costa|jeddah', '03-21|马德里|António Félix da Costa|madrid',
  '05-02|柏林 1|Nico Müller|berlin', '05-03|柏林 2|Mitch Evans|berlin',
  '05-16|摩纳哥 1|Nyck de Vries|monaco', '05-17|摩纳哥 2|Oliver Rowland|monaco',
  '06-20|三亚|Jake Dennis|sanya-fenghuang-international-apt', '07-04|上海 1|Pascal Wehrlein|shanghai', '07-05|上海 2|Lucas di Grassi|shanghai',
  '07-25|东京 1|Dan Ticktum|tokyo', '07-26|东京 2|Nyck de Vries|tokyo',
  '08-15|伦敦 1|Pascal Wehrlein|london', '08-16|伦敦 2|Taylor Barnard|london'
];
const LAST_INDY = [
  '03-01|圣彼得堡街道赛|Alex Palou', '03-07|凤凰城|Josef Newgarden', '03-15|阿灵顿街道赛|Kyle Kirkwood',
  '03-29|巴伯|Alex Palou', '04-19|长滩街道赛|Alex Palou', '05-09|印第安纳波利斯公路赛|Christian Lundgaard',
  '05-24|印第安纳波利斯 500|Felix Rosenqvist', '05-31|底特律街道赛|Alex Palou', '06-07|圣路易斯|Josef Newgarden',
  '06-21|Road America|Christian Lundgaard', '07-05|Mid-Ohio|Pato O’Ward', '07-20|纳什维尔（雨延）|Alex Palou',
  '08-09|波特兰|Alex Palou', '08-16|万锦街道赛|Marcus Ericsson', '08-23|华盛顿街道赛|Kyle Kirkwood',
  '08-29/30|密尔沃基 1（雨延续跑）|Pato O’Ward', '08-30|密尔沃基 2|Pato O’Ward',
  '09-06|拉古纳塞卡|Scott McLaughlin'
];
const F2_WINNERS = [
  'J. Dürksen|N. Tsolov', 'N. Tsolov|G. Mini', 'N. Leon|M. Stenshorne', 'N. Leon|N. Tsolov', 'K. Maini|R. Câmara',
  'J. Bennett|N. Tsolov', 'N. Tsolov|N. Tsolov', 'J. Dürksen|R. Câmara', 'G. Mini|N. Leon', 'J. Dürksen|J. Dürksen',
  'R. Miyata|D. Beganovic', 'D. Beganovic|A. Dunne|R. Câmara'
];
const F3_WINNERS = [
  'B. Del Pino|U. Ugochukwu', 'G. Xie|B. Badoer', 'J. Wharton|T. Naël', 'E. Rivera|N. Stromsted',
  'U. Ugochukwu|M. Gladysz', 'J. Nakamura|E. Rivera', 'T. Naël|F. Slater', 'T. Kato|N. Lacorte',
  'T. Naël|P. Clerot|T. Taponen'
];
const INDY_ROUND_PAGES = [
  'St-Petersburg', 'Phoenix', 'Arlington', 'Barber', 'Long-Beach', 'Indianapolis', 'Indianapolis-500', 'Detroit',
  'WWTR', 'Road-America', 'Mid-Ohio', 'Nashville', 'Portland', '', '', '', 'Milwaukee-Race2'
];
const WEC_MONZA_CLASSIFICATION = [
  '总排名 P1 · #38 Cadillac Hertz Team JOTA', '总排名 P2 · #36 Alpine Endurance Team',
  '总排名 P3 · #51 Ferrari AF Corse', 'LMGT3 P1 · #92 The Bend Manthey',
  'LMGT3 P2 · #23 Heart of Racing Team', 'LMGT3 P3 · #33 TF Sport'
];
const FE_LONDON_CLASSIFICATION = [
  'P1 · Taylor Barnard / DS Penske', 'P2 · Nyck de Vries / Mahindra Racing',
  'P3 · Edoardo Mortara / Mahindra Racing'
];
const INDY_MONTEREY_CLASSIFICATION = [
  'P1 · Scott McLaughlin / Team Penske', 'P2 · Kyle Kirkwood / Andretti Global', 'P3 · Alexander Rossi / ECR'
];

function makeRounds(series: ArchiveSeries, year: number, entries: string[], source: string): ArchiveRound[] {
  return entries.map((entry: string, index: number): ArchiveRound => {
    const fields = entry.split('|');
    const round = index + 1;
    const dates = archiveDates(year, fields[0]);
    let link = source;
    let classification: string[] | undefined;
    if (year === 2026 && series === 'WEC') {
      const slug = fields.pop();
      link = round === 8 ? 'https://api.fia.com/events/world-endurance-championship/season-2026/6-hours-monza/race-classification' :
        `https://www.fiawec.com/en/race/${slug}`;
      if (round === 8) { classification = WEC_MONZA_CLASSIFICATION.slice(); }
    } else if (year === 2026 && series === 'FE') {
      const slug = fields.pop();
      link += `&round=${round}-${slug}`;
      if (round === 17) { classification = FE_LONDON_CLASSIFICATION.slice(); }
    } else if (year === 2026 && series === 'IndyCar') {
      const slug = INDY_ROUND_PAGES[index];
      if (slug) { link = `https://www.indycar.com/Schedule/2026/${slug}`; }
      if (round === 16) { link = 'https://www.indycar.com/news/2026/08/08-30-nics-milwaukee-race2'; }
      if (round === 18) {
        link = 'https://www.indycar.com/results/amazon/2026/mission-foods-grand-prix-of-monterey/race';
        classification = INDY_MONTEREY_CLASSIFICATION.slice();
      }
    }
    return { round: round, name: fields[1], dates: dates, winners: fields.slice(2), source: link, classification: classification };
  });
}

function archiveDates(year: number, dates: string): string {
  const parts = dates.split('/');
  const start = parts[0].length === 10 ? parts[0] : `${year}-${parts[0]}`;
  if (!parts[1]) { return start; }
  const end = parts[1].length === 2 ? `${start.slice(0, 8)}${parts[1]}` : `${year}-${parts[1]}`;
  return `${start} – ${end}`;
}

function book(title: string, source: string, data: string[]): ArchiveBook {
  return { title: title, source: source, rows: data.map((line: string, index: number): ArchiveStanding => {
    const fields = line.split('|');
    return { position: index + 1, name: fields[0], points: Number(fields[1]), subtitle: fields[2] };
  }) };
}

export class RacingArchive {
  static f1CalendarYears(now: number): number[] {
    // Same upper bound as the backend: UTC year + 1. Do not keep an extra 2028 floor.
    const lastYear = Math.min(2100, new Date(now).getUTCFullYear() + 1);
    const choices: number[] = [];
    for (let year = 2027; year <= lastYear; year++) { choices.push(year); }
    return choices;
  }

  static notStarted(date: string, now: number): boolean {
    // A calendar date alone only proves the season is still upcoming before that day starts anywhere.
    const firstPossibleStart = Date.parse(`${date.slice(0, 10)}T00:00:00+14:00`);
    return Number.isFinite(firstPossibleStart) && now < firstPossibleStart;
  }

  static upcoming(series: ArchiveSeries): ArchiveRound[] {
    switch (series) {
      case 'F1': return makeRounds(series, 2027, NEXT_F1, F1_2027);
      case 'F2': return makeRounds(series, 2027, NEXT_JUNIOR.concat([
        '09-24/26|阿塞拜疆 · 巴库', '10-01/03|土耳其 · 伊斯坦布尔', '10-29/31|墨西哥城',
        '12-03/05|卡塔尔 · 卢赛尔', '12-10/12|阿布扎比 · 亚斯码头'
      ]), JUNIOR_2027);
      case 'F3': return makeRounds(series, 2027, NEXT_JUNIOR.concat(['10-01/03|土耳其 · 伊斯坦布尔']), JUNIOR_2027);
      case 'WEC': return makeRounds(series, 2027, NEXT_WEC, WEC_2027);
      case 'FE': return makeRounds(series, 2027, NEXT_FE, FE_2027);
      case 'IndyCar': return makeRounds(series, 2027, NEXT_INDY, INDY_2027);
    }
  }

  static publishedF1Weekends(): RaceWeekend[] {
    return RacingArchive.upcoming('F1').map((round: ArchiveRound): RaceWeekend => {
      const title = round.name.replace(/（.*?）/g, '').split(' · ').pop() || round.name;
      const venue = F1_VENUES[title] || ['', title];
      const season = Number(round.dates.slice(0, 4));
      return { id: season + '-' + round.round, name: title + '站', country: venue[1], circuit: title,
        circuitId: venue[0], date: round.dates.slice(-10), season: season, round: round.round,
        startAtUtc: round.startAtUtc || '', sessions: round.sessions || [], status: 'scheduled' };
    });
  }

  static previous(series: RegionalSeries): ArchiveRound[] {
    switch (series) {
      case 'WEC': return makeRounds(series, 2026, LAST_WEC, WEC_2026);
      case 'FE': return makeRounds(series, 2026, LAST_FE, FE_RESULTS);
      case 'IndyCar': return makeRounds(series, 2026, LAST_INDY, INDY_2026);
    }
  }

  static juniorWinners(series: 'F2' | 'F3', season: number, round: number): string[] {
    if (season !== 2026) { return []; }
    const names = (series === 'F2' ? F2_WINNERS : F3_WINNERS)[round - 1]?.split('|') || [];
    return names.map((name: string, index: number): string =>
      `${index === 0 ? '冲刺赛' : names.length === 3 ? `主赛 ${index}` : '主赛'} · ${name}`);
  }

  static standings(series: RegionalSeries): ArchiveBook[] {
    switch (series) {
      case 'WEC': return [
        book('Hypercar 车手', WEC_2026, [
          'Hartley / Hirakawa / Buemi|115|#8 Toyota Racing', 'Kobayashi / Conway / de Vries|97|#7 Toyota Racing',
          'Magnussen / Marciello|85|#15 BMW M Team WRT', 'Bamber / Bourdais|81|#38 Cadillac Hertz Team JOTA',
          'Rast / Frijns|81|#20 BMW M Team WRT', 'Dries Vanthoor|79|#15 BMW M Team WRT',
          'Jack Aitken|77|#38 Cadillac Hertz Team JOTA', 'Pier Guidi / Giovinazzi / Calado|74|#51 Ferrari AF Corse',
          'Fuoco / Molina / Nielsen|72|#50 Ferrari AF Corse', 'Sheldon van der Linde|71|#20 BMW M Team WRT'
        ]),
        book('Hypercar 厂商', WEC_2026, [
          'Toyota|215', 'BMW|172', 'Ferrari|150', 'Cadillac|143', 'Alpine|122', 'Aston Martin|58', 'Peugeot|42', 'Genesis|14'
        ]),
        book('LMGT3 车手', WEC_2026, [
          'Jonny Edgar|107|#33 TF Sport', 'Nicky Catsburg|103|#33 TF Sport',
          'Pera / Lietz / Shahin|99|#92 The Bend Manthey', 'Ben Keating|85|#33 TF Sport',
          'McIntosh / Harper / Thompson|78|#69 Team WRT', 'Eastwood / Dempsey / Yoluç|70|#34 Racing Team Turkey by TF',
          'Gray Newell / Jonny Adam|69|#23 Heart of Racing Team', 'Rovera / Hériau / Mann|68|#21 Vista AF Corse',
          'Eduardo Barrichello|66|#23 Heart of Racing Team', 'James / Drudi / Robichon|64|#27 Heart of Racing Team'
        ]),
        book('LMGT3 车队', WEC_2026, [
          'TF Sport|107|#33', 'The Bend Manthey|99|#92', 'Team WRT|78|#69', 'Racing Team Turkey by TF|70|#34',
          'Heart of Racing Team|69|#23', 'Vista AF Corse|68|#21', 'Heart of Racing Team|64|#27',
          'Manthey DK Engineering|64|#91', 'Garage 59|57|#10', 'Team WRT|48|#32', 'Akkodis ASP Team|41|#78',
          'Akkodis ASP Team|38|#87', 'Iron Lynx|31|#61', 'Garage 59|22|#58', 'Iron Lynx|18|#79',
          'Proton Competition|16|#88', 'Vista AF Corse|13|#54', 'Proton Competition|13|#77'
        ])
      ];
      case 'FE': return [
        book('车手', FE_RESULTS + '&tab=drivers', [
          'Pascal Wehrlein|169|Porsche', 'Jake Dennis|164|Andretti', 'Mitch Evans|160|Jaguar', 'Oliver Rowland|137|Nissan',
          'Edoardo Mortara|137|Mahindra', 'António Félix da Costa|128|Jaguar', 'Nyck de Vries|115|Mahindra',
          'Nick Cassidy|114|Citroën', 'Nico Müller|102|Porsche', 'Sébastien Buemi|97|Envision', 'Taylor Barnard|68|DS Penske',
          'Jean-Éric Vergne|68|Citroën', 'Josep Maria Martí|66|Cupra Kiro', 'Felipe Drugovich|65|Andretti',
          'Dan Ticktum|62|Cupra Kiro', 'Joel Eriksson|55|Envision', 'Lucas di Grassi|32|Lola Yamaha ABT',
          'Maximilian Günther|23|DS Penske', 'Norman Nato|20|Nissan', 'Zane Maloney|3|Lola Yamaha ABT'
        ]),
        book('车队', FE_RESULTS + '&tab=teams', [
          'Jaguar TCS Racing|288', 'Porsche Formula E Team|271', 'Mahindra Racing|252', 'Andretti Formula E|229',
          'Citroën Racing|182', 'Nissan Formula E Team|157', 'Envision Racing|152', 'Cupra Kiro|128',
          'DS Penske|91', 'Lola Yamaha ABT Formula E Team|35'
        ]),
        book('厂商', FE_RESULTS + '&tab=manufacturers', [
          'Porsche|498', 'Jaguar|400', 'Stellantis|292', 'Mahindra Racing|251', 'Nissan|189', 'Lola|85'
        ])
      ];
      case 'IndyCar': return [book('车手', 'https://www.indycar.com/standings/2026', [
        'Alex Palou|631|Chip Ganassi Racing', 'Kyle Kirkwood|545|Andretti Global', 'Christian Lundgaard|535|Arrow McLaren',
        'Pato O’Ward|522|Arrow McLaren', 'David Malukas|514|Team Penske', 'Scott McLaughlin|482|Team Penske'
      ]), book('引擎厂商', 'https://www.indycar.com/standings?standings=enginemanufacturer', [
        'Honda|1571', 'Chevrolet|1216'
      ])];
    }
  }
}
