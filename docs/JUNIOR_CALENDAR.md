# F2 / F3 官方赛历

初次核验 2026-10-15；2026 场次与时区于 2026-11-05 扩充，2025 FIA 历史计划场次于 2026-11-06 补齐。随应用打包的本地赛历，不宣称联网自动同步或实时比赛状态。每个赛季和赛站保留官方来源链接及核验日期。

| 系列 | 赛季 | 站数 | 核验来源 |
| --- | --- | --- | --- |
| F2 | 2025 | 14 | [F2 官方 2025 赛历公告](https://www.fiaformula2.com/en/latest/article/fia-formula-2-championship-2025-season-calendar-announced.1k1Tt8pRgXybgf51dubDOZ)；[FIA 对应公告](https://www.fia.com/news/fia-formula-2-championship-2025-season-calendar-announced) |
| F3 | 2025 | 10 | [F3 官方 2025 赛历公告](https://www.fiaformula3.com/en/latest/article/2025-fia-formula-3-calendar-announced.2eWwXxDwcGbYeJkcipd19x) |
| F2 | 2026 | 14 | [F2 当前官方赛历的逐站列表](https://www.fiaformula2.com/en/racing/2026) |
| F3 | 2026 | 9 | [F3 当前官方赛历的逐站列表](https://www.fiaformula3.com/en/racing/2026) |

2025 年度旧赛站页本次返回 404，现改用 [FIA F2 2025 文档](https://www.fia.com/documents/championships/formula-2-championship-44/season/season-2025-2071) 和 [FIA F3 2025 文档](https://www.fia.com/documents/championships/fia-formula-3-championship-1012/season/season-2025-2071) 的赛程表及 VISA 附件：F2 57 场、F3 42 场，完整保留原年份时间；这些是历史公布计划，不等同实际发车或完赛。具体来源与修订方法见 [2025 档案核验](JUNIOR_TIMETABLE_2025.md)。

## 已处理的 2026 变更

- F2 的 [Sakhir / Jeddah 4 月赛事取消公告](https://www.fiaformula2.com/en/latest/article/rounds-in-sakhir-and-jeddah-will-not-take-place-in-april.2bA2bm7hkr8S3EGOTQ2DJ8)，以及 [Miami / Montréal 加入公告](https://www.fia.com/news/miami-and-montreal-host-fia-formula-2-championship-rounds-2026)：第 2 / 3 站为迈阿密和加拿大，仍有 14 站。
- F3 的 [Sakhir 取消公告](https://www.fiaformula3.com/en/latest/article/round-in-sakhir-will-not-take-place-in-april.7eBAUIEw1Eig2Dd6J0gACt)：逐站列表为 9 站。官方赛历页简介仍写 10 站，未采用这段过时简介。
- F3 [Madrid 加场公告](https://www.fiaformula3.com/en/latest/article/fia-formula-3-to-hold-official-tests-at-madring-in-august-as-the-2026-f3-season-finale-expands-with-additional-feature-race.1VGQYdEuNMGEGVM51PyEDH)：保留两次排位、冲刺赛和两场主赛。
- F2 [Baku 加场公告](https://www.fiaformula2.com/en/latest/article/fia-formula-2-announce-supersized-baku-round.5ixzvM3F663c6zjTWZHLDX)：保留两次排位、冲刺赛和两场主赛；周末为 9 月 24–26 日（周四到周六）。

## 日期、时区与缺失数据

`startDate` / `endDate` 是赛场当地的日历日期，不能作为北京时间的零点或倒计时。2026 场次在官方 UTC、赛场本地时刻与 `gmtOffset` 相互一致时收录；2025 以 FIA 文件中的当地计划时刻按赛场 IANA 时区转换，并逐场反向核对日期和时刻。没有时刻的站使用 `sessions=[]`，界面应写“未收录场次时刻”，不写“官方尚未发布”。

初次只完整收录以下两个特殊周末；2026-11-05 已扩充为 2026 全部 23 站、99 场，并保留下面的特殊周末交叉来源：

| 站 | 官方赛站页 | 对照核验 |
| --- | --- | --- |
| F3 2026 Madrid | [官方日程](https://www.fiaformula3.com/en/racing/2026/madrid) | [官方观赛说明](https://www.fiaformula3.com/en/latest/article/how-to-watch-round-9-in-madrid-tv-session-times-and-more.1mUXGgZKKVoUJMfzYQh6QN) 的练习当地 09:55；原始赛程字段 `Europe/Madrid` / `+02:00`，换算为 `07:55Z`，与 JSON-LD 一致 |
| F2 2026 Baku | [官方日程](https://www.fiaformula2.com/en/racing/2026/baku) | [官方观赛说明](https://www.fiaformula2.com/en/latest/article/how-to-watch-round-12-in-baku-tv-session-times-and-more.5pVVVALjr3uo9hiwPWcNv6) 的练习当地 10:00；原始赛程字段 `Asia/Baku` / `+04:00`，换算为 `06:00Z`，与 JSON-LD 一致 |

官网 JSON-LD 把多场比赛统一命名为 `Race` 并重复使用 ID，也把两次排位统一命名为 `Qualifying`。提取工具依据结构化日程中的 `shortName` 和带偏移本地时间，再与 JSON-LD 的 UTC 逐场比对，避免漏掉第二场主赛或生成重复 ID。

四个赛季共 47 站、198 个已核验的计划场次。2026 分组排位和摩纳哥标题日期差异的处理、逐站来源哈希及验证范围见 [2026 扩展](JUNIOR_CALENDAR_EXPANSION_2026-11-05.md)，2025 年度修订与异常场次见 [历史档案](JUNIOR_TIMETABLE_2025.md)。F2 / F3 不复用 F1 积分数据或赛历。赛道使用现有 `CircuitCatalog` 的精确 ID；未知年份返回 `undefined`。

## 维护与验证

- `tools/junior-calendar/calendar-source.json`：人工核验后的事实清单，包括变更公告来源；审核后才更新。
- `tools/junior-calendar/session-verification-2026-11-05.json`：本轮 23 站来源、SHA256、时区和覆盖清单；不作为运行时获取时间。
- `tools/junior-calendar/timetable-2025-source.json`：2025 的 24 站计划场次、18 份源文件哈希、页码及官方异常说明来源。
- `node tools/junior-calendar/import-timetables.cjs --check`：核对 2025 事实、当地 / UTC 时刻、来源、分组排位及完整性；不联网，不修改 2026。
- `node tools/junior-calendar/fetch-sessions.cjs`：可选的维护工具，从官方页面生成 `.cache/junior/candidate-calendar.json`，不会覆盖事实清单或直接更新 App。未来官网结构变化、日期变化、无明确时区或时刻冲突时中止。
- `node tools/junior-calendar/generate.cjs`：从事实清单生成 `JuniorCalendar.ets`，无需网络。
- `node tools/junior-calendar/generate.cjs --check`：检查生成文件一致性。
- `node --test tests/junior-calendar.test.cjs`：校验真实站数、取消与新增站、跨月 / 周四周末、两场主赛、时区矛盾拒绝、赛道覆盖、深层数据独立和未知年份语义。

`JuniorCalendar.getSeason(series, season)` 每次返回独立的赛季、赛站、场次对象，界面修改不会污染其他页面或下次读取。核验日期是静态资料日期，不冒充用户最近同步时间。
