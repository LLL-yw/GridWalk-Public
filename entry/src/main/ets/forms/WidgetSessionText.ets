/** Compact visual labels; full session strings remain in the accessible row text. */
export class WidgetSessionText {
  static teamLabel(series: string, name: string): string {
    if (series !== 'WEC' || name !== name.toUpperCase()) { return name; }
    const acronyms = ['BMW', 'TF', 'AF', 'WRT', 'DK', 'ASP', 'AMR', 'GR', 'GAZOO', 'USA', 'TDS', 'JMW', 'DCR', 'GT', 'GTE', 'LMP2', 'LMGT3', 'JOTA', 'ACO', "D'STATION"];
    return name.split(' ').map((word: string, i: number): string => {
      if (acronyms.includes(word) || /[0-9]/.test(word)) { return word; }
      if (i > 0 && ['OF', 'BY', 'THE'].includes(word)) { return word.toLowerCase(); }
      return word.slice(0, 1) + word.slice(1).toLowerCase();
    }).join(' ');
  }

  static phase(start: string, end: string, status: string, following: string[], now: number,
    label: string = '', series: string = ''): string {
    const state = status.toLowerCase();
    if (['completed', 'finished', 'final', 'cancelled', 'canceled'].includes(state)) { return 'ended'; }
    if (['live', 'ongoing', 'running', 'in_progress', 'in-progress', 'red_flag', 'suspended'].includes(state)) { return 'live'; }
    const instant = (value: string): number => /T.*(?:Z|[+-]\d\d:\d\d)$/i.test(value) ? Date.parse(value) : NaN;
    const begin = instant(start);
    const finish = instant(end);
    if (begin > now) { return 'upcoming'; }
    if (begin <= now) {
      if (following.some((value: string): boolean => instant(value) > begin && instant(value) <= now)) { return 'ended'; }
      const race = /正赛|主赛|冲刺|比赛|race|sprint|feature/i.test(label) && !/排位|qual/i.test(label);
      // Timetables contain planned ends. Allow for stoppages until a result confirms the finish.
      const hour = 3600000;
      const window = finish > begin ? finish + (race ? hour : 0) :
        begin + (race ? (series === 'WEC' ? 26 : 3) : 1.5) * hour;
      return now < window ? 'live' : 'ended';
    }
    const day = /^\d{4}-\d\d-\d\d$/.test(start) ? Date.parse(start + 'T00:00:00Z') : NaN;
    return day + 36 * 3600000 <= now ? 'ended' : 'upcoming';
  }

  static label(value: string): string {
    switch (value) {
      case '练习赛': return '练习';
      case '排位赛 A 组': return '排位 A';
      case '排位赛 B 组': return '排位 B';
      case '主赛 · 已取消': return '主赛取消';
      case '练习赛 1': return '一练';
      case '练习赛 2': return '二练';
      case '练习赛 3': return '三练';
      case '排位赛': return '排位';
      case '冲刺赛': return '冲刺';
      default: return value;
    }
  }

  static date(value: string, previous: string = ''): string {
    if (/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}(:\d{2})? 当地$/.test(value)) {
      return previous.slice(0, 10) === value.slice(0, 10) ? '' : value.slice(5, 10).replace('-', '/');
    }
    if (!/^\d{2}\/\d{2} \d{2}:\d{2}$/.test(value)) { return ''; }
    const date: string = value.slice(0, 5);
    return /^\d{2}\/\d{2} \d{2}:\d{2}$/.test(previous) && previous.slice(0, 5) === date ? '' : date;
  }

  static calendarDay(display: string, start: string): string {
    const full = /^(\d{4})-(\d{2})-(\d{2})(?:$| )/.exec(display);
    const short = /^(\d{2})[/-](\d{2})(?:$| )/.exec(display);
    const instant = Date.parse(start);
    let day = full ? full[0].slice(0, 10) : '';
    if (!day && short && Number.isFinite(instant)) {
      // Read the day in the published display timezone, including New Year crossings.
      const y = new Date(instant).getUTCFullYear();
      const candidates = [y - 1, y, y + 1].map((v: number): string => v + '-' + short[1] + '-' + short[2]);
      candidates.sort((a,b): number => Math.abs(Date.parse(a)-instant) - Math.abs(Date.parse(b)-instant));
      day = candidates[0];
    }
    if (!day && /^\d{4}-\d{2}-\d{2}$/.test(start)) { day = start; }
    if (!day || !Number.isFinite(Date.parse(day))) { return ''; }
    return day.slice(5).replace('-', '/') + ' 周' + '日一二三四五六'.charAt(new Date(day + 'T00:00:00Z').getUTCDay());
  }

  static time(value: string): string {
    if (/^\d{4}-\d{2}-\d{2}$/.test(value)) { return value.slice(5).replace('-', '/'); }
    if (/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}(:\d{2})? 当地$/.test(value)) { return value.slice(11, 16); }
    return /^\d{2}\/\d{2} \d{2}:\d{2}$/.test(value) ? value.slice(6) : !value || value === '时间待定' ? '待定' : value;
  }
}
