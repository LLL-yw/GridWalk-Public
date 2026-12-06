"""Print reproducible, season-by-season coverage against the shipped calendar."""
import collections
import json
from pathlib import Path

from collect import CACHE, OUT, RAW, ROOT
from junior import calendars


def audit():
    juniors = calendars()
    aliases = json.loads((RAW/'practice-weekend-aliases.json').read_bytes())
    lines=['# 历史练习赛成绩覆盖','',
           '统计范围截至 2025 赛季，FE 使用赛季结束年。每张表都保留原始计时来源。练习表数含官方单列的热身、分组或测试日练习。日报与仅恢复部分名次的表单独计数。分站覆盖表示该站可打开至少一张表。IndyCar 双赛共用的成绩只统计一张。','',
           '| 系列 | 赛季 | 有表分站 / 分站 | 单节表 | 日汇总或部分表 | 车手或车组行数 |', '|---|---|---:|---:|---:|---:|']
    missing=[]
    total={}
    for code in ('f2','f3','fe','wec','indycar'):
        totals=collections.Counter()
        for p in sorted((RAW/'offline').glob(f'series-{code}-*.json')):
            label=p.stem.removeprefix('series-'+code+'-')
            if int(label.split('-')[-1])>2025:
                continue
            if code in ('f2','f3'):
                events={r['id']:r['name'] for r in juniors[f'{code}-{label}']['rounds']
                        if not (r.get('status')=='cancelled' and 'imola' in r['name'].lower())}
            else:
                events={e['id']:e['name'] for e in json.loads(p.read_bytes())['events'] if len(e['id'].split(':'))==3}
            data=json.loads((OUT/f'{code}-{label}.json').read_bytes())
            assert data.keys()<=events.keys(), (code,label,data.keys()-events.keys())
            shared={k for k,v in aliases.items() if k in events and v in data}
            counts=collections.Counter(events=len(events),have=len(data)+len(shared),seasons=1,shared=len(shared))
            for key,sessions in data.items():
                assert len({s['source'] for s in sessions})==len(sessions)
                for session in sessions:
                    assert session['source'].startswith('https://') and session['rows']
                    group='other' if session.get('scope') in ('daily','daily-leaders','partial') else 'sessions'
                    counts[group]+=1
                    counts['rows']+=len(session['rows'])
                    assert all(r['drivers'] or r['team'] for r in session['rows'])
            totals+=counts
            lines.append(f"| {code.upper()} | {label} | {counts['have']} / {counts['events']} | {counts['sessions']} | {counts['other']} | {counts['rows']} |")
            absent=[name for eid,name in events.items() if eid not in data and eid not in shared]
            if absent:missing.append(f"- {code.upper()} {label}（{len(absent)} 站） · "+'、'.join(absent))
        total[code]=totals
    lines.extend(['','2023 年伊莫拉的 F2 和 F3 比赛周末整站取消，未计入分母。2019 年斯帕 F2 已举行练习，计入分母。IndyCar 非积分预赛共用同一赛道周末，按赛事主记录计一次。','',
                  '## 尚无可展示练习表的分站','',*missing,'',
                  '## 有分站资料但仍缺个别场次','',
                  '以下场次在 IndyCar 官方接口没有逐车成绩。其中，2016 年印第 500 第二天练习因雨取消，2015 年多伦多第二节因雨提前结束，无人完成计时圈。其余空表的原因尚待确认。'
                  '[印第 500 赛会公告](https://www.indycar.com/news/2016/05/05-17-indy-500-practice-delay) · '
                  '[多伦多练习报告](https://au.motorsport.com/indycar/news/points-leader-montoya-fastest-in-practice-1/2922279/)',''])
    issues=json.loads((CACHE/'indycar-unresolved.json').read_bytes())
    lines.extend(f"- {key} · {label} · [原始接口]({url})" for key,label,day,url,msg in issues)
    lines.extend(['','早年 IndyCar 的完整逐节目录仍有缺口。已收录的分站也可能缺节；日报保留原表公布的范围。F2 和 F3 的整周日期用于匹配分站，仅在有该节日期依据时显示具体日期。',''])
    (ROOT/'docs/GRIDWALK_PRACTICE_COVERAGE.md').write_text('\n'.join(lines),encoding='utf8')
    print(json.dumps(total))


if __name__=='__main__':
    audit()
