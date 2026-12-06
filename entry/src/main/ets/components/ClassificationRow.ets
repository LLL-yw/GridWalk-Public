import { cardMaterial } from '../common/GlassAction';
import { Typography } from '../common/Typography';
import { palette, podiumColor, alpha } from '../common/Theme';
import { EntityArtwork } from './EntityArtwork';
import { TimingGaps } from '../domain/ClassificationTiming';

export interface ResultCompetitor {
  name: string;
  artwork: string;
  fallback: string;
  portrait: boolean;
}

/** Presentation contract for a classified entry, including multi-driver crews. */
export interface ClassificationEntry {
  position: string;
  competitors: ResultCompetitor[];
  teamMark?: string;
  subtitle: string;
  timing: string;
  details: string[];
  qualifying: string[];
  qualifyingPrefix?: string;
  gaps?: TimingGaps;
  stageGaps?: TimingGaps[];
  stageLabels?: string[];
}

@Component
export struct ClassificationRow {
  @Prop entry: ClassificationEntry = { position: '', competitors: [], subtitle: '', timing: '', details: [], qualifying: [] };
  @Prop dark: boolean = true;
  @State private rowWidth: number = 0;
  @StorageLink('appFontScale') fontScale: number = 1;

  private inlineTiming(): boolean {
    return this.entry.competitors.length <= 1 && (this.entry.timing || '').length <= 13 &&
      this.fontScale < 1.3 && this.rowWidth >= 350 * Math.max(1, this.fontScale);
  }

  private showGaps(gaps?: TimingGaps): boolean {
    return !!gaps && !gaps.firstInStage && !/^(?:P\s*)?0*1$/i.test(this.entry.position.trim());
  }

  private subtitleInset(): number {
    const first = this.entry.competitors[0];
    return this.rowWidth >= 320 && this.fontScale < 1.3 &&
      this.entry.competitors.length === 1 && (first.artwork || (first.portrait && first.fallback)) ? 48 : 0;
  }

  @Builder
  private timing() {
    Text(this.entry.timing).fontSize(14).fontFamily(Typography.strong)
      .fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
      .textAlign(this.inlineTiming() ? TextAlign.End : TextAlign.Start)
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Text(this.entry.position).fontFamily(Typography.strong).fontWeight(FontWeight.Bold)
          .fontColor(podiumColor(Number(this.entry.position), this.dark)).width(32 * Math.max(1, this.fontScale))
          .maxLines(1).minFontSize(10).maxFontSize(/^[a-z]{1,4}$/i.test(this.entry.position) ? 12 : 21)
          .textAlign(TextAlign.Center).padding({ top: 4, bottom: 4 })
          .backgroundColor([1, 2, 3].includes(Number(this.entry.position)) ?
            alpha(podiumColor(Number(this.entry.position), this.dark), this.dark ? '24' : '18') : Color.Transparent)
        Column({ space: 5 }) {
          ForEach(this.entry.competitors, (person: ResultCompetitor) => {
            Row({ space: 10 }) {
              if (person.artwork || (person.portrait && person.fallback)) {
                EntityArtwork({ artworkKey: person.artwork, fallbackText: person.fallback, portrait: person.portrait,
                  artworkSize: 38, dark: this.dark })
              }
              Text(person.name).fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
                .layoutWeight(1)
            }.width('100%')
          }, (person: ResultCompetitor, index: number) => JSON.stringify(person) + index)
          if (this.entry.subtitle || (this.entry.timing && !this.inlineTiming())) {
            Column({ space: 5 }) {
              if (this.entry.subtitle) {
                Row({ space: 6 }) {
                  if (this.entry.teamMark) {
                    EntityArtwork({ artworkKey: this.entry.teamMark, dark: this.dark, artworkSize: 26 })
                  }
                  Text(this.entry.subtitle).fontSize(12).fontFamily(Typography.regular)
                    .fontColor(palette(this.dark).secondary).layoutWeight(1)
                }.width('100%')
              }
              if (this.entry.timing && !this.inlineTiming()) { this.timing() }
            }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: this.subtitleInset() })
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.entry.timing && this.inlineTiming()) { this.timing() }
      }.width('100%').alignItems(VerticalAlign.Top)
      if (this.entry.gaps && this.showGaps(this.entry.gaps) && !this.entry.stageGaps?.length) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.End }) {
          if (this.entry.gaps.interval !== undefined) {
            Text('INT  ' + this.entry.gaps.interval).fontSize(12).fontFamily(Typography.strong)
              .fontColor(palette(this.dark).secondary).margin({ left: 12 })
          }
          Text('LEA  ' + this.entry.gaps.leader).fontSize(12).fontFamily(Typography.strong)
            .fontColor(palette(this.dark).text).margin({ left: 12 })
        }.width('100%')
      }
      ForEach(this.entry.details, (detail: string) => {
        Text(detail).fontSize(12).fontFamily(Typography.regular).lineHeight('18fp').fontColor(palette(this.dark).secondary).width('100%')
      }, (detail: string, index: number) => detail + index)
      if (this.entry.qualifying.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.entry.qualifying, (lap: string, index: number) => {
            Column({ space: 2 }) {
              Text(this.entry.stageLabels?.[index] || (this.entry.qualifyingPrefix || 'Q') + (index + 1)).fontSize(11).fontFamily(Typography.strong).fontWeight(FontWeight.Bold).fontColor(palette(this.dark).secondary)
              Text(lap || '—').fontSize(14).fontFamily(Typography.regular)
                .fontColor(lap ? palette(this.dark).text : palette(this.dark).secondary)
              if (lap && this.entry.stageGaps?.[index] && this.showGaps(this.entry.stageGaps[index])) {
                Text('INT  ' + this.entry.stageGaps[index].interval).fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
                Text('LEA  ' + this.entry.stageGaps[index].leader).fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
              }
            }.alignItems(HorizontalAlign.Start).border({ width: { left: this.fontScale < 1.3 && index > 0 ? 1 : 0 }, color: palette(this.dark).line })
              .width(this.fontScale >= 1.3 ? '100%' : this.entry.qualifying.length === 4 ? '50%' : '33.33%').padding({ left: 6, right: 4, top: 6, bottom: 6 })
          }, (lap: string, index: number) => index + ':' + lap)
        }.width('100%').backgroundColor(palette(this.dark).surface)
          .border({ width: { top: 0.5 }, color: palette(this.dark).line })
      }
    }.width('100%').padding({ top: 12, bottom: 12, left: 10, right: 10 })
      .onAreaChange((_old: Area, area: Area) => {
        const width = Number(area.width);
        if (Number.isFinite(width) && width > 0 && width !== this.rowWidth) { this.rowWidth = width; }
      })
      .attributeModifier(cardMaterial(this.dark, true)).alignItems(HorizontalAlign.Start).accessibilityGroup(true)
  }
}
