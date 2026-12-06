import { WidgetSurface } from '../components/WidgetSurface';
import { isWideWidget } from '../WidgetLayout';

const widgetStorage: LocalStorage = new LocalStorage();

@Entry(widgetStorage)
@Component
struct RaceWidget {
  @LocalStorageProp('seasonReview') seasonReview: boolean = false;
  @LocalStorageProp('trackModel') trackModel: string = '';
  @LocalStorageProp('fontScale') fontScale: number = 1;
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('entityId') entityId: string = '';
  @LocalStorageProp('artworkKey') artworkKey: string = '';
  @LocalStorageProp('circuitId') circuitId: string = '';
  @LocalStorageProp('dark') dark: boolean = false;
  @LocalStorageProp('cardSeries') cardSeries: string = '';
  @LocalStorageProp('kind') kind: string = 'race';
  @LocalStorageProp('heading') heading: string = '赛季概览';
  @LocalStorageProp('title') title: string = '正在读取赛季';
  @LocalStorageProp('subtitle') subtitle: string = 'GridWalk';
  @LocalStorageProp('metric') metric: string = '—';
  @LocalStorageProp('metricUnit') metricUnit: string = '';
  @LocalStorageProp('secondary') secondary: string = '打开 App 查看';
  @LocalStorageProp('detailLine1') detailLine1: string = '';
  @LocalStorageProp('detailLine2') detailLine2: string = '';
  @LocalStorageProp('sessionStarts') sessionStarts: string[] = [];
  @LocalStorageProp('sessionEnds') sessionEnds: string[] = [];
  @LocalStorageProp('sessionStates') sessionStates: string[] = [];
  @LocalStorageProp('sessionClock') sessionClock: number = 0;
  @LocalStorageProp('sessionLabels') sessionLabels: string[] = [];
  @LocalStorageProp('sessionTimes') sessionTimes: string[] = [];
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
      WidgetSurface({ wide: this.wide,
        fontScale: this.fontScale,
        artworkKey: this.artworkKey,
        circuitId: this.circuitId,
        seasonReview: this.seasonReview, trackModel: this.trackModel,
        dark: this.dark,
        kind: this.kind, cardSeries: this.cardSeries,
        heading: this.heading,
        title: this.title,
        subtitle: this.subtitle,
        metric: this.metric,
        metricUnit: this.metricUnit,
        secondary: this.secondary,
        detailLine1: this.detailLine1,
        detailLine2: this.detailLine2,
        sessionStarts: this.sessionStarts, sessionEnds: this.sessionEnds, sessionStates: this.sessionStates, sessionClock: this.sessionClock,
        sessionLabels: this.sessionLabels,
        sessionTimes: this.sessionTimes,
        footer: this.footer,
        badge: this.badge,
        accentColor: this.accentColor,
        surfaceColor: this.surfaceColor,
        textColor: this.textColor,
        mutedColor: this.mutedColor,
        lineColor: this.lineColor,
        glowColor: this.glowColor })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.surfaceColor)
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
          kind: 'race',
          entityId: this.entityId,
          formId: this.formId
        }
      });
    })
  }
}

