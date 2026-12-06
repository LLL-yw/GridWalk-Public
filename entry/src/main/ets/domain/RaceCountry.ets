import { roundName } from '../data/RoundNames';

// A venue's ISO 3166-1 territory can differ from the Grand Prix title.
// Historical sponsor names resolve through the same dated station directory as the calendar.
const venues: Record<string, string> = {
  'AE': '阿布扎比|亚斯码头|abu dhabi|yas marina',
  'AR': '布宜诺斯艾利斯|加尔韦斯|buenos aires|galvez',
  'AT': '施皮尔贝格|采尔特韦格|泽尔特韦格|红牛环|spielberg|zeltweg|red bull ring',
  'AU': '墨尔本|阿德莱德|阿尔伯特公园|melbourne|adelaide|albert park',
  'AZ': '巴库|baku',
  'BE': '斯帕|佐尔德|尼韦勒|spa|spa francorchamps|zolder|nivelles',
  'BH': '巴林|萨基尔|bahrain|sakhir',
  'BR': '圣保罗|里约热内卢|英特拉格斯|sao paulo|sao paolo|interlagos|carlos pace|nelson piquet|jacarepagua',
  'CA': '万锦|多伦多|埃德蒙顿|莫斯波特|蒙特朗布朗|蒙特利尔|维伦纽夫|markham|toronto|edmonton|mosport|mont tremblant|montreal|villeneuve|canadian tire motorsport',
  'CH': '苏黎世|伯尔尼|布雷姆加滕|zurich|bern|bremgarten',
  'CL': '圣地亚哥|santiago',
  'CN': '北京|上海|三亚|武汉|beijing|shanghai|sanya|wuhan',
  'DE': '柏林|纽博格林|霍肯海姆|霍根海姆|阿武斯|berlin|tempelhof|nurburgring|hockenheimring|avus',
  'ES': '巴塞罗那|马德里|瓦伦西亚|赫雷斯|哈拉马|佩德拉尔贝斯|蒙锥克|barcelona|madrid|valencia|jerez|madring|jarama|pedralbes|montjuic|catalunya',
  'FR': '勒芒|巴黎|第戎|鲁昂|兰斯|克莱蒙费朗|保罗·里卡尔|马尼库尔|le mans|la sarthe|bugatti|paris|dijon|rouen|reims|clermont ferrand|charade|paul ricard|le castellet|magny cours',
  'GB': '银石|伦敦|安特里|艾因特里|多宁顿|布兰兹哈奇|silverstone|london|aintree|donington|brands hatch',
  'HK': '香港|hong kong',
  'HU': '布达佩斯|匈牙利|budapest|hungaroring',
  'ID': '雅加达|jakarta',
  'IN': '印度站|海得拉巴|佛陀|hyderabad|buddh',
  'IT': '伊莫拉|蒙扎|穆杰罗|米萨诺|罗马|佩斯卡拉|imola|monza|mugello|misano|rome|pescara|enzo e dino ferrari',
  'JP': '铃鹿|东京|富士|英田|茂木|suzuka|tokyo|fuji|aida|okayama|motegi',
  'KR': '首尔|灵岩|seoul|yeongam|korea international',
  'MA': '马拉喀什|卡萨布兰卡|艾因迪亚卜|marrakesh|marrakech|casablanca|ain diab',
  'MC': '摩纳哥|蒙特卡洛|monaco|monte carlo',
  'MX': '墨西哥城|普埃布拉|罗德里格斯兄弟|mexico city|hermanos rodriguez|puebla',
  'MY': '布城|雪邦|putrajaya|sepang',
  'NL': '赞德沃特|zandvoort',
  'PT': '里斯本|波尔蒂芒|埃斯托里尔|波尔图|博阿维斯塔|蒙桑托|portimao|algarve|estoril|porto|boavista|monsanto',
  'QA': '卢赛尔|洛赛尔|卡塔尔|lusail|losail',
  'RU': '索契|莫斯科|sochi|sirius|moscow',
  'SA': '吉达|德拉伊耶|迪里耶|jeddah|diriyah',
  'SE': '安德斯托普|anderstorp',
  'SG': '新加坡|滨海湾|singapore|marina bay',
  'TR': '伊斯坦布尔|istanbul',
  'US': '印地500|印第安纳波利斯|亚特兰大|丰塔纳|休斯敦|俄亥俄中部|华盛顿|圣彼得堡|圣彼得斯堡|圣路易斯|埃尔克哈特湖|堪萨斯|夏洛特|多佛|奥兰多|奥斯汀|密尔沃基|密歇根|巴尔的摩|底特律|得克萨斯|拉斯维加斯|拿撒勒|新奥尔良|新罕布什尔|沃特金斯格伦|波特兰|波科诺|派克峰|瑟马尔|索诺马|纳什维尔|纽约|肯塔基|艾奥瓦|芝加哥|菲尼克斯|凤凰城|蒙特雷|赛百灵|达拉斯|迈阿密|里士满|里弗赛德|长滩|阿灵顿|霍姆斯特德|麦迪逊|拉古纳塞卡|巴伯|孤星勒芒|美洲赛道|indianapolis|long beach|phoenix|miami|austin|circuit of the americas|lone star le mans|sebring|las vegas|caesars palace|watkins glen|detroit|riverside|fair park|dallas|portland|road america|mid ohio|new york|barber|laguna seca|st petersburg',
  'UY': '埃斯特角城|埃斯特角|punta del este',
  'ZA': '东伦敦|开普敦|卡亚拉米|east london|cape town|kyalami|prince george circuit'
};

const countryNames: Record<string, string> = {
  'AE': '阿联酋|阿拉伯联合酋长国|united arab emirates|uae', 'AR': '阿根廷|argentina', 'AT': '奥地利|austria',
  'AU': '澳大利亚|australia', 'AZ': '阿塞拜疆|azerbaijan', 'BE': '比利时|belgium', 'BH': '巴林|bahrain',
  'BR': '巴西|brazil|brasil', 'CA': '加拿大|canada', 'CH': '瑞士|switzerland', 'CL': '智利|chile',
  'CN': '中国|china', 'DE': '德国|germany', 'ES': '西班牙|spain', 'FR': '法国|france',
  'GB': '英国|united kingdom|great britain|uk', 'HK': '中国香港|香港|hong kong', 'HU': '匈牙利|hungary',
  'ID': '印度尼西亚|印尼|indonesia', 'IN': '印度|india', 'IT': '意大利|italy', 'JP': '日本|japan',
  'KR': '韩国|south korea|korea', 'MA': '摩洛哥|morocco', 'MC': '摩纳哥|monaco', 'MX': '墨西哥|mexico',
  'MY': '马来西亚|malaysia', 'NL': '荷兰|netherlands', 'PT': '葡萄牙|portugal', 'QA': '卡塔尔|qatar',
  'RU': '俄罗斯|russia', 'SA': '沙特|沙特阿拉伯|saudi arabia', 'SE': '瑞典|sweden', 'SG': '新加坡|singapore',
  'TR': '土耳其|turkey|turkiye', 'US': '美国|united states|united states of america|usa',
  'UY': '乌拉圭|uruguay', 'ZA': '南非|south africa'
};

function normalizePlace(value: string): string {
  return value.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9\u3400-\u9fff]+/g, ' ').trim();
}

function placeIndex(groups: Record<string, string>): Map<string, string> {
  const index = new Map<string, string>();
  Object.keys(groups).forEach((code: string): void => {
    groups[code].split('|').forEach((name: string): void => { index.set(normalizePlace(name), code); });
  });
  return index;
}

const placeCodes = placeIndex(venues);
const placeNames = Array.from(placeCodes.keys()).sort((a: string, b: string): number => b.length - a.length);
const venuePattern = new RegExp(placeNames.map((name: string): string =>
  /[\u3400-\u9fff]/.test(name) ? name : '\\b' + name + '\\b').join('|'));
const countryCodes = placeIndex(countryNames);
// F1DB's circuit.countryId for the European, Swiss, Luxembourg, Pacific and San Marino GPs.
// These keys also resolve translated event names when a legacy calendar omits the circuit.
const titledRounds: Record<string, string> = {
  'GB': '1983:14 1985:14 1993:3',
  'DE': '1984:15 1995:14 1996:4 1997:15 1998:15 1999:14 2000:6 2001:9 2002:9 2003:9 2004:7 2005:7 2006:5 2007:10',
  'ES': '1994:14 1997:17 2008:12 2009:11 2010:9 2011:8 2012:8',
  'AZ': '2016:8',
  'CH': '1950:4 1951:1 1952:1 1953:8 1954:7',
  'FR': '1982:14',
  'JP': '1994:2 1995:15',
  'IT': '1981:4 1982:4 1983:4 1984:4 1985:3 1986:3 1987:2 1988:2 1989:2 1990:3 1991:3 1992:5 1993:4 ' +
    '1994:3 1995:3 1996:5 1997:4 1998:4 1999:3 2000:3 2001:4 2002:4 2003:4 2004:4 2005:4 2006:4'
};
const titledHosts = new Map<string, string>();
Object.keys(titledRounds).forEach((code: string): void => {
  titledRounds[code].split(' ').forEach((key: string): void => { titledHosts.set('f1:' + key, code); });
});
const isoCountries = new Set<string>((
  'AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ ' +
  'CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR ' +
  'GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP ' +
  'KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS ' +
  'MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU ' +
  'RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA ' +
  'UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW').split(' '));

function venueCode(text: string): string {
  if (!text) { return ''; }
  const place = normalizePlace(text);
  const exact = placeCodes.get(place);
  if (exact) { return exact; }
  const match = venuePattern.exec(place);
  return match ? placeCodes.get(match[0]) || '' : '';
}

export function raceCountryCode(eventKey: string, title: string, circuit: string, country: string = ''): string {
  const venue = venueCode(circuit);
  if (venue) { return venue; }
  const datedHost = titledHosts.get(eventKey.toLowerCase().replace(':round:', ':'));
  if (datedHost) { return datedHost; }
  const iso = country.trim().toUpperCase();
  const declared = isoCountries.has(iso) ? iso : countryCodes.get(normalizePlace(country));
  if (declared) { return declared; }
  // The 2024 Thermal Club exhibition's result names identify only the prize and heat.
  if (/^indycar:2024:5456(?:$|:)/i.test(eventKey)) { return 'US'; }
  if (/^fe:/i.test(eventKey) && /swiss e[ -]?prix|瑞士电动大奖赛/i.test(title)) { return 'CH'; }
  const dated = roundName(title, eventKey);
  if (dated === '伯明翰站' && eventKey.toLowerCase().startsWith('indycar:')) { return 'US'; }
  return venueCode(dated) || venueCode(title) || countryCodes.get(normalizePlace(circuit)) ||
    countryCodes.get(normalizePlace(title)) || '';
}

export function raceCountryFlag(eventKey: string, title: string, circuit: string, country: string = ''): string {
  const code = raceCountryCode(eventKey, title, circuit, country);
  return code ? String.fromCodePoint(0x1f1e6 + code.charCodeAt(0) - 65, 0x1f1e6 + code.charCodeAt(1) - 65) : '';
}
