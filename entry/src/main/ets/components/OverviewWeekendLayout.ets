@Component
export struct OverviewWeekendLayout {
  @Prop wide: boolean = false;
  @Prop hasWeekend: boolean = true;
  @BuilderParam coverContent: () => void;
  @BuilderParam panelContent: () => void;

  build() {
    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
      Column({ space: 4 }) { this.coverContent() }
        .width(this.wide && this.hasWeekend ? '48.5%' : '100%').margin({ bottom: this.wide ? 0 : 14 })
      if (this.hasWeekend) {
        Column() { this.panelContent() }.width(this.wide ? '48.5%' : '100%')
      }
    }.width('100%')
  }
}
