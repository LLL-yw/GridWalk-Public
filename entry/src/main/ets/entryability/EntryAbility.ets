import { UIAbility, Want, AbilityConstant, Configuration } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { formInfo } from '@kit.FormKit';

export default class EntryAbility extends UIAbility {
  private updateFontScale(configuration: Configuration): void {
    const scale = configuration.fontSizeScale ?? this.context.config.fontSizeScale ??
      AppStorage.get<number>('appFontScale') ?? 1;
    AppStorage.setOrCreate('appFontScale', Number.isFinite(scale) && scale > 0 ? Math.min(2, scale) : 1);
  }

  onForeground(): void {
    this.updateFontScale(this.context.config);
    AppStorage.setOrCreate('appForeground', true);
    AppStorage.setOrCreate('foregroundRevision', (AppStorage.get<number>('foregroundRevision') || 0) + 1);
  }

  onConfigurationUpdate(configuration: Configuration): void {
    this.updateFontScale(configuration);
    AppStorage.setOrCreate('configurationRevision', (AppStorage.get<number>('configurationRevision') || 0) + 1);
  }

  onBackground(): void {
    AppStorage.setOrCreate('appForeground', false);
  }

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.updateFontScale(this.context.config);
    this.handleWant(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.handleWant(want);
  }

  private handleWant(want: Want): void {
    if (!want.parameters) {
      return;
    }
    const rawKind = want.parameters['kind']; const rawEntity = want.parameters['entityId'];
    const rawFormId = want.parameters[formInfo.FormParam.EDIT_FORM_KEY] || want.parameters['formId'] || want.parameters[formInfo.FormParam.IDENTITY_KEY];
    const kind = typeof rawKind === 'string' ? rawKind : '';
    const entityId = typeof rawEntity === 'string' && rawEntity.length <= 200 ? rawEntity : '';
    // Never coerce a 64-bit form identity through a JavaScript Number.
    const formId = typeof rawFormId === 'string' && rawFormId.length <= 100 ? rawFormId :
      typeof rawFormId === 'number' && Number.isSafeInteger(rawFormId) && rawFormId > 0 ? String(rawFormId) : '';
    if (kind === 'race' || kind === 'sessions' || kind === 'driver' || kind === 'team' || kind === 'fusion') {
      AppStorage.setOrCreate('launchKind', kind);
      AppStorage.setOrCreate('launchEntityId', entityId || '');
      AppStorage.setOrCreate('launchFormId', formId || '');
      AppStorage.setOrCreate('launchRevision', (AppStorage.get<number>('launchRevision') || 0) + 1);
    } else if (formId) {
      AppStorage.setOrCreate('launchKind', '');
      AppStorage.setOrCreate('launchEntityId', '');
      AppStorage.setOrCreate('launchFormId', formId);
      AppStorage.setOrCreate('launchRevision', (AppStorage.get<number>('launchRevision') || 0) + 1);
    }
  }

  private layoutWindow?: window.Window;
  private updateTopInset = (): void => {
    if (!this.layoutWindow) { return; }
    const system = this.layoutWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect;
    const cutout = this.layoutWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT).topRect;
    AppStorage.setOrCreate('contentTopPx', Math.max(system.height ? system.top + system.height : 0,
      cutout.height ? cutout.top + cutout.height : 0));
  };

  onWindowStageDestroy(): void {
    try { this.layoutWindow?.off('avoidAreaChange', this.updateTopInset); } catch (error) { /* Window already released. */ }
    this.layoutWindow = undefined;
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    try {
      const mainWindow = windowStage.getMainWindowSync();
      this.layoutWindow = mainWindow;
      try {
        this.updateTopInset();
        mainWindow.on('avoidAreaChange', this.updateTopInset);
      } catch (error) { console.warn('GridWalk window avoid area unavailable.'); }
      try {
        mainWindow.setWindowLayoutFullScreen(true).then(() => this.updateTopInset()).catch((error: BusinessError) => {
          console.warn(`HarF1 immersive layout: ${error.code}`);
        });
      } catch (error) { console.warn('HarF1 immersive layout unavailable.'); }
      try {
        mainWindow.setWindowSystemBarProperties({
          statusBarColor: '#00000000', navigationBarColor: '#00000000',
          statusBarContentColor: '#FFFFFF', navigationBarContentColor: '#FFFFFF'
        }).catch((error: BusinessError) => {
          console.warn(`HarF1 system bars: ${error.code}`);
        });
      } catch (error) { console.warn('HarF1 system bars unavailable.'); }
    } catch (error) { console.warn('HarF1 window decoration unavailable; continuing page load.'); }
    windowStage.loadContent('pages/Index', (error) => {
      if (error.code) {
        console.error(`HarF1 load page: ${error.code}`);
      }
    });
  }
}
