# 车手照片与车队标识素材

本轮在 **2026-10-15** 从 Formula 1 官方公开网站的实际 HTML 图像链接核验并取得本地素材。素材存放在 `entry/src/main/resources/base/media/f1_*.webp`；App 和桌面卡片读取本地资源，因此显示头像与 Logo 不依赖再次联网下载。

| 对应赛季 | 车手头像 | 车队 Logo | 官方页面 |
| --- | ---: | ---: | --- |
| 2025 | 21 | 10 | [车手积分归档](https://www.formula1.com/en/results/2025/drivers)、[车队积分归档](https://www.formula1.com/en/results/2025/team) |
| 2026 | 23 | 11 | [现役车手](https://www.formula1.com/en/drivers)、[现役车队](https://www.formula1.com/en/teams)、[车手积分归档](https://www.formula1.com/en/results/2026/drivers) |

合计 **65 个文件，812,664 bytes**：44 张车手头像均为 320 × 320；21 个车队 Logo 均为 128 × 128。2026 官网现役列表有 22 人；第 23 人 Yuki Tsunoda 的同年照片来自官方当年积分归档中的 Racing Bulls 资产。这里选择官网实际提供的年度图片，不以积分数据的多队历史推断制服或当前车队。2025 的 21 人及 10 队均使用明确标有 2025 的资产，未借用 2026 制服照片。

## 图片处理与来源记录

[逐项素材清单](../tools/media/manifest.json) 保存每个文件的资源名、赛季、Jolpica ID、官方团队/车手资产代码、引用页面、页面中实际观察到的完整 URL、实际下载 URL、尺寸、大小和 SHA-256。

网站原图是透明底的全身人物照。下载使用同一官方 CDN 资产和版本，仅把 Cloudinary 展示参数改为 `c_thumb,g_face,w_320,h_320`，取得适合小头像的脸部裁切；Logo 使用 `c_fit,w_320,h_128`。人物和 Logo 没有重绘、换脸或 AI 生成。移除网页的 `d_common:...fallback` 参数，避免不存在的图像被 CDN 悄悄替换成通用轮廓。下载失败的项不会进入资源映射。

实际抽样检查了 2025 Norris、2026 Norris、2026 Piastri、2026 Tsunoda 和 McLaren Logo，均为对应真人和官方标识。两个年份的 Norris 照片不同；44 张车手照片的哈希全不相同。8 队的官方白色标识在两个年度是相同图像，仍保留两个年度来源记录：Alpine、Aston Martin、Ferrari、Haas、McLaren、Mercedes、Racing Bulls、Red Bull。

例如：

- [2026 Norris 官网人物资产的头像展示版本](https://media.formula1.com/image/upload/c_thumb,g_face,w_320,h_320/q_auto/v1740000001/common/f1/2026/mclaren/lannor01/2026mclarenlannor01right.webp)
- [2025 Norris 官网人物资产的头像展示版本](https://media.formula1.com/image/upload/c_thumb,g_face,w_320,h_320/q_auto/v1740000001/common/f1/2025/mclaren/lannor01/2025mclarenlannor01right.webp)
- [2026 Piastri 官网人物资产的头像展示版本](https://media.formula1.com/image/upload/c_thumb,g_face,w_320,h_320/q_auto/v1740000001/common/f1/2026/mclaren/oscpia01/2026mclarenoscpia01right.webp)
- [2026 McLaren 白色标识](https://media.formula1.com/image/upload/c_fit,w_320,h_128/q_auto/v1740000001/common/f1/2026/mclaren/2026mclarenlogowhite.webp)

## 映射与缺图行为

`F1MediaCatalog.driverKey(season, id)` / `teamKey(season, id, dark)` 只接受显式确认过的年度与 ID 组合，返回如 `f1_driver_2026_norris` 的本地资源名。`resource(key)` 以字面量 `$r('app.media...')` 返回 HarmonyOS Resource。未知 ID 或赛季返回空字符串/undefined，由组件回退到车手缩写或车队名称。

Jolpica `max_verstappen` 与演示数据 `verstappen` 显式指向同一车手；`rb` 与 `racing_bulls` 显式指向 Racing Bulls。`sauber` 仅在 2025 映射 Kick Sauber，`audi` 仅在 2026 映射 Audi。没有把这两个 ID 跨年互换，也不把未知名称猜成已知车队。官网本轮确认的 Logo 全部为白色版，两种主题使用同年同一标识，组件应放在深色徽章底板上。

## 本地验证与更新

离线检查：

```powershell
node tools/media/verify.cjs
```

检查实际 WebP RIFF/WEBP magic、帧尺寸、文件 SHA-256、同年不同实体没有通用占位、引用页/下载资产一致、年度映射和缺图回退。内容类型在下载时要求 `image/webp`，不根据 `.webp` 扩展名猜格式。

需要重新核验页面时按顺序执行：

```powershell
node tools/media/fetch-pages.cjs
node tools/media/collect.cjs
node tools/media/download.cjs
node tools/media/generate.cjs
node tools/media/verify.cjs
```

下载最多并行 4 个请求，每个请求 25 秒超时，不自动无限重试。当前页面会随赛季变化；更新后应重新确认清单中的实际年份与官方页面阵容，不能只修改目录年份。下载元数据与观测日期应随新一轮核验更新。

## 权利归属

这些照片和车队标识的版权、商标权属于各自权利方，**不是本项目原创素材，也不是 MIT 或其他开源授权素材**。当前下载用于本地原型功能演示，不把公开可下载视为授权。本项目未取得 Formula 1、车队或车手的官方关联或背书。

[Formula 1 官方 Guidelines](https://www.formula1.com/en/information/guidelines.4EOKE9RRqevL4niTK9kWyt) 说明了静态图像及团队/车手权利的归属与授权要求。正式公开分发或上架前，应取得相应图像/标识使用许可，或替换为用户有权使用的素材；来源清单和本地缓存本身不提供分发许可。
