import { Typography } from '../common/Typography';
import { palette, alpha } from '../common/Theme';
import { StandingRowView } from '../domain/StandingRowView';
import { EntityArtwork } from './EntityArtwork';
import { cardMaterial } from '../common/GlassAction';

@Component
export struct StandingProfile {
  @Prop row: StandingRowView | undefined = undefined;
  @Prop wins: number = 0;
  @Prop ranked: boolean = true;
  @StorageLink('appFontScale') fontScale: number = 1;
  @Prop caption: string = '';
  @Prop dark: boolean = true;

  @Builder
  private stat(label: string, value: string) {
    Column({ space: 2 }) {
      Text(value).fontSize(24).fontFamily(Typography.figures).fontColor(palette(this.dark).text)
      Text(label).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
  }

  @Builder
  private identity(row: StandingRowView) {
    Flex({ direction: this.fontScale >= 1.3 ? FlexDirection.Column : FlexDirection.Row, alignItems: ItemAlign.Start }) {
      EntityArtwork({ artworkKey: row.artworkKey, fallbackText: row.code || row.name, portrait: row.portrait,
        artworkSize: this.fontScale >= 1.3 ? 64 : 82, color: row.color, dark: this.dark, omitMissing: !row.portrait })
      Column({ space: 5 }) {
        if (this.caption) { Text(this.caption).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary) }
        if (row.portrait && row.code && row.code !== row.name) {
          Text(row.code).fontSize(14).fontFamily(Typography.strong).fontColor(palette(this.dark).secondary)
        }
        Text(row.name).fontSize(25).fontFamily(Typography.directoryName).fontColor(palette(this.dark).text)
        if (row.originalName && row.originalName.toLowerCase() !== row.name.toLowerCase()) {
          Text(row.originalName).fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        }
        if (row.subtitle && !(/^\d+ 场胜利$/.test(row.subtitle) && this.wins > 0)) {
          Row({ space: 6 }) {
            if (row.portrait && row.teamMark) {
              EntityArtwork({ artworkKey: row.teamMark, artworkSize: 26, dark: this.dark, omitMissing: true })
            }
            Text(row.subtitle).fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).layoutWeight(1)
          }.width('100%')
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(this.fontScale >= 1.3 ? 0 : 1)
        .width(this.fontScale >= 1.3 ? '100%' : undefined).margin({ left: this.fontScale >= 1.3 ? 0 : 12, top: this.fontScale >= 1.3 ? 8 : 0 })
    }.width('100%')
  }

  build() {
    Column({ space: 14 }) {
      if (this.row) {
        this.identity(this.row)
        if (this.ranked) {
          Divider().color(palette(this.dark).line)
          Row({ space: 10 }) {
            this.stat('排名', this.row.positionLabel || (this.row.position > 0 ? 'P' + this.row.position : '—'))
            this.stat(this.row.provisional ? '暂计积分' : '积分', this.row.pending ? '—' : this.row.points.toString())
            if (this.wins > 0) { this.stat('分站胜利', this.wins.toString()) }
          }.width('100%')
        }
      }
    }.width('100%').padding(16).alignItems(HorizontalAlign.Start).attributeModifier(cardMaterial(this.dark))
      .linearGradient({ angle: 115, colors: [
        [alpha(/^#[a-f0-9]{6}$/i.test(this.row?.color || '') ? this.row!.color : palette(this.dark).accent, this.dark ? '27' : '16'), 0],
        [Color.Transparent, 0.78]] })
  }
}
