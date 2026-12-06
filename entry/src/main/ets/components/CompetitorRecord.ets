import { WidgetPresenter } from '../forms/WidgetPresenter';
import { TeamRaceTotals } from '../forms/TeamRaceTotals';
import { Typography } from '../common/Typography';
import { StandingRowView } from '../domain/StandingRowView';
import { Corners } from '../common/InterfaceStyle';
import { WidgetCompetitor } from '../forms/RegionalWidget';
import { ProfileMember, profileDriver, profileRelation, profileTeam } from '../domain/ProfileRelations';
import { teamArtwork } from '../data/TeamArtwork';
import { SeriesMeetingCache } from '../data/SeriesMeetingCache';
import { loadF1SeasonResults } from '../data/F1SeasonResults';
import { loadSeriesMeeting } from '../data/SeriesMeetingClient';
import { HistoryRound } from '../domain/ChampionshipHistory';
import { wecClassMatches, wecProfileManufacturer } from '../domain/WecAffiliation';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { SeriesMeeting } from '../domain/SeriesMeeting';
import { DirectoryDriver, DriverDirectory } from '../domain/DriverDirectory';
import { SeasonDrivers } from '../data/SeasonDrivers';
import { f1DriverArtwork, rosterArtwork } from '../data/RosterArtwork';
import { EntityArtwork } from './EntityArtwork';
import { palette } from '../common/Theme';
import { roundName } from '../data/RoundNames';
import { fePowertrain } from '../domain/FeManufacturerPoints';

interface Finisher { id: string; name: string; team: string; position: string; number?: string; }
interface RoundSession { id: string; rows: Finisher[]; }
interface PastRound { number: number; name: string; sessions: RoundSession[]; }
interface PastSeason { rounds: PastRound[]; }
interface IndyDriverRecord { name: string; rank: number; engine: string; team: string; points: number; starts: number; wins: number; poles: number; }
interface IndyBoards { seasons: Record<string, IndyDriverRecord[]>; }
type Member = ProfileMember;

interface ProfileSnapshot {
  members: Member[]; highlights: string[]; previous: string[]; entries: number; best: number;
  engineLeaders: IndyDriverRecord[]; indyDriver?: IndyDriverRecord;
}

function normalized(value: string): string {
  return value.normalize('NFKD').toLowerCase().replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]/g, '');
}

@Component
export struct CompetitorRecord {
  @Prop @Watch('load') series: string;
  @Prop @Watch('load') season: string;
  @Prop @Watch('load') name: string;
  @Prop @Watch('load') kind: string = 'teams';
  @Prop @Watch('load') group: string = '';
  @Prop @Watch('load') entryNumber: string = '';
  @Prop @Watch('load') standing?: StandingRowView = undefined;
  @Prop dark: boolean;
  @Prop showMembers: boolean = true;
  @Prop seeds: WidgetCompetitor[] = [];
  onLink?: (row: WidgetCompetitor) => void;
  @State seasonStats: string = '';
  @State members: Member[] = [];
  @State engineLeaders: IndyDriverRecord[] = [];
  @State indyDriver?: IndyDriverRecord = undefined;
  @State highlights: string[] = [];
  @State previous: string[] = [];
  @State entries: number = 0;
  @State best: number = 0;
  @State loading: boolean = true;
  private active: boolean = false;
  private revision: number = 0;
  private profileKey: string = '';
  @StorageProp('seasonDirectoryChange') @Watch('directoryUpdated') directoryChange: string = '';
  private directoryUpdated(): void {
    const parts = this.directoryChange.toLowerCase().split('/');
    if (parts[0] === this.series.toLowerCase() && parts[1] === this.season.slice(-4)) { this.load(); }
  }
  private show(record: ProfileSnapshot): void {
    this.members = record.members; this.highlights = record.highlights; this.previous = record.previous;
    this.entries = record.entries; this.best = record.best; this.engineLeaders = record.engineLeaders;
    this.indyDriver = record.indyDriver; this.loading = false;
  }
  aboutToAppear(): void {
    this.active = true;
    this.load();
    const series = this.series.toUpperCase();
    if (series !== 'INDYCAR') {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      SeasonDrivers.onVisit(context, series, Number(this.season.slice(-4)), true, (): void => {}).catch(() => {});
    }
  }
  aboutToDisappear(): void { this.active = false; this.revision++; }

  private async load(): Promise<void> {
    if (!this.active) { return; }
    const revision = ++this.revision;
    const started = Date.now();
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const series = this.series.toUpperCase();
    const year = Number(this.season.slice(-4));
    const scope = series === 'INDYCAR' ? 'IndyCar' : series;
    const identity = [series, this.season, this.kind, this.group, this.name, String(this.showMembers)];
    if (series === 'WEC') { identity.push(this.entryNumber); }
    const key = (series === 'INDYCAR' ? 'competitor-profile/2/' : 'competitor-profile/4/') + JSON.stringify(identity);
    if (key !== this.profileKey) {
      this.profileKey = key; this.seasonStats = '';
      this.show({ members: [], highlights: [], previous: [], entries: 0, best: 0, engineLeaders: [] });
      this.loading = true;
    }
    this.loadSeasonStats(context, revision, series, year).catch(() => {});
    let saved = '';
    try {
      saved = (await SeriesMeetingCache.read(context, key))?.body || '';
      if (revision !== this.revision) { return; }
      if (saved) { this.show(JSON.parse(saved) as ProfileSnapshot); }
    } catch { saved = ''; }
    if (revision !== this.revision) { return; }
    let complete = true;
    const members = new Map<string, Member>();
    const wins = new Set<string>();
    let entries = 0;
    let best = 0;
    let roster: DirectoryDriver[] = [];
    let teams: WidgetCompetitor[] = [];
    try {
      let directory = await SeasonDrivers.cachedRoster(context, scope, year);
      if (!directory.drivers.length || (!directory.teams.length && !(series === 'F1' && year < 1958)) ||
        (series === 'WEC' && !directory.wecEntries)) {
        directory = await SeasonDrivers.read(context, scope, year, false);
      }
      roster = directory.drivers;
      if (series === 'WEC' && !directory.wecEntries) { complete = false; }
      teams = series === 'WEC' ? directory.teams.filter((r): boolean => r.kind === 'manufacturers').concat(directory.wecEntries || []) : directory.teams;
    } catch { complete = false; }
    if (revision !== this.revision) { return; }
    const groups = Array.from(new Set<string>(roster.map((d: DirectoryDriver): string => d.group)));
    const names = new Map<string, string>();
    const fullName = (name: string): string => {
      const cached = names.get(name);
      if (cached) { return cached; }
      const matches = new Set<string>();
      groups.forEach((group: string) => {
        const driver = DriverDirectory.match(roster, group, name);
        if (driver) { matches.add(driver.name); }
      });
      const canonical = matches.size === 1 ? Array.from(matches)[0] : name;
      names.set(name, canonical);
      return canonical;
    };
    const sameGroup = (group: string): boolean => series === 'WEC' ? wecClassMatches(this.group, group) :
      !this.group || !group || normalized(this.group) === normalized(group);
    const owner = teams.find((r): boolean => r.kind === this.kind && normalized(r.name) === normalized(this.name));
    const matchesTeam = (team: string, number: string = '', group: string = '', ref: string = ''): boolean => {
      if (this.kind === 'manufacturers' && series === 'WEC') {
        return normalized(wecProfileManufacturer(year, team, number, group)) === normalized(this.name);
      }
      if (this.kind === 'manufacturers' && series === 'FE') {
        return normalized(fePowertrain(team, year)).replace('racing','') === normalized(this.name).replace('racing','');
      }
      if (owner && series !== 'WEC' && series !== 'INDYCAR') {
        return profileTeam(series, year, team, teams, ref)?.id === owner.id;
      }
      return normalized(team) === normalized(this.name) &&
        (series !== 'WEC' || !this.entryNumber || (!!number && Number(this.entryNumber) === Number(number)));
    };
    const addTeam = (name: string, number: string, group: string, ref: string = ''): void => {
      const standing = series !== 'WEC' && series !== 'INDYCAR' ? profileTeam(series, year, name, teams, ref) : undefined;
      const id = series === 'WEC' ? JSON.stringify([normalized(name), number ? Number(number) : '', normalized(group)]) :
        standing?.id || ref || normalized(name);
      members.set(id, { name: standing?.name || name, number: number, group: group, teamRef: ref });
    };
    if (this.kind !== 'drivers' && this.showMembers && !(series === 'F1' && owner?.id.includes(':'))) {
      roster.filter((d: DirectoryDriver): boolean => (matchesTeam(d.team, d.number || '', d.group) ||
        !!d.affiliations?.some((t: string): boolean => matchesTeam(t, '', d.group))) && sameGroup(d.group)).forEach((d: DirectoryDriver) => {
        members.set(d.name, { name: d.name, number: matchesTeam(d.team, d.number || '', d.group) ? d.number || '' : '', group: d.group });
      });
    }
    if (this.kind === 'drivers') {
      const entrant = DriverDirectory.match(roster, this.group, this.name);
      if (entrant?.team) {
        for (const team of (series === 'F1' ? entrant.team.split(' / ') : entrant.affiliations || [entrant.team])) {
          addTeam(team, entrant.number || '', entrant.group);
        }
      }
    }
    for (const seed of this.seeds) {
      const name = fullName(seed.name);
      if (!members.has(name)) { members.set(name, { name: name, number: seed.number || '' }); }
    }
    const linkedMembers = (): Member[] => {
      const rows = Array.from(members.values());
      rows.forEach((m: Member) => { m.link = profileRelation(this.series, this.kind, this.group, m, roster, teams, year);
        const seed = this.seeds.find((r: WidgetCompetitor): boolean => normalized(r.name) === normalized(m.name));
        if (seed && (!m.link || (m.link.pending && !roster.some((driver): boolean => !!driver.score)))) { m.link = seed; } });
      if (series === 'WEC') { rows.sort((a: Member, b: Member): number => Number(a.number) - Number(b.number) || a.name.localeCompare(b.name)); }
      return rows;
    };
    if (!saved && members.size) { this.members = linkedMembers(); }
    const add = (title: string, position: number, drivers: string[], number: string, team: string, group: string = '', ref: string = ''): void => {
      if (this.kind === 'drivers') {
        if (!drivers.some((n: string): boolean => normalized(fullName(n)) === normalized(fullName(this.name)))) { return; }
        if (team) {
          if (ref && series === 'F1') { members.delete(normalized(team)); }
          addTeam(team, number, group || this.group, ref);
        }
      } else {
        if (!matchesTeam(team, number, group, ref)) { return; }
        if (this.showMembers) {
          drivers.forEach((n: string) => {
            const driver = profileDriver(series, group, n, roster);
            const name = driver?.name || fullName(n);
            members.set(name, { name: name, number: number, group: driver?.group || group });
          });
        }
      }
      entries++;
      if (position > 0 && (!best || position < best)) { best = position; }
      if (position === 1) { wins.add(title); }
    };
    try {
      if (series === 'F1') {
        let rounds: HistoryRound[] = [];
        await loadF1SeasonResults(context,this.season,false,season => { rounds = season.rounds; });
        if (revision !== this.revision) { return; }
        complete = complete && rounds.length > 0;
        let refs: Record<string,string> | undefined = undefined;
        if (teams.some((r): boolean => r.id.includes(':'))) {
          const bytes = await context.resourceManager.getRawFileContent('f1-profile-entries.json');
          refs = (JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string,Record<string,string>>)[this.season];
        }
        rounds.forEach((round: HistoryRound) => {
          round.sessions.find((s: RoundSession): boolean => s.id === 'race')?.rows.forEach((row: Finisher) => {
            add(roundName(round.name), Number(row.position), [row.name], row.number || '', row.team, '',
              refs?.[round.number + '/' + row.id + '/' + row.number] || '');
          });
        });
      } else {
        const latest: SeriesMeeting[] = [];
        await loadSeriesMeeting(context,scope,this.season,(): boolean => revision === this.revision,
          (meeting: SeriesMeeting): void => { latest[0] = meeting; },false,false,series === 'WEC');
        if (revision !== this.revision) { return; }
        const archive = latest[0];
        if (!archive) { throw new Error('赛季未收录'); }
        archive.events.forEach(event => {
          if (this.kind === 'manufacturers' && series === 'WEC') {
            const award = event.manufacturerPoints?.find(a => normalized(a.name) === normalized(this.name) && (!this.group || a.group === this.group));
            if (award) { entries++; wins.add(roundName(event.name,event.id) + ' · ' + award.points + ' 分'); }
            if (this.showMembers) {
              event.classification.filter(row => sameGroup(row.className || '') &&
                matchesTeam(row.team, row.number, row.className)).forEach(row => row.drivers.forEach((driver: string) => {
                  const ranked = profileDriver(series, row.className, driver, roster);
                  const name = ranked?.name || fullName(driver);
                  members.set(name, { name: name, number: row.number, group: ranked?.group || row.className });
                }));
            }
            return;
          }
          event.classification.forEach(row => {
            if (sameGroup(row.className || '')) {
              const entrant = series === 'INDYCAR' && this.kind === 'manufacturers' ? row.engineManufacturer || '' : row.team;
              add(roundName(event.name,event.id), Number(row.position), row.drivers, row.number || '', entrant, row.className);
            }
          });
        });
      }
    } catch { complete = false; }
    let previous: string[] = [];
    try {
      const bytes = await context.resourceManager.getRawFileContent('competitor-history/' + series.toLowerCase() + '.json');
      const careers = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, Record<string, number[]>>;
      const seasons = careers[this.kind + '|' + normalized(this.name) + '|' + this.group] || careers[this.kind + '|' + normalized(this.name) + '|'];
      if (seasons) {
        previous = Object.keys(seasons).filter((label: string): boolean => Number(label.slice(-4)) < year)
          .sort((a: string,b: string): number => Number(b.slice(-4)) - Number(a.slice(-4))).map((label: string): string => {
            const stats = seasons[label];
            return label + (stats[0] ? '  ·  ' + stats[0] + ' 场分站胜利' : '') + (stats[1] ? '  ·  收录积分榜 P' + stats[1] : '');
          });
      }
    } catch { previous = this.previous; }
    let engineLeaders: IndyDriverRecord[] = [];
    let indyDriver: IndyDriverRecord | undefined;
    if (series === 'INDYCAR') {
      try {
        const raw = await context.resourceManager.getRawFileContent('indycar-driver-standings.json');
        const years = (JSON.parse(new util.TextDecoder().decodeToString(raw)) as IndyBoards).seasons;
        if (revision !== this.revision) { return; }
        const records = years[this.season] || [];
        if (this.kind === 'manufacturers') {
          engineLeaders = records.filter((d: IndyDriverRecord): boolean => normalized(d.engine) === normalized(this.name))
            .sort((a: IndyDriverRecord, b: IndyDriverRecord): number => a.rank - b.rank).slice(0, 3);
        } else if (this.kind === 'drivers') {
          const name = normalized(fullName(this.name));
          indyDriver = records.find((d: IndyDriverRecord): boolean => normalized(d.name) === name);
          for (const past of Object.keys(years).filter((y: string): boolean => Number(y) < year).sort().reverse()) {
            const row = years[past].find((d: IndyDriverRecord): boolean => normalized(d.name) === name);
            if (row) { previous.push(past + '  ·  P' + row.rank + '  ·  ' + row.points + ' 分' + (row.wins ? '  ·  ' + row.wins + ' 胜' : '')); }
          }
        }
      } catch { engineLeaders = this.engineLeaders; indyDriver = this.indyDriver; }
    }
    if (revision !== this.revision) { return; }
    const next: ProfileSnapshot = { members: linkedMembers(), highlights: Array.from(wins.values()),
      previous: previous, entries: entries, best: best, engineLeaders: engineLeaders, indyDriver: indyDriver };
    const hasData = !!(members.size || entries || previous.length || engineLeaders.length || indyDriver);
    if (saved && (!hasData || !complete)) { return; }
    this.show(next);
    const body = JSON.stringify(next);
    if (hasData && complete && body !== saved) {
      try { await SeriesMeetingCache.save(context, key, { body: body, fetched: started }); } catch { /* Keep the prior disk snapshot. */ }
    }
  }

  private async loadSeasonStats(context: common.Context, revision: number, series: string, year: number): Promise<void> {
    const driver = this.kind === 'drivers';
    const view = WidgetPresenter.empty({ formId: '', kind: driver ? 'driver' : 'team', theme: 'system', season: year, entityId: this.name });
    view.title = this.name;
    if (this.standing && !this.standing.pending && this.standing.position > 0) {
      view.position = this.standing.position; view.metric = String(this.standing.points);
    }
    if (series === 'F1') { view.resultSeason = year; if (driver) { view.resultDriverName = this.name; } }
    else { view.posterSeries = series === 'INDYCAR' ? 'IndyCar' : series; view.posterLabel = this.season; view.posterKind = this.kind; view.posterGroup = this.group; }
    if (series === 'WEC' && this.kind === 'teams') { view.posterEntryNumber = this.entryNumber; }
    await TeamRaceTotals.fill(context, view);
    if (revision !== this.revision) { return; }
    const stats: string[] = [];
    if ((view.wins || 0) > 0) { stats.push(view.wins + ' 分站冠军'); }
    if ((view.poles || 0) > 0) { stats.push(view.poles + ' 杆位'); }
    if ((view.podiums || 0) > 0) { stats.push(view.podiums + ' 领奖台'); }
    if (series === 'F1' && driver && (view.podiums === 0 || view.poles === 0)) {
      if ((view.pointsFinishes || 0) > 0) { stats.push(view.pointsFinishes + ' 次进入积分区'); }
      if ((view.q3Count || 0) > 0) { stats.push(view.q3Count + ' 次进入 Q3'); }
    }
    if (!stats.length && series !== 'F1' && (view.gapAhead ?? -1) >= 0) { stats.push('距前一名 ' + view.gapAhead + ' 分'); }
    this.seasonStats = stats.join('  ·  ');
  }

  build() {
    Column({ space: 8 }) {
      if (this.seasonStats) { Text(this.seasonStats).width('100%').fontFamily(Typography.strong).fontSize(14).fontColor(palette(this.dark).text) }
      if (this.engineLeaders.length) {
        Text('阵营领先车手').fontWeight(FontWeight.Bold).fontColor(palette(this.dark).text)
        ForEach(this.engineLeaders, (driver: IndyDriverRecord) => {
          Row({ space: 10 }) {
            EntityArtwork({ artworkKey: rosterArtwork('IndyCar', this.season, driver.name), fallbackText: driver.name,
              artworkSize: 42, portrait: true, dark: this.dark })
            Column({ space: 2 }) {
              Text(driver.name).fontSize(15).fontColor(palette(this.dark).text)
              if (driver.team) { Text(driver.team).fontSize(12).fontColor(palette(this.dark).secondary) }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Text('P' + driver.rank + ' · ' + driver.points + ' 分').fontSize(13).fontColor(palette(this.dark).text)
          }.width('100%')
        }, (d: IndyDriverRecord): string => d.name)
      }
      if (this.indyDriver) {
        Text([this.indyDriver.engine, this.indyDriver.starts + ' 次出赛'].join(' · '))
          .fontSize(14).fontColor(palette(this.dark).secondary)
      }
      if (this.showMembers && this.members.length) {
        Text(this.kind === 'drivers' ? '本赛季效力车队' : '本赛季参赛车手').fontWeight(FontWeight.Bold).fontFamily(Typography.strong).fontSize(18).fontColor(palette(this.dark).text)
        Column() {
        ForEach(this.members, (m: Member, index: number) => {
          Row({ space: 10 }) {
            if (this.kind === 'drivers') {
              EntityArtwork({ artworkKey: teamArtwork(this.series, Number(this.season.slice(-4)), m.name), artworkSize: 34,
                omitMissing: true, dark: this.dark })
            } else {
              EntityArtwork({ artworkKey: this.series.toUpperCase() === 'F1' ? f1DriverArtwork(Number(this.season), '', m.name) :
                rosterArtwork(this.series,this.season,m.name), fallbackText: m.name, artworkSize: 48, portrait: true, fullPortrait: true, dark: this.dark })
            }
            Column({ space: 3 }) {
              Text(m.name).fontFamily(Typography.strong).fontSize(16).fontColor(palette(this.dark).text)
              if (this.series.toUpperCase() === 'WEC' && this.kind === 'drivers' && m.link && !m.link.pending) {
                Text([m.number ? '#' + m.number : '', m.link.kind === 'manufacturers' ? m.link.name + ' 厂商榜' :
                  m.link.group + ' 车队榜'].filter((v: string): boolean => !!v).join(' · '))
                  .fontFamily(Typography.regular).fontSize(12).fontColor(palette(this.dark).secondary)
              } else if (m.number) { Text('#' + m.number).fontFamily(Typography.regular).fontSize(12).fontColor(palette(this.dark).secondary) }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            if (m.link) {
              Column({ space: 2 }) {
                Text(m.link.positionLabel || (m.link.position > 0 ? 'P' + m.link.position :
                  this.series.toUpperCase() === 'F1' && this.kind === 'drivers' && Number(this.season) < 1958 ? '当季未设车队榜' :
                  this.kind === 'drivers' ? '暂无对应榜单记录' : '排名待公布'))
                  .fontSize(m.link.position > 0 ? 17 : 12).fontFamily(Typography.strong).fontColor(palette(this.dark).text)
                if (!m.link.pending) {
                  Text((m.link.provisional ? '暂计 ' : '') + m.link.points + ' 分').fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
                }
              }.alignItems(HorizontalAlign.End)
              if (this.onLink) { Text('›').fontSize(19).fontColor(palette(this.dark).secondary) }
            }
          }.width('100%').constraintSize({ minHeight: 56 }).padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .accessibilityGroup(true).onClick(() => { if (this.series.toLowerCase() !== 'indycar' && m.link && this.onLink) { this.onLink(m.link); } })
          if (index + 1 < this.members.length) { Divider().color(palette(this.dark).line) }
        }, (m: Member): string => JSON.stringify(m))
        }.width('100%').backgroundColor(palette(this.dark).surface).borderRadius(Corners.card).clip(true)
      }
      if (this.entries) {
        Text(this.season + ' 赛季成绩档案').fontSize(18).fontFamily(Typography.strong).fontWeight(FontWeight.Bold).fontColor(palette(this.dark).text)
        Text('收录 ' + this.entries + ' 条成绩' + (this.best ? '  ·  最佳 P' + this.best : '')).fontFamily(Typography.regular).fontSize(14).fontColor(palette(this.dark).secondary)
        ForEach(this.highlights, (result: string) => {
          Text(this.kind === 'manufacturers' && this.series.toUpperCase() === 'WEC' ? result : '分站胜利  ·  ' + result)
            .fontSize(14).fontFamily(Typography.regular).fontColor(palette(this.dark).text)
        }, (result: string): string => result)
      } else if (!this.loading && !this.engineLeaders.length && !this.indyDriver && !this.members.length && !this.previous.length) {
        Text('该赛季尚未收录参赛阵容和比赛成绩').fontSize(14).fontColor(palette(this.dark).secondary)
      }
      if (this.previous.length) {
        Text('往季成绩').fontSize(18).fontFamily(Typography.strong).fontWeight(FontWeight.Bold).fontColor(palette(this.dark).text)
        ForEach(this.previous, (season: string) => {
          Text(season).fontFamily(Typography.regular).fontSize(14).fontColor(palette(this.dark).secondary)
        }, (season: string): string => season)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
