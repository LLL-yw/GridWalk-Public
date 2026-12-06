# 桌面卡片四角白边修复验收

日期：2026-10-16。应用：`com.harf1.pitwall`。

## 问题与修复

原桌面卡片自绘 `22vp` 外圆角、`1vp` 外描边，并在内容层再次裁切；卡片页面的根 `Row` 没有背景色。自绘轮廓与桌面宿主的外轮廓叠加，深色卡片四角及边缘可见浅白线。

- 赛程、车手、车队三个卡片页面的根 `Row` 使用 `surfaceColor`，让当前主题背景填满整个卡片区域。
- `WidgetSurface` 移除最外层圆角、描边和 `clip`，桌面外轮廓统一交由宿主裁切。
- 应用内的 `WidgetPreview` 单独保留 `22vp` 圆角及裁切。原生打开车手模板的独立预览，确认圆角正常、照片和内容完整，没有外白线。
- 头像透明区域、车队 Logo 的深色底板、内部状态标记边框和内容内边距保持原有设计。卡片数据、尺寸响应及点击路由未改动。

没有通过 `transparencyEnabled` 改成透明背板卡片。该能力有适用条件，见 [OpenHarmony 官方卡片配置说明](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/form/arkts-ui-widget-configuration.md)。宿主裁切实现可参见 [ArkUI FormPattern](https://github.com/openharmony/arkui_ace_engine/blob/master/frameworks/core/components_ng/pattern/form/form_pattern.cpp) 的 `OnAttachToFrameNode()`。

## 构建检查

- HarmonyOS SDK 26 `assembleHap`：成功，18.677 秒。
- 构建日志：`.cache/build-widget-corners.txt`。
- HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`，2,214,366 字节。
- SHA-256：`61224335B8883DCC54C7739D3969A221FDAE7A378EF820AB2212AAB115F5C8A0`。
- 本轮仅调整视觉容器，未重复运行原有 102 项逻辑测试。此前结果见 [卡片设计验收记录](CARD_DESIGN_TEST.md)，不作为本轮重新执行的结果。

## 原生桌面检查

设备为独立 `HarF1_Test`：HarmonyOS 7.0 / API 26，1280×2832。本轮按实例名称启停并核实其连接地址为 `127.0.0.1:5557`；模拟器端口会随启动顺序变化，旧报告中的 `5555` 不是固定设备标识。

覆盖安装保留已有六张卡片，在系统浅色外观下检查卡片本身的深浅主题。修复前深色卡片外白线明显；修复后六张卡片均无原有白边，圆角平滑，正文、图像和来源页脚完整。

| 卡片 | 本轮原生桌面结果 |
| --- | --- |
| 车手 2×2 | Piastri 保留 138 分、P7 与 R17，深色背景和圆角边缘连续 |
| 车手 2×4 | Norris 保留 201 分、P6 与 R17，宽卡轮廓平滑，照片和积分完整 |
| 车队 2×2 | 浅色 McLaren 保留 339 分、P3 与 R17，Logo 深底及卡片外轮廓正常 |
| 车队 2×4 | 浅色 McLaren 保留 339 分、P3 与 R17，宽卡背景完整 |
| 赛程 2×2 | COTA 赛道图、10 天倒计时及场次时间完整，深色边缘无原有白线 |
| 赛程 2×4 | COTA 赛道图、10 天倒计时及场次时间完整，宽卡外轮廓连续 |

## 原生实图

以下截图直接来自模拟器，未经合成或编辑。

- [修复前宽卡](../artifacts/emulator/2026-10-16/widget-corners/before-wide.png)
- [修复后宽卡](../artifacts/emulator/2026-10-16/widget-corners/after-wide.png)
- [修复后三类卡片与明暗主题](../artifacts/emulator/2026-10-16/widget-corners/after-cards.png)
- [应用内独立预览](../artifacts/emulator/2026-10-16/widget-corners/preview.png)

## 验收边界

本轮使用保留的 2026 R17 缓存检查外观，不表示本轮已同步最新积分。赛程倒计时为卡片发布时的快照。真机上的桌面圆角和边缘效果仍待验收。
