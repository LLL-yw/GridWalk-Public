# GridWalk 首次上架与备案操作

2026-11-19 补充：开发者已完成签名，并在真机安装运行。隐私声明已写入华为标准化隐私声明托管，首次启动由系统弹出标准同意框。应用内「我的」提供「隐私声明」，若托管结果里有用户协议再显示「用户协议」。链接来自 `privacyManager.getAppPrivacyMgmtInfo()`，不写死网址。未同意 `FULL_MODE_AGREED` 前，赛季刷新、新赛历、F2/F3 积分和分站赛果不发起网络请求，继续显示缓存或空状态。同意后的公共事件 `usual.event.PRIVACY_STATE_CHANGED` 再触发加载。从 0.1.17 起，错误码 `1006700003`（未托管或模拟器不支持）只在 Debug 构建中允许联网。Release 保留本地数据浏览，等到服务返回同意结果再联网。卡片刷新只读本地缓存，并在同意前跳过任何新增的联网。

未上架前若要在真机 debug 包上模拟弹框，只在本地临时修改 `entry/src/main/module.json5`，不要提交真实托管网址。构建模式必须是 debug，且只在真机生效：

```json5
"metadata": [
  { "name": "appgallery_privacy_hosted", "value": "1" },
  { "name": "appgallery_privacy_link_privacy_statement", "value": "https://www.example.com/" },
  { "name": "appgallery_privacy_link_user_agreement", "value": "https://www.example.com/" }
]
```

`appgallery_privacy_link_user_agreement` 可选。模拟器不支持该服务。说明见[隐私管理服务](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/store-privacy/)。

## 1. 用已实名认证的个人账号创建 APP ID

1. 打开 [华为 HarmonyOS 开发者中心](https://developer.huawei.com/consumer/cn/)，登录已完成实名认证的个人账号。进入 **开发者管理 → ID、证书和 Profile → APP ID**。在 APP ID 列表左上角切换到 **HarmonyOS**，点右上角 **创建**。若已有同包名的记录，打开那条记录核对团队与应用资料。
2. 在新建页面使用下表填写。创建后在详情页保存 APP ID 和包名。APP ID 由平台生成，备案所填的鸿蒙应用标识使用工程包名。若后续版本分发页提示尚未关联待发布应用，选择刚创建的 APP ID 关联 GridWalk。

| 字段 | GridWalk 首版 |
| --- | --- |
| 平台与类型 | HarmonyOS 应用 |
| 应用名称 | `GridWalk` |
| 包名 | `com.harf1.pitwall` |
| 应用分类 | 应用。商店细分类选择与赛车赛事信息查询相符的一项 |
| 默认语言 | 简体中文 |
| 支持设备 | 手机、平板 |
| 上架主体 | 已完成实名认证的个人账号 |

[华为创建 HarmonyOS 应用指引](https://developer.huawei.com/consumer/cn/doc/app/agc-help-create-app-0000002247955506/)

## 2. 核对当前提交版本的联网说明

GridWalk 1.0.0 默认构建使用 `https://api.leiyiwei.com` 刷新赛事数据。App 优先展示随包档案和本地缓存。获得系统托管隐私声明的完整模式同意后，才在需要更新时发起请求。服务端负责六系列上游采集。来源链接由用户点开，日历导出由用户发起。填写商店与备案资料时，请以实际服务域名、接入商及开发者账户显示的备案状态为准。

## 3. 确定签名并提交备案

1. 在 DevEco Studio 26 中选择 **构建 → 编译 Hap(s)/APP(s) → 编译 APP(s)**。命令行也可在项目根目录运行 `./scripts/build.ps1 -Task assembleApp`，生成 Release `.app`。
2. 在 **构建 → 上传产物** 中登录同一账号，选择已构建的 `.app`，确认个人团队和 `com.harf1.pitwall`。选择用于测试和发布的 AppGallery Connect 路径时，DevEco 会使用云托管签名重新签包。若在自定义路径使用自己的发行证书，选择对应发行证书和发行 Profile。备案用的公钥和指纹必须来自这一发行签名证书。
3. 在开发者中心证书页下载对应发行证书 `.cer`。若文件为证书链，另存一份，只保留最终应用证书。Windows 双击打开复制 **详细信息 → 公钥** 和 **详细信息 → 指纹**，按照接入商页面要求填写。
4. 在确认可受理的接入商备案系统办理 **首次 APP 备案**，按页面校验填写个人主体资料、名称 `GridWalk`、平台 **鸿蒙**、包名、发行证书公钥和指纹、接入信息及服务内容。可以把服务内容描述为“提供赛车赛事赛历、赛果和积分查询，并提供本地桌面卡片及用户主动设置的日历提醒”。按要求完成核验并提交。备案通过后，在开发者中心的应用发布流程中填写备案信息，核对主体、名称和包名一致。

[DevEco 官方签名与上传](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/ide-publish-app/) · [鸿蒙公开证书特征信息](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/fill-in-app-feature-information) · [华为 APP 备案指引](https://developer.huawei.com/consumer/cn/doc/App/50130/)

## 工程交接

- 首次正式版使用 `1.0.0`、版本代码 `71`，包名为 `com.harf1.pitwall`。发布产物采用 `default` 产品和 `release` 模式，交付的 HAP 从同一 APP 提取。
- 工程没有关联本地发行签名。开发者以同包名的既有发行身份完成签名，随后在真机验证从旧版升级、首次启动的托管隐私弹窗、同意后联网与再次离线启动，再提交应用市场。
