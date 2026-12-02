# 更新日志

本项目所有值得注意的变更都记录在这里。格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。`version.json`、脚本文件头 `-- @version:` 与 Release tag 三者必须一致。

## [未发布]

暂无。

## [1.0.17] - 2026-12-02

### 修复

- **内封字幕本来就是正确的白字黑边，却被套用预设**：片头第一句字幕事件常是带 `\fad(1000,200)` 的职员表，检测重试链在淡入中（透明度 ~70%）就采样——半透明字形只有深色描边混色像素能过差分阈值，白色字芯被排除，把标准白字黑边混成「主色 #728392 · 描边 #0E2232」的灰蓝彩色，误判后强行套了黑白预设。现 `sub-text-ass` 含 `\fad(` / `\fade(` 的事件不采样，每 1s 重试等干净对白（不消耗重试额度）；连续跳过 3 次后照常采样，保住每句对白都带 `\fad` 的彩色字幕仍能自动转黑白。跳过计数 per-file，换文件 / 换轨 / 手动重检时清零。
- **左上角报告与其他消息堆显示**：旧实现临时把全局 `osd-align-x/y` 改成 left/top 再 `show-text`，报告与其它脚本 / 本脚本底部提示共用同一个 show-text 消息栈（互相顶掉；对齐被劫持窗口内其它消息也被画到左上角），还会被黑边贴合的空白微扰清掉、需要「补报告」补救。现改用脚本私有 `osd-overlay`（`ass-events`，`\an7` 左上角锚点、OSD 720p 基线缩放），与 show-text 流量完全隔离：互不顶掉、互不清除、不再碰 `osd-align-*`；`refresh_barfit()` 的补报告路径随之删除；`end-file` 显式清掉报告与定时器，旧文件的报告不挂进新文件。`report_shown` / `last_report_show` / `show_report` / `show_keep_original` 语义不变。

### 改进

- `tools/sub-style-test.lua` 新增 **T62**（`\fad` 职员表轮次不采样不套预设不出报告、干净对白轮次采样并报「保持原样」）、**T63**（连跳 3 次后第 4 次照常采样：每句 `\fad` 的彩色字幕仍转黑白）；按新行为改写 T32（永不改 osd-align + 报告进 overlay）、T37（报告时长 = 移除定时器延迟跟随 `report_ms`）、T48（空白微扰后 overlay 仍存报告）、T57①；stub 新增 `create_osd_overlay` / `timer_durs`。单测 458 → **466 条全绿**。
- 架构文档新增 **§25**（两截图报障的真机复现时序表、采样物理根因、两条修复的不变量与门禁矩阵）。对外 API 版本仍为 `1.0.0`，字段与白名单不变。

## [1.0.16] - 2026-11-23

### 修复

- **中日双语字幕被自动转成同字号、两行贴在一起**：`sub-ass-style-overrides` 的 `Fontsize` / `PlayResY` 是解码器级共享项，会改写整张 ASS 样式表，把字幕组原本「中文大、日文小」的多 Style 层级压成同一个字号；同时把两轨一起做 Y 位移，使原本分开的两行贴到一起。用户截图对比确认：脚本开启后两行一样大且几乎重叠，点「恢复默认」后字幕组自带的字号/行距正常。
- 识别为中日双语后关闭共享 `Fontsize` / `PlayResY` 通道，并让黑边贴合不再接管双语文件：**双轨**交给 mpv 原生 `sub-pos` / `secondary-sub-scale`（`dual_layout_scale` 默认 `0.8`）分开中文与日语；**单轨双语**完全不写 ASS 字号/坐标覆盖，保留原样式表和原始行距。双语状态按文件生成，`end-file` / `file-loaded` 清零，不跨文件泄漏。
- 语言识别补上常见内封轨 title：`简体中文` / `繁体中文` / `中文` / `汉语`、`日本語` / `日文` / `日语`，以及 `Chinese` / `Japanese` 等英文写法；此前只认 ISO 码，`track-list.lang` 为空时双语布局完全不触发。
- 单轨双语识别双路：ASS `Style:` 名含 Chinese/Japanese/CN/JP 等语言标记，或对白同时出现日文假名与汉字（UTF-8 字节判据）。后者在字幕到齐后撤回先前写入的样式覆盖，并恢复 mpv 原生分轨/原生样式。

### 改进

- `tools/sub-style-test.lua` 新增 **T61**（双轨 title 识别、`secondary-sub-scale=0.8`、无 `Fontsize`/`PlayResY` 覆盖、单轨多 Style 不压平、文本兜底识别后清场）；单测 446 → **458 条全绿**。
- `tools/sub-style-mkv-fixture.py` 支持 TrackLanguage（`lang=`），`tools/sub-style-probe-tracks.lua` 新增 `MODE=bilingual`，E2E 新增第 **5n** 组（7 条）验证真机双轨双语不写共享覆盖、日语用原生 scale、两轨位置差 25%；独立仓库全套 **325 条 PASS / 0 FAIL**（5a–5m 旧用例 318 条保持全绿）。
- 架构文档新增 §24；README / AGENTS / CONTRIBUTING / API 契约同步版本、测试数字与「双语不压平」约定。对外 API 版本仍为 `1.0.0`，不新增字段或动作。

## [1.0.15] - 2026-11-08

### 修复

- **「对话字幕有一部分在视频外了」**：用户截图（960×540）里底部对白从 `y=518` 延伸到 `y=539`，末两行仍有 177~182 个近白像素，字形下半截被画面下边缘直接截断；顶部 signs 完整、画面里没有连续纯黑边，所以不是「没进黑边」，而是 `\pos` 对白盒底越过了视频帧。真机复现（640×360、上下 24px 内嵌黑条 / 无黑条两种夹具）：`sub-pos=100 → ratio 1.000` 时对白 `y342..354` 完整；`110 → 1.106` 只剩 `y357..359` 5 行；`120 → 1.213`、`150` 时整条消失。根因是 v1.0.11 `PlayResY` 位移通道的手动分支旧上限 `2.0`（`ass_y_ratio()` 与 `refresh_barfit()` 反解各一处）放任把字幕推出画面。
- 新增 conf **`ass_pos_shift_max=1.06`**（有效范围 `1.0~1.5`，越界 / 非数字回退 `1.06`），由 `y_ratio_limit()` 统一供值：手动 1% 微调 / pos 预设 / 黑边贴合反解三条来源都钳到该上限；默认 1.06 留描边余量，同时容得下黑边反解出的 1.057。到上限继续点下移时明确提示「已到画面边界：再下移会让字幕落到视频外，位移已停在上限」，不再静默吞掉点击。`Fontsize` 同比反向补偿保持物理字号。

### 改进

- 对外 API 版本仍为 `1.0.0`，只读快照新增 `ass_y_limit`（生效上限），`state.ass_y_ratio` 恒 ≤ 该值；不新增 `script-message` 入口、不改白名单。见 `docs/api-uosc-subtitle-style.md` §3 / §6。
- **纳入正式测试流程**：新增 `tools/sub-style-probe-bounds.lua`（`SUBSTYLE_BOUNDS_KIND=bars` / `nobars`），用 `screenshot-raw('subtitles')` 与 `('video')` 差分统计 TOP / BOT 双波段；判据同时检查像素数 ≥ 基线 75%、盒高不缩水、`y0 >= 0`、`y1 <= h-1` —— 只看 `y1` 会漏判「贴边裁切」。`tools/sub-style-e2e.py` 新增第 **5m** 组（两夹具：基线 → pos 110 → 连续两次 nudge 1% → pos 150 → pos 100 复位），各 `PROBE SUMMARY pass=18 fail=0 ALL_OK`。旧探针 `sub-style-probe-fontsize.lua` / `sub-style-probe-shift.lua` 里期待 ratio `>1.4`、位移 `>=20px` 的断言同步改为「钳在 1.06、位移 2~8px 且完整在帧内」。
- `tools/sub-style-test.lua` 新增 **T60**（conf / 脚本默认值、API 字段、pos 110/150 钳位、连续 12 次 nudge、非法配置回退、自定义 1.03 / 1.2、黑边反解双上限、边界提示、Fontsize 补偿）；因 Lua 5.1 单 chunk 200 局部变量上限，`REAL_IO_OPEN` 刻意用全局保存真实 `io.open`。单测 412 → **446 条全绿**；语法 40 → **41 个文件 FAIL 0**；conf 静态门禁 PASS（52 项）。
- ⚠ v1.0.14 起「保持原样」默认静音，依赖左上角 OSD 像素 / `report_shown` 的 E2E 轮次（B/E 预设、5k 切轨）显式加 `--script-opts=uosc_subtitle_style-show_keep_original=yes`；默认静音本身由 T27d / T27e 守。
- 架构文档新增 **§23**（截图判据、真机复现表、根因旧代码、修复后的三重判据与门禁矩阵）；README / AGENTS / CONTRIBUTING 同步门禁数字。

## [1.0.14] - 2026-11-08

### 改进

- 「保持原样」（标准白字黑边 / 双语不改色等未套用自动预设的情形）的左上角检测报告**默认不再弹出**——常用片源每次切轨都刷「非彩色字幕，保持原样」很干扰观看。新增 conf `show_keep_original=no`（设 `yes` 恢复），与总开关 `show_report` 是「与」关系；套用了预设仍照常显示。
- `runtime.last_report_show` 记录本次 `run_inspect` 是否真的弹了左上角报告，`api_snapshot()` 暴露 `runtime.show_keep_original` / `runtime.last_report_show`；`refresh_barfit()` 的补报告路径同样受此约束。只关显示，检测 / 黑白预设 / 全内封轨检查 / 黑边贴合照常执行。
- 单测新增 **T27d** / **T27e**，并修正 T32/T37/T48/T59b/T59c 在保持原样场景下需显式打开开关才能验证报告路径；406 → **412 条全绿**。

## [1.0.13] - 2026-11-08

### 修复

- **关掉有黑边的视频、再打开无黑边视频，字幕样式仍是黑边版**：`sub-ass-style-overrides` 是解码器级共享列表，黑边贴合写进去的 `PlayResY=` / `Fontsize=` 是按上一部片子 ASS 头算出的**绝对值**。旧逻辑只在 `file-loaded` 里 `apply_all()` 重写，但已晚于新文件字幕解码器 init，于是位置仍往下、字号也没有从「非黑白字幕预设」切回基线。现在 `end-file` 立刻用 `strip_managed()` 剔除本脚本托管的覆盖项（保留用户 / 其它脚本写入的项），并在 `file-loaded` 复位 `inspect_scheduled`、杀掉遗留的 `line_refit_timer`，避免旧文件的重试链 / 行数重排定时器污染新文件。
- **切换内封 / 外挂字幕时没重新检测，切回去也一样**：v1.0.8 的 `reinspect_internal_track()` 只在「切到尚未检查过的内封轨」时放行；切到外挂轨、或切回已检查过的轨时 `inspect_done` 仍为 `true`，彩色（非黑白）字幕原样冒出来，自动预设既不清除也不重新套用。现改为 `reinspect_track()`，按 **sid / secondary-sid 变化**触发：先只清 `auto=true` 的自动样式（用户手动样式不动），0.1s 后重跑检测，并重置 `inspect_total` 让新轨拿到完整重试额度；`inspect_armed` 仍防止抢在首检之前。

### 变更

- **左上角 OSD 检测报告不再输出「内封字幕轨：共 N 条，已检查 M 条（当前外挂）」**：切轨改为一律重检后，`inspected_internal` 账本已不参与放行，该文案会让人误以为漏检。逐轨进度改由对外 API 的 `state.internal_tracks`（`total` / `checked` / `current_id` / `current_is_internal` / `pending`）结构化输出。属**可选附加只读字段**，API 版本仍为 `1.0.0`，不新增 `script-message`、不改白名单。详见 `docs/api-uosc-subtitle-style.md` §3 / §6。
- 单元测试：新增 **T59**（换片残留 / 外挂切轨 / 内封切轨 / 切回重检 / 定时器复位），并按新行为改写 T52 中「切回已检查过的轨不重检」与逐轨进度报告的旧断言；373 → 388 → **406 条全绿**。
- **夹具与真机门禁拓展**：新增 `tools/sub-style-probe-reinspect.lua`（`MODE=tracks` / `MODE=files`），E2E 新增 **5k**（1 条内封 ASS + 2 条外挂 ASS，彩色 → 白字 → 切回彩色 → 内封 → 切回彩色，用 `report_shown` 与 `main.auto` 证明每次都真的重检）、**5l**（有黑边 → 无黑边同会话 `loadfile`，验证 `end-file` 清空绝对覆盖、黑边贴合关闭、边距 / 字号 / `ass_y_ratio` 回基线）。全套 E2E 250 → **275 条 PASS**（生产整合包 282），`SUMMARY sub-style-e2e PASS fail=0`。
- `tools/lua-syntax-check.lua` 的扫描根目录新增 `tools/`：真机探针也是会被 mpv 加载的 Lua，原先只在跑到 E2E 时才暴露语法错误；文件数 27 → **40，FAIL 0**。
- 架构文档新增 **§22**（跨文件状态生命周期、切轨重检判据、OSD / API 信息分层、门禁矩阵）。
- 本次**不新增** conf 配置键、`script-message` 入口或 API 版本；对外 API 仍是 `1.0.0`（只增可选只读字段）。`end-file` 清理只操作 `sub-ass-style-overrides`，不重建解码器。

## [1.0.12] - 2026-11-08

### 修复

- **切换内封字幕轨后字号不匹配**：写进 `sub-ass-style-overrides` 的 `Fontsize=` / `PlayResY=` 是按**当前轨** ASS 头算出的绝对值。有多种内封字幕的视频切轨后 `[Script Info] PlayResY` 与 `Default.Fontsize` 可能完全不同，旧绝对值会把上一条轨的物理字号带过去，表现为「字体样式变了、也落进黑边了，但大小不对」。现在按每条轨的原生字号占比 `base_fontsize / playres_y` 反解补偿倍率，使归一化物理字号 `Fontsize / PlayResY` 在切轨前后保持一致；`sub-ass-extradata` 变化与 `sid` / `secondary-sid` 切换都会补一次重算（同一个头只应用一次，用 `nudge_reconfigure()` 触发 `configure_ass`，不重建解码器）。账本在 `file-loaded` 清空，不跨文件泄漏。
- **多行对白最下面一行被裁切、字号被大标题样式带偏**：黑边贴合的盒高估算原先取 `[V4+ Styles]` 全表 `max_fontsize`，常被顶部标题 / signs 样式拉高。现改为只按最下面一行对白的 `Default` / `base_fontsize` 作字号基准；行数另由 `sub-text` / `sub-text-ass` / `secondary-sub-text` 三路观察器统计（认 `\N` / `\n` / 换行，上限 6 行，0.3s 去抖）累计进整块盒高，让 `compute_barfit()` 按整块限缩，并把盒底目标钳在画面内（`clamp(target, box_frac, 1 - box_frac × 0.1)`）。字号基准与行数解耦：只按最下行匹配字号，同时保证所有行都在视频内。
- **点「编辑目标」后自动适配的字体恢复默认**：`FontName` / `sub-font-size` 是解码器级共享值，切到另一条空目标轨时 `cur()` 无样式，`FontName=` 会被移出 overrides 列表，字体回到 ASS 原生。现在当来源轨是自动适配（`auto=true`）且新目标轨没有用户手动样式时，把自动样式与 `auto` 标记一起带过去；新目标已有手动样式时仍以用户选择为准。

### 变更

- 单元测试新增 **T58**（切轨物理字号一致 / 三轨 / 切回还原 / per-file 账本重置 / 最下行基准不取 `max_fontsize` / 多行整块盒限缩 / `sub-text-ass` 与 `secondary-sub-text` 备用文本通道 / 编辑目标保留自动样式 / 手动目标对照），373 → **388 条全绿**。
- **夹具拓展**：`tools/sub-style-mkv-fixture.py` 新增 `styles`（额外 ASS `Style:` 行）与 `extra_subs`（任意多条内封轨，各自指定 `fontsize` / `playres_y` / `events` / `styles`），`events` 可带 `\N` 多行；不传新参数时行为与旧夹具完全一致。
- 真机门禁新增 `tools/sub-style-probe-tracks.lua` 与 E2E **5i**（三条内封轨逐轨切换，绝对覆盖逐轨重算、归一化物理字号恒为 `0.0833`、切回还原）、**5j**（`Default=20` / `Sign=60` 多样式表下 `Fontsize≈17.02`，误用 `max_fontsize` 会是 `≈5.67`）。5i 不带黑边贴合通道（无 `PlayResY` 覆盖），故其物理字号为 `0.0833`；§21.1 表中 `0.05` 来自带黑边 + `\pos` 的早期诊断夹具，两者都是「切轨前后恒定」这一不变量。全套 E2E 由 226 → **250 条 PASS**（生产整合包 233 → 257），`SUMMARY sub-style-e2e PASS fail=0`。
- ⚠ 真机边界：MJPEG 单帧 + 内封 ASS 夹具下 mpv **不暴露** `sub-text` / `sub-text-ass`（不带主脚本实测也一样），因此行数统计另挂 `sub-text-ass` / `secondary-sub-text` 两路备用观察器（只参与行数，不改 `inspect_*` 检测时序）；多行盒高的正确性由 T58 覆盖，真机探针只打印诊断值。
- 架构文档新增 **§21**（切轨补偿公式与真机三轨实测数据、生命周期、多行盒高模型、自动样式随编辑目标迁移、夹具拓展与门禁）。
- 本次**不新增** conf 配置键、不新增 `script-message`、不新增 API 字段；对外 API 版本仍为 `1.0.0`（无破坏性变更）。`sub-ass-extradata` / `sub-text-ass` / `secondary-sub-text` 只是多了只读观察器。

## [1.0.11] - 2026-11-06

### 新增

- **内封定位字幕可下移**：真机逐通道实测确认带 `\pos` 的 explicit ASS 事件对 `sub-pos` / `sub-scale` / `sub-font-size` / `sub-margin-y` 全部豁免，唯一能改 Y 的是覆盖 ASS `[Script Info]` 的 `PlayResY`。据此新增位移通道：把「上移/下移」与「上下黑边贴合」折成 `ratio` 写进 `PlayResY`，并用 `Fontsize` 除以 `ratio` 补回物理字号。对话轨道本身是 `\pos` 对白时也能整条推进下黑边、点下移即时生效。菜单「其它 → 内封定位字幕可下移」与消息 `ass-pos-shift-toggle` 可关回「保持原位」。
- **左上角报告可关闭**：conf `show_report=yes`（设 `no` 永久关闭）、菜单「显示左上角检测报告」与消息 `report-toggle`。`flash_tl()` 成为左上角 `show-text` 唯一出口，关闭时不输出、也不临时改 `osd-align-*`；检测 / 黑白预设 / 全内封轨检查 / 黑边贴合 / 位置字号通道全部照常执行。`runtime.report_shown` 计数供 API 与门禁验证。
- 对外 API 快照新增 `ass_pos_shift_active` / `ass_y_ratio` / `barfit.y_ratio` / `barfit.anchor_target` / `runtime.{ass_pos_shift,show_report,report_shown}`；`call` 白名单新增 `ass-pos-shift-toggle` / `report-toggle`（共 30 个）。API 版本仍为 `1.0.0`（只增可选字段）。
- 真机门禁：`tools/sub-style-probe-shift.lua` + `tools/sub-style-e2e.py` 第 **5g** 组（`\pos` 对白整条进黑边、点下移生效、关通道复现原报障、开关可逆，15 条）与第 **5h** 组（`show_report=yes|no` 两轮对照、关闭零输出、`report-toggle` 双向生效，各 11 条）。

### 变更

- 菜单步长 **上移/下移 5% → 1%**（conf `nudge=1`），便于把 `\pos` 内封字幕一点点推进黑边。
- conf 新增 `ass_pos_shift=yes` / `ass_anchor_ratio=0.94` / `show_report=yes`；`sub-style-conf-verify.py` 校验全部键的类型。
- 单元测试新增 **T56**（1% 步长 / PlayResY / Fontsize 补偿 / 黑边反解 / API 快照）与 **T57**（报告开关），328 → **373 条全绿**；`tools/sub-style-probe-fontsize.lua` 的旧「`\pos` 保持原位」断言同步改为「1% 同步位移」。
- 架构文档新增 **§20**（位移公式 `y_render = y_ass × 帧高 / PlayResY`、黑边反解、报告开关设计），API 文档 / README / AGENTS 同步。

### 修复

- 「内封字幕点击下移没有反应，只有外挂字幕有反应」：定位字幕不再保持原位，1% 微调通过 `PlayResY` 同步作用于 `\pos` 字幕。
- 「对话轨道字幕没有在黑边内输出」：黑边贴合对内封 ASS 由反解的 `y_ratio` 把对白盒底送进下黑边，整条字幕完整落入黑边。
- 关闭报告后 `refresh_barfit()` 的「OSD 微扰补回报告」路径曾会把关掉的报告偷偷放回来，已加 `runtime.show_report` 判断。

## [1.0.10] - 2026-11-05

### 新增

- **对外 API v1.0.0**：`user-data/uosc_subtitle_style/version` 与 `/state` 状态广播；
  `script-message-to uosc_subtitle_style api <reply_to> <request_id> <action>` 请求-响应协议，
  支持 `get-state` / `get` / `list-actions` / `call`；`call` 只转发表内白名单动作，禁止递归调用 `api`。
  完整契约见 [docs/api-uosc-subtitle-style.md](docs/api-uosc-subtitle-style.md)。
- **上下黑边双对话字幕字号自适应判据**（T55）：横向比较 `12/12`、`6/6`、`18/6`、`30/30` 黑边，
  证明限缩倍率由较薄黑边决定、上下两轨同倍率、字幕盒不溢出黑边，API 快照暴露 `barfit`。
- README / 架构文档同步；独立仓库门禁脚本补齐 `tools/lua-syntax-check.lua`。

### 变更

- 单元测试 310 → **328 条**；真机 E2E 新增 5f 组双脚本 API 探针（生产整合包 21 条 PASS）。
- `tools/sub-style-e2e.py` 支持**独立仓库布局**：`MPV_EXE` + `--config-dir` 隔离配置、
  临时复制 uosc、无 `uosc_staff_credits` 时收缩期望表而不是伪造 PASS。

## [1.0.9] - 2026-11-05

### 修复

- 修复「下移 5% / 整体缩放点击无效」：真机证实带 `\pos` 的内封 ASS 对 `sub-pos` / `sub-scale` /
  `sub-font-size` 全部豁免；缩放与字号改走 `sub-ass-style-overrides` 的 `Fontsize`。
- `factor == 1` 时不再写入 `Fontsize=20` 这类无效覆盖，避免压平 ASS 多 Style 的原始字号层级。
- nudge 到达边界时不再静默吞掉点击，给出 OSD 反馈；`\pos` 定位字幕保持原位并给出提示。

### 新增

- 字号 ±1px 连续微调，边界可配置；黑边贴合时的放大值自动存进全局预设。
- `tools/sub-style-mkv-fixture.py`：纯 Python 直接写最小 Matroska（MJPEG 单帧 + 内封 ASS `\pos` 事件），
  不依赖 ffmpeg 与 4GB 示例视频。
- `tools/sub-style-probe-fontsize.lua` 逐像素差分探针，量化 `Fontsize` 对 `\pos` 字幕的真实影响。

## [1.0.8] - 2026-11-05

### 新增

- **所有内封字幕轨都要被检查**：枚举 `track-list` 中全部 `external=false` 的 `sub` 轨，
  按轨 id 建 per-file 账本；`sid` / `secondary-sid` 切到未检查轨时自动重新检测。
- 报告新增「内封字幕轨：共 N 条，已检查 M 条（当前 X），待检查 …」，待检查最多列 6 个 id。

### 修复

- 内封字幕除「标准白字黑边」外一律套用黑白预设，不再依赖彩色 / 灰阶窄判据；
  灰阶亮度区间由 `[40,220]` 放宽到 `[30,235]`。
- 切轨重检前清除自动预设，避免 `wants_force()` 为真导致像素采样直接放弃。

## [1.0.7] - 2026-11-04

### 新增

- 视频**内嵌**上下黑边贴合：逐行亮度采样检测黑条，主 / 次对白分别放进下 / 上黑边，
  按较薄一侧自适应字号，不遮挡画面内容。
- 菜单新增「黑边贴合开关 / 重新检测黑边」；新增 `letterbox_*` 配置项。

### 修复

- `sub-margin-y` 是 INT 属性，必须四舍五入；关闭贴合与切换文件时显式还原。

## [1.0.6] - 2026-11-03

### 修复

- 颜色命令里的裸 `#RRGGBB` 被 mpv 命令解析器当注释吞掉：改为带引号参数。
- `sub-ass-style-overrides` 改写 ASS 样式表本身，让带 `\pos` 的顶部字幕 / signs 也能换字体、转黑白。
- 识别灰色字幕（如 `#8B8B8B`）；主色候选加入黑色与灰阶；菜单点击后保持打开并刷新选中态。

## [1.0.5] 及更早版本

- v1.0.5：打开即 OP/ED（无对白）后 seek 到正片不检测 —— seek 后刷新重试额度。
- v1.0.4：内封白字 + 细彩描边漏判彩色 —— 新增 `colored_outline_min` 阈值。
- v1.0.0 – v1.0.3：首个公开版本，双轨分轨样式、字体选择器、预设样式、状态持久化与基础门禁。

## 已知限制

- 图形字幕（PGS / VOBSUB）不走 libass，位置与样式均不可调。
- 带 `\pos` 的 explicit ASS 事件保留原定位，位置微调只作用于普通字幕。
- 粗体是解码器级共享属性，mpv 无分轨粗体通道。
- Linux / macOS 的字体枚举路径已内置，但未经真机验证。

[未发布]: https://github.com/awujiana/uosc_subtitle_style/compare/v1.0.10...HEAD
[1.0.10]: https://github.com/awujiana/uosc_subtitle_style/releases/tag/v1.0.10
[1.0.9]: https://github.com/awujiana/uosc_subtitle_style/compare/v1.0.8...v1.0.9
[1.0.8]: https://github.com/awujiana/uosc_subtitle_style/compare/v1.0.7...v1.0.8
[1.0.7]: https://github.com/awujiana/uosc_subtitle_style/compare/v1.0.6...v1.0.7
[1.0.6]: https://github.com/awujiana/uosc_subtitle_style/compare/v1.0.5...v1.0.6
[1.0.5]: https://github.com/awujiana/uosc_subtitle_style/releases/tag/v1.0.5
