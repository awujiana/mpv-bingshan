<div align="center">

[![协议](https://img.shields.io/badge/协议-AGPL--3.0-blue)](LICENSE)
[![语言](https://img.shields.io/badge/语言-简体中文-blueviolet)](https://zh.wikipedia.org/wiki/中文)
[![平台](https://img.shields.io/badge/平台-mpv%20%3E%3D%200.41-orange)](https://mpv.io)
[![作者](https://img.shields.io/badge/作者-awujiana-orange)](https://github.com/awujiana)

[![Release](https://img.shields.io/github/v/release/awujiana/uosc_subtitle_style)](https://github.com/awujiana/uosc_subtitle_style/releases)
[![Stars](https://img.shields.io/github/stars/awujiana/uosc_subtitle_style?style=flat-square)](https://github.com/awujiana/uosc_subtitle_style/stargazers)
[![Issues](https://img.shields.io/github/issues/awujiana/uosc_subtitle_style)](https://github.com/awujiana/uosc_subtitle_style/issues)

<h1>MPV 内封字幕样式快速切换</h1>
<h2>uosc_subtitle_style</h2>

<strong>基于 uosc 菜单，主 / 次字幕（双语）分轨管理 · v1.0.29</strong>

</div>

---

> [!WARNING]
> 本项目的相当一部分代码由 AI 辅助生成，并经过持续的人工作业、联调和重构，但它仍然可能存在遗漏、边界情况处理不足或行为与预期不完全一致的问题。如果你在使用过程中发现 Bug、兼容性问题、异常行为或文档缺失，欢迎积极提交 Issue。最好附上复现步骤、日志、截图和系统版本信息，这会非常有帮助。

<a id="sec-toc"></a>
## 📚 目录

- [🚀 项目简介](#sec-1)
- [✨ 核心特色](#sec-2)
- [🆕 v1.0.6 – v1.0.29 更新要点](#sec-15)
- [🖼 展示图](#sec-3)
- [📦 安装 / 快速开始](#sec-4)
- [🎮 使用说明](#sec-5)
- [⚙ 配置项](#sec-6)
- [⚠ 注意事项](#sec-7)
- [🧪 测试](#sec-8)
- [📄 文档](#sec-9)
- [💬 反馈建议](#sec-10)
- [🙏 参考与致谢](#sec-11)
- [🔗 关联仓库](#sec-12)
- [📮 作者联系方式](#sec-13)
- [📄 开源协议](#sec-14)

---

<a id="sec-1"></a>
## 🚀 项目简介

**uosc_subtitle_style** 是一个 mpv Lua 脚本，让你在播放途中通过 uosc 菜单一键调整**内封（内嵌）字幕**的样式：位置、缩放、字体、字号、粗体、主色、描边粗细与描边颜色。不需要记命令行属性，不需要重载字幕，点几下菜单即可。

它要解决的真问题有三个：

1. **内封字幕改样式会卡住**。mpv 的 `sub-reload` 与解码器重建会让已消费的字幕包丢失——外挂字幕因为 `sub_preload` 全量重载而侥幸无恙，**内封字幕必然中招**（表现为「字幕定住一句不跳」）。本脚本的核心工程约束就是**绝不轻易重建解码器**：位置/缩放走属性即时生效；字体/字号/描边在已是 `force` 时只写属性 + 一次 OSD 微扰；只有进出 `force` 的瞬间才允许重建一次。
2. **双语字幕（双轨）没有分轨样式通道**。mpv 的字体系列属性是单份值，主/次解码器共享。本脚本采用「编辑目标」制：菜单顶部切换主字幕/次字幕，样式区只作用于目标轨，另一轨恢复原样（各自的记忆保留，切回即恢复）。位置与缩放则是两轨完全独立的属性，并带**自动避让**（两轨至少相差一档，不重叠）。
3. **预设改色容易误伤原版字幕**。载入时可自动套用预设样式（白字/标准描边），但仅当字幕本身是彩色的才动；**双语字幕（双轨）默认保持原样不改颜色**——两条都是可配置、可热切换的。

<a id="sec-2"></a>
## ✨ 核心特色

| 功能 | 说明 |
| --- | --- |
| 位置一键切换 | 原位 / 上移 / 中下 / 中部 / 中上 / 顶部 六档预设，另支持 ±1% 微调（v1.0.11 由 5% 改 1%）与整体缩放 |
| 主 / 次字幕分轨 | 菜单顶部切换编辑目标；位置/缩放/字体/字号/描边分轨生效，另一轨恢复原样 |
| 位置自动避让 | 两轨 `sub-pos` 至少相差 `pos_min_gap`（默认 25），目标轨设新位置时另一轨自动让位 |
| 字体选择器 | 枚举本机全部 sfnt/TTC 字体（含 CJK 标记），懒加载 + 签名缓存，支持重新扫描 |
| 样式覆盖 | 字体、字号（720p 等效像素）、粗体、主色、描边粗细、描边颜色 |
| 预设样式 | 载入时自动套用；彩色字幕（主色或描边任一为彩）、灰字、白字+非纯黑描边生效，双轨双语默认跳过；自动套用只改配色（样式表 `PrimaryColour`/`OutlineColour`）、不切 force，字号层级保留；可改可存可恢复出厂 |
| 彩色预设不串台 | 自动套用预设只对彩色字幕生效；切到黑白字幕自动恢复该字幕原样，不继承上个彩色视频的预设（内封/外挂均适用） |
| 中日 / 中英双语布局 | 双轨识别为中文＋日文/英文时，下层轨置底，日文默认 ×0.8、英文原缩放，中文轨在其上；单轨 ASS 可按 `Dial-CN` / `Dial-JP` / `Dial-EN` 等主对白 Style 分离，中文在上、日文/英文在下，日文过大时限到中文的 0.8 倍；带 `\pos` 的注释幕 / OP / 顶部样式不动 |
| 样式检测报告 | 载入后自动解析外挂 ASS / 内封字幕配色，左上角报告「已套用 / 保持原样 / 双语跳过」及原因 |
| `\pos` 内封 ASS 也能改 | 字体 / 主色 / 描边色写进 `sub-ass-style-overrides` 改写 ASS 样式表本身；缩放与字号折成 `Fontsize` |
| 字号 ±1px 微调 | 连续点击精准加减字号，边界有提示；黑边贴合时的放大值自动存进全局预设 |
| 上下黑边贴合 | 检测视频**内嵌**黑条，主 / 次对白分别放进下 / 上黑边，按较薄一侧自适应字号，不遮挡画面 |
| 全内封轨检查 | 逐轨检测所有内封字幕（示例 MKV 有 42 条）；切到未检查过的轨自动重检；非标准配色一律套黑白预设 |
| 对外 API | `user-data` 状态广播 + 请求-响应 + 白名单动作转发，供其它脚本 / `input.conf` 集成 |
| 状态持久化 | 当前样式跨文件、跨重启记忆（`persist=yes`，数据文件在 mpv 配置目录） |
| 无 uosc 降级 | 未检测到 uosc 时菜单降级为位置循环切换 + OSD 文本列表 |

<a id="sec-15"></a>
## 🆕 v1.0.6 – v1.0.29 更新要点

| 版本 | 关键变更 |
| --- | --- |
| v1.0.6 | 修复颜色命令里的裸 `#RRGGBB` 被 mpv 当注释吞掉；`sub-ass-style-overrides` 让带 `\pos` 的顶部字幕 / signs 也能换字体转黑白；识别灰色字幕 `#8B8B8B`；主色候选加入黑色与灰阶；菜单点击后保持打开并刷新选中态 |
| v1.0.7 | 上下**内嵌黑边**贴合，主 / 次对白分别进下 / 上黑边；`sub-margin-y` 取整并在关闭 / 切文件时显式还原 |
| v1.0.8 | **所有内封字幕轨都要被检查**：`sid` / `secondary-sid` 切到未检查轨自动重检；内封除标准白字黑边外一律套用黑白预设，不再依赖窄颜色判据 |
| v1.0.9 | 修复「下移 / 整体缩放无效」：真机证实带 `\pos` 的内封 ASS 对 `sub-pos` / `sub-scale` / `sub-font-size` 全部豁免，缩放与字号改走 `Fontsize`；新增 ±1px 字号微调并存入全局预设；纯 Python 生成最小 Matroska 夹具做真机回归 |
| v1.0.10 | 上下黑边双对话字幕字号自适应判据（较薄黑边决定倍率、上下同倍率、不溢出）；新增对外 API v1.0.0（状态广播 / 请求-响应 / 白名单转发）；单测扩到 328 条 |
| v1.0.11 | 修复「内封字幕点下移没反应 / 对话轨道字幕没进黑边」：真机证实 `\pos` explicit ASS 唯一能改 Y 的通道是覆盖 `[Script Info]` 的 `PlayResY`，据此把微调与黑边贴合折成 `ratio` 写进 `PlayResY` 并用 `Fontsize` 反补字号；步长 5% → 1%；新增可关闭的左上角报告（`show_report` / `report-toggle`）；API 快照补 7 个字段、白名单补 2 个动作；单测扩到 373 条 |
| v1.0.12 | 修复「切换内封字幕轨后字号不匹配」：`Fontsize=` / `PlayResY=` 是按当前轨 ASS 头算的绝对值，现按各轨原生字号占比 `base_fontsize / playres_y` 反解补偿，切轨 / 切 `sid` 都重算；「多行对白最下面一行被裁切」：字号基准只取 `Default`（最下行对白），行数另计进整块盒高做限缩并钳住盒底；「点编辑目标后自动适配的字体恢复默认」：`auto` 样式随编辑目标迁移，不再打回 baseline；单测扩到 388 条 |
| v1.0.13 | 修复「有黑边的视频关掉后再开无黑边视频，字幕仍在黑边里、字号也没切回基线」：`end-file` 立刻剔除 `sub-ass-style-overrides` 里本脚本写入的 `PlayResY` / `Fontsize` 绝对值，并复位遗留的重试 / 行数重排定时器；修复「切换内封 / 外挂字幕（含切回来）不重新检测」：改为任何 `sid` / `secondary-sid` 变化都先清自动预设再重检；左上角报告不再刷「内封字幕轨：共 N 条，已检查 M 条」，逐轨进度改由 API `state.internal_tracks` 输出；单测 406 条、真机 E2E 275 条 |
| v1.0.14 | 「保持原样」（标准白字黑边 / 双语不改色等未套用预设）的左上角检测报告**默认不再弹出**——常用片源每次切轨都刷这行很干扰观看。新增 conf `show_keep_original=no`（设 `yes` 恢复），与总开关 `show_report` 是「与」关系；套用了预设仍照常显示。API 快照新增 `runtime.show_keep_original` / `runtime.last_report_show`；单测 406 → 412 条 |
| v1.0.15 | 修复用户截图报障「**对话字幕有一部分在视频外了**」：真机复现 `sub-pos=110 → ratio 1.106` 时底部 `\pos` 对白只剩 5 行像素、`≥120` 时整条消失在视频外。根因是 `PlayResY` 位移通道的手动分支旧上限 `2.0` 放任把字幕推出画面。新增 conf `ass_pos_shift_max=1.06`，手动 1% 微调 / pos 预设 / 黑边贴合反解三条来源统一钳位；到上限继续点下移明确提示；API 快照新增只读 `ass_y_limit`。新增真机探针 `sub-style-probe-bounds.lua` + E2E 第 5m 组（带 / 不带内嵌黑边两夹具，按像素数 / 盒高 / 帧边界三重判据识破「贴边裁切」）+ 单测 T60；单测 412 → 446 条 |
| v1.0.16 | 修复「**中日双语字幕被自动转成同字号、两行贴在一起**」：共享 ASS `Fontsize` / `PlayResY` 会把字幕组原本「中文大、日文小」的层级压平。识别为中日双语后关闭这两个共享通道：双轨交给 mpv 原生 `secondary-sub-scale`（默认 0.8）缩小日语、`sub-pos`（默认差 25%）拉开距离；单轨双语从 Style 名或对白里的假名+汉字识别，完全保留 ASS 原始字号与行距。轨道标题新增「简体中文 / 日本語」等非 ISO 语言码识别；单测 446 → 458 条 |
| v1.0.21 | 双语行距预设可选择并持久生效：菜单新增「双语行距预设：原版紧贴 / 旧版宽松」，选择写入 `uosc-subtitle-style-preset.json` 的 `single_spacing`，此后自动套用统一按所选预设排版；旧版宽松恢复此前显式叠层 `MarginV` 与日文缩小（分层事件下 `CN.MarginV=62 / JP.Fontsize=44`），原版紧贴保持字幕组原生几何。本轮单测 529 条、E2E 374 条 |
| v1.0.22 | 修复「**初次打开流媒体视频转预设样式时丢失第一句双语字幕的中字**，跳回去重播才有」（torrserver / CR WEB-DL 真机实证）：句中写 `sub-ass-style-overrides` 触发字幕解码器重建，流上已消费字幕包不可重读，首句中字整句丢失。新增**仅流媒体生效的样式表写入门**：句中写入挂起为 pending，0.25s 轮询在句间空档落盘，连续对白 20 tick（5s）兜底，暂停不计龄，挂起值供后写者合并；加载链与 end-file 仍立即写；本地文件一律立即写、行为与 v1.0.21 完全一致（`SUBSTYLE_GATE_DEBUG=1` 可输出门禁时序）。另修复 E2E 多 Cluster 夹具簇内块序（字幕块须先于同簇视频帧，否则暂停首帧 / 起播 2s 内 `sub-text` 恒空）。单测 529 → 540 条、E2E 374 条、真实流首句双语验证通过 |
| v1.0.29 | 清理不必要的兼容与兜底：v1.0.28 只为保留本地文件旧行为而把「几何未知窗口」限定在流媒体（`single_geometry_unknown = style_list_stream()`），现移除该分支——**流媒体与本地文件统一**，新文件 / 换轨在首句判定出 CN/JP 排版几何（layered 或双行对白）之前一律不写 `MarginV` / `JP.Fontsize` 叠层，只写配色；首句双行且中文在前（`natural=false`，与默认值相同）时补一次 `apply_all` 立即写叠层，不再等下一次触发。同时删除几处不可达兜底：`single_style` 四个已初始化字段的 `or` 默认值、`preset and` 空值保护、`dual_layout_scale` 类型回退，以及加载期预判里冗余的 `single_geometry_unknown = true`。图片型视频（`current-tracks/video.image=true`，mpv 恒不填 `sub-text`、无法判定几何）不阻塞默认叠层，保住图片 + 内封双语 ASS 的定向排版。同时修正 5o 竖排职员表夹具：mpv/libass 对单行 `@` 文本会把字挤在同一行横向重叠（不可读），夹具改为逐字 `\N` 排成竖列，探针新增 `bl-vertical-staff-column`（bbox 高 ≥ 2×宽）守住「确为竖排」。单测 569 → 574 条（T72 本地文件几何窗口 4 条 + T64 补 `t64-file-loaded-reopens-geometry-window`），E2E 375 条 |
| v1.0.28 | 修复 07 集「先长上下间距、后变回原字幕样式」：① **长间距**——流媒体加载期/续播在首句判定出 CN/JP 排版几何（layered / natural / 双行）之前，`single_language_style_entries()` 写出了 `Dial-CN.MarginV=62 / Dial-JP.MarginV=10 / Dial-JP.Fontsize=44` 叠层，首句单行（如片头屏幕字「小 钢 珠」）或续播首句尚未到达时尤易触发；现 `runtime.single_geometry_unknown` 在流媒体新文件/切轨时置 true，仅当 `ass_note_text` 真正判定出 layered 或拿到双行对白才清除，期间一律只写配色不写叠层。② **后变原样式**——续播加载链先写叠层、空档清空后再由检测链 EAGER 套用，出现「叠层 → 空样式表 → 配色」跳变；现加载链即不写叠层，样式表从原样直接切到配色。本地文件保留加载链即写叠层的原行为。单测 563 → 569 条（T71 六条），E2E 374 条；07 集冷启动与续播（start=5.24）GPU 截屏确认两句均为白字黑边 + 原生紧贴行距 |
| v1.0.27 | 修复**前面有 OP / 前段只有非对白字幕时，正片对白不自动套用预设**：检测链曾把 OP 歌词 / Staff / Title / ED 等非对白字幕当作对白采样，一旦判「标准黑白」就 `inspect_done=true` 锁死，之后真正的灰紫对白永不重检。新增 `runtime.current_subtitle_is_non_dialogue()`（解析 `sub-text/ass-full` 的 `Dialogue:` Style 名，全部命中 `non_dialogue_ass_style` 才判非对白），`run_inspect` 与 `sub-text` 观察器在非对白段跳过采样/不消耗重试额度，按 `inspect_retry_delay` 有界等待主对白；加载期预判放行 pt≤1 的非对白句中窗口，`early_preapplied` 时短路像素检测。单测 558 → 563 条（T70：OP/ED→对白，含 ED 后小剧场有空档与无空档紧接），E2E 374 条；复现片与真实流冷启动/定位起播均验证通过 |
| v1.0.26 | 修复**断点续播 / 定位起播时自动预设不生效**：`save-position-on-quit` 恢复的起点上 `sub-ass-extradata` 与首句几乎同时到达，v1.0.25 的加载期预判把配色写入挂起到空档（或因解码器重建与 CN/JP 包投递撞车只找回日文），当前句仍是原灰紫描边「没变化」。现预判严格限定真正冷启动窗口（`playback-time ≤ 1s` 且未进句中）；续播/定位起播一律交回原像素检测 + v1.0.23 eager 回退 seek 重 demux，若预判调用期内首句竞态到达导致挂起则立即接管挂起值走 eager 找回当前句。单测 557 → 558 条，E2E 374 条；真实流断点续播（start=20.32/sid=1）验证预设白字黑边生效、双语完整、原生紧贴几何 |
| v1.0.25 | 修复 v1.0.24 加载期预判的两个初次启动回归：① **双语行距/日文字号错误**——预判发生在首句 `sub-text/ass-full` 之前，`single_layered_native` 尚未建立，提前写了 `Dial-CN.MarginV=62 / Dial-JP.MarginV=10 / Dial-JP.Fontsize=44` 叠层，把原版紧贴排版改成高间距/缩小日文，且流上清理被写入门推迟到空档；现加载期几何未知时禁止写任何单语样式布局键，保持原生 ASS 几何（只改配色）。② **左上角报告与弹幕加载提示撞字串行**——预判在 `pt≈0.2` 弹 6s 报告，与 uosc_danmaku 3s 启动提示共用 `n7` 左上 overlay；现加载期无感预判不弹报告。另阻止 `sid=auto→1` 初始解析触发重检与 `sid` 竞态时的 eager 回跳 seek。单测 556 → 557 条，E2E 374 条；真实流冷启动与定位起播几何均与原片紧贴排版一致 |
| v1.0.24 | 更好的首句解法：**流媒体加载期 ASS 头预判（early preapply，彻底消除 v1.0.23 回跳 seek）**。真机实证 torrserver 流 `sub-ass-extradata` 在 `pt=0` 即带齐 `[V4+ Styles]` 的 `PrimaryColour`/`OutlineColour`（`Dial-CN` 白字 + `#4A4243` 灰紫描边），比首句 `pt=3.378` 早约 3.4s。新增 `runtime.ass_header_preset_info()`：仅流媒体 + 内封 ASS + 首个头 + 未进句中 + 明确判「需要转黑白」时，在解码器 init 之前复用 `needs_preset` 等既有判据写好样式表，第一句直接带预设样式；标准黑白、本地文件、外挂、双轨跳过、迟到头与内联 `\1c` 仍回退原像素检测 + v1.0.22 门禁 / v1.0.23 eager。真实流冷启动对照：首句 `pt=3.587` 由原「白字 + 灰紫描边（graypurple=3530 / black=0）」直接变成「白字 + 纯黑描边（black=3743 / graypurple=261）」，全程无 `EAGER-WRITE`、无 `REDISPLAY-SEEK`、零播放位置回跳；单测 547 → 556 条，E2E 374 条 |
| v1.0.23 | 修复「**第一句双语字幕没有套上预设样式**」：v1.0.22 写入门把句中写入挂起到空档，而自动预设的检测必须等第一句像素，第一句永远保持原样式。套用类写入（预设 / 字体 / 字号 / 颜色 / 描边 / 粗体 / 行距）在流上句中改为**立即写 + 回退 seek 重 demux**：回退目标 = `sub-text/ass-full` Dialogue 行解析的当前句最早事件起始 −0.1s（保证关键帧重读覆盖 CN/JP 全部字幕包——用 `sub-start`+ε 实证会漏重投中字），当前句带新样式完整重显；句龄 >2s 或暂停仍走挂起。单测 540 → 547 条；可见代价：套用瞬间回跳句龄（≤2s）从句首重放，目标点在 demuxer 回退缓存内不触发网络重缓冲 |
| v1.0.20 | 修复「选 `Noto Sans CJK SC` 后对白字体不变，套用预设样式才变」：字体变化判定并入样式表 `FontName=` 覆盖签名，两跳重建用 `mp.get_property()` 读 choice（避免 `get_property_native()` 对 `yes` 返回布尔 true 卡在 yes）。修复「首次自动套预设上下行距比恢复原样后套预设大」：日文/英文事件在前时保留字幕组原生 `MarginV` 碰撞紧贴排版（只缩小 JP 字号、描边按默认预设封顶 3），中文在前才写显式叠层；**内封分层事件（CN Layer=1 / JP Layer=0，libass 不跨层碰撞）**识别为 `single_layered_native` 后不写 `MarginV` / JP 字号，只保留描边封顶，恢复原版紧贴间距；并修复首个 ASS 头迟到时漏应用。默认预设描边 `preset_outline` 2 → 3（特粗），「恢复默认」当前文件保持原样不再被 1.2s 后自动重检顶回。单测 525 条、E2E 372 条 |
| v1.0.18 | 单轨内封双语不再只能「整体保持原样」：按 `Dial-CN` / `Dial-JP` / `Dial-EN` 等可识别的主对白 Style 分别写 `MarginV`，中文在上、日文/英文在下；日文仅在超过中文 ×`dual_layout_scale`（默认 0.8）时缩小，原本更小则保留。**行距自适应二次收紧**：按 libass 行盒 `下排字号 + 2×实际描边` + 呼吸间距 `max(2, floor(4%×字号))` 逐层堆叠，默认预设描边加粗到 3（特粗）：主对白描边按 3 封顶（原描边 <3 保持原样），日文有效字号再 ×0.85（52 → 44），行距自适应随字号 / 描边 / 缩放 / 分辨率伸缩（1080p 描边3 间距 29px；低于「字号+2×描边」阈值会触发 libass 碰撞换序，脚本保留安全余量）。**双语文件禁用 force 渲染**：修复选字体 / 颜色后 `sub-ass-override=force` 把 CN=78 / JP=52 两行压成同字号（force 用 `sub-font-size` 统一渲染），现在字体 / 颜色走样式表定向覆盖，字号层级保留；样式级彩色仍被黑白预设替换，**内联 `\1c` 逐词彩色（强调词/歌词）保留原色**（歌词不是对白，用户确认）；修复选字体后 `@` 竖排（OP/ED 侧边职员表）被压成横排——逐 Style 写回 `@新字体` 保向。OP / ED / Top / Staff / Sign 与硬 `\pos` 不拆。双轨新增中英识别。**移除向后兼容承诺**：状态文件只认 `version=2`（旧格式忽略重置），API 文档与脚本不再为旧调用方保留兼容层。**标准白字黑边补齐描边判据**：白字 + 深灰紫描边（如 `#4A4243`）不再被误判成标准黑白而原样保留，自动预设通过样式表即时转为纯白/纯黑；自动套用不写描边粗细、不切 force，多 Style 字号层级保留。**恢复默认不再被自动预设顶回**：点击「恢复默认」后当前视频保持原样（取消 1.2s 后自动重检），换文件或手动重检才恢复自动预设。新增 T45e / T64-T69 与真机 5o / preset-g / preset-a-reset，单测 525 条、E2E 366 条 |
| v1.0.17 | 修复「**内封字幕本来就是正确的白字黑边，却被套用预设**」：片头第一句常是带 `\fad` 的职员表，检测在淡入中采样只采到描边混色像素，把标准白字黑边误判成彩色。现带 `\fad(` / `\fade(` 的事件不采样，等干净对白再检；连续跳过 3 次后照常采样（每句 `\fad` 的彩色字幕仍能转黑白）。修复「**左上角报告与其他消息堆显示**」：报告改走脚本私有 `osd-overlay`（`\an7` 左上角），不再 `show-text`、不再临时改全局 `osd-align-*`，与其它消息互不顶掉 / 堆叠；单测 458 → 466 条 |

> 若你的 mpv 仍显示旧的「非彩色字幕，保持原样」文案，说明内存里跑的是被自更新器降级过的 v1.0.5 —— **完全退出并重启播放器**。自更新器以文件头 `-- @version:` 判定本地版本，同版本不更新、本地更新时禁止降级。

<a id="sec-3"></a>
## 🖼 展示图

![uosc 字幕样式菜单](https://img.meituan.net/content/50ff6c2b3c5bbe2b66cc363ac948bc85356475.png)

![位置预设](https://img.meituan.net/content/1e35c10e718a0c79f640fa255e3b1115376117.png)

![字体选择器](https://img.meituan.net/content/736a4a418027744a4cf2f8e23b2f233f429096.png)

![颜色与描边](https://img.meituan.net/content/7856c0c121fb14cee2286b83d5d1772d417958.png)

![中日双语布局：中文在上、日文置底缩小](https://img.meituan.net/content/049ea738320986af80c11bcc7e461259322402.png)

---

<a id="sec-4"></a>
## 📦 安装 / 快速开始

<details open>
<summary><strong>方式一：直接拖文件（推荐）</strong></summary>

把本仓库 `scripts/` 文件夹里的 `uosc_subtitle_style.lua`，拖进 mpv 配置目录的 `scripts/` 文件夹：

```text
portable_config/                  ← mpv 配置目录（便携版在 mpv.exe 旁；
├── scripts/                         标准版在 ~/.config/mpv/）
│   └── uosc_subtitle_style.lua  ← 拖到这里
└── script-opts/
    └── uosc_subtitle_style.conf ← 可选：不放则全部用内置默认值
```

> [!IMPORTANT]
> 拖的是 `scripts/` **里面的那个 `.lua` 文件**，不要把整个 `scripts` 文件夹再套一层
> （`scripts/scripts/` 这种嵌套 mpv 不会加载）。

</details>

<details>
<summary><strong>方式二：从 Releases 下载</strong></summary>

前往 [Releases](https://github.com/awujiana/uosc_subtitle_style/releases) 下载最新版的两个**直接文件**（不打包 zip）：
`uosc_subtitle_style.lua` 放进 `scripts/`、`uosc_subtitle_style.conf` 放进 `script-opts/`。
`version.json` 是同一版本的机器可读清单，供脚本化安装与版本比对使用。

</details>

### 绑定按键（可选）

在 `input.conf` 里加一行，即可一键呼出字幕样式菜单：

```conf
ALT+Q script-message-to uosc_subtitle_style open-menu    # 字幕样式菜单
```

### 运行依赖

- **mpv ≥ 0.41**（用到 `secondary-sub-pos` 等分轨属性，低版本无此属性）。
- **uosc**（[tomasklaen/uosc](https://github.com/tomasklaen/uosc)）：菜单由它渲染。
  没装 uosc 也能用——自动降级为位置循环切换。

<a id="sec-5"></a>
## 🎮 使用说明

### uosc 菜单

呼出菜单后，顶部是**编辑目标**（主字幕 / 次字幕），下面是位置预设、缩放、字体、字号、
粗体、主色、描边、预设样式等区。所有修改即时生效并写入记忆；次字幕加载与否自动决定
「次字幕」项是否可点。

### 命令消息（script-message）

所有功能都可以用 `script-message-to uosc_subtitle_style <消息> [参数]` 驱动，
方便自绑按键或接入其它菜单：

| 消息 | 作用 |
| --- | --- |
| `open-menu` | 打开 uosc 菜单（无 uosc 时降级循环切换） |
| `cycle` | 循环切换目标轨的位置预设 |
| `target <main\|sec>` | 切换编辑目标轨道 |
| `pos <0-150>` | 设置目标轨 `sub-pos` |
| `scale <倍率>` | 设置目标轨 `sub-scale` |
| `nudge <±%>` | 以当前值为基准微调目标轨 `sub-pos` |
| `font <字体名\|reset>` | 字体覆盖（字体名含空格也不用引号，参数自动拼回） |
| `size <像素值\|reset>` | 字号覆盖（720p 等效像素） |
| `bold <on\|off\|reset>` | 粗体覆盖 |
| `color <#RRGGBB\|reset>` | 主颜色（`sub-color`） |
| `outline <粗细\|reset>` | 描边粗细（`sub-outline-size`） |
| `outline-color <#RRGGBB\|reset>` | 描边颜色（`sub-outline-color`） |
| `style-preset <big-bold\|original\|sync-other>` | 快捷预设 |
| `open-fonts` / `rescan-fonts` | 本机字体选择器 / 重新扫描 |
| `preset-apply` / `preset-save` / `preset-reset` | 套用 / 保存当前样式为预设 / 恢复出厂预设 |
| `preset-toggle-colored` | 切换「仅彩色字幕才套用预设」 |
| `preset-toggle-dual` | 切换「双语字幕（双轨）时保持原样」 |
| `preset-toggle-enabled` | 预设总开关 |
| `toggle-gray` / `toggle-all` | 灰色字幕也转黑白 / 全部字幕统一样式（共享样式表覆盖）开关 |
| `size-step <±px>` | 字号 ±1px 连续微调；黑边贴合时自动存进全局预设 |
| `ass-fontsize-toggle` | 内封定位 ASS 的 `Fontsize` 缩放 / 字号通道开关 |
| `letterbox-toggle` / `letterbox-refresh` | 上下黑边贴合开关 / 重新检测黑边 |
| `api <reply_to> <request_id> <action>` | 对外 API 请求-响应，见 [契约文档](docs/api-uosc-subtitle-style.md) |
| `inspect` | 重新运行样式检测并出报告 |
| `reset` | 恢复默认并清除记忆 |
| `fix-override` | 把目标轨 `sub-ass-override` 设为 `scale`（位置/样式的前置条件） |

> `api` 只做只读快照 + 白名单动作转发，**不会**新增字幕属性写入路径；**无兼容承诺**——字段 / 动作 / 消息格式可能随任意脚本版本删除或修改，调用方以 `user-data/uosc_subtitle_style/version` 判断能力可用性。
> `user-data` 是 mpv node 属性，订阅必须用 `observe_property(..., 'native')` / `get_property_native()`。

### 数据文件

运行时在 mpv 配置目录（`~~/`）写三个 JSON，删除即重置：

| 文件 | 内容 |
| --- | --- |
| `uosc-subtitle-style-state.json` | 当前各轨样式记忆（位置/缩放/字体/字号/粗体/颜色/描边） |
| `uosc-subtitle-style-preset.json` | 预设样式（颜色/描边/字体/字号/粗体/开关） |
| `uosc-subtitle-style-fonts.json` | 本机字体枚举缓存（按目录签名失效） |

### 在 uosc 控制栏加按钮（uosc.conf）

uosc 的播放控制栏（`controls`）是在它**自己的**配置文件 `script-opts/uosc.conf` 里定义的
（不是本脚本的 `uosc_subtitle_style.conf`）。本脚本的所有功能都通过
`script-message-to uosc_subtitle_style <消息>` 暴露（见上方「命令消息」表），所以只要在
uosc 的 `controls` 里加一个 `command:` 按钮、把点击动作指向这条消息，就能在控制栏上多一个
一键触发本脚本的按钮。

#### 语法

`controls` 是一串**逗号分隔**的条目，每个条目可选带可见性条件前缀 `<条件>`，整体格式：

```text
<可见条件>command:<图标名>:<点击时执行的 mpv 命令>?<悬停提示>
```

- **可见条件（可选）**：`<has_sub>` 仅当有字幕时显示；常用还有 `<video>` / `<audio>` /
  `<idle>` / `<stream>`，取反加 `!`（如 `<!idle>` 表示非空闲时）。多个条件用 `,` 或
  ` *+ *` 组合成「或 / 与」组（例如 `<video,audio>`、`<audio+!video>`）。
- **kind**：`command:` 表示「点击执行一条 mpv 命令」；此外还有 `button:`（uosc 内置按钮名，
  如 `subtitles` / `fullscreen`）、`script-binding:`（脚本绑定）、`cycle:`（状态切换按钮）、
  `space` / `gap`（分隔）。本脚本用 `command:` 最合适。
- **图标名**：Material Symbols 图标名，例如 `tune`（调节）、`format_color_text`（文字颜色）、
  `text_fields`（字体）、`font_download`（字体下载）、`refresh`（重新扫描）。找不到的图标名
  会被渲染成文字，换一个即可。
- **命令**：填 `script-message-to uosc_subtitle_style <消息>`，`<消息>` 取上方表格任意一项。
- **悬停提示**：`?` 后面是鼠标悬停显示的文字（中文直接写，无需引号）。

#### 在哪改

打开 mpv 配置目录下的 `script-opts/uosc.conf`，找到里面那一长行 `controls=...`，
把新条目**用逗号**拼进现有列表即可（建议放在靠近 `subtitles` 的位置）。

#### 示例一：加一个「字幕样式」按钮（呼出菜单）

```conf
<has_sub>command:tune:script-message-to uosc_subtitle_style open-menu?字幕样式
```
[![fbba665ca97f2816.png](https://img.meituan.net/content/4290cf0f128fad52ebe9db2cecdc99a48169.png)](https://img.meituan.net/content/4290cf0f128fad52ebe9db2cecdc99a48169.png)
- `<has_sub>`：只有加载了字幕（内封或外挂）才显示这个按钮；
- `tune`：用「调节」图标；
- 点击执行 `script-message-to uosc_subtitle_style open-menu`，即呼出本脚本菜单；
- `?字幕样式`：鼠标悬停提示。

拼到 `controls=` 里长这样（片段示意）：

```conf
controls=...,<has_sub>command:tune:script-message-to uosc_subtitle_style open-menu?字幕样式,<has_sub>subtitles,...
```

#### 示例二：加多个按钮（菜单 / 字体选择器 / 重新扫描字体）

```conf
<has_sub>command:tune:script-message-to uosc_subtitle_style open-menu?字幕样式,
<has_sub>command:font_download:script-message-to uosc_subtitle_style open-fonts?字体选择器,
<has_sub>command:refresh:script-message-to uosc_subtitle_style rescan-fonts?重新扫描字体
```

（三个条目用逗号连写；`<has_sub>` 让它们在无字幕时自动隐藏。）

#### 示例三：状态切换按钮（cycle，进阶）

若希望按钮能反映「预设开关」的开 / 关并随状态换图标，需要本脚本先注册一个可被 uosc 观察的
属性。本脚本当前**未**注册此类属性，所以最稳妥是用上面的 `command:` 按钮触发
`preset-toggle-enabled`（点击即切换，但图标不随状态变化）。等脚本注册了属性后，可用
`cycle:` 语法（4 个参数：kind、观察属性、点击命令、状态组）：

```conf
<has_sub>cycle:prop_name:script-message-to uosc_subtitle_style preset-toggle-enabled:on=toggle_on/off=toggle_off?预设开关
```

> [!TIP]
> - 改完保存 `uosc.conf` 后**重启 mpv** 才生效（uosc 不热加载 `controls` 配置）。
> - 图标名清单见 [uosc 仓库](https://github.com/tomasklaen/uosc)（Material Symbols）；
>   图标名写错只会显示成文字，换一个正确的即可，不影响功能。
> - 不想要按钮了，把对应条目从 `controls=` 里删掉即可。

<a id="sec-6"></a>
## ⚙ 配置项

全部配置在 `script-opts/uosc_subtitle_style.conf`（该文件带中文注释，47 项与脚本默认值一一对应，
由 `tools/sub-style-conf-verify.py` 强制校验键集合一致）。不放此文件 = 全部使用默认值。常用几项：

| 配置 | 默认 | 说明 |
| --- | --- | --- |
| `persist` | `yes` | 跨文件/重启记忆当前样式 |
| `pos_default` / `sec_pos_default` | `100` / `0` | 主/次字幕默认位置（mpv 原生默认值） |
| `pos_min_gap` | `25` | 两轨位置避让的最小间距（% 屏幕高度） |
| `dual_layout` | `yes` | 中日 / 中英双语自动布局：双轨时中文在上、日文/英文置底（日文缩小）；单轨 ASS 且 CN/EN/JP 主对白 Style 可识别时定向调整 MarginV / JP 字号 / 描边（默认预设描边 3 封顶，原描边更细则保持；JP 有效字号再 ×0.85，行距按字号 + 2×实际描边 + max(2, floor(4%×字号)) 自适应伸缩，避免碰撞换序），注释幕 / OP / Top 等不变 |
| `dual_layout_scale` | `0.8` | 双轨日文缩放倍率；单轨时作为日文字号相对中文的上限（`min(原日文字号, 中文字号×0.8)`，原本更小则不变） |
| `nudge` | `5` | 菜单微调步长 |
| `fonts` | Noto CJK 四款 | 字体候选列表（逗号分隔） |
| `sizes` / `colors` / `outlines` / `outline_colors` | 见 conf | 各属性候选（`标签=值` 或裸值） |
| `preset_enabled` | `yes` | 载入时自动套用预设总开关 |
| `preset_only_colored` | `yes` | 仅当字幕本身是彩色 / 灰色 / 白字+非纯黑描边（非标准黑白）时才套用；标准白字黑边保持原样 |
| `preset_skip_dual` | `yes` | **双语字幕（双轨）默认不套用、不改颜色** |
| `preset_color` / `preset_outline` / `preset_outline_color` | `#FFFFFF` / `3` / `#000000` | 预设主色/描边粗细/描边色（自动套用只改配色、不写描边粗细以免触发 force；描边粗细仅手动「套用预设样式」写入） |
| `preset_font` / `preset_size` / `preset_bold` | 空 / `0` / `keep` | 预设字体/字号/粗体（空或 `keep` = 不动） |
| `colored_threshold` | `40` | 判定「彩色字幕」的最小饱和度（max-min(RGB)，主色与描边色分别判定，任一达标即算） |
| `colored_outline_min` | `0.005` | 内封像素采样：白字+**细**彩描边时，非主色高饱和像素的占比下限（彩描边常 <2%，故单用此更低阈值判彩色） |
| `inspect_delay` / `report_ms` | `1.2` / `6000` | 载入后检测等待（秒）/ 报告显示时长（毫秒） |
| `inspect_retries` / `inspect_retry_delay` | `15` / `1.0` | 检测重试次数 / 间隔：字幕未及时加载或片头无对白时，等第一句对白出现再检 |
| `rebuild_delay` | `0.12` | override 切换的延迟设置（秒） |
| `fallback_cycle` | `yes` | 无 uosc 时降级为循环切换 |

v1.0.7 – v1.0.16 新增的键（完整清单与注释见 conf 文件）：

| 配置 | 默认 | 说明 |
| --- | --- | --- |
| `letterbox_enabled` / `letterbox_*` | 见 conf | 检测视频**内嵌**上下黑边并把主 / 次对白分别放进下 / 上黑边；含暗场守卫、扫描范围、留白比例、限缩上限 |
| `inspect_all_internal` / `preset_all_internal` | `yes` / `yes` | 逐轨检查所有内封字幕；内封除标准白字黑边外一律套黑白预设 |
| `ass_fontsize` / `ass_fontsize_ratio` | `yes` / 见 conf | 把缩放与字号折成 ASS `Fontsize` 写进 `sub-ass-style-overrides`，让带 `\pos` 的内封字幕真正可缩放 |
| `size_step` / `size_min` / `size_max` / `size_step_saves_preset` | `1` / 见 conf / 见 conf / `yes` | 字号 ±1px 微调的步长、边界，以及黑边贴合时是否把放大值存进全局预设 |
| `ass_pos_shift` / `ass_anchor_ratio` | `yes` / `0.94` | v1.0.11：用 `PlayResY` 覆盖让 `\pos` 内封对白可下移并落进黑边；锚点比例用于反解黑边目标 |
| `show_report` | `yes` | v1.0.11：左上角检测报告 OSD 总开关；设 `no` 完全不输出、不改 `osd-align-*`，但检测 / 黑白预设 / 黑边贴合照常执行 |
| `show_keep_original` | `no` | v1.0.14：未套用预设（保持原样）时是否仍弹左上角报告；与 `show_report` 是「与」关系，套用预设的报告不受影响 |
| `ass_pos_shift_max` | `1.06` | v1.0.15：`PlayResY` 位移倍率 `ratio` 的**画面边界上限**（可配 `1.0~1.5`，越界 / 非数字回退 1.06）。`\pos` 的 Y 是 ASS 盒底对齐点，盒底 ≈ `ass_anchor_ratio × 帧高 × ratio`，超过 `1/0.94≈1.064` 就会被画面下边缘裁掉。手动微调 / pos 预设 / 黑边反解三条来源都受此限；到上限后继续点下移会明确提示 |

> [!NOTE]
> mpv 的 conf **不支持行尾注释**（`key=value  # 注释` 会把整段当值），所以仓库里的
> conf 注释全部独立成行；自己改的时候请保持这个写法。

<a id="sec-7"></a>
## ⚠ 注意事项

### 🎯 最适配的字幕轨道做法

脚本的全部自动能力（双语上下分离、字号层级、黑白预设）都建立在**能识别语言**之上。
按下面的方式准备字幕，体验最完整：

| 场景 | 推荐做法 |
| --- | --- |
| 双轨双语（最稳） | 中文轨 + 日文/英文轨各一条，轨 `title`/`lang` 写清楚（`简体中文` / `zh` / `日本語` / `jpn` / `eng`…）。mpv 原生 `sub-pos` / `secondary-sub-scale` 分轨，中文在上、下层轨置底（日文 ×0.8、英文原大） |
| 单轨双语 ASS | 中日两行用**两个独立的底部 Style**（Alignment 1/2/3），Style 名含语言词：`Dial-CN` / `Dial-JP` / `CN` / `JP` / `中文` / `日本語` / `English` / `EN` 等（《Fool Night》NEST 字幕组即为此结构，脚本按 `Dial-CN.MarginV` / `Dial-JP.Fontsize` 定向排版） |
| 单轨单语 ASS | 任意命名均可；所有字号/位置/颜色通道完整可用 |
| 竖排字幕（OP/ED 侧边职员表） | 样式字体用 `@` 前缀（如 `@獅尾加糖宋體`）；脚本 v1.0.18 起换字体时会逐 Style 写回 `@新字体` 保向 |

### ⚠ 常见轨道问题

- **双语写在同一行/同一 Style**（如 `中文\N日文` 且两行共用一个 Style）：脚本无法按语言拆分，保持片源原样——这是 libass 数据模型决定的，不解析对白文本猜语言。若片源里既有 `Dial-JP`(52) 等日文 Style，却把某句双语写成同一事件 `\N` 两行共用 `Dial-CN`(78)，这一句的日文行仍与中文同字号且无法拆开（libass 没有「按行覆盖样式」的通道，改写事件需重建字幕解码器，属技术禁区）；但《Fool Night 11》真机 IPC 与墨迹行高实测（中文 50px、日文 34px）确认其双语对白是**两条独立 Style 事件**，脚本可正常按 `Dial-CN` / `Dial-JP` 分离并自适应行距。
- **事件内联 `\pos(...)`**：对 `sub-pos` / `sub-scale` 全部豁免，位置以片源为准；字体/颜色/字号仍可通过样式表覆盖修改。
- **竖排被压成横排**：v1.0.17 及之前选字体后全局 `FontName=` 会压掉 `@` 前缀；v1.0.18 起对每个 `@` 样式定向写回带 `@` 的字体。若事件内联 `\fn某字体`（无 `@`）写死了字体，样式表无法覆盖，属片源自身问题。
- **图形字幕（PGS / VOBSUB）**：不走 libass，位置/样式完全不可调。
- **繁体轨**（如 `繁日雙語`）：与简体同等识别，作为「中文侧」参与布局。
- **OP / ED / Sign / Top / Staff / Note / Ruby 等样式**：一律不参与上下分离与位移，只可能被「字体/颜色」类覆盖按 v1.0.18 的规则定向处理（竖排保向）。

- **mpv ≥ 0.41**：依赖 `secondary-sub-pos` / `secondary-sub-scale` 等分轨属性。
- **ASS 字幕**功能完整；**图形字幕（PGS/VOBSUB）**不走 libass，位置/样式均不可调。
- **外挂 ASS 与内封字幕**都支持；样式检测对外挂解析 `[V4+ Styles]`，内封用截图差分。
- 字体/字号/描边的修改只对**目标轨**生效；**粗体是解码器级共享**（mpv 无分轨粗体通道，菜单已注明）。
- 带 `\pos` 的 signs/特效幕属于 libass explicit 事件，**位置**不受 `sub-pos` / `sub-scale` / `sub-margin-y` 影响；字体 / 主色 / 描边色 / 字号靠改写 ASS 样式表生效（v1.0.6 / v1.0.9）。**v1.0.11 起**改由覆盖 `[Script Info]` 的 `PlayResY` 做整体比例位移，1% 微调与黑边贴合同步作用于 `\pos` 字幕，`Fontsize` 同比反补保持物理字号；关掉 `ass_pos_shift` 才回到「保持原位」。⚠ 该通道解码器级共享、以画面顶部为原点，次轨 `\pos` 无法同时进上黑边；**禁止** `strip`（丢定位标签且让 style-overrides 整体失效）。
- **v1.0.12 · 切轨 / 多行 / 编辑目标**：有多种内封字幕的视频切轨后，脚本会按新轨的 `PlayResY` 与 `Default.Fontsize` 反解字号补偿，保持物理字号与首次适配一致（`sid` / `secondary-sid` 切换也会补一次重算）；多行对白**只按最下面一行匹配字号**，行数另计入整块盒高做限缩，本文件内按见过的最大行数保守处理，保证所有行都在视频画面内；点击菜单「编辑目标」时，由彩色检测自动适配的样式会随目标轨迁移，不再恢复默认。三项均不新增配置项。多行盒高的行数来源做了冗余：`sub-text` / `sub-text-ass` / `secondary-sub-text` 任一可用即可；⚠ 图片型视频 + 内封 ASS 的夹具下前两者恒为 nil（不带脚本也一样），故该边界由单测覆盖，真机探针只打印诊断值。
- **v1.0.13 · 换片清场 / 切轨重检**：`sub-ass-style-overrides` 是解码器级共享列表，字幕解码器卸载不会清；黑边贴合写进去的 `PlayResY` / `Fontsize` 是按上一部片子算出的绝对值，若留到下一部会把位置与字号一起带过去。现在 `end-file` 立即剔除本脚本托管的覆盖项（用户 / 其它脚本写入的项保留），`file-loaded` 再复位遗留的重试与行数重排定时器。切轨方面**不再按轨 id 去重**：切到内封、切到外挂、切回已检查过的轨都会重新检测——先清掉 `auto=true` 的自动样式（手动样式不动）再采样，所以「切一次非黑白字幕」不会再残留。左上角报告不再输出逐轨进度（切轨一律重检后该文案会误报漏检），需要时读 API `state.internal_tracks`。均不新增配置项。
- **v1.0.14 · 保持原样默认静音**：常用片源多为标准白字黑边，「非彩色字幕，保持原样」会在每次切轨时刷左上角 OSD。现在默认不弹（`show_keep_original=no`），套用了预设的「已套用预设样式」仍照常显示；`show_report=no` 依旧是彻底关闭一切左上角输出的总开关。
- **v1.0.15 · 画面边界守护**：`ass_y_ratio()` 恒 ≤ `ass_pos_shift_max`（默认 `1.06`）。带 `\pos` 的 ASS 对白，盒底 ≈ `ass_anchor_ratio × 帧高 × ratio`；旧版把手动位移 clamp 到 `2.0`，连续点下移会把对白推出视频画面（用户截图「一部分在视频外」）。现在手动 1% 微调、pos 预设与黑边贴合反解三条来源统一钳位，`Fontsize` 补偿仍与 `PlayResY` 取同一个 ratio；到上限后继续点下移会明确提示而不是静默吞掉点击。真机门禁 `sub-style-probe-bounds.lua` 用「像素数 ≥ 基线 75% + 盒高不缩水 + 完整在帧内」三重判据守住这条边界——只看 `y1 <= h-1` 会漏判贴边裁切。详见架构文档 §23。
- **v1.0.16 · 中日双语保持原字号层级**：识别为中日双语后不再写共享 ASS `Fontsize` / `PlayResY`（它们会把字幕组原本「中文大、日文小」的多 Style 压成同一字号，并把两轨一起位移）。双轨用 mpv 原生 `sub-pos` 与 `secondary-sub-scale`（默认 `0.8`）分开，单轨双语完全保留 ASS 原始字号与行距。轨道标题支持「简体中文 / 日本語」等非 ISO 写法；单轨还可从 Style 名或对白里的假名+汉字识别。详见架构文档 §24。
- **v1.0.17 · 淡入淡出不采样 / 报告独立 OSD 层**：片头第一句字幕事件常是带 `\fad(1000,200)` 的职员表，检测在淡入中采样只采到深色描边混色像素，标准白字黑边被误判成彩色并错套预设。现 `sub-text-ass` 含 `\fad(` / `\fade(` 的事件不采样，等干净对白再检；连续跳过 3 次后照常采样。左上角报告改走脚本私有 `osd-overlay`（`\an7` 左上角锚点），不再 `show-text`、不再临时改全局 `osd-align-*`，与其它消息互不顶掉 / 互不堆叠，黑边贴合的空白微扰也清不到它。详见架构文档 §25。
- 视频**内嵌**上下黑边 ≠ 播放器窗口 letterbox：mpv 的 `sub-use-margins` / `sub-ass-force-margins` 只管后者，本脚本的 `letterbox_*` 用逐行亮度采样处理前者。
- `sub-margin-y` 是 INT 属性且主 / 次轨共享，脚本会取整并在关闭贴合 / 切文件时显式还原。
- Windows 实测（mpv 0.41）；Linux/macOS 的字体枚举路径已内置，理论可用但未经真机验证。
- 首次打开字体选择器会有一次全盘字体冷枚举（约 1-3 秒），之后走签名缓存。

<a id="sec-8"></a>
## 🧪 测试

仓库自带完整的单测与真机端到端测试（改代码后请先跑门禁，判据是退出码与汇总行，不要只看 tail）。
所有命令都在**仓库根目录**执行；`luajit.exe` 可用任意 LuaJIT 5.1 可执行文件替代：

```bash
# 1. Lua 语法门禁（递归检查全部 .lua）
luajit tools/lua-syntax-check.lua

# 2. 单元测试（574 条断言，stub 掉 mpv API，任意目录可跑）
luajit tools/sub-style-test.lua

# 3. conf 静态门禁（按 mpv 解析语义复算：键集合 / 布尔 / 数值 / 字符串含 # ）
python tools/sub-style-conf-verify.py

# 4. 真机 E2E：分轨 / 状态 / 重置 / 字体选择器 / 字幕流连续性 / 预设七用例 /
#    截图视觉判据 / 灰字与 \pos 顶部字幕 / 黑边贴合 / 最小 MKV 夹具的 Fontsize
#    通道 / 对外 API 探针 / 5g \pos 对白进黑边 / 5h show_report 开关两轮对照 /
#    5i 三条内封轨切换字号自动匹配 / 5j 多 Style 下只按最下行对白定字号 /
#    5k 内封⇄外挂切轨（含切回）重检 / 5l 有黑边→无黑边换片清场 /
#    5m 画面边界守护（带 / 不带内嵌黑边两夹具，连续下移不得把对白推出帧外）
#    需要 mpv.exe 与装了 Pillow 的 Python（本机为 C:\Python314\python.exe）
#    注：B/E 预设与 5k 切轨轮次显式加 show_keep_original=yes，因为 v1.0.14 起
#    「保持原样」默认静音会让依赖左上角报告像素 / report_shown 的判据失效；
#    默认静音本身由单测 T27d / T27e 守。
MPV_EXE=/path/to/mpv.exe python tools/sub-style-e2e.py
```

E2E 会自动识别两种布局：

- **生产整合包**（仓库上一级目录有 `mpv.exe`）：直接复用现有 `portable_config` 与 uosc，行为与旧版一致。
- **独立仓库**（本仓库）：读 `MPV_EXE` → PATH，自动追加 `--config-dir=<仓库根>` 与 `--idle=no` 隔离用户全局配置；uosc 从 `UOSC_MAIN` 或 `MPV_EXE` 旁的 `portable_config/scripts/uosc/main.lua` 复制测试副本到 `scripts/uosc/`；该目录已被 `.gitignore` 排除，保留供后续 E2E 复用，不会进入提交或源码分发。找不到 uosc 时字体选择器三项记 SKIP 并打印原因，不影响其余断言。
- `uosc_staff_credits` 是整合包里的另一份脚本；本仓库没有它时，API 探针自动跳过那 7 条职员表断言（`SUBSTYLE_STAFF_API=0`），**不伪造 PASS**，期望表同步收缩。因此本仓库实测为 **375 条 PASS**（生产整合包预计 **382 条**，差 7 条），`SUMMARY sub-style-e2e PASS fail=0`，API 探针 14 / 14；其中新增 preset-g（内封白字 + 深灰紫描边转纯黑）9 条，preset-a 新增「恢复默认后当前文件保持原色」断言（reset 后等待超过 `inspect_delay`：`PrimaryColour`/`OutlineColour` 覆盖为空、字幕带 yellow=1840 / white=0），5o 双语布局新增描边 3 / 行距断言（下半部对白带 `gap=5px`、`Dial-CN.MarginV=71`、`Dial-JP.Fontsize=53`、`Outline=3`）、font 轮同名字体两跳重建断言、natural 轮日文在前保留原生紧贴行距断言，以及 layered 轮中文/日文分层保留原版紧贴与旧版行距预设选择/持久化断言、5o 竖排职员表断言（`bl-vertical-staff-column`：左侧 25% 区域 bbox 高 ≥ 2×宽，且左侧像素不干扰对白分带），v1.0.16 的 5n 双语组 7 条，v1.0.15 的 5m 两夹具共 41 条（各 `PROBE SUMMARY pass=18 fail=0`），v1.0.13 的 5k / 5l 共 25 条，v1.0.12 的 5i / 5j 共 24 条。

关键夹具 / 探针：`tools/sub-style-mkv-fixture.py` 用纯 Python 写最小 Matroska（MJPEG 单帧 + 内封 ASS `\pos` 事件），
不依赖 ffmpeg 也不依赖 4GB 示例视频；v1.0.12 起 `styles` / `extra_subs` 可组合出多 Style、任意多条内封轨与 `\N` 多行对白，v1.0.16 起可用 `lang=` 写 TrackLanguage 验证双语识别；v1.0.18 起可用 `video_frames` / `fps` 生成多帧真实视频流（mpv 判为 Video 才会暴露内封 `sub-text`，供像素采样类断言），`primary_ass` / `outline_ass` 可改 Default 样式配色；不传新参数时行为与旧夹具一致。
`tools/sub-style-probe-{pos,bars,fontsize,api,shift}.lua` 分别覆盖定位字幕、黑边、字号通道、API 与 v1.0.11 位移 / 报告开关；
`tools/sub-style-probe-tracks.lua` 的 `MODE=switch` / `MODE=styles` / `MODE=bilingual` 覆盖 v1.0.12 的三轨切轨与多样式表基准、v1.0.16 的中日双语原生布局；
`tools/sub-style-probe-reinspect.lua` 的 `MODE=tracks` / `MODE=files` 覆盖 v1.0.13 的内封⇄外挂切轨重检（含切回）与换片清场；
`tools/sub-style-probe-bounds.lua` 覆盖 v1.0.15 的画面边界守护（`bars=24` / `bars=0` 两夹具，判据同时看像素数、盒高与帧边界）。

<a id="sec-9"></a>
## 📄 文档

- [架构文档](docs/uosc-subtitle-style-architecture.md) —— 数据模型、mpv 能力矩阵、应用引擎、真机实证结论（§19 v1.0.10 API 与黑边判据，§20 v1.0.11 位移通道 / 黑边反解 / 报告开关，§21 v1.0.12 切轨字号补偿 / 多行盒高 / 自动样式迁移，§22 v1.0.13 跨文件状态生命周期与切轨重检，§23 v1.0.15 画面边界守护与真机复现数据，§24 v1.0.16 中日双语字号层级，§25 v1.0.17 淡入淡出不采样 / 报告独立 OSD 层，§26 v1.0.18 单轨双语按 Style 排版）。
- [对外 API 契约](docs/api-uosc-subtitle-style.md) —— 状态字段表（含 v1.0.15 `ass_y_limit`）、请求-响应协议、动作白名单、错误码与集成示例。
- [贡献指南](CONTRIBUTING.md) —— 门禁清单与代码 / 文档约定。
- [更新日志](CHANGELOG.md) —— 各版本变更记录。
- [维护约定](AGENTS.md) —— 项目硬约束与改动前检查。
- [Release Notes](https://github.com/awujiana/uosc_subtitle_style/releases) —— 各版本发布说明（见 Releases 页面）。

<a id="sec-10"></a>
## 💬 反馈建议

提交 Issue 时建议附上：

- 系统 / 运行环境版本（mpv 版本、操作系统、uosc 版本）
- 复现步骤
- 相关日志（mpv 输出，可用 `--msg-level=all=info`）
- 截图或录屏
- 出问题的具体对象（字幕文件 / 轨道 / 配置项）

问题反馈：[Issues](https://github.com/awujiana/uosc_subtitle_style/issues) ｜ [Discussions](https://github.com/awujiana/uosc_subtitle_style/discussions)

<a id="sec-11"></a>
## 🙏 参考与致谢

- 运行时依赖 [uosc](https://github.com/tomasklaen/uosc)（LGPL-3.0，**不随本仓库分发**，菜单经 `script-message` 与其交互）。
- 视觉测试判据依赖 [Pillow](https://python-pillow.org)（仅测试需要，运行时不依赖）。
- 文档风格参考《我的 README 风格》输出规范。

## 🏷 关联标签

<p align="center">
  <a href="https://github.com/topics/mpv"><img alt="mpv" src="https://img.shields.io/badge/mpv-1f6feb?style=flat-square"></a>
  <a href="https://github.com/topics/uosc"><img alt="uosc" src="https://img.shields.io/badge/uosc-1f6feb?style=flat-square"></a>
  <a href="https://github.com/topics/lua"><img alt="lua" src="https://img.shields.io/badge/lua-1f6feb?style=flat-square"></a>
  <a href="https://github.com/topics/subtitle"><img alt="subtitle" src="https://img.shields.io/badge/subtitle-1f6feb?style=flat-square"></a>
  <a href="https://github.com/topics/mpv-script"><img alt="mpv-script" src="https://img.shields.io/badge/mpv--script-1f6feb?style=flat-square"></a>
</p>

> 以上为本仓库的 GitHub Topics（关联标签）；可在仓库首页 Topics 区或 `gh repo edit awujiana/uosc_subtitle_style --add-topic "..."` 维护。

<a id="sec-12"></a>
## 🔗 关联仓库

- [awujiana/mpv-bingshan](https://github.com/awujiana/mpv-bingshan) — 冰山 MPV 配置整合包，本脚本的生产运行环境（开箱即用配置树）
- [awujiana/mpv-script-updater](https://github.com/awujiana/mpv-script-updater) — 公共 `updater.lua` 自更新模块与脚本更新规范（本脚本的文件头 `@version` 由它读取）
- [awujiana/uosc-staff-credits](https://github.com/awujiana/uosc-staff-credits) — 姊妹实现，同样提供对外 API v1.0.0
- [awujiana/uosc_danmaku](https://github.com/awujiana/uosc_danmaku) — 同生态的 uosc 弹幕插件
- [tomasklaen/uosc](https://github.com/tomasklaen/uosc) — 本插件依赖的 uosc UI 框架（第三方）

> 完整的脚本 / 组件仓库索引（表格形式）见 [mpv-bingshan 脚本仓库索引](https://github.com/awujiana/mpv-bingshan/blob/main/docs/script-repositories.md)。

<a id="sec-13"></a>
## 📮 作者联系方式

- GitHub：[@awujiana](https://github.com/awujiana)
- 邮箱：[bingshanlengtie@qq.com](mailto:bingshanlengtie@qq.com)
- 问题反馈：[Issues](https://github.com/awujiana/uosc_subtitle_style/issues) ｜ [Discussions](https://github.com/awujiana/uosc_subtitle_style/discussions)

<a id="sec-14"></a>
## 📄 开源协议

本项目基于 [AGPL-3.0](LICENSE) 开源。任何人使用、修改或分发本项目的代码，
若以网络服务器形式向用户提供交互服务，必须同样以 AGPL-3.0 公开其完整对应源代码。
