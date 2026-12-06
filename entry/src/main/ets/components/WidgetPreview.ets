import { common } from '@kit.AbilityKit';
import { readDirectory, widgetTrackModel } from '../data/EventTrackDirectory';
import { TeamRaceTotals } from '../forms/TeamRaceTotals';
import { Corners } from '../common/InterfaceStyle';
import { WidgetViewData } from '../forms/WidgetPresenter';
import { FusionSurface } from '../forms/components/FusionSurface';
import { WidgetSurface } from '../forms/components/WidgetSurface';

@Component
export struct WidgetPreview {
  @Prop @Watch('loadTrack') view: WidgetViewData;
  @State private model: string = '';
  private trackKey: string = '';
  private posterIdentity: string = '';
  private totalsKey: string = '';
  @State private teamPoster: WidgetViewData | undefined = undefined;
  @State private podiums: number = -1;
  @State private poles: number = -1;

  @StorageProp('widgetResultsChanged') @Watch('onResultsChanged') resultsChanged: string = '';
  private resultsRevision: number = 0;

  private onResultsChanged(): void {
    if (this.resultsChanged.startsWith((this.view.cardSeries || 'F1') + '/' + this.view.cardYear + '/')) {
      this.resultsRevision++;
      this.loadTotals();
    }
  }

  private async loadTotals(): Promise<void> {
    const view = this.view;
    const key = JSON.stringify([this.resultsRevision, view.entityId, view.resultSeason, view.resultThrough, view.posterSeries, view.posterLabel, view.posterCutoff, view.posterRound, view.posterSessions, view.metricUnit, view.footer, view.metric, view.kind, view.isDemo]);
    if (this.totalsKey === key) { return; }
    this.totalsKey = key;
    const identity = JSON.stringify([view.kind, view.entityId, view.cardYear, view.cardSeries, view.posterGroup, view.isDemo]);
    if (identity !== this.posterIdentity) {
      this.posterIdentity = identity; this.teamPoster = undefined; this.podiums = -1; this.poles = -1;
    }
    if ((view.kind !== 'team' && view.kind !== 'driver') || (!view.posterSeries && !view.resultSeason)) { return; }
    const updated = JSON.parse(JSON.stringify(view)) as WidgetViewData;
    await TeamRaceTotals.fill(this.getUIContext().getHostContext() as common.UIAbilityContext, updated);
    if (this.totalsKey === key) { this.teamPoster = updated; this.podiums = updated.podiums ?? -1; this.poles = updated.poles ?? -1; }
  }

  aboutToAppear(): void { this.loadTrack(); }

  private async loadTrack(): Promise<void> {
    this.loadTotals();
    const key = this.view.kind === 'race' ? (this.view.trackEvent || this.view.circuitId) : '';
    if (key === this.trackKey) { return; }
    this.trackKey = key;
    this.model = '';
    if (!key) { return; }
    try {
      const book = await readDirectory(this.getUIContext().getHostContext() as common.UIAbilityContext);
      if (key === this.trackKey) { this.model = widgetTrackModel(book, key, this.view.circuitId); }
    } catch { if (key === this.trackKey) { this.trackKey = ''; } }
  }
  @Prop clock: number = 0;
  @Prop dimension: number = 2;

  build() {
    Column() {
      if (this.view.kind === 'fusion') {
        FusionSurface({ venues: this.view.fusionVenues || [], groups: this.view.fusionGroups || [], model: this.view.trackModel || '',
          circuit: this.view.circuitId, series: this.view.fusionSeries || [], labels: this.view.sessionLabels, times: this.view.sessionTimes,
          starts: this.view.sessionStarts || [], ends: this.view.sessionEnds || [], states: this.view.sessionStates || [],
          clock: this.clock, empty: this.view.title, subtitle: this.view.subtitle, metric: this.view.metric, metricUnit: this.view.metricUnit, fontScale: this.view.fontScale || 1 })
      } else {
      WidgetSurface({
        fontScale: this.view.fontScale || 1,
        wide: this.dimension === 3,
        kind: this.view.kind,
        cardSeries: this.view.cardSeries || '', cardYear: this.view.cardYear || 0,
        teamId: this.view.entityId, teamGroup: this.view.posterGroup || '',
        artworkKey: this.view.artworkKey,
        circuitId: this.view.circuitId,
        seasonReview: !!this.view.seasonReview, trackModel: this.model,
        standingRank: this.view.position || 0,
        wins: this.teamPoster?.wins ?? this.view.wins ?? -1, gapAhead: this.teamPoster?.gapAhead ?? this.view.gapAhead ?? -1, q3Count: this.teamPoster?.q3Count ?? -1, pointsFinishes: this.teamPoster?.pointsFinishes ?? -1, podiums: this.podiums, poles: this.poles,
        carPhoto: this.teamPoster?.carPhoto || '',
        driverNames: this.teamPoster?.driverNames || [],
        driverNumbers: this.teamPoster?.driverNumbers || this.view.driverNumbers || [],
        dark: this.view.dark,
        heading: this.view.heading,
        title: this.view.title,
        subtitle: this.view.subtitle, driverCode: this.view.driverCode || '', driverNumber: this.teamPoster?.driverNumber || this.view.driverNumber || '',
        metric: this.view.metric,
        metricUnit: this.view.metricUnit,
        secondary: this.view.secondary,
        detailLine1: this.view.detailLine1,
        detailLine2: this.teamPoster?.detailLine2 ?? this.view.detailLine2,
        sessionStarts: this.view.sessionStarts || [], sessionEnds: this.view.sessionEnds || [], sessionStates: this.view.sessionStates || [], sessionClock: this.clock,
        sessionLabels: this.view.sessionLabels,
        sessionTimes: this.view.sessionTimes,
        footer: this.view.footer,
        badge: this.view.badge,
        accentColor: this.teamPoster?.accentColor || this.view.accentColor,
        surfaceColor: this.view.backgroundColor,
        textColor: this.view.textColor,
        mutedColor: this.view.mutedColor,
        lineColor: this.view.lineColor,
        glowColor: this.view.glowColor
      })
      }
    }
    .width('100%')
    .height(this.dimension === 2 ? undefined : 158)
    .aspectRatio(this.dimension === 2 ? 1 : undefined)
    .borderRadius(Corners.card)
    .clip(true)
  }
}
