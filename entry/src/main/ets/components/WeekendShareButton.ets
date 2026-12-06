import { Typography } from '../common/Typography';
import { glassAction } from '../common/GlassAction';
import { palette } from '../common/Theme';

@Component
export struct WeekendShareButton {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop dark: boolean = true;
  @Prop sharing: boolean = false;
  onShare: () => void = () => {};

  build() {
    Button(this.sharing ? '正在打开分享…' : '分享这个比赛周末').height(44).width('100%').fontSize(13)
      .fontFamily(Typography.regular).fontColor(palette(this.dark, this.accentChoice).accent)
      .type(ButtonType.Normal).attributeModifier(glassAction(this.dark)).enabled(!this.sharing).onClick(() => this.onShare())
  }
}
