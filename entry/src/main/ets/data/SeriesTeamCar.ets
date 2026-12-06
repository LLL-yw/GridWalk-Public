// Season and entry specific. Original source for each asset is recorded in tools/media/series-widget-car-sources.json.
const cars: Set<string> = new Set<string>([
  'f2-aixracing', 'f2-artgrandprix', 'f2-camposracing', 'f2-damslucasoil', 'f2-hitech', 'f2-invictaracing', 'f2-mpmotorsport', 'f2-premaracing',
  'f2-rodinmotorsport', 'f2-trident', 'f2-vanamersfoortracing', 'f3-aixracing', 'f3-artgrandprix', 'f3-camposracing', 'f3-damslucasoil', 'f3-hitech',
  'f3-mpmotorsport', 'f3-premaracing', 'f3-rodinmotorsport', 'f3-trident', 'f3-vanamersfoortracing', 'indycar-06', 'indycar-10', 'indycar-11',
  'indycar-12', 'indycar-14', 'indycar-15', 'indycar-18', 'indycar-19', 'indycar-2', 'indycar-20', 'indycar-21',
  'indycar-23', 'indycar-24', 'indycar-26', 'indycar-27', 'indycar-28', 'indycar-3', 'indycar-31', 'indycar-33',
  'indycar-4', 'indycar-45', 'indycar-47', 'indycar-5', 'indycar-51', 'indycar-6', 'indycar-60', 'indycar-66',
  'indycar-7', 'indycar-75', 'indycar-76', 'indycar-77', 'indycar-8', 'indycar-9', 'wec-007', 'wec-009',
  'wec-10', 'wec-12', 'wec-15', 'wec-17', 'wec-19', 'wec-20', 'wec-21', 'wec-23',
  'wec-27', 'wec-32', 'wec-33', 'wec-34', 'wec-35', 'wec-36', 'wec-38', 'wec-50',
  'wec-51', 'wec-54', 'wec-58', 'wec-61', 'wec-69', 'wec-7', 'wec-77', 'wec-78',
  'wec-79', 'wec-8', 'wec-83', 'wec-87', 'wec-88', 'wec-91', 'wec-92', 'wec-93',
  'wec-94', 'fe-jaguartcsracing', 'fe-nissanformulaeteam', 'fe-mahindraracing', 'fe-dspenske',
  'fe-andrettiformulae', 'fe-envisionracing', 'fe-citroenracing', 'fe-cuprakiro',
  'fe-lolayamahaabtformulaeteam', 'fe-porscheformulaeteam'
]);

export function seriesTeamCar(series: string, year: number, team: string, numbers: string[]): string {
  if (year !== 2026) { return ''; }
  const prefix = series.toLowerCase() + '-';
  for (const id of [team].concat(numbers)) {
    if (cars.has(prefix + id)) { return prefix + id; }
  }
  return '';
}

// Official November 2026 entry lists: fiaformula2.com/en/teams and fiaformula3.com/en/teams.
// A non-starter may be absent from every classified result at the last archived weekend.
const novemberLineups: Record<string, string[]> = {
  'f2-aixracing': ["E. Fittipaldi", "C. Shields"],
  'f2-artgrandprix': ["K. Maini", "T. Inthraphuvasak"],
  'f2-camposracing': ["N. Leon", "N. Tsolov"],
  'f2-damslucasoil': ["D. Beganovic", "R. Bilinski"],
  'f2-hitech': ["R. Miyata", "C. Herta"],
  'f2-invictaracing': ["R. Camara", "J. Dürksen"],
  'f2-mpmotorsport': ["G. Mini", "O. Goethe"],
  'f2-premaracing': ["S. Montoya", "M. Boya"],
  'f2-rodinmotorsport': ["M. Stenshorne", "A. Dunne"],
  'f2-trident': ["L. van Hoepen", "J. Bennett"],
  'f2-vanamersfoortracing': ["H. Yamakoshi", "R. Villagomez"],
  'f3-aixracing': ["R. Escotto", "Y. David", "F. Barrichello"],
  'f3-artgrandprix': ["T. Kato", "M. Gladysz", "K. Le"],
  'f3-camposracing': ["T. Naël", "U. Ugochukwu", "E. Rivera"],
  'f3-damslucasoil': ["N. Lacorte", "N. Bhirombhakdi", "G. Xie"],
  'f3-hitech': ["W. Shin", "F. Mclaughlin", "J. Nakamura"],
  'f3-mpmotorsport': ["M. Colnaghi", "T. Taponen", "A. Giusti"],
  'f3-premaracing': ["A. Powell", "J. Wharton", "J. Garfias"],
  'f3-rodinmotorsport': ["P. Clerot", "B. Badoer", "N. Maccagnani"],
  'f3-trident': ["N. Stromsted", "F. Slater", "M. De Palo"],
  'f3-vanamersfoortracing': ["H. Yamakoshi", "E. Deligny", "B. Del Pino"]
};

export function verifiedJuniorLineup(series: string, year: number, round: number, team: string): string[] {
  if (year !== 2026 || (series === 'F2' ? round !== 12 : series !== 'F3' || round !== 9)) { return []; }
  return novemberLineups[series.toLowerCase() + '-' + team] || [];
}

const carPaint: Record<string,string> = {
  'f2-aixracing': '#47B633',
  'f2-artgrandprix': '#495F79',
  'f2-camposracing': '#BEB6BF',
  'f2-damslucasoil': '#469BEA',
  'f2-hitech': '#858CA1',
  'f2-invictaracing': '#E3DD2F',
  'f2-mpmotorsport': '#F87E38',
  'f2-premaracing': '#E50100',
  'f2-rodinmotorsport': '#2F4F73',
  'f2-trident': '#353CAF',
  'f2-vanamersfoortracing': '#914F36',
  'f3-aixracing': '#239C32',
  'f3-artgrandprix': '#436188',
  'f3-camposracing': '#C4CEE1',
  'f3-damslucasoil': '#3A7CF1',
  'f3-hitech': '#CF3F46',
  'f3-mpmotorsport': '#F97E32',
  'f3-premaracing': '#EB2A32',
  'f3-rodinmotorsport': '#626A74',
  'f3-trident': '#3E45B1',
  'f3-vanamersfoortracing': '#AF532D',
  'indycar-06': '#255981',
  'indycar-10': '#D6B20E',
  'indycar-11': '#8E3E63',
  'indycar-12': '#D6434E',
  'indycar-14': '#30416B',
  'indycar-15': '#445DBB',
  'indycar-18': '#C59147',
  'indycar-19': '#79D587',
  'indycar-2': '#EBCB27',
  'indycar-20': '#E3D131',
  'indycar-21': '#BBAC1C',
  'indycar-23': '#363F71',
  'indycar-24': '#1AA40D',
  'indycar-26': '#C0C548',
  'indycar-27': '#0763B1',
  'indycar-28': '#D7702B',
  'indycar-3': '#BEA010',
  'indycar-31': '#594882',
  'indycar-33': '#BD394B',
  'indycar-4': '#2D8D4E',
  'indycar-45': '#447B32',
  'indycar-47': '#A51A23',
  'indycar-5': '#A4A2A0',
  'indycar-51': '#B49C99',
  'indycar-6': '#2872B2',
  'indycar-60': '#998E78',
  'indycar-66': '#A78E39',
  'indycar-7': '#D77418',
  'indycar-75': '#B22235',
  'indycar-76': '#1B9BBB',
  'indycar-77': '#9A423E',
  'indycar-8': '#18497E',
  'indycar-9': '#DC6932',
  'wec-007': '#2D655E',
  'wec-009': '#2D655E',
  'wec-10': '#D15E35',
  'wec-12': '#9B8A56',
  'wec-15': '#3A6890',
  'wec-17': '#AF5744',
  'wec-19': '#AD594A',
  'wec-20': '#86262B',
  'wec-21': '#BD2F3A',
  'wec-23': '#29557C',
  'wec-27': '#2A557C',
  'wec-32': '#CB6357',
  'wec-33': '#CEB340',
  'wec-34': '#8B3338',
  'wec-35': '#217597',
  'wec-36': '#237797',
  'wec-38': '#9B8B5C',
  'wec-50': '#901520',
  'wec-51': '#911721',
  'wec-54': '#BC3039',
  'wec-58': '#D05E38',
  'wec-61': '#919D45',
  'wec-69': '#979899',
  'wec-7': '#C4212C',
  'wec-77': '#3E66A8',
  'wec-78': '#565151',
  'wec-79': '#AE1D29',
  'wec-8': '#C3202B',
  'wec-83': '#BBA632',
  'wec-87': '#565151',
  'wec-88': '#3E66A7',
  'wec-91': '#D2CD35',
  'wec-92': '#AF753A',
  'wec-93': '#C73C45',
  'wec-94': '#C83B44'
};

const brandColors: Record<string, string> = {
  'jaguar': '#078B76', 'porsche': '#A88079', 'nissan': '#CF2940', 'mahindra': '#C22B42',
  'lola': '#3987C7', 'stellantis': '#577FC1', 'cupra': '#A46D50', 'envision': '#25A753',
  'andretti': '#C4474D', 'citroen': '#CB3B48', 'dspenske': '#AD9355', 'honda': '#C62640',
  'chevrolet': '#AD8949', 'alpine': '#477AAB', 'ferrari': '#D6223C', 'astonmartin': '#198374',
  'cadillac': '#AE894E', 'peugeot': '#9BBD46', 'toyota': '#C73040', 'bmw': '#387DAD', 'genesis': '#B57950'
};

export function teamCardColor(name: string): string {
  const key = name.toLowerCase().replace(/[^a-z0-9]/g, '');
  const brand = Object.keys(brandColors).find((b: string): boolean => key.includes(b));
  return brand ? brandColors[brand] : '';
}

export function driverCarColor(series: string, year: number, team: string, number: string): string {
  const id = seriesTeamCar(series, year, team.toLowerCase().replace(/[^a-z0-9]/g, ''), [number]);
  return carPaint[id] || (id.startsWith('fe-') ? teamCardColor(team) : '');
}
