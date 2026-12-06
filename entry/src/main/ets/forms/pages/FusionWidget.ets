import { FusionSurface } from '../components/FusionSurface';

const widgetStorage: LocalStorage = new LocalStorage();
@Entry(widgetStorage)
@Component
struct FusionWidget {
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('fusionVenues') venues: string[] = [];
  @LocalStorageProp('fusionGroups') groups: string[] = [];
  @LocalStorageProp('fusionSeries') series: string[] = [];
  @LocalStorageProp('sessionLabels') labels: string[] = [];
  @LocalStorageProp('sessionTimes') times: string[] = [];
  @LocalStorageProp('sessionStarts') starts: string[] = [];
  @LocalStorageProp('sessionEnds') ends: string[] = [];
  @LocalStorageProp('sessionStates') states: string[] = [];
  @LocalStorageProp('trackModel') model: string = '';
  @LocalStorageProp('circuitId') circuit: string = '';
  @LocalStorageProp('sessionClock') clock: number = 0;
  @LocalStorageProp('fontScale') cardFontScale: number = 1;
  @LocalStorageProp('title') empty: string = '正在读取赛程';
  @LocalStorageProp('subtitle') subtitle: string = '';
  @LocalStorageProp('metric') metric: string = '';
  @LocalStorageProp('metricUnit') metricUnit: string = '';
  build() {
    Column() {
      FusionSurface({ venues: this.venues, groups: this.groups, series: this.series, labels: this.labels, times: this.times,
        starts: this.starts, ends: this.ends, states: this.states, clock: this.clock, model: this.model, circuit: this.circuit,
        empty: this.empty, subtitle: this.subtitle, metric: this.metric, metricUnit: this.metricUnit, fontScale: this.cardFontScale })
    }.width('100%').height('100%').onClick(() => {
      postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: { kind: 'fusion', formId: this.formId } })
    })
  }
}
