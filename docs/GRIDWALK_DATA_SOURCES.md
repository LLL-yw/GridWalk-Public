# GridWalk 数据源、接口和交接

更新于 2026-11-21。隐私、全赛季和区域成绩已整合到 master，历史档案见 [历史数据](CHAMPIONSHIP_HISTORY.md)。

六个系列的历史定妆照随包提供。各赛季已覆盖人数、完整名单和图片出处见[历史赛季车手定妆照](HISTORICAL_DRIVER_PORTRAITS.md)。

车手统计保留原表中的显示名。积分榜和计时表有时分别使用全名、首字母、译名或旧拼写。比对时结合当季名单，并保留既有收藏 ID。青年系列的两组首字母互相对应时，还须有共同的完整姓名词。例如，2025 年 F2 的 S. Montoya 和 M. Stenshorne 各算各的成绩。2019 年 F3 的 Hon Chio 和 Charles 则是同一位 Leong。[F3 赛季公告](https://www.fiaformula3.com/en/latest/article/leong-joins-jenzer-motorsport-for-season-finale.28zpO9CcoQ2tFnKJAVuL3X)

FIA 的早期 Formula E 积分表用等号表示与上一位并列。赛季总榜和逐站积分走势都按同一张表核对名次和总分。2014–2015 赛季的 Scott Speed 和 Karun Chandhok 均为 18 分，2015–2016 赛季的 Simona De Silvestro 为 4 分。[FIA 2014–2015 积分表](https://www.fia.com/events/formula-e-championship/season-2014-2015/standings) · [FIA 2015–2016 积分表](https://www.fia.com/events/formula-e-championship/season-2015-2016/standings)

## 正式服的采集周期与跨年归档

赛季接口和后台采集按 UTC 赛历使用同一套时效规则，客户端可以读取响应头 `X-GridWalk-TTL`。采集周期按上游发布窗口切换。

| 数据 | 已到场次开始时间，等待正式成绩 | 临近比赛或赛后修订 | 休赛及历史 |
| --- | --- | --- | --- |
| F2、F3、FE、IndyCar、WEC 赛季成绩 | 每 450 秒检查，TTL 900 秒 | 周末等待下场、赛前一周和赛后修订期每小时 | 两站间一般每 6 小时，当季已收官超过两周后每天，往季通常每 7 天 |
| F1 官方成绩索引 | 每 5 分钟检查该轮，练习、冲刺、排位与正赛分别识别 | 周末场次之间和赛后两周内每小时 | 长间隔每 6 小时，赛前或收官后每天 |
| 分站时刻 | 前后一周每小时 | 前后一周每小时 | 间隔期每 6 小时，收官或距开赛超过一个月每天 |

有核实的 UTC 发车时刻时，通知采集器会在场次开始时唤醒。收到正式成绩后回到低频复查。暂定成绩、取消场次、只有日期的赛历都有单独处理。若连续 36 小时仍未发布正式成绩，转入低频修订采集。该窗口也覆盖 24 小时耐力赛。

赛季未知时继续探测。按结束年识别 FE 跨年赛季，Indy 500 的提前练习另留 18 天窗口。每个系列的通知采集仍以来源给出的下一次检查时刻、失败退避及官方确认的状态为准。低权限服务 `gridwalk-session-dispatch.service` 根据 SQLite 中八条独立检查流启动所需进程。可用 `journalctl -u gridwalk-session-dispatch` 查看错误，原有六个实例服务仍可单独运行。

F2、F3 遇到随包目录尚未收录的新赛季，会从各自官网识别分站、轮次和日期，再用分站页的本地时刻、赛道时区与官方 UTC 时刻交叉核对。未开赛、来源暂不可用或只返回残表时保留已有结果。新赛季赛历与场次存入服务器现有 SQLite；已在举办期采集的范围跨年后继续通过同一个增量接口下发。先前随包历史维持逐项确认修订，人工校订和明确撤销优先。[F2 官方赛历](https://www.fiaformula2.com/en/racing/2026) · [F3 官方赛历](https://www.fiaformula3.com/en/racing/2026)

## 所有者已经定下的事

- 应用一直免费：没有广告，没有付费功能。
- 因此 Jolpica 的 CC BY-NC-SA 可以继续用。署名保留在现有 Jolpica 来源文字里。
- 所有者知道 Formula E、IndyCar、WEC 官方条款限制再分发，仍然要求接入公开成绩，并接受下架风险。
- 权利人投诉时，用下面的开关立刻退回 Wikidata，不要先改代码。
- 照片版权所有者认为不是问题。不要为了版权改照片或队徽。
- 签名和真机安装已经由所有者完成。DevEco 编译和真机点选仍由所有者做，云端 agent 跑不了 ArkTS 编译。
- 隐私政策正文已经写在华为「标准化隐私声明托管」里。应用内查询和联网门禁已接入页面、卡片与历史数据请求。

## 现在这条链路

```
Index / RacingArchiveView / SeriesMeetingView
        |  HTTPS JSON
        v
https://api.leiyiwei.com     backend/cache_service.py
        |  按赛事和赛季返回 fresh/stale，过期时仍提供正文
        +--> Jolpica          https://api.jolpi.ca/ergast/f1/...
        +--> F2/F3 官网积分    https://www.fiaformula2.com / fiaformula3.com
        +--> F2/F3 逐场赛果    FIA 分站网页成绩表及历史索引
        +--> FE 分站赛果       FIA Formula E 计时 CSV
        +--> IndyCar 公开 JSON https://www.indycar.com/api/results/...
        +--> WEC 公开清单和 CSV https://files.alkamelcloud.com/wec/...
        +--> 上面三者失败或被关闭时
             Wikidata SPARQL  https://query.wikidata.org/sparql   CC0
```

应用常量 `GRIDWALK_BACKEND_ORIGIN` 和公共 HTTP 请求实现在 `entry/src/main/ets/data/GridWalkHttp.ets`。页面、卡片和历史档案从后端获取数据。

## 模块

| 路径 | 职责 |
| --- | --- |
| `entry/src/main/ets/entryability/EntryAbility.ets` | UIAbility 启动、窗口、前后台 |
| `entry/src/main/ets/pages/Index.ets` | 六个系列的主页面。F1 用仓库快照；WEC/FE/IndyCar 走 `RacingArchiveView` |
| `entry/src/main/ets/components/RacingArchiveView.ets` | 区域系列三个页签：随包 2027 赛历、应用内赛果、随包积分节选 |
| `entry/src/main/ets/components/SeriesMeetingView.ets` | 年份条、分站列表、页内名次、积分榜、来源署名 |
| `entry/src/main/ets/data/SeriesMeetingClient.ets` | 请求 `/series/{code}/{year}`。联网前查询 `PrivacyAccess.networkAllowed()` |
| `entry/src/main/ets/domain/SeriesMeeting.ets` | 校验后端 JSON，组别名和状态文案 |
| `entry/src/main/ets/data/JolpicaDataSource.ets` | F1 HTTP。后端缓存不是 fresh 时仍收正文，并在来源里写「数据可能不是最新」 |
| `entry/src/main/ets/data/F1Repository.ets` / `F1Store.ets` | F1 快照内存和本地库 |
| `entry/src/main/ets/forms/F1FormAbility.ets` | 卡片按赛季恢复配置，无关注时使用榜首 |
| `backend/cache_service.py`、`backend/cache_policy.py` | WSGI 与采集器共用赛季时效策略。采集缓存返回 `X-GridWalk-Cache`、`X-GridWalk-Fetched-At`、`X-GridWalk-Age`、`X-GridWalk-TTL` |
| `backend/upstream.py` | 只访问允许的 HTTPS 主机 |
| `backend/series_official.py` | FE / IndyCar / WEC 的公开接口和规范化 |
| `backend/series_meetings.py` | 年份窗口、Wikidata 回退、先试官方源 |
| `entry/src/main/ets/data/RacingArchive.ets` | 随包的六系列赛历和积分节选，不联网 |

## 共用赛会 JSON

`GET /series/{f2|f3|fe|indycar|wec}/{year}` 返回赛历和赛果。F2/F3 在「赛季 → 赛历」中展示，冲刺赛和多场主赛各有一条成绩记录。已采集的赛果读取服务器 SQLite，未采集的赛季进入后台队列。

F2 2017–2024 与 F3 2019–2024 的历史赛历覆盖 150 个分站。服务端和随包赛历共用 `backend/junior-calendar-dates.json`。分站保留 FIA 周末日期，`raceSchedule` 按场次列出维基赛季表核对的比赛日和赛道当地的计划发车时间。307 条场次均有时间表链接。优先使用 FIA、F1 和锦标赛发布的时间表，其余采用 Motorsport-Magazin 分场赛历，按比赛日将德国时间换算为赛道当地时间。取消场次不补发车时间。排位、练习和实际绿灯时刻不在这组数据范围内。

| 字段 | 含义 |
| --- | --- |
| `series` | `f2` / `f3` / `fe` / `indycar` / `wec` |
| `season` | 公历年。Formula E 赛季跨年，这里用比赛日或锦标赛名称里的年份，不是「2025–26」这种季名 |
| `source` | 实际打到的上游 |
| `attribution` | 页面底部小字，例如 `data: Formula E` |
| `license` | `official-public-results-free-app` 或 Wikidata 的 `CC0` |
| `coverage` | 这份数据覆盖到哪一层 |
| `gap` | 仍然缺什么，页面直接显示 |
| `events[].id` | IndyCar 用 EventID，WEC 用赛站目录名，FE 用 FIA 计时目录的轮次，F2/F3 用 FIA 路径的分站及场次，Wikidata 用 Q 号 |
| `events[].status` | `scheduled` / `completed` / `cancelled`。改期 `rescheduled` 只有上游明确给出时才出现 |
| `events[].sessions[]` | 目前至少有一场正赛 |
| `events[].classification[]` | `position` 名次，`number` 车号，`drivers` 车手或车组，`team` 车队，`className` 组别，`laps` 圈数，`gap` 差距或总时间，`points` 本场积分，`grid` 发车位，`result` 完赛或退赛原因 |
| `standings[]` | `table` 为 `drivers` 或 `teams`。`className` 空表示总榜。WEC 赛会积分榜仍缺，因为公开清单里是 PDF |

空列表是正常状态，不要用别的年份或演示数据填上。

## 各系列

### Formula E

App 按赛季序号请求 `/series/fe/season-9`，选择器显示 `2022-2023`。第 10 季对应 `2023-2024`。响应的 `seasonNumber` 是 FE 序号，`season` 是结束年份，`label` 是跨年标签。旧版 App 的跨年路径映射到相同缓存。FIA 计时目录按 Season 编号匹配，Wikidata 通过该季百科条目绑定赛季实体，再取隶属该实体的分站。分站 ID 保留原格式，以便关联已核验的发车位、积分和排位档案。

2026-11-19 的连通性结论：主机名还是旧的，但现在公网解析不了，不是路径写错，也不是只有这台云主机的问题。

- `dig @1.1.1.1` 和 `dig @8.8.8.8` 对 `api.formula-e.pulselive.com` 都是空回答。
- DNS over HTTPS：Cloudflare 与 Google 都是 Status 2（SERVFAIL）。Cloudflare 的说明是 `EDE(22) No Reachable Authority at delegation formula-e.pulselive.com`，以及 `EDE(23) ... returned REFUSED`。Google 写明四个授权地址都 `rcode=REFUSED`，并标成 lame delegation。
- 因此 `curl -v https://api.formula-e.pulselive.com/...` 停在 `Could not resolve host`，TLS 还没开始。`openssl s_client` 无从连接。
- 对照：`www.fiaformulae.com` 经 Cloudflare 解析到 `104.18.8.8` / `104.18.9.8`，TLS 1.3 证书校验通过。
- 当前官网前端（Next.js，build `GiD8uNACqgtgovdrDVsKr`）的首屏脚本和 RSC 载荷里没有 `pulselive`。图片走 `contentfulproxy.stadion.io`。积分页查询串里仍有锦标赛 UUID，但没有可解析的 Pulselive 主机。
- 这台环境到不了所有者的 `api.leiyiwei.com` 去代测。公网权威 DNS 已经 REFUSED，所有者的服务器只要用公共 DNS，也会同样解析失败。若本机代理把这个名字指到假 IP，就会看到 TLS EOF，那不能说明接口还活着。

北京服务器优先从 FIA 的公开计时目录读取各站正赛 CSV，署名为 `data: FIA Formula E Timing`。旧 Pulselive、英文维基和 Wikidata 仍在回退链路中。北京服务器目前访问英文维基不稳定，FE 积分榜以接口实际返回为准。 [FIA Formula E 计时结果](https://results.formulae.fia.com/results)

2021–22 至 2025–26 的官方车手积分 CSV 同时提供每站正赛发分。已补录 81 场、1,378 个公开数值。杆位和最快圈奖励另计，未分类标记和原表空栏保留为空。

2014–15 至 2020–21 的 84 场另补 839 条正赛积分。2014–15 使用维基百科正赛表，随后六季使用 FIA 年终车手积分 PDF，按原表列位置复算年度积分，再与官方正赛名次核对。2021 瓦伦西亚第一场仅九名车手获分类。早期计时 CSV 同时支持 UTF-8 和 Windows-1252，2017 蒙特利尔姓名中的重音符号已恢复。

Formula E 的 165 场正赛均已补录发车位。162 场取自 FIA 计时档案，2016 伦敦第一场、2020 柏林第一场及 2024 东京使用维基百科正赛表（CC BY-SA 4.0）。页面展开赛果后可打开每场原始资料。维修区发车单独标记。

### Formula E 与 WEC 赛季总积分榜

已核对 Formula E 12 个完赛赛季和 WEC 14 个完赛赛季，共 142 张总积分榜、3,250 条排名。Formula E 历季的车手榜与车队榜及 2024–25 起的厂商榜取自 FIA。WEC 优先读取 FIA 网页，网页缺页或赛季标题不符时使用官方计时档案的终版 PDF。每张榜保留各自的来源、原始并列名次及半分。[Formula E FIA 积分榜](https://www.fia.com/events/abb-fia-formula-e-world-championship/season-2025-2026/standings) [WEC FIA 积分榜](https://www.fia.com/events/world-endurance-championship/season-2023/standings)

`regional-season-standings.json` 由服务器与 App 随包资源共用。App 的「赛季积分」可选赛季和榜单，已有的归档即使断网也可以查看。未归档赛季由后台尝试读取 FIA 当季榜，失败时可回退至英文维基赛季条目。2024 WEC 的 FIA 链接目前返回的是 2025 榜，采集器核对标题年份后拒收，2024 用户看到的是 Al Kamel 终版的五张榜。

WEC 的 `2018-2019` 和 `2019-2020` 分别是独立赛季，选择器按完整赛季显示。Formula E 使用跨年赛季标签。部分早期组别的独立积分表仍需原始档案支持。

### IndyCar

- 开关名：`indycar`
- 赛季：1996 到当前 UTC 年 + 1。公开下拉实际从接口返回的年份开始。
- 系列 id 来自官网结果页的公开隐藏字段，写在 `INDYCAR_SERIES_ID`：`b856a4f1-e85c-4fac-8c36-fd58d962227a`（NTT INDYCAR SERIES）。
- `GET /api/results/SeasonDropDown?id=` 拿全年分站和 session id。
- 每个分站只再请求名称正好是 Race 的 `GET /api/results/EventsSessionDetails?id=`。字段包括名次、车号、车手、车队、圈数、差距、用时、状态、积分、发车位、赛道类型（O 椭圆 / R 公路 / S 街道）。
- `GET /api/results/YearPointSummary?year=&id=` 是车手积分榜。这个接口没有车队榜。
- 同一主机两次请求至少间隔 0.4 秒。缓存时效随赛季变化，见后端运行说明。
- 失败则 Wikidata Q832052。
- 署名：`data: INDYCAR`

### WEC

- 开关名：`wec`
- 赛季：2012 到当前 UTC 年 + 1。清单里还能看到 2011，接口按窗口拒绝更早的年份。
- `POST https://5ucg0oksmg.execute-api.us-west-2.amazonaws.com/dev/v2/settings`，正文 `{"url":"fiawec.alkamelcloud.com"}`。这是计时站页面自己用来拿配置的公开调用，`requiresAuth` 为 false。不要改去打需要登录的 `/v2/auth/*`。
- 配置里的 `galleriesUrl` 指向 `https://files.alkamelcloud.com/wec/manifests/results.json`，再下到该年的 `results_XX_YYYY.json`。
- 只下载路径里带 `_FIA WEC/`、文件名以 `03_Classification_Race` 开头的 CSV，同一分站保留小时数最大的那份，也就是终局成绩。不下载 PDF，不下载逐圈 Analysis。
- CSV 表头决定列：`POSITION`、`NUMBER`、`TEAM`、`DRIVER_1` 到 `DRIVER_5`、`CLASS`、`STATUS`、`LAPS`、`GAP_FIRST`。组别按钮用 `CLASS`（HYPERCAR、LMGT3）。
- 赛季总榜由 FIA 榜单及 Al Kamel 年终积分档案补充。
- 失败则 Wikidata Q945048。
- 署名：`data: FIA WEC (Al Kamel)`

2016 勒芒的官方计时文件放在 `24 Heures du Mans` 子目录。采集器使用第 24 小时的终局分类，核验了该站 60 辆车的赛果和发车位。 [FIA 正赛分类](https://www.fia.com/events/world-endurance-championship/season-2016/race-classification-1)

WEC 109 场都有发车位。107 场取自官方发车表，2013 上海和 2026 奥斯汀取自赛后官方圈序表的 `Grid` 列，分别核对了 28 和 35 辆车。按赛站 ID、比赛日期和原车号匹配，`007` 与 `7` 是不同车号。 [2013 上海圈序表](https://files.alkamelcloud.com/wec/results/03_2013/08_SHANGHAI%20INTERNATIONAL%20CIRCUIT/25_FIA%20WEC/201311091100_Race/Hour%206/12_LapChart_Race.PDF) [2026 奥斯汀圈序表](https://files.alkamelcloud.com/wec/results/15_2026/05_CIRCUIT%20OF%20THE%20AMERICAS/673_FIA%20WEC/202609061300_Race/06_Hour%206/12_LapChart_Race_Hour%206.PDF)

2025、2026 两季的官网年度积分表有逐站正赛积分列。已对照 16 场的 Al Kamel 正赛车组补录 1,641 个车手得分（包括原表中的 0 分）。同车车手可有不同积分，因此每个车组的 `driverPoints[]` 按人保存。杆位奖励、表中缺少的车手以及未核实的赛季保留原状。 [2025 官网积分表](https://www.fiawec.com/en/season/2025) [2026 官网积分表](https://www.fiawec.com/en/season/2026)

2024 年两组别的年度终版积分 PDF 也有各站正赛积分和排位奖励的独立列。按 PDF 列坐标提取并复算 126 位车手的年度总分，再与 8 场实际车组交叉核对，补录 708 个正赛积分。 [Hypercar 终版积分](https://fiawec.alkamelsystems.com/Results/13_2024/08_BAHRAIN%20INTERNATIONAL%20CIRCUIT/575_FIA%20WEC/Final%20Championships/01_2024_Hypercar_World_Endurance_Drivers_Championship_After_Bahrain.pdf) [LMGT3 终版积分](https://fiawec.alkamelsystems.com/Results/13_2024/08_BAHRAIN%20INTERNATIONAL%20CIRCUIT/575_FIA%20WEC/Final%20Championships/04_2024_FIA_Endurance_Trophy_LMGT3_Drivers_After_Bahrain.pdf)

2012 至 2023 的 85 场各补入了可通过年度总分校验的车手正赛积分，共 4,468 条。早期计时档案有些年份只收录了原型车积分表。未出赛、未分类、同名分数冲突和无法核对的格子保留为空。WEC 现有 109 场都包含至少一组已核实的车手积分。 [WEC 历史计时档案](https://fiawec.alkamelsystems.com/)

### F2 和 F3 历史分站

2024 年 F2 的 28 场比赛补录了 616 条参赛记录、612 条发车记录、609 条官方圈数及 250 条明确公布的积分。保留了蒙扎冲刺赛并列第八各得 0.5 分、巴库正赛缩短及取消资格、沙特和阿布扎比分站退赛未发车。官方成绩表没有公布的字段保留为空。 [FIA 2024 F2 裁判文件](https://www.fia.com/documents/championships/formula-2-championship-44/season/season-2024-2043)

2024 年 F3 的 20 场比赛已与 FIA 终版分类和发车表逐项对照。覆盖 600 条参赛记录、600 条发车记录、598 条官方圈数及 200 条明确公布的积分。补录保留原赛会 ID 和日期，蒙扎冲刺赛的维修区发车与正赛的取消资格按官方文件显示。 [FIA 2024 F3 裁判文件](https://www.fia.com/documents/season/season-2024-2043/championships/fia-formula-3-championship-1012)

2023 年 F3 的 18 场已举行比赛补录了 540 条参赛及发车记录、536 条官方圈数和 180 条积分。摩纳哥正赛的三名维修区发车车手按终版发车表标注，取消的伊莫拉分站保留原赛历状态。 [FIA 2023 F3 裁判文件](https://www.fia.com/documents/championships/fia-formula-3-championship-1012/season/season-2023-2042)

## 关闭某一家

环境变量 `GRIDWALK_OFFICIAL_SOURCES`：

- 不设置：三家都走官方源。
- `indycar,wec`：Formula E 关闭官方源，保留维基回退。
- `none`、`off` 或空：三家官方源均关闭，维基百科及 Wikidata 回退仍可用。

改环境后，已有原始赛果在下一次成功采集时换源。各赛季的采集间隔见 [后端运行说明](../backend/README.md)。

## 赛季窗口和隐私

上界为当前 UTC 年加一，应用和后端分别复用 SeasonWindow 和 season_window。F1 从 1950 年起，F2 从 2017 年起，F3 从 2019 年起。页面和卡片使用华为托管隐私状态，历史档案在无法联网时回退到随包数据。

## 测试和编译

在仓库根目录：

```
node --test tests/*.test.cjs
node tools/junior-calendar/generate.cjs --check
node tools/media/verify.cjs
```

在 `backend/`：

```
python3 -m unittest test_series_meetings.py test_series_official.py test_cache_service.py
```

Windows 上由所有者编译：

```
./scripts/build.ps1 -DevEcoHome 'E:/DevEco Studio' -Task assembleHap
```

夹具是手写的几行样例，放在测试代码或 `backend/fixtures/wikidata-series-sample.json`。不要把整份勒芒或印地方 CSV 提交进来。

## 约定

- 新日志用 hilog，域 `0xF1A3`，标签 `GridWalkSeries`。旧的 `console.warn` 不要顺手全改。
- 不要把赛季、车手或车队写死成某一年或 norris/mclaren。
- 分站 id 用上游稳定 id，不要只靠会重排的 round。
- 没有数据就空状态加一句原因，不要跳到官网当作唯一动作。随包赛历页签里的旧链接还在。

## 整合记录

已合入 #3、#4、#5。#1 和 #2 为旧分支。

## 还没做

- `api.formula-e.pulselive.com` 的授权 DNS 返回 REFUSED，公网解析失败。单场名次按 ePrix 条目补齐，积分榜使用维基赛季页。条目缺失时覆盖仍可能不完整。
- WEC 部分早期组别仍缺单场车手积分。赛季总榜、正赛分类和个人逐场积分分别来自各自的官方文件。
- IndyCar 官方接口没有车队榜；排位只记录发车位。维基赛季页可在官方榜为空时补车手榜。
- 整合后的发行包待真机核验首次授权和三个系列的成绩展示。

### Formula E 分站积分和排位

`classification[].points` 保留正赛分。`roundPoints` 是车手的本站总分，已经包含 `polePoints`、`fastestLapPoints` 和适用的 `duelPoints`。早期成绩表只能确认奖励合计时使用 `bonusPoints`。车手和车队年度榜沿用公布的总分。制造商榜单独使用其官方排名。

`qualifyingClassification` 和 `qualifyingSource` 记录正式排位成绩和来源。各轮圈速按小组赛、八强、半决赛、决赛记录。服务器用 Poppler 的 `pdftotext` 读取 FIA 的 Duels Merge 终榜，使用赛季 Drivers Championship 文件核对奖励。历史归档覆盖 2014/15 至 2025/26。单站只有发车表或奖励记录时，客户端分别显示发车顺序和排位积分。

165 场有随包正赛的 FE 分站中，163 场有官方排位总成绩。此次从官方 CSV 或 PDF 补入 85 场、1,813 名参赛者记录。旧赛制的小组圈速和超级杆位圈速分别存入 `groupTime` 和 `superPole`。2017 年纽约第二场按官方原表提供四个分组和超级杆位五张成绩表。2025 年东京第一场因雨取消排位，赛历标记为已取消。上海和柏林的雨天合并排名取自 Merge Qualifying，后端也可读取这种官方 CSV。[FE 官方计时档案](https://results.formulae.fia.com/results) · [东京取消排位公告](https://www.fiaformulae.com/en/news/races/qualifying-round-8-quali-cancelled-due-to-adverse-weather-in-tokyo)

25 场早期 FE 分站增加 185 个有来源的环节时刻。FIA 公告的赛道当地时间按比赛日时区和夏令时换算，双赛周末分别核对日期和练习编号。2025 上海第二场采用因天气改发的日程。IndyCar 的 17 场历史分站另增加 71 个时刻，分别核对官方周末 PDF 的比赛栏目、标示时区及成绩日期。2016 年波科诺正赛延期，原周日日程只补可核实的周六场次。[FIA 墨西哥站日程](https://www.fia.com/news/fe-que-viva-mexico) · [上海修订日程](https://www.fiaformulae.com/en/news/races/schedule-update-2025-shanghai-e-prix-round-11) · [IndyCar 波特兰官方日程](https://www.indycar.com/-/media/Files/2018/IndyCar/16-POR/indycar-weekendschedule-V2.pdf)

### 随包成绩和赛后更正

首次打开即可读取 HAP 的 `rawfile/offline/`、`racing-history/` 和 `practice-archive/`。每次更新这些档案后运行 `python tools/practice-archive/bundle_versions.py`，用 `--check` 校验安装包所用的分站版本。缺少公开成绩的场次保留已有赛历信息。

客户端获准联网后，向 `POST /updates/{series|history|practice}/{系列代码}/{赛季}` 提交本地的分站 ID 与 SHA-256 对照表。响应中的分站包括新增或变更的完整赛果，系列赛果和 F1 历史档案用 `@` 记录赛季级信息与顺序。手机将差异保存在应用数据库中，下次离线打开仍能看到改判。尚无随包底稿的新赛季沿用赛季接口。

服务器定时采集已发布的成绩。练习赛使用 `gridwalk-practice@<系列>.timer`，F1 练习赛由 F1 采集任务处理。手工复核后的练习赛可在服务端通过 `result_updates.py <系列代码> <赛季> <JSON文件>` 导入，使用与服务进程相同的数据库目录。运行 `backend/test_result_updates.py` 对应的 unittest 和 `node --test tests/result-updates.test.cjs` 可检验新分站、改判和离线重开。

### 历史赛季与正式勘误（0.1.69）

六个系列赛沿用三个已有的归档结构：F1 的 history 分站、其余赛事的 series 分站和 practice 分站成绩表。安装包内对应 racing-history、offline、practice-archive。以系列、赛季和分站稳定键定位记录，sessionKey 或来源链接区分环节。raceSchedule 的 startAtUtc 为带时区的时间，日期精度的数据只表示日期。构建前用 tools/practice-archive/bundle_versions.py 根据实际入包内容生成逐分站摘要。

F1 随包历史赛历中，1950 年英国站的发车时刻取自赛事方的周年记录。2005–2009 年 89 个比赛周末的 464 个已核实环节取自丰田 F1 车队的当站时间表。每个环节的 `source` 指向对应页面，`start` 按比赛地当日的时区规则转成 UTC。车队时间表记录计划开始时间。原文日期有误且无法确认的环节保留已有证据。 [F1 英国站周年记录](https://corp.formula1.com/formula-1-marks-75th-anniversary-with-new-colourised-footage-of-first-grand-prix-at-silverstone/) · [丰田澳大利亚站时间表](https://toyotagazooracing.com/archive/ms/public/en/gp2005/01_australia/course.html) · [丰田阿布扎比站时间表](https://toyotagazooracing.com/archive/ms/en/F1archive/season/gp2009/17_abudhabi/index.html)

新客户端查询 /updates 时发送 X-GridWalk-Archive: confirmed。历史赛季按结束年判断。曾在当季持续采集的范围保留其正式赛果，F3 还可返回已经核对的比赛成绩。管理员可另行提交分站勘误和撤回。服务器管理员在部署目录运行 python -m verified_archive read|create|update|delete SCOPE EVENT。写入须给 --source 官方材料链接，create/update 用 --file 传完整分站 JSON，再次修订须用 --expected 传 read 返回的 revision。客户端随下次同步取得勘误，同一版本不会重复投递。常规采集保留较完整的已发布练习成绩，行数缩水或已有时间等字段消失时在 incomplete_sheets 中记录原因；完整采集恢复后清除标记。应用端遇到残缺增量会为保留旧值的记录写入 incomplete 标记。

支持完整替换的客户端还发送 `X-GridWalk-Reviewed: 1`。服务器给管理员逐项发布的勘误和撤回附上 `reviewed: true`，用专属版本号让已经收过相同内容的旧安装重新应用审核决定。勘误单位是一个 `scope` 内的一个 `event`。提交时，`series` 传完整分站，`history` 传完整轮次，`practice` 传该分站应保留的全部场次成绩表。提交一份缩短后的正式成绩或移除原有秒差时，还应包含该分站其余有效字段。整站撤回用 `delete`。应用按该版本保存完整结果，离线重开后继续使用，并按原版本规则处理其他分站。
