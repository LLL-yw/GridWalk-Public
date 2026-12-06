import { cardMaterial } from '../common/GlassAction';
import { WidgetSessionText } from '../forms/WidgetSessionText';
import { SeasonProfile, seasonProfileRow } from './SeasonProfile';
import { wecAffiliation } from '../domain/WecAffiliation';
import { StandingRowView } from '../domain/StandingRowView';
import { WidgetCompetitor } from '../forms/RegionalWidget';
import { SeasonDrivers, SeasonRoster } from '../data/SeasonDrivers';
import { Typography } from '../common/Typography';
import { detailSheet } from '../common/DetailSheet';
import { DetailSheetBody } from './DetailSheetBody';
import { Corners, listPressEffect } from '../common/InterfaceStyle';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { palette } from '../common/Theme';
import { teamArtwork } from '../data/TeamArtwork';
import { EntityArtwork } from './EntityArtwork';

interface EngineSeason {
  names: string[];
  source: string;
}

@Component
export struct SeasonTeams {
  @Prop @Watch('load') series: string = '';
  @Prop @Watch('load') season: string = '';
  @Prop dark: boolean = true;
  @State teams: string[] = [];
  @State engines: string[] = [];
  @State engineList: boolean = false;
  @State leMansOnly: string[] = [];
  @State rosterSource: string = '';
  @State private selection: WidgetCompetitor | undefined = undefined;
  @State private profile: StandingRowView | undefined = undefined;
  private selectedRevision: number = 0;
  @State expanded: boolean = false;
  private rosterScroller: Scroller = new Scroller();
  private revision: number = 0;
  onSource: (url: string) => void = () => {};

  private artwork(name: string): string {
    if (this.series === 'WEC' || (this.series === 'IndyCar' && !this.engineList)) { return ''; }
    return teamArtwork(this.engineList ? 'indyengine' : this.series, Number(this.season.slice(-4)), name);
  }

  aboutToAppear(): void { this.load(); }
  aboutToDisappear(): void { this.revision++; this.selectedRevision++; }

  private async load(): Promise<void> {
    const revision = ++this.revision;
    const key = `${this.series.toLowerCase()}/${this.season}`;
    this.closeProfile(); this.expanded = false;
    this.teams = [];
    this.engines = []; this.engineList = false;
    this.leMansOnly = [];
    this.rosterSource = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (this.series === 'IndyCar') {
        try {
          const bytes = await context.resourceManager.getRawFileContent('indycar-engines.json');
          if (revision !== this.revision) { return; }
          const engines = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, EngineSeason>;
          const entry = engines[this.season];
          if (entry) { this.engines = entry.names; this.rosterSource = entry.source; }
        } catch { /* The entrant directory is available independently of the engine archive. */ }
        if (revision !== this.revision) { return; }
      }
      const bytes = await context.resourceManager.getRawFileContent('season-teams.json');
      if (revision !== this.revision) { return; }
      const seasons = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, string[]>;
      this.teams = seasons[key] || [];
      if (this.series === 'WEC' && this.teams.length > 0) {
        const scope = await context.resourceManager.getRawFileContent('wec-le-mans-entrants.json');
        if (revision !== this.revision) { return; }
        const entries = JSON.parse(new util.TextDecoder().decodeToString(scope)) as Record<string, string[]>;
        this.leMansOnly = entries[this.season] || [];
      }
    } catch (error) {
      // The calendar and classification can still be viewed without the bundled roster.
    }
  }

  private rosterTitle(engines: boolean): string {
    return engines ? '引擎制造商' : this.series === 'F1' ? '参赛制造商' : '参赛车队';
  }

  private closeProfile(): void {
    this.selectedRevision++; this.selection = undefined; this.profile = undefined;
  }

  private showProfile(entity: WidgetCompetitor): void {
    this.selectedRevision++;
    this.selection = entity;
    this.profile = seasonProfileRow(this.series, this.season, entity, palette(this.dark).accent);
    this.rosterScroller.scrollEdge(Edge.Top);
  }

  private async openEntrant(name: string): Promise<void> {
    const kind = this.engineList ? 'manufacturers' : 'teams';
    this.showProfile({ id: name, kind: kind, group: '', name: name, position: 0, points: 0, pending: true });
    if (this.series === 'IndyCar' && kind === 'teams') { return; }
    const revision = this.selectedRevision;
    const fold = (value: string): string => value.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]/g, '');
    try {
      await SeasonDrivers.onVisit(this.getUIContext().getHostContext() as common.UIAbilityContext, this.series,
        Number(this.season.slice(-4)), true, (directory: SeasonRoster): void => {
          if (revision !== this.selectedRevision) { return; }
          const boards = this.series === 'WEC' ? directory.teams.filter((r): boolean => r.kind === 'manufacturers')
            .concat(directory.wecEntries || []) : directory.teams;
          const matches = boards.filter((r: WidgetCompetitor): boolean => r.kind === kind &&
            (fold(r.name) === fold(name) || r.aliases?.some((alias: string): boolean => fold(alias) === fold(name)) === true));
          if (this.series === 'WEC' && !matches.length) {
            for (const driver of directory.drivers) {
              if (fold(driver.team) !== fold(name)) { continue; }
              const standing = wecAffiliation(Number(this.season.slice(-4)), driver.team, driver.number || '', driver.group, boards);
              if (standing && !matches.some((r): boolean => r.id === standing.id)) { matches.push(standing); }
            }
          }
          if (matches.length === 1) {
            this.selection = matches[0];
            this.profile = seasonProfileRow(this.series, this.season, matches[0], palette(this.dark).accent);
          }
        });
    } catch { /* The entry list and saved profile stay available offline. */ }
  }

  @Builder
  private roster() {
    DetailSheetBody({ scroller: this.rosterScroller }) {
      if (this.selection) {
        Button('‹  返回参赛名单').fontFamily(Typography.regular).fontColor(palette(this.dark).text)
          .backgroundColor(palette(this.dark).surface).onClick(() => { this.closeProfile(); this.rosterScroller.scrollEdge(Edge.Top); })
        SeasonProfile({ row: this.profile, series: this.series, season: this.season,
          kind: this.selection.kind, group: this.selection.group, dark: this.dark, onLink: (entity: WidgetCompetitor) => this.showProfile(entity) })
      } else {
        Column() {
          ForEach(this.engineList ? this.engines : this.teams, (name: string, index: number) => {
            if (index > 0) {
              Divider().strokeWidth(0.5).color(palette(this.dark).line).margin({ left: 16, right: 16 })
            }
            Button() {
              Row({ space: 12 }) {
                if (this.artwork(name)) {
                  EntityArtwork({ artworkKey: this.artwork(name), artworkSize: 36, dark: this.dark })
                }
                Column({ space: 3 }) {
                  Text(WidgetSessionText.teamLabel(this.series, name)).fontFamily(Typography.directoryName)
                    .fontSize(17).fontColor(palette(this.dark).text).textAlign(TextAlign.Start)
                  if (this.leMansOnly.includes(name)) {
                    Text('仅勒芒').fontFamily(Typography.regular).fontSize(12).fontColor(palette(this.dark).secondary)
                  }
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Text('›').fontFamily(Typography.regular).fontSize(20).fontColor(palette(this.dark).secondary).accessibilityLevel('no')
              }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
            }.type(ButtonType.Normal).width('100%').height('auto').constraintSize({ minHeight: 52 })
              .padding(0).backgroundColor(Color.Transparent).clickEffect(listPressEffect())
              .accessibilityText(WidgetSessionText.teamLabel(this.series, name) + (this.leMansOnly.includes(name) ? '，仅勒芒' : ''))
              .onClick(() => { this.openEntrant(name); })
          }, (name: string) => `${this.series}:${this.season}:${name}`)
        }.width('100%').attributeModifier(cardMaterial(this.dark, true)).clip(true)
        if (this.engineList && this.rosterSource) {
          Button('名单来源').fontFamily(Typography.regular).fontSize(13).fontColor(palette(this.dark).secondary)
            .backgroundColor(Color.Transparent).onClick(() => this.onSource(this.rosterSource))
        }
      }
    }
  }

  @Builder
  private directoryButton(engines: boolean, count: number) {
    Button('查看' + this.rosterTitle(engines) + ' · ' + count)
      .constraintSize({ minHeight: 44 }).width('100%').borderRadius(Corners.control)
      .fontFamily(Typography.directoryName).fontSize(15).fontColor(palette(this.dark).text)
      .backgroundColor(palette(this.dark).surface).onClick(() => {
        this.closeProfile(); this.engineList = engines; this.expanded = true;
      })
  }

  build() {
    if (this.teams.length || this.engines.length) {
      Column({ space: 8 }) {
        if (this.teams.length) { this.directoryButton(false, this.teams.length) }
        if (this.engines.length) { this.directoryButton(true, this.engines.length) }
      }.width('100%').bindSheet($$this.expanded, this.roster, detailSheet(this.dark, this.rosterTitle(this.engineList)))
    }
  }
}
