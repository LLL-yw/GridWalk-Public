import { palette } from '../common/Theme';
import { F1MediaCatalog } from '../data/F1MediaCatalog';
import { teamMarkResource } from '../data/TeamMarkResource';

/** Local artwork with a readable identity fallback for missing or failed assets. */
@Component
export struct EntityArtwork {
  @Prop @Watch('resetArtwork') artworkKey: string = '';
  @Prop fallbackText: string = '';
  @Prop color: string = '#6783A2';
  @Prop @Watch('resetArtwork') dark: boolean = true;
  @Prop fullPortrait: boolean = false;
  @Prop showTeamFallback: boolean = false;
  @Prop omitMissing: boolean = false;
  @Prop artworkSize: number = 48;
  @Prop @Watch('resetArtwork') portrait: boolean = false;
  @State private failed: boolean = false;

  private resetArtwork(): void {
    this.failed = false;
  }

  private resource(): Resource | string | undefined {
    if (this.portrait && this.artworkKey.startsWith('file://')) { return this.artworkKey; }
    if (!this.portrait) { return teamMarkResource(this.artworkKey, this.dark); }
    if (this.artworkKey.startsWith('rosters/') || this.artworkKey.startsWith('season-portraits/')) {
      return $rawfile(this.artworkKey);
    }
    return F1MediaCatalog.resource(this.artworkKey);
  }

  private initials(): string {
    const words: string[] = this.fallbackText.trim().split(/\s+/);
    if (words.length > 1) {
      return words.map((word: string) => word.slice(0, 1)).join('').slice(0, 3).toUpperCase();
    }
    return this.fallbackText.slice(0, 3).toUpperCase() || 'F1';
  }

  build() {
    if (!this.omitMissing || (!this.failed && this.resource() !== undefined)) {
    Stack({ alignContent: Alignment.Center }) {
      if (!this.failed && this.resource() !== undefined) {
        ForEach([this.artworkKey + ':' + this.portrait + ':' + this.dark], (request: string) => {
          Image(this.resource()!)
          .width(this.portrait ? '100%' : '92%')
          .height(this.portrait ? '100%' : '92%')
          .objectFit(ImageFit.Contain)
          .onError(() => { if (request === this.artworkKey + ':' + this.portrait + ':' + this.dark) { this.failed = true; } })
        }, (request: string) => request)
      } else if (this.portrait || this.showTeamFallback) {
        Text(this.initials()).fontSize(Math.max(10, this.artworkSize * 0.26)).fontWeight(FontWeight.Bold)
          .fontColor(palette(this.dark).text).maxLines(1)
      }
    }
    .width(!this.portrait && !this.showTeamFallback && (this.failed || !this.artworkKey) ? 0 : this.artworkSize)
    .height(!this.portrait && !this.showTeamFallback && (this.failed || !this.artworkKey) ? 0 : this.artworkSize)
    .borderRadius(this.portrait && !this.fullPortrait ? this.artworkSize * 0.20 : 0)
    .backgroundColor(this.portrait ? palette(this.dark).elevated : Color.Transparent)
    .clip(true).accessibilityLevel('no')
    }
  }
}
