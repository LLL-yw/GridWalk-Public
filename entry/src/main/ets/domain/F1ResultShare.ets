import { F1ResultSnapshot, F1Results } from './F1Results';
import { F1ResultInsights } from './F1ResultInsights';
import { NameStyle } from './DisplayPreferences';
import { F1Names } from '../common/F1Names';

/** A dated published-result text, never a live result or inferred session date. */
export class F1ResultShare {
  static text(snapshot: F1ResultSnapshot, nameStyle: NameStyle = 'zh'): string {
    if (!F1Results.valid(snapshot)) { throw new Error('赛果未通过完整性校验，不能分享'); }
    const lines: string[] = [`F1 ${snapshot.season} · R${snapshot.round} · ` +
      F1Names.race(snapshot.circuitId, snapshot.raceName, nameStyle), F1Results.label(snapshot.kind), ''];
    for (const row of snapshot.rows) {
      const team = row.teamName ? F1Names.team(row.teamId, row.teamName, nameStyle) : '';
      const identity = `${F1ResultInsights.classification(row)}  ${F1Names.driver(row.driverId, row.name, nameStyle)}`;
      const detail: string[] = team ? [team] : [];
      if (snapshot.kind === 'qualifying') {
        detail.push(`Q1 ${row.q1 || '—'}`, `Q2 ${row.q2 || '—'}`, `Q3 ${row.q3 || '—'}`);
      } else {
        detail.push(`${row.points} 分`);
        if (row.status) { detail.push(F1Results.status(row.status)); }
        if (row.time) { detail.push(row.time); }
      }
      lines.push(`${identity} · ${detail.join(' · ')}`);
    }
    lines.push('', snapshot.kind === 'qualifying' ? '排位成绩不等于最终发车位；— 表示来源未提供。' :
      '本场积分，不是赛季总分；分类和状态沿用来源。', '来源已发布记录，非实时；可能后续修订。',
      `获取 UTC：${snapshot.fetchedAt}`, `来源：${snapshot.sourceUrl}`, '通过 GridWalk 分享');
    const text = lines.join('\n');
    if (text.length > 40000) { throw new Error('赛果文字过长，暂不能分享'); }
    return text;
  }
}
