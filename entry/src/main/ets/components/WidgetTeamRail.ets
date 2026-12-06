import { palette, alpha } from '../common/Theme';
import { Typography } from '../common/Typography';

export interface TeamChoice { id: string; label: string; color: string; }

@Component
export struct WidgetTeamRail {
  @Prop choices: TeamChoice[] = [];
  @Prop selected: string = '';
  @Prop dark: boolean = false;
  @Prop accent: string = '';
  @Prop loading: boolean = false;
  onSelect: (id: string) => void = () => {};

  build() {
    if (this.choices.length) {
      List({ space: 8, initialIndex: Math.max(0, this.choices.findIndex((team: TeamChoice): boolean => team.id === this.selected)) }) {
        ForEach(this.choices, (team: TeamChoice) => {
          ListItem() {
            Button(team.label).fontSize(12).fontFamily(Typography.regular).height(44)
              .accessibilitySelected(this.selected === team.id)
              .backgroundColor(this.selected === team.id ? alpha(team.color || this.accent, '35') : palette(this.dark).elevated)
              .fontColor(palette(this.dark).text).onClick(() => this.onSelect(team.id))
          }
        }, (team: TeamChoice): string => JSON.stringify([team.id, team.label, team.color]))
      }.listDirection(Axis.Horizontal).scrollBar(BarState.Off).width('100%').height(48)
    } else {
      Text(this.loading ? '正在读取赛季积分…' : '该赛季暂无可选对象')
        .fontSize(14).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
    }
  }
}
