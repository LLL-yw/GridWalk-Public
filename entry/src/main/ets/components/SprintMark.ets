import { Corners } from '../common/InterfaceStyle';
import { palette } from '../common/Theme';

@Component
export struct SprintMark {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop dark: boolean = true;
  build() {
    Text('冲刺').fontSize(11).fontWeight(FontWeight.Bold).fontColor(palette(this.dark, this.accentChoice).accent)
      .padding({ left: 5, right: 5, top: 2, bottom: 2 }).borderRadius(Corners.badge)
      .border({ radius: Corners.badge, width: 0.8, color: palette(this.dark, this.accentChoice).accent }).accessibilityText('冲刺周末')
  }
}
