export type AppearanceMode = 'system' | 'dark' | 'light';

export class AppearanceSettings {
  static migrate(mode: string, legacyDark: boolean | undefined): AppearanceMode {
    if (mode === 'system' || mode === 'dark' || mode === 'light') { return mode; }
    return legacyDark === undefined ? 'system' : legacyDark ? 'dark' : 'light';
  }
  static isDark(mode: AppearanceMode, systemDark: boolean): boolean {
    return mode === 'system' ? systemDark : mode === 'dark';
  }
}
