import { motion } from '@kit.MultimodalAwarenessKit';
import { BusinessError } from '@kit.BasicServicesKit';

export type GripMode = 'auto' | 'left' | 'right' | 'off';
export type GripSide = 'left' | 'right';
export type GripSupport = 'idle' | 'listening' | 'unsupported' | 'denied' | 'error';
export interface GripState { side: GripSide; support: GripSupport; }
export interface GripSensor {
  supported(): boolean;
  on(callback: (status: number) => void): void;
  off(callback: (status: number) => void): void;
}

export class NativeGripSensor implements GripSensor {
  supported(): boolean { return canIUse('SystemCapability.MultimodalAwareness.Motion'); }
  on(callback: (status: number) => void): void { motion.on('holdingHandChanged', callback); }
  off(callback: (status: number) => void): void { motion.off('holdingHandChanged', callback); }
}

/** Foreground-only subscription. Late callbacks, unsupported devices and ambiguous poses cannot move controls. */
export class GripController {
  private sensor: GripSensor;
  private registered: boolean = false;
  private active: boolean = false;
  private generation: number = 0;
  private nativeCallback: ((status: number) => void) | undefined = undefined;
  private listener: ((state: GripState) => void) | undefined = undefined;
  private side: GripSide = 'right';
  private support: GripSupport = 'idle';
  private timer: number = -1;
  private pending: GripSide | undefined = undefined;
  private blocked: boolean = false;

  constructor(sensor: GripSensor = new NativeGripSensor()) { this.sensor = sensor; }

  start(mode: GripMode, listener: (state: GripState) => void): void {
    this.stop();
    this.listener = listener;
    if (mode !== 'auto') {
      if (mode === 'left' || mode === 'right') { this.side = mode; }
      this.support = 'idle'; this.emit(); return;
    }
    // A failed unsubscribe must not lead to a second native subscription.
    if (this.registered) { this.support = 'error'; this.emit(); return; }
    try {
      if (!this.sensor.supported()) { this.support = 'unsupported'; this.emit(); return; }
    } catch (error) { this.support = 'error'; this.emit(); return; }
    const generation = this.generation;
    this.active = true;
    this.nativeCallback = (status: number): void => {
      if (!this.active || generation !== this.generation) { return; }
      // Use the SDK enum, not operatingHandChanged's different status model.
      const side: GripSide | undefined = status === motion.HoldingHandStatus.LEFT_HAND_HELD ? 'left' :
        status === motion.HoldingHandStatus.RIGHT_HAND_HELD ? 'right' : undefined;
      if (side === this.pending && this.timer !== -1) { return; }
      this.cancelTimer();
      this.pending = side;
      if (side && side !== this.side && !this.blocked) { this.schedule(); }
    };
    try {
      this.sensor.on(this.nativeCallback);
      this.registered = true;
      this.support = 'listening';
    } catch (error) {
      this.active = false;
      const code = (error as BusinessError).code;
      this.support = code === 801 ? 'unsupported' : code === 201 ? 'denied' : 'error';
    }
    this.emit();
  }

  setBlocked(blocked: boolean): void {
    this.blocked = blocked;
    this.cancelTimer();
    if (!blocked && this.active && this.pending && this.pending !== this.side) { this.schedule(); }
  }

  stop(): void {
    this.active = false;
    this.generation++;
    this.pending = undefined;
    this.cancelTimer();
    if (this.registered && this.nativeCallback) {
      try { this.sensor.off(this.nativeCallback); this.registered = false; }
      catch (error) { /* Retain the callback reference so the next start/stop can retry exact cleanup. */ }
    }
    this.listener = undefined;
  }

  private schedule(): void {
    const generation = this.generation;
    this.timer = setTimeout((): void => {
      this.timer = -1;
      if (!this.active || generation !== this.generation || this.blocked || !this.pending) { return; }
      this.side = this.pending;
      this.pending = undefined;
      this.emit();
    }, 350);
  }
  private cancelTimer(): void { if (this.timer !== -1) { clearTimeout(this.timer); this.timer = -1; } }
  private emit(): void { if (this.listener) { this.listener({ side: this.side, support: this.support }); } }
}
