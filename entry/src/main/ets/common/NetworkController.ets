import { connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

export type NetworkState = 'unknown' | 'online' | 'offline';
export interface NetworkObservation { register(): Promise<void>; close(): Promise<void>; }
export interface NetworkSensor {
  supported(): boolean;
  create(changed: () => void): NetworkObservation;
  hasDefaultNet(): Promise<boolean>;
}

class NativeNetworkObservation implements NetworkObservation {
  private network: connection.NetConnection;
  constructor(changed: () => void) {
    this.network = connection.createNetConnection();
    // A lost non-default transport does not prove that the device is offline.
    this.network.on('netAvailable', (_handle: connection.NetHandle): void => changed());
    this.network.on('netLost', (_handle: connection.NetHandle): void => changed());
    this.network.on('netUnavailable', (): void => changed());
  }
  register(): Promise<void> {
    return new Promise<void>((resolve, reject): void => {
      try { this.network.register((error: BusinessError): void => { if (error?.code) { reject(error); } else { resolve(); } }); }
      catch (error) { reject(error); }
    });
  }
  close(): Promise<void> {
    return new Promise<void>((resolve, reject): void => {
      try {
        this.network.unregister((error: BusinessError): void => {
          if (error?.code && error.code !== 2101007) { reject(error); } else { resolve(); }
        });
      } catch (error) {
        if ((error as BusinessError).code === 2101007) { resolve(); } else { reject(error); }
      }
    });
  }
}

export class NativeNetworkSensor implements NetworkSensor {
  supported(): boolean { return canIUse('SystemCapability.Communication.NetManager.Core'); }
  create(changed: () => void): NetworkObservation { return new NativeNetworkObservation(changed); }
  hasDefaultNet(): Promise<boolean> { return connection.hasDefaultNet(); }
}

/** Foreground-only default-network hints. No endpoint probes, identifiers or automatic HTTP sync. */
export class NetworkController {
  private sensor: NetworkSensor;
  private observation: NetworkObservation | undefined = undefined;
  private operations: Promise<void> = Promise.resolve();
  private active: boolean = false;
  private starting: boolean = false;
  private listening: boolean = false;
  private generation: number = 0;
  private reading: boolean = false;
  private dirty: boolean = false;
  private listener: ((state: NetworkState) => void) | undefined = undefined;
  private state: NetworkState = 'unknown';

  constructor(sensor: NetworkSensor = new NativeNetworkSensor()) { this.sensor = sensor; }
  start(listener: (state: NetworkState) => void): void {
    this.listener = listener;
    if (this.active && (this.starting || this.listening)) {
      this.emit(this.state); if (this.listening) { this.requestRead(this.generation); } return;
    }
    this.active = true; this.starting = true;
    const generation = ++this.generation; this.emit('unknown');
    this.enqueue(generation, async (): Promise<void> => {
      await this.release();
      if (!this.current(generation)) { return; }
      try {
        if (!this.sensor.supported()) { this.starting = false; this.emit('unknown'); return; }
        this.observation = this.sensor.create((): void => {
          if (this.current(generation)) { this.dirty = true; if (this.listening) { this.requestRead(generation); } }
        });
        await this.observation.register();
        if (!this.current(generation)) { await this.release(); return; }
        this.starting = false; this.listening = true; this.requestRead(generation);
      } catch (error) {
        if (this.current(generation)) { this.starting = false; this.listening = false; this.emit('unknown'); }
        await this.release();
      }
    });
  }

  stop(): void {
    this.active = false; this.starting = false; this.listening = false; this.dirty = false;
    this.generation++; this.listener = undefined;
    this.enqueue(this.generation, async (): Promise<void> => { await this.release(); });
  }
  private current(generation: number): boolean { return this.active && this.generation === generation; }
  private enqueue(generation: number, operation: () => Promise<void>): void {
    const next = this.operations.then(operation);
    this.operations = next.catch((): void => {
      if (this.current(generation)) { this.starting = false; this.listening = false; this.emit('unknown'); }
      console.warn('HarF1: default network observation unavailable.');
    });
  }
  private async release(): Promise<void> {
    const observation = this.observation;
    if (observation) { await observation.close(); if (this.observation === observation) { this.observation = undefined; } }
  }
  private emit(state: NetworkState): void {
    this.state = state;
    if (this.active && this.listener) {
      try { this.listener(state); } catch (error) { console.warn('HarF1: network status listener unavailable.'); }
    }
  }
  private requestRead(generation: number): void {
    if (!this.current(generation)) { return; }
    this.dirty = true;
    if (this.reading) { return; }
    this.reading = true; this.dirty = false;
    this.read(generation).finally((): void => {
      this.reading = false;
      if (this.active && this.dirty) { this.requestRead(this.generation); }
    });
  }
  private async read(generation: number): Promise<void> {
    let watchdog: number = -1;
    try {
      const query = this.sensor.hasDefaultNet();
      const timeout = new Promise<boolean>((resolve, reject): void => {
        watchdog = setTimeout((): void => reject(new Error('Default network query timed out')), 5000);
      });
      const available = await Promise.race([query, timeout]);
      if (this.current(generation) && !this.dirty) { this.emit(available === true ? 'online' : available === false ? 'offline' : 'unknown'); }
    } catch (error) { if (this.current(generation) && !this.dirty) { this.emit('unknown'); } }
    finally { if (watchdog !== -1) { clearTimeout(watchdog); } }
  }
}
