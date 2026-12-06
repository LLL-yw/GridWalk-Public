import { Typography } from '../common/Typography';
import { Corners } from '../common/InterfaceStyle';
import { palette } from '../common/Theme';

@Component
export struct SeasonSelector {
  // Ordered newest first, including championship-specific cross-year labels.
  @Prop seasons: string[] = [];
  @Prop season: string = '';
  @Prop dark: boolean = true;
  @Prop busy: boolean = false;
  @Prop label: string = '选择赛季';
  @StorageLink('appFontScale') fontScale: number = 1;
  @State private widthVp: number = 0;
  onChoose: (season: string) => void = () => {};

  private stacked(): boolean {
    // Each equal-width native Select needs its own padding, arrow, and complete label.
    const longestLabel = Math.max(76, this.season.length * 9);
    const menuWidth = 54 + longestLabel * Math.max(1, this.fontScale);
    return this.widthVp > 0 && this.widthVp < 2 * menuWidth + 8;
  }

  private decade(label: string): number {
    return Math.floor(Number(label.slice(0, 4)) / 10) * 10;
  }

  private decades(): number[] {
    const result: number[] = [];
    for (const label of this.seasons) {
      const decade = this.decade(label);
      if (!result.includes(decade)) { result.push(decade); }
    }
    return result;
  }

  private years(decade: number): string[] {
    return this.seasons.filter((label: string): boolean => this.decade(label) === decade);
  }

  @Builder
  private decadePicker() {
    Select(this.decades().map((n: number): SelectOption => ({ value: n + ' 年代' })))
      .value(this.decade(this.season) + ' 年代').selected(this.decades().indexOf(this.decade(this.season)))
      .font({ family: Typography.regular }).fontColor(palette(this.dark).text)
      .borderRadius(Corners.control).backgroundColor(palette(this.dark).surface).width('100%').height(Math.max(44, 28 * this.fontScale + 8))
      .enabled(!this.busy).accessibilityText(this.label + '，年代')
      .onSelect((i: number) => {
        const decade = this.decades()[i];
        if (decade !== undefined && decade !== this.decade(this.season)) { this.onChoose(this.years(decade)[0]); }
      })
  }

  @Builder
  private picker() {
    Select(this.years(this.decade(this.season)).map((value: string): SelectOption => ({ value: value })))
      .selected(this.years(this.decade(this.season)).indexOf(this.season)).value(this.season)
      .font({ family: Typography.regular }).fontColor(palette(this.dark).text)
      .borderRadius(Corners.control).backgroundColor(palette(this.dark).surface).width('100%').height(Math.max(44, 28 * this.fontScale + 8))
      .enabled(!this.busy).accessibilityText(this.label)
      .onSelect((i: number) => {
        const year = this.years(this.decade(this.season))[i];
        if (year && year !== this.season) { this.onChoose(year); }
      })
  }

  build() {
    Column({ space: 6 }) {
      if (this.stacked()) {
        this.decadePicker()
        this.picker()
      } else {
        Row({ space: 8 }) {
          Column() { this.decadePicker() }.layoutWeight(1)
          Column() { this.picker() }.layoutWeight(1)
        }.width('100%')
      }
    }.width('100%').onAreaChange((_old: Area, area: Area) => {
      const width = Number(area.width);
      if (width > 0 && width !== this.widthVp) { this.widthVp = width; }
    })
  }
}
