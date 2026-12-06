/** The native sheet moves its surface. Its content settles independently on first appearance. */
@Component
export struct SheetEntrance {
  @BuilderParam content: () => void;
  @State private settled: boolean = false;

  build() {
    Column() { this.content() }.width('100%').height('100%')
      .opacity(this.settled ? 1 : 0.76).translate({ y: this.settled ? 0 : 8 })
      .onAppear(() => {
        this.getUIContext().animateTo({ duration: 190, curve: Curve.EaseOut }, () => { this.settled = true; });
      })
  }
}
