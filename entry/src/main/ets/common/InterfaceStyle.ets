// Foreground accents must remain legible on elevated controls as well as page surfaces.
export function normalizeAccent(input: string): string {
  return /^#?[0-9a-f]{6}$/i.test(input.trim()) ? '#' + input.trim().replace('#', '').toUpperCase() : '';
}

function channel(value: number): number {
  const unit = value / 255;
  return unit <= 0.04045 ? unit / 12.92 : Math.pow((unit + 0.055) / 1.055, 2.4);
}

function luminance(rgb: number[]): number {
  return 0.2126 * channel(rgb[0]) + 0.7152 * channel(rgb[1]) + 0.0722 * channel(rgb[2]);
}

let cachedChoice: string = '';
let cachedLight: string = '';
let cachedDark: string = '';

export function interfaceAccent(dark: boolean, choice: string): string {
  if (choice !== cachedChoice || !cachedLight) {
    cachedChoice = choice;
    cachedLight = readableAccent(false, choice);
    cachedDark = readableAccent(true, choice);
  }
  return dark ? cachedDark : cachedLight;
}

function readableAccent(dark: boolean, choice: string): string {
  const color = normalizeAccent(choice);
  if (!color) { return dark ? '#FFAE71' : '#96410C'; }
  const rgb = [1, 3, 5].map((i: number): number => parseInt(color.slice(i, i + 2), 16));
  const surface = dark ? luminance([50,49,45]) : luminance([237,237,234]);
  const target = dark ? 255 : 0;
  for (let i = 0; i <= 24; i++) {
    const candidate = rgb.map((v: number): number => Math.round(v + (target-v)*i/24));
    const light = luminance(candidate);
    if ((dark ? (light+0.05)/(surface+0.05) : (surface+0.05)/(light+0.05)) >= 4.5) {
      return '#' + candidate.map((v: number): string => v.toString(16).padStart(2, '0')).join('').toUpperCase();
    }
  }
  return dark ? '#FFFFFF' : '#000000';
}

export class Corners {
  static readonly card: number = 20;
  static readonly control: number = 12;
  static readonly badge: number = 6;
}

// Native press feedback scales the painted row without shifting its neighbours.
export function listPressEffect(): ClickEffect {
  return { level: ClickEffectLevel.LIGHT, scale: 0.985 };
}

export function detailTransition(): TransitionEffect {
  return TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 8 }))
    .animation({ duration: 190, curve: Curve.EaseOut });
}

// Only the incoming content fades. The previous result releases its space immediately.
export function contentReveal(): TransitionEffect {
  return TransitionEffect.asymmetric(TransitionEffect.OPACITY.animation({ duration: 155, curve: Curve.EaseOut }),
    TransitionEffect.IDENTITY);
}
