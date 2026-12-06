import { palette } from '../common/Theme';
import { cardMaterial } from '../common/GlassAction';
import { ArchiveRound, ArchiveSeries, RacingArchive } from '../data/RacingArchive';

@Component
export struct SeasonOpening {
  @Prop series: string;
  @Prop season: string;
  @Prop dark: boolean;
  @Prop now: number = Date.now();
  onCalendar?: () => void;
  private rounds(): ArchiveRound[] {
    const rounds = RacingArchive.upcoming(this.series as ArchiveSeries);
    return rounds.length && rounds[rounds.length-1].dates.slice(0,4) === this.season.slice(-4) &&
      RacingArchive.notStarted(rounds[0].dates, this.now) ? rounds : [];
  }
  build() {
    if (this.rounds().length) {
      Column({ space: 8 }) {
        Text(this.season + ' 赛季尚未开赛').fontSize(21).fontWeight(FontWeight.Bold).fontColor(palette(this.dark).text)
        Text('揭幕站  ·  ' + this.rounds()[0].name).fontSize(16).fontColor(palette(this.dark).text)
        Text(this.rounds()[0].dates + '   ·   已公布 ' + this.rounds().length + ' 站').fontSize(13).fontColor(palette(this.dark).secondary)
        if (this.onCalendar) { Button('查看赛历').fontSize(14).onClick(() => this.onCalendar?.()) }
      }.width('100%').padding(18).alignItems(HorizontalAlign.Start).attributeModifier(cardMaterial(this.dark))
    }
  }
}
