# 赛道轮廓来源与生成

本项目的赛道 SVG 从源作者发布的 [bacinger/f1-circuits GeoJSON 仓库](https://github.com/bacinger/f1-circuits)生成，不再使用同一张装饰线表示不同赛道。该数据集由社区维护，仓库明确说明其并非 Formula 1 官方数据。

- 固定版本：`394d8fbe70ef2c0b0c8d23ff7bee61fa09606055`。
- 读取日期：2026-10-14。
- 原始文件：[固定版本的 f1-circuits.geojson](https://github.com/bacinger/f1-circuits/blob/394d8fbe70ef2c0b0c8d23ff7bee61fa09606055/f1-circuits.geojson)。本地完整副本位于 `tools/circuits/source/f1-circuits.geojson`。
- 许可证：[固定版本的 MIT 许可声明](https://github.com/bacinger/f1-circuits/blob/394d8fbe70ef2c0b0c8d23ff7bee61fa09606055/LICENSE.md)，版权所有 `Copyright (c) 2019-2025 Tomislav Bacinger`。许可全文保存在源目录、每个 SVG 注释和打包的 `resources/rawfile/circuit-data-license.txt` 中。

## 覆盖范围

收录 26 个赛道轮廓，并为现有 8 个演示分站建立明确别名，包含真实赛历同步出现的雪邦 ID 和历史赛历需要的伊莫拉 ID。这是一份赛道资源库，不用于确认某个比赛一定举办。`circuitId` 使用 Jolpica/Ergast 的常见赛道标识；缺失时仅尝试已登记的分站别名。明确但未收录的 ID 不会被其他地图代替。

| 应用 circuitId | 上游几何 ID | 赛道 | 现有演示别名 |
| --- | --- | --- | --- |
| albert_park | au-1953 | 阿尔伯特公园 | — |
| bahrain | bh-2002 | 巴林国际赛道 | — |
| shanghai | cn-2004 | 上海国际赛车场 | demo-shanghai |
| catalunya | es-1991 | 巴塞罗那加泰罗尼亚赛道 | — |
| monaco | mc-1929 | 蒙特卡洛街道赛道 | demo-monaco |
| villeneuve | ca-1978 | 吉尔·维伦纽夫赛道 | — |
| red_bull_ring | at-1969 | 红牛环 | — |
| silverstone | gb-1948 | 银石 | demo-silverstone |
| hungaroring | hu-1986 | 匈牙利环 | — |
| spa | be-1925 | 斯帕弗朗科尔尚 | — |
| monza | it-1922 | 蒙扎国家赛车场 | — |
| marina_bay | sg-2008 | 滨海湾街道赛道 | — |
| suzuka | jp-1962 | 铃鹿 | demo-suzuka |
| americas | us-2012 | 美洲赛道 | demo-austin |
| rodriguez | mx-1962 | 罗德里格斯兄弟赛道 | demo-mexico |
| interlagos | br-1940 | 英特拉格斯 | — |
| yas_marina | ae-2009 | 亚斯码头 | demo-yas-marina |
| zandvoort | nl-1948 | 赞德沃特 | — |
| jeddah | sa-2021 | 吉达滨海赛道 | — |
| miami | us-2022 | 迈阿密国际赛道 | — |
| losail | qa-2004 | 卢赛尔国际赛道 | demo-lusail |
| madring | es-2026 | 马德里 | — |
| baku | az-2016 | 巴库城市赛道 | — |
| vegas | us-2023 | 拉斯维加斯街道赛道 | — |
| sepang | my-1999 | 雪邦国际赛道 | — |
| imola | it-1953 | 恩佐与迪诺·法拉利赛车场 | — |

2026-10-14 的覆盖核验使用两个已实际读取的赛历 ID 集合：真实 2025 公开 HTTP 200 响应包含 24 个 ID，其中 `imola` 使用 `it-1953` 的源几何；真实 2026 原生同步持久快照包含 23 个 ID，其中 `sepang` 使用 `my-1999`，`madring` 使用 `es-2026`。两个集合的所有 ID 均有直接对应的地图，不需要替代轮廓。雪邦和伊莫拉的源 `LineString` 分别有 104、84 个采样点，均已在固定版本中闭合。

提取的 ID 和检查来源保存在 `tools/circuits/calendar-coverage.json`；2025 完整 HTTP payload 未保存，2026 集合读取自本轮原生同步的本地数据库副本。该文件记录检查时点，不会把 API 后续修改后的赛历视为仍已验收。[Jolpica 2025 赛历端点](https://api.jolpi.ca/ergast/f1/2025/races.json?limit=100&offset=0)、[2026 赛历端点](https://api.jolpi.ca/ergast/f1/2026/races.json?limit=100&offset=0)、[数据同步记录](DATA_SYNC.md)。赛历 ID 集合来自 Jolpica，采用来源方的[数据使用条款](https://github.com/jolpica/jolpica-f1/blob/main/TERMS.md)；它与 MIT 许可的赛道几何是独立的数据来源。

## 转换方式与呈现边界

生成器只接受闭合的 GeoJSON `LineString`，不会给未闭合路径补造线路。使用赛道中心纬度的局部等距圆柱投影，修正经纬度轴的比例，向北方向映射到图片上方；按同一比例缩放至 `512 × 320` 的 viewBox，并留出 24 单位边距。点序和所有原始采样点保持不变，仅把末尾重复点转换为 SVG 的 `Z` 闭合命令。

没有为轮廓添加起终点、行驶方向、弯号、赛道长度或高程。上游的首个点只是绘制序列起点，本项目没有把它当作已核实的起终点。轮廓反映固定版本的数据快照，不承诺每个赛季或每次维修后的局部线路变化；若需要赛季历史布局，应增加按赛季选择的几何数据，而不能复用当前快照作出历史精确性声明。

每个赛道输出 `_dark.svg` 和 `_light.svg` 两套描边颜色，几何完全相同。SVG 仅用基本路径和圆形端点/转角描边，不依赖位图、滤镜或外部资源。`CircuitMap.ets` 以 `ImageFit.Contain` 显示完整轮廓，支持详情大图、首页缩略图和缺图占位状态。首页缩略图占独立区域，不与文字叠放。

## 重建与验证

在项目根目录运行，命令只读取本地已固定的数据，不联网：

```powershell
& 'E:/DevEco Studio/tools/node/node.exe' tools/circuits/generate.cjs
& 'E:/DevEco Studio/tools/node/node.exe' --test tests/circuit-map.test.cjs
```

`tools/circuits/catalog.cjs` 是显式映射源；生成器当前输出 52 个 SVG、`CircuitCatalog.ets`、分发许可文件以及带路径校验值的 `tools/circuits/manifest.json`。9 项测试按 catalog 和 manifest 的实际条目数量核对资源覆盖，不把赛道库数量硬编码为某个赛季的站数；同时核对 8 个演示别名、两个实际赛历的全部 ID、雪邦和伊莫拉的源几何、唯一映射、未知 ID 行为、闭合、比例和方向、点序、留白与许可证保留。Node 测试不替代 ArkTS 编译或设备视觉检查。
