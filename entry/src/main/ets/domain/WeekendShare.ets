import { SessionTime } from './SessionTime';
import { DisplaySettings } from './DisplayPreferences';
import { DisplayTime } from '../common/DisplayTime';

export interface WeekendShareSource {
  series: string;
  season: number;
  seasonLabel?: string;
  round: number;
  name: string;
  circuit: string;
  dates: string;
  demo: boolean;
  historical: boolean;
  provenance: string;
  sessions: SessionTime[];
  notes: string[];
}

/** Text for the native share sheet; never sends content to a destination. */
export class WeekendShare {
  static text(source: WeekendShareSource, timeZone: string): string {
    if (!['F1', 'F2', 'F3', 'FE', 'WEC', 'IndyCar'].includes(source.series) || !Number.isInteger(source.season) || !source.name) {
      throw new Error('周末资料不完整');
    }
    const zone = DisplaySettings.validTimeZone(timeZone) ? timeZone : '';
    const lines: string[] = [`GridWalk · ${source.series} · ${source.seasonLabel || source.season} · ${source.name}`,
      source.demo ? '演示数据（虚构），仅供体验' : source.round > 0 ? `${source.series} 第 ${source.round} 站` : '', source.circuit];
    if (source.dates) { lines.push(`周末日期：${source.dates}（赛场日期）`); }
    lines.push(`场次时间：${DisplayTime.zoneLabel(zone)}`);
    const ordered = source.sessions.slice().sort((left: SessionTime, right: SessionTime): number => {
      const a = Date.parse(left.startAtUtc); const b = Date.parse(right.startAtUtc);
      return (Number.isFinite(a) ? a : Number.POSITIVE_INFINITY) - (Number.isFinite(b) ? b : Number.POSITIVE_INFINITY);
    });
    for (const session of ordered) {
      lines.push(`${session.label}${session.cancelled ? '（已取消）' : ''} · ${DisplayTime.format(session.startAtUtc, zone)}`);
    }
    if (ordered.length === 0) { lines.push('具体场次时间尚未收录'); }
    lines.push(source.historical ? '历史公布的计划时间，不代表实际发车或完赛。' : '计划时间可能调整，请核对官方赛程。');
    for (const note of source.notes) { lines.push(note); }
    if (source.provenance) { lines.push(`来源：${source.provenance}`); }
    return lines.filter((line: string): boolean => line.length > 0).join('\n');
  }
}
