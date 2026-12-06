import { common } from '@kit.AbilityKit';
import { resourceManager } from '@kit.LocalizationKit';
import { widgetTextScale } from './WidgetLayout';

export class WidgetAppearance {
  static systemTextScale(context: common.UIAbilityContext | common.FormExtensionContext): number {
    try { return widgetTextScale(context.config.fontSizeScale); }
    catch (error) { return 1; }
  }

  static isSystemDark(context: common.Context): boolean {
    // The main UIAbility may override its own color mode. ApplicationContext has
    // no color override in this project and keeps the system resource configuration.
    // Never use the UIAbility's newly overridden resource manager for this choice.
    try {
      const mode: resourceManager.ColorMode = context.getApplicationContext().resourceManager
        .getConfigurationSync().colorMode;
      return mode === resourceManager.ColorMode.DARK;
    } catch (error) {
      // onAddForm must still return immediately if resource configuration is unavailable.
      console.warn('WidgetAppearance: system color mode unavailable, using light palette');
      return false;
    }
  }
}
