# 分站线路与离线模型

分站页读取随包的 `rawfile/event-tracks/index.json`。同一布局共用一份 WebP 。

F1 按 F1DB 的赛季、轮次和 `circuitLayoutId` 配对，原图固定在提交 `9dbbb9f67dc5fa3d499061efb56d24aa4f1e261d`。F2、F3 依据同周末同场地的赛事日程及赫雷斯独立分站记录。FE、IndyCar 和 WEC 用后端分站 ID 对应当场报道或带适用年份的场地图。在设置的「数据来源与许可」中可以查看作者、许可及对应资料。2020 年柏林、长滩电动方程式短赛道、茂木椭圆与公路赛等例外保存在逐场索引中。

## 更新模型

1. 准备 F1DB 的 `f1db-json-splitted.zip`、同一提交的 `src/assets/circuits/black` 和含 `series-*.json` 的离线赛历快照。
2. 顺序运行 `collect-race-diagrams.py OFFLINE CACHE`、`collect-venue-layouts.py CACHE`、`match-race-diagrams.py CACHE OFFLINE`、`collect-layout-files.py CACHE`。赛会特殊布局和日期差异记录在 `reviewed_layouts.py`。`unmatched.json` 列出仍待核实的记录。
3. 用 `node raster-layout-originals.cjs CACHE/files CACHE/raster` 栅格化原图，运行 `trace-race-diagrams.py CACHE`、`node extract-svg-courses.cjs CACHE BROWSER_EXECUTABLE` 和 `extract-raster-courses.py CACHE`。比对源图和取线结果，选择对应的矢量元素、墨色或人工描线。原图校验值保存在 `reviewed-originals.sha256.json`，文件变动后须重新核对。制作用到 Python 的 requests、BeautifulSoup、lxml、Pillow、NumPy、OpenCV，以及 Node 的 sharp、Playwright。
4. 用 `render-regional-library.py CACHE REGIONAL.json` 生成已核实的区域线路，再用 `build-event-library.py F1DB_ZIP SVG_DIR OFFLINE GEOMETRY.json --regional REGIONAL.json` 合并至随包索引。

布宜诺斯艾利斯第一版布局的 F1DB 原图把线路分成九段。用于生成网格的单圈路径按端点连接，保存在 `reviewed-f1-paths.json` 中。采样器会拒绝含多个移动起点的路径。泽尔特韦格原图最后一个移动命令没有绘制线段，已从采样输入移除。

对已核验的位图取线，在标准化到 464 单位后按 1.05 单位容差简化边缘。德拉伊耶 2018 布局和圣保罗电动方程式布局直接从对应地图沿正赛路线描线。原生矢量路径保持原有弯道。海报的线宽按图面尺寸归一化，在高分辨率绘制后缩小。
