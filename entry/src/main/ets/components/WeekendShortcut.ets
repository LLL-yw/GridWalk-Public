import { palette, alpha } from '../common/Theme';
import { Typography } from '../common/Typography';

@Component
export struct WeekendShortcut {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop dark: boolean = false;
  @Prop buttonWidth: number = 52;
  @State private pressed: boolean = false;
  @State private lightX: number = 24;
  @State private lightY: number = 16;
  onOpen: () => void = () => {};

  build() {
    Button({ type: ButtonType.Capsule, stateEffect: false }) {
      Row() {
        Text('周末').fontFamily(Typography.strong).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(this.accentChoice ? palette(this.dark, this.accentChoice).accent : this.dark ? '#FFF2DD' : '#49280F').textAlign(TextAlign.Center)
      }.width(this.buttonWidth).constraintSize({ minHeight: 48 }).justifyContent(FlexAlign.Center)
        .padding({ left: 6, right: 6, top: 9, bottom: 9 })
        .backgroundColor(this.accentChoice ? (this.dark ? '#D9252728' : '#D9FFFFFF') : this.dark ? '#D536271E' : '#D9F1D7BA')
        .radialGradient({ center: [this.pressed ? this.lightX + 'vp' : '18%', this.pressed ? this.lightY + 'vp' : '0%'],
          radius: '62vp', colors: [[this.accentChoice ? alpha(palette(this.dark, this.accentChoice).accent, this.pressed ? '53' : '29') : this.pressed ? (this.dark ? '#85E2A572' : '#E6FFFAE8') :
            (this.dark ? '#344F392B' : '#8FFFF3E3'), 0], ['#00FFD7AE', 1]] })
    }.height('auto').padding(0)
      .backgroundColor(Color.Transparent)
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .border({ width: 1, color: this.accentChoice ? alpha(palette(this.dark, this.accentChoice).accent, '65') : this.dark ? '#9FFFE0BF' : '#66FFD5A6' })
      .clip(true)
      .shadow({ radius: this.pressed ? 5 : 9, color: '#5037190B', offsetY: this.pressed ? 1 : 3 })
      .scale({ x: this.pressed ? 0.97 : 1, y: this.pressed ? 0.97 : 1 })
      .animation({ duration: 150, curve: Curve.EaseOut })
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          if (event.touches.length > 0) {
            this.lightX = event.touches[0].x;
            this.lightY = event.touches[0].y;
          }
          this.pressed = true;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel ||
          (event.type === TouchType.Move && this.pressed && event.touches.length > 0 &&
            (Math.abs(event.touches[0].x - this.lightX) > 8 || Math.abs(event.touches[0].y - this.lightY) > 8))) {
          this.pressed = false;
        }
      })
      .onClick(() => this.onOpen()).accessibilityText('打开比赛周末详情')
  }
}
