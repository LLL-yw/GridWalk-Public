import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { alpha, palette } from './Theme';
import { Corners } from './InterfaceStyle';

const darkSheen: LinearGradientOptions = { angle: 145,
  colors: [['#382F3638', 0], ['#1623282C', 0.6], ['#33282B2B', 1]] };
const lightSheen: LinearGradientOptions = { angle: 145,
  colors: [['#BFFFFFFF', 0], ['#60F8F6F1', 0.6], ['#90FFFDF7', 1]] };

export function glassSheen(dark: boolean): LinearGradientOptions {
  return dark ? darkSheen : lightSheen;
}

// One material per action surface. Long lists retain their ordinary button backgrounds.
class GlassActionStyle implements AttributeModifier<ButtonAttribute> {
  private dark: boolean;
  constructor(dark: boolean) { this.dark = dark; }

  applyNormalAttribute(button: ButtonAttribute): void {
    button.backgroundColor(Color.Transparent).borderRadius(Corners.control)
      .border({ radius: Corners.control, width: 0.7, color: this.dark ? '#50FFFFFF' : '#DCFFFFFF' }).clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.982 });
    if (deviceInfo.sdkApiVersion >= 26 && uiMaterial.isImmersiveMaterialSupported()) {
      button.systemMaterial(new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.REGULAR, interactive: true }));
    } else {
      button.backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
        .linearGradient(glassSheen(this.dark));
    }
  }
}

const lightAction = new GlassActionStyle(false);
const darkAction = new GlassActionStyle(true);

export function glassAction(dark: boolean): AttributeModifier<ButtonAttribute> {
  return dark ? darkAction : lightAction;
}

// Short standalone panels use the system material. Scrolling result rows share
// its edge and radius, with an opaque base and no per-row backdrop capture.
class CardMaterial implements AttributeModifier<CommonAttribute> {
  private dark: boolean;
  private dense: boolean;
  constructor(dark: boolean, dense: boolean) { this.dark = dark; this.dense = dense; }

  applyNormalAttribute(node: CommonAttribute): void {
    node.backgroundColor(this.dense ? palette(this.dark).surface : alpha(palette(this.dark).surface, 'D9'))
      .border({ radius: Corners.card, width: 0.6, color: this.dark ? '#26FFFFFF' : '#190E151C' }).clip(true);
    if (this.dense) { return; }
    if (deviceInfo.sdkApiVersion >= 26 && uiMaterial.isImmersiveMaterialSupported()) {
      node.systemMaterial(new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.REGULAR, interactive: false }));
    } else {
      node.backgroundBlurStyle(BlurStyle.COMPONENT_REGULAR, { colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT });
    }
  }
}

const darkPanel = new CardMaterial(true, false);
const lightPanel = new CardMaterial(false, false);
const darkRow = new CardMaterial(true, true);
const lightRow = new CardMaterial(false, true);

export function cardMaterial(dark: boolean, dense: boolean = false): AttributeModifier<CommonAttribute> {
  return dense ? (dark ? darkRow : lightRow) : (dark ? darkPanel : lightPanel);
}
