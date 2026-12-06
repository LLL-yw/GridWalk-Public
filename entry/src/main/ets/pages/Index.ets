import { WeekendShareButton } from '../components/WeekendShareButton';
import { OverviewWeekendLayout } from '../components/OverviewWeekendLayout';
import { roundName } from '../data/RoundNames';
import { OverviewRoundLink } from '../components/OverviewRoundLink';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WidgetSessionText } from '../forms/WidgetSessionText';
import { driverCarColor, teamCardColor } from '../data/SeriesTeamCar';
import { SeasonOpening } from '../components/SeasonOpening';
import { RoundSelector } from '../components/RoundSelector';
import { ResultUpdates } from '../data/ResultUpdates';
import { DriverDirectory } from '../domain/DriverDirectory';
import { SeasonDrivers } from '../data/SeasonDrivers';
import { DirectoryCard } from '../forms/DirectoryCard';
import { DetailGlass } from '../components/DetailGlass';
import { detailSheet } from '../common/DetailSheet';
import { FavoriteRoster, favoriteName, favoriteYear, savedStanding } from '../domain/FavoriteRoster';
import { cardMaterial, glassSheen } from '../common/GlassAction';
import { navigationGlass } from '../common/NavigationGlass';
import { RegionalWidget, WidgetSeasonData, WidgetCompetitor } from '../forms/RegionalWidget';
import { seasonLabels } from '../domain/SeriesMeeting';
import { SheetEntrance } from '../components/SheetEntrance';
import { AccentPicker } from '../components/AccentPicker';
import { normalizeAccent, Corners, contentReveal } from '../common/InterfaceStyle';
import { SourceLibrary } from '../components/SourceLibrary';
import { SeriesFavorites } from '../components/SeriesFavorites';
import { HOME_SERIES, SeriesRail, SeasonSeriesRail } from '../components/SeriesRail';
import { CalendarRoundCard } from '../components/CalendarRoundCard';
import { loadF1SeasonResults } from '../data/F1SeasonResults';
import { f1RoundWinner } from '../domain/RoundWinner';
import { calendarRoundStatus } from '../domain/CalendarRoundStatus';
import { SeriesHomeWeekend, HomeCalendarItem, HomeRoundTarget } from '../components/SeriesHomeWeekend';
import { WeekendShortcut } from '../components/WeekendShortcut';
import { Typography } from '../common/Typography';
import { registerAppFonts } from '../common/AppFonts';
import { f1DriverArtwork } from '../data/RosterArtwork';
import { SeasonSelector } from '../components/SeasonSelector';
import { common, ConfigurationConstant, Want } from '@kit.AbilityKit';
import { AddFormMenuItem, LengthMetrics, window } from '@kit.ArkUI';
import { BusinessError, commonEventManager } from '@kit.BasicServicesKit';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { DividerShowType, HdsNavigation, HdsNavigationTitleMode, HideMode, HdsTabs, HdsTabsController,
  hdsMaterial } from '@kit.UIDesignKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { systemShare } from '@kit.ShareKit';
import { calendarManager } from '@kit.CalendarKit';
import { CalendarReminder, ReminderSource, ReminderRecordStatus } from '../domain/CalendarReminder';
import { SessionTime } from '../domain/SessionTime';
import { SeasonCatalog, F1Selection } from '../domain/SeasonCatalog';
import { SeasonWindow } from '../domain/SeasonWindow';
import { WeekendShare } from '../domain/WeekendShare';
import { WeekendCalendar, WeekendCalendarSource } from '../domain/WeekendCalendar';
import { CalendarExportFile } from '../common/CalendarExportFile';
import { JuniorCalendar } from '../data/JuniorCalendar';
import { JuniorSeason, JuniorRound, JuniorSession, JuniorSeries } from '../domain/JuniorModels';
import { AppearanceSettings, AppearanceMode } from '../domain/AppearanceSettings';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { WeekendPanel } from '../components/WeekendPanel';
import { DriverComparison } from '../components/DriverComparison';
import { DriverStanding, F1DataMode, RaceSession, RaceWeekend, SeasonSnapshot, TeamStanding,
  WidgetConfig, WidgetKind, WidgetTheme } from '../domain/F1Models';
import { pendingF1Snapshot } from '../data/ReleaseSeason';
import { F1ResultsRepository } from '../data/F1ResultsRepository';
import { F1Repository } from '../data/F1Repository';
import { JolpicaDataSource, DataRateLimitError } from '../data/JolpicaDataSource';
import { RaceFocus, RaceFocusSelection } from '../domain/RaceFocus';
import { RaceSchedule } from '../domain/RaceSchedule';
import { SeasonProgress, SnapshotStatus } from '../components/SnapshotStatus';
import { RaceInsights } from '../domain/RaceInsights';
import { F1Store } from '../data/F1Store';
import { AppSettings, AppSettingValue } from '../data/AppSettings';
import { WidgetPresenter, WidgetViewData } from '../forms/WidgetPresenter';
import { JuniorWidgetPresenter } from '../forms/JuniorWidgetPresenter';
import { JuniorScorePresenter } from '../forms/JuniorScorePresenter';
import { JuniorStanding, JuniorStandingsSnapshot, JuniorStandings } from '../domain/JuniorStandings';
import { JuniorStandingsSeed } from '../data/JuniorStandingsSeed';
import { JuniorStandingsRepository } from '../data/JuniorStandingsRepository';
import { WidgetUpdater, WidgetUpdateReport } from '../forms/WidgetUpdater';
import { WidgetAppearance } from '../forms/WidgetAppearance';
import { palette, alpha, raceTime } from '../common/Theme';
import { RaceHero } from '../components/RaceHero';
import { RoundDetail } from '../components/RoundDetail';
import { EntityArtwork } from '../components/EntityArtwork';
import { teamArtwork } from '../data/TeamArtwork';
import { F1MediaCatalog } from '../data/F1MediaCatalog';
import { StandingTile, standingTileHeight } from '../components/StandingTile';
import { SectionHeading } from '../components/SectionHeading';
import { WidgetPreview } from '../components/WidgetPreview';
import { JuniorCalendarView } from '../components/JuniorCalendarView';
import { JuniorStandingsView } from '../components/JuniorStandingsView';
import { WeekendResults } from '../components/WeekendResults';
import { StandingsBoard } from '../components/StandingsBoard';
import { TeamChoice, WidgetTeamRail } from '../components/WidgetTeamRail';
import { SeasonTabs } from '../components/SeasonTabs';
import { SeriesMeetingView } from '../components/SeriesMeetingView';
import { SeasonTeams } from '../components/SeasonTeams';
import { ChampionshipHistoryView } from '../components/ChampionshipHistoryView';
import { ArchiveSeries, RacingArchive } from '../data/RacingArchive';
import { UpcomingF1Calendar } from '../components/UpcomingF1Calendar';
import { FusionCard } from '../forms/FusionCard';
import { refreshHomeArchives } from '../data/HomeSeriesSync';
import { WeekendSlot } from '../domain/WeekendSessions';
import { fusionSeries } from '../domain/FusionWeekend';
import { rosterArtwork } from '../data/RosterArtwork';
import { SeasonProfile } from '../components/SeasonProfile';
import { StandingRowView } from '../domain/StandingRowView';
import { DisplayPreferences, DisplaySettings, NameStyle, TimeZoneOption } from '../domain/DisplayPreferences';
import { DisplayTime } from '../common/DisplayTime';
import { F1Names } from '../common/F1Names';
import { GripController, GripMode, GripSide, GripSupport, GripState } from '../common/GripController';
import { NetworkController, NetworkState } from '../common/NetworkController';
import { SharePanelSession } from '../common/SharePanelSession';

interface JuniorWeekendsProps { series: JuniorSeries; year: number; event: string; resultsOnly?: boolean; }

const DOCK_HEIGHT: number = 56;
const DOCK_BOTTOM_MARGIN: number = 12;
const SEASON_DOCK_GAP: number = 4;

interface FocusTileProps { driver: boolean; row: WidgetCompetitor | undefined; }

interface OverviewFocus extends RaceFocusSelection { recent?: RaceWeekend; }


interface WidgetAddRequest {
  config: WidgetConfig; want: Want; view: WidgetViewData; expectedDemo: boolean;
  context: common.UIAbilityContext; revision: number;
}

@Entry
@Component
struct Index {
  @StorageLink('interfaceAccent') accentChoice: string = '';
  @State @Watch('refreshRoundWinners') snapshot: SeasonSnapshot = pendingF1Snapshot(SeasonWindow.currentSeason(Date.now()));
  @State private roundWinners: Record<string,string> = {};
  private winnerRequest: number = 0;
  private winnerYear: number = 0;
  @State dark: boolean = true;
  @State appearanceMode: AppearanceMode = 'system';
  @State @Watch('onGripLockChanged') calendarBusy: boolean = false;
  @State calendarKeys: string[] = [];
  @State calendarRecordsStatus: string = '';
  @State reminderLeadMinutes: number = 10;
  @State savingReminder: boolean = false;
  @State reminderStatus: string = '';
  @StorageLink('calendarRecordsRevision') @Watch('onCalendarRecordsChanged') calendarRecordsRevision: number = 0;
  private calendarReadRevision: number = 0;
  @StorageLink('configurationRevision') @Watch('onConfigurationChanged') configurationRevision: number = 0;
  @State favoriteDriver: string = '';
  @State savingFavorite: boolean = false;
  @State favoriteTeam: string = '';
  @State privacyStatementUrl: string = '';
  @State userAgreementUrl: string = '';
  @State privacyLinkHint: string = '';
  @State @Watch('onGripSurfaceChanged') activeTab: number = 0;
  @State seasonTab: number = 0;
  @State private seasonSlide: number = 0;
  @State private homeSlide: number = 0;
  @State overviewResults: boolean = false;
  @State windowWidth: number = 360;
  @State @Watch('onGripSurfaceChanged') windowHeight: number = 800;
  @StorageLink('appFontScale') fontScale: number = 1;
  @State @Watch('loadFollowedSeries') favoriteSeries: ArchiveSeries = 'F1';
  @State @Watch('loadFollowedSeries') supportedDriver: string = '';
  @State @Watch('loadFollowedSeries') supportedTeam: string = '';
  @StorageLink('contentTopPx') contentTopPx: number = 0;
  @State homeOriginY: number = 0;
  @State seasonOriginY: number = 0;
  @State @Watch('loadFollowedSeries') homeSeries: ArchiveSeries = 'F1';
  @State seriesWeekendOpen: boolean = false;
  @State seriesWeekendReady: boolean = false;
  @State @Watch('fitSeasonTab') calendarSeries: ArchiveSeries = 'F1';
  @State f1CalendarYear: number = 0;
  @State juniorSeason: number = SeasonWindow.currentSeason(Date.now());
  @State loading: boolean = true;
  @State loadingMessage: string = '正在读取本地赛季';
  @State clockNow: number = Date.now();
  private clockId: number = -1;
  @State busy: boolean = false;
  @State feedback: string = '';
  @State syncStatus: string = '尚未同步';
  @State networkState: NetworkState = 'unknown';
  @State networkRestored: boolean = false;
  private network: NetworkController = new NetworkController();
  @State sourceChangeIndex: number = -1;
  @State ready: boolean = false;
  @State timeZone: string = '';
  @State nameStyle: NameStyle = 'zh';
  @State savingDisplay: boolean = false;
  @State timeZoneChangeIndex: number = -1;
  @State timeZonePickerRevision: number = 0;
  @State displayStatus: string = '';
  @State materialType: hdsMaterial.MaterialType = hdsMaterial.MaterialType.ADAPTIVE;
  @State materialDescription: string = '系统自适应材质';
  @State followedSeries: string[] = ['F1'];
  @State savingFollowed: boolean = false;
  @State feWidgetTable: string = 'teams';
  @State widgetKind: WidgetKind = 'driver';
  private dimensionRevision: number = 0;
  private previewSizeController: SwiperController = new SwiperController();
  @State cleaningCards: boolean = false;

  private cardNotice(message: string): void {
    this.feedback = message;
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2100,
        backgroundBlurStyle: BlurStyle.COMPONENT_THIN });
    } catch { /* Keep the inline notice when a toast cannot be shown. */ }
  }

  private async cleanMissingCards(): Promise<void> {
    if (this.cleaningCards) { return; }
    this.cleaningCards = true;
    const store = F1Store.getInstance();
    let removed = 0;
    let confirmed: Set<string> | undefined = undefined;
    try {
      const records = await store.listWidgetConfigs();
      const installed = await formProvider.getPublishedRunningFormInfos();
      const ids = new Set(installed.map((form): string => form.formId));
      for (const card of records) {
        if (ids.has(card.formId)) { continue; }
        try { await formProvider.getPublishedRunningFormInfoById(card.formId); }
        catch (error) {
          if ((error as BusinessError).code !== 16501001) {
            // Some launchers return a generic lookup error for an expired preview ID.
            if (!confirmed) {
              const latest = await formProvider.getPublishedRunningFormInfos();
              confirmed = new Set(latest.map((form): string => form.formId));
            }
            if (confirmed.has(card.formId)) { continue; }
          }
          await store.deleteWidgetConfig(card.formId);
          removed++;
        }
      }
      this.cards = await store.listWidgetConfigs();
      this.cardNotice(removed ? '已清理 ' + removed + ' 张失效卡片' :
        '没有失效卡片');
    } catch { this.cardNotice('清理未完成，请稍后重试'); }
    finally { this.cleaningCards = false; }
  }

  private selectCardDimension(size: number): void {
    this.dimensionRevision++;
    this.widgetDimension = size;
    if (this.widgetKind !== 'sessions' && this.widgetKind !== 'fusion') {
      this.previewSizeController.changeIndex(size - 2, false);
    }
  }
  @State widgetEntity: string = '';
  @State @Watch('chooseDefaultWidgetYear') widgetTheme: WidgetTheme = 'dark';
  @State widgetDimension: number = 2;
  @State @Watch('widgetSeriesChanged') widgetSeries: ArchiveSeries = 'F1';
  @State private widgetSeasonData: WidgetSeasonData[] = [];
  private readingWidgetSeasons: Map<string, Promise<WidgetSeasonData>> = new Map<string, Promise<WidgetSeasonData>>();
  private widgetYearRevision: number = 0;
  @State private editingF1Snapshot: SeasonSnapshot | undefined = undefined;
  @State private liveCardTitles: Record<string, string> = {};
  private cardListRevision: number = 0;
  @State private weekendPreview: WidgetViewData | undefined = undefined;
  @State private comparisonSeries: ArchiveSeries = 'F1';
  @State private comparisonGroup: string = '';
  @State private settingsSeries: ArchiveSeries = 'F1';
  @State private settingsYear: string = '';
  @State private openedWidgetStanding: string = '';
  @State private openedWidgetSeason: string = '';
  @State @Watch('widgetYearChanged') widgetJuniorSeason: number = SeasonWindow.currentSeason(Date.now());
  @State juniorWidgetSnapshots: JuniorStandingsSnapshot[] = [];
  @State juniorWidgetStatus: string = '';
  private juniorWidgetRevision: number = 0;
  private juniorWidgetRequests: Map<string, number> = new Map<string, number>();
  @State browsingTemplates: boolean = true;
  @State editingFormId: string = '';
  @State savingCard: boolean = false;
  @State editingSeason: number = 0;
  @State @Watch('loadCardArchives') cards: WidgetConfig[] = [];
  @State settingsRecoveryMessage: string = '';
  @State @Watch('onGripLockChanged') showDetails: boolean = false;
  @State @Watch('onGripLockChanged') showComparison: boolean = false;
  @State gripMode: GripMode = 'auto';
  @StorageLink('smartGripEnabled') smartGripEnabled: boolean = true;
  @State gripSide: GripSide = 'right';
  @State gripSupport: GripSupport = 'idle';
  @State gripSaveStatus: string = '';
  @State appearanceSaveStatus: string = '';
  private gripSaveRevision: number = 0;
  private appearanceSaveRevision: number = 0;
  private grip: GripController = new GripController();
  private gripTouching: boolean = false;
  private gripTouches: Set<number> = new Set<number>();
  @State private gripScrolling: boolean = false;
  @StorageLink('appForeground') @Watch('onAppVisibility') appForeground: boolean = true;
  @State overviewRefreshing: boolean = false;
  private sharePanel: SharePanelSession = new SharePanelSession();
  private shareRevision: number = 0;
  @State @Watch('onGripLockChanged') sharing: boolean = false;
  @State detailKind: string = 'race';

  private parentTeamId: string = '';

  private backWithinDetail(): boolean {
    if (this.detailKind === 'race' && this.showRaceResults) { this.showRaceResults = false; return true; }
    if (this.detailKind === 'driver' && this.parentTeamId) {
      this.detailId = this.parentTeamId;
      this.detailKind = 'team';
      this.parentTeamId = '';
      return true;
    }
    return false;
  }

  private visitedTabs: number[] = [0];

  private tabChanged(index: number): void {
    this.activeTab = index;
    const visited = this.visitedTabs.indexOf(index);
    if (visited >= 0) { this.visitedTabs = this.visitedTabs.slice(0, visited + 1); }
    else { this.visitedTabs.push(index); }
    this.feedback = '';
  }

  private closeCardEditor(): void {
    this.widgetsScroller.scrollEdge(Edge.Top);
    this.widgetYearRevision++;
    this.editingFormId = '';
    this.editingF1Snapshot = undefined;
    this.weekendPreview = undefined;
    this.editingSeason = 0;
    this.browsingTemplates = true;
  }

  onBackPress(): boolean {
    if (this.showDetails) {
      if (!this.backWithinDetail()) { this.showDetails = false; }
      return true;
    }
    if (this.showComparison) { this.showComparison = false; return true; }
    if (this.activeTab === 0 && this.seriesWeekendOpen) { this.seriesWeekendOpen = false; return true; }
    if (this.activeTab === 2 && (!this.browsingTemplates || this.editingFormId)) { this.closeCardEditor(); return true; }
    if (this.activeTab === 0 && this.overviewResults) { this.overviewResults = false; return true; }
    if (this.activeTab !== 0) {
      const current = this.visitedTabs.indexOf(this.activeTab);
      const target = current > 0 ? this.visitedTabs[current - 1] : 0;
      this.tabChanged(target);
      this.tabsController.changeIndex(target);
      return true;
    }
    return false;
  }

  @State showRaceResults: boolean = false;
  @State detailId: string = '';
  @StorageLink('launchRevision') @Watch('onLaunchChanged') launchRevision: number = 0;
  @StorageLink('foregroundRevision') @Watch('onForegroundChanged') foregroundRevision: number = 0;
  private tabsController: HdsTabsController = new HdsTabsController();
  private overviewScroller: Scroller = new Scroller();
  private seasonScroller: Scroller = new Scroller();
  private widgetsScroller: Scroller = new Scroller();
  private settingsScroller: Scroller = new Scroller();
  private settings: AppSettings = new AppSettings();
  private privacySubscriber: commonEventManager.CommonEventSubscriber | undefined = undefined;
  private pageAlive: boolean = false;
  private initializationRevision: number = 0;
  private launchRequestRevision: number = 0;
  private gripSurfaceActive: boolean = false;

  aboutToAppear(): void {
    registerAppFonts();
    this.pageAlive = true;
    F1ResultsRepository.onSaved = (year: number): void => { if (this.ready) { this.queueRosterRead('F1', year); } };
    ResultUpdates.onSaved = (scope: string): void => {
      const parts = scope.split('/');
      const series = parts[1] === 'indycar' ? 'IndyCar' : parts[1].toUpperCase() as ArchiveSeries;
      const year = Number(parts[2].slice(-4));
      if (this.ready) { this.queueRosterRead(series, year); }
    };
    SeasonDrivers.onChanged = (series: string, year: number, roster): void => {
      if (!this.ready) { return; }
      AppStorage.setOrCreate('seasonDirectoryChange', series + '/' + year + '/' + Date.now());
      this.installRoster({ series: series, year: year, participating: roster.participating,
        rows: roster.drivers.map((r): WidgetCompetitor => SeasonDrivers.competitor(r)).concat(roster.teams) });
      this.cards.filter((c: WidgetConfig): boolean => (c.series || 'F1') === series && c.season === year && (c.kind === 'driver' || c.kind === 'team'))
        .forEach((c: WidgetConfig): void => { WidgetUpdater.updateOne(this.context(), c.formId).catch((): void => {}); });
    };
    this.loading = true; this.ready = false;
    this.busy = false; this.savingCard = false; this.sourceChangeIndex = -1; this.pendingHomeRefresh = 0; this.homeSyncMessage = ''; this.overviewRefreshing = false;
    this.showDetails = false; this.showComparison = false; this.showRaceResults = false;
    this.gripTouching = false; this.gripScrolling = false; this.gripTouches.clear();
    this.sharing = false; this.shareRevision++;
    this.calendarBusy = false;
    this.savingFavorite = false;
    this.savingReminder = false;
    this.gripSaveStatus = ''; this.appearanceSaveStatus = ''; this.reminderStatus = ''; this.displayStatus = '';
    this.savingDisplay = false; this.timeZoneChangeIndex = -1;
    const revision = ++this.initializationRevision;
    this.clockNow = Date.now();
    this.startClock();
    this.tabsController.bindScroller(0, this.overviewScroller);
    this.tabsController.bindScroller(1, this.seasonScroller);
    this.tabsController.bindScroller(2, this.widgetsScroller);
    this.tabsController.bindScroller(3, this.settingsScroller);
    try {
      const types = hdsMaterial.getSystemMaterialTypes();
      if (types.includes(hdsMaterial.MaterialType.IMMERSIVE)) {
        this.materialType = hdsMaterial.MaterialType.IMMERSIVE;
        this.materialDescription = '沉浸光感 · 系统自适应强度';
      }
    } catch (error) {
      this.materialDescription = '系统自适应材质';
    }
    this.loadPrivacyLinks();
    this.watchPrivacyConsent();
    this.initialize(revision).catch(() => {
      if (this.currentInitialization(revision)) { this.feedback = '本地数据读取未完成，请重试'; }
    }).finally(() => { if (this.currentInitialization(revision)) { this.loading = false; } });
  }

  aboutToDisappear(): void {
    this.pageAlive = false; this.gripSurfaceActive = false;
    this.queuedF1Refresh = undefined; this.pendingHomeRefresh = 0; this.activeF1Verdict = '';
    F1ResultsRepository.onSaved = undefined; ResultUpdates.onSaved = undefined; SeasonDrivers.onChanged = undefined;
    this.rosterTimers.forEach((timer: number): void => clearTimeout(timer)); this.rosterTimers.clear();
    this.initializationRevision++;
    this.launchRequestRevision++;
    if (this.clockId !== -1) { clearInterval(this.clockId); this.clockId = -1; }
    this.grip.stop();
    this.network.stop();
    PrivacyAccess.unsubscribe(this.privacySubscriber);
    this.privacySubscriber = undefined;
    this.shareRevision++; this.sharePanel.dispose();
    this.tabsController.unbindScroller(this.overviewScroller);
    this.tabsController.unbindScroller(this.seasonScroller);
    this.tabsController.unbindScroller(this.widgetsScroller);
    this.tabsController.unbindScroller(this.settingsScroller);
  }

  private loadPrivacyLinks(): void {
    const links = PrivacyAccess.links();
    this.privacyStatementUrl = links.statementUrl;
    this.userAgreementUrl = links.agreementUrl;
    this.privacyLinkHint = links.hint;
  }

  private cloneIndex(): number {
    try {
      return this.context().getApplicationContext().getCurrentAppCloneIndex();
    } catch (error) {
      return 0;
    }
  }

  private watchPrivacyConsent(): void {
    PrivacyAccess.subscribe(this.cloneIndex(), (): void => {
      if (!this.pageAlive) { return; }
      this.loadPrivacyLinks();
      if (this.ready) { this.refreshData(); }
    }).then((subscriber: commonEventManager.CommonEventSubscriber | undefined) => {
      if (!this.pageAlive) {
        PrivacyAccess.unsubscribe(subscriber);
        return;
      }
      this.privacySubscriber = subscriber;
    });
  }

  private openHostedLink(url: string): void {
    if (url.length === 0) { return; }
    this.context().openLink(url, { appLinkingOnly: false }).catch(() => {
      this.feedback = '无法打开协议页面，请稍后重试';
    });
  }

  @Builder
  private PrivacyLinks() {
    Column({ space: 10 }) {
      Text('协议').fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text).width('100%')
      Button('隐私声明').width('100%').height(44).fontSize(14).fontFamily(Typography.regular)
        .backgroundColor(palette(this.dark).elevated).fontColor(palette(this.dark).text)
        .enabled(this.privacyStatementUrl.length > 0)
        .onClick(() => this.openHostedLink(this.privacyStatementUrl))
      if (this.userAgreementUrl.length > 0) {
        Button('用户协议').width('100%').height(44).fontSize(14).fontFamily(Typography.regular)
          .backgroundColor(palette(this.dark).elevated).fontColor(palette(this.dark).text)
          .onClick(() => this.openHostedLink(this.userAgreementUrl))
      }
      if (this.privacyLinkHint.length > 0) {
        Text(this.privacyLinkHint).fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%')
      }
    }.width('100%').padding(16).attributeModifier(cardMaterial(this.dark))
      .alignItems(HorizontalAlign.Start)
  }

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private currentInitialization(revision: number): boolean {
    return this.pageAlive && revision === this.initializationRevision;
  }

  private async initialize(revision: number): Promise<void> {
    this.loadingMessage = '正在恢复显示偏好';
    // Appearance preferences and the shared database are independent stores.
    // A preference read failure must not prevent cards from loading their cache.
    let mode: F1DataMode = 'remote';
    let season: number = SeasonWindow.currentSeason(Date.now());
    let migratedDisplay: boolean = false;
    let recoveredSettings = '';
    FusionCard.followed(this.context()).then((ids: string[]): void => {
      if (this.currentInitialization(revision)) { this.followedSeries = ids; }
    }).catch((): void => {});
    try {
      const settings = await this.settings.open(this.context());
      if (!this.currentInitialization(revision)) { return; }
      recoveredSettings = this.settings.status || '';
      // Resolve the immutable settings view before applying any UI fields; a removed
      // or superseded page must never receive a partial set of delayed preferences.
      const values: AppSettingValue[] = await Promise.all([
        settings.get('dark', ''), settings.get('appearanceMode', ''), settings.get('calendarKeys', '[]'),
        settings.get('reminderLeadMinutes', 10), settings.get('gripMode', 'auto'), settings.get('driver', ''),
        settings.get('team', ''), settings.get('timeZone', ''), settings.get('calendarSeries', 'F1'),
        settings.get('juniorSeason', SeasonWindow.currentSeason(Date.now())), settings.get('dataSelection', 'remote:' + season), settings.get('homeSeries', 'F1'), settings.get('supportedDriver',''), settings.get('supportedTeam',''), settings.get('interfaceAccent',''),
        settings.get('smartGripEnabled', '')
      ]);
      if (!this.currentInitialization(revision)) { return; }
      const legacyDark = values[0] as boolean | string;
      const savedAppearance = values[1] as string;
      this.appearanceMode = AppearanceSettings.migrate(savedAppearance, typeof legacyDark === 'boolean' ? legacyDark : undefined);
      this.calendarKeys = CalendarReminder.savedKeys(values[2] as string);
      this.calendarRecordsStatus = '';
      this.reminderLeadMinutes = CalendarReminder.normalizeLead(values[3] as number);
      const savedGrip = values[4] as string;
      this.smartGripEnabled = typeof values[15] === 'boolean' ? values[15] as boolean : savedGrip !== 'off';
      this.gripMode = savedGrip === 'left' || savedGrip === 'right' ? savedGrip : 'auto';
      this.favoriteDriver = values[5] as string;
      this.favoriteTeam = values[6] as string;
      this.timeZone = values[7] as string;
      const savedSeries = values[8] as string;
      if (savedSeries === 'F2' || savedSeries === 'F3' || savedSeries === 'WEC' ||
        savedSeries === 'FE' || savedSeries === 'IndyCar') { this.calendarSeries = savedSeries; }
      const savedJuniorSeason = values[9] as number;
      if (SeasonCatalog.get('F2', savedJuniorSeason) || SeasonCatalog.get('F3', savedJuniorSeason)) {
        this.juniorSeason = savedJuniorSeason;
      } else {
        this.feedback = '已保存的 F2/F3 年份未被当前版本收录，请重新选择赛季';
      }
      this.supportedDriver = typeof values[12] === 'string' ? values[12] as string : '';
      this.supportedTeam = typeof values[13] === 'string' ? values[13] as string : '';
      const followed = (this.supportedDriver || this.supportedTeam).split(' · ')[0] as ArchiveSeries;
      if (['F2', 'F3', 'WEC', 'FE', 'IndyCar'].includes(followed)) { this.favoriteSeries = followed; }
      this.accentChoice = typeof values[14] === 'string' && values[14] ? normalizeAccent(values[14] as string) : '';
      const home = values[11] as ArchiveSeries;
      if (['F1','F2','F3','WEC','FE','IndyCar'].includes(home)) { this.homeSeries = home; }
      const savedSelection = values[10] as string;
      const selection = SeasonCatalog.f1Selection(savedSelection, false);
      if (selection) {
        mode = selection.mode; season = selection.season;
      } else {
        this.feedback = '已切换到 ' + season + ' F1 赛季，可在赛季页选择年份';
      }
    } catch (error) {
      if (!this.currentInitialization(revision)) { return; }
      this.feedback = '偏好设置暂不可用，使用默认外观与关注对象';
    }
    if (!this.currentInitialization(revision)) { return; }
    this.settingsRecoveryMessage = recoveredSettings;
    this.widgetEntity = this.favoriteDriver;
    this.applyTheme();
    const repository: F1Repository = F1Repository.getInstance();
    repository.registerRemoteSource(new JolpicaDataSource());
    this.loadingMessage = '正在等待上次同步完成';
    await repository.waitForIdle();
    if (!this.currentInitialization(revision)) { return; }
    this.loadingMessage = '正在读取赛季与卡片缓存';
    repository.setMode(mode, season);
    await repository.initialize(this.context());
    if (!this.currentInitialization(revision)) { return; }
    try {
      const store: F1Store = F1Store.getInstance();
      const savedDisplay: DisplayPreferences | undefined = await store.readDisplayPreferences();
      if (!this.currentInitialization(revision)) { return; }
      // Migrate the old App-only time zone once; all future form reads use shared storage.
      const display: DisplayPreferences = savedDisplay === undefined ?
        DisplaySettings.normalize({ nameStyle: 'zh', timeZone: this.timeZone }) : savedDisplay;
      this.nameStyle = display.nameStyle;
      this.timeZone = display.timeZone;
      if (savedDisplay === undefined) {
        await store.saveDisplayPreferences(display);
        migratedDisplay = true;
      }
    } catch (error) {
      if (!this.currentInitialization(revision)) { return; }
      this.timeZone = DisplaySettings.validTimeZone(this.timeZone) ? this.timeZone : '';
      this.displayStatus = '共享显示偏好暂不可用，桌面卡片将在下次更新时重试';
    }
    if (!this.currentInitialization(revision)) { return; }
    const cached = repository.getCachedSnapshot();
    if (cached.isDemo === (mode === 'demo') && cached.season === season) {
      this.snapshot = cached;
    } else {
      this.snapshot = pendingF1Snapshot(season);
    }
    const cards = await F1Store.getInstance().listWidgetConfigs();
    if (!this.currentInitialization(revision)) { return; }
    this.cards = cards;
    if (migratedDisplay && this.cards.length > 0) {
      try {
        const report: WidgetUpdateReport = await WidgetUpdater.updateDisplay(this.context());
        if (!this.currentInitialization(revision)) { return; }
        this.displayStatus = `显示偏好已迁移 · 桌面卡片已更新 ${report.updated}/${report.attempted}`;
      } catch (error) {
        if (!this.currentInitialization(revision)) { return; }
        this.displayStatus = '显示偏好已迁移，可重新应用到桌面卡片';
      }
    }
    this.syncStatus = this.snapshot.isDemo ? '演示缓存已加载' : this.snapshot.fetchedAt ? '真实赛季缓存已加载' : '赛季数据尚未同步';
    this.ready = true;
    WidgetUpdater.restoreDesktop(this.context()).then(async (): Promise<void> => {
      const installed = await F1Store.getInstance().listWidgetConfigs();
      if (this.currentInitialization(revision)) { this.cards = installed; }
    }).catch((): void => { hilog.warn(0xF1A2, 'GridWalkForm', 'Desktop restore unavailable'); });
    this.reloadJuniorWidgets();
    this.onAppVisibility();
    this.onLaunchChanged();
    this.onForegroundChanged();
  }

  private onForegroundChanged(): void {
    if (!this.pageAlive || !this.appForeground) { return; }
    this.clockNow = Date.now();
    this.onConfigurationChanged();
    if (this.ready) {
      this.onCalendarRecordsChanged(); this.loadFollowedSeries();
      const cardSeries = new Set(this.cards.filter((c: WidgetConfig): boolean => c.kind === 'driver' || c.kind === 'team')
        .map((c: WidgetConfig): ArchiveSeries => c.series || 'F1'));
      cardSeries.forEach((series: ArchiveSeries): void => { this.refreshFollowedRoster(series); });
    }
    // Auto-refresh only an explicitly selected real source; reuse the last snapshot offline.
    if (this.ready && !this.snapshot.isDemo && !this.busy && PrivacyAccess.networkAllowed()) {
      this.allHomeArchives();
      this.refreshData().catch(() => { if (this.pageAlive) { this.feedback = '自动同步未完成，已保留上次数据'; } });
    }
  }

  private startClock(): void {
    if (this.appForeground && this.clockId === -1) {
      this.clockNow = Date.now();
      this.clockId = setInterval(() => {
        this.clockNow = Date.now();
        if (this.ready && this.networkState !== 'offline') {
          const series = this.activeTab === 1 ? this.calendarSeries : this.activeTab === 2 ? this.widgetSeries :
            this.activeTab === 3 ? this.favoriteSeries : this.homeSeries;
          this.refreshFollowedRoster(series);
        }
      }, 60000);
    }
  }

  private onAppVisibility(): void {
    if (!this.pageAlive) { return; }
    if (!this.appForeground) {
      this.gripSurfaceActive = false;
      this.grip.stop();
      this.network.stop();
      this.gripTouching = false; this.gripScrolling = false;
      this.gripTouches.clear();
      if (this.clockId !== -1) { clearInterval(this.clockId); this.clockId = -1; }
      return;
    }
    this.startClock();
    if (this.ready) {
      this.configureGrip();
      this.network.start((state: NetworkState): void => {
        if (!this.pageAlive || !this.appForeground) { return; }
        this.networkRestored = state === 'online' && (this.networkState === 'offline' || this.networkRestored);
        this.networkState = state;
      });
    }
  }

  private gripSurfaceVisible(): boolean {
    return this.smartGripEnabled && this.pageAlive && this.ready && this.appForeground &&
      this.activeTab === 0 && this.windowHeight >= 560;
  }

  private configureGrip(): void {
    this.gripSurfaceActive = this.gripSurfaceVisible();
    if (!this.gripSurfaceActive) { this.grip.stop(); return; }
    this.grip.start(this.gripMode, (state: GripState): void => {
      this.gripSupport = state.support;
      if (state.side !== this.gripSide) {
        this.getUIContext().animateTo({ duration: 310, curve: Curve.FastOutSlowIn }, () => {
          this.gripSide = state.side;
        });
      }
    });
    this.onGripLockChanged();
  }

  private onGripSurfaceChanged(): void {
    const visible = this.gripSurfaceVisible();
    if (visible !== this.gripSurfaceActive) { this.configureGrip(); }
  }

  private onGripLockChanged(): void {
    this.grip.setBlocked(this.gripTouching || this.gripScrolling || this.showDetails || this.showComparison || this.calendarBusy || this.sharing);
  }

  private changeGrip(mode: GripMode): void {
    if (!this.pageAlive || !this.ready || !this.smartGripEnabled) { return; }
    this.gripMode = mode;
    this.configureGrip();
    this.saveGripChoice('gripMode', mode);
  }

  private setSmartGrip(enabled: boolean): void {
    if (!this.pageAlive || !this.ready || enabled === this.smartGripEnabled) { return; }
    this.smartGripEnabled = enabled;
    this.configureGrip();
    this.saveGripChoice('smartGripEnabled', enabled);
  }

  private saveGripChoice(key: string, value: string | boolean): void {
    const revision = this.initializationRevision; const saveRevision = ++this.gripSaveRevision;
    this.gripSaveStatus = '正在保存…';
    this.persistSetting(key, value).then((): void => {
      if (this.currentInitialization(revision) && this.gripSaveRevision === saveRevision) { this.gripSaveStatus = ''; }
    }).catch((): void => {
      if (this.currentInitialization(revision) && this.gripSaveRevision === saveRevision) {
        this.gripSaveStatus = '当前模式已应用，但未能保存；重启后可能恢复原选择，可再次点击重试';
      }
    });
  }

  private gripDescription(): string {
    if (!this.smartGripEnabled) { return '赛事选择栏位于赛季页顶部。'; }
    if (this.gripMode !== 'auto') { return '首页周末按钮固定在所选侧。'; }
    if (this.gripSupport === 'unsupported') { return '当前设备不支持握姿识别，可手动固定左侧或右侧。'; }
    if (this.gripSupport === 'denied') { return '系统未允许握姿识别，可使用手动布局。'; }
    if (this.gripSupport === 'error') { return '握姿服务暂不可用，保留当前位置，可使用手动布局。'; }
    return '由系统识别握持手，调整首页周末按钮的位置。未识别、双手或放下时保持原位。';
  }

  private async saveAccent(color: string): Promise<void> {
    const choice = normalizeAccent(color);
    await this.persistSetting('interfaceAccent', choice);
    this.accentChoice = choice;
  }

  private async persistSetting(key: string, value: string | number | boolean): Promise<void> {
    await this.settings.save(this.context(), key, value);
  }

  private focusSeries(driver: boolean): ArchiveSeries {
    const saved = driver ? this.supportedDriver : this.supportedTeam;
    const series = saved.split(' · ')[0] as ArchiveSeries;
    if (saved.includes(' · ') && ['F1', 'F2', 'F3', 'WEC', 'FE', 'IndyCar'].includes(series)) { return series; }
    return (driver ? this.favoriteDriver : this.favoriteTeam) ? 'F1' : this.homeSeries;
  }

  @State private favoriteRosters: FavoriteRoster[] = [];
  @State private loadingRosters: string[] = [];

  private roster(series: string, driver: boolean): FavoriteRoster | undefined {
    return favoriteYear(this.favoriteRosters, series, SeasonWindow.currentSeason(this.clockNow), driver);
  }

  private favoriteRows(series: string, driver: boolean): WidgetCompetitor[] {
    if (driver) {
      const directory = this.roster(series, true)?.rows.filter((row: WidgetCompetitor): boolean => row.kind === 'drivers');
      if (directory?.length) {
        if (series !== 'F1') { return directory; }
        return directory.map((row: WidgetCompetitor): WidgetCompetitor => {
          const driver = this.snapshot.drivers.find((d: DriverStanding): boolean => row.aliases?.includes(d.id) || d.name === row.name);
          if (!driver) { return row; }
          return { id: row.id, name: this.driverName(driver), team: row.team, group: row.group, kind: row.kind, pending: row.pending,
            provisional: row.provisional, position: row.position, points: row.points, aliases: row.aliases, color: driver.color, number: driver.number };
        });
      }
    }
    if (series === 'F1') {
      if (driver) {
        return this.snapshot.drivers.map((r: DriverStanding): WidgetCompetitor => ({ id: r.id, name: this.driverName(r),
          points: r.points, position: r.position, group: '', kind: 'drivers', team: r.teamName, number: r.number, color: r.color }));
      }
      const teams = this.roster(series, false)?.rows.filter((row: WidgetCompetitor): boolean => row.kind === 'teams') || [];
      return this.snapshot.teams.map((r: TeamStanding): WidgetCompetitor => {
        const live = savedStanding(teams, r.id);
        return { id: r.id, name: this.teamName(r), provisional: live?.provisional, points: live?.points ?? r.points,
          position: live?.position ?? r.position, group: '', kind: 'teams', color: r.color };
      });
    }
    return this.roster(series, driver)?.rows.filter((row: WidgetCompetitor): boolean =>
      (row.kind === 'drivers') === driver) || [];
  }

  private teamDrivers(team: TeamStanding): WidgetCompetitor[] {
    const config: WidgetConfig = { series: 'F1', season: this.snapshot.season, kind: 'driver', theme: 'system', entityId: '', formId: '' };
    const members = this.snapshot.drivers.filter((d: DriverStanding): boolean => d.teamId === team.id);
    const directory = this.directoryRows(config);
    const roster = directory.filter((r: WidgetCompetitor): boolean => r.team?.toLowerCase() === team.name.toLowerCase() ||
      members.some((d: DriverStanding): boolean => !!r.aliases?.includes(d.id) || d.name === r.name));
    const rows = members.map((d: DriverStanding): WidgetCompetitor => ({ id: d.id, name: d.name, points: d.points,
      position: d.position, group: '', kind: 'drivers' }));
    return rows.concat(roster.filter((r: WidgetCompetitor): boolean => !members.some((d: DriverStanding): boolean =>
      r.id === d.id || !!r.aliases?.includes(d.id) || d.name.toLowerCase() === r.name.toLowerCase())));

  }

  private async readFavoriteYear(series: ArchiveSeries, year: number, network: boolean): Promise<FavoriteRoster> {
    const roster = await SeasonDrivers.read(this.context(), series, year, network);
    return { series: series, year: year, participating: roster.participating, rows: roster.drivers.map((r): WidgetCompetitor => SeasonDrivers.competitor(r)).concat(roster.teams) };
  }

  private async loadFavoriteRoster(series: ArchiveSeries, refresh: boolean = false): Promise<void> {
    if (!this.pageAlive) { return; }
    const current = SeasonWindow.currentSeason(this.clockNow);
    const key = series + ':' + current;
    if (this.loadingRosters.includes(key)) { return; }
    this.loadingRosters = this.loadingRosters.concat([key]);
    try {
      const years = series === 'FE' ? [current, current + 1, current - 1] : [current, current - 1];
      for (const year of years) {
        if (year < current && series === 'F1') { break; }
        if (year < current && (this.roster(series, true)?.year || 0) >= current &&
          (this.roster(series, false)?.year || 0) >= current) { break; }
        const roster = this.favoriteRosters.find((r: FavoriteRoster): boolean => r.series === series && r.year === year);
        if (refresh || !roster) {
          try {
            const next = await this.readFavoriteYear(series, year, refresh);
            if (!this.pageAlive) { return; }
            if (next.rows.length || !roster) {
              this.favoriteRosters = this.favoriteRosters.filter((r: FavoriteRoster): boolean =>
                r.series !== series || r.year !== year).concat([next]);
            }
          } catch { /* Keep the cached rows and try the preceding season. */ }
        }
      }
    } finally { if (this.pageAlive) { this.loadingRosters = this.loadingRosters.filter((k: string): boolean => k !== key); } }
  }

  private loadFollowedSeries(): void {
    const series = new Set<ArchiveSeries>([this.favoriteSeries, this.focusSeries(true), this.focusSeries(false)]);
    series.forEach((s: ArchiveSeries) => { this.refreshFollowedRoster(s); });
  }

  private rosterCheckedAt: Map<string, number> = new Map();

  private async refreshFollowedRoster(series: ArchiveSeries): Promise<void> {
    if (!this.pageAlive || !this.ready) { return; }
    await this.loadFavoriteRoster(series);
    const key = series + ':' + SeasonWindow.currentSeason(this.clockNow);
    const now = Date.now();
    if (!this.pageAlive || this.loadingRosters.includes(key) || this.networkState === 'offline' ||
      now - (this.rosterCheckedAt.get(key) || 0) < 240000 || !PrivacyAccess.networkAllowed()) { return; }
    this.rosterCheckedAt.set(key, now);
    await this.loadFavoriteRoster(series, true);
  }

  private savedFavorite(series: string, driver: boolean): string {
    const saved = driver ? this.supportedDriver : this.supportedTeam;
    const prefix = series + ' · ';
    return saved.startsWith(prefix) ? saved.slice(prefix.length) : '';
  }

  private focusName(driver: boolean): string {
    return this.focusStanding(driver)?.name || favoriteName(this.savedFavorite(this.focusSeries(driver), driver));
  }

  private focusStanding(driver: boolean): WidgetCompetitor | undefined {
    const series = this.focusSeries(driver);
    const rows = this.favoriteRows(series, driver);
    const saved = this.savedFavorite(series, driver);
    return saved ? savedStanding(rows, saved) : rows[0];
  }

  private favoriteArtwork(series: ArchiveSeries, year: number, row: WidgetCompetitor): string {
    if (row.kind === 'drivers') {
      if (series === 'F1') {
        const driver = this.snapshot.drivers.find((d: DriverStanding): boolean => d.id === row.id || !!row.aliases?.includes(d.id));
        return f1DriverArtwork(year, driver?.id || row.id, driver?.name || row.name);
      }
      return rosterArtwork(series, RegionalWidget.label(series, year), row.name);
    }
    const maker = row.kind === 'manufacturers' ? (series === 'FE' ? 'femaker' : series === 'WEC' ? 'wecmaker' : 'indyengine') : series;
    return teamArtwork(maker, year, row.name) || teamArtwork(series, year, row.id) || teamArtwork(series, year, row.name);
  }

  private favoriteColor(series: ArchiveSeries, year: number, row: WidgetCompetitor): string {
    const team = row.kind === 'drivers' ? row.team || '' : row.name;
    return row.color || driverCarColor(series, year, team, row.number || '') || teamCardColor(team) || palette(this.dark).secondary;
  }

  private focusYear(driver: boolean): number {
    return this.roster(this.focusSeries(driver), driver)?.year || SeasonWindow.currentSeason(this.clockNow);
  }

  @Builder
  private seriesFocus($$: FocusTileProps) {
    if ($$.row) {
      StandingTile({ name: $$.row.name, subtitle: [this.focusSeries($$.driver), $$.row.group,
        $$.driver ? '车手积分' : $$.row.kind === 'manufacturers' ? '厂商积分' : '车队积分'].filter((v: string) => !!v).join(' · '),
        portrait: $$.driver, pending: !!$$.row.pending, provisional: !!$$.row.provisional, rank: $$.row.position,
        points: $$.row.points, color: this.favoriteColor(this.focusSeries($$.driver), this.focusYear($$.driver), $$.row),
        artworkKey: this.favoriteArtwork(this.focusSeries($$.driver), this.focusYear($$.driver), $$.row), artworkFallback: $$.row.name,
        dark: this.dark, onOpen: () => this.openStandingProfile(this.focusSeries($$.driver),
          this.focusYear($$.driver), $$.row!) })
        .width(this.fontScale >= 1.3 && this.windowWidth < 720 ? '100%' : '48.2%')
    } else {
      Button(this.focusSeries($$.driver) + ' · ' + (this.focusName($$.driver) || ($$.driver ? '车手积分榜' : '车队 / 厂商榜')))
        .width(this.fontScale >= 1.3 && this.windowWidth < 720 ? '100%' : '48.2%').height(standingTileHeight(this.fontScale)).borderRadius(Corners.card)
        .fontColor(palette(this.dark).text).backgroundColor(palette(this.dark).surface)
        .onClick(() => this.openSupported($$.driver))
    }
  }

  @State private profileRow: StandingRowView | undefined = undefined;
  @State private widgetWeekend: WidgetConfig | undefined = undefined;
  @State private profileCompetitor: WidgetCompetitor | undefined = undefined;
  private profileSeries: ArchiveSeries = 'F1';
  private profileYear: number = 0;

  private openProfileLink(series: ArchiveSeries, year: number, row: WidgetCompetitor): void {
    if (series === 'IndyCar') { return; }
    if (series === 'F1' && year === this.snapshot.season) {
      if (row.kind === 'drivers') {
        const driver = this.snapshot.drivers.find((d: DriverStanding): boolean => d.id === row.id || d.name === row.name || !!row.aliases?.includes(d.id));
        if (driver && !row.provisional && driver.position === row.position && driver.points === row.points) { this.openDetails('driver', driver.id); return; }
      } else if (row.kind === 'teams') {
        const team = this.snapshot.teams.find((t: TeamStanding): boolean => t.id === row.id || t.name.toLowerCase() === row.name.toLowerCase());
        if (team && !row.provisional && team.position === row.position && team.points === row.points) { this.openDetails('team', team.id); return; }
      }
    }
    this.openStandingProfile(series, year, row);
  }

  private openStandingProfile(series: ArchiveSeries, year: number, row: WidgetCompetitor): void {
    const driver = row.kind === 'drivers';
    const canonical = series === 'F1' && driver ? this.snapshot.drivers.find((d: DriverStanding): boolean =>
      d.id === row.id || !!row.aliases?.includes(d.id) || this.driverName(d) === row.name)?.name : undefined;
    this.profileRow = { id: row.id, name: row.name, number: row.number, positionLabel: row.positionLabel, originalName: canonical || row.name, pending: row.pending, provisional: row.provisional, position: row.position, points: row.points, subtitle: [row.group, row.team].filter((s): boolean => !!s).join(' · '),
      code: '', color: this.favoriteColor(series, year, row), portrait: driver,
      teamMark: driver ? teamArtwork(series, year, row.team || '') : '',
      artworkKey: this.favoriteArtwork(series, year, row) };
    this.profileCompetitor = row; this.profileSeries = series; this.profileYear = year;
    this.openDetails('standing', row.id);
  }

  private async widgetRaceExists(config: WidgetConfig, id: string): Promise<boolean> {
    if ((config.series === 'F2' || config.series === 'F3') && !this.usesMeetingCard(config)) {
      return JuniorCalendar.getSeason(config.series, config.season)?.rounds.some((r: JuniorRound): boolean => r.id === id) || false;
    }
    const data = await this.loadWidgetSeason(config);
    return data?.events.some((event): boolean => event.id === id) || false;
  }

  private async widgetCompetitor(config: WidgetConfig): Promise<WidgetCompetitor | undefined> {
    if (!config.entityId || (config.kind !== 'driver' && config.kind !== 'team')) { return undefined; }
    if (config.series === 'F2' || config.series === 'F3') {
      const snapshot = await WidgetUpdater.juniorSnapshot(this.context(), config.series, config.season);
      const driver = config.kind === 'driver';
      const row = (driver ? snapshot?.drivers : snapshot?.teams)?.find((r: JuniorStanding): boolean => r.id === config.entityId);
      return row ? { id: row.id, name: row.name, position: row.position, points: row.points,
        kind: driver ? 'drivers' : 'teams', group: '' } : undefined;
    }
    const data = await this.loadWidgetSeason(config);
    return data?.competitors.find((r: WidgetCompetitor): boolean => r.id === config.entityId &&
      (r.kind === 'drivers') === (config.kind === 'driver'));
  }

  private openSupported(driver: boolean, row?: WidgetCompetitor, series: ArchiveSeries = this.focusSeries(driver),
    year: number = this.roster(series, driver)?.year || SeasonWindow.currentSeason(this.clockNow)): void {
    this.selectCalendar(series);
    this.openedWidgetStanding = row ? JSON.stringify([row.kind, row.group]) : '';
    this.openedWidgetSeason = this.regionalSeries(series) ? RegionalWidget.label(series, year) : '';
    this.juniorSeason = year;
    this.seasonTab = driver ? 1 : (series === 'FE' && row?.kind === 'manufacturers') ||
      (series === 'WEC' && row?.kind === 'teams') ? 3 : 2;
    this.showDetails = false; this.activeTab = 1;
    this.tabsController.changeIndex(1);
    this.seasonScroller.scrollEdge(Edge.Top);
  }

  private async support(series: string, kind: 'driver' | 'team', row: WidgetCompetitor): Promise<boolean> {
    if (!this.pageAlive || !this.ready || this.savingFavorite || this.favoriteSeries !== series ||
      !this.favoriteRows(series, kind === 'driver').some((choice: WidgetCompetitor): boolean => choice.id === row.id)) { return false; }
    this.savingFavorite = true;
    const revision = this.initializationRevision;
    const value = series + ' · ' + row.id;
    try {
      await this.persistSetting(kind === 'driver' ? 'supportedDriver' : 'supportedTeam', value);
      if (!this.currentInitialization(revision)) { return false; }
      if (kind === 'driver') { this.supportedDriver = value; } else { this.supportedTeam = value; }
      this.feedback = '已关注 ' + row.name;
      return true;
    } catch { return false; }
    finally { if (this.currentInitialization(revision)) { this.savingFavorite = false; } }
  }

  private async changeFavorite(kind: 'driver' | 'team', id: string): Promise<boolean> {
    if (!this.pageAlive || !this.ready || this.savingFavorite) { return false; }
    const exists = kind === 'driver' ? this.snapshot.drivers.some((driver: DriverStanding): boolean => driver.id === id) :
      this.snapshot.teams.some((team: TeamStanding): boolean => team.id === id);
    if (!exists) { return false; }
    const revision = this.initializationRevision; const context = this.context();
    this.savingFavorite = true;
    try {
      const clearKey = kind === 'driver' ? 'supportedDriver' : 'supportedTeam';
      await this.settings.save(context, kind, id, clearKey);
      if (this.currentInitialization(revision)) {
        if (kind === 'driver') { this.supportedDriver = ''; } else { this.supportedTeam = ''; }
        if (kind === 'driver') { this.favoriteDriver = id; } else { this.favoriteTeam = id; }
        this.feedback = '关注设置已保存';
        return true;
      }
    } catch (error) {
      if (this.currentInitialization(revision)) { this.feedback = '关注设置未保存，已保留原选择，请重试'; }
    } finally { if (this.currentInitialization(revision)) { this.savingFavorite = false; } }
    return false;
  }

  private async changeReminderLead(minutes: number): Promise<void> {
    if (!this.pageAlive || !this.ready || this.savingReminder || !CalendarReminder.leadOptions().includes(minutes)) { return; }
    const revision = this.initializationRevision; const context = this.context();
    this.savingReminder = true; this.reminderStatus = '正在保存…';
    try {
      await this.settings.save(context, 'reminderLeadMinutes', minutes);
      if (this.currentInitialization(revision)) { this.reminderLeadMinutes = minutes; this.reminderStatus = '已保存，将用于新建日历和导出文件'; }
    } catch (error) {
      if (this.currentInitialization(revision)) { this.reminderStatus = '未能保存，已保留原提醒时间，请重试'; }
    } finally { if (this.currentInitialization(revision)) { this.savingReminder = false; } }
  }

  private displayPreferences(): DisplayPreferences {
    return { nameStyle: this.nameStyle, timeZone: this.timeZone };
  }

  private timeZonePickerIndex(): number {
    return this.timeZoneChangeIndex >= 0 ? this.timeZoneChangeIndex :
      DisplaySettings.timeZones().findIndex((zone: TimeZoneOption): boolean => zone.id === this.timeZone);
  }

  private timeZonePickerLabel(): string {
    const zone = DisplaySettings.timeZones()[this.timeZonePickerIndex()];
    const label = zone?.id ? zone.label : '跟随系统';
    return this.timeZoneChangeIndex >= 0 ? `${label} · 应用中` : label;
  }

  private async changeDisplay(nameStyle: NameStyle, timeZone: string): Promise<void> {
    if (!this.pageAlive || !this.ready || this.savingDisplay) { return; }
    const choice: DisplayPreferences = DisplaySettings.normalize({ nameStyle: nameStyle, timeZone: timeZone });
    this.timeZoneChangeIndex = DisplaySettings.timeZones().findIndex((zone: TimeZoneOption): boolean => zone.id === choice.timeZone);
    if (choice.timeZone && !DisplayTime.canFormat(choice.timeZone)) {
      this.timeZoneChangeIndex = -1; this.timeZonePickerRevision++;
      this.displayStatus = '当前设备暂不能转换该时区，已保留原设置，可稍后重试'; return;
    }
    const revision = this.initializationRevision;
    const context = this.context();
    this.savingDisplay = true;
    this.displayStatus = '正在保存显示偏好…';
    try {
      await F1Store.getInstance().saveDisplayPreferences(choice);
      if (this.currentInitialization(revision)) { this.nameStyle = choice.nameStyle; this.timeZone = choice.timeZone; }
    } catch (error) {
      if (this.currentInitialization(revision)) {
        this.displayStatus = '未能保存，已保留原设置'; this.savingDisplay = false;
        this.timeZoneChangeIndex = -1; this.timeZonePickerRevision++;
      }
      return;
    }
    try {
      // Complete the user's saved display change using the captured context.
      // Publishing reads every card's own cache and latest shared display choice.
      const report: WidgetUpdateReport = await WidgetUpdater.updateDisplay(context);
      if (!this.currentInitialization(revision)) { return; }
      this.displayStatus = report.attempted === 0 ? '已保存，应用与新卡片将使用此设置' :
        `已保存 · 桌面卡片已更新 ${report.updated}/${report.attempted}`;
      if (report.failed > 0) { this.displayStatus += '，可重新应用'; }
    } catch (error) {
      if (this.currentInitialization(revision)) { this.displayStatus = '偏好已保存，桌面卡片更新未完成，可重新应用'; }
    } finally {
      if (this.currentInitialization(revision)) { this.savingDisplay = false; this.timeZoneChangeIndex = -1; }
    }
  }

  private driverName(driver: DriverStanding): string {
    return F1Names.driver(driver.id, driver.name, this.nameStyle);
  }

  private teamName(team: TeamStanding): string {
    return F1Names.team(team.id, team.name, this.nameStyle);
  }

  private raceName(race: RaceWeekend): string {
    return F1Names.race(race.circuitId, race.name, 'zh');
  }

  private circuitName(race: RaceWeekend): string {
    return F1Names.circuit(race.circuitId, race.circuit, this.nameStyle);
  }

  private refreshViewportMetrics(): void {
    // A density change can keep the same pixel bounds without firing onAreaChange.
    try {
      const ui = this.getUIContext();
      const size = ui.getComponentUtils().getRectangleById('gridwalk-app-shell').size;
      if (size.width > 0 && size.height > 0) {
        this.windowWidth = ui.px2vp(size.width);
        this.windowHeight = ui.px2vp(size.height);
      }
    } catch (error) { /* The first configuration notification can precede the shell's layout. */ }
  }

  private onConfigurationChanged(): void {
    this.refreshViewportMetrics();
    this.dark = AppearanceSettings.isDark(this.appearanceMode, WidgetAppearance.isSystemDark(this.context()));
    this.updateSystemBars();
  }

  private applyTheme(): void {
    try {
      this.context().setColorMode(this.appearanceMode === 'system' ? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET :
        this.appearanceMode === 'dark' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
    } catch (error) { console.warn('HarF1: system color mode unavailable; retaining app palette.'); }
    this.onConfigurationChanged();
  }

  private changeAppearance(mode: AppearanceMode): void {
    if (!this.pageAlive || !this.ready) { return; }
    const revision = this.initializationRevision; const saveRevision = ++this.appearanceSaveRevision;
    this.appearanceMode = mode; this.applyTheme();
    this.appearanceSaveStatus = '正在保存…';
    this.persistSetting('appearanceMode', mode).then((): void => {
      if (this.currentInitialization(revision) && this.appearanceSaveRevision === saveRevision) { this.appearanceSaveStatus = ''; }
    }).catch((): void => {
      if (this.currentInitialization(revision) && this.appearanceSaveRevision === saveRevision) {
        this.appearanceSaveStatus = '当前外观已应用，但未能保存；重启后可能恢复原选择，可再次点击重试';
      }
    });
  }

  private updateSystemBars(): void {
    const revision = this.initializationRevision;
    window.getLastWindow(this.context()).then((mainWindow: window.Window) => {
      if (!this.pageAlive || this.initializationRevision !== revision) { return; }
      mainWindow.setWindowSystemBarProperties({
        statusBarColor: '#00000000', navigationBarColor: '#00000000',
        navigationBarContentColor: this.dark ? '#FFFFFF' : '#121C2C'
      }).catch(() => {});
    }).catch(() => {});
  }

  private onLaunchChanged(): void {
    if (!this.pageAlive || !this.ready) { return; }
    const formId = AppStorage.get<string>('launchFormId') || '';
    const kind = AppStorage.get<string>('launchKind') || '';
    const entityId = AppStorage.get<string>('launchEntityId') || '';
    if (!formId && !kind) { return; }
    const revision = ++this.launchRequestRevision;
    // Consume once. Page recreation must not replay an old desktop tap.
    AppStorage.setOrCreate('launchKind', ''); AppStorage.setOrCreate('launchEntityId', ''); AppStorage.setOrCreate('launchFormId', '');
    if (kind === 'race' || kind === 'sessions' || kind === 'driver' || kind === 'team') {
      this.openWidgetDetails(kind, entityId, formId, revision).catch(() => {
        if (this.currentLaunch(revision)) { this.feedback = '卡片详情暂不可用，请先刷新赛季数据'; }
      });
    } else if (formId) {
      // Open the editor only after its stored configuration is available.
      this.feedback = '正在读取卡片配置…';
      this.loadCardForEditing(formId, revision).catch(() => {
        if (this.currentLaunch(revision)) { this.feedback = '这张卡片尚未登记，请从桌面重新添加'; }
      });
    } else if (kind === 'fusion') {
      this.showDetails = false; this.showComparison = false; this.showRaceResults = false;
      this.browsingTemplates = true;
      this.activeTab = 2;
      this.tabsController.changeIndex(2);
    }
  }

  private currentLaunch(revision: number): boolean { return this.pageAlive && this.launchRequestRevision === revision; }

  private async openWidgetDetails(kind: string, entityId: string, formId: string, revision: number = this.launchRequestRevision): Promise<void> {
    if (!this.ready || !this.currentLaunch(revision)) { return; }
    let targetKind = kind; let targetId = entityId;
    if (formId.length > 0) {
      let config = await F1Store.getInstance().readWidgetConfig(formId);
      if (!this.currentLaunch(revision)) { return; }
      if (!config) { await this.loadCardForEditing(formId, revision); return; }
      if (config.kind === 'fusion') { await this.loadCardForEditing(formId,revision); return; }
      if ((config.kind === 'driver' || config.kind === 'team') && (!entityId || !config.entityId)) {
        await this.loadCardForEditing(formId, revision);
        return;
      }
      if (WidgetUpdater.followsWeekend(config)) {
        const live = await WidgetUpdater.weekend(this.context(), config, this.clockNow,
          WidgetAppearance.isSystemDark(this.context()), this.displayPreferences());
        if (!this.currentLaunch(revision)) { return; }
        config = live.config;
        entityId = entityId || live.view.entityId;
        targetId = entityId;
      }
      if (config.kind === 'driver' && config.entityId?.startsWith('driver:')) {
        const series = config.series || 'F1';
        const roster = await SeasonDrivers.read(this.context(), series, config.season);
        if (!this.currentLaunch(revision)) { return; }
        const driver = DriverDirectory.resolve(roster.drivers, config.entityId);
        if (driver) { this.openStandingProfile(series, config.season, SeasonDrivers.competitor(driver)); return; }
      }
      if (config.series && config.series !== 'F1') {
        const row = await this.widgetCompetitor(config).catch((): undefined => undefined);
        if (!this.currentLaunch(revision)) { return; }
        if (row) { this.openStandingProfile(config.series, config.season, row); return; }
        if (entityId && (kind === 'race' || kind === 'sessions') && (config.kind === 'race' || config.kind === 'sessions')) {
          const exists = await this.widgetRaceExists(config, entityId).catch((): boolean => false);
          if (!this.currentLaunch(revision)) { return; }
          if (exists) { this.widgetWeekend = config; this.openDetails('seriesWeekend', entityId); return; }
        }
        this.openedWidgetStanding = '';
        let manufacturerTab = false;
        if (this.regionalSeries(config.series) && (config.kind === 'team' || config.kind === 'driver')) {
          try {
            const parts = JSON.parse(config.entityId) as string[];
            if (Array.isArray(parts) && parts.length === 3) {
              this.openedWidgetStanding = JSON.stringify(parts.slice(0, 2));
              manufacturerTab = config.series === 'FE' && parts[0] === 'manufacturers';
            }
          } catch { /* An older card can still open its season. */ }
        }
        this.openedWidgetSeason = this.regionalSeries(config.series) ? RegionalWidget.label(config.series, config.season) : '';
        this.calendarSeries = config.series; this.juniorSeason = config.season;
        this.seasonTab = config.kind === 'driver' ? 1 : config.kind === 'team' ? (manufacturerTab ? 3 : 2) : 0;
        this.showDetails = false; this.activeTab = 1; this.tabsController.changeIndex(1);
        this.seasonScroller.scrollEdge(Edge.Top);
        return;
      }
      if (config !== undefined && config.season !== this.snapshot.season) {
        this.calendarSeries = 'F1';
        this.f1CalendarYear = config.season;
        this.seasonTab = config.kind === 'driver' ? 1 : config.kind === 'team' ? 2 : 0;
        this.showDetails = false;
        this.activeTab = 1;
        this.tabsController.changeIndex(1);
        this.seasonScroller.scrollEdge(Edge.Top);
        return;
      }
      if (config) {
        targetKind = config.kind;
        // Stored object choices win over a tap from an older rendered score card.
        // Auto-race cards can retain their valid visible race when no fixed ID exists.
        targetId = config.entityId || ((config.kind === 'race' || config.kind === 'sessions') &&
          (kind === 'race' || kind === 'sessions') && this.snapshot.races.some((race: RaceWeekend): boolean => race.id === entityId) ? entityId : '');
      }
    }
    if (targetId.length > 0) { this.openDetails(targetKind === 'sessions' ? 'race' : targetKind, targetId); }
    else {
      this.showDetails = false; this.showComparison = false;
      this.calendarSeries = 'F1'; this.activeTab = 1; this.tabsController.changeIndex(1);
    }
  }

  private beginEditing(config: WidgetConfig): void {
    this.launchRequestRevision++;
    this.widgetYearRevision++;
    this.showDetails = false;
    this.showComparison = false;
    this.showRaceResults = false;
    this.browsingTemplates = false;
    this.editingFormId = config.formId;
    this.editingSeason = config.season;
    this.widgetKind = config.kind;
    if (config.kind === 'fusion') { this.widgetDimension = 3; }
    this.feWidgetTable = config.series === 'FE' && config.entityId.startsWith('["manufacturers",') ? 'manufacturers' : 'teams';
    this.widgetSeries = config.series || 'F1';
    this.widgetJuniorSeason = config.season;
    if (config.kind === 'sessions') { this.widgetDimension = 2; }
    else {
      const request = ++this.dimensionRevision;
      try {
        formProvider.getPublishedRunningFormInfoById(config.formId).then((info): void => {
          if (this.editingFormId === config.formId && request === this.dimensionRevision && (info.dimension === 2 || info.dimension === 3)) {
            this.widgetDimension = info.dimension;
          }
        }).catch((): void => {});
      } catch { /* Keep the preview available on older hosts. */ }
    }
    this.widgetEntity = config.entityId;
    this.widgetTheme = config.theme;
    this.chooseDefaultWidgetYear();
    this.loadEditingSnapshot();
    this.widgetsScroller.scrollEdge(Edge.Top);
  }

  private async loadCardForEditing(formId: string, revision: number = this.launchRequestRevision): Promise<void> {
    let config = await F1Store.getInstance().readWidgetConfig(formId);
    if (!config) {
      try {
        const info = await formProvider.getPublishedRunningFormInfoById(formId);
        config = WidgetUpdater.templateConfig(formId, info.formName);
      } catch { /* A removed desktop instance must not be recreated by a stale tap. */ }
    }
    if (!this.currentLaunch(revision)) { return; }
    if (config) {
      this.beginEditing(config);
      this.activeTab = 2;
      this.tabsController.changeIndex(2);
      this.feedback = '';
    } else {
      this.editingFormId = '';
      this.editingSeason = 0;
      this.feedback = '暂未找到这张卡片的配置，可重新添加';
    }
  }

  private driver(): DriverStanding | undefined {
    return this.snapshot.drivers.find((driver: DriverStanding) => driver.id === this.favoriteDriver) ||
      this.snapshot.drivers[0];
  }

  private team(): TeamStanding | undefined {
    return this.snapshot.teams.find((team: TeamStanding) => team.id === this.favoriteTeam) ||
      this.snapshot.teams[0];
  }

  @State private browsedF1Id: string = '';
  @State private homeRefreshVersion: number = 0;
  @State private homeSyncMessage: string = '';
  private homeArchiveJob?: Promise<string[]>;
  private allHomeArchives(): Promise<string[]> {
    if (!this.homeArchiveJob) {
      this.homeArchiveJob = refreshHomeArchives(this.context(), new Date().getFullYear())
        .finally(() => { this.homeArchiveJob = undefined; });
    }
    return this.homeArchiveJob;
  }
  private pendingHomeRefresh: number = 0;
  private queuedF1Refresh?: (status: string) => void;
  private activeF1Verdict: string = '';
  @State private lastF1Feedback: string = '';

  private overviewFeedback(): string {
    if (this.homeSyncMessage) { return this.homeSyncMessage; }
    return this.homeSeries !== 'F1' && this.feedback === this.lastF1Feedback ? '' : this.feedback;
  }

  private refreshFingerY: number = 0;
  private refreshFingerX: number = 0;
  private beganAtBottom: boolean = false;

  private refreshHome(): void {
    if (this.pendingHomeRefresh) { return; }
    const series = this.homeSeries;
    const version = this.homeRefreshVersion + 1;
    this.pendingHomeRefresh = version;
    this.homeSyncMessage = '';
    this.overviewRefreshing = true;
    this.homeRefreshVersion = version;
    const followed = new Set<ArchiveSeries>([series, this.favoriteSeries, this.focusSeries(true), this.focusSeries(false)]);
    followed.forEach((id: ArchiveSeries) => { this.loadFavoriteRoster(id, true); });
    const revision = this.initializationRevision;
    const snapshot = new Promise<string>((resolve) => { this.updateSnapshot(undefined, resolve); });
    const archives = this.allHomeArchives();
    Promise.all([snapshot.then((message: string): string => message), archives.then((ids: string[]): string => ids.join('、'))])
      .then((reports: string[]): void => {
        if (!this.currentInitialization(revision) || this.pendingHomeRefresh !== version) { return; }
        const missing = reports[1].split('、').filter((id: string): boolean => !!id);
        if (!reports[0].includes('已与服务器同步') && !missing.includes('F1')) { missing.push('F1'); }
        this.finishHomeRefresh(version, missing.length ? missing.join('、') + ' 同步未完成，已保留本地数据' : '六个系列赛的数据已同步');
      });
  }

  private finishHomeRefresh(version: number, status: string): void {
    if (!this.pageAlive || !version || this.pendingHomeRefresh !== version) { return; }
    this.pendingHomeRefresh = 0;
    this.overviewRefreshing = false;
    this.homeSyncMessage = status;
    try { this.getUIContext().getPromptAction().showToast({ message: this.homeSyncMessage, duration: 2400 }); }
    catch { /* The same result remains on the overview. */ }
  }

  private publishedHomeRaces: RaceWeekend[] = RacingArchive.publishedF1Weekends();

  private homeRaces(): RaceWeekend[] {
    const published = this.snapshot.isDemo || !this.snapshot.races.length ? [] : this.publishedHomeRaces.filter(
      (race: RaceWeekend): boolean => race.season === this.snapshot.season + 1);
    return this.snapshot.races.concat(published).filter((race: RaceWeekend): boolean => race.status !== 'cancelled');
  }

  private raceFocus(home: boolean = false): OverviewFocus {
    const remaining = (home ? this.homeRaces() : this.snapshot.races).filter((race: RaceWeekend) => !this.raceHasResults(race));
    const planned = RaceFocus.select(remaining, this.clockNow);
    // A weekend in practice or qualifying still owns the next scheduled Grand Prix.
    const next = (planned.current && RaceSchedule.next([planned.current], this.clockNow)) || planned.next;
    const recent = this.recentRace();
    const browsed = home && this.browsedF1Id ? this.homeRaces().find((r: RaceWeekend): boolean => r.id === this.browsedF1Id) : undefined;
    return { current: planned.current, next: next, recent: recent, selected: browsed || (home ? planned.current : undefined) || next || planned.current || recent,
      label: browsed && browsed.id !== next?.id ? (this.raceHasResults(browsed) ? '已完赛' : '赛季赛程') : home && planned.current && planned.current.id !== next?.id ? planned.label : next ? '下一站' : planned.current ? planned.label : '最近完赛' };
  }

  private nextRace(): RaceWeekend | undefined {
    return this.raceFocus(true).selected;
  }

  private visibleWeekend(selected: RaceWeekend | undefined): RaceWeekend[] {
    return selected && selected.sessions.length ? [selected] : [];
  }

  private recentRace(): RaceWeekend | undefined {
    let latest: RaceWeekend | undefined = undefined;
    for (const race of this.snapshot.races) {
      if (this.raceHasResults(race) && (!latest || race.round > latest.round)) { latest = race; }
    }
    return latest;
  }

  private refreshData(): Promise<void> {
    return this.updateSnapshot();
  }

  private chooseSource(mode: F1DataMode, season: number): Promise<void> {
    return this.updateSnapshot({ mode: mode, season: season });
  }

  private async updateSnapshot(selection?: F1Selection, onData?: (status: string) => void): Promise<void> {
    if (!this.pageAlive) { return; }
    if (this.busy) {
      if (onData) {
        if (this.activeF1Verdict) { onData(this.activeF1Verdict); }
        else { this.queuedF1Refresh = onData; }
      }
      return;
    }
    if ((!selection || selection.mode === 'remote') && !PrivacyAccess.networkAllowed()) {
      this.feedback = '未同意隐私声明，已保留本地数据';
      this.lastF1Feedback = this.feedback;
      if (!selection) { this.syncStatus = '未同意隐私声明 · 未联网'; onData?.(this.syncStatus); }
      return;
    }
    if (selection) {
      if (!SeasonCatalog.f1Selection(`${selection.mode}:${selection.season}`, false)) {
        this.feedback = '当前版本尚未收录该赛季来源，已保留原赛季';
        return;
      }
      this.sourceChangeIndex = SeasonCatalog.f1Selections(false).findIndex((choice: F1Selection): boolean =>
        choice.mode === selection.mode && choice.season === selection.season);
    }
    const revision = this.initializationRevision;
    this.busy = true;
    this.activeF1Verdict = '';
    const report = (message: string): void => {
      this.lastF1Feedback = this.feedback;
      if (selection) { return; }
      this.activeF1Verdict = message;
      const waiting = this.queuedF1Refresh;
      this.queuedF1Refresh = undefined;
      onData?.(message); waiting?.(message);
    };
    try {
      const repository = F1Repository.getInstance();
      const snapshot = selection ? await repository.selectSource(selection.mode, selection.season, true) : await repository.refresh();
      if (!this.currentInitialization(revision)) { return; }
      this.snapshot = snapshot;
      this.networkRestored = false;
      let saved = true;
      if (selection) {
        try {
          await this.persistSetting('dataSelection', `${selection.mode}:${selection.season}`);
        } catch (error) { saved = false; }
      }
      if (!this.currentInitialization(revision)) { return; }
      this.syncStatus = selection ? '已读取所选赛季数据' : snapshot.source?.includes('数据可能不是最新') ?
        '已读取服务器缓存，数据可能不是最新' : '赛历与积分已与服务器同步';
      this.feedback = this.syncStatus;
      report(this.syncStatus);
      await this.syncWidgets(revision);
      if (!saved && this.currentInitialization(revision)) { this.feedback += ' · 赛季选择未能保存'; }
    } catch (error) {
      if (!this.currentInitialization(revision)) { return; }
      const recovery = this.snapshot.fetchedAt ? '已保留上次数据' : '请稍后重试';
      const failure = error as BusinessError;
      hilog.warn(0xF1A2, 'GridWalkSync', 'F1 season sync failed: code=%{public}d reason=%{public}s',
        failure?.code || 0, failure?.message || 'unknown');
      if (selection) {
        this.feedback = error instanceof DataRateLimitError ? `${error.publicMessage()}，已保留原赛季` : '赛季切换未完成，已保留上次积分与赛历';
        this.syncStatus = '获取失败 · 保留上次数据';
      } else {
        this.feedback = error instanceof DataRateLimitError ? `${error.publicMessage()}，${recovery}` : `更新未完成，${recovery}`;
        this.syncStatus = `获取失败 · ${recovery}`;
        report(this.feedback);
      }
    } finally {
      if (this.currentInitialization(revision)) {
        this.sourceChangeIndex = -1; this.busy = false; this.activeF1Verdict = '';
        const waiting = this.queuedF1Refresh;
        this.queuedF1Refresh = undefined;
        if (waiting) { this.updateSnapshot(undefined, waiting); }
      }
    }
  }

  private async syncWidgets(revision: number = this.initializationRevision): Promise<void> {
    if (!this.currentInitialization(revision)) { return; }
    try {
      await WidgetUpdater.updateAll(this.context(), this.snapshot.season, this.snapshot.isDemo);
      if (!this.currentInitialization(revision)) { return; }
      const cards = await F1Store.getInstance().listWidgetConfigs();
      if (!this.currentInitialization(revision)) { return; }
      this.cards = cards;
    } catch (error) {
      hilog.warn(0xF1A2, 'GridWalkCards', 'Card refresh failed after snapshot update');
    }
  }

  private openDetails(kind: string, id: string, showResults: boolean = false): void {
    this.parentTeamId = this.showDetails && this.detailKind === 'team' && kind === 'driver' ? this.detailId : '';
    this.showRaceResults = showResults;
    this.feedback = '';
    this.detailKind = kind;
    this.detailId = id;
    this.showDetails = true;
  }

  private driverProfile(driver: DriverStanding): StandingRowView {
    return { id: driver.id, originalName: driver.name, number: driver.number, position: driver.position, name: this.driverName(driver),
        subtitle: F1Names.team(driver.teamId, driver.teamName, this.nameStyle), code: driver.code,
        teamMark: teamArtwork('F1', this.snapshot.season, driver.teamId) || teamArtwork('F1', this.snapshot.season, driver.teamName),
        points: driver.points, color: driver.color, portrait: true,
        artworkKey: f1DriverArtwork(this.snapshot.season, driver.id, driver.name) };
  }

  private teamProfile(team: TeamStanding): StandingRowView {
    return { id: team.id, originalName: team.name, position: team.position, name: this.teamName(team), subtitle: team.wins > 0 ? `${team.wins} 场胜利` : '',
      code: team.name, points: team.points, color: team.color, portrait: false,
      artworkKey: teamArtwork('F1', this.snapshot.season, team.id) || teamArtwork('F1', this.snapshot.season, team.name) };
  }

  private standingRows(): StandingRowView[] {
    return this.seasonTab === 1 ? this.snapshot.drivers.map((driver: DriverStanding): StandingRowView => this.driverProfile(driver)) :
      this.snapshot.teams.map((team: TeamStanding): StandingRowView => this.teamProfile(team));
  }

  private selectCalendar(series: ArchiveSeries): void {
    const direction = Math.sign(HOME_SERIES.indexOf(series) - HOME_SERIES.indexOf(this.calendarSeries));
    this.openedWidgetSeason = ''; this.openedWidgetStanding = '';
    this.calendarSeries = series;
    if (direction && this.activeTab === 1) { this.settleSlide(false, direction); }
    this.feedback = '';
    this.seasonScroller.scrollEdge(Edge.Top);
    this.persistSetting('calendarSeries', series).catch(() => { this.feedback = '系列选择未保存，可再次选择重试'; });
  }

  private calendarYear(): number {
    return this.f1CalendarYear || this.snapshot.season;
  }

  private inUpcomingCalendar(): boolean {
    return this.calendarSeries === 'F1' && this.seasonTab === 0 &&
      this.calendarYear() > SeasonWindow.currentSeason(this.clockNow);
  }

  private juniorYears(): number[] {
    return SeasonWindow.years(this.calendarSeries === 'F2' ? 'F2' : 'F3', this.clockNow);
  }

  private juniorCalendarYear(): number {
    return this.juniorYears().includes(this.juniorSeason) ? this.juniorSeason : SeasonWindow.currentSeason(this.clockNow);
  }

  private chooseCalendarYear(year: number): void {
    if (!year) { return; }
    this.f1CalendarYear = year;
    const current = SeasonWindow.currentSeason(this.clockNow);
    if (year === current && (this.snapshot.isDemo || this.snapshot.season !== year)) {
      this.chooseSource('remote', year);
    }
  }

  private raceHasResults(race: RaceWeekend): boolean {
    return !this.snapshot.isDemo && race.status !== 'cancelled' &&
      (race.status === 'completed' || ((this.snapshot.standingsRound || 0) >= race.round &&
        Date.parse(race.startAtUtc || race.date || '') <= this.clockNow));
  }

  private refreshRoundWinners(): void {
    const request = ++this.winnerRequest;
    const year = this.snapshot.season;
    if (this.winnerYear !== year || this.snapshot.isDemo) { this.roundWinners = {}; }
    this.winnerYear = year;
    if (this.snapshot.isDemo || !this.snapshot.races.length) { return; }
    loadF1SeasonResults(this.context(), String(year), this.networkState !== 'offline', history => {
      if (!this.pageAlive || request !== this.winnerRequest) { return; }
      const winners: Record<string,string> = {};
      for (const round of history.rounds) {
        const key = round.number + '/' + round.date;
        winners[key + '/zh'] = f1RoundWinner(round, 'zh');
        winners[key + '/original'] = f1RoundWinner(round, 'original');
      }
      this.roundWinners = winners;
    }, true).catch(() => {});
  }

  private openRaceSource(source: string): void {
    this.context().openLink(source, { appLinkingOnly: false }).catch(() => {
      this.feedback = '无法打开官方页面，请检查网络或浏览器后重试';
    });
  }

  private wideSeasonCalendar(): boolean {
    return this.seasonTab === 0 && this.windowWidth >= 840 && this.windowHeight >= 640 && this.fontScale < 1.3;
  }

  private selectSeasonRace(race: RaceWeekend): void {
    this.openDetails('race', race.id);
  }

  private calendarRowKey(race: RaceWeekend): string { return JSON.stringify(race); }

  @Builder
  private CalendarRaceRow(race: RaceWeekend, isNext: boolean) {
    CalendarRoundCard({ eventKey: race.id, number: race.round, title: this.raceName(race), preserveNames: true,
      country: race.country, winner: race.status === 'cancelled' || this.snapshot.isDemo ? '' :
        this.roundWinners[race.round + '/' + (race.date || race.startAtUtc.slice(0, 10)) + '/' + this.nameStyle] || '',
      circuit: this.circuitName(race) + (race.status === 'cancelled' ? ' · 已取消' : race.status === 'rescheduled' ? ' · 已改期' : ''),
      date: race.startAtUtc ? raceTime(race.startAtUtc, this.timeZone).split(' ')[0] : race.date || '',
      startAtUtc: race.startAtUtc, timeZone: this.timeZone, dark: this.dark, upcoming: isNext,
      sprint: race.sessions.some((session: RaceSession): boolean => session.type === 'sprint' && !session.cancelled),
      status: calendarRoundStatus(race.status || '', this.raceHasResults(race), race.date || '', race.startAtUtc, this.clockNow),
      onOpen: () => this.selectSeasonRace(race) })
  }

  @Builder
  private CalendarRows(nextId: string, overview: boolean) {
    ForEach(overview ? this.overviewRounds(nextId) : this.snapshot.races, (race: RaceWeekend) => {
      this.CalendarRaceRow(race, race.id === nextId)
    },
      (race: RaceWeekend) => this.calendarRowKey(race) + (race.id === nextId ? ':next' : ''))
  }

  @Builder
  private WideSeasonCalendar() {
    GridRow({ columns: 2, gutter: 16 }) {
      ForEach(this.snapshot.races, (race: RaceWeekend) => {
        GridCol() { this.CalendarRaceRow(race, race.id === this.raceFocus().next?.id) }
      }, (race: RaceWeekend) => this.calendarRowKey(race))
    }.width('100%')
  }

  private selectWidget(kind: WidgetKind, table: string = 'teams'): void {
    this.feWidgetTable = table;
    if (this.widgetKind !== kind) {
      this.widgetKind = kind;
      this.widgetEntity = kind === 'driver' ? this.favoriteDriver : kind === 'team' ? this.favoriteTeam : '';
    }
    if (kind === 'driver' && !this.editingFormId) { this.widgetEntity = ''; }
    if (kind === 'fusion') { this.widgetDimension = 3; this.widgetEntity = ''; }
    if (kind === 'sessions') { this.widgetDimension = 2; this.widgetEntity = ''; }
    this.widgetSeriesChanged();
    this.chooseDefaultWidgetYear();
    this.browsingTemplates = false;
    this.widgetsScroller.scrollEdge(Edge.Top);
  }

  private templateLabel(kind: string): string {
    return kind === 'fusion' ? '融合卡片' : kind === 'manufacturer' ? '厂商焦点' : kind === 'team' && (this.widgetSeries === 'WEC' || this.widgetSeries === 'IndyCar') ? '厂商焦点' : kind === 'sessions' ? '比赛周时间 · 2×2' : kind === 'race' ? '赛程倒计时' :
      kind === 'driver' ? '车手焦点' : '车队焦点';
  }

  private widgetConfig(formId: string): WidgetConfig {
    if (this.widgetKind === 'fusion') {
      return { formId: formId, kind: 'fusion', entityId: '', season: SeasonWindow.currentSeason(this.clockNow), theme: this.widgetTheme };
    }
    const config: WidgetConfig = { formId: formId, kind: this.widgetKind,
      entityId: this.widgetKind === 'sessions' || this.widgetKind === 'race' ? '' : this.widgetEntity,
      season: this.widgetKind === 'race' || this.widgetKind === 'sessions' ? SeasonWindow.currentSeason(this.clockNow) :
        this.editingFormId.length > 0 ? this.editingSeason :
        this.widgetSeries === 'F1' ? this.snapshot.season : this.widgetJuniorSeason, theme: this.widgetTheme };
    if (this.widgetSeries !== 'F1') { config.series = this.widgetSeries; }
    return config;
  }

  private directoryRows(config: WidgetConfig): WidgetCompetitor[] {
    return this.favoriteRosters.find((r: FavoriteRoster): boolean => r.series === (config.series || 'F1') && r.year === config.season)
      ?.rows.filter((r: WidgetCompetitor): boolean => r.kind === 'drivers') || [];
  }

  private widgetDrivers(config: WidgetConfig): WidgetCompetitor[] {
    const rows = this.directoryRows(config);
    return config.series === 'WEC' ? rows.filter((r: WidgetCompetitor): boolean => !/LM\s*GT3/i.test(r.group)) : rows;
  }

  private rosterTimers: Map<string, number> = new Map();

  private queueRosterRead(series: ArchiveSeries, year: number): void {
    const key = series + '/' + year;
    const timer = this.rosterTimers.get(key);
    if (timer !== undefined) { clearTimeout(timer); }
    this.rosterTimers.set(key, setTimeout((): void => {
      this.rosterTimers.delete(key);
      if (this.ready && this.pageAlive) {
        AppStorage.setOrCreate('widgetResultsChanged', key + '/' + Date.now());
        this.cards.filter((c: WidgetConfig): boolean => (c.series || 'F1') === series && c.season === year &&
          (c.kind === 'team' || c.kind === 'driver')).forEach((c: WidgetConfig): void => {
          WidgetUpdater.updateOne(this.context(), c.formId).catch((): void => {});
        });
        this.loadDirectory({ series: series, season: year, formId: '', entityId: '', kind: 'driver', theme: 'system' }).catch((): void => {});
      }
    }, 300));
  }

  private installRoster(next: FavoriteRoster): void {
    this.favoriteRosters = this.favoriteRosters.filter((r: FavoriteRoster): boolean => r.series !== next.series || r.year !== next.year).concat([next]);
    this.onWidgetSelectionChanged();
  }

  private async loadDirectory(config: WidgetConfig, network: boolean = false): Promise<void> {
    const series = config.series || 'F1';
    const revision = this.initializationRevision;
    const next = await this.readFavoriteYear(series, config.season, network);
    if (!this.currentInitialization(revision)) { return; }
    this.installRoster(next);
  }

  private presentWidget(config: WidgetConfig): WidgetViewData {
    if (config.kind === 'driver' && config.entityId?.startsWith('driver:')) {
      const view = DirectoryCard.present(savedStanding(this.directoryRows(config), config.entityId), config, WidgetAppearance.isSystemDark(this.context()), this.editingF1Snapshot || this.snapshot);
      view.fontScale = this.fontScale;
      return view;
    }
    if (this.usesMeetingCard(config)) {
      const view = RegionalWidget.present(this.widgetData(config), config, WidgetAppearance.isSystemDark(this.context()), this.clockNow);
      view.fontScale = this.fontScale;
      return view;
    }
    const view = config.series === 'F2' || config.series === 'F3' ?
      config.kind === 'sessions' || config.kind === 'race' ?
        JuniorWidgetPresenter.present(config, WidgetAppearance.isSystemDark(this.context()), Date.now(), this.displayPreferences()) :
        JuniorScorePresenter.present(this.juniorSnapshotFor(config), config, WidgetAppearance.isSystemDark(this.context())) :
      WidgetPresenter.present((config.formId === 'preview' || !config.formId) && this.editingF1Snapshot ? this.editingF1Snapshot : this.snapshot, config, WidgetAppearance.isSystemDark(this.context()), Date.now(), this.displayPreferences());
    view.fontScale = this.fontScale;
    return view;
  }

  private widgetView(): WidgetViewData {
    if (this.weekendPreview) { return this.weekendPreview; }
    if (this.widgetKind === 'fusion') { return WidgetPresenter.empty(this.widgetConfig('preview')); }
    const config = this.widgetConfig('preview');
    const view = this.presentWidget(config);
    if (config.kind === 'driver') {
      DirectoryCard.style(view, config, savedStanding(this.directoryRows(config), config.entityId));
    }
    if (config.kind === 'team') {
      const roster = this.favoriteRosters.find((r: FavoriteRoster): boolean => r.year === config.season && r.series === (config.series || 'F1'));
      DirectoryCard.applyStanding(view, roster?.rows.find((r: WidgetCompetitor): boolean => r.kind !== 'drivers' &&
        (r.id === config.entityId || !!r.aliases?.includes(config.entityId))));
    }
    return view;
  }

  private publishWant(requested?: WidgetConfig, dimension: number = this.widgetDimension): Want {
    const config = requested || this.widgetConfig('');
    const name = config.kind === 'fusion' ? 'FusionWidget' : config.kind === 'driver' ? 'DriverWidget' : config.kind === 'team' ? 'TeamWidget' :
      config.kind === 'sessions' ? 'SessionsWidget' : 'RaceWidget';
    return {
      bundleName: 'com.harf1.pitwall', abilityName: 'F1FormAbility',
      parameters: {
        'ohos.extra.param.key.form_dimension': config.kind === 'sessions' ? 2 : dimension,
        'ohos.extra.param.key.form_name': name,
        'ohos.extra.param.key.module_name': 'entry',
        kind: config.kind, entityId: config.entityId, season: config.season, theme: config.theme, series: config.series || 'F1'
      }
    };
  }

  private juniorSnapshotFor(config: WidgetConfig): JuniorStandingsSnapshot | undefined {
    const series = config.series === 'F2' ? 'F2' : 'F3';
    return config.season === 2025 ? JuniorStandingsSeed.get(series, 2025) :
      this.juniorWidgetSnapshots.find((snapshot: JuniorStandingsSnapshot): boolean => snapshot.series === series && snapshot.season === config.season);
  }

  private juniorWidgetRows(): JuniorStanding[] {
    const snapshot = this.juniorSnapshotFor(this.widgetConfig('preview'));
    return (this.widgetKind === 'driver' ? snapshot?.drivers : snapshot?.teams) || [];
  }

  private regionalSeries(series: string | undefined): boolean { return series === 'WEC' || series === 'FE' || series === 'IndyCar'; }

  private usesMeetingCard(config: WidgetConfig): boolean {
    return this.regionalSeries(config.series) || ((config.series === 'F2' || config.series === 'F3') &&
      (config.kind === 'sessions' || config.kind === 'race') && !SeasonWindow.bundledJunior(config.series, config.season));
  }

  private widgetData(config: WidgetConfig): WidgetSeasonData | undefined {
    return this.widgetSeasonData.find((d: WidgetSeasonData): boolean => d.series === config.series && d.year === config.season);
  }

  private regionalRows(config: WidgetConfig): WidgetCompetitor[] {
    const shared = this.favoriteRosters.find((r: FavoriteRoster): boolean => r.series === config.series && r.year === config.season)
      ?.rows.filter((r: WidgetCompetitor): boolean => (r.kind === 'drivers') === (config.kind === 'driver'));
    const stored = this.widgetData(config)?.competitors.filter((row: WidgetCompetitor): boolean =>
      (row.kind === 'drivers') === (config.kind === 'driver')) || [];
    const rows = shared?.length ? shared.concat(stored.filter((r: WidgetCompetitor): boolean =>
      !shared.some((other: WidgetCompetitor): boolean => other.id === r.id))) : stored;
    if (config.series === 'FE' && config.kind === 'team') {
      return rows.filter((r: WidgetCompetitor): boolean => r.kind === this.feWidgetTable);
    }
    return config.series === 'WEC' ? rows.filter((r: WidgetCompetitor): boolean => !/LM\s*GT3/i.test(r.group)) : rows;
  }

  private async loadWidgetSeason(config: WidgetConfig, refresh: boolean = false): Promise<WidgetSeasonData | undefined> {
    const series = config.series;
    if (!series || !this.usesMeetingCard(config)) { return undefined; }
    const cached = this.widgetData(config);
    if (!refresh && cached) { return cached; }
    const key = series + ':' + config.season;
    const pending = this.readingWidgetSeasons.get(key);
    if (pending) { return pending; }
    const read = RegionalWidget.read(this.context(), series, config.season, PrivacyAccess.networkAllowed()).catch((): WidgetSeasonData => {
      if (this.pageAlive && this.widgetSeries === series) { this.feedback = '未能读取该赛季卡片数据'; }
      return cached || { series: series, year: config.season, label: RegionalWidget.label(series, config.season), events: [], competitors: [] };
    });
    this.readingWidgetSeasons.set(key, read);
    try {
      const data = await read;
      if (!this.pageAlive) { return undefined; }
      this.widgetSeasonData = this.widgetSeasonData.filter((row: WidgetSeasonData): boolean =>
        row.series !== series || row.year !== config.season).concat([data]);
      this.onWidgetSelectionChanged();
      return data;
    } finally { this.readingWidgetSeasons.delete(key); }
  }

  private async chooseDefaultWidgetYear(): Promise<void> {
    const revision = ++this.widgetYearRevision;
    this.weekendPreview = undefined;
    const config = this.widgetConfig('preview');
    if (!WidgetUpdater.followsWeekend(config)) { return; }
    try {
      const live = await WidgetUpdater.weekend(this.context(), config, this.clockNow,
        WidgetAppearance.isSystemDark(this.context()), this.displayPreferences());
      if (!this.pageAlive || revision !== this.widgetYearRevision) { return; }
      live.view.fontScale = this.fontScale;
      this.weekendPreview = live.view;
    } catch { /* The editor can still show the locally available schedule. */ }
  }

  private async loadEditingSnapshot(): Promise<void> {
    this.editingF1Snapshot = undefined;
    const id = this.editingFormId;
    const year = this.editingSeason;
    if (!id || this.widgetSeries !== 'F1' || year === this.snapshot.season ||
      this.widgetKind === 'race' || this.widgetKind === 'sessions') { return; }
    try {
      const cached = await F1Store.getInstance().readSnapshot(year);
      if (this.pageAlive && this.editingFormId === id && this.widgetSeries === 'F1' && this.editingSeason === year) {
        this.editingF1Snapshot = cached;
      }
    } catch { /* Keep the stored selection available when the annual cache is missing. */ }
  }

  private async loadCardArchives(): Promise<void> {
    const revision = ++this.cardListRevision;
    const titles: Record<string, string> = {};
    for (const card of this.cards) {
      try {
        if (WidgetUpdater.followsWeekend(card)) {
          const live = await WidgetUpdater.weekend(this.context(), card, this.clockNow,
            WidgetAppearance.isSystemDark(this.context()), this.displayPreferences());
          titles[card.formId] = live.view.title;
        } else { await this.loadWidgetSeason(card); }
      } catch { /* Keep the other cards available if an annual cache fails. */ }
      if (!this.pageAlive || revision !== this.cardListRevision) { return; }
    }
    this.liveCardTitles = titles;
  }

  private listedCardTitle(card: WidgetConfig): string {
    return WidgetUpdater.followsWeekend(card) ? (this.liveCardTitles[card.formId] || '正在读取赛程…') :
      this.presentWidget(card).title;
  }

  private widgetSeriesChanged(): void {
    if (this.widgetKind === 'fusion') { return; }
    const config = this.widgetConfig('preview');
    if (config.kind === 'driver') {
      this.loadDirectory(config).then((): void => { this.refreshFollowedRoster(config.series || 'F1'); }).catch((): void => {});
    } else {
      this.loadWidgetSeason(config);
      if (config.kind === 'team') { this.loadDirectory(config).catch((): void => {}); }
    }
    this.onWidgetSelectionChanged();
    if (!this.browsingTemplates) { this.refreshJuniorWidget(); }
  }

  private widgetYearChanged(): void {
    this.widgetSeriesChanged();
    this.reloadJuniorWidgets();
  }

  private selectWidgetSeries(series: ArchiveSeries): void {
    if (this.widgetSeries === series) { return; }
    this.widgetJuniorSeason = (series === 'FE' && (this.widgetKind === 'driver' || this.widgetKind === 'team') ?
      this.roster(series, this.widgetKind === 'driver')?.year : undefined) || SeasonWindow.currentSeason(this.clockNow);
    if (this.editingFormId) { this.editingSeason = series === 'F1' ? this.snapshot.season : this.widgetJuniorSeason; }
    this.widgetSeries = series;
    this.widgetEntity = '';
    this.loadEditingSnapshot();
    this.widgetSeriesChanged();
    this.chooseDefaultWidgetYear();
  }

  private onWidgetSelectionChanged(): void {
    if (this.widgetKind === 'fusion') { return; }
    if (this.widgetKind === 'sessions' || this.widgetKind === 'race') { return; }
    if (this.widgetKind === 'driver') {
      const rows = this.widgetDrivers(this.widgetConfig('preview'));
      if (!rows.length) { if (!this.editingFormId) { this.widgetEntity = ''; } return; }
      const choice = savedStanding(rows, this.widgetEntity) || (!this.editingFormId ? rows[0] : undefined);
      if (choice) { this.widgetEntity = choice.id; }
      return;
    }
    if (this.widgetSeries === 'F1') {
      const season = this.editingF1Snapshot || this.snapshot;
      if (this.editingFormId && this.editingSeason !== season.season) { return; }
      const rows = season.teams;
      if ((!this.editingFormId || !this.widgetEntity) && !rows.some((row): boolean => row.id === this.widgetEntity)) {
        const favorite = this.favoriteTeam;
        this.widgetEntity = rows.find((row): boolean => row.id === favorite)?.id || rows[0]?.id || '';
      }
      return;
    }
    if (this.regionalSeries(this.widgetSeries)) {
      const config = this.widgetConfig('preview');
      const rows = this.regionalRows(config);
      if ((!this.editingFormId || !this.widgetEntity) && this.widgetData(config) && !rows.some((row: WidgetCompetitor): boolean => row.id === this.widgetEntity)) {
        this.widgetEntity = rows[0]?.id || '';
      }
      return;
    }
    const rows = this.juniorWidgetRows();
    if ((!this.editingFormId || !this.widgetEntity) && !rows.some((row: JuniorStanding): boolean => row.id === this.widgetEntity)) {
      this.widgetEntity = rows[0]?.id || '';
    }
  }

  private canPublishWidget(): boolean {
    if (this.widgetKind === 'fusion') { return true; }
    if (this.widgetKind === 'sessions' || this.widgetKind === 'race') { return true; }
    if (this.widgetKind === 'driver') { return !!savedStanding(this.widgetDrivers(this.widgetConfig('preview')), this.widgetEntity); }
    return this.widgetTeamChoices().some((team: TeamChoice): boolean => team.id === this.widgetEntity);
  }

  private async reloadJuniorWidgets(): Promise<void> {
    if (!this.pageAlive) { return; }
    const revision = ++this.juniorWidgetRevision;
    const initialization = this.initializationRevision; const context = this.context();
    const snapshots: JuniorStandingsSnapshot[] = [];
    let status = '';
    const season = this.editingFormId ? this.editingSeason : this.widgetJuniorSeason;
    const seriesList: JuniorSeries[] = ['F2', 'F3'];
    for (const series of seriesList) {
      try {
        const snapshot = await WidgetUpdater.juniorSnapshot(context, series, season);
        if (snapshot) { snapshots.push(snapshot); }
      } catch (error) {
        const previous = this.juniorWidgetSnapshots.find((item: JuniorStandingsSnapshot): boolean => item.series === series && item.season === season);
        if (previous) { snapshots.push(previous); }
        status = '积分卡缓存暂不可用，可同步重试';
      }
      if (!this.currentInitialization(initialization) || revision !== this.juniorWidgetRevision) { return; }
    }
    this.juniorWidgetSnapshots = snapshots; this.juniorWidgetStatus = status; this.onWidgetSelectionChanged();
  }

  private requestJuniorUpdate(series: JuniorSeries, season: number): void {
    if (!this.pageAlive || !this.ready) { return; }
    const revision = this.initializationRevision;
    this.onJuniorStandingsUpdated(series, season).catch((): void => {
      if (this.currentInitialization(revision)) { this.feedback = '积分已保存，卡片同步未完成，可重试'; }
    });
  }

  private async onJuniorStandingsUpdated(series: JuniorSeries, season: number): Promise<void> {
    if (!this.pageAlive || !this.ready) { return; }
    const revision = this.initializationRevision; const context = this.context();
    await this.reloadJuniorWidgets();
    if (!this.currentInitialization(revision)) { return; }
    this.favoriteRosters = this.favoriteRosters.filter((roster: FavoriteRoster): boolean => roster.series !== series || roster.year !== season);
    await this.loadFavoriteRoster(series);
    const report = await WidgetUpdater.updateJunior(context, series, season);
    if (!this.currentInitialization(revision)) { return; }
    this.juniorWidgetStatus = report.attempted > 0 ? `积分卡已更新 ${report.updated}/${report.attempted}` : '';
    if (report.failed > 0) {
      this.juniorWidgetStatus += ' · 未更新的卡片保留原内容，可重试或重新选择对象';
      this.feedback = this.juniorWidgetStatus;
    }
  }

  private async refreshJuniorWidget(): Promise<void> {
    if (!this.ready || (this.widgetKind !== 'driver' && this.widgetKind !== 'team') ||
      (this.widgetSeries !== 'F2' && this.widgetSeries !== 'F3') || !PrivacyAccess.networkAllowed()) { return; }
    const series: JuniorSeries = this.widgetSeries === 'F2' ? 'F2' : 'F3';
    const season = this.editingFormId ? this.editingSeason : this.widgetJuniorSeason;
    if (season !== SeasonWindow.currentSeason(this.clockNow) || JuniorStandings.isArchive(JuniorStandingsSeed.get(series, season))) { return; }
    const key = series + ':' + season;
    const now = Date.now();
    if (now - (this.juniorWidgetRequests.get(key) || 0) < 900000) { return; }
    this.juniorWidgetRequests.set(key, now);
    const revision = this.initializationRevision;
    try {
      const repository = new JuniorStandingsRepository(); await repository.initialize(this.context());
      await repository.refresh(series, season);
      if (!this.currentInitialization(revision)) { return; }
      await this.onJuniorStandingsUpdated(series, season);
    } catch (error) {
      this.juniorWidgetRequests.delete(key);
      if (this.currentInitialization(revision) && this.widgetSeries === series && !this.browsingTemplates) {
        this.juniorWidgetStatus = error instanceof DataRateLimitError ? error.publicMessage() : '暂时无法更新积分，已保留本地数据';
      }
    }
  }

  private async saveCard(formId: string): Promise<void> {
    if (!this.pageAlive || this.savingCard) { return; }
    const revision = this.initializationRevision; const context = this.context();
    const config = this.widgetConfig(formId); const expectedDemo = this.snapshot.isDemo;
    this.savingCard = true;
    let configured = false;
    try {
      try { await formProvider.getPublishedRunningFormInfoById(formId); }
      catch (error) {
        if ((error as BusinessError).code === 16501001) {
          this.cardNotice('桌面上已没有这张卡片，可在名单中清理失效卡片');
          return;
        }
        this.cardNotice('暂时无法确认桌面卡片，请稍后再保存');
        return;
      }
      await WidgetUpdater.saveAndUpdate(context, config, expectedDemo); configured = true;
      if (!this.currentInitialization(revision)) { return; }
      const cards = await F1Store.getInstance().listWidgetConfigs();
      if (!this.currentInitialization(revision)) { return; }
      this.cards = cards;
      if (this.editingFormId === formId) { this.closeCardEditor(); this.cardNotice('卡片配置已保存'); }
    } catch (error) {
      const failure = error as BusinessError;
      console.error(`HarF1 card save failed: id=${formId} kind=${config.kind} code=${failure.code} ${failure.message}`);
      if (this.currentInitialization(revision)) {
        const stored = await F1Store.getInstance().readWidgetConfig(formId).catch((): undefined => undefined);
        if (this.currentInitialization(revision)) {
          const persisted = stored && stored.entityId === config.entityId && stored.kind === config.kind && stored.season === config.season &&
            stored.theme === config.theme && (stored.series || 'F1') === (config.series || 'F1');
          this.feedback = configured ? '卡片配置已保存，列表读取未完成' : persisted ? '配置已保存，等待桌面刷新' :
            failure.message || '配置未保存，请重试';
        }
      }
    } finally { if (this.currentInitialization(revision)) { this.savingCard = false; } }
  }

  private widgetAddRequest(): WidgetAddRequest {
    const config = this.widgetConfig('');
    return { config: config, want: this.publishWant(config, this.widgetDimension), view: this.widgetView(),
      expectedDemo: this.snapshot.isDemo, context: this.context(), revision: this.initializationRevision };
  }

  private async onWidgetAdded(request: WidgetAddRequest, error: BusinessError | undefined, formId: string): Promise<void> {
    if (error?.code === 2097152 && this.currentInitialization(request.revision)) {
      try {
        formProvider.openFormManager(this.publishWant(request.config, request.want.parameters?.['ohos.extra.param.key.form_dimension'] as number));
        return;
      } catch { /* Show the failure on the editor if the host is unavailable. */ }
    }
    if ((error && error.code) || typeof formId !== 'string' || !formId || formId.length > 100) {
      if (this.currentInitialization(request.revision)) { this.feedback = error?.code === 2097152 ? '系统桌面暂时无法打开添加页。可长按 GridWalk 图标，在“服务卡片”中添加。' : '桌面未添加卡片' + (error?.code ? '（' + error.code + '）' : ''); }
      return;
    }
    const config: WidgetConfig = { formId: formId, kind: request.config.kind, entityId: request.config.entityId,
      season: request.config.season, theme: request.config.theme };
    if (request.config.series !== undefined) { config.series = request.config.series; }
    let configured = false;
    try {
      await WidgetUpdater.saveAndUpdate(request.context, config, request.expectedDemo); configured = true;
      if (!this.currentInitialization(request.revision)) { return; }
      const cards = await F1Store.getInstance().listWidgetConfigs();
      if (this.currentInitialization(request.revision)) { this.cards = cards; this.closeCardEditor(); this.cardNotice('卡片已添加到桌面'); }
    } catch (failure) {
      if (this.currentInitialization(request.revision)) { this.feedback = configured ? '卡片配置已保存，列表读取未完成' :
        '卡片已添加，配置同步未完成，请打开卡片配置'; }
    }
  }

  @Builder
  private AddWidgetMenu(request: WidgetAddRequest) {
    Menu() {
      AddFormMenuItem(request.want, 'widget-preview', {
        formBindingData: formBindingData.createFormBindingData(request.view),
        style: { options: { content: '添加到桌面' } },
        callback: (error: BusinessError, formId: string) => {
          this.onWidgetAdded(request, error, formId);
        }
      })
    }
  }

  @Builder
  private DemoNotice() {
    Text(this.snapshot.isDemo ? `F1 · ${this.snapshot.season} · 演示数据（虚构）` :
      !this.snapshot.fetchedAt ? `F1 · ${this.snapshot.season} · 待同步` :
        `F1 · ${this.snapshot.season} · 积分截至第 ${this.snapshot.standingsRound || 0} 站`)
      .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
      .padding({ top: 2, bottom: 2 })
  }

  @Builder
  private Loading() {
    Column({ space: 12 }) {
      LoadingProgress().width(24).height(24).color(palette(this.dark).secondary)
      Text(this.loadingMessage).fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
  }

  private async retryInitialize(): Promise<void> {
    if (!this.pageAlive || this.loading || this.ready) { return; }
    const revision = ++this.initializationRevision;
    this.loading = true; this.feedback = '';
    try { await this.initialize(revision); }
    catch (error) { if (this.currentInitialization(revision)) { this.feedback = '本地数据仍未读取成功，请稍后重试'; } }
    finally { if (this.currentInitialization(revision)) { this.loading = false; } }
  }

  @Builder
  private StorageRecovery() {
    Column({ space: 16 }) {
      Text('本地数据暂不可用').fontSize(22).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
      Text(this.feedback || '赛季与卡片数据尚未读取完成。').fontSize(14).fontFamily(Typography.regular).lineHeight('21fp')
        .fontColor(palette(this.dark).secondary).textAlign(TextAlign.Center)
      Button('重试加载').height(48).fontSize(15).fontFamily(Typography.regular).padding({ left: 24, right: 24 })
        .fontColor(this.dark ? '#141A23' : '#FFFFFF').backgroundColor(palette(this.dark, this.accentChoice).accent)
        .onClick(() => { this.retryInitialize(); })
    }.width('100%').height('100%').padding(32).justifyContent(FlexAlign.Center)
  }

  @Builder
  private FeedbackNotice(overview: boolean = false) {
    if (this.calendarRecordsStatus) {
      Text(this.calendarRecordsStatus).fontSize(13).fontFamily(Typography.regular).lineHeight('20fp').fontColor(palette(this.dark).secondary).width('100%')
    }
    if (this.settingsRecoveryMessage) {
      Column({ space: 10 }) {
        Text(this.settingsRecoveryMessage).fontSize(13).fontFamily(Typography.regular).lineHeight('20fp').fontColor(palette(this.dark).text).width('100%')
        Button('关闭提示').height(44).width('100%').fontSize(13).fontFamily(Typography.regular).backgroundColor(palette(this.dark).surface)
          .fontColor(palette(this.dark, this.accentChoice).accent).onClick(() => this.settingsRecoveryMessage = '')
      }.width('100%').padding(14).borderRadius(Corners.card).backgroundColor(palette(this.dark).elevated)
        .alignItems(HorizontalAlign.Start)
    }
    if (overview ? this.overviewFeedback() : this.feedback) {
      Text(overview ? this.overviewFeedback() : this.feedback).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        .width('100%').padding(14).borderRadius(Corners.card).backgroundColor(palette(this.dark).elevated)
    }
  }

  private sourcePickerIndex(): number {
    const choices = SeasonCatalog.f1Selections(false);
    if (this.sourceChangeIndex >= 0 && this.sourceChangeIndex < choices.length) { return this.sourceChangeIndex; }
    return choices.findIndex((choice: F1Selection): boolean => choice.season === this.snapshot.season &&
      (choice.mode === 'demo') === this.snapshot.isDemo);
  }

  private sourcePickerLabel(): string {
    const choice = SeasonCatalog.f1Selections(false)[this.sourcePickerIndex()];
    return choice ? `${choice.season} · ${choice.mode === 'demo' ? '演示（虚构）' : '真实赛季'}${this.sourceChangeIndex >= 0 ? ' · 切换中' : ''}` : '选择赛季';
  }

  @Builder
  private NetworkNotice() {
    if (this.networkState === 'offline' || this.networkRestored) {
      Flex({ direction: this.fontScale >= 1.3 ? FlexDirection.Column : FlexDirection.Row, alignItems: ItemAlign.Center }) {
        Text(this.networkState === 'offline' ? '网络未连接，可继续浏览当前数据。' : '网络已连接，可重试同步。')
          .fontSize(13).fontFamily(Typography.regular).lineHeight('20fp').fontColor(palette(this.dark).secondary)
          .layoutWeight(this.fontScale >= 1.3 ? 0 : 1).width(this.fontScale >= 1.3 ? '100%' : undefined)
        if (!this.snapshot.isDemo) {
          Button('重试').height(44).fontSize(13).fontFamily(Typography.regular).width(this.fontScale >= 1.3 ? '100%' : 72)
            .margin({ left: this.fontScale >= 1.3 ? 0 : 12, top: this.fontScale >= 1.3 ? 8 : 0 })
            .fontColor(palette(this.dark, this.accentChoice).accent).backgroundColor(palette(this.dark).elevated)
            .enabled(this.ready && !this.busy).onClick(() => {
              if (this.activeTab === 0) { this.refreshHome(); } else { this.refreshData(); }
            })
        }
      }.width('100%').padding(14).attributeModifier(cardMaterial(this.dark))
    }
  }

  @Builder
  private DataSourcePicker() {
    Column({ space: 12 }) {
      Text('赛季数据与积分').fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
      SeriesRail({ selected: this.settingsSeries, dark: this.dark, onSelect: (series: ArchiveSeries) => {
        this.settingsSeries = series;
        this.settingsYear = RegionalWidget.label(series, SeasonWindow.currentSeason(this.clockNow));
      } })
      if (this.settingsSeries === 'F1') {
      SeasonSelector({ seasons: SeasonCatalog.years('F1').map((y: number): string => y.toString()),
        season: this.snapshot.season.toString(), dark: this.dark, busy: !this.ready || this.busy, label: '选择赛季',
        onChoose: (year: string) => { this.chooseSource('remote', Number(year)); } })
      this.NetworkNotice()
      Text(this.snapshot.isDemo ? '演示赛历与积分均为虚构' :
        !this.snapshot.fetchedAt ? `${this.snapshot.season} 赛季 · 待同步` :
          `${this.snapshot.season} · 积分截至第 ${this.snapshot.standingsRound || 0} 站`)
        .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
      Text('切换赛季优先读取已保存的数据；刷新可联网获取。').fontSize(12).fontFamily(Typography.regular).lineHeight('18fp')
        .fontColor(palette(this.dark).secondary).width('100%')
      Text(this.busy ? '正在获取赛历与同轮积分榜…' : this.syncStatus)
        .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).lineHeight('17fp').width('100%').maxLines(3)
      } else {
        SeasonSelector({ seasons: seasonLabels(this.settingsSeries, this.clockNow), season: this.settingsYear, dark: this.dark,
          label: '选择赛季', onChoose: (label: string) => { this.settingsYear = label; } })
        Button('查看赛季积分').height(44).onClick(() => {
          this.selectCalendar(this.settingsSeries);
          this.openedWidgetSeason = this.settingsYear;
          this.juniorSeason = Number(this.settingsYear.slice(-4));
          this.seasonTab = 1; this.activeTab = 1; this.tabsController.changeIndex(1);
        })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
      .attributeModifier(cardMaterial(this.dark))
  }

  private calendarNotice(message: string): void {
    this.feedback = message;
    try { this.getUIContext().getPromptAction().showToast({ message, duration: 3000 }); }
    catch (error) { /* The persistent page notice remains available. */ }
  }

  private wasCalendarAdded(race: RaceWeekend, session: RaceSession | undefined): boolean {
    return this.calendarStatus(race, session) === 'exact';
  }

  private reminderWeekendId(race: RaceWeekend): string {
    return race.circuitId && race.circuitId.length > 0 ? race.circuitId : race.id;
  }

  private calendarStatus(race: RaceWeekend, session: RaceSession | undefined): ReminderRecordStatus {
    const stable = CalendarReminder.recordStatus('F1', race.season, this.reminderWeekendId(race), session, this.calendarKeys);
    if (stable !== 'none' || !race.circuitId || race.circuitId === race.id) { return stable; }
    return CalendarReminder.recordStatus('F1', race.season, race.id, session, this.calendarKeys);
  }

  private async addCalendar(race: RaceWeekend, session: RaceSession): Promise<void> {
    await this.addReminder({ series: 'F1', season: race.season, weekendId: this.reminderWeekendId(race), name: this.raceName(race),
      circuit: race.circuit, demo: this.snapshot.isDemo,
      provenance: `${this.snapshot.source} · 获取 ${this.snapshot.fetchedAt}` }, session);
  }

  private async addJuniorCalendar(calendar: JuniorSeason, round: JuniorRound, session: JuniorSession): Promise<void> {
    await this.addReminder({ series: calendar.series, season: calendar.season, weekendId: round.id, name: round.name,
      circuit: round.circuit, demo: false,
      provenance: `${calendar.series} 官方赛程 · 核验 ${calendar.verifiedAt} · ${round.sourceUrl}` }, session);
  }

  private async addReminder(source: ReminderSource, session: SessionTime): Promise<void> {
    if (this.calendarBusy || !this.pageAlive || !this.ready) { return; }
    const revision = this.initializationRevision; const context = this.context();
    const requestSource = JSON.parse(JSON.stringify(source)) as ReminderSource;
    const requestSession = JSON.parse(JSON.stringify(session)) as SessionTime;
    const leadMinutes = CalendarReminder.normalizeLead(this.reminderLeadMinutes);
    this.calendarBusy = true;
    try {
      CalendarReminder.draftFor(requestSource, requestSession, Date.now(), leadMinutes);
      const key = CalendarReminder.keyFor(requestSource.series, requestSource.season, requestSource.weekendId, requestSession);
      const status = CalendarReminder.recordStatus(requestSource.series, requestSource.season, requestSource.weekendId, requestSession, this.calendarKeys);
      if (status !== 'none') {
        let confirmed = false;
        try {
          const answer = await this.getUIContext().getPromptAction().showDialog({
            title: status === 'changed' ? '场次时间已调整' : '检查重复日程',
            message: (status === 'changed' ? '曾为此场次保存过不同时间的提醒。日程不会自动跟随 App 改期，请先在系统日历核对并修改原日程；继续操作会新建另一条。' :
              '曾为此场次保存过日历提醒。若日程仍在，重复添加会产生多条记录。') +
              '\n“仅清除标记”只移除此场次的本机历史，不会删除或调整系统日历事件。',
            buttons: [{ text: '取消', color: palette(this.dark).secondary },
              { text: status === 'changed' ? '继续新建' : '仍然添加', color: palette(this.dark, this.accentChoice).accent },
              { text: '仅清除标记', color: palette(this.dark).secondary }]
          });
          if (!this.currentInitialization(revision)) { return; }
          if (answer.index === 2) {
            let cleared = false;
            try {
              await this.settings.modify(context, 'calendarKeys', (previous: AppSettingValue): AppSettingValue => JSON.stringify(
                CalendarReminder.withoutSession(requestSource.series, requestSource.season, requestSource.weekendId, requestSession.id,
                  CalendarReminder.savedKeys(typeof previous === 'string' ? previous : '[]'))), '[]');
              cleared = true;
              this.notifyCalendarRecords();
              if (this.currentInitialization(revision)) {
                await this.reloadCalendarRecords();
                if (this.currentInitialization(revision)) { this.calendarNotice('本机标记已清除，系统日历事件未修改'); }
              }
            } catch (error) { if (this.currentInitialization(revision)) { this.calendarNotice(cleared ? '本机标记已清除，列表读取未完成' : '本机标记未能清除，请稍后重试'); } }
            return;
          }
          confirmed = answer.index === 1;
        } catch (error) { /* Dismissal never opens another editor. */ }
        if (!confirmed) { return; }
      }
      // Confirmation may have stayed open past the scheduled start.
      const draft = CalendarReminder.draftFor(requestSource, requestSession, Date.now(), leadMinutes);
      if (!this.currentInitialization(revision)) { return; }
      if (requestSource.series === 'F1') {
        const current = this.snapshot.races.find((race: RaceWeekend): boolean => race.id === requestSource.weekendId && race.season === requestSource.season)
          ?.sessions.find((item: RaceSession): boolean => item.id === requestSession.id);
        if (this.snapshot.isDemo || !current || current.cancelled || CalendarReminder.keyFor('F1', requestSource.season, requestSource.weekendId, current) !== key) {
          this.calendarNotice('场次资料已变化，请重新选择提醒时间'); return;
        }
      }
      if (!canIUse('SystemCapability.Applications.CalendarData')) { throw new Error('当前设备不支持系统日历'); }
      const event: calendarManager.Event = { type: calendarManager.EventType.NORMAL, title: draft.title,
        startTime: draft.startTime, endTime: draft.endTime, reminderTime: draft.reminderTime, description: draft.description };
      const id = await calendarManager.getCalendarManager(context).editEvent(event);
      if (id < 0) { if (this.currentInitialization(revision)) { this.calendarNotice('已取消添加日历'); } return; }
      if (!Number.isInteger(id) || id <= 0) { throw new Error('日历未确认保存'); }
      if (this.currentInitialization(revision)) { this.calendarKeys = CalendarReminder.savedKeys(JSON.stringify(this.calendarKeys.concat([key]))); }
      try {
        await this.settings.modify(context, 'calendarKeys', (previous: AppSettingValue): AppSettingValue =>
          JSON.stringify(CalendarReminder.savedKeys(JSON.stringify(CalendarReminder.savedKeys(typeof previous === 'string' ? previous : '[]').concat([key])))), '[]');
        this.notifyCalendarRecords();
        if (this.currentInitialization(revision)) {
          try { await this.reloadCalendarRecords(); } catch (error) { /* Keep the current page's in-memory duplicate guard. */ }
          if (this.currentInitialization(revision)) { this.calendarNotice('日历已保存，提醒以系统日历设置为准'); }
        }
      } catch (error) { if (this.currentInitialization(revision)) { this.calendarNotice('日历已保存，但 App 记录未保存，再次添加前请检查日历'); } }
    } catch (error) {
      if (this.currentInitialization(revision)) { this.calendarNotice('未能添加日历提醒，请检查场次时间或设备支持情况'); }
    } finally { if (this.currentInitialization(revision)) { this.calendarBusy = false; } }
  }

  private notifyCalendarRecords(): void {
    try { AppStorage.setOrCreate('calendarRecordsRevision', (AppStorage.get<number>('calendarRecordsRevision') || 0) + 1); }
    catch (error) { console.warn('HarF1: calendar record notification unavailable; records remain saved.'); }
  }
  private onCalendarRecordsChanged(): void {
    this.reloadCalendarRecords().catch((): void => { /* Existing history stays visible if a local read fails. */ });
  }
  private async reloadCalendarRecords(): Promise<void> {
    if (!this.pageAlive || !this.ready) { return; }
    const revision = this.initializationRevision; const readRevision = ++this.calendarReadRevision;
    try {
      const settings = await this.settings.open(this.context());
      const raw = await settings.get('calendarKeys', '[]') as string;
      if (this.currentInitialization(revision) && this.calendarReadRevision === readRevision) {
        this.calendarKeys = CalendarReminder.savedKeys(raw); this.calendarRecordsStatus = '';
      }
    } catch (error) {
      if (this.currentInitialization(revision) && this.calendarReadRevision === readRevision) {
        this.calendarRecordsStatus = '本机提醒列表读取未完成，再次添加前请核对系统日历';
      }
      throw error as Error;
    }
  }

  private async shareWeekend(race: RaceWeekend): Promise<void> {
    if (!race) { return; }
    await this.shareRace(race);
  }

  private shareWeekendSource(source: WeekendCalendarSource): void {
    this.openShare(WeekendShare.text(source, this.timeZone), source);
  }

  private async shareRace(race: RaceWeekend): Promise<void> {
    const source: WeekendCalendarSource = { series: 'F1', season: race.season, round: race.round, weekendId: race.id,
      circuitId: race.circuitId || '',
      name: this.raceName(race), circuit: this.circuitName(race), dates: '', demo: this.snapshot.isDemo,
      historical: false, provenance: this.snapshot.source, sessions: race.sessions, notes: [] };
    await this.openShare(WeekendShare.text(source, this.timeZone), source);
  }

  private async shareJuniorWeekend(calendar: JuniorSeason, round: JuniorRound): Promise<void> {
    const source: WeekendCalendarSource = { series: calendar.series, season: calendar.season, round: round.round, weekendId: round.id,
      name: round.name, circuit: round.circuit, dates: `${round.startDate}–${round.endDate}`, demo: false,
      startDate: round.startDate, endDate: round.endDate,
      historical: calendar.timingKind === 'fia-timetable-archive', provenance: `${round.sourceUrl} · 核验 ${calendar.verifiedAt}`,
      sessions: round.sessions, notes: round.sessions.filter((session: JuniorSession): boolean => !!session.note)
        .map((session: JuniorSession): string => `${session.label}：${session.note}`) };
    await this.openShare(WeekendShare.text(source, this.timeZone), source);
  }

  private async openShare(content: string, calendar?: WeekendCalendarSource): Promise<void> {
    if (this.sharing || !this.pageAlive) { return; }
    const pinnedCalendar = calendar ? JSON.parse(JSON.stringify(calendar)) as WeekendCalendarSource : undefined;
    const leadMinutes = CalendarReminder.normalizeLead(this.reminderLeadMinutes);
    const revision = this.initializationRevision; const shareRevision = ++this.shareRevision;
    const context = this.context();
    this.sharing = true;
    let preparingCalendar = false;
    let panelOpened = false;
    try {
      let data = new systemShare.SharedData({ utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT, content: content });
      if (pinnedCalendar && !pinnedCalendar.demo && !pinnedCalendar.historical) {
        const answer = await this.getUIContext().getPromptAction().showDialog({ title: '分享比赛周末',
          message: !pinnedCalendar.sessions.length && pinnedCalendar.startDate ? '分享赛程文字，或按赛场日期导出全天日历。' : `分享场次文字，或导出未来场次和提前 ${leadMinutes} 分钟提醒。日历文件需要在接收应用确认导入。`,
          buttons: [{ text: '取消', color: palette(this.dark).secondary },
            { text: '分享文字', color: palette(this.dark, this.accentChoice).accent }, { text: '日历文件', color: palette(this.dark, this.accentChoice).accent }] });
        if (!this.currentInitialization(revision) || this.shareRevision !== shareRevision || (answer.index !== 1 && answer.index !== 2)) { return; }
        if (answer.index === 2) {
          preparingCalendar = true;
          if (pinnedCalendar.series === 'F1') {
            const current = this.snapshot.races.find((race: RaceWeekend): boolean => race.id === pinnedCalendar.weekendId && race.season === pinnedCalendar.season);
            if (this.snapshot.isDemo || !current || WeekendCalendar.fingerprint(current.sessions) !== WeekendCalendar.fingerprint(pinnedCalendar.sessions)) {
              this.feedback = '赛程已变化，请重新打开该周末后导出'; return;
            }
          }
          const result = WeekendCalendar.build(pinnedCalendar, Date.now(), leadMinutes);
          const uri = CalendarExportFile.write(context, result.content);
          data = new systemShare.SharedData({ utd: uniformTypeDescriptor.UniformDataType.ICS, uri: uri,
            title: `${pinnedCalendar.series} ${pinnedCalendar.season} ${pinnedCalendar.name} · ${result.events} 场.ics` });
        }
      }
      await this.sharePanel.show(data, context, (): void => {
        if (this.currentInitialization(revision) && this.shareRevision === shareRevision) { this.sharing = false; }
      });
      panelOpened = true;
    } catch (error) {
      if (!this.currentInitialization(revision) || this.shareRevision !== shareRevision) { return; }
      // Closing the system panel is not a failed send. Never claim that content was delivered.
      const message = (error as Error).message;
      this.feedback = preparingCalendar ? message === '没有可导出的未来场次' ? message : '日历文件未能导出，请检查场次时间或稍后重试' :
        '分享面板暂不可用，请稍后重试';
    } finally { if (!panelOpened && this.currentInitialization(revision) && this.shareRevision === shareRevision) { this.sharing = false; } }
  }

  @Builder
  private ComparisonPanel() {
    SheetEntrance() { this.ComparisonPanelContent() }
  }

  @Builder
  private ComparisonPanelContent() {
    Column({ space: 8 }) {
      SeriesRail({ selected: this.comparisonSeries, dark: this.dark, onSelect: (series: ArchiveSeries) => this.chooseComparisonSeries(series) })
        if (this.comparisonGroups().length > 1) {
          Select(this.comparisonGroups().map((group: string): SelectOption => ({ value: group || '总榜' })))
            .fontColor(palette(this.dark).text).backgroundColor(palette(this.dark).surface)
            .value(this.comparisonGroup || this.comparisonGroups()[0] || '总榜').onSelect((i: number) => { this.comparisonGroup = this.comparisonGroups()[i]; })
        }
        DriverComparison({ drivers: this.comparisonDrivers(), series: this.comparisonSeries, season: SeasonWindow.currentSeason(this.clockNow),
          dark: this.dark, isDemo: this.comparisonSeries === 'F1' && this.snapshot.isDemo && !this.directoryRows(this.comparisonConfig()).length, nameStyle: this.nameStyle })
    }.width('100%').height('100%')
  }

  private comparisonConfig(): WidgetConfig {
    return { series: this.comparisonSeries, season: SeasonWindow.currentSeason(this.clockNow), kind: 'driver', formId: 'comparison', entityId: '', theme: 'system' };
  }

  private chooseComparisonSeries(series: ArchiveSeries): void {
    this.comparisonGroup = '';
    this.comparisonSeries = series;
    this.loadDirectory(this.comparisonConfig(), true).catch((): void => {});
    this.loadWidgetSeason(this.comparisonConfig());
  }

  private comparisonGroups(): string[] {
    return Array.from(new Set(this.directoryRows(this.comparisonConfig()).map((row: WidgetCompetitor): string => row.group)));
  }

  private comparisonDrivers(): DriverStanding[] {
    const group = this.comparisonGroup || this.comparisonGroups()[0] || '';
    const rows = this.directoryRows(this.comparisonConfig());
    if (!rows.length && this.comparisonSeries === 'F1') { return this.snapshot.drivers; }
    return rows.filter((r: WidgetCompetitor): boolean => r.group === group).map((r: WidgetCompetitor): DriverStanding => {
      const original = this.comparisonSeries === 'F1' ? this.snapshot.drivers.find((d: DriverStanding): boolean =>
        !!r.aliases?.includes(d.id) || d.name === r.name) : undefined;
      return { id: original?.id || r.id, name: r.name, code: original?.code || '', teamId: original?.teamId || '',
        teamName: r.team || '', points: r.points, position: r.position, color: original?.color || palette(this.dark).accent,
        wins: original?.wins || 0, provisional: r.provisional };
    });

  }

  @Builder
  private f1OverviewCover(focus: OverviewFocus) {
        RaceHero({ race: focus.selected!, dark: this.dark, placeTitle: focus.selected!.season !== this.snapshot.season ? focus.selected!.country : '',
          dates: focus.selected!.startAtUtc ? '' : (focus.selected!.date || ''), timeZone: this.timeZone, nameStyle: this.nameStyle,
          now: this.clockNow, focusLabel: calendarRoundStatus(focus.selected!.status || '', this.raceHasResults(focus.selected!),
            focus.selected!.date || '', focus.selected!.startAtUtc, this.clockNow),
          completed: this.raceHasResults(focus.selected!), demo: this.snapshot.isDemo,
          onOpen: () => { this.openDetails('race', focus.selected!.id); } })
    RoundSelector({ index: this.homeRaces().findIndex((race: RaceWeekend): boolean => race.id === focus.selected?.id),
      count: this.homeRaces().length, dark: this.dark, onMove: (index: number) => { this.browsedF1Id = this.homeRaces()[index].id; } })
    if (focus.recent && focus.recent.id !== focus.selected!.id) {
      OverviewRoundLink({ label: '最近完赛', title: this.raceName(focus.recent), results: true, dark: this.dark,
        onOpen: () => this.openDetails('race', focus.recent!.id) })
    }
    if (focus.current && focus.current.id !== focus.selected!.id) {
      OverviewRoundLink({ label: '当前周末', title: this.raceName(focus.current), results: false, dark: this.dark,
        onOpen: () => this.openDetails('race', focus.current!.id) })
    }
  }

  @Builder
  private f1OverviewPanel(focus: OverviewFocus) {
    ForEach(this.visibleWeekend(focus.selected), (weekend: RaceWeekend) => {
      WeekendPanel({ race: weekend, dark: this.dark, timeZone: this.timeZone, now: this.clockNow,
        onShare: () => { this.shareWeekend(weekend); }, sharing: this.sharing,
        calendarAllowed: !this.snapshot.isDemo, calendarBusy: this.calendarBusy,
        calendarSaved: this.wasCalendarAdded(weekend, RaceInsights.nextSession(weekend.sessions, this.clockNow)),
        calendarChanged: this.calendarStatus(weekend, RaceInsights.nextSession(weekend.sessions, this.clockNow)) === 'changed',
        onAddCalendar: (session: RaceSession) => { this.addCalendar(weekend, session); } })
    }, (weekend: RaceWeekend): string => weekend.id + ':' + JSON.stringify(weekend.sessions))
  }

  @Builder
  private OverviewRaces(focus: OverviewFocus) {
    if (focus.selected) {
      OverviewWeekendLayout({ wide: this.windowWidth >= 720 && this.fontScale < 1.3,
        hasWeekend: !!focus.selected.sessions.length, coverContent: (): void => this.f1OverviewCover(focus),
        panelContent: (): void => this.f1OverviewPanel(focus) })
    } else {
      Text(this.snapshot.races.length === 0 ? '刷新以获取 F1 赛历和积分' : '暂无后续赛程，可在赛季页查看已收录比赛')
        .fontSize(20).fontFamily(Typography.regular).fontColor(palette(this.dark).text).padding(24)
    }
  }

  @Builder
  private f1WeekendResults(race: RaceWeekend, inline: boolean = false) {
    WeekendResults({ series: 'F1', season: race.season.toString(), eventKey: race.id, roundNumber: race.round, inline: inline,
      raceDate: race.date || '', raceSessions: race.sessions, circuitId: race.circuitId || '',
      schedule: race.sessions.map((s: RaceSession): WeekendSlot => ({ key: s.id, label: s.label, startAtUtc: s.startAtUtc,
        cancelled: s.cancelled || race.status === 'cancelled' })),
      timeZone: this.timeZone, live: !this.snapshot.isDemo && race.status !== 'cancelled', dark: this.dark, offline: this.networkState === 'offline',
      favoriteId: this.favoriteDriver, nameStyle: this.nameStyle, now: this.clockNow })
  }

  @State private showFullHomeCalendar: boolean = false;

  private overviewRounds(nextId: string): RaceWeekend[] {
    if (this.showFullHomeCalendar || this.snapshot.races.length <= 3) { return this.snapshot.races; }
    const index = this.snapshot.races.findIndex((r: RaceWeekend): boolean => r.id === nextId);
    const start = index < 0 ? this.snapshot.races.length - 3 : Math.max(0, Math.min(index - 1, this.snapshot.races.length - 3));
    return this.snapshot.races.slice(start, start + 3);
  }

  @Builder
  private overviewCalendarTabs() {
    Row() {
      ForEach(['赛历', '分站成绩'], (label: string, i: number) => {
        Button() {
          Text(label).fontSize(16).fontFamily(Typography.strong).textAlign(TextAlign.Center)
            .fontColor((i === 1) === this.overviewResults ? palette(this.dark).text : palette(this.dark).secondary)
        }.type(ButtonType.Normal).width(this.fontScale >= 1.3 ? '50%' : 96)
          .height('auto').constraintSize({ minHeight: 44 }).padding({ top: 8, bottom: 8, left: 3, right: 3 })
          .backgroundColor(Color.Transparent).borderRadius(0).accessibilityText(label)
          .border({ width: { bottom: 2 }, color: (i === 1) === this.overviewResults ? palette(this.dark, this.accentChoice).accent : Color.Transparent })
          .accessibilitySelected((i === 1) === this.overviewResults)
          .onClick(() => { this.overviewResults = i === 1; })
      })
      if (this.fontScale < 1.3) { Blank() }
    }.width('100%')
  }

  @State private regionalCalendar: HomeCalendarItem[] = [];
  @State private homeCalendarRequest: string = '';

  private overviewSeriesRows(): HomeCalendarItem[] {
    const rows = this.regionalCalendar.filter((r: HomeCalendarItem): boolean => r.series === this.homeSeries);
    if (this.overviewResults) { return rows.filter((r: HomeCalendarItem): boolean => r.done).reverse().slice(0, 1); }
    if (this.showFullHomeCalendar || rows.length <= 3) { return rows; }
    const next = rows.findIndex((r: HomeCalendarItem): boolean => r.next);
    const start = next < 0 ? rows.length - 3 : Math.max(0, Math.min(next - 1, rows.length - 3));
    return rows.slice(start, start + 3);
  }

  @Builder
  private OverviewCalendar(focus: OverviewFocus) {
    this.overviewCalendarTabs()
    if (!this.overviewResults) {
      Column() {
        if (this.homeSeries === 'F1') {
          this.CalendarRows(focus.next?.id || '', true)
        } else {
          ForEach(this.overviewSeriesRows(), (r: HomeCalendarItem) => {
            CalendarRoundCard({ title: r.name, eventKey: r.track, circuit: r.venue, winner: r.winner, dark: this.dark,
              number: this.homeSeries === 'IndyCar' ? 0 : r.round, date: r.date, upcoming: r.next,
              startAtUtc: r.startAtUtc, timeZone: this.timeZone, status: calendarRoundStatus('', r.done, r.date.slice(-10), r.startAtUtc, this.clockNow),
              onOpen: () => { this.homeCalendarRequest = r.key; } })
          }, (r: HomeCalendarItem): string => JSON.stringify(r))
        }
        if ((this.homeSeries === 'F1' ? this.snapshot.races.length : this.regionalCalendar.length) > 3) {
          Button(this.showFullHomeCalendar ? '收起完整赛历' : '展开完整赛历').height(44).width('100%')
            .fontColor(palette(this.dark, this.accentChoice).accent).backgroundColor(Color.Transparent)
            .onClick(() => { this.showFullHomeCalendar = !this.showFullHomeCalendar; })
        }
      }.width('100%')
    } else if (this.homeSeries === 'F1' && focus.recent) {
      Text(this.raceName(focus.recent)).fontSize(16).fontFamily(Typography.strong).fontColor(palette(this.dark).text).width('100%')
      this.f1WeekendResults(focus.recent)
    } else if (this.homeSeries !== 'F1' && this.overviewSeriesRows().length > 0) {
      ForEach(this.overviewSeriesRows(), (r: HomeCalendarItem) => {
        Text(roundName(r.name, r.track)).fontSize(16).fontFamily(Typography.strong).fontColor(palette(this.dark).text).width('100%')
        this.homeRoundContent({ series: r.series, season: r.season, key: r.key, resultsOnly: true })
      }, (r: HomeCalendarItem): string => r.series + ':' + r.season + ':' + r.key + ':' + this.homeRefreshVersion)
    } else {
      Text('暂无已公布的分站成绩').fontSize(14).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
    }
  }

  private homeHeaderHeight: number = 130;

  @State private widgetsOriginY: number = 0;
  @State private settingsOriginY: number = 0;
  private barSafeTop(home: boolean): number {
    return Math.max(0, this.getUIContext().px2vp(this.contentTopPx) - (home ? this.homeOriginY : this.seasonOriginY));
  }

  private swipeProgress(event: GestureEvent): number {
    if (Math.abs(event.offsetY) > Math.abs(event.offsetX)) { return 0; }
    const limit = Math.min(104, this.windowWidth * 0.22);
    const distance = Math.abs(event.offsetX);
    return Math.sign(event.offsetX) * limit * distance / Math.max(1, limit + distance);
  }

  private swipeStep(event: GestureEvent): number {
    const distance = Math.abs(event.offsetX);
    if (distance <= Math.abs(event.offsetY) * 1.5) { return 0; }
    const flick = distance >= 24 && Math.sign(event.velocityX) === Math.sign(event.offsetX) &&
      Math.abs(event.velocityX) >= 600;
    return distance >= 46 || flick ? -Math.sign(event.offsetX) : 0;
  }

  private slideOpacity(offset: number): number {
    return 1 - Math.min(0.22, Math.abs(offset) / 260);
  }

  private gripOffset(width: number, margin: number): number {
    if (!this.smartGripEnabled || this.gripMode === 'off' || this.gripSide !== 'left') { return 0; }
    return -Math.max(0, this.windowWidth - width - 2 * margin);
  }

  private settleSlide(home: boolean, direction: number = 0): void {
    if (direction) {
      const arrival = direction * Math.min(72, this.windowWidth * 0.14);
      if (home) { this.homeSlide = arrival; } else { this.seasonSlide = arrival; }
    }
    this.getUIContext().animateTo({ duration: direction ? 260 : 185, curve: Curve.EaseOut }, () => {
      if (home) { this.homeSlide = 0; } else { this.seasonSlide = 0; }
    });
  }

  private seasonTabLabels(): string[] {
    if (this.calendarSeries === 'WEC') { return ['赛历', '车手', '制造商', '车队']; }
    if (this.calendarSeries === 'FE') { return ['赛历', '车手', '车队', '厂商']; }
    return ['赛历', '车手', this.calendarSeries === 'IndyCar' ? '引擎厂商' : '车队'];
  }

  private fitSeasonTab(): void {
    if (this.seasonTab >= this.seasonTabLabels().length) { this.seasonTab = 2; }
  }

  private switchSeasonTab(index: number): void {
    if (index < 0 || index >= this.seasonTabLabels().length || index === this.seasonTab) { return; }
    const direction = Math.sign(index - this.seasonTab);
    this.seasonTab = index;
    this.settleSlide(false, direction);
    this.seasonScroller.scrollEdge(Edge.Top);
  }

  private selectHomeSeries(series: ArchiveSeries): void {
    if (this.homeSeries === series) { return; }
    const direction = Math.sign(HOME_SERIES.indexOf(series) - HOME_SERIES.indexOf(this.homeSeries));
    this.browsedF1Id = ''; this.seriesWeekendReady = false;
    this.seriesWeekendOpen = false; this.homeSeries = series;
    this.settleSlide(true, direction);
    this.persistSetting('homeSeries', series).catch(() => { this.feedback = '关注赛事保存失败'; });
  }

  @Builder
  private topSeriesRail(home: boolean) {
    SeriesRail({ selected: home ? this.homeSeries : this.calendarSeries, dark: this.dark,
      onSelect: (series: ArchiveSeries) => {
        if (home) { this.selectHomeSeries(series); }
        else { this.selectCalendar(series); }
      } }).id(home ? 'overview-series-menu' : 'season-top-series-menu')
  }

  @Builder
  private tabHeader(index: number) {
    if (index === 0) {
      Row() {
        Stack() {
          Image($r('app.media.gridwalk_wordmark')).width('100%').height('100%').objectFit(ImageFit.Contain)
            .fillColor(this.dark ? '#A6100D0A' : '#ADFFFFFF').offset({ y: 1 }).accessibilityLevel('no')
          Image($r('app.media.gridwalk_wordmark')).width('100%').height('100%').objectFit(ImageFit.Contain)
            .fillColor(palette(this.dark).text).accessibilityText('GridWalk')
        }.width(172).height(55)
      }.width('100%').padding({ left: 8 })
    } else if (index === 1) {
      if (!this.smartGripEnabled) { this.topSeriesRail(false) }
    } else {
      Text(index === 2 ? '桌面卡片' : '我的').width('100%').height(50).padding({ left: 20 })
        .fontSize(22).fontFamily(Typography.strong).fontColor(palette(this.dark).text)
    }
  }

  @Builder
  private Overview() {
    Column() {
    Stack({ alignContent: this.gripSide === 'left' ? Alignment.BottomStart : Alignment.BottomEnd }) {
    Refresh({ refreshing: $$this.overviewRefreshing }) {
      Scroll(this.overviewScroller) {
        Column({ space: 14 }) {
          this.NetworkNotice()
          this.FeedbackNotice(true)
          if (this.homeSeries === 'F1') {
          this.OverviewRaces(this.raceFocus(true))
          SnapshotStatus({ caption: this.snapshot.isDemo || !this.snapshot.fetchedAt ? `F1 · ${this.snapshot.season}` :
            `F1 · ${this.snapshot.season} · 积分截至第 ${this.snapshot.standingsRound || 0} 站`,
            syncing: this.busy, dark: this.dark })
          if (!this.snapshot.isDemo && this.snapshot.races.length > 0) {
            SeasonProgress({ done: this.snapshot.standingsRound || 0, total: this.snapshot.races.length, dark: this.dark,
              caption: '积分已发布' })
          }
          } else {
            ForEach([this.homeSeries], (series: ArchiveSeries) => {
              SeriesHomeWeekend({ wide: this.windowWidth >= 720 && this.fontScale < 1.3, series: series, timeZone: this.timeZone, now: this.clockNow, dark: this.dark,
                refreshVersion: this.homeRefreshVersion, foreground: this.foregroundRevision, opened: $seriesWeekendOpen,
                calendarRequest: $homeCalendarRequest, onCalendar: (rows: HomeCalendarItem[]) => { if (this.homeSeries === series) { this.regionalCalendar = rows; } },
                roundContent: this.homeRoundContent, onShare: (source: WeekendCalendarSource) => this.shareWeekendSource(source),

                onReady: (ready: boolean) => { if (this.homeSeries === series) { this.seriesWeekendReady = ready; } } })
            }, (series: ArchiveSeries): string => series)
          }
          SectionHeading({ title: '我的关注', dark: this.dark })
          Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween,
            space: { cross: LengthMetrics.vp(12) } }) {
            if (this.supportedDriver || this.focusSeries(true) !== 'F1') {
              this.seriesFocus({ driver: true, row: this.focusStanding(true) })
            } else if (this.driver()) {
              StandingTile({ name: this.driver()!.code, subtitle: this.driverName(this.driver()!),
                rank: this.driver()!.position, points: this.driver()!.points, color: this.driver()!.color,
                artworkKey: f1DriverArtwork(this.snapshot.season, this.driver()!.id, this.driver()!.name),
                artworkFallback: this.driver()!.code, portrait: true,
                dark: this.dark, onOpen: () => this.openDetails('driver', this.driver()!.id) })
                .width(this.fontScale >= 1.3 && this.windowWidth < 720 ? '100%' : '48.2%')
            }
            if (this.focusSeries(false) !== 'F1') {
              this.seriesFocus({ driver: false, row: this.focusStanding(false) })
            } else if (this.team()) {
              StandingTile({ name: this.teamName(this.team()!), subtitle: '车队锦标赛',
                rank: this.team()!.position, points: this.team()!.points, color: this.team()!.color,
                artworkKey: teamArtwork('F1', this.snapshot.season, this.team()!.id) || teamArtwork('F1', this.snapshot.season, this.team()!.name),
                artworkFallback: this.team()!.name,
                dark: this.dark, onOpen: () => this.openDetails('team', this.team()!.id) })
                .width(this.fontScale >= 1.3 && this.windowWidth < 720 ? '100%' : '48.2%')
            }
          }.width('100%')
          if (this.homeSeries === 'F1' ? this.snapshot.races.length > 0 : this.seriesWeekendReady) {
            this.OverviewCalendar(this.raceFocus())
          }
          SectionHeading({ title: '围场工具', caption: '赛季数据 · 个性桌面', dark: this.dark })
          Button() {
            Row({ space: 12 }) {
              Column({ space: 6 }) {
                Text('车手对比').fontSize(17).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
                Text('选择系列和车手，比较积分与排名').fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Text('VS').fontSize(24).fontFamily(Typography.strong).fontWeight(FontWeight.Bold).fontColor(palette(this.dark, this.accentChoice).accent)
            }.width('100%')
          }.type(ButtonType.Normal).width('100%').padding(18).borderRadius(Corners.card)
            .backgroundColor(palette(this.dark).surface).enabled(this.homeSeries !== 'F1' || this.snapshot.drivers.length > 1)
            .onClick(() => { this.chooseComparisonSeries(this.homeSeries); this.showComparison = true; })
            .bindSheet($$this.showComparison, this.ComparisonPanel, detailSheet(this.dark, '车手对比'))
          Button('定制桌面卡片').width('100%').height(44).fontSize(13).fontFamily(Typography.regular)
            .fontColor(palette(this.dark).text).backgroundColor(palette(this.dark).elevated)
            .onClick(() => { this.activeTab = 2; this.tabsController.changeIndex(2); })
        }.width('100%').constraintSize({ maxWidth: this.windowWidth >= 720 ? 1040 : 720 }).padding({ left: 20, right: 20,
          top: this.barSafeTop(true) + this.homeHeaderHeight + 4, bottom: this.hasWeekendAction() ? 168 : 96 })
      }.height('100%').width('100%').scrollBar(BarState.Off)
        .onScrollStart(() => { this.gripScrolling = true; this.onGripLockChanged(); })
        .onScrollStop(() => { this.gripScrolling = false; this.onGripLockChanged(); })
        .onTouch((event: TouchEvent) => {
          const point = event.changedTouches[0];
          if (!point) { return; }
          if (event.type === TouchType.Down) {
            this.beganAtBottom = this.overviewScroller.isAtEnd();
            this.refreshFingerY = point.screenY; this.refreshFingerX = point.screenX;
          } else if (event.type === TouchType.Up && this.beganAtBottom && !this.overviewRefreshing &&
            this.refreshFingerY - point.screenY > 64 && Math.abs(this.refreshFingerX - point.screenX) < 40) {
            this.refreshHome();
          }
        })
    }.height('100%').width('100%')
      .translate({ x: this.homeSlide }).opacity(this.slideOpacity(this.homeSlide)).onRefreshing(() => { this.refreshHome(); })
      .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 14 }).onActionUpdate((e: GestureEvent) => { this.homeSlide = this.swipeProgress(e); })
        .onActionCancel(() => this.settleSlide(true)).onActionEnd((event: GestureEvent) => {
        const step = this.swipeStep(event);
        if (!step) { this.settleSlide(true); return; }
        const series = HOME_SERIES[HOME_SERIES.indexOf(this.homeSeries) + step];
        if (series) { this.selectHomeSeries(series); } else { this.settleSlide(true); }
      }))
    }.width('100%').layoutWeight(1).clip(true)
    }.width('100%').height('100%')
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .onAreaChange((_old: Area, area: Area) => { this.homeOriginY = Number(area.globalPosition.y) || 0; })
  }

  @LocalBuilder
  private homeRoundContent(target: HomeRoundTarget) {
    if (target.series === 'F2' || target.series === 'F3') {
      this.JuniorWeekends({ series: target.series, year: Number(target.season), event: target.key, resultsOnly: target.resultsOnly })
    } else {
      SeriesMeetingView({ now: this.clockNow, timeZone: this.timeZone, series: target.series, fixedSeason: target.season, detailEvent: target.key, resultsOnly: target.resultsOnly || false,
        calendarOnly: true, dark: this.dark, onShare: (source: WeekendCalendarSource) => this.shareWeekendSource(source),
        onSource: (url: string) => this.openRaceSource(url) })
    }
  }

  @Builder
  private JuniorWeekends($$: JuniorWeekendsProps) {
    JuniorCalendarView({ series: $$.series, season: $$.year, detailEvent: $$.event, resultsOnly: $$.resultsOnly || false,
      dark: this.dark, wide: !$$.event && this.wideSeasonCalendar(), timeZone: this.timeZone, now: this.clockNow, calendarBusy: this.calendarBusy,
      calendarKeys: this.calendarKeys, sharing: this.sharing,
      onReminder: (calendar: JuniorSeason, round: JuniorRound, session: JuniorSession) => {
        this.addJuniorCalendar(calendar, round, session);
      }, onShare: (calendar: JuniorSeason, round: JuniorRound) => { this.shareJuniorWeekend(calendar, round); },
      onShareEvent: (source: WeekendCalendarSource) => this.shareWeekendSource(source),
      onSource: (url: string) => this.openRaceSource(url) })
  }

  private seasonChoices(): string[] {
    if (this.calendarSeries === 'F1') { return SeasonWindow.years('F1', this.clockNow).map((year: number): string => year.toString()); }
    if (!this.regionalSeries(this.calendarSeries)) { return this.juniorYears().map((year: number): string => year.toString()); }
    return seasonLabels(this.calendarSeries, this.clockNow);
  }

  private selectedSeasonLabel(): string {
    if (this.calendarSeries === 'F1') { return this.calendarYear().toString(); }
    if (!this.regionalSeries(this.calendarSeries)) { return this.juniorCalendarYear().toString(); }
    const labels = this.seasonChoices();
    const year = SeasonWindow.currentSeason(this.clockNow).toString();
    return labels.includes(this.openedWidgetSeason) ? this.openedWidgetSeason :
      labels.find((label: string): boolean => label.endsWith(year)) || labels[0] || year;
  }

  private chooseSeasonLabel(label: string): void {
    if (this.calendarSeries === 'F1') { this.chooseCalendarYear(Number(label)); return; }
    if (this.regionalSeries(this.calendarSeries)) { this.openedWidgetStanding = ''; this.openedWidgetSeason = label; return; }
    this.juniorSeason = Number(label);
    this.persistSetting('juniorSeason', this.juniorSeason).catch(() => { this.feedback = '年份选择未保存，可再次选择重试'; });
  }

  @Builder
  private seasonHeader() {
    SeasonSelector({ seasons: this.seasonChoices(), season: this.selectedSeasonLabel(), dark: this.dark,
      label: '选择 ' + this.calendarSeries + ' 赛季', onChoose: (value: string) => this.chooseSeasonLabel(value) })
    if (this.seasonTab === 0) {
      SeasonTeams({ series: this.calendarSeries, season: this.selectedSeasonLabel(), dark: this.dark,
        onSource: (url: string) => this.openRaceSource(url) })
    }
    SeasonOpening({ series: this.calendarSeries, season: this.selectedSeasonLabel(), dark: this.dark,
      now: this.clockNow, onCalendar: this.seasonTab !== 0 ? () => this.switchSeasonTab(0) : undefined })
  }

  private seasonContentLimit(): number {
    return this.windowWidth >= 840 && this.windowHeight >= 640 && this.fontScale < 1.3 ? 1120 : 720;
  }

  @Builder
  private Season() {
    Column() {
      Scroll(this.seasonScroller) {
        Column({ space: 14 }) {
          SeasonTabs({ labels: this.seasonTabLabels(),
            selected: this.seasonTab, dark: this.dark,
            onSelect: (index: number) => { this.switchSeasonTab(index); } })
          this.seasonHeader()
          if (this.regionalSeries(this.calendarSeries)) {
            SeriesMeetingView({ now: this.clockNow, timeZone: this.timeZone, onShare: (source: WeekendCalendarSource) => this.shareWeekendSource(source), series: this.calendarSeries, fixedSeason: this.selectedSeasonLabel(), wide: this.wideSeasonCalendar(), initialStanding: this.openedWidgetStanding, dark: this.dark, calendarOnly: true,
              standingsOnly: this.seasonTab !== 0, driverStandings: this.seasonTab === 1, manufacturerTab: this.seasonTab === 3,
              wecTeamTab: this.calendarSeries === 'WEC' && this.seasonTab === 3,
              onSource: (url: string) => this.openRaceSource(url) })
            this.FeedbackNotice()
          } else {
          if (this.inUpcomingCalendar()) {
            this.FeedbackNotice()
            UpcomingF1Calendar({ wide: this.wideSeasonCalendar(), year: this.calendarYear(), active: this.ready && this.activeTab === 1 && this.appForeground,
              network: this.networkState, now: this.clockNow, dark: this.dark, timeZone: this.timeZone,
              onSelect: (year: number) => this.chooseCalendarYear(year), onSource: (url: string) => this.openRaceSource(url) })
          } else if (this.calendarSeries === 'F1' && this.calendarYear() > SeasonWindow.currentSeason(this.clockNow)) {
            Text('这个赛季还没有积分记录。').fontColor(palette(this.dark).secondary).width('100%')
          } else if (this.calendarSeries === 'F1' && (this.calendarYear() !== this.snapshot.season ||
            (this.seasonTab === 0 && this.calendarYear() < SeasonWindow.currentSeason(this.clockNow)))) {
            ChampionshipHistoryView({ now: this.clockNow, wide: this.wideSeasonCalendar(), calendarYear: this.calendarYear().toString(), standingsTab: this.seasonTab,
              dark: this.dark, offline: this.networkState === 'offline', timeZone: this.timeZone, nameStyle: this.nameStyle, onSource: (url: string) => this.openRaceSource(url) })
          } else if (this.calendarSeries === 'F1') {
          this.NetworkNotice()
          if (this.seasonTab === 0) {
            if (this.snapshot.races.length === 0 || this.snapshot.season !== this.calendarYear()) {
              ChampionshipHistoryView({ now: this.clockNow, wide: this.wideSeasonCalendar(), calendarYear: this.calendarYear().toString(), dark: this.dark, timeZone: this.timeZone,
                offline: this.networkState === 'offline', nameStyle: this.nameStyle, onSource: (url: string) => this.openRaceSource(url) })
            } else if (this.wideSeasonCalendar()) {
              this.WideSeasonCalendar()
            } else {
              this.CalendarRows(this.raceFocus().next?.id || '', false)
            }
          } else {
            StandingsBoard({ titleKey: this.snapshot.isDemo ? '' : 'f1|' + this.snapshot.season + (this.seasonTab === 1 ? '|drivers|' : '|teams|'),
              titleRound: this.snapshot.standingsRound || 0, identity: `F1-${this.snapshot.season}-${this.seasonTab}`, rows: this.standingRows(),
              dark: this.dark, noun: this.seasonTab === 1 ? '车手' : '车队',
              onOpen: (id: string) => this.openDetails(this.seasonTab === 1 ? 'driver' : 'team', id) })
          }
          SnapshotStatus({ caption: this.snapshot.fetchedAt ? `${this.snapshot.season} · 积分截至第 ${this.snapshot.standingsRound || 0} 站` : `${this.snapshot.season} 赛季`,
            syncing: this.busy, dark: this.dark })
          this.FeedbackNotice()
          } else {
            if (this.seasonTab === 0) {
              this.JuniorWeekends({ series: this.calendarSeries === 'F2' ? 'F2' : 'F3', year: this.juniorCalendarYear(), event: '' })
            } else {
              JuniorStandingsView({ onSource: (url: string) => this.openRaceSource(url), series: this.calendarSeries === 'F2' ? 'F2' : 'F3', season: this.juniorCalendarYear(),
                offline: this.networkState === 'offline',
                table: this.seasonTab, dark: this.dark, timeZone: this.timeZone, now: this.clockNow, fontScale: this.fontScale,
                onUpdated: (series: JuniorSeries, year: number) => {
                  this.requestJuniorUpdate(series, year);
                } })
            }
            this.FeedbackNotice()
            if (this.seasonTab !== 0 &&
              SeasonCatalog.get(this.calendarSeries === 'F2' ? 'F2' : 'F3', this.juniorCalendarYear())?.availability === 'empty') {
              Text('该赛季没有随包积分。')
                .fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
            }
            if (SeasonWindow.predecessorNote(this.calendarSeries === 'F2' ? 'F2' : 'F3').length > 0) {
              Text(SeasonWindow.predecessorNote(this.calendarSeries === 'F2' ? 'F2' : 'F3'))
                .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
            }
          }
          }
        }.width('100%').constraintSize({ maxWidth: this.seasonContentLimit() })
          .padding({ left: 20, right: 20, top: this.barSafeTop(false) + (this.smartGripEnabled ? 10 : 82),
            bottom: this.smartGripEnabled ? 12 : DOCK_HEIGHT + DOCK_BOTTOM_MARGIN + 12 })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).translate({ x: this.seasonSlide }).opacity(this.slideOpacity(this.seasonSlide))
        .onScrollStart(() => { this.gripScrolling = true; this.onGripLockChanged(); })
        .onScrollStop(() => { this.gripScrolling = false; this.onGripLockChanged(); })
        .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 14 }).onActionUpdate((e: GestureEvent) => { this.seasonSlide = this.swipeProgress(e); })
          .onActionCancel(() => this.settleSlide(false)).onActionEnd((e: GestureEvent) => {
          const step = this.swipeStep(e);
          if (step) {
            const next = this.seasonTab + step;
            if (next >= 0 && next < this.seasonTabLabels().length) { this.switchSeasonTab(next); return; }
          }
          this.settleSlide(false);
        }))
      if (this.smartGripEnabled) {
        SeasonSeriesRail({ selected: this.calendarSeries, dark: this.dark,
          railWidth: Math.min(560, Math.max(0, this.windowWidth - 24)), fontScale: this.fontScale,
          onSelect: (series: ArchiveSeries) => this.selectCalendar(series) })
          .margin({ bottom: DOCK_HEIGHT + DOCK_BOTTOM_MARGIN + SEASON_DOCK_GAP })
      }
    }.width('100%').height('100%')
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .onAreaChange((_old: Area, area: Area) => { this.seasonOriginY = Number(area.globalPosition.y) || 0; })
  }

  private teamChipLabel(row: WidgetCompetitor, options: WidgetCompetitor[]): string {
    const series = this.widgetSeries;
    let group = row.group;
    if (series === 'WEC') {
      const duplicate = options.some((r: WidgetCompetitor): boolean =>
        r.id !== row.id && r.name.toLowerCase() === row.name.toLowerCase());
      group = duplicate ? (row.group.toUpperCase() === 'HYPERCAR' ? 'Hypercar' : row.group) : '';
    }
    return WidgetSessionText.teamLabel(series, row.name) + (group ? ' · ' + group : '') +
      (series === 'FE' && row.kind === 'manufacturers' ? ' · 厂商' : '');
  }

  private widgetTeamChoices(): TeamChoice[] {
    const config = this.widgetConfig('preview');
    if (this.widgetSeries === 'F1') {
      const season = this.editingF1Snapshot || this.snapshot;
      if (season.season !== config.season) { return []; }
      return season.teams.map((team: TeamStanding): TeamChoice => ({ id: team.id, label: this.teamName(team), color: team.color }));
    }
    if (this.widgetSeries === 'F2' || this.widgetSeries === 'F3') {
      return this.juniorWidgetRows().map((row: JuniorStanding): TeamChoice => ({
        id: row.id, label: row.name, color: row.color || teamCardColor(row.name)
      }));
    }
    const teams = this.regionalRows(config);
    return teams.map((row: WidgetCompetitor): TeamChoice => ({
      id: row.id, label: this.teamChipLabel(row, teams), color: row.color || teamCardColor(row.name)
    }));
  }

  @Builder
  private TemplateGallery() {
    Column({ space: 8 }) {
      ForEach(this.widgetSeries === 'FE' ? ['race', 'sessions', 'driver', 'team', 'manufacturer', 'fusion'] : ['race', 'sessions', 'driver', 'team', 'fusion'], (kind: string) => {
        Button() {
          Row({ space: 12 }) {
            Column({ space: 4 }) {
              Text(this.templateLabel(kind)).fontFamily(Typography.strong).fontSize(17).fontColor(palette(this.dark).text)
              Text(kind === 'fusion' ? '同一周末，关注赛事的排位与比赛时间' : kind === 'sessions' ? '逐节查看比赛时间' : kind === 'race' ? '当前周末或下一站的赛道与赛程' :
                kind === 'driver' ? '一位车手的排名与积分' : '所选参赛方的排名与积分')
                .fontFamily(Typography.regular).fontSize(12).fontColor(palette(this.dark).secondary)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Text('›').fontSize(22).fontColor(palette(this.dark, this.accentChoice).accent)
          }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 })
        }.type(ButtonType.Normal).width('100%').height('auto').constraintSize({ minHeight: 56 })
          .attributeModifier(cardMaterial(this.dark))
          .accessibilityText(this.templateLabel(kind)).onClick(() => this.selectWidget(kind === 'manufacturer' ? 'team' : kind as WidgetKind, kind === 'manufacturer' ? 'manufacturers' : 'teams'))
      })
    }.width('100%')
  }

  @Builder
  private DriverDirectoryPicker() {
    Select(this.widgetDrivers(this.widgetConfig('preview')).map((r: WidgetCompetitor): SelectOption =>
      ({ value: r.name + (r.group ? ' · ' + r.group : '') })))
      .selected(this.widgetDrivers(this.widgetConfig('preview')).findIndex((r: WidgetCompetitor): boolean => r.id === this.widgetEntity))
      .value(savedStanding(this.widgetDrivers(this.widgetConfig('preview')), this.widgetEntity)?.name || '选择参赛车手')
      .width('100%').constraintSize({ minHeight: 48 }).fontColor(palette(this.dark).text)
      .backgroundColor(palette(this.dark).elevated).borderRadius(Corners.control)
      .onSelect((i: number) => {
        const row = this.widgetDrivers(this.widgetConfig('preview'))[i];
        if (row) { this.widgetEntity = row.id; }
      })
  }

  @Builder
  private seriesTeamPicker() {
    Column({ space: 6 }) {
      if (this.widgetSeries === 'FE') {
        SeasonTabs({ labels: ['车队积分', '厂商积分'], selected: this.feWidgetTable === 'teams' ? 0 : 1, dark: this.dark,
          onSelect: (index: number) => {
            this.feWidgetTable = index === 0 ? 'teams' : 'manufacturers';
            this.widgetEntity = this.regionalRows(this.widgetConfig('preview'))[0]?.id || '';
          } })
      }
      ForEach([JSON.stringify([this.widgetSeries, this.widgetConfig('preview').season, this.feWidgetTable])], (scope: string) => {
        WidgetTeamRail({ choices: this.widgetTeamChoices(), selected: this.widgetEntity, dark: this.dark,
          accent: palette(this.dark, this.accentChoice).accent,
          loading: this.regionalSeries(this.widgetSeries) && !this.widgetData(this.widgetConfig('preview')),
          onSelect: (id: string): void => { this.widgetEntity = id; } })
      }, (scope: string): string => scope)
      if (this.widgetSeries === 'F2' || this.widgetSeries === 'F3') {
        if (this.juniorWidgetJuniorCaption()) {
          Text(this.juniorWidgetJuniorCaption()).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        }
        if (this.juniorWidgetStatus) {
          Text(this.juniorWidgetStatus).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start).onAppear(() => { this.refreshJuniorWidget(); })
  }

  private juniorWidgetJuniorCaption(): string {
    const snapshot = this.juniorSnapshotFor(this.widgetConfig('preview'));
    if (!snapshot) { return ''; }
    return JuniorStandings.isArchive(snapshot) ? `${snapshot.series} · ${snapshot.season} · 年终积分` :
      `${snapshot.series} · ${snapshot.season} · R${snapshot.round}`;
  }

  @Builder
  private Widgets() {
    Stack({ alignContent: Alignment.TopStart }) {
    Scroll(this.widgetsScroller) {
      Column({ space: 16 }) {
        if (this.browsingTemplates) {
          SeriesRail({ selected: this.widgetSeries, dark: this.dark, onSelect: (series: ArchiveSeries) => this.selectWidgetSeries(series) })
          SectionHeading({ title: '添加卡片', caption: this.widgetSeries, dark: this.dark })
          this.TemplateGallery()
        } else {
          Row({ space: 8 }) {
            Button('‹ 返回').fontFamily(Typography.regular).height(44).backgroundColor(Color.Transparent)
              .fontColor(palette(this.dark, this.accentChoice).accent).onClick(() => this.closeCardEditor())
            Text(this.widgetKind === 'fusion' ? '融合卡片' : this.widgetSeries + ' · ' + this.templateLabel(this.widgetSeries === 'FE' && this.widgetKind === 'team' && this.feWidgetTable === 'manufacturers' ? 'manufacturer' : this.widgetKind)).layoutWeight(1)
              .fontSize(18).fontFamily(Typography.strong).fontColor(palette(this.dark).text)
          }.width('100%')
          if (this.editingFormId && this.widgetKind !== 'fusion') {
            SeriesRail({ selected: this.widgetSeries, dark: this.dark, onSelect: (series: ArchiveSeries) => this.selectWidgetSeries(series) })
          }
        if (this.widgetKind === 'fusion') { this.FollowedPicker() }
        if (this.widgetKind === 'driver' || this.widgetKind === 'team') {
          if (this.widgetKind === 'driver') {
            this.DriverDirectoryPicker()
          } else {
            this.seriesTeamPicker()
          }
        }
          Column({ space: 12 }) {
            if (this.editingFormId || this.widgetKind === 'sessions' || this.widgetKind === 'fusion') {
              Column() { WidgetPreview({ view: this.widgetView(), clock: this.clockNow, dimension: this.widgetDimension }) }
                .width(this.widgetDimension === 2 ? 160 : '100%')
            } else {
              Swiper(this.previewSizeController) {
                ForEach([2, 3], (size: number) => {
                  Column() {
                    Column() { WidgetPreview({ view: this.widgetView(), clock: this.clockNow, dimension: size }) }
                      .width(size === 2 ? 160 : '100%')
                  }.width('100%').height(160)
                }, (size: number): string => size.toString())
              }.width('100%').height(160).id('widget-preview').loop(false).indicator(false)
                .duration(240).curve(Curve.EaseOut).index(this.widgetDimension === 3 ? 1 : 0)
                .onChange((page: number) => {
                  const dimension = page + 2;
                  if (dimension !== this.widgetDimension) { this.dimensionRevision++; this.widgetDimension = dimension; }
                })
            }
            Text(this.widgetDimension === 3 ? '宽卡预览' : '桌面卡片预览')
              .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
          }.width('100%').padding(12).borderRadius(Corners.card)
            .backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
            .linearGradient(glassSheen(this.dark)).border({ radius: Corners.card, width: 0.7, color: this.dark ? '#48FFFFFF' : '#DCFFFFFF' })
            .transition(contentReveal())
        Row({ space: 10 }) {
          if (!this.editingFormId && this.widgetKind !== 'sessions' && this.widgetKind !== 'fusion') {
            Button('2 × 2').layoutWeight(1).height(44).fontSize(13).fontFamily(Typography.regular)
              .accessibilitySelected(this.widgetDimension === 2)
              .backgroundColor(this.widgetDimension === 2 ? palette(this.dark).elevated : palette(this.dark).surface)
              .fontColor(palette(this.dark).text).onClick(() => { this.selectCardDimension(2); })
            Button('4 × 2').layoutWeight(1).height(44).fontSize(13).fontFamily(Typography.regular)
              .accessibilitySelected(this.widgetDimension === 3)
              .backgroundColor(this.widgetDimension === 3 ? palette(this.dark).elevated : palette(this.dark).surface)
              .fontColor(palette(this.dark).text).onClick(() => { this.selectCardDimension(3); })
          }
          if (this.widgetKind === 'driver' && this.widgetDimension === 2) {
          Button(this.widgetTheme === 'dark' ? '深色卡片' : this.widgetTheme === 'light' ? '浅色卡片' : '跟随系统')
            .layoutWeight(1).height(44).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).text)
            .backgroundColor(palette(this.dark).elevated)
            .onClick(() => this.widgetTheme = this.widgetTheme === 'dark' ? 'light' : this.widgetTheme === 'light' ? 'system' : 'dark')
          }
        }.width('100%')
        if (this.editingFormId) {
          Button(this.savingCard ? '正在保存…' : '保存这张卡片的配置').fontFamily(Typography.regular).width('100%').height(52)
            .enabled(this.ready && !this.busy && !this.savingCard && this.canPublishWidget() && (this.widgetKind === 'fusion' || this.widgetKind === 'race' || this.widgetKind === 'sessions' || this.widgetSeries !== 'F1' || this.editingSeason === (this.editingF1Snapshot || this.snapshot).season))
            .fontColor(this.dark ? '#141A23' : '#FFFFFF').backgroundColor(palette(this.dark, this.accentChoice).accent)
            .onClick(() => { this.saveCard(this.editingFormId); })
        } else if (this.ready && !this.savingCard && this.canPublishWidget()) {
          // The native menu captures its Want at creation, including the form size.
          ForEach([this.widgetAddRequest()], (request: WidgetAddRequest) => {
            this.AddWidgetMenu(request)
          }, (request: WidgetAddRequest) => JSON.stringify([request.want.parameters, request.view]))
        }
        Text(this.widgetKind === 'fusion' ? '北京时间 · 上下滑动查看全部场次' : this.widgetKind === 'sessions' || this.widgetKind === 'race' ? '自动显示当前比赛周末或下一站。' :
          '独立设置关注对象与外观，内容随同步更新。')
          .fontSize(11).fontFamily(Typography.regular).lineHeight('18fp').fontColor(palette(this.dark).secondary).width('100%')
        }
        if (this.browsingTemplates && this.cards.length > 0) {
          SectionHeading({ title: '已添加卡片', caption: this.cards.length.toString(), dark: this.dark })
          Button('清理失效卡片').type(ButtonType.Capsule).enabled(!this.cleaningCards)
            .fontSize(12).backgroundColor(palette(this.dark).surface).fontColor(palette(this.dark).secondary)
            .onClick(() => { this.cleanMissingCards(); })
          ForEach(this.cards, (card: WidgetConfig) => {
            Button() {
            Row() {
              Column({ space: 5 }) {
                Text(this.listedCardTitle(card))
                  .fontSize(14).fontFamily(Typography.regular).fontColor(palette(this.dark).text)
                Text(card.kind === 'fusion' ? '融合卡片 · ' + (this.followedSeries.join(' / ') || '尚未关注赛事') : `${card.series || 'F1'} · ${card.kind === 'driver' ? '车手' : card.kind === 'team' ? '车队' : card.kind === 'sessions' ? '周末时间' : '下一站'} · ${WidgetUpdater.followsWeekend(card) ? '自动跟随赛程' : RegionalWidget.label(card.series || 'F1', card.season)}`)
                  .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Text('编辑').fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
            }.width('100%').padding(16).attributeModifier(cardMaterial(this.dark))
              .accessibilityLevel('no-hide-descendants')
            }.type(ButtonType.Normal).height('auto').width('100%').padding(0).borderRadius(Corners.card).backgroundColor(Color.Transparent)
              .accessibilityText(`${card.series || 'F1'}，${this.listedCardTitle(card)}，编辑卡片`)
              .onClick(() => {
                this.beginEditing(card);
              })
          }, (card: WidgetConfig) => `${card.formId}:${card.kind}:${card.entityId}:${card.season}:${card.theme}:${card.series || 'F1'}`)
        }
        this.FeedbackNotice()
      }.width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 20, right: 20, top: Math.max(0, this.getUIContext().px2vp(this.contentTopPx) - this.widgetsOriginY) + 62, bottom: 120 })
    }.width('100%').height('100%').scrollBar(BarState.Off)
      .onAppear(() => { this.loadWidgetSeason(this.widgetConfig('preview'), true); this.loadCardArchives(); })
    }.width('100%').height('100%').ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .onAreaChange((_old: Area, area: Area) => { this.widgetsOriginY = Number(area.globalPosition.y) || 0; })
  }

  @Builder
  private DisplayPicker() {
    Column({ space: 12 }) {
      Text('中文与时区').fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
      Row({ space: 8 }) {
        Text('F1 名称').fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).layoutWeight(1)
        ForEach(['zh', 'original'], (style: string) => {
          Button(style === 'zh' ? '中文' : '原文').type(ButtonType.Normal).height(44).width(70)
            .padding({ left: 6, right: 6 })
            .borderRadius(Corners.control).fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).text)
            .backgroundColor(this.nameStyle === style ? palette(this.dark).elevated : Color.Transparent)
            .enabled(this.ready && !this.savingDisplay)
            .accessibilitySelected(this.nameStyle === style)
            .onClick(() => this.changeDisplay(style as NameStyle, this.timeZone))
        })
      }.width('100%')
      Text('赛事、赛道、车手与车队；未收录的名称保留原文。')
        .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%').lineHeight('17fp')
      Text(`赛事时间 · ${DisplayTime.zoneLabel(this.timeZone)}`)
        .fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).text).width('100%')
      // Recreate only after a rejected choice, so native Select cannot keep an unsaved internal value.
      ForEach([this.timeZonePickerRevision], (revision: number) => {
      Select(DisplaySettings.timeZones().map((zone: TimeZoneOption): SelectOption => ({ value: zone.id ? zone.label : '跟随系统' })))
        .selected(this.timeZonePickerIndex())
        .value(this.timeZonePickerLabel()).font({ size: 15, family: Typography.regular }).optionFont({ size: 15, family: Typography.regular }).selectedOptionFont({ size: 15, family: Typography.strong })
        .fontColor(palette(this.dark).text).backgroundColor(palette(this.dark).elevated).borderRadius(Corners.control)
        .width('100%').constraintSize({ minHeight: 48 }).enabled(this.ready && !this.savingDisplay)
        .accessibilityText(`选择场次显示时区，${this.timeZonePickerLabel()}`)
        .onSelect((index: number) => {
          const zone = DisplaySettings.timeZones()[index]; if (zone) { this.changeDisplay(this.nameStyle, zone.id); }
        })
      }, (revision: number) => revision.toString())
      Text('时区同时用于应用与桌面卡片。F2 / F3 周末日期保持赛场当地日期。')
        .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%').lineHeight('17fp')
      if (this.displayStatus) {
        Text(this.displayStatus).fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%').lineHeight('17fp')
      }
      Row({ space: 8 }) {
        Button('恢复默认').layoutWeight(1).height(44).fontSize(12).fontFamily(Typography.regular)
          .fontColor(palette(this.dark).secondary).backgroundColor(Color.Transparent)
          .enabled(this.ready && !this.savingDisplay)
          .onClick(() => this.changeDisplay('zh', ''))
        Button('同步卡片').layoutWeight(1).height(44).fontSize(12).fontFamily(Typography.regular)
          .accessibilityText('将当前中文与时区设置重新应用到桌面卡片')
          .fontColor(palette(this.dark, this.accentChoice).accent).backgroundColor(Color.Transparent)
          .enabled(this.ready && !this.savingDisplay)
          .onClick(() => this.changeDisplay(this.nameStyle, this.timeZone))
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
      .attributeModifier(cardMaterial(this.dark))
  }

  private showWeekendShortcut(): boolean {
    // Keep the floating shortcut clear of the title and bottom navigation in short windows.
    return this.ready && this.smartGripEnabled && this.activeTab === 0 && this.gripMode !== 'off' && !this.showDetails && !this.showComparison && !this.calendarBusy && this.windowHeight >= 300;
  }

  private hasWeekendAction(): boolean {
    return this.showWeekendShortcut() && !this.seriesWeekendOpen &&
      (this.homeSeries === 'F1' ? !!this.raceFocus(true).selected : this.seriesWeekendReady);
  }

  private weekendWidth(): number {
    return Math.max(52, Math.ceil(30 * this.fontScale) + 16);
  }

  private dockTab(icon: Resource, label: string): BottomTabBarStyle {
    const selected = palette(this.dark, this.accentChoice).accent;
    const idle = palette(this.dark).secondary;
    return BottomTabBarStyle.of(icon, label).iconStyle({ selectedColor: selected, unselectedColor: idle })
      .labelStyle({ selectedColor: selected, unselectedColor: idle });
  }

  private tabBarWidth(preferred: number): number {
    return Math.min(preferred * this.fontScale, Math.max(0, this.windowWidth - 32));
  }

  @Builder
  private GripPicker() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Text('智感握持').fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium)
          .fontColor(palette(this.dark).text).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.smartGripEnabled }).id('smart-grip-switch')
          .selectedColor(palette(this.dark, this.accentChoice).accent).enabled(this.ready).accessibilityText('智感握持')
          .onChange((enabled: boolean) => this.setSmartGrip(enabled))
      }.width('100%').constraintSize({ minHeight: 44 })
      if (this.smartGripEnabled) {
        Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
        ForEach(['auto', 'left', 'right'], (mode: string) => {
          Button(mode === 'auto' ? '自动' : mode === 'left' ? '左侧' : '右侧')
            .type(ButtonType.Normal).width('31%').height(Math.max(44, 27 * this.fontScale)).fontSize(13).fontFamily(Typography.regular).borderRadius(Corners.control)
            .padding({ left: 4, right: 4 }).margin({ bottom: this.fontScale >= 1.3 ? 8 : 0 })
            .backgroundColor(this.gripMode === mode ? palette(this.dark).elevated : Color.Transparent)
            .enabled(this.ready).accessibilitySelected(this.gripMode === mode)
            .fontColor(this.gripMode === mode ? palette(this.dark).text : palette(this.dark).secondary)
            .onClick(() => { this.changeGrip(mode as GripMode); })
        })
        }.width('100%')
      }
      Text(this.gripDescription()).fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary)
      if (this.gripSaveStatus) { Text(this.gripSaveStatus).fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%') }
    }.padding(16).width('100%').attributeModifier(cardMaterial(this.dark))
      .alignItems(HorizontalAlign.Start)
  }

  private async changeFollowed(id: string): Promise<void> {
    if (this.savingFollowed) { return; }
    this.savingFollowed = true;
    try {
      const ids = this.followedSeries.includes(id) ? this.followedSeries.filter((s: string): boolean => s !== id) : this.followedSeries.concat([id]);
      await FusionCard.save(this.context(), ids);
      this.followedSeries = ids;
      if (this.widgetKind === 'fusion') { await this.chooseDefaultWidgetYear(); }
      const cards = await F1Store.getInstance().listWidgetConfigs();
      for (const card of cards.filter((c: WidgetConfig): boolean => c.kind === 'fusion')) {
        await WidgetUpdater.updateOne(this.context(),card.formId);
      }
    } catch { this.feedback = '关注设置或桌面刷新未完成'; }
    finally { this.savingFollowed = false; }
  }

  @Builder
  private FollowedPicker() {
    Column({ space: 8 }) {
      Text('关注的系列赛').fontSize(16).fontFamily(Typography.strong).fontColor(palette(this.dark).text)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(fusionSeries, (id: string) => {
          Button(id).fontFamily(Typography.strong).fontSize(13).height(38).margin({ right: 6, bottom: 6 })
            .accessibilitySelected(this.followedSeries.includes(id)).enabled(!this.savingFollowed)
            .backgroundColor(this.followedSeries.includes(id) ? palette(this.dark, this.accentChoice).accent : palette(this.dark).elevated)
            .fontColor(this.followedSeries.includes(id) ? Color.White : palette(this.dark).text).onClick(() => this.changeFollowed(id))
        }, (id: string) => id)
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private Settings() {
    Stack({ alignContent: Alignment.TopStart }) {
    Scroll(this.settingsScroller) {
      Column({ space: 16 }) {
        this.FollowedPicker()
        SectionHeading({ title: '支持的车手与主队', dark: this.dark })
        SeriesRail({ selected: this.favoriteSeries, dark: this.dark, onSelect: (series: ArchiveSeries) => { this.favoriteSeries = series; } })
        SeriesFavorites({ series: this.favoriteSeries, dark: this.dark,
          drivers: this.favoriteRows(this.favoriteSeries, true), teams: this.favoriteRows(this.favoriteSeries, false),
          driverYear: this.favoriteSeries === 'F1' ? this.snapshot.season : this.roster(this.favoriteSeries, true)?.year || 0,
          teamYear: this.favoriteSeries === 'F1' ? this.snapshot.season : this.roster(this.favoriteSeries, false)?.year || 0,
          driver: this.savedFavorite(this.favoriteSeries, true) || (this.favoriteSeries === 'F1' && !this.supportedDriver ? this.favoriteDriver : ''),
          team: this.favoriteSeries === 'F1' ? (this.supportedTeam ? '' : this.favoriteTeam) : this.savedFavorite(this.favoriteSeries, false),
          saving: this.savingFavorite, busy: this.favoriteSeries === 'F1' ? this.busy : this.loadingRosters.includes(this.favoriteSeries + ':' + SeasonWindow.currentSeason(this.clockNow)),
          onRetry: () => { if (this.favoriteSeries === 'F1') { this.refreshData(); } else { this.loadFavoriteRoster(this.favoriteSeries, true); } },
          onPick: (series: string, kind: 'driver' | 'team', row: WidgetCompetitor): Promise<boolean> =>
            series === 'F1' && !row.id.startsWith('driver:') ? this.changeFavorite(kind, row.id) : this.support(series, kind, row) })
        this.DisplayPicker()
        AccentPicker({ dark: this.dark, save: (color: string): Promise<void> => this.saveAccent(color) })
        Column({ space: 12 }) {
          Text('日历提前提醒').fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text).width('100%')
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
            ForEach(CalendarReminder.leadOptions(), (minutes: number) => {
              Button(`${minutes} 分钟`).type(ButtonType.Normal).height(48).width(this.fontScale >= 1.3 ? '48%' : '31%')
                .fontSize(14).fontFamily(Typography.regular).borderRadius(Corners.control).margin({ bottom: 8 })
                .backgroundColor(this.reminderLeadMinutes === minutes ? palette(this.dark).elevated : Color.Transparent)
                .fontColor(this.reminderLeadMinutes === minutes ? palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary)
                .accessibilitySelected(this.reminderLeadMinutes === minutes).accessibilityText(`提前 ${minutes} 分钟提醒`)
                .enabled(this.ready && !this.savingReminder).onClick(() => { this.changeReminderLead(minutes); })
            }, (minutes: number) => minutes.toString())
          }.width('100%')
          Text('用于新建日历和导出文件。保存前可在系统日历调整；已有日程不会随偏好改变。')
            .fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%')
          if (this.reminderStatus) { Text(this.reminderStatus).fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%') }
        }.width('100%').padding(16).attributeModifier(cardMaterial(this.dark)).alignItems(HorizontalAlign.Start)
        this.GripPicker()
        Column({ space: 12 }) {
          Text('应用外观').fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
          Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
            ForEach(['system', 'dark', 'light'], (mode: string) => {
              Button(mode === 'system' ? '跟随系统' : mode === 'dark' ? '深色' : '浅色').type(ButtonType.Normal)
                .width(this.fontScale >= 1.3 ? '100%' : '31%').height(44).fontSize(13).fontFamily(Typography.regular).borderRadius(Corners.control)
                .padding({ left: 4, right: 4 }).margin({ bottom: this.fontScale >= 1.3 ? 8 : 0 })
                .backgroundColor(this.appearanceMode === mode ? palette(this.dark).elevated : Color.Transparent)
                .enabled(this.ready).accessibilitySelected(this.appearanceMode === mode)
                .fontColor(palette(this.dark).text).onClick(() => { this.changeAppearance(mode as AppearanceMode); })
            })
          }.width('100%')
          if (this.appearanceSaveStatus) { Text(this.appearanceSaveStatus).fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%') }
        }.width('100%').padding(16).attributeModifier(cardMaterial(this.dark))
          .alignItems(HorizontalAlign.Start)
        this.PrivacyLinks()
        this.DataSourcePicker()
        SourceLibrary({ dark: this.dark, onOpen: (url: string) => this.openRaceSource(url) })
        this.FeedbackNotice()
      }.width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 20, right: 20, top: Math.max(0, this.getUIContext().px2vp(this.contentTopPx) - this.settingsOriginY) + 62, bottom: 120 })
    }.width('100%').height('100%').scrollBar(BarState.Off)
    }.width('100%').height('100%').ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .onAreaChange((_old: Area, area: Area) => { this.settingsOriginY = Number(area.globalPosition.y) || 0; })
  }

  @Builder
  private RoundOverview(race: RaceWeekend) {
    RoundDetail({ race: race, dark: this.dark, now: this.clockNow, timeZone: this.timeZone,
      title: this.nameStyle === 'zh' && (race.circuitId === 'losail' || race.circuitId === 'lusail') ? '卡塔尔大奖赛' :
        this.raceName(race).replace(/站$/, '大奖赛'),
      reminders: !this.snapshot.isDemo, reminderBusy: this.calendarBusy,
      reminderLabel: (session: RaceSession): string => this.calendarStatus(race, session) === 'changed' ? '核对提醒' :
        this.wasCalendarAdded(race, session) ? '已添加' : '提醒',
      offline: this.networkState === 'offline', favoriteId: this.favoriteDriver, nameStyle: this.nameStyle,
      onReminder: (session: RaceSession) => { this.addCalendar(race, session); } })
  }

  @Builder
  private DetailPanel() {
    SheetEntrance() { this.DetailPanelContent() }
  }

  @Builder
  private DetailPanelContent() {
    Column() {
      if (this.detailKind === 'seriesWeekend' && this.widgetWeekend) {
        Scroll() {
          Column() {
            if (this.usesMeetingCard(this.widgetWeekend)) {
              SeriesMeetingView({ now: this.clockNow, timeZone: this.timeZone, onShare: (source: WeekendCalendarSource) => this.shareWeekendSource(source), series: this.widgetWeekend.series || '', fixedSeason: RegionalWidget.label(this.widgetWeekend.series || '', this.widgetWeekend.season),
                detailEvent: this.detailId, calendarOnly: true, dark: this.dark, onSource: (url: string) => this.openRaceSource(url) })
            } else {
              this.JuniorWeekends({ series: this.widgetWeekend.series === 'F2' ? 'F2' : 'F3', year: this.widgetWeekend.season, event: this.detailId })
            }
          }.padding(16).width('100%')
        }.width('100%').height('100%').align(Alignment.TopStart)
      } else if (this.detailKind === 'standing') {
        Scroll() {
          Column({ space: 18 }) {
            if (this.profileCompetitor) {
              SeasonProfile({ row: this.profileRow, series: this.profileSeries, season: this.regionalSeries(this.profileSeries) ?
                RegionalWidget.label(this.profileSeries, this.profileYear) : this.profileYear.toString(),
                kind: this.profileCompetitor.kind, group: this.profileCompetitor.group, dark: this.dark,
                onLink: (row: WidgetCompetitor): void => this.openProfileLink(this.profileSeries, this.profileYear, row) })
            }
            if (this.profileCompetitor) {
              Button('查看赛季积分榜').height(48).width('100%').backgroundColor(palette(this.dark).elevated)
                .fontColor(palette(this.dark).text)
                .onClick(() => { this.openSupported(this.profileCompetitor!.kind === 'drivers', this.profileCompetitor, this.profileSeries, this.profileYear); })
            }
          }.width('100%').padding(24)
        }.width('100%').height('100%').align(Alignment.TopStart)
      } else if (this.detailKind === 'race' && this.showRaceResults) {
        Button('收起赛果 · 返回比赛周末').width('100%').height(44).fontColor(palette(this.dark, this.accentChoice).accent)
          .backgroundColor(palette(this.dark).surface).onClick(() => { this.showRaceResults = false; })
        ForEach((this.snapshot.races.some((r: RaceWeekend): boolean => r.id === this.detailId) ? this.snapshot.races : this.homeRaces()).filter((r: RaceWeekend): boolean => r.id === this.detailId), (r: RaceWeekend) => {
          this.f1WeekendResults(r, true)
        }, (r: RaceWeekend) => r.id)
      } else {
      Scroll() {
        Column({ space: 18 }) {
          if (this.detailKind !== 'race' || this.snapshot.isDemo) { this.DemoNotice() }
          if (this.detailKind === 'race') {
            ForEach((this.snapshot.races.some((r: RaceWeekend): boolean => r.id === this.detailId) ? this.snapshot.races : this.homeRaces()).filter((race: RaceWeekend) => race.id === this.detailId), (race: RaceWeekend) => {
              this.RoundOverview(race)
              WeekendShareButton({ dark: this.dark, sharing: this.sharing, onShare: () => this.shareRace(race) })
            })
          } else if (this.detailKind === 'driver') {
            ForEach(this.snapshot.drivers.filter((driver: DriverStanding) => driver.id === this.detailId), (driver: DriverStanding) => {
              SeasonProfile({ row: this.driverProfile(driver), wins: driver.wins, series: 'F1', season: this.snapshot.season.toString(), kind: 'drivers', dark: this.dark,
                onLink: (row: WidgetCompetitor): void => this.openProfileLink('F1', this.snapshot.season, row) })
              Button(!this.supportedDriver && this.favoriteDriver === driver.id ? '已关注这位车手' : '关注这位车手')
                .width('100%').height(48).fontSize(14).fontFamily(Typography.regular).backgroundColor(palette(this.dark).elevated).fontColor(palette(this.dark).text)
                .enabled(this.ready && !this.savingFavorite).accessibilitySelected(!this.supportedDriver && this.favoriteDriver === driver.id)
                .onClick(() => {
                  this.changeFavorite('driver', driver.id);
                })
            })
          } else {
            ForEach(this.snapshot.teams.filter((team: TeamStanding) => team.id === this.detailId), (team: TeamStanding) => {
              SeasonProfile({ row: this.teamProfile(team), wins: team.wins, series: 'F1', season: this.snapshot.season.toString(), seeds: this.teamDrivers(team),
                onLink: (row: WidgetCompetitor): void => this.openProfileLink('F1', this.snapshot.season, row), dark: this.dark })
              Button(!this.supportedTeam && this.favoriteTeam === team.id ? '已关注这支车队' : '关注这支车队')
                .width('100%').height(48).fontSize(14).fontFamily(Typography.regular).backgroundColor(palette(this.dark).elevated).fontColor(palette(this.dark).text)
                .enabled(this.ready && !this.savingFavorite).accessibilitySelected(!this.supportedTeam && this.favoriteTeam === team.id)
                .onClick(() => {
                  this.changeFavorite('team', team.id);
                })
            })
          }
          this.FeedbackNotice()
          Text(this.snapshot.isDemo ? '当前为演示赛历与积分。' : !this.snapshot.fetchedAt ? '赛季数据尚未同步。' :
            `积分截至第 ${this.snapshot.standingsRound || 0} 站，非实时比赛数据。`).fontSize(12).fontFamily(Typography.regular)
            .fontColor(palette(this.dark).secondary).lineHeight('20fp')
        }.width('100%').padding({ left: this.detailKind === 'race' ? 10 : 24, right: this.detailKind === 'race' ? 10 : 24, top: 12, bottom: 50 }).alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
      }
    }.width('100%').height('100%')
      .backgroundColor(this.detailKind === 'race' && this.dark ? '#0B0C0E' : palette(this.dark).background)
  }

  @Builder
  private tabPage(index: number, scroller: Scroller) {
    if (this.loading) {
      this.Loading()
    } else if (!this.ready) {
      this.StorageRecovery()
    } else {
      HdsNavigation() {
        if (index === 0) {
          this.Overview()
        } else if (index === 1) {
          this.Season()
        } else if (index === 2) {
          this.Widgets()
        } else {
          this.Settings()
        }
      }
      .mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .hideBackButton(true).hideTitleBar(index === 1 && this.smartGripEnabled).hideToolBar(true).withTheme({ enableThemeColorMode: true })
      .titleBar({
        avoidLayoutSafeArea: true,
        padding: { start: LengthMetrics.vp(0), end: LengthMetrics.vp(0) },
        style: navigationGlass(this.dark, this.materialType),
        content: {
          stackBuilder: (): void => this.tabHeader(index),
          bottomBuilder: index === 0 ? { builder: (): void => this.topSeriesRail(true), height: 52 } : undefined,
          divider: { showType: DividerShowType.OFF }
        }
      })
      .bindToScrollable([scroller])
      .systemBarStyle({ statusBarContentColor: palette(this.dark).text },
        { statusBarContentColor: palette(this.dark).text })
      .dynamicHideTitleBar({ hideTitleArea: index === 0, hideBottomBuilder: index === 0,
        hideStatusBar: false, mode: HideMode.SCROLL_UP })
      .width('100%').height('100%')
      .linearGradientBlur(28, { direction: GradientDirection.Bottom, fractionStops: [
        [0, Math.max(0, 1 - (index === 1 ? DOCK_HEIGHT + DOCK_BOTTOM_MARGIN : 96) / Math.max(1, this.windowHeight))], [1, 1]
      ] })
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
    }
  }

  @Builder
  private appShell() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      HdsTabs({ controller: this.tabsController, index: this.activeTab }) {
        TabContent() { this.tabPage(0, this.overviewScroller) }
          .tabBar(this.dockTab($r('app.media.tab_home'), '概览'))
        TabContent() { this.tabPage(1, this.seasonScroller) }
          .tabBar(this.dockTab($r('app.media.tab_season'), '赛季'))
        TabContent() { this.tabPage(2, this.widgetsScroller) }
          .tabBar(this.dockTab($r('app.media.tab_widgets'), '卡片'))
        TabContent() { this.tabPage(3, this.settingsScroller) }
          .tabBar(this.dockTab($r('app.media.tab_settings'), '我的'))
      }
      .barPosition(BarPosition.End).barHeight(DOCK_HEIGHT).barMode(BarMode.Fixed).scrollable(false).barOverlap(true)
      .barFloatingStyle({
        barWidth: { smallWidth: this.tabBarWidth(320), mediumWidth: this.tabBarWidth(400), largeWidth: this.tabBarWidth(500) },
        barSideMargin: 16, barBottomMargin: DOCK_BOTTOM_MARGIN, adaptToHandedness: true, lightColor: palette(this.dark, this.accentChoice).accent,
        gradientMask: { maskColor: alpha(palette(this.dark).background, '44'), maskHeight: this.activeTab === 1 ? DOCK_HEIGHT + DOCK_BOTTOM_MARGIN : 96 },
        systemMaterialEffect: { materialType: this.materialType, materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
        thermoCtrl: true
      })
      .onChange((index: number) => { this.tabChanged(index); })
    .backgroundColor(palette(this.dark).background).width('100%').height('100%')
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .bindSheet($$this.showDetails, this.DetailPanel, detailSheet(this.dark,
      this.detailKind === 'race' && this.showRaceResults ? 'F1 · 周末赛果' :
        this.detailKind === 'race' || this.detailKind === 'seriesWeekend' ? '比赛周末' :
        this.detailKind === 'standing' ? '积分详情' : this.detailKind === 'driver' ? '车手详情' : '车队详情',
      (action: DismissSheetAction) => {
        if (action.reason === DismissReason.PRESS_BACK && this.backWithinDetail()) { return; }
        action.dismiss();
      }))
      if (this.contentTopPx > 0) {
        Column().width('100%').height(this.getUIContext().px2vp(this.contentTopPx) + 12)
          .linearGradient({ direction: GradientDirection.Bottom, colors: [
            [alpha(palette(this.dark).background, 'B8'), 0],
            [alpha(palette(this.dark).background, 'A8'), 0.62],
            [alpha(palette(this.dark).background, '00'), 1]
          ] }).position({ x: 0, y: 0 }).id('status-readability-gradient')
          .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      }
      if (this.hasWeekendAction()) {
        WeekendShortcut({ dark: this.dark, buttonWidth: this.weekendWidth(), onOpen: () => {
          if (this.homeSeries !== 'F1') { this.seriesWeekendOpen = true; return; }
          const race = this.nextRace();
          if (race) { this.openDetails('race', race.id); }
        } }).width(this.weekendWidth()).margin({ left: 8, right: 8, bottom: 88 })
          .translate({ x: this.gripOffset(this.weekendWidth(), 8) })
      }
      DetailGlass({ dark: this.dark })
    }.width('100%').height('100%')
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .id('gridwalk-app-shell')
      .onAreaChange((_oldArea: Area, area: Area) => {
        const width = Number(area.width);
        if (Number.isFinite(width) && width > 0) { this.windowWidth = width; }
        const height = Number(area.height);
        if (Number.isFinite(height) && height > 0) { this.windowHeight = height; }
      })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        event.changedTouches.forEach((touch: TouchObject) => { this.gripTouches.add(touch.id); });
      }
      if (event.type === TouchType.Up) {
        event.changedTouches.forEach((touch: TouchObject) => { this.gripTouches.delete(touch.id); });
      }
      if (event.type === TouchType.Cancel) { this.gripTouches.clear(); }
      this.gripTouching = this.gripTouches.size > 0;
      this.onGripLockChanged();
    })
  }
  build() {
    WithTheme({ theme: { colors: { brand: palette(this.dark, this.accentChoice).accent,
      fontEmphasize: palette(this.dark, this.accentChoice).accent, iconEmphasize: palette(this.dark, this.accentChoice).accent } },
      colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
      this.appShell()
    }
  }

}
