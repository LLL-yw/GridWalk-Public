import { text } from '@kit.ArkGraphics2D';
import { hilog } from '@kit.PerformanceAnalysisKit';

const loading = new WeakMap<text.FontCollection, Promise<void>>();

// Each desktop renderer owns its font collection. Allow it to paint and handle taps
// while the bundled typefaces are loading; a recycled renderer gets a new collection.
export function registerWidgetFonts(): void {
  try {
    const collection = text.FontCollection.getLocalInstance();
    if (loading.has(collection)) { return; }
    const load = async (): Promise<void> => {
      await collection.loadFont('GridWalk Formula 1', $rawfile('fonts/Formula1-Regular.ttf'));
      await collection.loadFont('Glow Sans SC', $rawfile('fonts/GlowSansSC-Normal-Regular.otf'));
      await collection.loadFont('Glow Sans SC Condensed Bold', $rawfile('fonts/GlowSansSC-Condensed-Bold.otf'));
    };
    loading.set(collection, load().catch((): void => {
      loading.delete(collection);
      hilog.warn(0xF1A2, 'GridWalkForm', 'Desktop font load deferred');
    }));
  } catch {
    hilog.warn(0xF1A2, 'GridWalkForm', 'Desktop font collection unavailable');
  }
}
