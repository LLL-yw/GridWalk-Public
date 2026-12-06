# 2026 F2 / F3 完整场次扩展

核验日期：2026-11-05。由官方公开赛站页逐站提取并审核，随 HAP 打包；不是 App 内实时联网赛程。没有从 F1 借用时间，也没有根据“常规周末”推算任何场次。

| 赛季 | 站数 | 场次 | 核验范围 |
| --- | --- | --- | --- |
| F2 2026 | 14 | 59 | 练习、排位 / 分组排位、冲刺、主赛，包含巴库第二次排位和第二场主赛 |
| F3 2026 | 9 | 40 | 练习、排位 / 分组排位、冲刺、主赛，包含马德里第二次排位和第二场主赛 |
| F2/F3 2025 | 24 | 未收录 | 保留原 2026-10-15 核验的周末日期，不套用 2026 时刻 |

## 核验方法

每个赛站都验证以下条件，任何一项失败都不生成可直接使用的候选：

1. 官方 JSON-LD 的 SportsEvent URL 与分站来源精确一致；周末日期与已审核资料一致。
2. Next.js 结构化场次与 JSON-LD 子赛事数量相同，子赛事必须明确提供 UTC `Z`。
3. `startTime + gmtOffset` 换算的 UTC 必须与该子赛事 UTC 完全一致。
4. 按官方 IANA `timezone` 把 UTC 换回当地时刻，必须复原 `startTime`，防止两个字段同时使用错误偏移。
5. 每场当地日期在赛历日期内，第一场当地日期等于赛历起始日；不直接拿 UTC 日期与当地日期比较。
6. 场次 ID 唯一，只接受已审阅的场次名称；未知格式中止，不自动猜测。

逐站 URL、原 HTML SHA256、官方时区、场次数及首末 UTC 保存在 [核验清单](../tools/junior-calendar/session-verification-2026-11-05.json)。原 HTML 仅缓存于 `.cache/junior/`，没有将包含完整成绩等大量无关内容的网页打包进 App。三组特殊排位的最小源字段保存在 `tests/fixtures/junior-calendar-special.json`，供离线回归。

## 特殊场次

- [F2 摩纳哥](https://www.fiaformula2.com/en/racing/2026/monte-carlo)与 [F3 摩纳哥](https://www.fiaformula3.com/en/racing/2026/monte-carlo)：SportsEvent 标题日期为 6 月 5–7 日，但结构化练习与 JSON-LD 子赛事都明确为 **6 月 4 日周四**。保留原赛历 6 月 4–7 日，并用显式 `publishedEventStartDate: 2026-06-05` 记录标题差异。没有把练习推迟到周五，也没有取消全部日期校验。
- 两系列摩纳哥的 `Qualifying A` / `Qualifying B` 分别显示“排位赛 A 组 / B 组”；[F3 蒙扎](https://www.fiaformula3.com/en/racing/2026/monza)的 `Group A - Qualifying` / `Group B - Qualifying` 映射为相同语义的独立 ID，不把两组挤成一次排位。
- [F2 巴库](https://www.fiaformula2.com/en/racing/2026/baku)、[F3 马德里](https://www.fiaformula3.com/en/racing/2026/madrid)继续保留各 6 场。
- [F2 墨尔本](https://www.fiaformula2.com/en/racing/2026/melbourne)练习当地 3 月 6 日 10:00、UTC 是 **3 月 5 日 23:00**；因此校验当地日期不能依赖 UTC 字符串前十位。
- 未来的[卢赛尔](https://www.fiaformula2.com/en/racing/2026/lusail)与[阿布扎比](https://www.fiaformula2.com/en/racing/2026/yas-marina)也有官方明确时刻，按此次读取内容收录。将来改期仍需重新核验维护；当前不会自动改写用户系统日历。

## 赛场日期判断

新增 `JuniorRaceFocus` 使用每站官方时区判断“当前周末 / 下一站”。墨尔本周日结束时，即使 UTC 尚处周日，也应按当地已到周一转到下一站；迈阿密仍在周日时，即使 UTC 已到周一也保留该周末。用户选择的显示时区只改变场次显示，不改变这项赛场日期判断。

2025 日期资料没有已核验时区，不再悄悄以设备日期判断下一站；日期结束提示使用保守的全球日期已过边界。这是日历浏览，不表示比赛实际开赛、完成或延期状态。

## 验证与限制

- 本批定向 13 项通过；全量 **146 passed / 0 failed**。新增测试覆盖分组排位、周四练习标题差异、匹配但错误的 UTC / 偏移、IANA 时区不一致、未知名称、澳洲和美国日期边界、缺失时区与保守结束提示。
- `generate.cjs --check` 与 `git diff --check` 通过；赛历批次 SDK 构建成功（14.185 秒），包含字体配置回调修复的最终构建成功（12.769 秒）。
- 最新 HAP 2,627,611 字节，SHA256：`78D2FDC80735166BCEEB9C8937844916F738CEDA419E967AF096BDD03BFC174D`。
- **本批未完成原生 UI 验收**：前一批 UI 验收后停止专用模拟器；再次启动被 SDK 的 12GiB 系统盘门槛阻止，实际可用约 11.609GiB。本项目已扫描的缓存 / 构建 / 截图总共约 158MiB，即使全部删除也不足以补足差额，因此没有删除文件或操作其他项目模拟器。
- 先前主题、特大字号、受控横屏、日历与 F2/F3 积分联网验证见 [本轮完整记录](RESUME_2026-11-05.md)。那些截图拍摄于此数据扩展之前，不能当作新增 99 场的设备证据。

恢复空间或提供独立设备后，应安装此最新 HAP，检查普通四场、摩纳哥五场、F3 蒙扎五场与特殊六场的排布，切换显示时区及年份，并确认 2025 仍明确未收录时刻。真机安装仍需签名。
