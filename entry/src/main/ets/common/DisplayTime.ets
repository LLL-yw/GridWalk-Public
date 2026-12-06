import { DisplaySettings } from '../domain/DisplayPreferences';

/** One formatter for the App and form provider; timezone conversion stays with Intl. */
export class DisplayTime {
  static canFormat(timeZone: string): boolean {
    return DisplaySettings.validTimeZone(timeZone) &&
      (timeZone === '' || DisplayTime.format('2000-01-01T12:00:00Z', timeZone) !== '时间待定');
  }

  static format(iso: string, timeZone: string = ''): string {
    // A calendar date alone is not a published start time.
    if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/.test(iso)) {
      return '时间待定';
    }
    const date: Date = new Date(iso);
    if (!Number.isFinite(date.getTime()) || date.toISOString().slice(0, 19) !== iso.slice(0, 19)) {
      return '时间待定';
    }
    if (!timeZone || !DisplaySettings.validTimeZone(timeZone)) {
      return `${(date.getMonth() + 1).toString().padStart(2, '0')}/` +
        `${date.getDate().toString().padStart(2, '0')} ${date.getHours().toString().padStart(2, '0')}:` +
        date.getMinutes().toString().padStart(2, '0');
    }
    const options: Intl.DateTimeFormatOptions = {
      month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23'
    };
    options.timeZone = timeZone;
    try {
      const parts: Intl.DateTimeFormatPart[] = new Intl.DateTimeFormat('zh-CN', options).formatToParts(date);
      let month: string = '';
      let day: string = '';
      let hour: string = '';
      let minute: string = '';
      for (const part of parts) {
        switch (part.type) {
          case 'month': month = part.value.padStart(2, '0'); break;
          case 'day': day = part.value.padStart(2, '0'); break;
          case 'hour': hour = part.value === '24' ? '00' : part.value.padStart(2, '0'); break;
          case 'minute': minute = part.value.padStart(2, '0'); break;
        }
      }
      if (month.length > 0 && day.length > 0 && hour.length > 0 && minute.length > 0) {
        return `${month}/${day} ${hour}:${minute}`;
      }
    } catch (error) {
      // Never label a device-local fallback as a successfully converted explicit zone.
    }
    return '时间待定';
  }

  static weekday(iso: string, timeZone: string = ''): string {
    const date = new Date(iso);
    if (!Number.isFinite(date.getTime())) { return ''; }
    const options: Intl.DateTimeFormatOptions = { weekday: 'short' };
    if (timeZone && DisplaySettings.validTimeZone(timeZone)) { options.timeZone = timeZone; }
    return new Intl.DateTimeFormat('zh-CN', options).format(date);
  }

  static zoneLabel(timeZone: string): string {
    return DisplaySettings.timeZones().find((zone): boolean => zone.id === timeZone)?.label || '设备时间';
  }

  static zoneShort(timeZone: string): string {
    return DisplaySettings.timeZones().find((zone): boolean => zone.id === timeZone)?.shortName || '本地';
  }
}
