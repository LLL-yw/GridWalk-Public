@Component
export struct DetailGlass {
  @Prop dark: boolean = false;
  @StorageProp('detailSheetDepth') private depth: number = 0;

  build() {
    Column().width('100%').height('100%')
      .backdropBlur(this.depth > 0 ? 12 : 0)
      .linearGradient({ direction: GradientDirection.Bottom, colors: [
        [this.dark ? '#18000000' : '#24FFFFFF', 0], [this.dark ? '#0A000000' : '#08FFFFFF', 1]
      ] })
      .opacity(this.depth > 0 ? 1 : 0)
      .animation({ duration: 240, curve: Curve.EaseOut })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }
}
