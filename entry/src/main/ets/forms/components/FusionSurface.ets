import { WidgetSurface } from './WidgetSurface';

@Component
export struct FusionSurface {
  @Prop venues: string[] = [];
  @Prop groups: string[] = [];
  @Prop series: string[] = [];
  @Prop labels: string[] = [];
  @Prop times: string[] = [];
  @Prop starts: string[] = [];
  @Prop ends: string[] = [];
  @Prop states: string[] = [];
  @Prop clock: number = 0;
  @Prop model: string = '';
  @Prop circuit: string = '';
  @Prop empty: string = '正在读取赛程';
  @Prop subtitle: string = '';
  @Prop metric: string = '';
  @Prop metricUnit: string = '';
  @Prop fontScale: number = 1;

  build() {
    WidgetSurface({ kind: 'fusion', wide: true, title: this.empty, badge: '',
      subtitle: [this.groups[0],this.subtitle].filter((s: string): boolean => !!s).join(' · '),
      metric: this.metric, metricUnit: this.metricUnit, secondary: this.empty,
      trackModel: this.model, circuitId: this.circuit, fontScale: this.fontScale,
      venues: this.venues, groups: this.groups, sessionSeries: this.series,
      sessionLabels: this.labels, sessionTimes: this.times, sessionStarts: this.starts,
      sessionEnds: this.ends, sessionStates: this.states, sessionClock: this.clock })
  }
}
