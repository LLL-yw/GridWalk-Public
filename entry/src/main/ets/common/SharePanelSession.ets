import { common } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';

export interface SharePanelDriver {
  onDismiss(callback: () => void): void;
  offDismiss(callback: () => void): void;
  show(context: common.UIAbilityContext): Promise<void>;
}
export type SharePanelFactory = (data: systemShare.SharedData) => SharePanelDriver;

class NativeSharePanel implements SharePanelDriver {
  private controller: systemShare.ShareController;
  constructor(data: systemShare.SharedData) { this.controller = new systemShare.ShareController(data); }
  onDismiss(callback: () => void): void { this.controller.on('dismiss', callback); }
  offDismiss(callback: () => void): void { this.controller.off('dismiss', callback); }
  show(context: common.UIAbilityContext): Promise<void> {
    return this.controller.show(context, { previewMode: systemShare.SharePreviewMode.DEFAULT });
  }
}

/** Keeps a native panel's lifecycle separate from show acknowledgement and sharing delivery. */
export class SharePanelSession {
  private factory: SharePanelFactory;
  private panel: SharePanelDriver | undefined = undefined;
  private callback: (() => void) | undefined = undefined;
  private onClosed: (() => void) | undefined = undefined;
  private bound: boolean = false;
  private notified: boolean = false;
  constructor(factory: SharePanelFactory = (data: systemShare.SharedData): SharePanelDriver => new NativeSharePanel(data)) { this.factory = factory; }

  async show(data: systemShare.SharedData, context: common.UIAbilityContext, onClosed: () => void): Promise<void> {
    if (this.panel) {
      if (!this.notified) { throw new Error('分享面板尚未关闭'); }
      this.release(this.panel, this.callback);
      if (this.panel !== undefined) { throw new Error('分享面板监听尚未清理'); }
    }
    const panel = this.factory(data);
    const callback = (): void => { this.release(panel, callback); };
    this.panel = panel; this.callback = callback; this.onClosed = onClosed; this.bound = false; this.notified = false;
    try {
      panel.onDismiss(callback); this.bound = true;
      await panel.show(context);
    } catch (error) { this.release(panel, callback); throw error as Error; }
  }

  dispose(): void { if (this.panel) { this.release(this.panel, this.callback); } }
  private release(panel: SharePanelDriver, callback: (() => void) | undefined): void {
    if (this.panel !== panel || this.callback !== callback) { return; }
    try { if (this.bound && callback) { panel.offDismiss(callback); this.bound = false; } }
    catch (error) { console.warn('HarF1: share listener cleanup unavailable.'); }
    const notify = this.notified ? undefined : this.onClosed;
    this.notified = true;
    if (!this.bound) { this.panel = undefined; this.callback = undefined; this.onClosed = undefined; }
    try { if (notify) { notify(); } } catch (error) { console.warn('HarF1: share close listener unavailable.'); }
  }
}
