# GridWalk 缓存后端

App 默认通过 `https://api.leiyiwei.com` 请求赛事数据。Nginx 提供公网 HTTPS，Gunicorn 监听服务器本机的 `127.0.0.1:8787`。缓存服务和定时任务共用 SQLite，上游 HTTPS 请求由 `upstream.py` 负责。

## 排位分节简讯

`python3 qualifying_brief.py` 从标准输入读取一条已核实的分节事件，输出中文标题、正文和爆冷车手 ID。车手使用 Jolpica 的稳定 ID 和已核对的中文名。Q1、Q2 的输入包含本节第一、完整淘汰名单，以及从本站赛制独立确定的淘汰人数 `expectedEliminations`。采集方只在该节成绩确认后设置 `state: "final"`。计时归零、临时排名、名单缺人或重复时，命令不输出简讯。Q3 传入已确认的本节最快车手，另有已确认的正赛杆位时可传 `gridPole`。

淘汰名单中的车手可携带从本站参赛名单核实的 `teamId` 和中文 `teamName`。若积分前八车手出局，优先报道车手姓名；若该车手和队友同时出局且车队信息一致，优先写车队双车淘汰。普通简讯写本节第一及所有出局车手。句式随分站与分节变化，同场同节重试用词一致。

普通周末从本机 GridWalk 接口读取同赛季上一站的车手积分榜。若本站冲刺赛先于排位，调用方可传入排位开始时冻结的最新积分榜 `standingsAtQualifyingStart`，含 `season`、`round`、`asOf` 和 `drivers`（每项含 `id`、整数 `position`）。`asOf` 必须与事件的 `qualifyingStart` 表示同一时刻，时间包含时区。积分榜缺失时仍输出普通简讯。

### 其他五个系列的排位简讯

同一命令接受 `series`、`season`、`round`、`phase`、`state` 和 `expectedEntries`。采集方已确认该节最终判定时传 `final`。FE 单场对决的官方成绩单发布时即可传 `classification`。用本站该节的实际参赛名单核定人数，退赛、无成绩和取消资格也占一个席位。调用方按返回的 `sectionId` 识别同一节的重试。CLI 每次处理一条输入。

| series | phase | 报道单位 |
| --- | --- | --- |
| indycar | group1、group2、round2、fast12、fast6、lastChance、day1、qualifying | 本站实际排位赛段 |
| wec | qualifying、hyperpole、hyperpole1、hyperpole2 | 每节每个组别一条，传 className；参赛单位用车号及车组名称 |
| fe | groupA、groupB、quarter、semi、final | 两个小组分别输出。每场对决单独输出，quarter 和 semi 另传从 1 起的 heat |
| f2、f3 | overall | 当场排位的最终总表，含分组的周末等待合并总表 |

`classification` 接受完整名次，行含唯一的 `id`、显示用的 `name` 和整数 `position`。无名次的行传官方 `status`，例如 `DNS`、`DSQ`。明确淘汰的行可标 `outcome: "eliminated"`。正文概括头名与名次，结构化输出保留整张表。

也可输入已核实的 IndyCar `sessionReport`（EventsSessionDetails JSON）或 `reportText`（官方 PDF 经 `pdftotext -layout` 输出的文本）。F2、F3 和 WEC 的文本解析器识别最终成绩表。FE 可从最终 Duels Merge 表读取决赛与圈速齐全、无同时间的组别；四分之一决赛、半决赛和决赛各用单场官方 CLASSIFICATION 作为 `reportText`，以表中两人的所列名次判定胜者。单方缺少有效圈速但已有明确名次时仍出稿。同一次对决后续收到最终成绩沿用同一 `sectionId`。出现删圈、无圈速或特殊判罚而文档不足以判定时，使用官方确认的完整结构化名次。比赛日采集由下述监听器执行。

## 六个系列的赛段监听

`gridwalk-session@.timer` 为 F1、F2、F3、FE、IndyCar 和 WEC 各启动一个独立任务。定时器约每 30 秒唤醒一次，采集器按开赛窗口、上游更新时间和失败次数决定是否访问数据源。主机需要 Poppler 的 `pdftotext`、Python 虚拟环境和 `requirements.txt` 中的依赖。

| 系列 | 开赛依据 | 成绩依据 |
| --- | --- | --- |
| F1 | Sky Sport 当站图文直播中明确宣布开赛的条目 | Q1/Q2 使用可核对头名和完整淘汰名单的分节快讯，练习、排位最终成绩、冲刺和正赛使用 FIA 成绩单 |
| F2、F3 | 官方计时的 Started 状态 | 练习、冲刺和主赛等待 Finalised 与有效名次表。排位等待 FIA 当场最终成绩单 |
| IndyCar | 官方计时中匹配当前场次的首面绿旗 | 观察到官方确认成绩后，读取对应场次的正式成绩表 |
| FE、WEC | Al Kamel 公开直播中的赛段活动状态和开赛时钟 | FE 对决逐场读取 CLASSIFICATION，练习和正赛等待正式分类。WEC 按组别读取正式成绩 |

赛历用于确定查询窗口。红旗恢复、比赛预告和临时排名不会单独触发简讯。上游没有可核实的开赛或成绩信号时，该条可能缺失。FE/WEC 的直播和成绩表各自保存进度，一项超时后另一项可以继续采集。

简讯与采集进度保存在 `/var/lib/gridwalk-cache/session-watch.sqlite3`。重复采集沿用同一条简讯，已发布的头名或前三更正时保留新修订。新部署仅记录服务器端简讯，手机通知需另行接入 Push Kit。

`systemctl list-timers --all 'gridwalk-session@*'` 查看六个定时器。通过 `journalctl -u gridwalk-session@fe.service` 查单项运行日志。在服务器的 `/opt/gridwalk-backend` 下运行 `sudo -u gridwalk .venv/bin/python session_watch.py fe --recent` 查看最近 20 条 FE 简讯，其他系列可替换代号。

## 行为

历史档案接口 `GET /history/{series}/seasons.json` 返回已导入的赛季，`GET /history/{series}/{season}.json` 返回一个赛季的分站、完整分类和积分表。支持 `f1`、`f2`、`f3`、`wec`、`fe`、`indycar`，尚未导入的系列返回空列表。

F1 已部署 F1DB v2026.20.0 的 77 季数据。重建时按 [历史档案说明](../docs/CHAMPIONSHIP_HISTORY.md) 运行导入器，将输出 `f1-*.json` 放入 `/var/lib/gridwalk-cache/history/`，文件应可供 `gridwalk` 服务读取。每个文件上限 2 MB。历史文件可从固定来源重新生成，SQLite 备份覆盖的是请求缓存。历史接口读取预先导入的文件，打开 App 不触发上游抓取。

- F1 赛历、积分和赛果取自 Jolpica。F2/F3 的接口提供官方车手及车队积分。
- `/series/{f2|f3|indycar|wec}/{赛季}` 和 `/series/fe/{跨年赛季}` 返回分站 JSON。F2/F3 读取 FIA 的网页成绩表，冲刺赛和多场主赛各有独立 ID。网页缺表时使用已经核对且保留来源链接的正式分类补录。其他采集器分别读取 FIA Formula E 计时文件、IndyCar 赛事接口和 WEC 的 Al Kamel 计时文件。响应中的 `source`、`coverage` 与 `gap` 标明来源和覆盖范围。
- 各采集器独立轮询。历史赛季逐季补录，成功后每周复核。首次请求缺少成绩缓存时，有已公布赛历的赛季返回赛历和空成绩表，其他缺少资料的赛季返回 HTTP 503 并排队。成绩采集成功后优先返回 SQLite 中的数据。距离已公布的首站超过一周时，每天复查一次赛历。
- 仅接受白名单路径和有界 `limit` / `offset`；不提供任意 URL 代理。
- SQLite 保存成功响应。F1、青年积分和进行中的区域赛季在 15 分钟后标为过期，采集器可提前至 7 分半刷新。区域历史赛季的有效期为 7 天，距已公布首站超过一周的赛季为 1 天，未来尚无首站日期的赛季为 1 小时。
- 采集缓存响应通过 `X-GridWalk-Cache`、`X-GridWalk-Age` 和 `X-GridWalk-TTL` 报告状态、年龄和有效期，单位为秒。过期仍返回上次成功的正文。已公布赛历单独返回来源和文件版本时间。
- 采集完成时，在同一事务中保存原始赛果和包含补录信息的 App 响应。某季的原始数据、相关补录文件或来源开关变化后会重新生成。升级前的缓存可在首次读取时补齐。
- F1 快照可显示过期缓存，并标注数据可能不是最新。
- 青年赛事当季积分优先预热。旧榜内容校验失败时按请求单独退避，同一官网的当季车手榜和车队榜仍可刷新。已公布的比赛分类人数减少时保留上次结果，采集日志可查看被拒绝的修订。
- FE 使用 `/series/fe/season-9` 这样的序号路径，原跨年路径继续可用。区域赛果按系列和赛季保存在手机数据库，重新打开或离线时可读上次成功的结果。
- F1 和青年赛事积分首次请求可以同步回源。整季分站采集由后台执行。
- 未命中的请求同时进入有界持久队列，后台使用更长超时重试，避免慢接口永远无法首次缓存。
- 成功响应在事务中替换；格式错误、年份/站次错误、空响应覆盖已有数据、积分站次倒退均保留旧数据。
- 普通响应最多保存 256 个，每个最多 1 MB。分站赛季单独保留，每季最多 2 MB。每日 SQLite 在线备份保留 7 份。
- F2/F3 保留官方 HTML 文本以兼容 App 解析器，以纯文本响应避免浏览器执行上游脚本。后台验证来源和积分覆盖，App 继续验证两张积分表一致性。
- F2/F3 已核验的年终档案直接返回 JSON，响应头 `X-GridWalk-Source` 为 `fia-final-document`。车手和车队响应各含本榜的 `rows`、终局站次及 FIA 原文链接。已公布赛历的响应带 `coverage: published-calendar`。修改 App 内的预告赛历后，在仓库根目录运行 `node tools/junior-calendar/export-backend.cjs` 同步后端副本。

## 部署

Ubuntu 24.04，需要 Python 3.12、python3-venv、curl 和 CA 证书。
需要 `dnsutils` 提供 `dig`：当前服务器的内网 DNS 对 F2/F3 官方域名返回 SERVFAIL，
服务仅对这两个域名通过公共 AliDNS 查询动态 IPv4；仍使用原域名验证 TLS 证书，
不修改系统 DNS、不固定 CDN IP。其他来源使用系统解析。
按仓库相对路径上传 `backend/`、`shared/`、`tools/junior-calendar/calendar-source.json`、`tools/junior-standings/archive-*-source.json` 和 `entry/src/main/resources/rawfile/regional-season-standings.json`，在 backend 目录执行以下命令。

```sh
python3 -m unittest discover -v
sudo sh install.sh
sudo systemctl start gridwalk-refresh.service
curl -fsS http://127.0.0.1:8787/healthz
sudo systemctl start gridwalk-data-check.service
journalctl -u gridwalk-data-check.service -n 10
```

安装脚本使用独立 `gridwalk` 系统用户，代码在 `/opt/gridwalk-backend`，缓存和备份在
`/var/lib/gridwalk-cache`。原来的 `/home/admin/gridwalk-backend/.venv` 保留不动。

API 启动前运行 `cache_database.py`，在事务内升级旧库并启用 SQLite WAL，使采集写入期间的请求仍可读取已提交的数据。如果已有读连接妨碍切换日志模式，本次启动沿用现有模式，下次启动重试。各定时任务也支持独立初始化空库。每日在线备份将已经提交的 WAL 数据写入独立的 SQLite 快照。

`/healthz` 检查 API 和数据库。另有 `gridwalk-data-check.timer` 每 15 分钟读取实际数据接口，检查榜单、已公布赛历、当季成绩及 F1 历史档案。接口缺数据、两张积分榜站次不同，或当季缓存超过一小时，巡检会以失败状态退出并在 journal 中列出对应路径。

```sh
sudo systemctl status gridwalk-cache gridwalk-refresh.timer gridwalk-backup.timer
sudo systemctl list-timers 'gridwalk-series@*'
sudo journalctl -u gridwalk-cache -u gridwalk-refresh --since today
sudo systemctl restart gridwalk-cache
sudo systemctl start gridwalk-backup
```

重复部署不会清空 SQLite 数据。停止服务：`sudo systemctl stop gridwalk-cache gridwalk-refresh.timer gridwalk-backup.timer`。

在独立的备份电脑运行 `python scripts/pull-backup.py admin@SERVER BACKUP_DIRECTORY`，可拉取最近一次已完成的 SQLite 快照及服务器历史 JSON。脚本解包校验 SQLite 和历史档案后才替换目标文件，保留最近七个日期。自动拉取需要备份电脑开机、可达服务器且可用现有 SSH 身份登录。

恢复到新实例时，先按部署步骤安装后端。停用该实例的 API、各定时器及正在运行的采集和备份任务。若目标目录已有数据库，将旧库连同同名的 `-wal`、`-shm` 或 `-journal` 文件一并移到备份目录。将已验证归档中的日期命名 SQLite 放到 `/var/lib/gridwalk-cache/cache.sqlite3`，并恢复同级 `history/`，将文件属主设为 `gridwalk`。启动服务后检查本机健康接口、F1 历史档案和各系列赛果，再启用定时器。

## App 验证和切换

本机 SSH 隧道（仅供开发验证）：

```sh
ssh -N -L 127.0.0.1:18787:127.0.0.1:8787 admin@SERVER
node backend/smoke-app.cjs
```

脚本运行真实 ArkTS 数据源和解析器，验证服务器响应契约；它不能替代 HarmonyOS 真机测试。
发布前使用同一脚本验证公网接口：

```sh
GRIDWALK_TEST_URL=https://api.leiyiwei.com node backend/smoke-app.cjs
```

PowerShell 中先执行 `$env:GRIDWALK_TEST_URL = 'https://api.leiyiwei.com'`，再运行脚本。App 更新失败时保留设备缓存，数据出处链接仍指向原始来源。

## 生产 HTTPS 入口

2026-11-26 已启用 `https://api.leiyiwei.com`。Nginx 终止 TLS 后转发到 `127.0.0.1:8787`。HTTP 保留 ACME 验证路径，其余 API 请求以 308 跳转到 HTTPS。

部署模板为 `nginx.conf.template`，将 `YOUR_API_DOMAIN` 替换为正式主机名。赛历、积分与历史使用 GET，App 的差量查询用 POST 请求 `/updates/` 并提交本机版本表，正文上限为 64 KiB。健康检查走服务器本机。证书由 Certbot 的 systemd 定时器自动续期，webroot 为 `/var/www/gridwalk-acme`。续期后的 deploy hook 会校验并重新加载 Nginx。

不会将服务器密码、SSH 私钥或证书私钥写入仓库。

F1 新公布的排位、冲刺和正赛由 `gridwalk-f1-archive.timer` 每 30 分钟检查 Formula 1 官方成绩表，存入 SQLite 独立表 `f1_archive`，与每日在线备份一起保存，不受普通缓存 256 条上限影响。完整的逐站 Jolpica 响应也可补录；空表、部分分页或行数减少不会覆盖已有分类。赛季历史接口在原 F1DB 档案之后合并新分站，单场接口可直接从永久表分页读取。赛后积分榜只采用对应站次的已发布榜单。检查采集日志：`journalctl -u gridwalk-f1-archive.service`。

统一赛季成绩入口为 `GET /series/{series}/{season}`，支持 f1、f2、f3、fe、indycar、wec。每场的 `events[].classification` 提供车手或车组、车队、名次、成绩和可用的圈数、积分等字段。F1 从永久档案返回已公布的正赛、排位与冲刺分类；练习和完整历史仍在 `/history/f1/{season}.json`。缺少准确场次日期时，仅返回比赛周末的结束日期。
