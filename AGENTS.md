# AGENTS.md

> 本文件供 **AI 编码 / 写作 agent**（如 WorkBuddy、Copilot、Claude）阅读，用于了解本仓库的结构、约定与禁忌，从而在自动改动时保持风格一致。
> 人类贡献者请阅读 [`CONTRIBUTING.md`](CONTRIBUTING.md)（含完整命名规范）。

## 项目概述

- **名称**：uosc_subtitle_style（mpv 内封字幕样式快速切换）
- **GitHub 仓库名**：`awujiana/uosc_subtitle_style`
- **类型**：代码仓库（AGPL-3.0；uosc 本身为第三方 LGPL-3.0 运行时依赖，不随本仓库分发）
- **维护者**：awujian（GitHub `awujiana`）
- **一句话**：通过 uosc 菜单一键调整内封 / 外挂 ASS 字幕的位置、缩放、字体、字号、颜色与描边；主 / 次字幕分轨管理，支持上下内嵌黑边贴合与对外 API。
- **生产环境**：[awujiana/mpv-bingshan](https://github.com/awujiana/mpv-bingshan) 整合包。本仓库是该脚本的**独立公开仓库**，两边脚本、conf、架构与 API 文档、测试工具必须保持同源。

## 仓库结构

| 路径 | 用途 |
| --- | --- |
| `scripts/uosc_subtitle_style.lua` | 唯一运行时脚本；文件头 `-- @version: 1.0.29` 是本地版本依据 |
| `script-opts/uosc_subtitle_style.conf` | 52 项配置，键集合与脚本 `o` 表严格对齐（含 v1.0.15 `ass_pos_shift_max`） |
| `docs/uosc-subtitle-style-architecture.md` | 数据模型、mpv 能力矩阵、应用引擎、真机实证结论（§20 v1.0.11 位移 / 报告开关，§21 v1.0.12 切轨补偿 / 多行盒高 / 自动样式迁移，§22 v1.0.13 跨文件状态与切轨重检，§23 v1.0.15 画面边界守护，§24 v1.0.16 中日双语字号层级，§25 v1.0.17 淡入淡出不采样 / 报告独立 OSD 层，§26 v1.0.18 单轨双语按 Style 排版） |
| `docs/api-uosc-subtitle-style.md` | 对外 API v1.0.0 契约（字段表 / 协议 / 白名单 30 个 / 错误码；§3 含 v1.0.13 `internal_tracks`、v1.0.15 `ass_y_limit`） |
| `tools/sub-style-test.lua` | 574 条单测，stub 掉 mpv API |
| `tools/sub-style-conf-verify.py` | conf 静态门禁（复算 mpv 解析语义） |
| `tools/sub-style-e2e.py` | 真机 E2E 编排，自动识别生产 / 独立两种布局 |
| `tools/sub-style-probe*.lua` | 各阶段真机探针（分轨 / 预设 / 定位 / 黑边 / 字号 / API / 位移与报告开关 / 画面边界） |
| `tools/sub-style-probe-shift.lua` | v1.0.11 探针：`MODE=bars`（`\pos` 对白进黑边 / 点下移生效）与 `MODE=report`（`show_report` 两轮对照） |
| `tools/sub-style-probe-tracks.lua` | v1.0.12/1.0.16 探针：`MODE=switch`（三条内封轨切轨字号恒定）、`MODE=styles`（多 Style 下只取 `Default` 基准）与 `MODE=bilingual`（中日双语不写共享 Fontsize/PlayResY，日语用原生 scale） |
| `tools/sub-style-probe-reinspect.lua` | v1.0.13 探针：`MODE=tracks`（内封⇄外挂、切出去 / 切回来都重检）与 `MODE=files`（有黑边 → 无黑边换片清场） |
| `tools/sub-style-probe-bounds.lua` | v1.0.15 探针：`SUBSTYLE_BOUNDS_KIND=bars\|nobars` 两种夹具，用像素数 / 盒高 / 帧边界三重判据守住「对白不得越出画面」 |
| `tools/sub-style-mkv-fixture.py` | 纯 Python 最小 Matroska 夹具，不依赖 ffmpeg；`styles` / `extra_subs` 可组合出多 Style、多内封轨、`\N` 多行对白；`video_frames` / `fps` 生成多帧真实视频流以暴露内封 `sub-text`，`primary_ass` / `outline_ass` 可改 Default 样式配色 |
| `tools/lua-syntax-check.lua` | Lua 语法门禁；扫描 `scripts/` / `script-modules/` / `osc-style/` / `tools/`，真机探针也纳入静态检查 |
| `version.json` | 机器可读版本清单，必须与 `@version` / Release tag 一致 |
| `README.md` / `CONTRIBUTING.md` / `AGENTS.md` / `CHANGELOG.md` / `LICENSE` | 对外说明、贡献、AI 约定、更新日志、AGPL-3.0 全文 |

## 必须遵守的约定

1. **命名规范（不缩写）**：文件 / 函数全拼无缩写、名称不重复、Lua 脚本 `snake_case.lua`、`script-message` 入口 `kebab-case`。
2. **版本三处一致**：改脚本功能必须同步文件头 `-- @version: X.Y.Z`、`version.json` 的 `version` 与 `release_url`、GitHub Release tag `vX.Y.Z`；`script-modules/updater.lua`（在 `awujiana/mpv-script-updater`）以 `@version` 判定本地版本，同版本不更新、本地更新时禁止降级。
3. **内封 ASS 通道**：带 `\pos` 的 explicit ASS 事件对 `sub-pos` / `sub-scale` / `sub-font-size` / `sub-margin-y` **全部豁免**；样式只能写 `sub-ass-style-overrides` 的 `FontName` / `PrimaryColour` / `OutlineColour` / `Fontsize`（颜色 `&H00BBGGRR`），缩放与字号折成 `Fontsize` 并把两轨 `sub-scale` 归 1 防双叠加。**禁止** `ScaleX/ScaleY`（125% 起字幕消失），**禁止** `strip`（会丢 `\pos` 且让 style-overrides 整体失效），`factor == 1` 时不得写 `Fontsize`（会压平多 Style 原始字号层级）。
   **垂直位移（v1.0.11）**：唯一能改 `\pos` 的 Y 的是覆盖 `[Script Info]` 的 `PlayResY`，`y_render = y_ass × 帧高 / PlayResY`；写 `PlayResY = 原始/ratio` 时字体按 `ratio` 放大，必须同步把 `Fontsize` 除以 `ratio` 补回物理字号（补偿与字号通道是否开启无关）。`ass_y_ratio()` 即时求值不缓存、clamp `[0.5, y_ratio_limit()]`（v1.0.15 默认上限 `1.06`）；黑边贴合优先用反解的 `y_ratio`，否则按 `sub-pos` 偏移换算；`ratio == 1` 时两个覆盖都不写。⚠ 解码器级共享、以画面顶部为原点，次轨 `\pos` 无法同时进上黑边。
   **左上角报告（v1.0.11）**：`show_report=no` 只关显示不关功能；`flash_tl()` 是左上角 `show-text` 唯一出口，关闭时不 `show-text`、不临时改 `osd-align-*`；`refresh_barfit()` 的补报告路径也要判 `runtime.show_report`，否则会偷偷放回报告。
   **切轨字号 / 多行 / 自动样式（v1.0.12）**：`Fontsize=` / `PlayResY=` 是按当前轨 ASS 头算出的**绝对值**，切内封轨后必须按 `base_fontsize/playres_y` 反解补偿倍率重算（`ass_ref_units` per-file；`sub-ass-extradata` 观察器 + `sid` 观察器 0.1s 延迟补读双保险）；多行对白的字号基准只取 `Default`/`base_fontsize`，**禁止**用 `max_fontsize`（会被 signs / 大标题样式拉偏），行数另由 `sub-text` / `sub-text-ass` / `secondary-sub-text` 三路观察器统计进整块盒高；`switch_target()` 在来源轨 `auto=true` 且目标轨没有用户手动样式时必须把自动样式与 `auto` 标记一起带过去。后两路备用文本观察器**只用于行数统计**，不得参与 `inspect_*` 检测时序。
   **跨文件状态 / 切轨重检（v1.0.13）**：`sub-ass-style-overrides` 是**解码器级共享列表**，字幕解码器卸载不会清；`end-file` 必须用 `strip_managed()` 剔除本脚本托管项（只删 `MANAGED_OVERRIDE_KEYS`，保留用户 / 其它脚本的项），否则下一部片子解码器 init 时仍会读到上一部的 `PlayResY` / `Fontsize` 绝对值。`file-loaded` 还要复位 `inspect_scheduled`、杀掉遗留 `line_refit_timer`，避免旧文件的重试链 / 行数重排污染新文件。**任何 sid / secondary-sid 变化（内封、外挂、切回）都必须重新检测**：先 `clear_auto_style()` 只清 `auto=true`（用户手动样式不动），0.1s 后 `run_inspect()`，并重置 `inspect_total`；不得再按「轨 id 是否见过」跳过。逐轨进度只走 API `state.internal_tracks`，**禁止**再拼进左上角 OSD（切轨一律重检后该文案会误报漏检）。
   **画面边界守护（v1.0.15）**：`\pos` 的 Y 是 ASS 盒底对齐点（默认 `\an2`），盒底 ≈ `ass_anchor_ratio × 帧高 × ratio`；真机实测 ratio 超过 `1/0.94 ≈ 1.064` 后底部对白先被裁掉下半截、再整条消失在视频外。conf `ass_pos_shift_max=1.06` 是唯一上限来源，`y_ratio_limit()` 对越界 / 非数字回退 `1.06`；手动 1% 微调 / pos 预设 / 黑边贴合反解三条来源都必须过它，到上限继续下移要明确提示而非静默吞掉点击。API 只读字段 `ass_y_limit` 暴露生效值；真机断言必须同时查「像素数 ≥ 基线 75% + 盒高不缩水 + `y1 <= h-1`」，只看 `y1` 会漏判贴边裁切。
   **中日双语层级（v1.0.16）**：识别为中日双语后 `bilingual_preserve=true`，`ass_channel_active()` / `ass_pos_shift_active()` / `barfit_active()` 全部让位——共享 `Fontsize` / `PlayResY` 会把多 Style 的「中文大、日文小」压成同一字号，并把双轨一起位移。双轨用 mpv 原生 `sub-pos` / `secondary-sub-scale`（`dual_layout_scale` 默认 0.8）分开；单轨靠 Style 名（Chinese/Japanese…）或对白「假名+汉字」识别，完全保留 ASS 原始字号与行距。轨道语言识别除 ISO 码外还要认「简体中文 / 日本語」等 title；`dual_layout=no` 时整条逻辑关闭。
   **单轨双语 Style 排版（v1.0.18）**：在 v1.0.16 的 `bilingual_preserve` 下仍禁止全局 `Fontsize` / `PlayResY`；只允许 `single_style` 对底部 Alignment=1/2/3 且名称可识别的 CN/EN/JP 主对白写 `Style.MarginV`、按需写 JP `Style.Fontsize` 与 CN `Style.FontName`。中文在上，JP 最下、EN 居中；JP 先在大于 `CN×dual_layout_scale` 时限缩，再按 `jp_size_ratio=0.85` 四舍五入略缩（52 → 44）；主对白描边按默认预设 `outline_cap=3`（特粗）封顶：原描边 >3 时定向写 `Style.Outline=3`，原本 <3 保持原样不反向加粗。**行距按对白事件顺序自适应**：`sub-text` 首行是日文/英文、末行是中文时，libass 原生碰撞已把中文顶到日文上方并保持字幕组紧贴行距，此时不得再写 `Dial-CN.MarginV`/`Dial-JP.MarginV`（只保留 JP 字号缩小与描边封顶）；中文事件在前时才写显式叠层 `MarginV` 防止 libass 碰撞换序。**分层事件（v1.0.20）**：实际片源常把 CN 事件写在整个 Layer 1、JP 写在 Layer 0（`sub-text/ass-full` 的 `Dialogue:` 行可读到），libass 对跨层事件不做碰撞重排，原版靠 Style 自带 `MarginV`（如 CN50/JP10）紧贴；此时必须置 `runtime.single_layered_native=true`，`single_language_style_entries` 不得写任何 `MarginV` / `Dial-JP.Fontsize`（只保留 `>3` 的 `Outline` 封顶），否则会把原版间距拉大；不能只看 `sub-text` 首行语言，因为实际 `sub-text` 首行仍是中文。**双语行距预设（v1.0.21）**：`preset.single_spacing` 默认 `native`（原版紧贴），菜单可选 `legacy`（旧版宽松，显式叠层 `MarginV` + 缩小日文）并随 `uosc-subtitle-style-preset.json` 持久化，后续自动套用统一读取该字段；`single-spacing native|legacy` 消息立即重应用并保存，`single_language_style_entries` 在 `legacy` 时不得走 layered/natural 跳过分支。**字体选择必须两跳重建**：判断字体变化不能只比 `sub-font` 属性（生产 mpv.conf 默认就是 `Noto Sans CJK SC`，选同名时属性不变），还要比较样式表 `FontName=` 覆盖签名；两跳重建回基线用 `mp.get_property()` 读 choice（`get_property_native()` 对 `yes` 返回布尔 `true`，与 `'yes'` 比较恒假会把 override 卡在 `yes`）。**行距自适应**：`MarginV` 按下排行盒 `字号 + 2×实际描边` + 呼吸间距 `max(2, floor(4%×字号))` 逐层向上堆叠（有效字号含 JP 限缩后的值），libass 行盒碰撞阈值实测 = `字号 + 2×描边`，低于阈值会触发 libass 碰撞换序把日文顶到中文上面；不得写回固定 1.3 或硬编码像素。`Style.Outline` / `Style.Fontsize` / `Style.MarginV` 都在托管键内随轮次清理。Top / OP / ED / IN / Staff / Note / Sign / FX / Ruby 与中性 Style 不动，总高度超 `PlayResY` 或用户手动调位置 / 缩放时回退。定向键必须记入 `single_style.managed_keys`，每轮按完整键名清理旧值、`end-file` 清空；不得按 Dialogue 文本猜语言、不得拆同事件 `\N` 或硬 `\pos`。双轨新增 EN：CN 上、EN/JP 下，EN 不额外缩放。**字体覆盖不得写全局 `FontName=`**：ASS 的 `@` 前缀字体是竖排（字形旋转 90°），每个 `@` 样式必须定向写回 `Style.FontName=@新字体` 保向（T66 + 5o 断言）；事件内联 `\fn` 无法恢复属片源问题。**force 触发条件收紧（v1.0.18，全部文件）**：force 用 `sub-font-size` 统一渲染对白，会压平多 Style 字号层级（T67 实证：font 设置导致 Dial-CN=78/Dial-JP=52 渲染同字号）。`needs_force` 只认显式 `size` / `outline`，字体/颜色一律走样式表定向覆盖；`wants_force()` 在 `bilingual_preserve` 时短路兜底。彩色字幕替换为黑白（样式表 PrimaryColour/OutlineColour）时字号层级保留，本来就是黑白的字幕不动；**内联 `\1c` 逐词彩色（强调词/歌词）保留原色**——歌词不是对白对话字幕，样式表覆盖不了内联标签（用户确认，2026-12-15）。**标准黑白与自动预设（v1.0.18）**：标准白字黑边 = 主色近纯白（各通道 ≥235）+ 描边近纯黑（平均通道 ≤48）；白字 + 深灰紫描边（如 `#4A4243`）与灰字、彩字一样都算「非标准黑白」，内外挂均走黑白预设。像素采样描边阈值必须与主色阈值无缝衔接（描边 `< 100`、主色 `≥ 100`），由 accent 派生的描边（`outline_from_accent`）不得参与近黑判定（fringe 守卫）。**自动预设（`apply_preset(..., is_auto=true)`）只写主色/描边色（样式表 `PrimaryColour`/`OutlineColour`），不得写描边粗细**——`t.outline` 会触发 force 压平多 Style 字号层级；只有手动「套用预设样式」才写 `preset.outline`。**恢复默认（`reset`）**：当前文件必须保持原样，不能 `inspect_delay` 后又自动检回黑白预设（`runtime.reset_original=true` + 作废旧检测链 + `inspect_done=true`）；换文件 `file-loaded` 或手动 `inspect` 才恢复自动检测 / 套用。**样式表写入必须走门禁（v1.0.22）**：所有对 `sub-ass-style-overrides` 的写入一律经 `runtime.style_list_write`，读取「当前应生效列表」用 `runtime.style_list_current()`（含挂起值，后写者必须基于它合并，否则互相冲掉）。门禁仅对流媒体生效（URL 网络协议头 http/ftp/rtsp/rtmp/mms/udp/rtp/tcp/sftp 或 `demuxer-via-network`；`av://lavfi:` 等本地合成源不算流，误判会让 E2E / 本地写入被错误挂起）：句中（`sub-text` / `secondary-sub-text` 非空且 `playback-time ≥ 0`）写入挂起，0.25s 轮询在句间空档落盘，连续对白 20 tick（5s）兜底，暂停不计龄；加载链（`playback-time < 0`）与 `end-file` 强制直写。原因：流上已消费的字幕包不可重读，句中重建丢当前句（torrserver 真机实证首句双语中字丢失）；本地文件播放中包可重读、行为保持 v1.0.21，而**暂停中本地文件落盘同样清空画面字幕**（重建后渲染层立即清空，重读要等恢复播放 demux）。调试：`SUBSTYLE_GATE_DEBUG=1` 输出 `[SLG]` 门禁时序。不得绕过门禁直写属性。**套用类写入走 eager 路径（v1.0.23）**：预设 / 字体 / 字号 / 颜色 / 描边 / 粗体 / 行距预设等用户可感知变更经 `runtime.style_list_apply_eager` 标记，流上句中（句龄 ≤2s 且未暂停）立即写 + 回退 seek 重 demux 找回当前句——回退目标必须取 `sub-text/ass-full` Dialogue 行的**最早事件起始 −0.1s**（单轨双语 CN/JP 起始可差零点几秒，`sub-start`+ε 实证会漏重投中字）；否则第一句永远套不上样式（检测必须等第一句像素）。后台维护链仍走挂起，不得标记 eager。**流媒体加载期 ASS 头预判（v1.0.24）**：满足「网络流 ∧ 内封 ASS ∧ 首个头 ∧ 未进句中 ∧ 明确判需要转黑白」时，经 `runtime.ass_header_preset_info()` 解析 `sub-ass-extradata` 的 `[V4+ Styles]`（只取底部主对白 Style，排除 Top/Staff/Sign/Title/OP/ED/IN）在解码器 init 前提前 `apply_preset(true,true)` 并置 `inspect_done=true`，第一句直接带预设样式、免回跳 seek；标准黑白 / 本地 / 外挂 / 双轨跳过 / 迟到头一律返回 nil 回退原像素检测链（内联 `\1c` 仍由像素兜底），不得新增主 chunk 顶层 local。**v1.0.25 两条不变式**：① 预判期（`runtime.single_geometry_unknown=true`）`single_language_style_entries()` 必须返回 `{}`，不得提前写 `MarginV` / `JP.Fontsize` 叠层（首句前无法判定 layered/natural，提前写会破坏原版紧贴几何且流上清理被门禁推迟）；② 加载期无感预判不弹左上角报告（避免与 uosc_danmaku 3s 启动提示撞字串行），预判期禁止 eager seek，`sid=auto→1` 初始解析不得触发重检。**v1.0.29 几何未知窗口统一**：`runtime.single_geometry_unknown` 对流媒体与本地文件一视同仁——`style_list_reset()`（新文件 / 换片）与 `reinspect_track()`（换轨）置 true，仅 `ass_note_text` 判定出 layered 或拿到 ≥2 行对白（natural 判定完成）时清除；期间 `single_language_style_entries()` 返回 `{}`，只写配色不写叠层。不得再按「是否流媒体」给本地文件开兼容分支（v1.0.28 曾保留，已移除）。首句双行且 `natural=false`（与默认值相同）时清除标志后必须补一次 `apply_all(false)` + `nudge_reconfigure()`，否则叠层要等下一次触发才写。例外：`runtime.geometry_undeterminable()`（图片型视频 `current-tracks/video.image=true`，mpv 恒不填 `sub-text` / `sub-text-ass` / `sub-text/ass-full`，几何永远无法判定）不得被该窗口阻塞，否则图片 + 内封双语 ASS 的定向排版会永久失效。
   **淡入淡出与报告层（v1.0.17）**：`sub-text-ass` 含 `\fad(` / `\fade(` 的事件**不得采样**（淡入中只有深色描边混色像素过差分阈，白字黑边会被混成灰蓝彩色、错套预设，09.mkv 职员 表实证）；`run_inspect` 每 1s 重试且不消耗 `inspect_attempts`，连续跳过 `INSPECT_FAD_SKIP_MAX=3` 次后照常采样（保住每句 `\fad` 的彩色字幕）。左上角报告走脚本私有 `osd-overlay`（`\an7` 左上角锚点），**禁止** show-text 或改全局 `osd-align-*`——否则与其它消息互相顶掉 / 堆叠、被空白微扰清掉；`end-file` 必须清掉报告 overlay 与定时器。
4. **技术禁令**：绝不轻易重建字幕解码器（会打断内封字幕包流，表现为「字幕定住一句」）；稳态编辑只写属性 + `show-text ' ' 60` 触发 `configure_ass`；`sub-margin-y` 是 INT 且不在 `reset-on-next-file`，贴合结束必须显式还原；`user-data` 是 node 属性，读取必须 `native`；`script-message-to` 参数含 `#RRGGBB` 必须加引号；`.conf` 禁止行尾注释；禁止 `load-script` 热重载。
5. **对外 API 边界**：API 版本 `1.0.0`，只做只读状态快照 + 白名单动作转发；`api` 自身不得进入 `call` 白名单；**无兼容承诺（v1.0.18 起）**——不为旧调用方保留别名、兜底或旧格式迁移（状态文件只认 `version=2`，旧格式忽略重置）；菜单 / 快捷键的 `script-message` 入口是功能本体，跟随版本自由演化；响应 JSON 用 `mp.command_native` 数组形式发送。
6. **每次切轨都重检**：所有 `external=false` 的 `sub` 轨都要能被检查；v1.0.13 起**不再按轨 id 去重**——切到内封、切到外挂、切回已检查过的轨都要重检。重检前必须先清自动预设（只清 `auto=true`），否则 `wants_force()` 会让像素采样直接放弃。
7. **测试不得伪造 PASS**：没有 `uosc` 时字体选择器三项明确 SKIP；没有 `uosc_staff_credits` 时 API 探针 7 条职员表断言从期望表移除并打印跳过原因。新增行为必须同时新增单测与真机断言。
8. **README 风格**：顶部 `<div align="center">` + shields.io 徽章 → 标题 → `> [!WARNING]` AI 声明 → 稳定锚点目录 → 正文 → 底部三节（关联仓库 / 作者联系方式 / 开源协议）。标题不用 VS16 变体 emoji（`⚠️` / `🖼️`），会破坏自动锚点。
9. **协议与提交**：代码 AGPL-3.0，`LICENSE` 全文不许改；`git config user.name=awujian`、`user.email=bingshanlengtie@qq.com`；提交信息说明「做了什么 / 为什么」；每次改动同步 `CHANGELOG.md`。
10. **同源同步**：改完本仓库后，把脚本 / conf / 两份文档 / `tools/sub-style-*` 同步回 `mpv-bingshan` 的 `portable_config`，反之亦然；两端共享文件应保持字节一致（架构文档里的姊妹链接必须是公开绝对 URL，不能用只在一端有效的相对路径）。

## 改动前检查

- **通用门禁**（判据 = 退出码 + 汇总行，不要只看 tail）：
  - `luajit tools/lua-syntax-check.lua` → `FAIL 0`（42 个文件）
  - `luajit tools/sub-style-test.lua` → `SUMMARY sub-style-test pass=574 fail=0 ALL_OK`
  - `python tools/sub-style-conf-verify.py` → `SUMMARY sub-style-conf-verify PASS fail=0`（52 项）
  - `MPV_EXE=/path/to/mpv.exe python tools/sub-style-e2e.py` → `SUMMARY sub-style-e2e PASS fail=0`（15 组 5a–5o、375 条 PASS；生产整合包预计 382 条；`SUBSTYLE_STAFF_API=0` 跳过职员表断言）
- **改 README / 文档**：核对本地相对链接全部存在、标题无 VS16、目录锚点与 `sec-N` 一一对应。
- **发版**：`version.json` / `@version` / tag 三处一致 → 门禁全绿 → 提交推送 → `gh release create vX.Y.Z` 上传**两个直接文件**（`uosc_subtitle_style.lua`、`uosc_subtitle_style.conf`），不打包 zip。
- **提交**：`git status` 确认不含运行时 `uosc-subtitle-style-*.json`、`*.log`、临时复制的 `scripts/uosc/`。

## 不要做的事

- 不要手写 `⚠️ Warning` 代替 GitHub 警示块 `> [!WARNING]`。
- 不要把 `uosc-updater-state.json` 的 `tag` 当本地版本，不要把已发布 Release tag 的资产改掉（撤回应发更高版本）。
- 不要用 `sub-reload` 重建解码器来「刷新」样式，不要在 conf 值后面写注释。
- 不要把 uosc（第三方 LGPL）源码提交进本仓库；E2E 临时复制的 `scripts/uosc/` 已被 `.gitignore` 排除。
- 不要为了让门禁变绿而删断言、放宽阈值或把 SKIP 计成 PASS。
- 不要删除 `AGENTS.md` / `CONTRIBUTING.md` / `CHANGELOG.md`；它们承载协作与 AI 约定。
