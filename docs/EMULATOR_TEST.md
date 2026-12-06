# HarF1 原生模拟器验收记录

日期：**2026-10-13**（北京时间）。

本轮已在原生鸿蒙模拟器运行 HarF1，完成四个入口、主题与偏好持久化，以及桌面服务卡片添加、固定尺寸布局、独立配置和点击跳转验证。当前显示的赛历、阵容和积分均为 **2026 演示数据**，不代表真实赛季信息。

## 测试环境

| 环境 | 系统与分辨率 | 本轮用途 |
| --- | --- | --- |
| 专用 `HarF1_Test` 模拟器 | HarmonyOS 7，API 26，1280×2832 | 最新 HAP 的卡片添加、布局、配置保存和跳转复测 |
| 之前使用的 `Mate90ProMax` 模拟器 | 1320×2848 | 四个入口、深浅主题、关注偏好与 App 重启测试 |

应用采用 ArkTS、ArkUI、Stage 模型、UI Design Kit 和 Form Kit。最低运行版本为 API 23；本轮使用 SDK 26 构建，在上述原生模拟器安装并运行。

## 实际验证结果

| 验证项 | 结果 |
| --- | --- |
| 四个入口 | 概览、赛季、卡片、我的均能进入；概览展示下一站、关注对象与比赛周末信息 |
| 明暗外观 | 深色和浅色页面已实际查看；主题与关注偏好在 App 重启后恢复 |
| 原生沉浸界面 | 原生标题栏、悬浮导航和滚动界面已运行；截图可查看当前模拟器呈现 |
| Race 2×4 卡片 | 桌面呈现横向布局，左侧比赛信息、右侧倒计时；点击进入 Austin 分站并展示全部 session 详情 |
| Team 2×4 卡片 | 桌面呈现横向布局，左侧车队信息、右侧积分；点击进入 McLaren 详情 |
| Driver 2×2 卡片 | 成功添加 Piastri 深色卡片，按紧凑布局展示车手信息和积分；点击进入 Piastri 详情 |
| 独立配置 | 新增 Race 与 Driver 卡片分别保存；已有 Team 卡片保留 McLaren / system 配置 |
| 配置恢复与保存 | App 重启后恢复已有 Team 卡片配置，再次保存成功；新卡片最终反馈“卡片配置已保存” |
| 卡片系统主题 | Team 的 `system` 主题按系统浅色呈现，与 App 深色外观独立 |

此次固定尺寸验收确认了 2×2 与 2×4 的实际布局。页面通过卡片支持的 `onSizeChange` 按绘制宽高比选择布局；**尚未进行桌面拖拽调整尺寸的实际验收**。

## 卡片发布问题及复测

首次添加时，桌面发布成功回调可能先于宿主注册和获取卡片完成。此前曾观察到 `16501001`，以及紧贴初次获取完成前出现的 `401`；同一 Team 配置在 App 重启后再次保存成功。

当前仅在保存配置后的更新遇到 `16501001` 时，等待 500ms、1000ms 进行有界重试，最多尝试三次。配置只保存一次；`401`、权限及其他错误直接传播。正常已有卡片更新不增加等待，普通批量更新保持原有行为。

最新实际复测记录如下：

| 卡片 | 实例 ID | 配置 | 实际发布结果 |
| --- | --- | --- | --- |
| RaceWidget 2×4 | `754259146` | dark | callback `code=0`；首次更新 `16501001`；等待 500ms 后成功，没有 `save failed` |
| DriverWidget 2×2 | `1738509106` | Piastri / dark | callback `code=0`；首次更新 `16501001`；等待 500ms 后成功，没有 `save failed` |
| 已有 TeamWidget 2×4 | `696918773` | McLaren / system | App 重启后读取配置并再次保存成功 |

## 构建与逻辑测试

最新完整 Hvigor `assembleHap` 构建通过。Node 逻辑测试 **19 passed，0 failed**，包括数据层 9 项、卡片显示 6 项、发布时序 2 项及尺寸选择 2 项。

```powershell
node --test tests/domain-data.test.cjs tests/widget-presenter.test.cjs tests/widget-updater.test.cjs tests/widget-layout.test.cjs
```

这些测试使用类型擦除和 SDK 替身；实际 ArkUI 页面与卡片呈现以上述模拟器结果为依据。几何测试包含大尺寸正方形平板卡片不误判横版、双向尺寸选择，以及未布局或无效尺寸保持当前布局。

## 截图

| 截图 | 内容 |
| --- | --- |
| [overview.png](../artifacts/emulator/overview.png) | 深色概览 |
| [desktop-widgets.png](../artifacts/emulator/desktop-widgets.png) | 桌面服务卡片与横向布局 |
| [driver-widget.png](../artifacts/emulator/driver-widget.png) | Driver 2×2 卡片 |
| [driver-detail.png](../artifacts/emulator/driver-detail.png) | Driver 卡片跳转到 Piastri 原生详情 |
| [card-saved.png](../artifacts/emulator/card-saved.png) | “卡片配置已保存”反馈 |
| [overview-light.png](../artifacts/emulator/overview-light.png) | 浅色概览 |

## 本轮尚未验收

- 真实 F1 数据源、网络获取与真实赛季结果。
- 真机安装、运行及沉浸材质在真机上的视觉和性能表现。
- 系统 30 分钟卡片更新调度。
- 系统字体缩放。
- 桌面拖拽调整卡片尺寸。

以上均为待验项；模拟器固定尺寸布局和 Node 几何测试不能替代相应设备验收。
