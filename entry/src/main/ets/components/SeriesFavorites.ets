import { WidgetSessionText } from '../forms/WidgetSessionText';
import { detailSheet } from '../common/DetailSheet';
import { palette } from '../common/Theme';
import { Typography } from '../common/Typography';
import { RegionalWidget, WidgetCompetitor } from '../forms/RegionalWidget';
import { savedStanding, favoriteName } from '../domain/FavoriteRoster';

@Component
export struct SeriesFavorites {
  @Prop @Watch('reset') series: string = '';
  @Prop drivers: WidgetCompetitor[] = [];
  @Prop teams: WidgetCompetitor[] = [];
  @Prop driver: string = '';
  @Prop team: string = '';
  @Prop busy: boolean = false;
  @Prop saving: boolean = false;
  @Prop dark: boolean = true;
  @Prop driverYear: number = 0;
  @Prop teamYear: number = 0;
  onPick: (series: string, kind: 'driver' | 'team', row: WidgetCompetitor) => Promise<boolean> = async () => false;
  onRetry: () => void = () => {};
  @State private opened: boolean = false;
  @State private choosingDriver: boolean = true;
  @State private query: string = '';
  @State private error: string = '';

  private reset(): void { this.opened = false; this.query = ''; this.error = ''; }
  private label(driver: boolean): string {
    return driver ? '车手' : this.series === 'IndyCar' ? '引擎制造商' : this.series === 'WEC' ? '制造商' :
      this.series === 'FE' ? '车队或制造商' : '车队';
  }
  private title(row: WidgetCompetitor): string {
    const kind = row.kind === 'manufacturers' ? '制造商' : row.kind === 'teams' ? '车队' : '';
    const name = row.kind === 'drivers' ? row.name : WidgetSessionText.teamLabel(this.series, row.name);
    return [name, row.group, this.series === 'FE' ? kind : ''].filter((s: string): boolean => !!s).join(' · ');
  }
  private async pick(row: WidgetCompetitor): Promise<void> {
    const series = this.series;
    const ok = await this.onPick(series, this.choosingDriver ? 'driver' : 'team', row);
    if (this.series !== series) { return; }
    if (ok) { this.opened = false; } else { this.error = '未能保存关注，请重试'; }
  }
  private choicesForPicker(): WidgetCompetitor[] {
    const rows = this.choosingDriver ? this.drivers : this.teams;
    const query = this.query.trim().toLowerCase();
    return query ? rows.filter((r: WidgetCompetitor): boolean => this.title(r).toLowerCase().includes(query)) : rows;
  }

  private selectedChoice(): string {
    return savedStanding(this.choosingDriver ? this.drivers : this.teams, this.choosingDriver ? this.driver : this.team)?.id || '';
  }

  @Builder
  private choiceList() {
    if (!this.choicesForPicker().length) {
      Text('没有匹配的选项').fontColor(palette(this.dark).secondary)
    } else {
      List() {
        ForEach(this.choicesForPicker(), (row: WidgetCompetitor) => {
          ListItem() {
            Button((row.id === this.selectedChoice() ? '✓  ' : '') + this.title(row))
              .type(ButtonType.Normal).width('100%').constraintSize({ minHeight: 48 })
              .fontFamily(Typography.regular).fontColor(palette(this.dark).text)
              .backgroundColor(palette(this.dark).surface).enabled(!this.saving)
              .accessibilitySelected(row.id === this.selectedChoice()).onClick(() => { this.pick(row); })
          }
        }, (row: WidgetCompetitor): string => row.id + ':' + (row.id === this.selectedChoice()))
      }.layoutWeight(1).width('100%')
    }
  }
  @Builder
  private choices() {
    Column({ space: 8 }) {
      Search({ placeholder: '搜索' + this.label(this.choosingDriver), value: this.query })
        .onChange((value: string) => { this.query = value; })
      if (this.error) { Text(this.error).fontColor(palette(this.dark).text) }
      this.choiceList()
    }.width('100%').height('100%').padding(16)
  }
  private entryText(driver: boolean): string {
    const rows = driver ? this.drivers : this.teams;
    const value = driver ? this.driver : this.team;
    const year = driver ? this.driverYear : this.teamYear;
    const season = year && (this.series === 'FE' || this.series === 'WEC') ? RegionalWidget.label(this.series, year) :
      year ? year.toString() : '';
    const selected = savedStanding(rows, value);
    return this.label(driver) + ' · ' + ((selected ? this.title(selected) : favoriteName(value)) ||
      (rows.length ? '选择关注' : this.busy ? '正在读取' : (driver ? '暂无参赛名单' : '暂无积分名单'))) + (season ? '  ' + season : '');
  }

  @Builder
  private entry(driver: boolean) {
    Button() {
      Text(this.entryText(driver)).fontFamily(Typography.regular).fontColor(palette(this.dark).text)
        .textAlign(TextAlign.Center)
    }.width('100%').constraintSize({ minHeight: 48 }).backgroundColor(palette(this.dark).surface)
      .enabled((driver ? this.drivers.length : this.teams.length) > 0 && !this.saving)
      .accessibilityText(this.entryText(driver))
      .onClick(() => { this.choosingDriver = driver; this.query = ''; this.error = ''; this.opened = true; })
  }
  build() {
    Column({ space: 10 }) {
      this.entry(true)
      this.entry(false)
      if (!this.busy && (!this.drivers.length || !this.teams.length)) {
        Button('重新读取名单').onClick(() => this.onRetry())
      }
    }.width('100%').bindSheet($$this.opened, this.choices, detailSheet(this.dark, this.series + ' · 选择支持的' + this.label(this.choosingDriver)))
  }
}
