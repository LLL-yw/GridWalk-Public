# HarF1 真实赛季数据同步

验证日期：2026-10-14（北京时间）。默认仍为明确标记的 2026 演示数据；真实 2026、真实 2025 由用户显式选择。本文记录数据适配、公开端点检查与原生同步证据，不把已发布积分称作实时比赛数据。

## 数据来源与实现

- [`JolpicaDataSource.ets`](../entry/src/main/ets/data/JolpicaDataSource.ets)：实现 `F1DataSource.loadSnapshot(season)`，使用 `@kit.NetworkKit` 原生 HTTP；默认年份参数为 `2026`，所有请求路径包含明确年份。
- [`JolpicaParser.ets`](../entry/src/main/ets/data/JolpicaParser.ets)：负责响应结构、赛季、站次、分页、积分数值及 UTC 时间校验；输出原生领域模型。
- [`jolpica-source.test.cjs`](../tests/jolpica-source.test.cjs)：执行上述 `.ets` 中的解析和同步编排逻辑，使用网络 SDK 替身检查异常与资源释放。

官方数据文档：[Jolpica 总览](https://github.com/jolpica/jolpica-f1/blob/main/docs/README.md)、[赛历](https://github.com/jolpica/jolpica-f1/blob/main/docs/endpoints/races.md)、[车手积分](https://github.com/jolpica/jolpica-f1/blob/main/docs/endpoints/driverStandings.md)、[车队积分](https://github.com/jolpica/jolpica-f1/blob/main/docs/endpoints/constructorStandings.md)。

原生 HTTP 用法按 [华为 Network Kit 文档](https://developer.huawei.com/consumer/en/doc/harmonyos-references-V5/js-apis-http-V5) 与 [OpenHarmony 官方 HTTP API 文档](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-network-kit/js-apis-http.md) 核实：每次创建独立 `HttpRequest`，使用 Promise 请求，设置超时，完成后调用 `destroy()`。

## 积分榜同步原则

一次同步依次执行以下步骤，正常情况为五个请求；出现分页时追加该资源的下一页。

1. 读取所选年份的完整赛历。
2. 读取该年份车手和车队最新积分榜的站次元信息，两个元信息请求均使用 `limit=1`。
3. 取两份表站次的较小值作为候选共同站次，并核对该站存在于赛历。
4. 重新用明确的数字站次读取完整车手积分表和完整车队积分表；两者每一页都必须属于所选赛季及该站次。
5. 所有资源成功后返回单一 `SeasonSnapshot`，交给 Repository 持久化及更新卡片。若共同站次在任一资源中不存在或校验失败，整个同步失败，旧快照由 Repository 保留。

例如两份最新表分别为第 18 站和第 17 站，完整积分请求固定为 `/{season}/17/driverstandings.json` 和 `/{season}/17/constructorstandings.json`。界面明确显示“积分截至第 17 站”。

车队积分直接使用 `ConstructorStandings` 中的积分和获胜次数，不通过所属车手积分相加替代。来源标签包含 `Jolpica` 与共同站次，并注明“非实时比赛”。`fetchedAt` 表示本应用完成读取的时间，不能用于推断上游最后一次修订数据的时间。

`DriverStandings.Constructors` 按官方文档表示车手在该赛季效力过的所有车队。若同一车手包含多个车队，当前实现合并展示车队名称，保留空的当前 `teamId` 并使用灰色，不根据数组顺序猜测当前归属。未知车队 ID 也有灰色回退。

## 分页与网络约束

官方 [分页说明](https://github.com/jolpica/jolpica-f1/blob/main/docs/README.md#query-parameters) 给出默认 30、最大 100 的 `limit` 与 `offset`。实现请求每页 100 条，采用响应实际条目数推进下一页；检查响应起点、总条数及重复 ID。如果分页期间总条数改变、页面为空但仍有未读取条目、重复条目或站次变化，则拒绝发布部分结果。

原生请求通过串行队列执行，两次请求开始时间至少相隔 350ms，并发送 `User-Agent: HarF1/0.1.0 HarmonyOS`。官方要求自定义 User-Agent；当前未认证限额为每秒 4 次、每小时 500 次，详见 [Jolpica 限流文档](https://github.com/jolpica/jolpica-f1/blob/main/docs/rate_limits.md)。HTTP 429 明确失败并提示稍后再同步。

每个请求最多 15 秒，连接超时最多 8 秒，整次同步共享 45 秒截止时间。独立 watchdog 在请求停滞时销毁 HTTP 资源并拒绝请求；所有正常及异常退出路径均释放资源。HTTP 200、文本响应、JSON、`series=f1`、赛季、站次与字段数值均须验证。禁用平台 HTTP 缓存；应用持久缓存由 Repository 管理。

网络响应最多 1MB，最多 20 页，单资源总条目上限 500。这些是针对单个赛季摘要设置的边界，不用于遥测、圈速或全历史数据。

## 时间与赛道 ID

API 明确给出的 `date + time` 转为 ISO UTC 字符串；未提供 `time` 时保持 `startAtUtc=''`，不补成当天零点。日期、UTC 后缀和归一化后的时间须一致，避免错误日期被 `Date.parse` 自动调整。缺少的练习赛不会被凭空补齐；`SprintQualifying` 与兼容字段 `SprintShootout` 映射为冲刺排位。

赛历保留 API 的 `Circuit.circuitId` 供赛道图匹配；分站 ID 采用明确的 `season-round`。App 读取当前持久快照，桌面卡片按各自配置的赛季读取该年份持久快照，保留对应的 `standingsRound` 和积分来源。

## 按赛季持久缓存与卡片恢复

`F1Store.saveSnapshot` 将同一个快照保存为 `active` 与 `season:YYYY` 两条记录，属于同一个 `createTransaction`，最后仅提交一次。写入前还以 `INSERT OR IGNORE` 迁档原 active，保护只有单行的旧库，且不覆盖已有更新的年度快照。年度记录写入失败时，迁档及当前快照写入共同回滚。写队列及数据库锁的有界重试同时适用于整组操作。

`readSnapshot()` 保持原来的当前快照 API；`readSnapshot(2026)` 读取 2026 历史快照，不会把当前 App 赛季切回 2026。这样，App 在真实 2025 时，配置为 2026 的卡片仍可读取已缓存的真实 2026 积分，应用升级重建卡片时也不应使用另一赛季或演示积分替代已保存的配置。

旧库只有 `active` 而没有历史行时，按年份读取仅在 `active.season` 与请求年份相同时回退；首次保存新年度前将原年度一并迁档。已经丢失、从未保存的旧年份无法凭空恢复，需要成功同步该年份。历史缓存是每个年份最后一次保存的快照，不是上游数据修订历史。

卡片重建先返回中性的“等待赛季数据”占位，然后异步恢复该卡片已保存的年份、实体和主题。没有对应年度缓存时不会用演示分数填充；首次宿主登记遇 `16501001` 时以 500ms、1000ms 有界重试。系统更新及主题变更读取各卡片自己的年度缓存，应用手动批量同步仍只更新当前所选赛季。

这次改动已通过覆盖安装和保留数据冷启动原生回归：App 保持 2025 时，2026 Piastri 卡片恢复 138 分、R17 和深色主题，车队及下一站卡片也保留正确年份与内容。双写原子性、跨季读取不改变 `active` 及旧库兼容另有逻辑验证，见 [同步与赛道验收记录](SYNC_TRACK_TEST.md)。

## 公开 HTTPS 端点实际检查

以下为本轮带自定义 User-Agent 的公开 HTTPS 响应检查结果。数据可继续变化，这些数量及站次只描述检查当时的响应。

| 赛季 | 实际 HTTP 200 端点 | 响应总条数 | 积分站次 |
| --- | --- | ---: | ---: |
| 2026 | [完整赛历](https://api.jolpi.ca/ergast/f1/2026/races.json?limit=100&offset=0) | 23 | — |
| 2026 | [车手最新表元信息](https://api.jolpi.ca/ergast/f1/2026/driverstandings.json?limit=1&offset=0) | 23 | 17 |
| 2026 | [车队最新表元信息](https://api.jolpi.ca/ergast/f1/2026/constructorstandings.json?limit=1&offset=0) | 11 | 17 |
| 2025 | [完整赛历](https://api.jolpi.ca/ergast/f1/2025/races.json?limit=100&offset=0) | 24 | — |
| 2025 | [车手最新表元信息](https://api.jolpi.ca/ergast/f1/2025/driverstandings.json?limit=1&offset=0) | 21 | 24 |
| 2025 | [车队最新表元信息](https://api.jolpi.ca/ergast/f1/2025/constructorstandings.json?limit=1&offset=0) | 10 | 24 |
| 2025 | [固定第 24 站完整车队积分](https://api.jolpi.ca/ergast/f1/2025/24/constructorstandings.json?limit=100&offset=0) | 10 | 24 |

固定 2025 第 24 站车队响应经新增 `JolpicaParser.teamPage` 实际解析通过；检查时 McLaren 为 833 分、14 胜。车手最新表元信息检查时 Norris 为 423 分。2026 最新表元信息检查时 Antonelli 为 340 分，Mercedes 为 578 分。

2026 赛历实际出现 `madring`、`sepang` 等 ID；赛道图应使用来源 ID，并在无对应图形资源时保留可解释的回退，不据名称替换成另一条赛道。

主机 Node HTTPS 访问间歇出现 DNS、连接和读取超时：首次 2026 赛历超时，后续相同端点 HTTP 200；整套主机同步脚本也因传输超时中断。因此不把主机检查描述为持续稳定或两赛季完整同步均成功。

原生模拟器已通过应用内 `@kit.NetworkKit` 完成 **2026 全流程同步**。应用设置切换到“2026 真实”后，实际显示“2026 · 积分截至第 17 站 · Jolpica”，并反馈“卡片已更新 2/2”。这一结果验证了原生 HTTP、完整适配、持久快照和卡片更新路径。

**2025 原生完整同步也已实际验收**：页面显示积分截至第 24 站，Piastri 为 410 分，McLaren 为 833 分。原生页面、桌面内容以及跨季卡片恢复的详细截图与验收见本轮模拟器记录。此处不声明真机网络已验收。

## 可运行逻辑测试

```powershell
node --disable-warning=ExperimentalWarning --test tests/jolpica-source.test.cjs tests/domain-data.test.cjs
```

本轮数据和时间测试结果：**26 passed，0 failed**，包括 Jolpica 适配 9 项与数据存储/Repository/时间显示 17 项；加入照片与 Logo 后，全部项目测试共 66 项通过。后续加入独立的 F2 / F3 赛历 8 项测试后，项目总计 74 项通过，F1 数据同步规则保持一致；详见 [简洁 UI 与赛历验收](UI_CALENDAR_TEST.md)。

覆盖共同站次、全部分页、官方车队积分独立来源、2025 显式年份、UTC 未公布时间与错误日期、冲刺字段、转队归属处理、错误 JSON/赛季/站次/积分、变动总数与重复页、HTTP 异常资源清理、用户代理、350ms 请求间隔、超时终止。

存储测试新增：当前 App 为 2025 时读取 2026 历史缓存而不改变当前快照；年度行写入失败时整组快照共同回滚并能重试；旧库只在年份匹配时回退 `active`，读取过程不补写或切换当前快照；旧 active-only 2026 库首次保存 2025 后仍可读取已迁档的 2026。测试用的事务替身将所有操作先暂存，提交时统一应用，回滚时清除，以验证最后一步写入失败的边界。

测试执行纯逻辑及 SDK 替身，不能替代原生 HTTP 与数据库设备验收；原生完整同步证据见上文。用户手动选择数据源与 Repository 的失败保留逻辑另由数据层及模拟器测试验证。

## 数据许可

来源方 [Terms of Use](https://github.com/jolpica/jolpica-f1/blob/main/TERMS.md) 标注数据采用 CC BY-NC-SA 4.0、公开 API 可用于非商业用途，并要求商业用途联系维护方。当前文档保留来源链接和署名；产品发布前须依据实际用途确认数据许可。
