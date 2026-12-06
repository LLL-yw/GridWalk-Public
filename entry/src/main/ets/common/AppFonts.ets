import { text } from '@kit.ArkGraphics2D';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const loadedFamilies: Set<string> = new Set<string>();

function loadFont(family: string, resource: Resource): void {
  if (loadedFamilies.has(family)) {
    return;
  }
  try {
    text.FontCollection.getGlobalInstance().loadFontSyncWithCheck(family, resource);
    loadedFamilies.add(family);
  } catch (error) {
    hilog.warn(0xF1A2, 'GridWalkFonts', 'Could not load %{public}s (code %{public}d)',
      family, (error as BusinessError).code);
  }
}

// Run from the root page before its first build, with bundled resources available.
export function registerAppFonts(): void {
  loadFont('GridWalk Formula 1', $rawfile('fonts/Formula1-Regular.ttf'));
  loadFont('Northwell Clean Alt', $rawfile('fonts/NorthwellCleanAlt.ttf'));
  loadFont('Titillium Web', $rawfile('fonts/TitilliumWeb-Regular.ttf'));
  loadFont('Titillium Web Semibold', $rawfile('fonts/TitilliumWeb-SemiBold.ttf'));
  loadFont('IBM Plex Mono Medium', $rawfile('fonts/IBMPlexMono-Medium.ttf'));
  loadFont('Glow Sans SC', $rawfile('fonts/GlowSansSC-Normal-Regular.otf'));
  loadFont('Glow Sans SC Condensed Bold', $rawfile('fonts/GlowSansSC-Condensed-Bold.otf'));
}
