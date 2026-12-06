# HarF1 鸿蒙原生 App 开发框架

本方案以 HarmonyOS 原生手机应用为目标，采用 ArkTS、ArkUI 和 Stage 模型。项目代号为 HarF1；本文记录产品与工程蓝图，包含后续功能设计。基础原生工程已在仓库实现，最低 API 23，编译 SDK 26；当前功能、演示数据与构建方法见 [README](README.md)。资料核实日期：2026-10-12。

核心体验：用户在桌面查看下一场比赛、关注车手或车队的积分，以及赛季进度；打开 App 后查看详情、选择关注对象和配置卡片。

## 产品范围

建议底部使用四个入口：概览、赛季、卡片、我的。

| 入口 | 内容 |
| --- | --- |
| 概览 | 下一场比赛、下一节比赛时间、关注车手/车队、本周末日程 |
| 赛季 | 年份选择、全年赛历、车手积分、车队积分、分站结果 |
| 卡片 | 模板预览、尺寸选择、绑定车手/车队、主题设置、添加引导 |
| 我的 | 默认关注对象、时区设置、外观、数据更新时间与来源 |

赛事详情页展示赛道信息、练习/排位/冲刺/正赛时间及已有结果。车手和车队详情页展示赛季排名、积分、分站表现和历史走势。

第一版包含赛历、车手/车队积分、分站结果、关注对象、本地缓存、桌面卡片。第二阶段加入赛事提醒与积分走势。实时比赛、圈速、进站和遥测作为后续独立功能。

## 卡片设计

以下尺寸是第一版拟采用的布局，最终须确认目标 SDK 与桌面宿主支持。

| 卡片 | 拟采用尺寸 | 主要信息 | 点击行为 |
| --- | --- | --- | --- |
| 下一站 | 2×2 | 分站名称、正赛日期时间、粗粒度倒计时 | 打开赛事详情 |
| 周末日程 | 2×4 | 下一节活动、各节日期时间、冲刺标记 | 打开周末日程 |
| 车手 | 2×2 / 2×4 | 关注车手、排名、积分、距榜首差距 | 打开车手详情 |
| 车队 | 2×2 / 2×4 | 关注车队、排名、积分、两位车手摘要 | 打开车队详情 |
| 积分榜 | 2×4 | 车手或车队前几名，可突出关注对象 | 打开完整积分榜 |
| 赛季进度 | 2×2 / 2×4 | 已完成站数、总有效站数、下一站 | 打开全年赛历 |

每种模板优先突出一个主信息，例如车手卡片以积分和排名为中心。完整榜单、复杂筛选和图表放在 App 页面。先采用文字、数字、车队色和本地占位图，图片资源独立管理，后续替换为可用于产品的素材。

每张卡片都要有数据范围和异常状态：例如“截至第 X 站”、时间待定、暂无积分、离线缓存、数据待更新。不得用演示积分作为真实数据，也不要把未知时间填成当天零点。

## 技术架构

```mermaid
flowchart TD
  J[Jolpica：赛历 / 积分 / 结果] --> B[轻量后端：适配 / 校验 / 缓存]
  O[OpenF1：后续比赛详情] --> B
  B --> R[F1Repository：拉取与持久化]
  R --> D[本地数据库：数据快照 / 卡片配置]
  D --> A[UIAbility + 页面 ViewModel]
  A --> U[ArkUI App 页面]
  U -->|保存关注与卡片配置| D
  D --> F[FormExtensionAbility]
  F --> P[WidgetPresenter：生成卡片显示数据]
  P --> W[Form Kit 桌面卡片]
  W -->|点击携带实体 ID| A
```

采用轻量 MVVM + Repository 分层即可。初期放在一个 entry 模块中，按目录分清职责；出现真正的复用需求时再提取 HAR。

| 层 | 职责 |
| --- | --- |
| 页面与 ViewModel | 导航、加载状态、用户操作、详情呈现 |
| Domain | 赛季、周末、场次、车手、车队、成绩和积分模型；时间与差距计算 |
| Repository | 缓存优先读取、网络同步、重试、请求合并、快照版本判断 |
| 本地存储 | 事务保存数据快照、formId 与配置；进程重启后恢复 |
| 卡片层 | 生命周期、配置读取、显示数据转换、系统卡片更新 |
| 后端 | 数据源适配、统一 ID、共享缓存、分页、限流与数据校验 |

原型可以用 MockRepository，之后通过相同接口切换到 HttpRepository。个人验证阶段可直接连接数据源；对外发布时建议接入共享后端，避免每台设备和每张卡片分别请求上游。

App 主进程和 FormExtensionAbility 进程内存隔离、共享文件沙箱。因此，共用 Repository 代码不代表共用一个内存实例；跨进程以持久存储为准，使用事务和版本管理避免并发覆盖。卡片不依赖主 App 已经打开。

## 建议工程目录

```text
HarF1/
├─ AppScope/                         应用级配置与资源
├─ entry/src/main/
│  ├─ module.json5                   UIAbility / FormExtensionAbility 注册
│  ├─ ets/
│  │  ├─ entryability/EntryAbility.ets
│  │  ├─ pages/                     概览、赛季、详情、卡片配置、我的
│  │  ├─ components/                App 内通用组件
│  │  ├─ viewmodels/                页面状态与交互逻辑
│  │  ├─ domain/
│  │  │  ├─ models/                 统一领域模型
│  │  │  └─ services/               下一节活动、积分差距、时间计算
│  │  ├─ data/
│  │  │  ├─ remote/                 HTTP 客户端、DTO 与数据源适配
│  │  │  ├─ local/                  数据库、快照与配置存储
│  │  │  └─ repositories/           Mock / HTTP Repository
│  │  ├─ forms/
│  │  │  ├─ F1FormAbility.ets        卡片生命周期
│  │  │  ├─ WidgetRegistry.ets       formId 与配置管理
│  │  │  ├─ WidgetPresenter.ets      领域数据 → 显示数据
│  │  │  ├─ WidgetUpdater.ets        更新受影响的卡片实例
│  │  │  └─ pages/                  各个卡片模板
│  │  └─ common/                    主题、格式化、日志
│  └─ resources/base/
│     ├─ profile/form_config.json   卡片模板、尺寸、更新配置
│     └─ media/                     本地图标与卡片资源
└─ backend/                         后续轻量数据服务
   └─ src/                         API、适配器、缓存、同步任务
```

目录表达职责划分，具体卡片页面路径以 DevEco Studio 生成的服务卡片模板为基础配置。

## 数据模型

| 模型 | 关键字段与用途 |
| --- | --- |
| Season | year、有效分站列表；明确区分当前赛季和用户选定赛季 |
| RaceWeekend | id、season、round、name、circuitId、sessions、取消/改期状态 |
| Session | id、weekendId、type、startAtUtc（可空）、实际状态（可空） |
| Driver | 稳定 driverId、姓名、简称；车号与赛季关联，不作为永久 ID |
| Team | 稳定 teamId、展示名称、主题色；保留不同赛季名称 |
| Result | sessionId、driverId、该场 teamId、名次、积分、完赛状态 |
| StandingsSnapshot | season、截至轮次、source、sourceUpdatedAt（可空）、fetchedAt、version、entries |
| WidgetConfig | formId（字符串）、模板、尺寸、赛季模式、年份、车手/车队 ID、主题、时区模式 |
| WidgetViewData | 已格式化的标题、主数值、副文本、强调色、数据状态和跳转参数 |

车手转队时，历史成绩保持当场的车队归属。Jolpica 与 OpenF1 的 ID 通过后端适配层映射为内部稳定 ID，不把接口字段直接暴露给页面。

积分按数据源提供的排名和积分读取，不只按积分重新排序，也不在第一版自行重算计分规则。同轮次的积分也可能修订，所以 version 应依据数据内容或服务端版本变化，不能仅用 round 判断更新。

时间保存为 UTC，展示默认跟随设备时区，并提供北京时间与赛道当地时间选项。倒计时由目标时间与当前时间相减得到。跨午夜、夏令时、用户更改时区和冲刺周末均需正确处理。

“下一节活动”与“下一场正赛”是两种查询。下一节活动可以是练习、排位或冲刺。赛季结束后显示赛季已结束；下一赛季数据缺失时显示待公布。仅根据计划开始时间不能认定活动已经真实开赛或结束。

## 数据源与接口

MVP 主源建议用 Jolpica。它提供赛历、车手积分、车队积分，以及正赛、排位和冲刺结果接口。[Jolpica 接口文档](https://github.com/jolpica/jolpica-f1/blob/main/docs/README.md)

OpenF1 适合后续的圈速、进站和比赛详情。其文档说明历史数据从 2023 年起免认证开放，实时数据需要订阅；车手和车队 championship 接口当前为 beta，且仅支持正赛场次，因此核心赛季积分仍建议先使用 Jolpica。[OpenF1 文档](https://openf1.org/docs/)

后端对 App 暴露自己的接口，例如以下拟定契约；它们不是已有公共接口：

```text
GET /v1/seasons/{year}/schedule
GET /v1/seasons/{year}/standings/drivers
GET /v1/seasons/{year}/standings/teams
GET /v1/weekends/{weekendId}
GET /v1/sessions/{sessionId}/results
```

返回体统一带 season、source、sourceUpdatedAt（如源提供）、fetchedAt、version 和 data。客户端按实体与配置生成卡片显示数据，后端不必为每张卡片重复存一份赛季数据。

上游访问应处理分页、请求失败和限流，并按要求设置应用名与版本组成的 User-Agent。具体配额以上线时文档为准。[Jolpica 接入说明](https://github.com/jolpica/jolpica-f1/blob/main/docs/README.md)、[限流说明](https://github.com/jolpica/jolpica-f1/blob/main/docs/rate_limits.md)

## 卡片生命周期与刷新

1. 添加卡片：读取 formId、模板和尺寸，登记配置；立即返回缓存或明确的空状态。有需要时在受支持的执行窗口内异步补齐数据。
2. 系统请求更新：按 formId 读取配置，合并同赛季网络请求；成功后事务保存快照，通过 Presenter 构建显示数据并更新卡片。
3. App 成功同步：根据数据变化找到受影响的卡片，调用 Form Kit 更新能力，不必重新启动 App 页面。
4. 用户更改卡片设置：先保存该实例的配置，再生成它的显示数据，允许多张卡片各自关注不同对象。
5. 删除卡片：清理对应配置和登记；临时预览卡片与正式实例按 SDK 生命周期处理。
6. 点击卡片：携带实体 ID、赛季与 formId 进入详情或配置页；冷启动与已启动状态都要处理导航参数。

Form Kit 提供定时、定点等托管刷新机制。当前官方配置说明中，updateDuration=N 表示 30×N 分钟，定时优先于定点；开启 dataProxyEnabled 会影响定时与下次刷新，不能把所有机制直接同时开启。实际调度、后台执行时间和可用交互以目标 SDK 文档为准，第一版不承诺秒级桌面直播或锁屏卡片能力。[Form Kit](https://developer.huawei.com/consumer/cn/sdk/form-kit/)、[官方卡片配置](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-ui-widget-configuration)

建议的业务更新策略：

| 场景 | 策略 |
| --- | --- |
| 平日 | 后端低频校验赛历与积分；客户端读取缓存并按过期策略同步 |
| 比赛周末 | 提高后端赛程校验频率，检查改期；客户端仍遵循系统允许的刷新机制 |
| 冲刺/正赛结束后 | 重试拉取成绩和积分，次日复核潜在修订；有内容变化才发布新版本 |
| App 打开或手动刷新 | 拉取新快照，更新本地缓存和相关卡片 |
| 网络或上游失败 | 保留最后成功数据，显示缓存状态和时间，不清空积分 |

后端同步频率与桌面卡片刷新频率是不同的控制面。推送刷新可以后续评估，不能把后端的高频更新当作桌面必定立即刷新的保证。

MVP 倒计时采用日期、固定开赛时间和粗粒度剩余时间，并保持时区标识。更细的倒计时需要在选定 SDK 上验证卡片支持的计时组件、不可见时行为及功耗；不依靠后台常驻轮询实现。

## 实施顺序与验收

| 阶段 | 交付物 | 验收重点 |
| --- | --- | --- |
| 1：卡片闭环 | DevEco 原生工程、模拟数据、下一站/车手/车队卡片、配置页 | 添加卡片、不同实例独立配置、点击进入详情 |
| 2：真实数据 | Jolpica 适配、赛历与积分页、本地缓存、轻量聚合服务 | 时间转换、冲刺周末、截至轮次、真实积分一致性 |
| 3：发布质量 | 全部 MVP 模板、深浅主题、异常状态、冷启动恢复 | App 关闭后卡片可读、离线可用、进程重启不丢配置 |
| 4：功能扩展 | 提醒、积分走势、OpenF1 比赛详情 | 数据时效标识与实时能力边界 |

核心验证包含：跨时区和跨日期显示；同一实体多张卡片；两张卡片关注不同车手；配置保存与数据刷新并发；上游失败；同轮积分修订；赛季结束与新赛季切换；时间待定、取消和改期；卡片移除和预览后的登记清理。卡片生命周期、调度和功耗必须在目标真机验证。

## 鸿蒙参考资料

- [ArkUI 开发入门](https://developer.huawei.com/consumer/cn/arkui/devstart/)
- [Stage 模型与 UIAbility / ExtensionAbility](https://developer.huawei.com/consumer/cn/arkui/arkui-stage)
- [Form Kit 卡片开发服务](https://developer.huawei.com/consumer/cn/sdk/form-kit/)
- [DevEco Studio 创建服务卡片](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/ide-hmos-service-widget)
- [ArkTS 卡片进程模型](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-ui-widget-process)
- [卡片配置与刷新参数](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-ui-widget-configuration)
