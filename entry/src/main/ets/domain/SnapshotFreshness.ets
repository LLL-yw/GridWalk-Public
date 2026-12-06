export type FreshnessKind = 'demo' | 'unknown' | 'clock' | 'recent' | 'stale';
export interface FreshnessState { kind: FreshnessKind; label: string; }

export class SnapshotFreshness {
  /** A device clock correction must not suppress foreground recovery for hours. */
  static needsRefresh(fetchedAt: string, now: number, lastAttemptAt: number): boolean {
    if (!Number.isFinite(now)) { return false; }
    const sinceAttempt = now - lastAttemptAt;
    if (Number.isFinite(lastAttemptAt) && lastAttemptAt > 0 && sinceAttempt >= -5000 && sinceAttempt < 300000) {
      return false;
    }
    const age = now - Date.parse(fetchedAt);
    return !Number.isFinite(age) || age < -300000 || age >= 300000;
  }

  static assess(fetchedAt: string, now: number, demo: boolean = false): FreshnessState {
    if (demo) { return { kind: 'demo', label: '演示数据（虚构）' }; }
    const age = now - Date.parse(fetchedAt);
    if (!Number.isFinite(age)) { return { kind: 'unknown', label: '获取时间不可用，请刷新' }; }
    if (age < -300000) { return { kind: 'clock', label: '获取时间晚于设备时间，请检查时钟' }; }
    if (age >= 86400000) { return { kind: 'stale', label: `缓存已 ${Math.floor(age / 86400000)} 天，建议刷新` }; }
    return { kind: 'recent', label: age < 60000 ? '刚刚获取' : age < 3600000 ?
      `${Math.floor(age / 60000)} 分钟前获取` : `${Math.floor(age / 3600000)} 小时前获取` };
  }
}
