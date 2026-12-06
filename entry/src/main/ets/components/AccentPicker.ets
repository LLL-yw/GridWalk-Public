import { Corners, interfaceAccent, normalizeAccent } from '../common/InterfaceStyle';
import { palette } from '../common/Theme';
import { Typography } from '../common/Typography';

@Component
export struct AccentPicker {
  @Prop dark: boolean = false;
  @StorageProp('interfaceAccent') @Watch('restore') accentChoice: string = '';
  @State private draft: string = '';
  @State private error: string = '';
  @State private saving: boolean = false;
  save: (color: string) => Promise<void> = async () => {};

  aboutToAppear(): void { this.restore(); }
  private restore(): void { this.draft = this.accentChoice; this.error = ''; }

  private async apply(color: string): Promise<void> {
    if (this.saving) { return; }
    this.saving = true;
    try {
      await this.save(color);
      this.draft = color; this.error = '';
    } catch (error) {
      this.error = '主题色保存失败，请重试';
    } finally { this.saving = false; }
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Text('主题色').fontFamily(Typography.strong).fontSize(16).fontColor(palette(this.dark).text).layoutWeight(1)
        Button('恢复默认').height(44).fontSize(13).fontColor(palette(this.dark, this.accentChoice).accent)
          .backgroundColor(Color.Transparent).enabled(!this.saving && !!(this.accentChoice || this.draft))
          .onClick(() => { this.apply(''); })
      }.width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(['#AA5429', '#197C76', '#315FAD', '#784E9C', '#AF4566', '#536B3B'], (color: string) => {
          Button() {
            Column().width(28).height(28).borderRadius(14).backgroundColor(color)
              .border({ radius: 14, width: 3, color: this.accentChoice === color ? palette(this.dark).text : Color.Transparent })
              .scale({ x: this.accentChoice === color ? 1.12 : 1, y: this.accentChoice === color ? 1.12 : 1 })
              .animation({ duration: 165, curve: Curve.EaseOut })
          }.type(ButtonType.Circle).width(44).height(44).padding(0).backgroundColor(Color.Transparent)
            .enabled(!this.saving).accessibilityText('主题色 ' + color).accessibilitySelected(this.accentChoice === color)
            .onClick(() => { this.apply(color); })
        }, (color: string) => color)
      }.width('100%')
      Row({ space: 8 }) {
        Column().width(24).height(24).borderRadius(12)
          .backgroundColor(interfaceAccent(this.dark, normalizeAccent(this.draft) || this.accentChoice))
        TextInput({ text: this.draft, placeholder: '#RRGGBB' }).layoutWeight(1).height(44).maxLength(7)
          .borderRadius(Corners.control).accessibilityText('自定义主题色，输入六位十六进制颜色')
          .onChange((value: string) => { this.draft = value; this.error = ''; })
        Button('应用').height(44).fontSize(14).borderRadius(Corners.control)
          .backgroundColor(palette(this.dark, this.accentChoice).accent).fontColor(this.dark ? '#141413' : '#FFFFFF')
          .enabled(!this.saving && this.draft.length > 0)
          .onClick(() => {
            const color = normalizeAccent(this.draft);
            if (color) { this.apply(color); } else { this.error = '请输入六位十六进制颜色，例如 #367D89'; }
          })
      }.width('100%')
      if (this.error) { Text(this.error).fontSize(13).fontColor(palette(this.dark).text) }
    }.alignItems(HorizontalAlign.Start).width('100%').padding(16).borderRadius(Corners.card)
      .backgroundColor(palette(this.dark).surface)
  }
}
