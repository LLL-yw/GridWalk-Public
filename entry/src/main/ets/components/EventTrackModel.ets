import { detailTransition, Corners } from '../common/InterfaceStyle';
import { roundName } from '../data/RoundNames';
import { flatTrackPath, homeCover } from '../data/HomeCoverArtwork';
import { circuitVenueName, publishedVenue } from '../data/CircuitVenueNames';
import { common } from '@kit.AbilityKit';
import { ModelCredit, RaceEvidence, eventTrackKey, readDirectory, widgetTrackModel } from '../data/EventTrackDirectory';

@Component
export struct EventTrackModel {
  @Prop @Watch('load') eventKey: string;
  @Prop @Watch('load') alternateKey: string = '';
  @Prop dark: boolean = true;
  @Prop heading: string = '';
  @Prop venue: string = '';
  @Prop eyebrow: string = '';
  @Prop dates: string = '';
  @Prop classifiedLaps: number = 0;
  @Prop compact: boolean = false;
  @State private model: string = '';
  @State private info: ModelCredit | undefined = undefined;
  @State private ready: boolean = false;
  @State private evidence: RaceEvidence | undefined = undefined;
  private revision: number = 0;

  aboutToAppear(): void { this.load(); }
  aboutToDisappear(): void { this.revision++; }

  private async load(): Promise<void> {
    const revision = ++this.revision;
    this.model = '';
    this.info = undefined;
    this.ready = false;
    this.evidence = undefined;
    try {
      const book = await readDirectory(this.getUIContext().getHostContext() as common.UIAbilityContext);
      if (revision !== this.revision) { return; }
      const key = eventTrackKey(book, this.eventKey, this.alternateKey);
      const id = widgetTrackModel(book, this.eventKey, this.alternateKey);
      if (id && book.models[id]) {
        this.info = book.models[id];
        this.model = id;
        this.evidence = book.evidence[key];
      }
    } catch (error) { /* A missing local model must not hide the race results. */ }
    if (revision === this.revision) { this.ready = true; }
  }

  private venueTitle(): string {
    if (this.venue && this.venue !== this.heading) { return this.venue; }
    return publishedVenue(this.eventKey) || circuitVenueName(this.model);
  }

  @Builder
  private fact(value: string, caption: string) {
    Column({ space: 1 }) {
      Text(value).fontWeight(FontWeight.Bold).fontSize(19).fontColor(this.dark ? '#FFFFFF' : '#172028')
      Text(caption).fontSize(11).fontColor(this.dark ? '#CFD3D8' : '#4B5156')
    }.alignItems(HorizontalAlign.Start).margin({ right: 18, top: 8 })
  }

  build() {
    Column({ space: 4 }) {
      if (this.heading) {
        Column({ space: 4 }) {
          Text(this.eyebrow).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.dark ? '#CFD3D8' : '#4B5156')
          Text(roundName(this.heading, this.eventKey)).fontSize(25).fontWeight(FontWeight.Bold).fontColor(this.dark ? '#FFFFFF' : '#172028')
          if (this.venueTitle()) {
            Text(this.venueTitle()).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.dark ? '#E8E9EA' : '#32404B')
          }
          if (this.dates) { Text(this.dates).fontSize(13).fontColor(this.dark ? '#CFD3D8' : '#4B5156') }
          Flex({ wrap: FlexWrap.Wrap }) {
            if (this.info?.length) { this.fact(this.info.length.toFixed(3) + ' km', '赛道长度') }
            if (this.info?.turns) { this.fact(this.info.turns.toString(), '弯道') }
            if (this.classifiedLaps > 0) { this.fact(this.classifiedLaps.toString(), '完赛圈数') }
          }.width('100%')
        }.alignItems(HorizontalAlign.Start).width('100%').padding(14)
          .border({ width: { left: 3 }, color: this.dark ? this.info?.rim || '#A5ADB4' : this.info?.face || '#65717C' })
      }
      if (this.info && this.model) {
          Image($rawfile('event-tracks/' + this.model + '.webp'))
            .width('100%').height(this.compact ? 158 : 188).objectFit(ImageFit.Contain)
            .accessibilityText(this.info.title + ' · 赛道立体轮廓')
        if (this.evidence?.variant) {
          Text(this.evidence.variant).fontSize(12).fontColor(this.dark ? '#CACDD0' : '#495058')
        }
      } else if (homeCover(this.eventKey)[1]) {
        Image($rawfile(flatTrackPath(homeCover(this.eventKey)[1], this.dark)))
          .width('100%').height(this.compact ? 158 : 188).objectFit(ImageFit.Contain)
          .padding(8)
          .accessibilityText(this.heading + '平面赛道图')
      } else if (this.ready) {
        Text('当场赛道布局待核实').fontSize(12).fontColor(this.dark ? '#CACDD0' : '#495058')
      }
    }.width('100%').borderRadius(this.heading ? Corners.card : 0).transition(detailTransition())
      .linearGradient({ angle: 130, colors: this.heading ?
        [[this.dark ? '#101317' : '#FAFAF9', 0.0],
         [(this.dark ? '#55' : '#29') + (this.info?.face || '#747D88').slice(1), 1.0]] :
        [[Color.Transparent, 0.0], [Color.Transparent, 1.0]] })
  }
}
