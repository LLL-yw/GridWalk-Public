# F2 / F3 积分榜

2026 联网积分初次实现：2026-10-25；2025 FIA 年终档案补齐：2026-11-06（北京时间）。

赛季页的 F1 / F2 / F3 现在共用“赛程、车手、车队”入口与积分榜样式。积分表使用一个完整列表容器，配合领跑者摘要、距榜首分差、名称或缩写搜索及深浅主题；F1 保留对应年份的照片、Logo 与详情入口。F2 / F3 使用官方姓名与缩写，未将 F1 制服或 Logo 套用到其他系列。

## 数据与刷新

2026 年首屏可直接读取随包核验快照：F2 截至第 12 站，23 位车手 / 11 支车队；F3 截至第 9 站，34 位车手 / 10 支车队。它们是获取时的已公布赛季积分，不是比赛直播。正式排名、并列积分及小数积分均按官方发布值保留；例如 F3 原表的末位名次为 35，应用不重新编号。

官方来源：

- [F2 2026 车手积分](https://www.fiaformula2.com/en/standings/2026/drivers)
- [F2 2026 车队积分](https://www.fiaformula2.com/en/standings/2026/teams)
- [F3 2026 车手积分](https://www.fiaformula3.com/en/standings/2026/drivers)
- [F3 2026 车队积分](https://www.fiaformula3.com/en/standings/2026/teams)

刷新使用 HarmonyOS 原生 HTTP，读取官网 HTML 内嵌的结构化 JSON，不执行官网脚本。请求使用明确的年份及系列，不调用 current；原生传输复用已有的有界超时、排队与资源释放实现。两张榜单在同一次操作中获取，检查路由、系列、实体 ID、官方排名、积分类型、人数范围和逐场数据覆盖。若两表截至站次或场次覆盖不同，拒绝本次刷新。

车队积分直接读取车队榜的总分，不以车手分数求和。网站在年度中换人时，车手榜可能比当前发车阵容更长。

成功后将两类榜单合成一条记录持久化，才替换页面数据；网络错误、官网改版、空表或保存失败会保留原显示。重复刷新合并为同一操作；异步结果只更新其发起时对应的页面，快速切换系列或年份不会把旧请求的结果放到新页面。

2026-11-06 晚将运行时持久化改为 `harf1.db` 中新增的 `JUNIOR_STANDINGS` 表。App 和卡片扩展独立打开相同数据库，使用隔离事务读取旧站次并提交同一 JSON 中的车手 / 车队榜；失败回滚，拒绝较早站次，保留同站官方修订及设备时钟回拨后的有效结果。锁定采用有界重试，初始化失败可再次尝试。

旧偏好 `harf1_junior_standings` 的 `F2_2026` 等键仅作为只读迁移源，不删除或改写。新的共享记录是后续权威缓存，不修改 F1 的当前数据源、快照或关注。App 缓存不可用时可显示明确标记的随包积分；2026 积分卡必须使用已持久化缓存，2025 积分卡直接使用只读 FIA 终榜，不将随包积分假称刚同步。首次浏览不自动联网，手动刷新成功后更新该系列 / 年份的积分卡。最新验证边界见 [接续开发](CONTINUATION_2026-11-06.md)。

## 2025 年终档案

当前官网的 2025 页面曾返回空表，11 月 6 日改用以下 FIA 官方终站积分文件补齐。FIA 网站中另一套 HTML 历史积分页可能停留在赛季中途，因此没有把其较新网页读取时间当作年终数据依据。

| 系列 | 官方车手文件 | 官方车队文件 | 完整档案 |
| --- | --- | --- | --- |
| F2 2025 | [Yas Marina Drivers](https://www.fia.com/sites/default/files/2025_24_uae_f2_r2_timing_driverschampionship_v01.pdf) | [Yas Marina Teams](https://www.fia.com/sites/default/files/2025_24_uae_f2_r2_timing_teamschampionship_v01.pdf) | 14 站，27 位 / 11 队；L. FORNAROLI 211，Invicta Racing 316 |
| F3 2025 | [Monza Drivers](https://www.fia.com/system/files/decision-document/2025_monza_event_-_f3_driver_championship_-_monza_2025.pdf) | [Monza Teams](https://www.fia.com/system/files/decision-document/2025_monza_event_-_f3_team_championship_-_monza_2025.pdf) | 10 站，37 位 / 10 队；R. CAMARA 166，Campos Racing 314 |

只提取官方名次、姓名和总分，逐页渲染检查排名与 TOTAL 列，并验证车手 / 车队总分合计一致；后者用于检出漏行，不作为车队分数的来源。换行的 T. INTHRAPHUVASAK 正确合并。姓名保留文件本来的缩写，使用中性色和缩写图块，不套用 2026 照片或车队配色。

UI 显示“FIA 年终积分”和静态核验日，并提供官方文件入口；不显示“刚刚获取”或无效的联网刷新按钮。档案直接读随包资料，较新的赛季中途缓存不能覆盖终榜，修改源文档时需重新核验打包。来源类型、终站站次与两个文档 URL 都有独立校验。当前源文件打开与新档案页面尚无本轮设备 UI 验证。

## 逐站累计积分

积分走势档案覆盖 F2 2017–2026 的 122 个周末和 F3 2019–2026 的 71 个周末。2026 档案截至 F2 巴库、F3 马德里。每站汇总同一周末所有计分场次，保留杆位、最快圈及小数积分。历史成绩表可以识别首秀的车手，其首秀之前留空，参赛零分显示为 0。

2017–2024 从各季维基百科的比赛成绩、杆位标记、最快圈标记及该年积分规则复算。2019 斯帕 F2 的两场比赛取消，但排位杆位的 4 分照计。2023 伊莫拉整个周末取消，两个系列均跳过该站。2024 蒙扎 F2 冲刺赛并列第八的两人各得 0.5 分。所有人员、车队的最终累计均对照赛季榜，2017 ART 的 226 分已对照 FIA 终站车队表纠正。F2 2017、2018 与 F3 2023、2024 的全部逐站数值又分别与 FIA 积分矩阵交叉核验。[2017 FIA 车队年终积分](https://www.fia.com/sites/default/files/2017_20_uae_f2_r2_timing_teamschampionship_v01.pdf)

2025 直接从上列四份 FIA 文件的每回合积分列提取，下载件须与归档 SHA-256 相符。2026 使用积分页面快照中的每站得分。每份档案写入前都会独立验证每位车手、每支车队的逐站合计及分站数量。

安装 Python 依赖 `beautifulsoup4` 与 `pdfplumber`，运行 `python tools/points-trends/juniors.py` 生成档案，添加 `--check` 可与当前随包 JSON 比较。脚本默认读取或下载到 `.cache/junior-date-sources` 和 `.cache/standings-2025`，已有缓存也可通过 `--articles`、`--pdfs-2025` 指定。

## 快照维护

`tools/junior-standings/standings-source.json` 保存标准化事实、来源 URL、获取时刻及原始 HTML 的 SHA-256。`tests/fixtures/junior-standings/` 保存本轮官方结构化榜单的最小测试材料，不含页面脚本与图片。

`archive-2025-source.json` 保存 2025 终榜事实和四份文档 SHA256；`import-archive.cjs` 从已人工检查的左侧总分列文本导入，拒绝缺行、错序、未知文本或总分合计不一致。原 PDF 和渲染仅在 `.cache/standings-2025`，不打包到 App。`generate.cjs` 始终合并独立档案，更新 2026 网页快照不会抹掉 2025 年终记录。

将四个官方页面另行保存为 `f2-2026-drivers.html`、`f2-2026-teams.html`、`f3-2026-drivers.html`、`f3-2026-teams.html` 后，用应用同一解析器生成候选快照，核对差异再提交：

```powershell
node tools/junior-standings/generate.cjs .cache/junior-standings
node --test tests/junior-standings.test.cjs
```

仅从已审阅事实重新生成 ArkTS 文件：

```powershell
node tools/junior-standings/generate.cjs
```

原始页面与下载缓存留在 `.cache`，不随源码提交。随包数据并非定时更新；后续用户成功刷新的版本存储在本机。F2/F3 已有独立的周末时间卡；积分卡、分站成绩和车手照片资源仍未增加。
