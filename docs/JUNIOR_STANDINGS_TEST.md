# F2 / F3 积分与 UI 验收

日期：2026-10-25（北京时间）。应用：`com.harf1.pitwall`。

## 构建及测试

- HarmonyOS SDK 26.0.0：最终 `assembleHap` 成功，13.793 秒。
- `node --test tests/*.test.cjs`：121 passed，0 failed；本轮新增 8 项积分数据行为测试。
- `git diff --check` 通过。
- HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`，2,361,820 字节。
- SHA-256：`82A1AB8C360ECD90B1BA067C4F71B3297147E116650DC60007A83ADB165E8FB6`。

仍有 SDK 异常处理提示和未配置签名的警告。该产物通过本机模拟器安装；真机仍需要配置签名。

自动测试运行实际 ArkTS 数据源的类型擦除结果，SDK 偏好存储和 HTTP 使用替身。覆盖官网原始结构化数据、完整榜单、正式排名缺号、小数积分、错误年份和系列、空表、同站次不同场次、部分行未更新、重复 ID、错误数字或姓名类型、损坏缓存、按系列和年份隔离、并发合并、失败回滚以及重试。原有 F1 / 卡片 / 赛历 / 本地化测试全部通过。

## 原生模拟器

使用既有专用实例 `HarF1_Test`，HarmonyOS 7.0 / API 26，1280×2832，本轮为 `127.0.0.1:5557`。另一个 `Mate 90 Pro Max` 在 5555，未向其安装或操作应用。覆盖安装并强制停止后启动，保留原有应用、偏好、F1 缓存和服务卡片数据。

| 项目 | 实际结果 |
| --- | --- |
| F2 车手 | 23 位，R12；Rafael Câmara 207 分，领先第二名 7 分 |
| F2 车队 | 11 支，Campos Racing 333 分；与第二名相差 36 分 |
| F3 车手 | 34 位，R9；Ugo Ugochukwu 159 分，领先第二名 14 分 |
| F3 车队 | 10 支，Campos Racing 334 分，领先第二名 117 分 |
| 官方名次保留 | 搜索 Hanna 筛出 1 / 34 位；Salim Hanna 保留第 35 名，0 分 |
| 名称搜索 | F2 搜索 Dunne 返回 Alexander Dunne，第三名，189 分，距榜首 18 分 |
| F2 原生联网刷新 | 官网请求成功，页面显示“车手与车队积分已更新”，获取时刻从随包 00:28 更新至 00:34 |
| F3 最终版本联网刷新 | 官网请求成功，获取时刻为 00:41，两个表一起发布 |
| 强制停止后恢复 | 最终版本 F3 刷新后强制停止进程并重启，恢复 F3 系列和 00:41 的持久快照；无须再次刷新 |
| 连续切换 | F2 车手 → 车队 → F3 车队 → 车手 → 2025 → 2026 → F1；搜索随系列 / 年份 / 榜单切换清空 |
| 摘要更新 | 首轮发现 ArkUI builder 参数复用造成摘要滞留，修复为直接读取响应状态，并让行键包含显示值；复测后摘要与列表一致 |
| 2025 空状态 | 显示“暂无已核验积分”，不显示 2026 领跑者和积分；切回 2026 正常恢复 |
| F1 UI 回归 | 回到 F1 后仍显示其独立的 2026 / R17 缓存与对应人像，使用共用积分摘要、搜索和列表；最终版本点击安东内利行，正确打开原有详情、照片、340 分与关注入口 |
| 外观 | 深浅原生页面均检查；无重复年份大标题，多余箭头未增加；HDS 标题和悬浮导航继续使用系统材质 |

表中分数和时刻是本次验收所见值，不代表后续赛季结果。断网、格式错误、保存失败和并发场景由上述自动行为测试验证，本轮未切断模拟器系统网络做单独验收。未重新执行七张桌面卡片的逐张视觉验收；本轮未变更卡片代码与数据源。

## 真实截图

直接来自模拟器，未合成或编辑：

- [最终深色 F3 车手榜](../artifacts/emulator/2026-10-25/junior-standings/f3-dark-final.jpeg)
- [最终深色 F2 车队榜](../artifacts/emulator/2026-10-25/junior-standings/f2-teams-dark-final.jpeg)
- [浅色 F2 车手榜](../artifacts/emulator/2026-10-25/junior-standings/f2-drivers.jpeg)
- [浅色 F2 车队榜](../artifacts/emulator/2026-10-25/junior-standings/f2-teams.jpeg)
- [浅色 F3 车手榜](../artifacts/emulator/2026-10-25/junior-standings/f3-drivers.jpeg)
- [浅色 F3 车队榜](../artifacts/emulator/2026-10-25/junior-standings/f3-teams.jpeg)
- [搜索与官方第 35 名](../artifacts/emulator/2026-10-25/junior-standings/f3-search.jpeg)
- [2025 空状态](../artifacts/emulator/2026-10-25/junior-standings/historical-empty.jpeg)
- [F1 共用积分界面](../artifacts/emulator/2026-10-25/junior-standings/f1-drivers.jpeg)

同目录保留对应原生界面树，以及 `f3-live.md`、`f3-cold-restored.md` 两份持久化验证记录。截图的浅色检查版本与最终版本 UI 相同；最终构建随后补强了对异常姓名类型的解析拒绝，并实际复测 F3 网络刷新。

## 当前范围

2026 积分可离线浏览、手动官网刷新并持久化。2025 官网新页面本轮为空；FIA 历史页面尚未增加适配。仍未提供 F2 / F3 桌面卡片、分站成绩和对应照片。官网没有公开稳定 JSON API 合约，后续页面格式变化会触发校验失败并保留缓存，需维护解析器。

真机材质、平板、系统大字体及完整无障碍操作未单独验收。数据结构、官方来源及维护命令见 [积分数据说明](JUNIOR_STANDINGS.md)。
