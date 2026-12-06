import { interfaceAccent } from './InterfaceStyle';
import { DisplayTime } from './DisplayTime';

export class ThemePalette {
  background: string = '#141413';
  surface: string = '#20201E';
  elevated: string = '#32312D';
  text: string = '#F2F3F5';
  secondary: string = '#B8B5AE';
  line: string = '#46443F';
  accent: string = '#FFAE71';
  roundPanel: string = '#FF9450';
  roundInk: string = '#26170F';
  trackPaper: string = '#F1EFE5';
  tint: string = '#22252B';
}

function makePalette(dark: boolean, choice: string): ThemePalette {
  const colors = new ThemePalette();
  if (!dark) {
    colors.background = '#F3F1EC';
    colors.surface = '#FFFFFF';
    colors.elevated = '#EDEDEA';
    colors.text = '#202226';
    colors.secondary = '#646A73';
    colors.line = '#D9D6CE';
    colors.accent = '#96410C';
    colors.tint = '#EEEFEA';
  }
  if (choice) { colors.accent = interfaceAccent(dark, choice); }
  return colors;
}

const lightPalette = makePalette(false, '');
const darkPalette = makePalette(true, '');
let activeChoice = '';
let customLight = lightPalette;
let customDark = darkPalette;

export function palette(dark: boolean, choice: string = ''): ThemePalette {
  if (!choice) { return dark ? darkPalette : lightPalette; }
  if (choice !== activeChoice) {
    customLight = makePalette(false, choice);
    customDark = makePalette(true, choice);
    activeChoice = choice;
  }
  return dark ? customDark : customLight;
}

export function alpha(color: string, opacity: string): string {
  return `#${opacity}${color.replace('#', '')}`;
}

export function raceTime(iso: string, timeZone: string = ''): string {
  return DisplayTime.format(iso, timeZone);
}

export function remainingTime(iso: string, now: number = Date.now()): string {
  const remaining = Date.parse(iso) - now;
  if (!Number.isFinite(remaining)) {
    return '时间待定';
  }
  if (remaining <= 0) {
    return '计划开始时间已到';
  }
  const hours = Math.floor(remaining / 3600000);
  return `${Math.floor(hours / 24)} 天 ${hours % 24} 小时`;
}

export function podiumColor(position: number, dark: boolean): string {
  switch (position) {
    case 1: return dark ? '#F4CD67' : '#775500';
    case 2: return dark ? '#CBD3DD' : '#505E70';
    case 3: return dark ? '#E2A780' : '#854928';
    default: return palette(dark).text;
  }
}
