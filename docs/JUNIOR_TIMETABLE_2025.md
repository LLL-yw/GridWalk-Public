# 2025 F2 / F3 历史计划场次

核验日期 2026-11-06。F2 14 站 57 场，F3 10 站 42 场，共 99 场；与 2026 的 99 场分别维护。原来的周末日期保留，新增每站赛场时区和该年文件发布的计划场次。App 标为“FIA 历史计划赛程”，不把它们作为实际发车或完赛记录。

## 来源与修订

原系列官网 `/racing/2025/<赛站>` 全部 24 页返回 404。实际采用 [FIA F2 2025 赛事文件](https://www.fia.com/documents/championships/formula-2-championship-44/season/season-2025-2071) 和 [FIA F3 2025 赛事文件](https://www.fia.com/documents/championships/fia-formula-3-championship-1012/season/season-2025-2071) 中的赛程表及 VISA 附件；VISA 附件经常附带完整初版时间表。

部分修订仅包含周六 / 周日，不能拿最后一个 PDF 覆盖整个周末。候选按官方发布时间倒序，对每个系列、每个当地日期选择最新的完整日表，较早文件仅补缺失日期；不逐场叠加已被新表移除的旧排位。共使用 18 份文档的 43 页，对选中行及日期进行 PDF 原始栅格裁片目视核对，已确认 99 行、分组排位、红字修订和第一列开始时间。未把结束时间或维修区开放时间当作开赛时刻。

来源 URL、SHA256、具体页码、文件发布时间以及当地 / UTC 成对事实保存在 [审核清单](../tools/junior-calendar/timetable-2025-source.json)。源 PDF、全部候选和三幅完整审核裁片位于 `.cache/timetables-2025` / `.cache/timetables-f3-2025`，不打包原文件或复制完整日程表。曾发现候选采集脚本的序号缓存冲突，已在导入前改用赛事名和来源 URL 哈希缓存，并重新采集、校验赛事身份；错误候选未导入 App。

## 关键事实与语义

- 墨尔本 F2 练习当地 3 月 14 日 10:00，UTC 为 3 月 13 日 23:00；不以 UTC 日期误判当地周末。
- 两系列摩纳哥保留 5 月 22 日周四练习和周五 A / B 分组排位；F3 蒙扎也保留两组独立排位。
- 斯帕 F3 的已发布修订为周五当地 14:00 练习、19:10 排位；没有回退到较早文件的上午时刻。
- [墨尔本 F2 主赛取消决定](https://www.fia.com/system/files/decision-document/2025_melbourne_event_-_decision_-_race_2_-_cancellation.pdf)：保留原计划时间，标记“已取消”，不得生成开赛提醒，也不作为下一场。
- [斯帕 F3 主赛官方报告](https://www.fiaformula3.com/en/latest/article/feature-race-benavides-heads-field-after-red-flag-stoppage-in-spa.uBnjAtUFq4tBRskDnLRIx)：标记“红旗后未恢复，未分配比赛积分”，保留该报告的分类语义，不擅自改成无分类的取消。
- 所有时间均为计划时间，并非对其余场次实际发车 / 完赛状态的完整审计；已核验异常单独说明。没有从 F1 或 2026 复用场次。

IANA 时区按确切赛场配置，使用 `Intl` 的该日历史规则转换，之后把 UTC 转回当地日期和时刻逐场验证。澳洲跨日、欧洲夏令时、海湾地区时间分别检查。未知、重复、缺组、来源不符或换算不一致会阻止导入。

## 维护与验证边界

```powershell
node tools/junior-calendar/import-timetables.cjs --check
node tools/junior-calendar/generate.cjs --check
node --test tests/junior-calendar.test.cjs tests/junior-timetable-import.test.cjs tests/junior-race-focus.test.cjs tests/calendar-appearance.test.cjs
```

定向 26 项通过；SDK 构建结果及最终全量回归见 [持续开发交接](LONG_RUN_2026-11-05.md)。这些测试验证实际领域 / 导入实现，原始 PDF 裁片属于来源核验，均不能冒充原生 UI 截图。最新页面尚未在设备上验收；专用模拟器受系统盘 12GiB 门槛限制，真机握姿、200% 字体与折叠屏仍未验证。
