export type NameStyle = 'zh' | 'original';
export interface TimeZoneOption { id: string; label: string; shortName: string; }

/** Shared by the App and form extension; stored separately from season snapshots. */
export interface DisplayPreferences {
  nameStyle: NameStyle;
  /** Empty follows the device; explicit values must be in the supported list. */
  timeZone: string;
}

export class DisplaySettings {
  /** Named IANA zones. Offset and daylight-saving rules remain with the OS Intl database. */
  static timeZones(): TimeZoneOption[] {
    return [
      { id: '', label: '设备时间', shortName: '本地' },
      { id: 'Asia/Shanghai', label: '北京时间', shortName: '北京' },
      { id: 'UTC', label: 'UTC', shortName: 'UTC' },
      { id: 'Asia/Tokyo', label: '日本时间', shortName: '东京' },
      { id: 'Europe/London', label: '伦敦时间', shortName: '伦敦' },
      { id: 'America/New_York', label: '纽约时间', shortName: '纽约' },
      { id: 'Australia/Melbourne', label: '墨尔本时间', shortName: '墨尔本' },
      { id: 'Europe/Paris', label: '巴黎时间', shortName: '巴黎' },
      { id: 'Europe/Rome', label: '罗马时间', shortName: '罗马' },
      { id: 'Europe/Monaco', label: '摩纳哥时间', shortName: '摩纳哥' },
      { id: 'Europe/Vienna', label: '维也纳时间', shortName: '维也纳' },
      { id: 'Europe/Brussels', label: '布鲁塞尔时间', shortName: '布鲁塞尔' },
      { id: 'Europe/Budapest', label: '布达佩斯时间', shortName: '布达佩斯' },
      { id: 'Europe/Amsterdam', label: '阿姆斯特丹时间', shortName: '阿姆斯特丹' },
      { id: 'Europe/Madrid', label: '马德里时间', shortName: '马德里' },
      { id: 'Asia/Baku', label: '巴库时间', shortName: '巴库' },
      { id: 'Asia/Singapore', label: '新加坡时间', shortName: '新加坡' },
      { id: 'Asia/Bahrain', label: '巴林时间', shortName: '巴林' },
      { id: 'Asia/Riyadh', label: '沙特时间', shortName: '沙特' },
      { id: 'Asia/Qatar', label: '卡塔尔时间', shortName: '卡塔尔' },
      { id: 'Asia/Dubai', label: '阿布扎比时间', shortName: '阿布扎比' },
      { id: 'America/Toronto', label: '多伦多时间', shortName: '多伦多' },
      { id: 'America/Los_Angeles', label: '洛杉矶时间', shortName: '洛杉矶' },
      { id: 'America/Mexico_City', label: '墨西哥城时间', shortName: '墨西哥城' },
      { id: 'America/Sao_Paulo', label: '圣保罗时间', shortName: '圣保罗' }
    ];
  }
  static defaults(): DisplayPreferences {
    return { nameStyle: 'zh', timeZone: '' };
  }

  static validTimeZone(value: string): boolean {
    return DisplaySettings.timeZones().some((zone: TimeZoneOption): boolean => zone.id === value);
  }

  static normalize(value: DisplayPreferences): DisplayPreferences {
    return {
      nameStyle: value.nameStyle === 'original' ? 'original' : 'zh',
      timeZone: DisplaySettings.validTimeZone(value.timeZone) ? value.timeZone : ''
    };
  }
}
