# 照片与 Logo 原生验收

验证日期：2026-10-15，北京时间。目标为本项目独立 `HarF1_Test`，本轮 HDC 地址 `127.0.0.1:5555`，HarmonyOS 7.0 / API 26，1280×2832。使用官方 Emulator CLI 和原生截图命令。

## 素材和接入

65 个本地 WebP 共 812,664 bytes：2025 21 张车手头像 / 10 队 Logo，2026 23 张车手头像 / 11 队 Logo。头像 320×320，Logo 128×128。来源页面、原始引用 URL、CDN 展示参数、尺寸、哈希与权利归属见 [MEDIA_SOURCES.md](MEDIA_SOURCES.md)。

按赛季和实体 ID 精确读取，本轮不需要数据库结构或积分快照字段迁移。App 概览、积分榜、详情与关注车队接入 `EntityArtwork`；卡片发布只增加可序列化的 `artworkKey`，渲染读取 HAP 本地资源。卡片预览和实际桌面共用 `WidgetSurface`。未覆盖年份、未知对象及等待占位不显示另一年的默认头像。

## 实际运行结果

| 检查 | 结果 |
| --- | --- |
| 2025 深色概览 | Norris 当年照片与 McLaren Logo 正常，423 / 833 分完整显示 |
| 2025 车手积分榜 | 前四名实际照片正常，名字、车队、积分独立排列 |
| 2025 车手详情 | Norris 大头像、全名、423 分及来源正常 |
| 2025 车队积分榜 | McLaren 和 Mercedes 官方标识正常 |
| 浅色外观 | 车手照片正常；白色 Logo 使用深色底板，有足够对比 |
| 2026 同步 | 首次超时保留 2025 数据与照片；一次手动重试成功切换 R17 |
| 2026 Piastri 2×2 桌面 | 照片、姓氏、138 分 / P7 / 0 胜 / Jolpica R17 正常 |
| 2026 McLaren 2×4 桌面 | Logo、339 分 / P3 / 2 胜 / Jolpica R17 正常，主题仍跟随系统浅色 |
| 2026 Norris 2×4 预览 | 照片、姓氏、201 分、截至站次和 footer 正常 |
| 下一站 2×4 桌面 | COTA / R18、计划日期及来源保留，比赛卡片没有误显示车手照片 |

首次实际桌面检查发现新增头像使小卡排名挤近 footer，Logo 占宽使宽卡积分出现省略号。最终布局已调整：2×2 使用 36vp 头像及独立底部间距；2×4 将积分单位放到数值下方，给数值保留完整宽度；带照片的车手卡片显示姓氏，避免只剩被截断的名字。全名仍保留在数据、无障碍说明和详情入口中。最终截图已经覆盖早期有问题的截图。

## 构建和验证

- `assembleHap` 最终通过，13.540 秒，正常覆盖安装成功。
- 66 项逻辑回归全部通过，0 failed；新增检查卡片素材按年份/对象/主题选取，以及缺失对象、跨季和等待态不显示默认照片。
- `node tools/media/verify.cjs` 通过：全部文件格式、尺寸、SHA-256、来源资产一致性、映射与未知键回退。44 张车手头像不同；允许同车队跨年沿用相同官方 Logo。
- 最终 HAP SHA-256：`b5a2663fd8888f5ddc38f8736e6c1c0a375a148aa6bd72671b5a2b58f0147aec`。

逻辑测试采用 SDK 替身；本记录中的页面与桌面截图来自原生模拟器。保留已有 SDK 异常处理提示和未配置签名的构建警告。尚未做真机性能、字体缩放和不同桌面尺寸的全面验收。

## 截图

| 文件 | 内容 |
| --- | --- |
| [overview-2025-dark.png](../artifacts/emulator/2026-10-15/media/overview-2025-dark.png) | 深色概览照片与 Logo |
| [overview-light.png](../artifacts/emulator/2026-10-15/media/overview-light.png) | 浅色照片与白色 Logo 底板 |
| [drivers-2025-dark.png](../artifacts/emulator/2026-10-15/media/drivers-2025-dark.png) | 带头像的积分榜 |
| [driver-detail-2025.png](../artifacts/emulator/2026-10-15/media/driver-detail-2025.png) | 大头像详情 |
| [teams-2025-dark.png](../artifacts/emulator/2026-10-15/media/teams-2025-dark.png) | 车队积分榜标识 |
| [widget-piastri-2026.png](../artifacts/emulator/2026-10-15/media/widget-piastri-2026.png) | 最终 Piastri 照片桌面小卡 |
| [widget-mclaren-2026.png](../artifacts/emulator/2026-10-15/media/widget-mclaren-2026.png) | 最终 McLaren Logo 桌面宽卡 |
| [widget-preview-wide.png](../artifacts/emulator/2026-10-15/media/widget-preview-wide.png) | 最终照片版车手宽卡预览 |

其他赛道图与年度缓存验收见 [SYNC_TRACK_TEST.md](SYNC_TRACK_TEST.md)。
