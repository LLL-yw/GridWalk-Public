import { Configuration, Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { F1Store } from '../data/F1Store';
import { SeasonWindow } from '../domain/SeasonWindow';
import { SeasonSnapshot, WidgetConfig, WidgetKind, WidgetTheme, WidgetSeries } from '../domain/F1Models';
import { WidgetPresenter, WidgetViewData } from './WidgetPresenter';
import { WidgetUpdater } from './WidgetUpdater';
import { WidgetAppearance } from './WidgetAppearance';

interface FocusTransfer {
  original: string;
  done: Promise<void>;
}

export default class F1FormAbility extends FormExtensionAbility {
  private revisions: Map<string, number> = new Map();
  private focusTransfers: Map<string, FocusTransfer> = new Map();
  private resizing: Map<string, Promise<void>> = new Map();
  private focusPreviews: Map<string, WidgetConfig> = new Map();
  private nextRevision(formId: string): number {
    const revision = (this.revisions.get(formId) || 0) + 1;
    this.revisions.set(formId, revision); return revision;
  }
  private current(formId: string, revision: number): boolean { return this.revisions.get(formId) === revision; }
  onAddForm(want: Want): formBindingData.FormBindingData {
    const config: WidgetConfig = this.configFromWant(want);
    let original = '';
    // Creation is synchronous; restore the stored season and appearance asynchronously.
    if (config.formId.length > 0) {
      const editing = this.formIdentity(want.parameters?.[formInfo.FormParam.EDIT_FORM_KEY]);
      const resized = this.formIdentity(want.parameters?.[formInfo.FormParam.ORIGINAL_FORM_KEY]);
      const temporary = want.parameters?.[formInfo.FormParam.TEMPORARY_KEY] === true;
      if ((editing && editing !== config.formId) || (temporary && !resized)) {
        this.focusPreviews.set(config.formId, config);
        const focus = config.kind === 'driver' || config.kind === 'team';
        if (editing || config.entityId || !focus) {
          const last = editing && focus ? WidgetUpdater.cachedFocus(this.context, editing, config.kind) : undefined;
          const view = last || WidgetPresenter.waiting(config, WidgetAppearance.isSystemDark(this.context));
          view.formId = editing || config.formId;
          if (view.artworkKey?.startsWith('file://')) { view.artworkKey = ''; }
          return formBindingData.createFormBindingData(view);
        }
        this.restorePreview(config).catch((): void => {});
        return formBindingData.createFormBindingData({ formId: '' });
      }
      this.focusPreviews.delete(config.formId);
      if (config.kind === 'driver' || config.kind === 'team') {
        original = resized;
        if (original && original !== config.formId) {
          const previous = this.focusTransfers.get(original);
          const pending = this.copyFocus(config, original, previous?.done);
          original = previous?.original || original;
          this.focusTransfers.set(config.formId, { original: original, done: pending });
          pending.finally((): void => {
            if (this.focusTransfers.get(config.formId)?.done === pending) { this.focusTransfers.delete(config.formId); }
          }).catch((): void => { hilog.warn(0xF1A2, 'GridWalkForm', 'could not copy focus selection'); });
        }
      }
      this.restoreAndPublish(config, want.parameters?.['season'] !== undefined, this.nextRevision(config.formId)).catch(() => {
        console.warn('F1FormAbility: initial cached form update failed');
      });
    }
    const systemDark: boolean = WidgetAppearance.isSystemDark(this.context);
    const last = WidgetUpdater.cachedFocus(this.context, config.formId, config.kind) ||
      (original ? WidgetUpdater.cachedFocus(this.context, original, config.kind, true) : undefined);
    const initial: WidgetViewData = last || WidgetPresenter.waiting(config, systemDark);
    initial.formId = config.formId;
    // A fresh native binding will attach the file descriptor for a downloaded portrait.
    if (initial.artworkKey?.startsWith('file://')) { initial.artworkKey = ''; }
    initial.fontScale = WidgetAppearance.systemTextScale(this.context);
    return formBindingData.createFormBindingData(initial);
  }

  onUpdateForm(formId: string): void {
    if (this.focusPreviews.has(formId)) { return; }
    const refresh = PrivacyAccess.networkAllowed();
    Promise.resolve(this.focusTransfers.get(formId)?.done).then((): Promise<void> =>
      WidgetUpdater.updateOne(this.context, formId)).catch((): void => {
      hilog.warn(0xF1A2, 'GridWalkForm', 'cached form update failed');
    }).then(async (): Promise<void> => {
      if (refresh && PrivacyAccess.networkAllowed()) { await WidgetUpdater.refreshScoreForm(this.context, formId); }
    }).catch((): void => { hilog.warn(0xF1A2, 'GridWalkForm', 'score update deferred'); });
  }

  onSizeChanged(formId: string, _dimension: formInfo.FormDimension, _rect: formInfo.Rect): void {
    this.requestRestore(formId);
  }

  onFormEvent(formId: string, message: string): void {
    try {
      const params = JSON.parse(message) as Record<string, string>;
      if (params.request === 'restoreFocus') { this.requestRestore(formId); }
    } catch { /* Only accept the local focus renderer's restore request. */ }
  }

  private requestRestore(formId: string): void {
    if (!formId || this.focusPreviews.has(formId) || this.resizing.has(formId)) { return; }
    const pending = this.restoreSize(formId);
    this.resizing.set(formId, pending);
    pending.catch((): void => {
      hilog.warn(0xF1A2, 'GridWalkForm', 'resized form will retry on its next update');
    }).finally((): void => {
      this.resizing.delete(formId);
    });
  }

  private async restorePreview(preview: WidgetConfig): Promise<void> {
    const rect = await formProvider.getFormRect(preview.formId);
    if (!(rect.width > 0 && rect.height > 0)) { return; }
    const name = preview.kind === 'driver' ? 'DriverWidget' : 'TeamWidget';
    const forms = await formProvider.getPublishedRunningFormInfos();
    const sources = await Promise.all(forms.filter((f): boolean => f.formName === name && f.moduleName === 'entry' &&
      f.abilityName === 'F1FormAbility' && f.formId !== preview.formId && !this.focusPreviews.has(f.formId))
      .map(async (f): Promise<string> => {
        try {
          const box = await formProvider.getFormRect(f.formId);
          const aligned = Math.abs(box.left - rect.left) < 1 ||
            Math.abs(box.left + box.width - rect.left - rect.width) < 1;
          if (box.width > 0 && aligned && Math.abs(box.top - rect.top) < 1 && Math.abs(box.height - rect.height) < 1) {
            return f.formId;
          }
        } catch { /* Offscreen forms may have no current geometry. */ }
        return '';
      }));
    const matches = sources.filter((id: string): boolean => !!id);
    if (matches.length !== 1 || this.focusPreviews.get(preview.formId) !== preview) { return; }
    const last = WidgetUpdater.cachedFocus(this.context, matches[0], preview.kind);
    if (!last) { return; }
    last.formId = preview.formId;
    if (last.artworkKey?.startsWith('file://')) { last.artworkKey = ''; }
    await formProvider.updateForm(preview.formId, formBindingData.createFormBindingData(last));
  }

  private async restoreSize(formId: string): Promise<void> {
    await this.focusTransfers.get(formId)?.done;
    await WidgetUpdater.restoreOne(this.context, formId, true);
  }

  private async copyFocus(target: WidgetConfig, original: string, previous?: Promise<void>): Promise<void> {
    // On a fast wide → square → wide gesture the middle form can still be inheriting its selection.
    await previous;
    const store = F1Store.getInstance();
    await store.initialize(this.context);
    const source = await store.readFocusSource(original, target.kind);
    if (source) {
      source.formId = target.formId;
      await store.ensureWidgetConfig(source, true);
    }
  }

  onRemoveForm(formId: string): void {
    this.focusPreviews.delete(formId);
    this.removeConfig(formId, this.nextRevision(formId)).catch(() => {
      console.warn('F1FormAbility: widget configuration removal failed');
    });
  }

  onCastToNormalForm(formId: string): void {
    const config = this.focusPreviews.get(formId);
    if (config) {
      this.focusPreviews.delete(formId);
      this.restoreAndPublish(config, true, this.nextRevision(formId)).catch((): void => {
        hilog.warn(0xF1A2, 'GridWalkForm', 'promoted focus form will retry');
      });
      return;
    }
    this.onUpdateForm(formId);
  }

  onConfigurationUpdate(configuration: Configuration): void {
    this.updateCachedAppearance().catch(() => {
      console.warn('F1FormAbility: configuration update failed');
    });
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  private formIdentity(identity?: Object): string {
    return typeof identity === 'string' && identity.length <= 100 ? identity :
      typeof identity === 'number' && Number.isSafeInteger(identity) && identity > 0 ? identity.toString() : '';
  }

  private configFromWant(want: Want): WidgetConfig {
    const formId = this.formIdentity(want.parameters?.[formInfo.FormParam.IDENTITY_KEY]);
    const name: string = (want.parameters?.[formInfo.FormParam.NAME_KEY] as string) || 'RaceWidget';
    // The registered template controls kind; a custom parameter cannot mismatch the renderer.
    const kind: WidgetKind = name === 'DriverWidget' ? 'driver' : name === 'TeamWidget' ? 'team' :
      name === 'FusionWidget' ? 'fusion' : name === 'SessionsWidget' ? 'sessions' : 'race';
    const entity = want.parameters?.['entityId'];
    const themeValue = want.parameters?.['theme'];
    const theme: WidgetTheme = themeValue === 'light' ? 'light' : themeValue === 'dark' ? 'dark' : 'system';
    const seasonValue = want.parameters?.['season'];
    const parsedSeason: number = typeof seasonValue === 'number' ? seasonValue :
      typeof seasonValue === 'string' && /^\d{4}$/.test(seasonValue) ? Number(seasonValue) : SeasonWindow.currentSeason(Date.now());
    const series = want.parameters?.['series'];
    const selectedSeries = series === 'F2' || series === 'F3' || series === 'FE' || series === 'WEC' || series === 'IndyCar';
    let entityId: string = typeof entity === 'string' ? entity : '';
    if (kind === 'sessions' || kind === 'fusion') { entityId = ''; }
    // Leave driver and team empty. The card asks for a choice instead of assuming a roster.
    const config: WidgetConfig = {
      formId: formId,
      kind: kind,
      entityId: entityId,
      season: Number.isInteger(parsedSeason) && parsedSeason >= 1950 ? parsedSeason : SeasonWindow.currentSeason(Date.now()),
      theme: theme
    };
    if (selectedSeries && kind !== 'fusion') { config.series = series as WidgetSeries; }
    return config;
  }

  private async restoreAndPublish(defaultConfig: WidgetConfig, explicitSeason: boolean, revision: number): Promise<void> {
    await this.focusTransfers.get(defaultConfig.formId)?.done;
    const store: F1Store = F1Store.getInstance();
    await store.initialize(this.context);
    if (!this.current(defaultConfig.formId, revision)) { return; }
    const existing: WidgetConfig | undefined = await store.readWidgetConfig(defaultConfig.formId);
    if (!this.current(defaultConfig.formId, revision)) { return; }
    if (existing === undefined && !explicitSeason && (!defaultConfig.series || defaultConfig.series === 'F1')) {
      const active: SeasonSnapshot | undefined = await store.readSnapshot();
      if (!this.current(defaultConfig.formId, revision)) { return; }
      if (active !== undefined && !active.isDemo) { defaultConfig.season = active.season; }
    }
    // INSERT OR IGNORE preserves a previous year's card and its chosen theme.
    if (!existing) { await store.ensureWidgetConfig(defaultConfig); }
    if (!this.current(defaultConfig.formId, revision)) { return; }
    await WidgetUpdater.restoreOne(this.context, defaultConfig.formId, true);
  }

  private async updateCachedAppearance(): Promise<void> {
    const store: F1Store = F1Store.getInstance();
    await store.initialize(this.context);
    const configs: WidgetConfig[] = await store.listWidgetConfigs();
    for (const config of configs) {
      try { await WidgetUpdater.updateOne(this.context, config.formId); }
      catch (error) { console.warn(`F1FormAbility: appearance update failed for ${config.formId}`); }
    }
  }

  private async removeConfig(formId: string, revision: number): Promise<void> {
    try { await this.focusTransfers.get(formId)?.done; } catch { /* Removal also applies to failed transfers. */ }
    const store: F1Store = F1Store.getInstance();
    await store.initialize(this.context);
    if (!this.current(formId, revision)) { return; }
    await store.deleteWidgetConfig(formId);
  }
}
