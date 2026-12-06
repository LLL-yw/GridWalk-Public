# GridWalk 历史赛果和积分档案

入口为「赛季 → 选择赛事 → 赛历 → 选择年份」。展开已完赛且已公布成绩的分站即可查看赛果。每次只读取一个赛季。F1 历史赛季使用 [F1DB v2026.20.0](https://github.com/f1db/f1db/releases/tag/v2026.20.0)，作者为 F1DB contributors，数据采用 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。GridWalk 按赛季重组字段，未附带上游图片。

F1 服务器档案覆盖 1950–2026 圣保罗站、77 季、1169 场正赛、30 场冲刺和 1169 份排位分类。计入 F1DB 收录的冲刺排位、预排位、分节排位与练习成绩，共 113,494 条分类记录。历史赛历按年代和年份选择，先展示随包赛季，获联网授权后再读取服务器档案。分站卡片显示轮次、比赛日期和赛道，展开可见已公布的场次。来源只提供日期时，App 保留该日期。

2026-11-21 已从各赛事起点回填历史赛果。F2、F3、WEC、Formula E 和 IndyCar 的赛历从服务器 `/series/` 读取分站赛果。F2 和 F3 优先使用 FIA 分类网页，Wikipedia 赛季表补足缺少的逐场名次。FE 和 WEC 读取官方计时 CSV，IndyCar 使用官方赛果接口并以 Wikipedia 补足旧年缺表。Wikipedia 名次表保留原文章链接，未列出的圈数、积分与车队字段留空。明确取消的比赛保留取消状态。

| 赛事 | 创始赛季口径 | 已收录赛果 | 尚需数据 |
| --- | --- | --- | --- |
| F1 | 世界锦标赛自 1950 | 1950–2026 圣保罗站，共 77 季、1169 场正赛、30 场冲刺、28,343 条分类成绩、32,369 条逐站积分记录 | 发行包之后的新场次、冲刺结束后独立的积分榜 |
| FIA F2 | 2017 起，GP2 单独计算 | 2017–2026，冲刺赛和主赛逐场名次 | 历史赛后车手、车队积分 |
| FIA F3 | 2019 起，GP3 和欧洲 F3 单独计算 | 2019–2026，冲刺赛和主赛逐场名次 | 历史赛后车手、车队积分 |
| FIA WEC | 现行锦标赛自 2012 | 2012–2026，前后两个跨年赛季分别保留 | 历史赛后组别积分 |
| Formula E | 第 1 季 2014/15 | 2014–15 至 2025–26，FIA 正赛分类 | 历史赛后积分 |
| IndyCar | 现行 IRL 血统自 1996，AAA、USAC、CART、Champ Car 分开 | 1996–2026，按官方结果接口的公历年口径 | 历史赛后车手、参赛车辆及厂商积分 |

截至 2026 年，六个系列共 152 个有参赛记录的赛季。F2、F3 的赛历随包发布。FE、WEC 和 IndyCar 的历史赛历另存于 `regional-calendars.json`，正式域名备案期间也可查看日期和分站。FE 接口按 `season-1` 等序号寻址，页面显示跨年赛季。各系列的离线参赛名单取自赛季成绩，F1 使用成绩记录中的制造商口径。

赛历页展开参赛名单可查看对应赛季的队徽和来源。同一车队更换队徽时按赛季分别收录，缺少年代证据的条目保留名称。1979 年及以前允许只显示车队名称，已核实的队徽继续展示。截至 2026 赛季，1980 年起各系列已记录的适用积分榜和参赛名单均已配图。队徽保留年代对应的原色，外部背景透明。运行 `node tools/media/generate-team-marks.cjs --missing` 可按赛季查看待补车队。每个赛季收录的车队数、有图数和缺图名称见[逐季覆盖清单](../tools/media/team-mark-coverage.json)。队徽来源页、使用年代、图片哈希和对应赛季见[图片清单](../tools/media/team-marks.json)。更新后运行 `node tools/media/generate-team-marks.cjs --check` 和 `node --test tests/historical-team-marks.test.cjs` 核对图片与实际页面使用的索引。

WEC 从 2012 年起统计。车队名单取各组别、各分站成绩中的报名名称并集。2026 年勒芒以外的分站共出现 20 个名称，另有 20 个仅见于勒芒。App 用「仅勒芒」标出后一组。仅勒芒依据该赛季已收录的逐站成绩判断，跨年超级赛季可含两届勒芒。2026 年的额外席位也可从[官方勒芒报名说明](https://www.fiawec.com/en/news/the-grit-and-the-glory-entry-list-released-for-24-hours-of-le-mans/8637)核对。按系列和年份汇总缺图时，同名车队参加多季会计入多条。

WEC 的参赛名单保留报名名称和「仅勒芒」标记。各组均展示已公布的车手积分。只有最高组和 GT 组的正式制造商积分榜需要厂徽，每个赛季、每家制造商使用一个图标，两组都有积分时共用。2012–2026 年的 14 个赛季共涉及 16 家制造商和 83 个制造商赛季记录。按 FIA 当季规则，2021 年 Hypercar 使用厂商及车队联合冠军榜，保留官方报名名称。2018–2019、2019–2020 的 LMP1 车队冠军不列为制造商冠军。LMGT3 自 2024 年起的车队奖杯不计入厂商积分。参赛名单的缺图数与本项目所需的厂徽数量分开统计。[FIA 2021 联合冠军说明](https://api.fia.com/news/wec-victory-clinches-fia-hypercar-world-endurance-championship-toyota) · [WEC 的 LMP1 冠军口径](https://www.fiawec.com/en/news/un-titre-redefini-en-lmp1-pour-le-championnat-du-monde/5716) · [WEC 的 LMGT3 奖项](https://www.fiawec.com/en/news/the-lmgt3-category/8254)

WEC 赛季名单已按车号及车组核实五条重名。2012 年的 43 号和 30 号分别统一为 Extreme Limite Aric 和 Status Grand Prix。2017 年的「86 GULF RACING」并入 Gulf Racing UK。2018–2019 年的 47 号和 86 号分别统一为 Cetilar Villorba Corse 和 Gulf Racing。各站成绩保留计时源的原报名名称。

IndyCar 的图标需求按引擎制造商统计。赛季入口展示该公历年赛历对应的引擎供应名单，赛果保留车队名称。1996 和 1997 按实际比赛年份区分引擎规则。2008 年长滩站使用 Cosworth，2012 年名单包括 Lotus。名单来源随包保存在 `indycar-engines.json`。2026 年的 Honda 和 Chevrolet 采用[IndyCar 官方引擎制造商榜](https://www.indycar.com/standings?standings=EngineManufacturer)中的品牌图。车队标志缺失不计入 IndyCar 待补清单。

F1 直接比较上游归档中的相邻两站积分及名次，不按本场发分累加。首站显示本季首次榜单。没有上一站对应身份时不补零。1950–1957 年不生成车队榜。早期车队加引擎作为组合身份，避免把同时出现在同一张榜单的 Cooper–Climax 与 Cooper–Maserati 混在一起。赛果保留退赛、未起步等源站分类，以及共享赛车记录。冲刺赛赛果独立，积分变化以整个分站结束后的榜单为准。

## 复现 F1 历史资源

协作分支中的 `tools/data/f1-history-v2026.20.0.zip` 含本机已核验的 77 份赛季资源。其 SHA-256 为 `6d4f9df1da42633a594e08beec125114469fd740eeb4066a533fb4eae4bb9478`。在仓库根目录解压到下方资源目录后，运行同一测试。

```powershell
python -m zipfile -e tools/data/f1-history-v2026.20.0.zip entry/src/main/resources/rawfile/racing-history
```

从 [版本发行页](https://github.com/f1db/f1db/releases/tag/v2026.20.0) 下载 `f1db-json-splitted.zip` 到工作区缓存。导入器先核对发行文件的 SHA-256，再将已发布分类和积分表转换成应用内资源。

```powershell
python tools/import-f1-history.py .cache/racing-history/f1db/f1db-json-splitted.zip --sha256 d646ef0dd92dff39b8b91e6b750669f5a85999a04180ade79e3f0dba2fdcc902 --release v2026.20.0 --output .cache/gridwalk-history-expanded
node --test tests/championship-history.test.cjs
```

新系列资源放入同一个目录。命名为小写系列标识加赛季，例如 `fe-2014-2015.json`、`wec-2018-2019.json`。使用 `ChampionshipHistory.ets` 中的模型，保留来源网址、使用许可、积分表口径及已核验的每个分站。每场分类与分站积分表分开存储，排名字符串按源保留。不同积分表中的实体用各自稳定身份。同一个级别有总排名和组别排名时，分别提供表及来源，跨年赛季不拆分。

## 后续来源

- F2、F3 的起点由 FIA 公告确认。FIA 决议文档中的最终分类、赛后车手和车队积分作为对照；需要可持续获取和覆盖所有旧站的来源。 [FIA F2 成立公告](https://www.fia.com/news/fia-announces-fia-formula-2-championship) · [FIA F3 成立公告](https://www.fia.com/news/fia-confirms-new-international-fia-formula-3-championship)
- WEC 的 Al Kamel 计时档案可追溯到 2012。衍生档案 WEC Engine 标明 CC BY-NC 4.0，可作为非商业开发候选；需核对批量取得方式、比赛覆盖和实际发布用途。 [WEC Engine 来源](https://wecengine.com/sources) · [项目及许可](https://wecengine.com/about)
- Formula E 有从第 1 季开始的 FIA 计时档案；独立数据源的覆盖和再分发权需分别验证。 [FIA Formula E 计时档案](https://results.formulae.fia.com/results)
- IndyCar 官方结果页提供 1996 起的赛季入口，官网条款限制未授权批量复制。旧年的逐站各类积分需逐季核对。 [官方结果](https://www.indycar.com/Results?type=season) · [官方历史年鉴](https://www.indycar.com/-/media/Files/2014/News/IndyCar_Historical_Record_Book_2015-All-Time-Champions.pdf?la=en) · [官网使用条款](https://www.indycar.com/terms-of-use)
- Motorsport Stats 是 FIA 曾公开宣布的历史数据库供应方，提供商用授权数据 API。要确认合同是否包含六个目标系列全部历史、每场后的积分榜和 App 分发权。 [FIA 供应方公告](https://api.fia.com/news/fia-database-now-hands-fans) · [数据授权产品](https://motorsportstats.com/business/products)
