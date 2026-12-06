import { ClassificationEntry, ClassificationRow, ResultCompetitor } from './ClassificationRow';
import { f1DriverArtwork, rosterArtwork } from '../data/RosterArtwork';
import { teamArtwork } from '../data/TeamArtwork';
import { classificationTiming, TimingInput, TimingKind, TimingDisplay } from '../domain/ClassificationTiming';
import { Typography } from '../common/Typography';
import { palette } from '../common/Theme';
import { RaceDriverPoints, SeriesClassificationRow } from '../domain/SeriesMeeting';
@Component
export struct SeriesResultRows {
  @StorageLink('appFontScale') fontScale: number = 1;
  @Prop series: string = '';
  @Prop season: string = '';
  @Prop juniorPole: string = '';
  @Prop provisionalGrid: boolean = false;
  @Prop showRaceLaps: boolean = false;
  @Prop timingKind: TimingKind = 'race';
  @Prop sprintQualifying: boolean = false;
  @Prop qualifying: boolean = false;
  @State session: string = 'race';
  @Prop qualifyingRows: SeriesClassificationRow[] = [];
  @Prop rows: SeriesClassificationRow[] = [];
  @Prop dark: boolean = true;
  @State selectedClass: string = '';

  aboutToAppear(): void {
    if (this.qualifying || (!this.rows.length && this.qualifyingRows.length)) { this.session = 'qualifying'; }
  }

  private classes(): string[] {
    const rows = this.session === 'qualifying' && !this.qualifying && this.qualifyingRows.length ?
      this.qualifyingRows : this.rows;
    return Array.from(new Set(rows.map((row: SeriesClassificationRow): string => row.className || '总成绩')));
  }

  private visibleRows(filterClass: boolean = true): SeriesClassificationRow[] {
    if (this.session === 'qualifying') {
      if (this.qualifying || this.qualifyingRows.length > 0) {
        return (this.qualifying ? this.rows : this.qualifyingRows).filter((row: SeriesClassificationRow): boolean =>
          !filterClass || !this.selectedClass || (row.className || '总成绩') === this.selectedClass);
      }
      return this.rows.filter((row: SeriesClassificationRow): boolean => (row.duelPoints || 0) + (row.polePoints || 0) > 0)
        .sort((a: SeriesClassificationRow, b: SeriesClassificationRow): number =>
          (b.duelPoints || 0) + (b.polePoints || 0) - (a.duelPoints || 0) - (a.polePoints || 0));
    }
    const rows = this.rows.filter((row: SeriesClassificationRow): boolean =>
      !filterClass || !this.selectedClass || (row.className || '总成绩') === this.selectedClass);
    if (this.session === 'grid') {
      rows.sort((a: SeriesClassificationRow, b: SeriesClassificationRow): number =>
        (Number(a.grid) || 9999) - (Number(b.grid) || 9999));
    }
    return rows;
  }

  private presentedRows(): ClassificationEntry[] {
    const rows = this.visibleRows(false);
    const qualifying = this.session === 'qualifying';
    const kind: TimingKind = qualifying ? 'lap' : this.timingKind;
    const inputs = rows.map((r: SeriesClassificationRow): TimingInput => {
      const timing: TimingInput = { position: r.positionText || r.position, time: r.time, gap: r.gap, laps: r.laps, status: r.result };
      if (qualifying && (r.q1 || r.q2 || r.q3)) {
        const q = this.sprintQualifying ? 'SQ' : 'Q';
        timing.stages = [r.q1 || '', r.q2 || '', r.q3 || ''];
        timing.stageLabels = [q + '1', q + '2', q + '3'];
      } else if (qualifying && r.superPole) {
        timing.stages = [r.groupTime || '', r.superPole];
        timing.stageLabels = ['小组', '超级杆位'];
        timing.group = r.group;
      } else if (qualifying && (r.groupTime || r.quarter || r.semi || r.final)) {
        timing.stages = [r.groupTime || '', r.quarter || '', r.semi || '', r.final || ''];
        timing.stageLabels = ['小组', '八强', '半决赛', '决赛'];
        timing.group = r.group;
      }
      return timing;
    });
    const clocks = classificationTiming(inputs, kind);
    return rows.map((row: SeriesClassificationRow, index: number): ClassificationEntry =>
      this.entry(row, clocks[index], inputs[index])).filter((_entry: ClassificationEntry, index: number): boolean =>
        !this.selectedClass || (rows[index].className || '总成绩') === this.selectedClass);
  }

  private entry(row: SeriesClassificationRow, clock: TimingDisplay, input: TimingInput): ClassificationEntry {
    const details: string[] = [];
    if (this.session === 'race') {
      const metrics: string[] = [];
      if (row.result && !/^(classified|finished|ok|\d+\s*(laps?|圈))$/i.test(row.result.trim())) { metrics.push(row.result); }
      if (this.showRaceLaps && row.laps !== null) { metrics.push(`${row.laps} 圈`); }
      if (row.roundPoints !== undefined) {
        metrics.push(`本站 ${row.roundPoints} 分`);
        const scores: string[] = [`正赛 ${row.points}`];
        if (row.duelPoints) { scores.push(`排位决斗 +${row.duelPoints}`); }
        if (row.polePoints) { scores.push(`杆位 +${row.polePoints}`); }
        if (row.fastestLapPoints) { scores.push(`最快圈 +${row.fastestLapPoints}`); }
        if (row.bonusPoints) { scores.push(`奖励 +${row.bonusPoints}`); }
        if (row.otherPoints) { scores.push(`其他调整 ${row.otherPoints}`); }
        details.push(scores.join(' · '));
      } else if (row.pointsPublished || row.points > 0) { metrics.push(this.series.toLowerCase() === 'fe' ? `正赛 ${row.points} 分` : `${row.points} 分`); }
      if (metrics.length) { details.push(metrics.join(' · ')); }
      (row.driverPoints || []).forEach((score: RaceDriverPoints) => details.push(`${score.name} · ${score.points} 分`));
    }
    if (this.session === 'qualifying') {
      const stages: string[] = [];
      if (row.group) { stages.push(row.group + ' 组'); }
      if (stages.length) { details.push(stages.join(' · ')); }
      if (row.duelPoints) { details.push(`排位决斗 +${row.duelPoints} 分`); }
      if (row.polePoints) { details.push(`杆位 +${row.polePoints} 分`); }
      else if (this.juniorPole && row.number === this.juniorPole) { details.push('主赛杆位 +2 分' + (this.provisionalGrid ? '（暂计）' : '')); }
    }
    return { position: this.session === 'qualifying' && !this.qualifying && !this.qualifyingRows.length ? '—' : this.session === 'grid' ? row.grid || '—' : row.positionText || (row.position > 0 ? row.position.toString() : '—'),
      competitors: row.drivers.map((name: string): ResultCompetitor => ({
        name: name, artwork: this.series === 'F1' ? f1DriverArtwork(Number(this.season), row.driverId || '', name) : rosterArtwork(this.series, this.season, name), fallback: '', portrait: true })),
      teamMark: this.series === 'WEC' ? '' : teamArtwork(this.series, Number(this.season.slice(-4)), row.team),
      subtitle: [row.number ? '#' + row.number : '', row.team, row.className].filter((s: string): boolean => !!s).join(' · '),
      timing: this.session === 'grid' || input.stages ? '' : clock.clock, details: details,
      gaps: this.session === 'grid' || (this.session === 'qualifying' && !this.qualifying && !this.qualifyingRows.length) ? undefined : clock.gaps,
      qualifying: input.stages || [], stageLabels: input.stageLabels, stageGaps: clock.stages };
  }

  @Builder
  private sessionButton(label: string, session: string) {
    Button(label).fontSize(14).fontFamily(Typography.regular)
      .height(Math.max(44, 24 * this.fontScale + 12)).margin({ right: 6, bottom: 4 })
      .backgroundColor(this.session === session ? palette(this.dark).elevated : Color.Transparent)
      .fontColor(this.session === session ? palette(this.dark).text : palette(this.dark).secondary)
      .accessibilitySelected(this.session === session).onClick(() => {
        this.session = session;
        if (this.selectedClass && !this.classes().includes(this.selectedClass)) { this.selectedClass = ''; }
      })
  }

  @Builder
  private filters() {
    Column({ space: 6 }) {
      if (!this.qualifying && (this.qualifyingRows.length || this.rows.some((row: SeriesClassificationRow): boolean =>
        !!row.grid || !!row.polePoints || !!row.duelPoints))) {
        Flex({ wrap: FlexWrap.Wrap }) {
          if (this.rows.length > 0) {
            this.sessionButton('比赛结果', 'race')
          }
          if (this.qualifyingRows.length || this.rows.some((row: SeriesClassificationRow): boolean => !!row.polePoints || !!row.duelPoints)) {
            this.sessionButton(this.qualifyingRows.length ? '排位赛' : '排位积分', 'qualifying')
          }
          if (this.rows.some((row: SeriesClassificationRow): boolean => !!row.grid)) {
            this.sessionButton('发车顺序', 'grid')
          }
        }
      }
      if (this.session === 'qualifying' && this.series === 'FE' && this.season === '2026-2027') {
        Text('晋级八强得 1 分，每赢一轮再得 1 分，杆位另奖 1 分。实际得分以官方裁定为准。')
          .fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
      }
      if (this.classes().length > 1) {
        Flex({ wrap: FlexWrap.Wrap }) {
          Button('全部').height(Math.max(44, 24 * this.fontScale + 12)).fontSize(14)
            .fontFamily(Typography.regular).margin({ right: 6, bottom: 4 })
            .backgroundColor(!this.selectedClass ? palette(this.dark).elevated : Color.Transparent)
            .fontColor(palette(this.dark).text).accessibilitySelected(!this.selectedClass)
            .onClick(() => { this.selectedClass = ''; })
          ForEach(this.classes(), (name: string) => {
            Button(name).height(Math.max(44, 24 * this.fontScale + 12)).fontSize(14)
              .fontFamily(Typography.regular).margin({ right: 6, bottom: 4 })
              .accessibilitySelected(this.selectedClass === name)
              .backgroundColor(this.selectedClass === name ? palette(this.dark).elevated : Color.Transparent)
              .fontColor(palette(this.dark).text)
              .onClick(() => { this.selectedClass = name; })
          }, (name: string) => name)
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    List({ space: 6 }) {
      ListItem() { this.filters() }
      Repeat<ClassificationEntry>(this.presentedRows())
        .each((entry: RepeatItem<ClassificationEntry>) => {
          ListItem() { ClassificationRow({ entry: entry.item, dark: this.dark }) }
        })
        .key((row: ClassificationEntry, index: number): string => this.session + ':' + index + ':' + JSON.stringify(row))
        .virtualScroll()
    }.width('100%').height('100%').cachedCount(2).padding({ left: 12, right: 12, bottom: 8 })
  }
}
