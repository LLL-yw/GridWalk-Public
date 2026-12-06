import { Typography } from '../common/Typography';
import { palette } from '../common/Theme';

@Component
export struct CalendarDateIndex {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop date: string = '';
  @Prop round: number = 0;
  @Prop active: boolean = false;
  @Prop dark: boolean = true;

  build() {
    Column({ space: 3 }) {
      if (this.date) {
        Text(this.date).fontFamily(Typography.strong).fontSize(this.date.length > 5 ? 13 : 19)
          .fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text).maxLines(1)
      }
      if (this.round > 0) {
        Text('R' + this.round.toString().padStart(2, '0')).fontSize(11).letterSpacing(1)
        .fontFamily(Typography.strong).fontColor(palette(this.dark).secondary).maxLines(1)
      }
    }.alignItems(HorizontalAlign.Start).constraintSize({ minWidth: this.date.length > 5 ? '88fp' : '74fp' })
      .padding({ left: 8, right: 3 })
      .border({ width: { left: 2 }, color: this.active ? palette(this.dark, this.accentChoice).accent : palette(this.dark).line })
  }
}
