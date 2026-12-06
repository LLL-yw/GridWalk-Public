# HarF1 双机协作

两台电脑通过 GitHub 私库 `LLL-yw/HarF1` 协作。每次开始或恢复 HarF1 任务，包括定时续作，先检查 GitHub 同步状态，再改代码或构建。上次任务的远端检查结果不能沿用。

1. 运行 `git status --short --branch` 检查当前分支、上游和未提交文件，核对 `origin` 是否指向 HarF1。用非交互方式执行 `git fetch origin`，然后比较本地 `HEAD` 与当前分支的上游。Git 网络命令禁用交互登录，设置 `GIT_TERMINAL_PROMPT=0`、`GCM_INTERACTIVE=never`，并用 `git -c credential.interactive=never`。
2. 如果 Git 网络访问失败，用 GitHub 连接器核对同一分支的最新提交。远端提交与本地 `HEAD` 相同即可确认该分支没有待拉取提交。远端有新提交但无法下载，或无法确认远端状态时，说明原因并先做不依赖同步的只读工作。
3. 工作区干净且仅落后时，用 `git merge --ff-only @{upstream}` 快进。存在未提交改动或分支分叉时，先查看远端变更与本地差异，确认如何整合双方工作。保留已有改动，避免强制覆盖、自动藏匿未提交文件或改写共享历史。无法安全整合时，说明涉及的文件和需要的决定。
4. 获授权推送时，推送前再核对远端分支，处理另一台电脑新提交的变更。只提交并推送该次工作所需的文件。交接时说明当前分支、最后确认的 GitHub 提交，以及仍留在本机的未提交或未推送改动。

## 六个系列的功能一致性

涉及首页、赛季页、赛果详情、关注对象和桌面卡片的改动，同时核对 F1、F2、F3、FE、IndyCar、WEC。相同功能使用用户已指定的交互和数据规则；未指定时，统一到现有实现中体验较完整的一版。组别、杆位归属和积分按各赛事规则处理。
卡片使用同一场次最新公布的成绩，暂定成绩即可计入；正式成绩和后续改判替换同一场次后重算。预览与桌面沿用相同统计和简洁标签。检查时覆盖暂定、转正、改判、重复刷新和离线重开。

## 正式域名备案状态

2026-11-26 所有者确认备案通过。App 生产地址为 `https://api.leiyiwei.com`，DNS 指向北京实例，Nginx 提供 HTTPS。可用 `GRIDWALK_TEST_URL=https://api.leiyiwei.com node backend/smoke-app.cjs` 检查六系列的公开接口与赛果增量。服务器本机的 `127.0.0.1:8787/healthz` 用于 SSH 巡检。

## 2026-11-21 给下一个 agent 的交接

先读 [数据源与接口](docs/GRIDWALK_DATA_SOURCES.md)，再读 [上架进度](docs/GRIDWALK_RELEASE_PROGRESS.md)。下面是冷启动所需的同一份事实，避免只打开本文件时漏掉。

GridWalk（仓库目录仍叫 HarF1）是免费、无广告的 HarmonyOS 应用，包名和签名已由所有者在真机装过。数据流是：页面和卡片读本地缓存；需要新数据时打 `https://api.leiyiwei.com`；`backend/cache_service.py` 再访问 Jolpica、F2/F3 官网、Formula E Pulselive、IndyCar `/api/results`、WEC Al Kamel 的公开清单和终局 CSV。`api.formula-e.pulselive.com` 现在公网解析失败（授权 DNS REFUSED）。FE 分站名次改读维基各场 ePrix 的 Race 表，积分榜读维基赛季页。WEC 选择器里 2018-2019 和 2019-2020 各是一季，其余是单年；FE 全部显示成 `2014-2015` 这种跨年标签。维基文字是 CC BY-SA 4.0，页面要带文章链接。`GRIDWALK_OFFICIAL_SOURCES=none` 时三家官方源都关。采集缓存按赛季判断时效，当季通常为 900 秒，区域历史赛季为 7 天。响应头 `X-GridWalk-TTL` 给出有效秒数，`X-GridWalk-Cache` 为 fresh 或 stale。

共用赛会字段：`events[].id` 是稳定键（系列、年、上游 id），`status` 是 scheduled/completed/cancelled，`classification[]` 含名次、车号、车手或车组、车队、组别、圈数、差距、积分、发车位和退赛原因，`standings[]` 是车手或车队榜。空数组要显示空状态。

赛季上界由前端 SeasonWindow 和后端 season_window 统一计算。区域系列和本机历史档案联网前都查询 PrivacyAccess。历史档案优先读取 /history/，离线回退到随包数据。

测试：`node --test tests/*.test.cjs`，`node tools/junior-calendar/generate.cjs --check`，`node tools/media/verify.cjs`，以及在 `backend/` 里跑 `python3 -m unittest test_series_meetings.py test_series_official.py test_cache_service.py`。Windows 编译用 `./scripts/build.ps1 -DevEcoHome 'E:/DevEco Studio' -Task assembleHap`。

约定：新日志用 hilog；不要新写死赛季或 norris/mclaren；分站用稳定 id；没有数据就空状态。

master 已整合 #3 隐私、#4 赛季和 #5 区域赛果。#1 和 #2 为历史分支。

所有者决定：应用永久免费，所以 Jolpica 的 CC BY-NC-SA 可用；接受官方成绩源的下架风险；照片版权不是问题；签名和真机安装已完成；隐私政策已写在华为托管里。剩下的缺口：Formula E 单场名次可能仍缺，WEC 没有积分 CSV，IndyCar 没有车队榜。

真机复查各系列的「查看赛果」、切换场次时的列表和返回位置、首页悬浮按钮，以及设置中的「数据来源与许可」。最近读取的赛事应保留实际使用的上游链接。切换来源后继续核对名次、圈数、车组和组别。

## 测试包和上架包

所有交付测试用的 HAP 默认用 `./scripts/build.ps1 -Task assembleHap -Product networkTest -BuildMode debug` 构建，便于在未取得系统托管隐私同意时实测服务器请求。上架交付使用 `default` 产品的 release APP，继续通过 PrivacyAccess 检查用户同意。测试 HAP 单独标注 networkTest。
