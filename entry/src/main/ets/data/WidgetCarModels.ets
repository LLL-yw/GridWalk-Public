// Short chassis names for decorative type. Keys are scoped to the championship and ending year.
// F1 team chassis fields: https://www.formula1.com/en/teams
const f1: Record<string, string> = {
  'mercedes': 'W17', 'ferrari': 'SF-26', 'red_bull': 'RB22', 'mclaren': 'MCL40', 'rb': 'VCARB 03',
  'alpine': 'A526', 'haas': 'VF-26', 'audi': 'R26', 'williams': 'FW48', 'aston_martin': 'AMR26', 'cadillac': 'MAC-26'
};
// WEC Monza Hypercar entry list: https://www.fiawec.com/fr/race/document/download/2847
const hypercars: Record<string, string> = {
  'toyota': 'TR010', 'bmw': 'M Hybrid V8', 'ferrari': '499P', 'cadillac': 'V-Series.R',
  'alpine': 'A424', 'astonmartin': 'Valkyrie', 'peugeot': '9X8', 'genesis': 'GMR-001', 'afcorse': '499P'
};
// FIA Formula E official entry lists, Valencia season 12 and Jarama season 13.
const fe12: Record<string, string> = {
  'jaguar': 'I-TYPE 7', 'envision': 'I-TYPE 7', 'porsche': '99X', 'andretti': '99X', 'cupra': '99X WCG3',
  'nissan': 'e-4ORCE 05', 'mahindra': 'M12Electro', 'lola': 'T001', 'citroen': 'ë-CX', 'dspenske': 'E-TENSE FE25'
};
const fe13: Record<string, string> = {
  'jaguar': 'I-TYPE 08', 'envision': 'I-TYPE 08', 'fortescue': 'I-TYPE 08', 'porsche': '975 RSE',
  'cupra': '975 RSE', 'fusion': '975 RSE', 'opel': 'GSE 27FE', 'lola': 'T004', 'mahindra': 'M13Electro',
  'nissan': 'e-4ORCE 06', 'andretti': 'e-4ORCE 06', 'citroen': 'ë-CX'
};

export function widgetCarModel(series: string, year: number, id: string, name: string, photo: string, group: string): string {
  if (series === 'F1') { return year === 2026 ? f1[id] || '' : ''; }
  const normal = (s: string): string => s.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]/g, '');
  if (series === 'WEC') {
    if (year !== 2026 || (group && group.toUpperCase() !== 'HYPERCAR')) { return ''; }
    const team = normal(name);
    const match = Object.keys(hypercars).find((brand: string): boolean => team.includes(brand));
    return match ? hypercars[match] : '';
  }
  if (series !== 'FE' || (year !== 2026 && year !== 2027)) { return ''; }
  const models = year === 2026 ? fe12 : fe13;
  const entrant = normal(photo.startsWith('fe-') ? photo.slice(3) : name);
  const match = Object.keys(models).find((team: string): boolean => entrant.includes(team));
  return match ? models[match] : '';
}

// The original photos face both ways. Frame the nose without reversing the livery.
const leftFacingProfiles: Set<string> = new Set([
  'fe-andrettiformulae', 'fe-citroenracing', 'fe-dspenske', 'fe-envisionracing',
  'fe-lolayamahaabtformulaeteam', 'fe-nissanformulaeteam', 'fe-porscheformulaeteam'
]);
export function carNoseOnLeft(photo: string): boolean {
  return photo.startsWith('f2-') || photo.startsWith('f3-') || leftFacingProfiles.has(photo);
}

// Keep leading zeroes: 06 and 6 can be different entries in a race.
export function cardNumberGlyphs(numbers: string[]): string[] {
  const valid: string[] = [];
  for (const value of numbers) {
    const number = value.trim();
    if (/^[0-9]{1,3}$/.test(number) && !valid.includes(number)) { valid.push(number); }
    if (valid.length === 2) { break; }
  }
  return valid.join(' ').split('');
}
