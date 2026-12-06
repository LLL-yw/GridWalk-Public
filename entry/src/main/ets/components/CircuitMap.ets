import { Corners } from '../common/InterfaceStyle';
import { Typography } from '../common/Typography';
import { RaceWeekend } from '../domain/F1Models';
import { CircuitMapInfo, findCircuitMap } from '../data/CircuitCatalog';
import { palette } from '../common/Theme';
import { NameStyle } from '../domain/DisplayPreferences';
import { F1Names } from '../common/F1Names';

/** A geographic circuit outline. No turn numbers or unverified start marker. */
@Component
export struct CircuitMap {
  @Prop race: RaceWeekend;
  @Prop layoutCircuit: string = '';
  @Prop dark: boolean = true;
  @Prop compact: boolean = false;
  @Prop mapHeight: number = 190;
  @Prop showLabel: boolean = true;
  @Prop nameStyle: NameStyle = 'zh';

  private circuitMap(): CircuitMapInfo | undefined {
    return findCircuitMap(this.layoutCircuit || this.race.circuitId || '', this.race.id);
  }

  build() {
    Column({ space: this.compact ? 0 : 8 }) {
      if (this.showLabel && !this.compact) {
        Row({ space: 8 }) {
          Text(F1Names.circuit(this.race.circuitId, this.race.circuit, this.nameStyle))
            .fontSize(13).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
            .layoutWeight(1).maxLines(2)
          if (this.circuitMap()) {
            Text('北向上').fontSize(10).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
          }
        }.width('100%')
      }
      if (this.circuitMap()) {
        Image(this.dark ? this.circuitMap()!.darkResource :
          this.compact ? this.circuitMap()!.coverResource : this.circuitMap()!.lightResource)
          .width('100%').height(this.mapHeight).objectFit(ImageFit.Contain)
          .accessibilityText(`${F1Names.circuit(this.race.circuitId, this.race.circuit, this.nameStyle)}的赛道轮廓，北向上`)
      } else {
        Column({ space: 6 }) {
          Text('暂无赛道地图').fontSize(this.compact ? 11 : 14).fontFamily(Typography.regular)
            .fontColor(palette(this.dark).secondary).textAlign(TextAlign.Center)
          if (!this.compact) {
            Text('此赛道的轮廓数据尚未收录').fontSize(11).fontFamily(Typography.regular)
              .fontColor(palette(this.dark).secondary).textAlign(TextAlign.Center)
          }
        }.width('100%').height(this.mapHeight).justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .padding(this.compact ? 4 : 14)
    .borderRadius(this.compact ? Corners.control : Corners.card)
    .backgroundColor(this.compact ? Color.Transparent : palette(this.dark).surface)
    .accessibilityGroup(true)
  }
}
