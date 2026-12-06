import { LengthMetrics } from '@kit.ArkUI';
import { hdsMaterial, ScrollEffectType, TitleBarStyleOptions } from '@kit.UIDesignKit';
import { alpha, palette } from './Theme';

export function navigationGlass(dark: boolean,
  materialType: hdsMaterial.MaterialType = hdsMaterial.MaterialType.ADAPTIVE): TitleBarStyleOptions {
  return {
    scrollEffectOpts: {
      enableScrollEffect: true,
      scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR,
      blurEffectiveStartOffset: LengthMetrics.vp(0),
      blurEffectiveEndOffset: LengthMetrics.vp(100)
    },
    scrollEffectStyle: {
      backgroundStyle: { backgroundColor: alpha(palette(dark).background, 'B0'), maskExtraHeight: 32, blurRadius: 56 }
    },
    systemMaterialEffect: { materialType: materialType, materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
    thermoCtrl: true
  };
}
