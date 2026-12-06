import { WidgetSurface } from '../components/WidgetSurface';
import { isWideWidget } from '../WidgetLayout';

const widgetStorage: LocalStorage = new LocalStorage();

@Entry(widgetStorage)
@Component
struct TeamWidget {
  @LocalStorageProp('cardSeries') cardSeries: string = '';
  @LocalStorageProp('cardYear') cardYear: number = 0;
  @LocalStorageProp('posterGroup') teamGroup: string = '';
  @LocalStorageProp('position') standingRank: number = 0;
  @LocalStorageProp('driverNames') driverNames: string[] = [];
  @LocalStorageProp('carPhoto') carPhoto: string = '';
  @LocalStorageProp('driverNumbers') driverNumbers: string[] = [];
  @LocalStorageProp('q3Count') q3Count: number = -1;
  @LocalStorageProp('gapAhead') gapAhead: number = -1;
  @LocalStorageProp('pointsFinishes') pointsFinishes: number = -1;
  @LocalStorageProp('podiums') podiums: number = -1;
  @LocalStorageProp('poles') poles: number = -1;
  @LocalStorageProp('wins') wins: number = 0;
  @LocalStorageProp('fontScale') fontScale: number = 1;
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('entityId') entityId: string = '';
  @LocalStorageProp('artworkKey') artworkKey: string = '';
  @LocalStorageProp('circuitId') circuitId: string = '';
  @LocalStorageProp('dark') dark: boolean = false;
  @LocalStorageProp('kind') kind: string = 'team';
  @LocalStorageProp('heading') heading: string = '赛季概览';
  @LocalStorageProp('title') title: string = '正在读取赛季';
  @LocalStorageProp('subtitle') subtitle: string = 'GridWalk';
  @LocalStorageProp('metric') metric: string = '—';
  @LocalStorageProp('metricUnit') metricUnit: string = '';
  @LocalStorageProp('secondary') secondary: string = '打开 App 查看';
  @LocalStorageProp('detailLine1') detailLine1: string = '';
  @LocalStorageProp('detailLine2') detailLine2: string = '';
  @LocalStorageProp('footer') footer: string = '等待同步';
  @LocalStorageProp('badge') badge: string = '待更新';
  @LocalStorageProp('accentColor') accentColor: string = '#E54735';
  @LocalStorageProp('backgroundColor') surfaceColor: string = '#F6F7F9';
  @LocalStorageProp('textColor') textColor: string = '#151B26';
  @LocalStorageProp('mutedColor') mutedColor: string = '#626B7B';
  @LocalStorageProp('lineColor') lineColor: string = '#1A151B26';
  @LocalStorageProp('glowColor') glowColor: string = '#FFFFFF';
  @State wide: boolean = false;

  build() {
    Row() {
      if (this.formId) {
        WidgetSurface({ wide: this.wide,
          fontScale: this.fontScale,
          artworkKey: this.artworkKey,
          circuitId: this.circuitId,
          standingRank: this.standingRank,
          wins: this.wins, podiums: this.podiums, pointsFinishes: this.pointsFinishes, gapAhead: this.gapAhead, q3Count: this.q3Count, poles: this.poles,
          driverNames: this.driverNames, carPhoto: this.carPhoto, driverNumbers: this.driverNumbers,
          dark: this.dark,
          kind: this.kind, cardSeries: this.cardSeries, cardYear: this.cardYear, teamId: this.entityId, teamGroup: this.teamGroup,
          heading: this.heading,
          title: this.title,
          subtitle: this.subtitle,
          metric: this.metric,
          metricUnit: this.metricUnit,
          secondary: this.secondary,
          detailLine1: this.detailLine1,
          detailLine2: this.detailLine2,
          footer: this.footer,
          badge: this.badge,
          accentColor: this.accentColor,
          surfaceColor: this.surfaceColor,
          textColor: this.textColor,
          mutedColor: this.mutedColor,
          lineColor: this.lineColor,
          glowColor: this.glowColor })
      } else {
        Image($r('app.media.app_icon')).width(32).height(32).objectFit(ImageFit.Contain).opacity(0.55)
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.formId ? this.surfaceColor : '#101014')
    .onAppear(() => {
      // A resized launcher node may mount before receiving any custom binding.
      if (!this.formId) { postCardAction(this, { action: 'message', params: { request: 'restoreFocus' } }); }
    })
    // onSizeChange supports ArkTS cards from API 12 and follows host resizing.
    .onSizeChange((_oldValue: SizeOptions, newValue: SizeOptions) => {
      const nextWide: boolean = isWideWidget(newValue.width as number, newValue.height as number, this.wide);
      if (nextWide !== this.wide) {
        this.wide = nextWide;
      }
    })
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: {
          kind: 'team',
          entityId: this.entityId,
          formId: this.formId
        }
      });
    })
  }
}

