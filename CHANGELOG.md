# 更新日志

本项目所有值得注意的变更都记录在这里。格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。`version.json`、脚本文件头 `-- @version:` 与 Release tag 三者必须一致。

## [未发布]

### 修复

- **v1.0.29 清理不必要的兼容与兜底（几何未知窗口统一 + 死兜底移除）**：v1.0.28 为保留本地文件「加载链即写叠层」的旧行为，把几何未知窗口写成 `runtime.single_geometry_unknown = runtime.style_list_stream()`（本地文件恒 false），并保留 T64/E2E 旧契约——属于不必要的兼容分支。现移除：`style_list_reset()` 对新文件一律置 true，`reinspect_track()` 换轨置 true，流媒体与本地文件统一在首句判定出 CN/JP 几何（layered 或 ≥2 行对白）之前只写配色、不写 `MarginV` / `JP.Fontsize` 叠层。同时修复该窗口下的补写时机：首句双行且 `natural=false`（中文在前，与默认值相同）时，清除几何未知标志后必须补一次 `apply_all(false)` + `nudge_reconfigure()`，否则叠层要等下一次触发才写（T64 默认几何用例暴露）。另删除几处不可达兜底：`single_style` 四个已初始化字段上的 `or` 默认值、`preset and` 空值保护、`dual_layout_scale` 类型回退，以及加载期预判里冗余的 `single_geometry_unknown = true`（reset 已置位，且若首句已判定几何则不应回退为未知）。另补 `runtime.geometry_undeterminable()`：图片型视频（`current-tracks/video.image=true`）mpv 恒不填 `sub-text`，几何永远无法判定，此时不阻塞默认叠层（E2E 5o layout 轮单帧图片夹具暴露）。另修正 5o 竖排职员表夹具（用户截图指正「左边的字不可读，应竖着」）：mpv/libass 对单行 `@` 文本把 8 个字按横向步进画在同一行、字形互相重叠；夹具事件改为逐字 `\N` 排成竖列，探针 `stats()` 单独统计左侧 25% 区域 bbox 并新增 `bl-vertical-staff-column`（高 ≥ 2×宽）断言，同时把左侧竖排像素从对白分带中排除。单测 569 → 574 条（新增 T72 本地文件几何窗口 4 条、T64 补 `t64-file-loaded-reopens-geometry-window`；T64/T65 夹具在 file-loaded 后补首句双行对白以模拟真实到达），E2E 374 → 375 条。

- **v1.0.28 07 集「一开始长上下间距、后面又变回原字幕样式」**：用户报障并确认是 07 集（torrserver 流 `cth082fqkod7vdzfp`，`sub-ass-extradata` 与 03 集同款灰紫描边 `#4A4243`，首句为片头单行屏幕字「小 钢 珠」pt=0.04，对白从 pt=2.84 起）。真机复现两条路径：① 冷启动：预判写配色后，首句单行「小 钢 珠」到达时 `ass_note_text` 过早清除 `single_geometry_unknown`，重播时 `single_language_style_entries()` 按默认分支写入 `Dial-CN.MarginV=62 / Dial-JP.MarginV=10 / Dial-JP.Fontsize=44`（挂起到 pt=2.67 落盘），对白「能不能别约在这里见面」显示长上下间距 + 缩小日文（用户图 1）；② 续播（`start=5.238`）：`file-loaded` 加载链直接写叠层（无配色），空档 `FLUSH #=0` 清空 → 变回原样式紧贴（用户图 2），随后检测链才 EAGER 套用。修复：`runtime.single_geometry_unknown` 语义改为「流媒体几何尚未判定」——`style_list_reset()` 在流媒体置 true（本地保持 false），`ass_note_text` 不再一进来就清标志，仅在 layered 判定成功或拿到 ≥2 行对白（natural 判定完成）时清除；期间 `single_language_style_entries()` 返回 `{}`，只写配色不写叠层；`reinspect_track()` 换轨时重新置 true。单测新增 T71 六条（`geo-unknown-preapply-no-layout` / `geo-unknown-single-line-no-layout` / `geo-unknown-layered-no-layout` / `geo-unknown-resume-load-no-layout` / `geo-known-natural-no-layout` / `geo-known-same-layer-writes-layout`），总 **569 条全绿**；07 集冷启动与续播 GPU 截屏确认「能不能别约在这里见面」「而且我讨厌小钢珠」均为白字纯黑描边 + 原生紧贴行距，无叠层、无「叠层→原样」跳变；E2E **374 条 PASS / 0 FAIL**。

- **v1.0.27 前面有 OP / 前段无对白时正片不自动套用预设**：检测链曾把 OP 歌词 / Staff / Title / ED 等非对白字幕当作对白采样，一旦判「标准黑白」即 `inspect_done=true` 锁死，之后真正的灰紫对白永不重检。新增 `runtime.current_subtitle_is_non_dialogue()`（解析 `sub-text/ass-full` 的 `Dialogue:` Style 名，全部命中 `non_dialogue_ass_style` 才判非对白），`run_inspect` 与 `sub-text` 观察器在非对白段跳过采样、不置 `inspect_done`、不消耗 `inspect_total` / `inspect_attempts`，按 `inspect_retry_delay` 有界等待（`non_dialogue_wait` ≤ 900）；加载期预判放行 pt ≤ 1 的非对白句中窗口，`runtime.early_preapplied` 为真时短路像素检测。单测新增 T70 五条（OP 不锁死 / OP→对白 / ED 不锁死 / ED→小剧场有空档 / ED→小剧场无空档紧接），总 **563 条全绿**；复现片与真实流冷启动/定位起播均验证通过。

- **v1.0.26 断点续播 / 定位起播时自动预设「没有变化」**：生产配置 `save-position-on-quit=yes` + `watch-later-options=start,vid,aid,sid` 恢复起点（实测 `start=20.32, sid=1`）时，`sub-ass-extradata` 与首句字幕几乎同时到达。v1.0.25 加载期预判把配色写入交给 `style_list_write`，因已进句中被门禁挂起到空档（或写得稍早时解码器重建与 CN/JP 字幕包投递撞车，只找回日文、中字整句丢失），当前句保持原灰紫描边 `#4A4243`、黑描边几乎为 0 —— 真机复现用户报障。现给预判加硬边界 **仅 `playback-time ≤ 1.0` 且未进句中**（真正冷启动窗口）：续播 / 定位起播一律跳过预判，交回原像素检测 + v1.0.23 eager 回退 seek 重 demux 找回整句；若预判调用期内首句竞态到达产生 `style_list_pending`，立即清空挂起值并调用 `style_list_eager_write(pending)` 走 eager，绝不静默挂起。单测新增 `early-preapply-resume-not-early`（pt=20.3 且 sub-text 空时不预判、不挂起、不 seek），总 **558 条全绿**；真实流断点续播验证：1.2s 后检测链 EAGER-WRITE + REDISPLAY-SEEK，`PrimaryColour=&H00FFFFFF | OutlineColour=&H00000000` 生效，双语完整、原生紧贴几何。

- **v1.0.25 修复 v1.0.24 加载期预判在初次启动时引入的两个回归**：用户三图对照实证（正确套用版 / 错误版 / 原片版）：① **双语行距与日文字号错误**——v1.0.24 的 ASS 头预判在首句 `sub-text/ass-full` 到达之前调用 `apply_all`，`single_layered_native` / `single_natural_order` 尚未建立，`single_language_style_entries()` 写出显式 `Dial-CN.MarginV=62` / `Dial-JP.MarginV=10` / `Dial-JP.Fontsize=44` 叠层，把原版紧贴排版改成更大的中文间距 + 被缩小的日文；流上首句的清理写入又被 v1.0.22 门禁推迟到空档，导致首句乃至整段保持错误几何。现新增 `runtime.single_geometry_unknown`（预判期置 true，首句 `ass_note_text` 或换文件复位），`single_language_style_entries()` 在此窗口直接返回 `{}`，解码器 init 直接用原生 ASS 几何，只写 `PrimaryColour` / `OutlineColour` 配色。② **左上角报告与弹幕启动提示撞字串行**——预判在 `pt≈0.2` 弹 6s 报告，正好与 uosc_danmaku 的 3s「匹配内容 / 弹幕加载完成」共用 `n7` 左上 `ass-events` overlay，两行文字互相覆盖。现加载期无感预判不弹报告（`runtime.last_report_show=false`），结果直接体现在第一句画面上，排查用 `SUBSTYLE_GATE_DEBUG=1` / API 快照。另补两条竞态守卫：预判期 `runtime.early_preapply_active` 禁止 eager seek（首句竞态到达改走门禁挂起）；`sid=auto→1` 初始解析（`runtime.early_preapplied` + `runtime.initial_sid_resolved`）不触发 `reinspect_track()` 撤销自动预设重检，避免定位起播时无谓回跳。单测新增 `early-preapply-no-layout-override` / `early-preapply-no-osd-report` 并把 `sid` 解析纳入 `early-preapply-no-late-inspect`，总 **557 条全绿**；真实流冷启动与 `--start=19` 定位起播样式表均只剩 `PrimaryColour=&H00FFFFFF | OutlineColour=&H00000000`，无 `MarginV` / `Fontsize` / `EAGER-WRITE` / `REDISPLAY-SEEK`，几何与原片紧贴排版一致。

### 新增

- **v1.0.24 流媒体加载期 ASS 头预判（early preapply，消除 v1.0.23 回跳代价）**：用户追问「还有没有更好的解法」。真机探针证实 `sub-ass-extradata` 在真实 torrserver 流 `pt=0`（首句 `pt=3.378`）即带齐 `[V4+ Styles]` 的 `PrimaryColour` / `OutlineColour`（`Dial-CN` = `&H00FFFFFF` + `&H0043424A` 白字灰紫描边），无需等第一句像素、无需句中重建 + 回退 seek。新增 `runtime.ass_header_preset_info()`：解析 `[V4+ Styles]` 的 Format/Style 颜色（ASS `&HAABBGGRR` → `#RRGGBB`），只取底部对齐的主对白 Style（`main_dialogue_lang_hint` / `runtime.non_dialogue_ass_style` 排除 Top / Staff / Sign / Title / OP / ED / IN 等非对白配色），复用 `needs_preset` / `is_colored_hex` / `is_white_with_nonblack_outline` 既有判据；仅在「网络流 ∧ 内封 ASS ∧ 首个头 ∧ `not style_list_busy()` ∧ 明确需要转黑白」时于 `reapply_ass_track` 中提前 `apply_preset(true, true)` 并置 `inspect_done=true`，样式表在解码器 init 之前就位。标准黑白头、本地文件、外挂字幕、双轨跳过、迟到头与内联 `\1c` 彩字一律回退原像素检测 + v1.0.22 门禁 / v1.0.23 eager。单测新增 `early-preapply-*` 9 条（流上白字灰紫头提前写色且无 seek/二次检测 / 标准黑白不套 / 本地跳过 / 外挂跳过 / 双轨跳过 / 迟到头跳过）；真实流冷启动对照：首句 `pt=3.587` 由原「白字 + 灰紫描边（graypurple=3530, black=0）」变为「白字 + 纯黑描边（black=3743, graypurple=261）」，`[SLG]` 无 `EAGER-WRITE` / `REDISPLAY-SEEK`，零播放位置回跳。

### 修复

- **v1.0.23 第一句双语字幕没有套上预设样式（套用类写入「立即生效 + 回退找回」）**：v1.0.22 写入门的代价——自动预设的检测（像素采样）必须等第一句显示后才能跑，写入落在句中只能挂起到空档，第一句保持原样式（用户报障「没有应用上第一句」，报告 OSD 显示已套用但渲染未变）。现在「套用类」写入（自动/手动预设、字体、字号、颜色、描边、粗体、行距预设等用户可感知的样式变更，经 `runtime.style_list_apply_eager` 标记）在流上句中改为**立即写 + 回退 seek 重 demux**：seek 会把已消费的字幕包重新投递给新解码器（用户原始报障「seek 回去就有了」即此机制），当前句带新样式完整重显。回退目标 = `sub-text/ass-full` Dialogue 行解析出的**当前句所有事件的最早起始时间 − 0.1s**——⚠ 不能用 `sub-start`+ε：单轨双语是 CN/JP 两个事件、起始可相差零点几秒，目标落在某包之后且关键帧夹在中间时该包不会被重投（真机实证 target=sub-start+0.05 只找回日文、中字仍丢）；目标早于最早包则关键帧重读必然覆盖全部字幕包。条件：流媒体 ∧ 句中 ∧ 句龄 ≤2s ∧ 未暂停（回退幅度有界；暂停中 seek 后字幕包不解码，仍走挂起路径）；ass-full 解析失败退回 sub-start−0.3。单测新增 `stylegate-eager-*` 4 条（立即写+seek 到解析目标 / 句龄>2s 回落挂起 / 本地立即写不 seek / 空档立即写不 seek）；真实流验证：首句套样式后回退 seek，`sub="待ち合わせ\n会合"` 整句双语找回、CN 带（960–990 桶）全程在场。可见代价：套用瞬间播放位置回跳句龄（≤2s，一般 ~1.2s），音视频从句首重放，目标点在 demuxer 回退缓存内不触发网络重缓冲。
- **v1.0.22 流媒体首句双语中字丢失（样式表写入门）**：用户报障「初次打开视频转预设样式时丢失第一句双语字幕的中字，跳回去重播才有」。真机实证（torrserver 流 + CR WEB-DL 内封简日双语单轨）：第一句双语显示期间，双语识别 / extradata 补应用 / 预设套用链写 `sub-ass-style-overrides` 触发字幕解码器重建，而流上已消费的字幕包无法像本地文件那样从 demuxer 队列重读，重建后新解码器拿不到该包——首句中字整句丢失（只剩日文），seek 回去重新 demux 才恢复；本地文件播放中包仍可重读，历届 E2E 因此从未复现。新增**仅流媒体生效的样式表写入门**：URL 网络协议头或 `demuxer-via-network` 判定为流时，句中（`sub-text` / `secondary-sub-text` 非空且播放已开始）写入挂起为 `pending`，由 0.25s 轮询在「句间空档」落盘；连续对白无空档时 20 tick（5s）兜底；暂停不计龄（暂停中落盘同样清空画面字幕，真机实证）；挂起值作为「当前应生效列表」供后写者合并（`style_list_current()`），防止互相冲掉；加载链（`playback-time < 0`）与 `end-file` 清场仍立即写。本地文件一律立即写，行为与 v1.0.21 完全一致。单测新增 `stylegate-*` 9 条（句中挂起 / 空档落盘 / 次轨句中 / 20 tick 兜底 / 暂停不计龄 / 加载链直写 / end-file 强制 / **本地立即写**），并用 `SUBSTYLE_GATE_DEBUG=1` 环境变量输出门禁判定时序；真实流验证：首句双语中字带全程在场（差分直方图 CN 950–990 / JP 1000–1070 双带），破坏性写入移至句间空档（pt 6.92 `FLUSH(gap)`）。另修复 E2E 多 Cluster 夹具的簇内块序：字幕块必须先于同簇视频帧写入（沿用单簇分支的既有约定），否则 `--pause=yes` 与起播 ~2s 内 demuxer 读不到字幕块，`sub-text` 恒空导致探针断言全面失真。

### 新增

- **双语行距预设可选择并持久生效**：菜单新增「双语行距预设：原版紧贴 / 旧版宽松」，选择后写入 `uosc-subtitle-style-preset.json` 的 `single_spacing`（默认 `native`），此后自动套用统一按所选预设排版；`legacy` 恢复之前的显式叠层 `MarginV` + 缩小日文字号（分层事件下 `CN.MarginV=62 / JP.Fontsize=44`），`native` 恢复原版紧贴。新增 `single-spacing native|legacy` 消息（立即重应用并保存）、API 快照 `preset.single_spacing` 与白名单入口；单测新增 4 条（立即生效 / 落盘 / 切回清理 / 重启重载），真机 `layered` 轮新增 2 条断言验证选择旧版预设后写入叠层并持久化。

### 验证

- 单测 **574 条全绿**；conf 52 项 PASS；完整独立仓库 E2E 15 组 5a–5o **375 条 PASS / 0 FAIL**（生产整合包预计 382 条）；真实流（torrserver）首句双语验证通过。

## [1.0.20] - 2026-12-31

### 修复

- **首次自动套预设上下间距仍比恢复原版后大**：真机实际片源（简日双语内封 ASS）把 CN 事件写在 Layer 1、JP 写在 Layer 0，libass 对跨层事件不做碰撞重排，原版靠 Style 自带 `MarginV`（CN50/JP10）紧贴显示；旧逻辑只看 `sub-text` 行顺序，而该片源 `sub-text` 首行是中文，未命中 natural-order 分支，仍然写 `Dial-CN.MarginV=62` / `Dial-JP.Fontsize=44` 把两行拉开。现在解析 `sub-text/ass-full` 的 `Dialogue:` 层号，CN 与 JP/EN 所在层不相交时置 `runtime.single_layered_native=true`，只保留 `>3` 的描边封顶，不写任何 `MarginV` / `Dial-JP.Fontsize`，恢复原版紧贴间距；新增单测 `t64-layered-native-keeps-original-geometry` 与 E2E layered 轮（无 MarginV / 无 JP Fontsize / 白字分带 CN 在上紧贴）。
- 测试隔离：`preset-g` 灰紫描边像素统计只取字幕行（y310–345），排除 y272–309 的 uosc 控件图标固定灰紫像素，不放宽阈值。

### 验证

- 单测 **525 条全绿**；conf 52 项 PASS；完整独立仓库 E2E 15 组 5a–5o **372 条 PASS / 0 FAIL**（生产整合包预计 379 条）。

## [1.0.19] - 2026-12-31

### 修复

- **选 `Noto Sans CJK SC` 后对白字体不变，套用预设样式才变**：字体变化判定改为比较样式表 `FontName=` 覆盖签名（不再只比 `sub-font` 属性，生产 `mpv.conf` 默认已是 Noto Sans CJK SC）；两跳重建读 choice 统一改用 `mp.get_property()`，避免 `get_property_native()` 对 `yes` 返回布尔 `true` 导致卡在 `yes` 回不到 `scale`。
- **首次自动套预设上下行距比恢复原样后套预设大**：新增 `runtime.single_natural_order`，当前对白首行是日文/英文、末行是中文时保留字幕组原生 `MarginV` 碰撞紧贴排版（只保留 JP 字号缩小与描边封顶），中文事件在前才写显式叠层；并修复 `reapply_ass_track` 首次收到 ASS 头时漏应用。
- **默认预设黑色描边偏细**：出厂预设 `preset_outline` 2（粗）→ 3（特粗），单轨双语主对白 `outline_cap` 同步 1 → 3：原描边 >3 封顶到 3，原描边 <3 保持原样不反向加粗；行盒自适应公式自动跟随实际描边。
- **点击「恢复默认」当前视频仍被强制转黑白**：`reset()` 作废旧检测链并标记 `runtime.reset_original=true`，当前文件保持原样，不再在 `inspect_delay` 后被自动重检套回黑白预设；换文件或手动「重新检测字幕样式」恢复自动检测。
- **单轨双语上下间距过大**：按 libass 行盒碰撞阈值 `字号 + 2×实际描边` 自适应计算行距，日文有效字号再 ×0.85（52 → 44）；日文事件在前的片源改用原生碰撞紧贴排版；默认预设描边加粗后行距同步重算。

### 验证

- 单测 **524 条全绿**（新增自然顺序/中文在前、同名字体重建、恢复默认等断言）；conf 52 项 PASS；完整独立仓库 E2E 15 组 5a–5o **366 条 PASS / 0 FAIL**（生产整合包预计 373 条），5o 新增 font 轮同名字体两跳重建断言与 natural 轮紧贴排版断言。

## [1.0.18] - 2026-12-15

### 新增

- **单轨内封双语可以按语言 Style 分离上下位置**：用户截图中的《Fool Night 02》只有一条「简日双语」ASS 轨，`Dial-CN=78/MarginV50` 与 `Dial-JP=52/MarginV10` 仍因自动碰撞排版与实际边距叠在一起。旧版把所有单轨双语一概「保持原样」，无法只移动其中一种语言。现解析 `[V4+ Styles]` 的 Alignment / MarginV，只选择底部居中的 CN/EN/JP 主对白 Style：中文在上，日文或英文在下；同时有英、日两种下层语言时按日文最下、英文居中、中文最上排列。`Dial-CN-Top`、OP / ED / IN / Staff / Note / Sign / FX / Ruby 等非主对白 Style 不动。
- **日文相对字号上限与中文字体作用域**：`dual_layout_scale=0.8` 在单轨场景表示「日文字号最多为中文的 80%」；片源原本更小（如 52 vs 78）时保留原字号，不再无谓缩小。手动选择的中文字体只写 `中文Style.FontName`，不再用全局 `FontName` 覆盖日文 / 英文字体；颜色与描边仍沿用统一覆盖。无法可靠识别语言、只有中性 Style、总高度超过 `PlayResY` 或用户手动调过位置 / 缩放时不强制重排。

### 变更

- **移除向后兼容承诺与兼容层（无兼容政策）**：API 文档删除「原样保留旧入口 / 字段只增不删 / 旧调用方无需改动」条款，改为「无兼容承诺，破坏性变更随脚本版本直接发生」；脚本删除状态文件旧格式迁移（扁平 `{pos,scale,sec_pos,…}` 与无 `version` 字段的格式现一律忽略重置，只认 `version=2`）与「旧版 mpv 无 user-data 写入」的 pcall 兜底（min mpv 0.41 本就支持）。对应单测 T12 由「迁移」改为「旧格式忽略」（T11b）。菜单 / 快捷键使用的 `script-message` 入口是功能本体，保留。

### 修复

- **选 `Noto Sans CJK SC` 后对白字体不变，套用预设样式才变**：`font_changed` 只比较 `sub-font` 属性，生产配置默认已是 Noto Sans CJK SC，选同名时属性不变而 `Dial-CN.FontName=` 覆盖新增，未触发两跳重建；现将 `FontName=` 覆盖签名变化并入判定，并改用 `mp.get_property()` 读 choice（`get_property_native()` 对 `yes` 返回 true 导致两跳重建卡在 yes 回不到 scale）。新增单测 T68 两条 + 真机 5o font 轮断言。
- **首次自动套预设上下行距比恢复原样后套预设大**：单轨双语 `single_style` 无条件写 `MarginV` 把行距拉开，而 reset 后 `released=true` 保留字幕组原生碰撞紧贴排版。新增 `runtime.single_natural_order`：当前对白首行是日文/英文、末行是中文时不再写 `MarginV`（保留 JP 字号缩小与描边封顶），中文在前才写显式叠层；并修复 `reapply_ass_track` 首次 extradata 漏应用。新增单测 2 条 + 真机 5o natural 轮断言。
- **默认预设黑色描边偏细**：按用户要求将出厂预设描边粗细 `preset_outline` 从 2（粗）加粗到 3（特粗），单轨双语主对白 `outline_cap` 同步从 1 调为 3：原描边 >3 的样式按 3 封顶，原描边 <3 的保持原样不反向加粗；行盒自适应公式自动使用实际描边（1080p Noto 78/44 描边 3、`Dial-CN.MarginV=62`，两行可见间距 29px）。单测 T64/T65、真机 5o（夹具原描边 5→封顶 3，`Dial-CN.MarginV=71`、`Outline=3`、gap=5px）同步更新。
- **点击「恢复默认」当前视频仍被强制转黑白字幕**：用户截图显示恢复默认后左上角仍报「已套用预设样式（黑白：主色 #FFFFFF / 描边 #000000）」。根因是 `reset()` 清空样式后仍按旧逻辑 `mp.add_timeout(inspect_delay=1.2)` 再跑一次 `run_inspect()`，对白还没变回原样 1.2s 就又被像素采样识别成非标准黑白并套回预设。现 `reset()` 不再自动重检：`inspect_gen+1` 作废旧检测链、`inspect_done=true`、设置 per-file 标记 `runtime.reset_original=true` 让本文件保持原样；`file-loaded` 换新文件或手动「重新检测字幕样式」时解除标记恢复正常自动预设。真机 preset-a 新增 reset 轮：点恢复默认后等超过 `inspect_delay`，`sub-ass-style-overrides` 里 `PrimaryColour`/`OutlineColour` 仍为空、字幕带回到原黄色（yellow=1840、white=0）；单测 T45e 4 条覆盖立即清色 / 当前文件保持原样 / 换文件恢复；完整 E2E 354 → **366 条 PASS**。
- **单轨双语中文与日文/英文上下间距过大**：用户截图《Fool Night 11》1080p 实测两行可见空白 37px（中文墨迹 941..990、日文 1029..1062），来源是布局把行距固定按 `1.3×下排字号` 堆叠。先改为自适应行距 `1.10×有效字号 + max(2, 4%×有效字号)` 后 38 → 30px；用户仍觉偏宽，真机进一步验证 libass 行盒碰撞阈值实际 = `字号 + 2×描边`（52/描边3 → 58，52/描边1 → 54，低于阈值会把日文整行顶到中文上面错序；Layer 差异可绕过碰撞但 mpv 样式覆盖不支持改事件 Layer）。按用户取舍二次收紧：**主对白描边压到 ≤1**（`outline_cap=1`，原本 0/1 不加粗），**日文有效字号再 ×0.85 四舍五入**（52 → 44），行距改为 `字号 + 2×实际描边 + max(2, floor(4%×字号))`，随字号 / 描边 / 限缩自动伸缩。1080p 同句间距 30 → **25px**（中文 959..1008、日文 1036..1063）；英文居中 / 三行堆叠同一公式。真机 5o 探针改为只取画面下半部对白带（排除竖排 Vert-CN 职员表）、真正校验中文带在日文带上方，新增描边收紧断言（`Dial-CN.Outline=1` / `Dial-JP.Outline=1` / `Vert-CN.Outline=nil`）与行距断言（360 帧下 `Dial-CN.MarginV=67`、`Dial-JP.Fontsize=53`、gap=5px）；单测 T64/T65 同步新增日文缩小、描边收紧与自适应行距断言。
- **白字 + 深灰紫描边字幕被误判为「标准白字黑边」而没转黑白**：用户截图《Fool Night 09》对白样式表为 `PrimaryColour=&H00FFFFFF` + `OutlineColour=&H0043424A`（白字 + `#4A4243` 深灰紫描边），取消 force 渲染后原样式直接显示，脚本却报「标准白字黑边」保持原样。根因有两处：① 像素采样把 `lum < 60` 当描边、`lum ≥ 100` 当主色，`#4A4243` 亮度 69 落在 60~100 缝档里完全采不到描边；② `is_standard_black_white()` 只查主色近白、不查描边是否近黑。现描边阈值改 `lum < 100` 与主色无缝衔接，标准黑白判据补上「描边近纯黑（平均通道 ≤48）」，白字 + 非近黑描边（内外挂均可）一律算非标准黑白并转黑白；accent 派生的虚假描边（fringe 守卫）不参与该判定。同时自动套用预设不再写描边粗细（`t.outline` 会触发 force 压平多 Style 字号层级），只通过样式表 `PrimaryColour` / `OutlineColour` 改配色——真机实测 scale 模式下改写该列表颜色即时生效（白字不变、描边 `#4A4243 → #000000`），手动「套用预设样式」仍完整写入 `preset.outline`。⚠ 补充真机夹具事实：图片型单帧 MJPEG + 内封 ASS 的 `sub-text` 恒为 `nil`，无法驱动像素采样检测；`tools/sub-style-mkv-fixture.py` 新增 `video_frames` / `fps` 生成多帧真实视频流（字幕块排在视频块之前，避免延迟解码），并支持 `primary_ass` / `outline_ass` 改 Default 样式配色，E2E 新增 preset-g 覆盖内封路径。
- **选字体后双语两行字号被压成一样大（force 渲染压平）**：字体 / 颜色通道的历史设计是「普通对白走 force + sub-font」，用户选过字体（`font=…`）或颜色 / 描边后 `sub-ass-override` 切到 force——force 用 `sub-font-size` 统一渲染所有非 `\pos` 对白，样式表的 `Dial-CN=78` / `Dial-JP=52` 字号层级全部作废，中英 / 中日两行必然同字号，彩色样式也被统一配色（用户实机报障实证）。现 **force 触发条件收紧到显式字号 / 描边**（`needs_force` 只认 `size` / `outline`），**全部文件**（双语与非双语）选字体 / 颜色都不再切 force：字体走样式表 `FontName`（中文定向 + `@` 保向）、颜色走样式表 `PrimaryColour` / `OutlineColour`——彩色字幕替换为黑白的同时字号层级保留，本来就是黑白的字幕不动（用户确认的政策）。双语文件额外由 `bilingual_preserve` 短路兜底。**边界（用户确认）**：内联 `\1c` 逐词彩色（强调词 / 歌词）保留原色——歌词不是对白对话字幕，样式表覆盖不了内联标签。字体不再切 force 后：strip 基线（shadow_track 默认样式随 `configure_ass` 重烘）与 force 基线（选择性覆盖含 FONT_NAME 位）保持既有 show-text 微扰零重建落地；scale/yes 基线渲染真实 ASS 轨、选择性覆盖不含 FONT_NAME 位且样式表 `FontName` 仅在解码器 init 时写入，故开启「顶部/定位字幕一并改样式」时字体改动由「中间值 → 回基线」两跳 override 变化补一次轻量重建落地（`schedule_font_rebuild`：全程不经过 force、另一轨不动、定时器持引用防 mpv GC 停摆）。探针 / E2E 同步修正：分轨字体测试字体改为系统自带的 Times New Roman，E2E 从整合包复制 `fonts/` 到仓库测试环境——原 `Noto Serif CJK SC` 只随整合包分发，独立环境解析不到作者字体时 libass 会把主带回落到渲染器默认字体（= 当前 sub-font），任何一次样式表重建都会让主带像素跟着走，`font-per-track-main-unchanged` 判据失效（真机实测 2704 → 2450）。
- **选字体后竖排字幕变横排**：ASS 竖排靠字体名 `@` 前缀（Aegisub 中 `@` 开头的字体，字形旋转 90°），旧版选字体写全局 `FontName=` 会把 OP/ED 两侧竖排职员表压成横排。现逐 Style 处理：每个 `@` 开头的样式定向写回 `样式.FontName=@新字体` 保向，非竖排的中文主对白 Style 写不带 `@` 的定向覆盖，不再产生全局 `FontName=`；中文主对白本身是 `@` 字体时同样保前缀。
- 语言 Style 识别补上 `Dial-CN` / `Dial-JP` / `Dial-EN` 这类带分隔符的后缀；双轨语言识别新增英语，中文 + 英文双轨同样中文在上、英文置底并保留英文原生缩放。
- 定向 `Style.MarginV` / `Style.Fontsize` / `Style.FontName` 纳入托管列表：每轮先删除上一轮的完整键名再重写，切轨后即使新 ASS 头没有同名 Style 也不残留；`end-file` 清理只删本脚本记录的键，用户 / 其它脚本的同名覆盖保留。

### 验证

- 新增 **T64 / T65 / T66** 共 32 条单测，覆盖真实片源的 78/52 样式、英文、三行顺序、日文限字号与二次收紧（52 → 44、描边 2 → 1）、自适应行距（含更小日文字号 40 → 34 与 MarginV 下限）、字体作用域、竖排 `@` 保向、OP/Top 排除、手动让位、换片清场、关闭开关、中性 Style 与超高布局回退；另新增 **T69**（内封像素采样识别白字 + `#4A4243` 描边、标准白字黑边保持原样、外挂解析同判、自动预设不写描边粗细不切 force、样式表写入 `PrimaryColour`/`OutlineColour`）；另新增 **T45e**（恢复默认当前文件保持原样、立即清除样式表配色覆盖、换文件后自动预设恢复）4 条；单测 516 → **520 条全绿**（含 T67b force 收紧回归与 T68 分轨字体落地契约 6 条：strip 基线零重建、scale 基线两跳重建均不经过 force）。
- 新增 `tools/sub-style-probe-bilingual-layout.lua` 与 E2E **5o**（两轮）：layout 轮无预置状态、重载对照，真实 mpv 帧差分检查覆盖项、两条分离字幕带、中文在上、日文贴底、行距收紧（下半部对白带 gap ≤8px）与日文字号缩小；font 轮预置用户字体，断言竖排保向（`Vert-CN.FontName=@…`）、中文定向字体无 `@`、无全局 `FontName=`。⚠ 真机实证：按 Style 的 `Fontsize` 只在字幕解码器 init 时生效，会话中途改写列表只对 `MarginV` / `FontName` 生效，故布局像素判据必须走重载轮（详见架构文档 §26）。E2E 预设组新增 **preset-g**（内封多帧 MKV，白字 + `#4A4243` 描边）：断言 override 保持 `scale`、样式表写入配色、字幕带灰紫描边消失并出现纯黑描边（`#4A4243` 1830 → 281，纯黑 1822，白字 1567）。完整独立仓库 E2E **366 条 PASS / 0 FAIL**（无 `uosc_staff_credits`，职员表 7 条按约定跳过）。
- 在用户提供的在线《Fool Night 02》390s 附近同一句实测：先写入 `Dial-CN.MarginV=70` / `Dial-JP.MarginV=10`（第一轮自适应行距，旧固定 1.3 方案为 78）；二次收紧后写入 `Dial-CN.MarginV=58` / `Dial-JP.MarginV=10` / `Dial-JP.Fontsize=44` / `Dial-CN.Outline=1` / `Dial-JP.Outline=1`（两行间距 38 → 30 → 25px）；用户随后要求默认预设描边加粗，改为 `preset_outline=3` / `outline_cap=3`，1080p 同句 `Dial-CN.MarginV=62`、描边 3、两行间距 29px，真机 5o 夹具 `Dial-CN.MarginV=71` / `Dial-CN.Outline=3` / `Dial-JP.Outline=3` / gap=5px 全部 PASS。

### 边界

- 本版按 **Style 名**区分语言，不解析每条 Dialogue 的语言，也不改写事件文本。两种语言共用同一个 Style、事件内联 `\pos` 固定坐标、或无法从 Style 名识别语言时，不保证能够拆分；不做 `strip`、不重建字幕解码器。
- 对外 API 仍为 `1.0.0`，不新增字段、动作或 conf 键。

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
