import { NameStyle } from '../domain/DisplayPreferences';

interface CircuitNames {
  id: string;
  aliases: string[];
  race: string;
  country: string;
  circuit: string;
}

// Presentation labels only. IDs, API names and saved selections remain unchanged.
// Geographic round names work across calendar years whose event titles change.
// These are common Chinese spellings, not claims of official translated trademarks.
const CIRCUIT_NAMES: CircuitNames[] = [
  { id: 'albert_park', aliases: ['melbourne'], race: '墨尔本站', country: '澳大利亚', circuit: '阿尔伯特公园赛道' },
  { id: 'bahrain', aliases: ['sakhir'], race: '巴林站', country: '巴林', circuit: '巴林国际赛道' },
  { id: 'shanghai', aliases: ['demo-shanghai'], race: '上海站', country: '中国', circuit: '上海国际赛车场' },
  { id: 'catalunya', aliases: ['barcelona'], race: '巴塞罗那站', country: '西班牙', circuit: '巴塞罗那加泰罗尼亚赛道' },
  { id: 'monaco', aliases: ['demo-monaco'], race: '摩纳哥站', country: '摩纳哥', circuit: '蒙特卡洛街道赛道' },
  { id: 'villeneuve', aliases: ['montreal'], race: '蒙特利尔站', country: '加拿大', circuit: '吉尔·维伦纽夫赛道' },
  { id: 'red_bull_ring', aliases: ['spielberg'], race: '奥地利站', country: '奥地利', circuit: '红牛环赛道' },
  { id: 'silverstone', aliases: ['demo-silverstone'], race: '银石站', country: '英国', circuit: '银石赛道' },
  { id: 'hungaroring', aliases: ['budapest'], race: '匈牙利站', country: '匈牙利', circuit: '匈牙利环赛道' },
  { id: 'spa', aliases: ['spa_francorchamps'], race: '斯帕站', country: '比利时', circuit: '斯帕弗朗科尔尚赛道' },
  { id: 'monza', aliases: [], race: '蒙扎站', country: '意大利', circuit: '蒙扎国家赛车场' },
  { id: 'marina_bay', aliases: ['singapore'], race: '新加坡站', country: '新加坡', circuit: '滨海湾街道赛道' },
  { id: 'suzuka', aliases: ['demo-suzuka'], race: '铃鹿站', country: '日本', circuit: '铃鹿赛道' },
  { id: 'americas', aliases: ['austin', 'cota', 'demo-austin'], race: '奥斯汀站', country: '美国', circuit: '美洲赛道' },
  { id: 'rodriguez', aliases: ['mexico', 'demo-mexico'], race: '墨西哥城站', country: '墨西哥', circuit: '罗德里格斯兄弟赛道' },
  { id: 'interlagos', aliases: ['sao_paulo'], race: '圣保罗站', country: '巴西', circuit: '英特拉格斯赛道' },
  { id: 'yas_marina', aliases: ['yas-marina', 'demo-yas-marina'], race: '阿布扎比站', country: '阿联酋', circuit: '亚斯码头赛道' },
  { id: 'zandvoort', aliases: [], race: '赞德沃特站', country: '荷兰', circuit: '赞德沃特赛道' },
  { id: 'jeddah', aliases: [], race: '吉达站', country: '沙特阿拉伯', circuit: '吉达滨海赛道' },
  { id: 'miami', aliases: [], race: '迈阿密站', country: '美国', circuit: '迈阿密国际赛道' },
  { id: 'losail', aliases: ['lusail', 'demo-lusail'], race: '卢赛尔站', country: '卡塔尔', circuit: '卢赛尔国际赛道' },
  { id: 'madring', aliases: ['madrid'], race: '马德里站', country: '西班牙', circuit: '马德里赛道' },
  { id: 'baku', aliases: [], race: '巴库站', country: '阿塞拜疆', circuit: '巴库城市赛道' },
  { id: 'vegas', aliases: ['las_vegas'], race: '拉斯维加斯站', country: '美国', circuit: '拉斯维加斯街道赛道' },
  { id: 'sepang', aliases: [], race: '雪邦站', country: '马来西亚', circuit: '雪邦国际赛道' },
  { id: 'imola', aliases: [], race: '伊莫拉站', country: '意大利', circuit: '恩佐与迪诺·法拉利赛车场' }
];

// Some English event titles use an adjective where a standalone place name needs a noun.
const COVER_PLACES: Map<string, string> = new Map<string, string>([
  ['Australian', 'Australia'], ['Austrian', 'Austria'], ['Belgian', 'Belgium'],
  ['Brazilian', 'Brazil'], ['British', 'Great Britain'], ['Canadian', 'Canada'],
  ['Chinese', 'China'], ['Dutch', 'Netherlands'], ['French', 'France'],
  ['German', 'Germany'], ['Hungarian', 'Hungary'], ['Italian', 'Italy'],
  ['Japanese', 'Japan'], ['Malaysian', 'Malaysia'], ['Mexican', 'Mexico'],
  ['Portuguese', 'Portugal'], ['Saudi Arabian', 'Saudi Arabia'], ['Spanish', 'Spain'],
  ['Turkish', 'Türkiye']
]);

export class F1Names {
  static coverPlace(eventName: string, country: string = ''): string {
    const title = eventName.trim().replace(/\s+\d{4}$/, '');
    const relocated = title.match(/([a-zÀ-ÿ]+)\s+Grand Prix in (.+)$/i);
    if (relocated) { return (COVER_PLACES.get(relocated[1]) || relocated[1]) + ' in ' + relocated[2]; }
    const suffix = title.match(/(?:Grand Prix|Gran Premio|Grande Prêmio)\s+(?:d['’]|de la Ciudad de |de |do )(.+)$/i);
    if (suffix) { return suffix[1]; }
    const place = title.replace(/\bGrand Prix\b/i, '').replace(/\s+/g, ' ').trim();
    if (/^Formula\s*1\b/i.test(place)) {
      const last = place.match(/\b(Abu Dhabi|Emilia Romagna|Las Vegas|United States|São Paulo|Mexico City|Saudi Arabian|[a-zÀ-ÿ]+)$/i);
      if (last) { return COVER_PLACES.get(last[1]) || last[1]; }
      if (country) { return country; }
    }
    return COVER_PLACES.get(place) || place || eventName.trim();
  }

  static driver(id: string, fallback: string, style: NameStyle = 'zh'): string {
    if (style === 'original') { return fallback; }
    switch (id) {
      case 'albon': return '阿尔本';
      case 'alonso': return '阿隆索';
      case 'antonelli': return '安东内利';
      case 'bearman': return '贝尔曼';
      case 'bortoleto': return '博托莱托';
      case 'bottas': return '博塔斯';
      case 'colapinto': return '科拉平托';
      case 'doohan': return '杜汉';
      case 'gasly': return '加斯利';
      case 'hadjar': return '哈贾尔';
      case 'hamilton': return '汉密尔顿';
      case 'hulkenberg': return '霍肯伯格';
      case 'lawson': return '劳森';
      case 'leclerc': return '勒克莱尔';
      case 'lindblad': return '林德布拉德';
      case 'max_verstappen':
      case 'verstappen': return '维斯塔潘';
      case 'norris': return '诺里斯';
      case 'ocon': return '奥康';
      case 'perez': return '佩雷兹';
      case 'piastri': return '皮亚斯特里';
      case 'russell': return '拉塞尔';
      case 'sainz': return '塞恩斯';
      case 'stroll': return '斯特罗尔';
      case 'tsunoda': return '角田裕毅';
      default: return fallback;
    }
  }

  static team(id: string, fallback: string, style: NameStyle = 'zh'): string {
    // Earlier releases persisted these display labels in card snapshots.
    switch (fallback) {
      case '阿尔派': return 'Alpine';
      case '阿斯顿·马丁': return 'Aston Martin';
      case '奥迪': return 'Audi';
      case '凯迪拉克': return 'Cadillac';
      case '法拉利': return 'Ferrari';
      case '哈斯': return 'Haas';
      case '迈凯伦': return 'McLaren';
      case '梅赛德斯': return 'Mercedes';
      case '红牛': return 'Red Bull';
      case '索伯': return 'Sauber';
      case '威廉姆斯': return 'Williams';
      case '红牛二队': return id === 'rb' ? 'RB F1 Team' : 'Racing Bulls';
      default: return fallback;
    }
  }

  static race(circuitId: string | undefined, fallback: string, style: NameStyle = 'zh'): string {
    if (style === 'original') { return fallback; }
    const names: CircuitNames | undefined = F1Names.findCircuit(circuitId);
    return names === undefined ? fallback : names.race;
  }

  static country(circuitId: string | undefined, fallback: string, style: NameStyle = 'zh'): string {
    if (style === 'original') { return fallback; }
    const names: CircuitNames | undefined = F1Names.findCircuit(circuitId);
    return names === undefined ? fallback : names.country;
  }

  static circuit(circuitId: string | undefined, fallback: string, style: NameStyle = 'zh'): string {
    if (style === 'original') { return fallback; }
    const names: CircuitNames | undefined = F1Names.findCircuit(circuitId);
    return names === undefined ? fallback : names.circuit;
  }

  private static findCircuit(id: string | undefined): CircuitNames | undefined {
    if (id === undefined || id.length === 0) { return undefined; }
    return CIRCUIT_NAMES.find((names: CircuitNames): boolean => names.id === id || names.aliases.includes(id));
  }
}
