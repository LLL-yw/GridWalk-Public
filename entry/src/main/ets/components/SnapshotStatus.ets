import { Typography } from '../common/Typography';
import { palette } from '../common/Theme';

@Component
export struct SnapshotStatus {
  @Prop caption: string = '';
  @Prop syncing: boolean = false;
  @Prop dark: boolean = true;

  build() {
    Text(this.caption + (this.syncing ? ' · 正在同步' : '')).fontFamily(Typography.regular).fontSize(13).lineHeight('20fp')
      .fontColor(palette(this.dark).secondary).width('100%')
  }
}

@Component
export struct SeasonProgress {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop done: number = 0;
  @Prop total: number = 0;
  @Prop dark: boolean = true;
  @Prop caption: string = '已完赛';
  build() {
    Row({ space: 12 }) {
      Progress({ value: this.done, total: this.total, type: ProgressType.Linear })
        .color(palette(this.dark, this.accentChoice).accent).backgroundColor(palette(this.dark).elevated).layoutWeight(1)
        .accessibilityText(`${this.caption} ${this.done} 站，共 ${this.total} 站`)
      Text(`${this.done} / ${this.total} 站`).fontSize(11).fontFamily(Typography.regular)
        .fontColor(palette(this.dark).secondary)
    }.width('100%').padding({ bottom: 6 })
  }
}
