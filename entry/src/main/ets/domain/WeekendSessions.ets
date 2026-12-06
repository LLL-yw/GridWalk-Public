import { DisplayTime } from '../common/DisplayTime';

export interface WeekendSlot {
  key: string;
  label: string;
  detail?: string;
  dateNumber?: string;
  weekday?: string;
  startAtUtc?: string;
  calendarDate?: string;
  note?: string;
  statusText?: string;
  cancelled?: boolean;
  reminder?: string;
  resultKey?: string;
}
export interface SessionIdentity { key: string; label: string; calendarDate?: string; startAtUtc?: string; }

function withCalendarDate(slot: WeekendSlot, date?: string, sheetStart?: string, zone: string = ''): WeekendSlot {
  if (sheetStart && !slot.startAtUtc && !slot.cancelled) {
    const clock = DisplayTime.format(sheetStart, zone).split(' ');
    if (clock.length === 2) {
      slot.startAtUtc = sheetStart;
      slot.dateNumber = clock[0].split('/')[1];
      slot.weekday = DisplayTime.weekday(sheetStart, zone);
      slot.detail = clock[1];
    }
  }
  if (!date || !/^\d{4}-\d{2}-\d{2}$/.test(date)) { return slot; }
  const day = new Date(date + 'T12:00:00Z');
  if (!Number.isFinite(day.getTime()) || day.toISOString().slice(0,10) !== date) { return slot; }
  slot.calendarDate = date;
  if (!slot.startAtUtc && !slot.dateNumber) {
    slot.dateNumber = date.slice(-2);
    slot.weekday = '周' + '日一二三四五六'.charAt(day.getUTCDay());
    slot.detail = slot.detail || date;
  }
  return slot;
}

function practiceDay(text: string): string {
  if (text.includes('pole day')) { return '杆位日'; }
  if (text.includes('bump day')) { return '淘汰日'; }
  if (text.includes('fast friday')) { return '极速星期五'; }
  const numbers = ['one','two','three','four','five','six','seven','eight','nine','ten','eleven','twelve'];
  const day = text.match(/\bday\s+([a-z]+|\d+)\b/);
  if (day) {
    const n = Number(day[1]) || numbers.indexOf(day[1]) + 1;
    if (n > 0) { return '第 ' + n + ' 天'; }
  }
  const days = ['monday','tuesday','wednesday','thursday','friday','saturday','sunday'];
  const weekday = days.findIndex(d => text.includes(d));
  return weekday < 0 ? '' : '周' + '一二三四五六日'.charAt(weekday);
}

// Localize the published title without changing the source ID used for updates.
export function sessionTitle(value: string): string {
  const raw = value.trim();
  if (!raw || !/[a-z]/i.test(raw) || /[\u3400-\u9fff]/.test(raw)) { return raw; }
  const text = raw.toLowerCase().replace(/[_-]+/g, ' ').replace(/\s+/g, ' ').trim();
  const category = (text.match(/\b(hypercar|lmgt3|lmp2|lmp1|lmgte pro|lmgte am)\b/g) || []).join(' / ').toUpperCase();
  const group = text.match(/\bgroup\s*([a-z0-9]+)\b/);
  const suffix = (category ? ' · ' + category : '') + (group ? ' · 第 ' + group[1].toUpperCase() + ' 组' : '');
  const openTest = text.match(/^open test(?: session)?(?: (\d+))?$/);
  if (openTest) { return '公开测试' + (openTest[1] ? ' ' + openTest[1] : ''); }
  if (/^rop\s*(?:\/|and|&)?\s*refreshers?$/.test(text)) { return '新秀适应与老将复训'; }
  if (/warm\s*up/.test(text)) { return (/final/.test(text) ? '最后热身赛' : '热身赛') + suffix; }
  if (/^hyperpole/.test(text)) { return '超级杆位赛' + (text.match(/hyperpole\s*(\d+)/)?.[1] ? ' ' + text.match(/hyperpole\s*(\d+)/)![1] : '') + suffix; }
  if (/^super\s*pole(?: session)?(?: \d+)?$/.test(text)) { return '超级杆位赛' + suffix; }
  if (/sprint qualifying|sprint shootout/.test(text)) { return '冲刺排位赛'; }
  if (/qualif|^quali$/.test(text) && !/non qualifying/.test(text)) {
    let label = '排位赛';
    const practice = text.match(/qualifying practice(?: session)?\s*(\d+)?/);
    if (practice) { label = '排位练习赛' + (practice[1] ? ' ' + practice[1] : ''); }
    if (/after hyperpole/.test(text)) { label += ' · 超级杆位赛后总成绩'; }
    const round = text.match(/round (\d+)/);
    if (round) { label += ' · 第 ' + round[1] + ' 轮'; }
    const part = text.match(/(?:race|day) (\d+)/);
    if (part) { label += (text.includes('day ') ? ' · 第 ' + part[1] + ' 天' : ' · 第 ' + part[1] + ' 场'); }
    if (/fast (6|six)/.test(text)) { label += ' · 六强决赛'; }
    if (/(?:top|fast) (?:9|nine)\b/.test(text)) { label += ' · 九强'; }
    const positions = raw.match(/\b(?:positions?\s*|p)(\d+)\s*[-–]\s*(\d+)\b/i);
    if (positions) { label += ' · 第 ' + positions[1] + '–' + positions[2] + ' 位'; }
    if (text.includes('combined')) { label += ' · 综合成绩'; }
    if (text.includes('last row')) { label += ' · 最后一排'; }
    if (text.includes('bump')) { label += ' · 淘汰日'; }
    if (text.includes('pole day')) { label += ' · 杆位日'; }
    if (/top 12/.test(text)) { label += ' · 十二强'; }
    if (/last chance/.test(text)) { label += ' · 最后机会'; }
    if (/all cars/.test(text)) { label += ' · 全组'; }
    return label + suffix;
  }
  if (/practic|^fp\s*\d+$/.test(text)) {
    const count = text.match(/(?:practice(?: session)?|fp)\s*(\d{1,2})(?!\d|-)/);
    const words = ['one','two','three','first','second','third'];
    const ordinal = text.match(/\b(?:practice (?:session )?(one|two|three)|(first|second|third) practice)\b/);
    const numbered = text.match(/\b(\d{1,2})(?:st|nd|rd|th) practice\b/);
    const number = count?.[1] || numbered?.[1] || (ordinal ? String(words.indexOf(ordinal[1] || ordinal[2]) % 3 + 1) : '');
    let label = /final|carb day/.test(text) ? '最后练习赛' : /pit stop/.test(text) ? '进站练习赛' :
      /rookie/.test(text) ? '新秀练习赛' : /test/.test(text) ? '测试日练习赛' : '练习赛';
    if (number) { label += ' ' + number; }
    const day = practiceDay(text);
    if (day) { label += ' · ' + day; }
    if (/morning|\bam\b/.test(text)) { label += ' · 上午'; }
    if (/afternoon|\bpm\b/.test(text)) { label += ' · 下午'; }
    if (/all cars/.test(text)) { label += ' · 全组'; }
    return label + suffix;
  }
  const race = text.match(/^(feature race|sprint race|sprint|races?|heat)(?: (\d+|i|ii))?$/);
  if (race) {
    return (race[1] === 'feature race' ? '主赛' : race[1].startsWith('sprint') ? '冲刺赛' :
      race[1] === 'heat' ? '预赛' : '正赛') + (race[2] ? ' ' + race[2].toUpperCase() : '');
  }
  return raw;
}

function canonical(value: string): string {
  const key = value.toLowerCase().replace(/^archive-/, '').replace(/^\d{4}-\d+-/, '').trim();
  if (key === 'sq' || key === '冲刺排位' || key === '冲刺排位赛' || key === '冲刺枪位赛') { return 'sprint-qualifying'; }
  if (/^(?:warm[ -]?up|热身赛)$/.test(key)) { return 'warmup'; }
  if (key === 'quali') { return 'qualifying'; }
  if (key === '冲刺赛') { return 'sprint'; }
  const practice = key.match(/^(?:fp|practice|free-practice|practice-|free-practice-|练习赛|自由练习赛|练习)\s*([1234])$/);
  if (practice) { return 'fp' + practice[1]; }
  const cn = key.match(/^第([一二三四])节练习(?:赛)?$/);
  if (cn) { return 'fp' + ('一二三四'.indexOf(cn[1]) + 1); }
  return key.replace(/\s+/g, '').replace(/^正赛$/, 'race').replace(/^排位赛$/, 'qualifying')
    .replace(/^(?:练习赛|freepractice)$/, 'practice').replace(/^冲刺排位赛$/, 'sprint-qualifying');
}

export function weekendSlots(schedule: WeekendSlot[], sheets: SessionIdentity[], series: string = '', zone: string = ''): WeekendSlot[] {
  const used = new Set<string>();
  const warmups = new Set<string>();
  const rows = schedule.filter((slot: WeekendSlot): boolean => {
    if (canonical(sessionTitle(slot.label)) !== 'warmup') { return true; }
    const time = slot.startAtUtc || [slot.dateNumber,slot.detail].filter(v => !!v).join(' ');
    if (!time) { return true; }
    if (warmups.has(time)) { return false; }
    warmups.add(time);
    return true;
  }).map((slot: WeekendSlot): WeekendSlot => {
    const candidates = sheets.filter((t: SessionIdentity): boolean => !used.has(t.key));
    const exact = candidates.find((t: SessionIdentity): boolean => t.key === slot.key || t.key === 'archive-' + slot.key);
    const matches = candidates.filter((t: SessionIdentity): boolean =>
      canonical(slot.key) === canonical(t.key) || canonical(sessionTitle(slot.label)) === canonical(sessionTitle(t.label)) ||
      canonical(slot.label) === canonical(t.key));
    const table = exact || (matches.length === 1 ? matches[0] : undefined);
    if (table) { used.add(table.key); }
    return withCalendarDate({ key: slot.key, label: sessionTitle(slot.label), detail: slot.detail, cancelled: slot.cancelled,
      dateNumber: slot.dateNumber, weekday: slot.weekday, startAtUtc: slot.startAtUtc, note: slot.note, statusText: slot.statusText,
      reminder: slot.reminder, resultKey: slot.cancelled ? undefined : table?.key }, slot.calendarDate || table?.calendarDate,
      !slot.calendarDate || !table?.calendarDate || slot.calendarDate === table.calendarDate ? table?.startAtUtc : undefined, zone);
  });
  for (const sheet of sheets) {
    if (used.has(sheet.key)) { continue; }
    const slot = withCalendarDate({ key: 'result:' + sheet.key, label: sessionTitle(sheet.label), resultKey: sheet.key },
      sheet.calendarDate, sheet.startAtUtc, zone);
    // A combined qualifying classification follows its individual stages even if no overall start was published.
    const beforeRace = sheet.key === 'qualifying' || (!slot.calendarDate && series === 'F1' &&
      /^(free-practice-\d|pre-qualifying|qualifying-[12]|sprint(?:-qualifying)?)$/.test(sheet.key));
    const race = beforeRace ? rows.findIndex(row => canonical(row.label) === 'race') : -1;
    if (race >= 0) { rows.splice(race, 0, slot); } else { rows.push(slot); }
  }
  // A date printed on a classification is local to the event and has no clock or UTC offset.
  const dated = rows.filter(slot => !!slot.calendarDate).sort((a,b): number => a.calendarDate!.localeCompare(b.calendarDate!));
  let dateIndex = 0;
  const ordered = rows.map(slot => slot.calendarDate ? dated[dateIndex++] : slot);
  const known = ordered.filter(slot => Number.isFinite(Date.parse(slot.startAtUtc || '')))
    .sort((a: WeekendSlot,b: WeekendSlot): number => Date.parse(a.startAtUtc!) - Date.parse(b.startAtUtc!));
  let cursor = 0;
  return ordered.map(slot => Number.isFinite(Date.parse(slot.startAtUtc || '')) ? known[cursor++] : slot);
}
