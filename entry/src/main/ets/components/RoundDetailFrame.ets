import { RoundPalette, roundPalette } from '../data/RoundPalette';

@Component
export struct RoundDetailFrame {
  @Prop dark: boolean = true;
  @Prop colors: RoundPalette = roundPalette('', '');
  @BuilderParam content: () => void;

  build() {
    Column({ space: 0 }) { this.content() }
      .alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .linearGradient({ angle: 114, colors: this.dark ? [[this.colors.night, 0], [this.colors.mid, 0.57], [this.colors.glow, 1]] :
        [[this.colors.paper, 0], [this.colors.wash, 0.57], [this.colors.tint, 1]] })
  }
}
