@Component
export struct DetailSheetBody {
  scroller: Scroller = new Scroller();
  @BuilderParam content: () => void;

  build() {
    Scroll(this.scroller) {
      Column({ space: 12 }) {
        this.content()
      }.width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 4, bottom: 32 })
    }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Auto)
  }
}
