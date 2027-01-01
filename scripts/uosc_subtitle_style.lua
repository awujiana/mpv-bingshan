---- uosc_subtitle_style.lua —— 内封字幕样式快速切换（uosc 菜单）
-- @version: 1.0.29
-- ⚠ 上面这行版本标记由 script-modules/updater.lua 读取，用来判定本地版本：
--   本地 >= 远端时不更新、绝不降级。改动功能时请同步递增版本号，否则
--   自更新会认为本地仍是旧版（或误判成同版本反复「已更新」）。
-- 用途：把「底部字幕」在 原位 / 上移 / 中下 / 中部 / 中上 / 顶部 之间一键切换，
--   并可整体缩放、改字体、字号、粗体。UI 直接用 uosc 的菜单
--   （script-message-to uosc open-menu）。
--
-- 机制依据（mpv v0.41 源码 + 本机实测，详见 README）：
--   * 主/次字幕（sid / secondary-sid）**位置与缩放完全独立**：
--     sub-pos/sub-scale 与 secondary-sub-pos/secondary-sub-scale。
--   * 字体/字号/粗体的 mpv 属性是**单份值**（sub_create 给主/次解码器同一份
--     mp_subtitle_opts）：sub-font / sub-font-size / sub-bold /
--     sub-ass-style-overrides 都只有一份。因此采用「编辑目标」制——
--     菜单顶部切换 主字幕/次字幕，样式区只作用于目标轨，另一轨恢复原样
--     （其预设仍被记忆，切回即恢复）。两轨样式值相同时可一起生效。
--     分轨能力矩阵（ASS，本机实测）：
--       位置/缩放  两轨完全独立（sub-pos/scale 与 secondary-sub-*），且**自动避让**
--       字体/字号/描边  仅目标轨（force 的选择性覆盖；副带效果是对白幕按 --sub-* 配色）
--       粗体       共享（style-overrides 列表是解码器级共享，mpv 无分轨粗体通道）
--   * 位置避让：两轨 sub-pos 至少相差一档（pos_min_gap，默认 25）。目标轨设新位置时，
--     另一轨自动让位到最近的不重叠位置（避让范围 0-100）；加载/复位时同样保证。
--   * 描边走 force 的 BORDER/COLORS 位：sub-outline-size 与 sub-outline-color
--     （颜色格式 #RRGGBB，可带 AA 透明度前缀）。
--   * 位置写 sub-pos：sub-ass-override != no 时 mpv 经
--     ass_set_line_position(100-sub-pos) 作用于 libass，ASS 对白幕同样可移动
--     （实测 0→顶部 5.7%、50→中部 41%、100→底部 87.7%）；且运行时即时生效
--     （mpv 的 r/t 键位同路径）。带 \pos 的 signs/特效幕不受影响。
--   * 字体（ASS）→ sub-ass-override=force + sub-font：force 的选择性覆盖
--     FONT_NAME 位只作用于该轨（另一轨保持 scale 基线 ⇒ 保留字幕自带字体），
--     实现真正的分轨字体。代价：该轨对白幕同时按 --sub-* 配色渲染
--     （带 \pos 的 signs 因 explicit 豁免，不受影响）。
--     （注：不能用 style-overrides 列表的 FontName= —— 列表是解码器级共享，
--     会同时改掉所有字幕轨，无法分轨。）
--   * 字号（ASS）→ sub-ass-override=force + sub-font-size：mpv 按
--     「720p 等效」换算到脚本 PlayResY（实测 24→12 脚本单位→墨高约 8px）。
--   * **绝不轻易重建解码器**（用户报障：编辑时字幕定住不跳句）：
--     override 切换 / sub-reload 都会让字幕解码器重建，重建后新解码器拿不到
--     已消费的包 → 当前句丢失/滞留。外挂字幕因 fully_read 会被 sub_preload
--     全量重载而侥幸无恙，**内封字幕则必然中招**。
--     因此：① 进入/退出 force 才重建一次（不可避免）；
--           ② 已是 force 时改字体/字号/描边 → 只写属性 + 一次 OSD 微扰
--              （show-text），让 configure_ass 重跑读到新值（实测 0.2s 生效）；
--           ③ 位置/缩放本来即时生效，不碰 override。
--     粗体只能走 style-overrides 列表（解码器级共享），列表变化会触发一次
--     重建——这是 mpv 唯一通道，菜单已注明。
--   * 粗体（ASS）→ 只能走列表 Bold=（force 的 flags 不含 ATTRIBUTES 位）。
--   * **force 对带 \pos 的 signs 完全无效**（2026-11-05 真机像素实测）：libass 的选择性
--     覆盖只作用于 !explicit 事件。Netflix 内封 ASS 每行都带 \pos，实测 force 前后
--     差分像素一字不差（主色 #8B8B8B 7943 个像素完全不变），所以改字体/主色会「没反应」。
--     正解是同时写 sub-ass-style-overrides 的 PrimaryColour/OutlineColour/FontName：
--     它改写 track->styles 表，所有引用该 style 的事件（含 \pos）都拿到新值。
--     代价：列表是解码器级共享（主/次轨同变），且列表变化会触发一次重建。
--   * 灰色字幕（如 #8B8B8B）饱和度为 0，旧的「仅彩色字幕」判定会把它当标准黑白字幕
--     跳过；现新增灰阶识别，灰色对白/注释同样套用黑白预设。
--   * 图形字幕（PGS/VOBSUB，image=true）不走 libass，位置/缩放/样式均不可调。
--   * 上下黑边贴合（v1.0.7）：视频文件内嵌的上下黑条（如 3840×2160 里上下各
--     120px）mpv 完全感知不到——osd-dimensions.mt/mb 是 0，sub-use-margins 帮不上忙。
--     本脚本用 screenshot-raw('video') 逐行亮度扫描出黑条厚度，再按
--     sub-font-size × 帧高/720 估算字幕盒高度，把 sub-scale 限到黑条放得下，
--     并用共享的 sub-margin-y 把字幕居中在黑条内：主轨 100（下黑边）、次轨 0（上黑边）。
--     ⚠ 带 \pos 的 explicit ASS 事件对 sub-pos/sub-scale 豁免（mpv 硬边界），
--       这类 signs 保持原位；窗口 letterbox 黑边由 mpv 原生 sub-use-margins 负责。
--   * ⚠ 不要用 sub-reload 推动重建：本机实测它会让播放直接结束
--     （"Exiting... (End of file)"），历届 E2E 的异常均源于此。
--   * ⚠ uosc 菜单 value 是**命令字符串**，uosc 用 mp.command() 执行；mpv 把 `#` 当
--     注释起始符 ⇒ `color #FFFFFF` 的参数会被整段吞掉，退化成「恢复字幕原样」。
--     凡含 #RRGGBB 的 value 必须用双引号包住参数。
--   * 内封定位 ASS 的缩放/字号（v1.0.9）：带 \pos 的 explicit 事件对
--     sub-pos / sub-scale / sub-font-size 全部豁免；唯一有效通道是
--     sub-ass-style-overrides 的 Fontsize（改写 ASS 样式表）。脚本从
--     sub-ass-extradata 读出原始 Style 行的 Fontsize 与 PlayResY，按
--     「字号倍率 × 有效缩放」折成新的 Fontsize 写回，并把两轨 sub-scale 归 1
--     以免 scale 模式下普通对白被双叠加。无任何偏差（字号=原样、缩放=×1、
--     未贴合黑边）时**不写** Fontsize，保留 ASS 各 style 的原始大小层级。
--     黑边贴合的限缩倍率同样并入 Fontsize，故内封 \pos 字幕也会缩进黑边；
--     估算盒高改用 原始 Fontsize × 1.2 × 帧高/PlayResY，比 720p 等效估算更准。
--     代价：Fontsize 是解码器级共享列表 ⇒ 缩放/字号在此模式下主/次轨同变；
--     且样式表只有一个 Fontsize，多 style 的字幕会被统一到同一字号。
--   * 内封定位 ASS 的**垂直位置**（v1.0.11）：真机逐通道实测（640×360 夹具，
--     \pos(320,60) explicit 事件 + 普通底部对白）：
--       sub-pos 50/150     → \pos 字幕 y41..58 纹丝不动（只动普通对白）
--       sub-margin-y 100   → 两者都不动（ASS 下 sub-margin-y 是死通道）
--       sub-scale 1.5      → \pos 字幕不动
--       PlayResY=200       → \pos 字幕 y41..58 → y87..107（下移 46px）
--       +Fontsize=11       → 字号/字宽补回原样（x266..372 不变）
--     即 ASS Script Info 的 PlayResY 也可被 sub-ass-style-overrides 覆盖。
--     y_render = y_ass × 帧高 / PlayResY，缩小 PlayResY ⇒ 所有 \pos 的 Y
--     按同一比例放大（底部对白位移大、顶部 signs 位移小，正好符合需求）；
--     字体同时按同比例放大，必须把 Fontsize 除以该比例补回来。
--     force 模式下同样生效，且 PrimaryColour 等颜色覆盖不受影响（真机验证）。
--     本版本据此把「上移/下移」与「上下黑边贴合」折成 ratio 写进 PlayResY：
--       ① nudge ±1%  ⇒ ratio = 1 ± 0.01/anchor0，\pos 字幕同步微移；
--       ② 黑边贴合    ⇒ 由黑条厚度与缩后盒高反解 ratio，把对白锚点
--                        送进下黑边（sub-margin-y 对 ASS 无效，不能再用）。
--     ⚠ ratio 是解码器级共享项，主/次轨同变；PlayResY 缩放是「以画面顶部为
--       原点的比例位移」，因此次轨 \pos 字幕无法同时进上黑边（此前的
--       sub-margin-y 方案对 ASS 本来也没生效，不构成回退）。
--     ⚠ 不要用 sub-ass-override=strip 来「修」位置：实测 strip 会删掉 \pos
--       让顶部注释/招牌翻译与对白完全重叠，且 sub-ass-style-overrides 整个
--       失效（Fontsize=30 无任何效果），黑白预设与字号通道都会崩。
--   * 画面边界守护（v1.0.15）：\pos 的 Y 是 ASS 事件对齐点（默认 \an2，
--     即盒底中心），PlayResY 除以 ratio ⇒ 盒底约按 ratio 线性放大。
--     640×360 真机夹具（\pos(320,338)、上下 24px 黑条 / 无黑条两种）：
--       pos=100 → ratio 1.000 → BOT y319..336 / y342..354（完整）
--       pos=110 → ratio 1.106 → BOT y355..359（只剩 5 行，下半截被裁）
--       pos=120 → ratio 1.213 → BOT 无像素（整条对白消失在视频外）
--     用户截图「对话字幕有一部分在视频外了」即此。旧 ass_y_ratio() 的手动
--     分支 clamp 到 2.0，等于放任把字幕推出画面。现在统一钳到
--     ass_pos_shift_max（默认 1.06 ≈ 1/0.94 减去描边余量），黑边贴合的
--     反解也走同一上限；到达上限后继续点「下移」会明确提示，不静默吞掉。
--   * 中日双语保持层级（v1.0.16）：共享 Fontsize / PlayResY 会把「中文大、
--     日文小」的多 Style 原样压成同一字号，并把双轨一起位移到贴在一起。
--     识别为中日双语后关闭这两个共享通道：双轨交给 mpv 原生
--     secondary-sub-scale 缩小日语、sub-pos 拉开距离；单轨只用对白里的
--     假名+汉字或 Style 名判定语言，完全保留 ASS 原字号/原始行距。
--
-- 入口（script-message）：
--   open-menu       打开 uosc 菜单（未检测到 uosc 时降级为循环切换）
--   cycle           循环切换目标轨的位置预设
--   target <main|sec>  切换编辑目标轨道
--   pos <0-150>     设置目标轨 sub-pos
--   scale <倍率>    设置目标轨 sub-scale
--   nudge <±%>      以当前值为基准微调目标轨 sub-pos
--   font <字体名|reset>     字体覆盖（名字含空格，参数会自动拼回）
--   size <像素值|reset>     字号覆盖（720p 等效像素；ASS 下会启用 force）
--   size-step <±像素>       字号 ±1px 连续微调（黑边贴合时自动存进全局预设）
--   bold <on|off|reset>    粗体覆盖
--   outline <粗细|reset>        描边粗细（sub-outline-size）
--   outline-color <#RRGGBB|reset>  描边颜色（sub-outline-color）
--   style-preset <big-bold|original|sync-other>  快捷预设
--   open-fonts / rescan-fonts  本机字体选择器 / 重新扫描
--   color <#RRGGBB|reset>       主颜色（sub-color）
--   preset-apply / preset-save / preset-reset / preset-toggle-colored /
--   preset-toggle-dual / preset-toggle-enabled / inspect   预设样式与样式检测
--   reset           恢复默认并清除记忆
--   fix-override    把目标轨 sub-ass-override 设为 scale（位置/样式的前置条件）
--   letterbox-toggle / letterbox-refresh  上下黑边贴合开关 / 立即重新检测
--   ass-fontsize-toggle     内封定位 ASS 的缩放/字号通道开关
--   ass-pos-shift-toggle    内封定位 ASS 的垂直位移通道开关（v1.0.11）
--   report-toggle           左上角检测报告开关（v1.0.11；conf show_report 定初值）

local msg = require('mp.msg')
local utils = require('mp.utils')
local options = require('mp.options')

local o = {
    persist = true,      -- 跨文件/重启记忆当前预设（状态文件 ~~/uosc-subtitle-style-state.json）
    pos_default = 100,   -- 主字幕默认位置（mpv 原生默认 sub-pos=100）
    sec_pos_default = 0, -- 次字幕默认位置（mpv 原生默认 secondary-sub-pos=0，即顶部）
    scale_default = 1,   -- 默认缩放倍率
    nudge = 1,           -- 菜单微调的步长（% 屏幕高度）；v1.0.11 由 5 改为 1
    pos_min_gap = 25,    -- 两轨位置避让的最小间距（% 屏幕高度；实测一档 ≈ 84px）
    fallback_cycle = true, -- 无 uosc 时 open-menu 降级为循环切换
    fonts = 'Noto Sans CJK SC,Noto Serif CJK SC,Noto Sans CJK KR,Noto Serif CJK KR', -- 字体候选（逗号分隔）
    sizes = '小=32,标准=38,大=46,特大=56', -- 字号候选：标签=数值（720p 等效像素），或裸数值
    colors = '白=#FFFFFF,黑=#000000,深灰=#404040,灰=#808080,浅灰=#C0C0C0,黄=#FFFF00,淡黄=#FFFFC8,青=#00FFFF,淡蓝=#C8E6FF,粉=#FFC8DC,绿=#90EE90,橙=#FFA500', -- 主颜色候选（sub-color）
    colored_threshold = 40,   -- 判定「彩色字幕」的最小饱和度（max-min(RGB)）
    colored_outline_min = 0.005, -- 内封像素采样：白字+彩描边时，高饱和描边像素占比下限。
                              -- 彩描边是细线、占比常不足 2%（实测 06.mkv 粉描边 #ED74CF 仅 ~0.87%），
                              -- 故对「非主色的高饱和元素」单独用这个更低阈值（0.5%）。
    inspect_delay = 1.2,      -- 载入后等待多久做样式检测（秒）
    report_ms = 6000,         -- 左上角检测报告的显示时长（毫秒）
    -- v1.0.11：左上角 OSD 消息总开关。no = 完全不输出检测报告 / 预设保存提示，
    -- 但样式检测与自动黑白预设**照常执行**（只是不显示），也不改 osd-align-*。
    show_report = true,
    -- v1.0.14：保持原样（未套用预设）时，是否仍弹左上角 OSD。
    --   常用片源多为标准白字黑边，每次切轨都刷「非彩色字幕，保持原样」很干扰观看，
    --   故默认 no（静音）；设为 yes 才恢复显示。与 show_report 是「与」关系：
    --   show_report=no 仍会在此之上彻底关闭所有左上角输出。
    show_keep_original = false,
    inspect_retries = 15,     -- 检测重试次数：字幕未及时加载/片头无对白时，等第一句对白出现再检
    inspect_retry_delay = 1.0, -- 检测重试间隔（秒）
    preset_enabled = true,    -- 载入时默认套用预设样式
    preset_only_colored = true, -- 仅当字幕本身是彩色时才套用
    preset_skip_dual = true,  -- 双语字幕（同时存在次字幕轨）时默认不套用、不改颜色
    preset_color = '#FFFFFF',
    preset_outline_color = '#000000',
    preset_outline = 3,
    preset_font = '',         -- 空 = 不指定
    preset_size = 0,          -- 0 = 不指定（720p 等效像素）
    preset_bold = 'keep',     -- keep/on/off
    outlines = '无=0,细=0.5,标准=1,粗=2,特粗=3', -- 描边粗细候选（sub-outline-size）
    outline_colors = '黑=#000000,白=#FFFFFF,红=#FF0000,黄=#FFFF00,绿=#00FF00,青=#00FFFF,蓝=#0000FF,灰=#808080', -- 描边颜色候选（#RRGGBB）
    rebuild_delay = 0.12,     -- override 切换的延迟设置（秒；同 tick 设属性+重建会读旧值）
    dual_layout = true,       -- 中日双语(双轨)自动布局：按语言识别，日文轨置底+缩小、中文轨其上
    dual_layout_scale = 0.8,  -- 双语布局中日文轨的缩放倍率（视觉上小于中文轨）
    -- v1.0.6：把主色/描边色/字体同步写进 sub-ass-style-overrides，使带 \pos 的
    -- 顶部字幕 / signs 也能改色改字体（force 的选择性覆盖对 explicit 事件豁免）。
    -- 关掉则退回纯 force 通道：只改普通对白，但保留主/次分轨能力。
    style_override_all = true,
    -- 灰色字幕（#8B8B8B 这类饱和度为 0 的非纯白/纯黑主色）也算「非标准黑白」，
    -- 载入时同样自动套用黑白预设。关掉则只有彩色字幕才套用。
    preset_include_gray = true,
    -- v1.0.7 上下黑边贴合：检测到视频内嵌上下黑条时，主轨进下黑边、次轨进上黑边。
    letterbox_fit = true,
    letterbox_min_bar = 0.03,   -- 黑条至少占帧高 3% 才启用（防误判暗场）
    letterbox_dark_luma = 20,   -- 行平均亮度低于此视为黑条
    letterbox_pad = 0.10,       -- 字幕盒相对黑条高度留 10% 余量
    letterbox_sample_step = 8,  -- 列采样步长（4K 下每 8 列取 1 像素，控制耗时）
    letterbox_delay = 0.6,      -- 首检延迟（秒，相对 inspect_delay 之后，等画面稳定）
    -- v1.0.8「所有的内封字幕都要被检查」：
    --   ① 旧检测只看当前选中的一条轨，且成功一次就 inspect_done=true，
    --      文件里其它内封轨（简/繁/英/注释 signs 轨）永远不会被检查。
    --   ② 套用判据只看「是否彩色 / 是否灰阶」，任何没落进这两个窄区间的内封配色
    --      都会像用户截图那样被判「非彩色字幕，保持原样」（主色 #8B8B8B）。
    inspect_all_internal = true,  -- 统计全部内封轨；切换 sid 时对新轨重新检测；报告逐轨列出
    preset_all_internal = true,   -- 内封轨除「标准白字黑边」外一律套用黑白预设（不再靠颜色筛选）
    -- v1.0.9「定位字幕也能缩放/改字号」：
    --   真机实测（Dead-End...mkv 内封 ASS，sid=3）：sub-pos / sub-scale /
    --   sub-font-size / sub-margin-y 全部改得动属性，画面像素却一字不差——
    --   带 \pos 的 explicit ASS 事件对它们完全豁免；只有写进
    --   sub-ass-style-overrides（ASS 样式表）的 FontName / Fontsize 才生效。
    --   隔离实验（640x360 双行 ASS：\pos 顶部行 + 普通底部行，字高 16px）：
    --     sub-scale=1.5          → 顶部 16 / 底部 25（只作用普通行）
    --     Fontsize=36,scale=1    → 顶部 25 / 底部 25（两行都作用）
    --     Fontsize=36,scale=1.5  → 顶部 25 / 底部 37（scale 模式下普通行双叠加！）
    --     force + Fontsize=48 + scale=1.5 → 顶部 33 / 底部 25（各自恰好 1.5×，不叠加）
    --   即 force 下两条通道天然互不干扰；scale 下必须把 sub-scale 归 1，
    --   把缩放完全折进 Fontsize。原始字号从 sub-ass-extradata 的 Style 行读，
    --   不用硬编码比例（内封轨实测 PlayResY=288、Default Fontsize=21）。
    --   Fontsize 支持小数（24 → 24.5 时底部字高 16 → 17px），故 ±1px 逐次生效。
    ass_fontsize = true,        -- 内封定位 ASS：把缩放/字号折进 ASS Fontsize
    ass_fontsize_ratio = 0.5625, -- 兜底：读不到样式表时 720p px → ASS 单位（32px ↔ 18）
    size_baseline = 32,         -- 兜底基准 px；±1px 实际优先从 mpv 基线字号起步
    size_step = 1,              -- 菜单「字号 −/+」步长（720p 等效像素，可连续点）
    size_min = 12,
    size_max = 96,
    size_step_saves_preset = true, -- 黑边贴合时 ±字号 一并存进全局预设缓存
    -- v1.0.11「内封 \pos 字幕也能下移 / 进黑边」：sub-pos / sub-margin-y 对
    -- explicit ASS 全部豁免，唯一能改 Y 的通道是覆盖 ASS Script Info 的
    -- PlayResY（见文件头真机实测表）。关掉则回到 v1.0.10 行为：保持原位。
    ass_pos_shift = true,
    -- 未施加覆盖时，\pos 对白锚点（盒底）相对帧高的比例。示例 MKV 实测
    -- 2160p 下盒底 y2038 ⇒ 0.943；Netflix/流媒体 ASS 通常在 0.92~0.96。
    -- 只用于把「±1% 屏幕高度」换算成 PlayResY 比例，可用菜单微调自己校准。
    ass_anchor_ratio = 0.94,
    -- v1.0.15 画面边界守护：PlayResY 位移倍率（ratio）的上限。
    -- \pos 对白盒底 ≈ ass_anchor_ratio × 帧高 × ratio，超过 1 就被画面
    -- 下边缘裁掉。0.94 锚点下理论上限 1/0.94 ≈ 1.064，留一点描边余量取
    -- 1.06；真机实测黑边贴合反解得到 1.057，不会被这个上限误伤。
    -- 上限同样管住「手动下移 / pos 预设」与「黑边贴合反解」两条来源。
    ass_pos_shift_max = 1.06,
}
options.read_options(o, 'uosc_subtitle_style')

-- 运行时开关（菜单可即时切换，不落盘；重启回到 conf 出厂值）
local runtime = {
    override_all = o.style_override_all and true or false,
    include_gray = o.preset_include_gray and true or false,
    bar_fit = o.letterbox_fit and true or false,
    ass_fontsize = o.ass_fontsize and true or false,
    ass_pos_shift = o.ass_pos_shift and true or false,
    show_report = o.show_report and true or false,
    show_keep_original = o.show_keep_original and true or false,
    last_report_show = false,  -- 本次 run_inspect 是否真的弹了左上角报告（供 API / 门禁验证）
    report_shown = 0,   -- 实际输出过几次左上角消息；供 API / 真机门禁验证开关
    -- 用户在本文件点了「恢复默认」：当前视频保持字幕原样，不再自动套用黑白预设；
    -- 换文件（file-loaded）或手动「重新检测字幕样式」时解除。
    reset_original = false,
    -- v1.0.18：识别到「日文/英文事件在前、中文事件在后」时，libass 原生碰撞
    -- 已能把中文顶到日文上方并保持字幕组原本的紧贴行距；此时不再写 MarginV
    -- 覆盖（否则会把行距强制拉大），只保留 JP 字号缩小与描边封顶。
    single_natural_order = false,
    -- v1.0.19 真机实证：内封双语常把中文事件放更高 Layer（CN=1 / JP=0），
    -- libass 不把不同 Layer 的事件做碰撞重排，字幕组原生 MarginV（CN50/JP10）
    -- 已得到中文在上、日文在下的紧贴行距；此时若再写 MarginV/缩小 JP 字号
    -- 反而把两行拉宽。检测到不同 Layer 后完全保留原版几何（只保留描边封顶）。
    single_layered_native = false,
    -- v1.0.29：几何尚未判定（首句双行对白 / layered 事件到达之前）。流媒体与
    -- 本地文件一律置 true：首句前无法知道 CN/JP 排版几何，不得写 MarginV /
    -- JP.Fontsize 叠层，否则会先显示错误间距再撤销（v1.0.28 用户截图回归）。
    single_geometry_unknown = true,
}

--------------------------------------------------------------------
-- 对外 API（v1.0.10，契约见 docs/api-uosc-subtitle-style.md）
--   ① 订阅：user-data/uosc_subtitle_style/state（JSON）+ /version
--   ② 请求-响应：script-message-to uosc_subtitle_style api <reply_to> <id> <action> ...
--      → script-message-to <reply_to> uosc_subtitle_style-api-response <id> <json>
-- 只暴露只读快照 + 白名单动作转发，不改变任何既有菜单/消息行为。
--------------------------------------------------------------------
local API_VERSION = '1.0.0'
local API_PREFIX = 'uosc_subtitle_style'
local publish_api_state  -- 前向声明：apply_all()/flash() 在定义之前就会调用

-- #RRGGBB → ASS 颜色 &H00BBGGRR（sub-ass-style-overrides 里用的格式，BGR 倒序）
local function hex_to_ass_color(hex)
    local rr, gg, bb = tostring(hex or ''):match('^#?(%x%x)(%x%x)(%x%x)$')
    if not rr then return nil end
    return string.format('&H00%s%s%s', bb:upper(), gg:upper(), rr:upper())
end

-- 灰阶判定：饱和度低于彩色阈值，且亮度既不是黑也不是白（#8B8B8B → true）。
-- 像素采样会有抗锯齿/明暗偏差，故用区间而非等值比较。v1.0.8 把区间放宽到
-- [30, 235]：深灰 #2A2A2A / 浅灰 #EAEAEA 这类「看着像黑白但仍偏灰」的内封字幕
-- 也要能被识别，不再因阈值卡在 40/220 而被判「非彩色，保持原样」。
local function is_gray_hex(hex)
    local rr, gg, bb = tostring(hex or ''):match('^#(%x%x)(%x%x)(%x%x)$')
    if not rr then return false end
    local r2, g2, b2 = tonumber(rr, 16), tonumber(gg, 16), tonumber(bb, 16)
    local lum = (r2 + g2 + b2) / 3
    local sat = math.max(r2, g2, b2) - math.min(r2, g2, b2)
    return sat < (o.colored_threshold or 40) and lum >= 30 and lum <= 235
end

-- 菜单项 value 是命令字符串（uosc 用 mp.command 执行）。mpv 命令解析把 # 当注释符，
-- 所以含 #RRGGBB 的参数必须加双引号；字体名含空格不影响（脚本用 varargs 拼回）。
local function menu_cmd(...)
    local parts = {}
    for i = 1, select('#', ...) do
        local v = tostring((select(i, ...)))
        if v:find('#', 1, true) or v:find(';', 1, true) then
            v = '"' .. v:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'
        end
        parts[#parts + 1] = v
    end
    return table.concat(parts, ' ')
end

-- 字体候选表（菜单「字体」区）
local FONT_PRESETS = {}
do
    for name in tostring(o.fonts):gmatch('[^,]+') do
        name = name:gsub('^%s+', ''):gsub('%s+$', '')
        if name ~= '' then FONT_PRESETS[#FONT_PRESETS + 1] = name end
    end
end

-- 字号候选表（菜单「字号」区）。支持两种写法：
--   "标签=数值,标签=数值" 或 "数值,数值"（无标签时按序号自动取名）
local SIZE_PRESETS = {}
do
    local auto_labels = {'小', '较小', '标准', '较大', '大'}
    for item in tostring(o.sizes):gmatch('[^,]+') do
        item = item:gsub('^%s+', ''):gsub('%s+$', '')
        if item ~= '' then
            local label, num = item:match('^([^=]-)%s*=%s*(%d+%.?%d*)$')
            if label and num then
                SIZE_PRESETS[#SIZE_PRESETS + 1] = {label = label, size = tonumber(num)}
            else
                local n = tonumber(item)
                if n then SIZE_PRESETS[#SIZE_PRESETS + 1] = {size = n} end
            end
        end
    end
    for i, p in ipairs(SIZE_PRESETS) do
        if not p.label then p.label = auto_labels[i] or ('第' .. i) end
    end
end

local POS_MIN, POS_MAX = 0, 150
local SCALE_MIN, SCALE_MAX = 0.1, 3
-- 主/次字幕位置避让：两轨 sub-pos 至少相差 o.pos_min_gap（默认 25，实测一档 ≈ 84px，
-- 够放两行字幕）。自动避让的范围限定在 0-100（>100 会把字幕推到屏幕外）。
local PUSH_MAX = 100

-- 描边粗细候选（标签=数值 或裸数值）
local OUTLINE_PRESETS = {}
do
    for item in tostring(o.outlines):gmatch('[^,]+') do
        item = item:gsub('^%s+', ''):gsub('%s+$', '')
        if item ~= '' then
            local label, num = item:match('^([^=]-)%s*=%s*(%d+%.?%d*)$')
            if label and num then
                OUTLINE_PRESETS[#OUTLINE_PRESETS + 1] = {label = label, size = tonumber(num)}
            else
                local n = tonumber(item)
                if n then OUTLINE_PRESETS[#OUTLINE_PRESETS + 1] = {size = n} end
            end
        end
    end
end

-- 主颜色候选（标签=#RRGGBB）
local COLOR_PRESETS = {}
do
    for item in tostring(o.colors):gmatch('[^,]+') do
        item = item:gsub('^%s+', ''):gsub('%s+$', '')
        if item ~= '' then
            local label, color = item:match('^([^=]-)%s*=%s*(.+)$')
            if label and color then
                COLOR_PRESETS[#COLOR_PRESETS + 1] = {label = label, color = color}
            end
        end
    end
end

-- 描边颜色候选（标签=#RRGGBB 或 标签=颜色名）
local OUTLINE_COLOR_PRESETS = {}
do
    for item in tostring(o.outline_colors):gmatch('[^,]+') do
        item = item:gsub('^%s+', ''):gsub('%s+$', '')
        if item ~= '' then
            local label, color = item:match('^([^=]-)%s*=%s*(.+)$')
            if label and color then
                OUTLINE_COLOR_PRESETS[#OUTLINE_COLOR_PRESETS + 1] =
                    {label = label, color = color}
            end
        end
    end
end

local function clamp(v, lo, hi)
    if not v then return lo end
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- 位置预设：sub-pos 值（% 屏幕高度，100=原位）。
-- 取值经本机实测标定（640x360）：5→贴顶 y9-33 / 25→中上 / 50→中部 y136-161 /
-- 75→中下 / 100→原位 y304-328。注意 92 一带字幕会压到 OSC 进度条，不做预设。
local POS_PRESETS = {
    {id = 'pos_default', title = '原位',   hint = 'sub-pos 100', icon = 'vertical_align_center', pos = 100},
    {id = 'pos_up2',     title = '中下部', hint = 'sub-pos 75',  icon = 'swap_vert',             pos = 75},
    {id = 'pos_mid',     title = '中部',   hint = 'sub-pos 50',  icon = 'vertical_align_center', pos = 50},
    {id = 'pos_up3',     title = '中上部', hint = 'sub-pos 25',  icon = 'swap_vert',             pos = 25},
    {id = 'pos_top',     title = '顶部',   hint = 'sub-pos 5',   icon = 'vertical_align_top',    pos = 5},
}

-- 字号（scale）预设：相对倍率
local SCALE_PRESETS = {
    {id = 'scale_080', title = '×0.80', scale = 0.8},
    {id = 'scale_100', title = '×1.00', scale = 1},
    {id = 'scale_125', title = '×1.25', scale = 1.25},
    {id = 'scale_150', title = '×1.50', scale = 1.5},
}

--------------------------------------------------------------------
-- 轨道模型：主/次各自一套预设；font/size/bold 为 nil 表示「字幕原样」
--------------------------------------------------------------------

-- pos_owned：位置是否由**本脚本**设定。false 时脚本只观察不回写，
-- 这样 mpv 配置/默认值（如 secondary-sub-pos=5）不会被脚本覆盖。
local function new_track(pos_default)
    return {pos = clamp(pos_default or o.pos_default, POS_MIN, POS_MAX),
            scale = clamp(o.scale_default, SCALE_MIN, SCALE_MAX),
            font = nil, size = nil, bold = nil,
            color = nil, outline = nil, outline_color = nil,
            pos_owned = false,
            auto = false}  -- auto：当前样式是否由「彩色检测自动套用预设」写入（非用户手动）
end

local state = {
    main = new_track(o.pos_default),
    sec = new_track(o.sec_pos_default),
    target = 'main',   -- 当前编辑/生效的目标轨：'main' | 'sec'
}

-- 进入脚本前的基线值：「恢复原样」要把它们还回去
local baseline = {
    main_override = 'scale',
    sec_override = 'strip',
    font = nil,
    size = 38,
    bold = nil,
    color = nil,
    outline = nil,
    outline_color = nil,
    margin_y = 22,   -- sub-margin-y 是共享且不在 reset-on-next-file 里，改过必须还原
}
do
    baseline.margin_y = mp.get_property_number('sub-margin-y', 22)
    baseline.main_override = tostring(mp.get_property('sub-ass-override') or 'scale')
    baseline.sec_override = tostring(mp.get_property('secondary-sub-ass-override') or 'strip')
    baseline.font = mp.get_property('sub-font')
    local sz = mp.get_property_number('sub-font-size', 0)
    if sz > 0 then baseline.size = sz end
    -- sub-bold 读不到时回落到 mpv 文档默认值 no，否则「恢复原样」清不掉粗体
    baseline.bold = mp.get_property('sub-bold') or 'no'
    baseline.color = mp.get_property('sub-color')
    local osz = mp.get_property_number('sub-outline-size', -1)
    if osz >= 0 then baseline.outline = osz end
    baseline.outline_color = mp.get_property('sub-outline-color')
end

-- 初始位置/缩放取 mpv 的**当前值**，而不是脚本自己的默认值：
-- mpv 对次字幕的默认是 secondary-sub-pos=0（**顶部**），若脚本硬写 100，
-- 启动/首次编辑就会把次字幕从顶部拽到底部（用户报障现象）。
-- 优先级：状态文件 > mpv 当前值 > 配置默认值。
local initial_props = {}
do
    local mp_pos = mp.get_property_number('sub-pos', -1)
    if mp_pos >= 0 then
        state.main.pos = clamp(mp_pos, POS_MIN, POS_MAX)
        initial_props['sub-pos'] = state.main.pos
    end
    local mp_scale = mp.get_property_number('sub-scale', -1)
    if mp_scale > 0 then
        state.main.scale = clamp(mp_scale, SCALE_MIN, SCALE_MAX)
        initial_props['sub-scale'] = state.main.scale
    end
    local sec_pos = mp.get_property_number('secondary-sub-pos', -1)
    if sec_pos >= 0 then
        state.sec.pos = clamp(sec_pos, POS_MIN, POS_MAX)
        initial_props['secondary-sub-pos'] = state.sec.pos
    end
    local sec_scale = mp.get_property_number('secondary-sub-scale', -1)
    if sec_scale > 0 then
        state.sec.scale = clamp(sec_scale, SCALE_MIN, SCALE_MAX)
        initial_props['secondary-sub-scale'] = state.sec.scale
    end
end

local function has_secondary_track()
    local t = mp.get_property_native('current-tracks/sub2')
    if type(t) == 'table' and t.id ~= nil then return true end
    return false
end

local function is_sec()
    return state.target == 'sec' and has_secondary_track()
end

local function cur()
    return is_sec() and state.sec or state.main
end

local function other()
    return is_sec() and state.main or state.sec
end

local function track_name()
    return is_sec() and '次字幕' or '主字幕'
end

local function pos_prop()
    return is_sec() and 'secondary-sub-pos' or 'sub-pos'
end

local function scale_prop()
    return is_sec() and 'secondary-sub-scale' or 'sub-scale'
end

local function override_prop()
    return is_sec() and 'secondary-sub-ass-override' or 'sub-ass-override'
end

local function other_override_prop()
    return is_sec() and 'sub-ass-override' or 'secondary-sub-ass-override'
end

local function baseline_override()
    return is_sec() and baseline.sec_override or baseline.main_override
end

-- 位置避让：把另一轨推到与 target_pos 不重叠的最近位置（0-100 内）。
-- 目标轨位置不被改动——用户刚设的值优先。
-- 注：只在**用户设位置**时避让；加载/复位不强制分离（未拥有的轨保留 mpv 值，
-- mpv 默认本身是主 100 / 次 0，天然不重叠）。
local function push_other_away(target_pos)
    if not has_secondary_track() then return end
    local gap = o.pos_min_gap      -- ⚠ 必须在局部 o 遮蔽选项表之前取出
    local o = other().pos
    if math.abs(o - target_pos) >= gap then return end
    local cands = {}
    if target_pos - gap >= POS_MIN then cands[#cands + 1] = target_pos - gap end
    if target_pos + gap <= PUSH_MAX then cands[#cands + 1] = target_pos + gap end
    if #cands == 0 then return end
    -- 候选相同时取较小值（偏向屏幕上方），保证确定性
    table.sort(cands, function(a, b)
        local da, db = math.abs(a - o), math.abs(b - o)
        if da == db then return a < b end
        return da < db
    end)
    other().pos = cands[1]
    other().pos_owned = true     -- 让位也是脚本改的 ⇒ 取得归属权
    return cands[1]
end

-- 外部改动采纳：用户用 mpv 自己的键位（r/t）、其它脚本或配置文件改位置/缩放时，
-- 脚本必须跟着记；否则下一次「编辑样式」会把用户手设的值覆盖回脚本记忆的旧值。
-- ⚠ save_state 定义在后面的持久化区：这里必须前向声明，否则闭包里的
--   save_state 会解析成全局 nil（Lua 局部量作用域从声明之后才开始）。
local save_state
-- 菜单刷新：定义在后面的 uosc 菜单区，set_* 里要调用，必须前向声明
local refresh_menu
local expected_value = {}     -- prop -> 本脚本最后写入的值
local in_reset_window = false -- end-file 期间 mpv 会按 reset-on-next-file 重置，勿采纳
-- CN+JP 双语自动布局（per-file 覆盖层）：非 nil 时 apply_all 用布局值写两轨位置/缩放，
-- 用户手动设位置/缩放或外部改动即置 nil 关闭。不写状态文件、不跨文件泄漏。
local layout = nil
-- v1.0.16：已识别为中日双语。共享的 ASS Fontsize/PlayResY 会把多 style 的
-- 原始字号层级压平，并吃掉 secondary-sub-scale ⇒ 日语和中文一样大、贴在一起。
-- 双轨交给 mpv 原生 sub-pos/scale；单轨禁止全局 Fontsize/PlayResY 压平，
-- v1.0.18 起只允许 single_style 对已识别的 CN/EN/JP 主对白 Style 定向覆盖。
local bilingual_preserve = false
-- 前向声明：single_language_style_entries 需要读取用户的「双语行距预设」
-- （preset.single_spacing = native / legacy），preset 实例在预设区才初始化。
local preset
-- v1.0.18：单轨双语的按 Style 排版。用户手动改位置/缩放后本文件内让位；
-- 与双轨 layout 分开，避免把布局值误写进 sub-scale。
-- v1.0.18：行距自适应用参数。libass 的行盒碰撞阈值实测 = 下排字号 + 2×描边
-- （Noto Sans CJK 52/描边3 → 58；52/描边1 → 54；六种字体在 1080p 下一致）。
-- 低于该差值会触发 libass 碰撞避让，把日文整行顶到中文上方造成错序。
-- 按用户取舍再收紧：主对白描边压到 ≤1，日文在 dual_layout_scale 限缩后的
-- 有效字号上再 ×0.85（52 → 44），行距 = 字号 + 2×实际描边 + 呼吸间距
-- （≥2 单位或字号的 4%，向下取整），随字号 / 描边 / 分辨率自动伸缩。
local single_style = {released = false, managed_keys = {},
    outline_cap = 3, jp_size_ratio = 0.85,
    line_gap_ratio = 0.04, min_line_gap = 2}
-- 上下黑边贴合（v1.0.7，per-file 覆盖层）：检测到视频内嵌上下黑条时，
-- {top, bottom, scale, margin_y}；不写状态文件、不跨文件泄漏。
-- 优先级高于 CN+JP 布局（黑边贴合要求主轨 100 / 次轨 0，天然分列上下）。
local barfit = nil
local barfit_gen = 0   -- 切文件后作废上个文件遗留的黑边检测定时器
-- v1.0.9：内封 ASS 的样式表在 file-loaded 当刻可能尚未由 demuxer 填好，
-- 首个字幕包到达后才能读到 sub-ass-extradata；置 true 时在 sub-text 观察器里
-- 补一次 apply_all，把缩放/字号折进 Fontsize（只补一次，不反复重建）。
local ass_pending = false
local disable_barfit   -- 前向声明：adopt_external / set_pos / set_scale 要调用
local refresh_barfit   -- 前向声明：file-loaded 与菜单消息要调用
local function barfit_active()
    -- 双语文件交给原生布局/原始 ASS 字号，黑边贴合会把两轨拉成同一缩放。
    return runtime.bar_fit and barfit ~= nil and not bilingual_preserve
end

-- 样式检测状态与前向声明（reset_style / file-loaded / sub-text 观察器都要用）：
-- run_inspect 定义在后面的「预设样式与样式检测」区，此处必须前向声明，
-- 否则前置闭包里的 run_inspect 会解析成全局 nil（Lua 局部量作用域从声明之后才开始）。
local inspect_gen = 0           -- 文件代号：自增；切文件后作废上个文件遗留的检测链/观察回调
local inspect_done = false      -- 本文件是否已完成一次检测（成功即不再因对白变化重检）
local inspect_attempts = 0      -- 本文件已重试次数
local inspect_scheduled = false -- 是否已有待执行的重试计时器（防重复排程）
local inspect_armed = false     -- 首检(inspect_delay)是否已跑过；跑过才允许 sub-text 观察器触发
-- 本文件累计检测尝试次数（硬上限）：seek / 新一段对白都会刷新 inspect_attempts，
-- 若不加总上限，字幕始终不可采样（如 sub-visibility=no）时会无界重试、反复截图。
local inspect_total = 0
local INSPECT_TOTAL_CAP = 100
-- v1.0.17：带 \fad/\fade 的事件（片头职员表、淡入特效字幕）在淡入中采样只会
--   采到与背景混色的半透明像素（09.mkv 实证：职员表 \fad(1000,200) 淡入 1s，
--   首次采样把白字黑边混成 #728392/#0E2232，误判彩色并错套预设）。这类事件
--   本轮不采样，等干净对白再检；连续跳过 INSPECT_FAD_SKIP_MAX 次后照常采样，
--   保住「每句对白都带 \fad 的彩色字幕」仍能被识别转黑白。
local fad_skip_count = 0
local INSPECT_FAD_SKIP_MAX = 3
local sub_text_was_empty = true -- 上一帧 sub-text 是否为空（用于识别「新一段对白开始」）
-- v1.0.8：按轨记录检测结果，使「文件里每一条内封字幕轨」都至少被检查一次。
-- key = track-list 的 sub 轨 id，value = 该轨是否已成功检出（nil = 尚未检查）。
local inspected_internal = {}
local run_inspect

local function write_prop(prop, value)
    expected_value[prop] = value
    mp.set_property_native(prop, value)
end

local function adopt_external(prop, track_key, field)
    return function(_, v)
        if type(v) ~= 'number' or in_reset_window then return end
        local exp = expected_value[prop]
        if exp ~= nil and math.abs(v - exp) < 0.001 then return end
        if math.abs(v - state[track_key][field]) < 0.001 then return end
        state[track_key][field] = v
        layout = nil   -- 用户从外部(r/t 键/其它脚本)改了位置/缩放 ⇒ 关闭本次文件的自动布局
        single_style.released = true
        disable_barfit()  -- 同理让出黑边贴合，并还原共享的 sub-margin-y
        save_state()
    end
end

--------------------------------------------------------------------
-- 字幕轨识别
--------------------------------------------------------------------

local function sub_track(order)
    local name = order == 2 and 'current-tracks/sub2' or 'current-tracks/sub'
    local t = mp.get_property_native(name)
    if type(t) == 'table' then return t end
    return nil
end

-- 返回 kind（none/image/ass/text）；order 缺省取当前目标轨
local function track_info(order)
    local ord = order or (is_sec() and 2 or 1)
    local t = sub_track(ord)
    if not t then return 'none' end
    local codec = tostring(t.codec or ''):lower()
    if t.image then
        return 'image'
    elseif codec == 'ass' or codec == 'ssa' then
        return 'ass'
    end
    return 'text'
end

local KIND_TEXT = {
    none  = '未选择字幕轨',
    image = '图形字幕(PGS/VOBSUB)',
    ass   = 'ASS 字幕',
    text  = '文本字幕',
}

local function track_origin(order)
    local ord = order or (is_sec() and 2 or 1)
    local t = sub_track(ord)
    if not t then return nil end
    return t.external and '外挂' or '内封'
end

local function ass_override_ok(prop)
    return tostring(mp.get_property(prop or override_prop()) or 'scale') ~= 'no'
end

--------------------------------------------------------------------
-- 状态持久化（跨文件/重启记忆；mpv.conf 的 reset-on-next-file 会重置属性，
-- 故每个文件加载后都要重新应用）
--------------------------------------------------------------------

local function state_path()
    local p = mp.command_native({'expand-path', '~~/uosc-subtitle-style-state.json'})
    return type(p) == 'string' and p or nil
end

local function read_track_fields(data, track)
    if type(data.pos) == 'number' then
        track.pos = clamp(data.pos, POS_MIN, POS_MAX)
        track.pos_owned = true    -- 状态文件里的位置 = 用户通过本脚本设过的
    end
    if type(data.scale) == 'number' then track.scale = clamp(data.scale, SCALE_MIN, SCALE_MAX) end
    -- 样式字段缺失一律按「原样」处理
    if type(data.font) == 'string' and data.font ~= '' then track.font = data.font end
    if type(data.size) == 'number' then track.size = data.size end
    if type(data.bold) == 'boolean' then track.bold = data.bold end
    if type(data.color) == 'string' and data.color ~= '' then track.color = data.color end
    if type(data.outline) == 'number' then track.outline = data.outline end
    if type(data.outline_color) == 'string' and data.outline_color ~= '' then
        track.outline_color = data.outline_color
    end
    -- auto：样式是否由彩色检测自动套用（决定切文件时是否清除，见 clear_auto_style）
    if type(data.auto) == 'boolean' then track.auto = data.auto end
end

local function load_state()
    local path = state_path()
    if not path then return end
    local f = io.open(path, 'rb')
    if not f then return end
    local content = f:read('*a')
    f:close()
    if not content or content == '' then return end
    local ok, data = pcall(utils.parse_json, content)
    if not ok or type(data) ~= 'table' then
        msg.warn('state file corrupt, ignored: ' .. path)
        return
    end
    if type(data.main) ~= 'table' or type(data.sec) ~= 'table'
        or data.version ~= 2 then
        -- 无兼容政策（v1.0.18）：只认 version=2 状态文件，旧格式一律忽略重置
        msg.warn('state file format unsupported, ignored: ' .. path)
        return
    end
    if type(data.main) == 'table' then read_track_fields(data.main, state.main) end
    if type(data.sec) == 'table' then read_track_fields(data.sec, state.sec) end
    if data.target == 'sec' then state.target = 'sec' end
    -- 目标轨保护：选了次字幕但当前文件没有次字幕轨时退回主字幕
    if state.target == 'sec' and not has_secondary_track() then
        state.target = 'main'
    end
end

save_state = function()
    if not o.persist then return end
    local path = state_path()
    if not path then return end
    local data = {
        version = 2,
        main = {pos = state.main.pos, scale = state.main.scale},
        sec = {pos = state.sec.pos, scale = state.sec.scale},
        target = state.target,
    }
    for _, key in ipairs({'main', 'sec'}) do
        local t, d = state[key], data[key]
        if t.font ~= nil then d.font = t.font end
        if t.size ~= nil then d.size = t.size end
        if t.bold ~= nil then d.bold = t.bold end
        if t.color ~= nil then d.color = t.color end
        if t.outline ~= nil then d.outline = t.outline end
        if t.outline_color ~= nil then d.outline_color = t.outline_color end
        if t.auto then d.auto = true end
    end
    local f = io.open(path, 'wb')
    if not f then
        msg.warn('cannot write state file: ' .. path)
        return
    end
    f:write(utils.format_json(data))
    f:close()
end

--------------------------------------------------------------------
-- 应用引擎
--------------------------------------------------------------------

-- style-overrides 列表里由本脚本管理的键。
-- ⚠ 运行时 set_property_native 对该列表是**严格替换**（m_config_set_option_node），
-- 用户通过 sub-ass-style-overrides-append 追加的条目（如 Encoding=-1）会被冲掉，
-- 因此必须先读回现有列表、剔除旧的管理键、再整表写回。
-- FontName/Fontsize 是早期版本写入过的键，保留以清理旧状态残留；
-- v1.0.6 起还会写 FontName / PrimaryColour / OutlineColour（全样式覆盖通道），
-- 「恢复原样」时必须把这些键一并剔除，否则 ASS 原色再也回不来。
-- v1.0.11 新增 PlayResY（ASS Script Info 的 Y 坐标系，位移通道专用），
-- 关掉位移或恢复原样时同样必须剔除，否则 \pos 字幕永远停在上次的偏移上。
local MANAGED_OVERRIDE_KEYS = {
    'FontName', 'Fontsize', 'Bold', 'PrimaryColour', 'OutlineColour', 'Outline',
    'PlayResY',
}

local function same_list(a, b)
    if #a ~= #b then return false end
    local seen = {}
    for _, v in ipairs(a) do seen[v] = (seen[v] or 0) + 1 end
    for _, v in ipairs(b) do
        if not seen[v] then return false end
        seen[v] = seen[v] - 1
    end
    for _, n in pairs(seen) do
        if n ~= 0 then return false end
    end
    return true
end

-- 剔除本脚本托管的覆盖项，保留用户 / 其它脚本写进列表的项。
-- apply_style_channel 全量重写列表、end-file 清场都走这里，避免两处重复判据。
local function strip_managed(list)
    local kept = {}
    for _, entry in ipairs(list or {}) do
        if type(entry) == 'string' then
            local key = entry:match('^%s*([^=]+)%s*=')
            local managed = false
            if key then
                for _, k in ipairs(MANAGED_OVERRIDE_KEYS) do
                    if key == k then managed = true; break end
                end
                if single_style.managed_keys[key] then managed = true end
            end
            if not managed then kept[#kept + 1] = entry end
        end
    end
    return kept
end

--------------------------------------------------------------------
-- v1.0.22 样式表写入门（仅流媒体：防句中重建丢句）
--   真机实证（torrserver 流 + CR WEB-DL 内封简日双语单轨）：第一句双语显示中
--   写 sub-ass-style-overrides（双语识别 / extradata 补应用 / 预设套用）会触发
--   字幕解码器重建；流上已消费的字幕包无法像本地文件那样从 demuxer 队列重读，
--   重建后新解码器拿不到该包 —— 首句中字整句丢失（只剩日文），seek 回去重新
--   demux 才恢复；本地文件播放中全程无此现象（包仍可重读，历届 E2E 因此从未
--   复现）。v1.0.22 真机补充实验：**暂停中本地文件**写列表同样会丢当前句
--   （重建后渲染层立即清空，重读要等恢复播放 demux），因此门禁对暂停同样
--   生效（暂停不计龄，落盘推迟到恢复播放后的空档）。
--   适用范围（v1.0.22 定稿）：**仅流媒体**。本地文件一律立即写 —— 行为与
--   v1.0.21 完全一致（E2E 374 项契约不回退）；流上句中写入才挂起。
--   v1.0.23 补充「套用类」路径：预设/字体/颜色等用户可感知的样式变更在流上
--   句中改为立即写 + 回退 seek 重 demux 找回当前句（见 style_list_eager_write），
--   否则第一句永远套不上样式（检测必须等第一句的像素）。后台维护链仍挂起。
--   门规则（流媒体）：播放中有事件正在显示（sub-text / secondary-sub-text
--   非空）时写入挂起，等「两句之间的空档」再落盘；暂停时不计龄（画面静止，
--   推迟无害，且暂停中落盘会清空画面字幕）；连续对白没有空档时最多
--   20 tick（5s）兜底落盘，保证样式最终一定生效。
--   挂起值同时作为「当前应生效列表」：后写者必须基于它合并，否则互相冲掉。
--   例外：播放尚未开始（playback-time < 0，file-loaded 加载链）立即写 ——
--   此刻写字幕轨初始化才能读到；end-file 清场也强制立即写。
--   ⚠ 状态与函数挂在既有 runtime 表上：主 chunk 已顶满 LuaJIT 200 局部量上限，
--     不得新增顶层 local（历届教训见 schedule_font_rebuild / with_env 注释）。
--------------------------------------------------------------------
-- 「当前应生效」的列表：有挂起写入时读挂起值
function runtime.style_list_current()
    return runtime.style_list_pending
        or mp.get_property_native('sub-ass-style-overrides')
end

-- 当前文件是否流媒体：网络协议头（http/ftp/rtsp/rtmp/mms/udp/rtp/tcp/sftp），
-- 或 demuxer 走网络。流上重建才丢已消费包。
-- ⚠ 不能用「任意 xxx://」判定：E2E 与本地测试大量使用 av://lavfi: 合成源，
--   那是本地解码器（包可重读），误判成流会让句中写入被错误挂起
--   （v1.0.22 开发期间 E2E preset/pos/probe 组 26 项失败的根因）。
function runtime.style_list_stream()
    local path = mp.get_property('stream-open-filename')
        or mp.get_property('path') or ''
    if path:match('^https?://') or path:match('^ftps?://')
        or path:match('^rts[pt]://') or path:match('^rtmp[stw]?://')
        or path:match('^mms?s?://') or path:match('^[ust]dp://')
        or path:match('^tcp://') then
        return true
    end
    return mp.get_property_bool('demuxer-via-network', false)
end

-- 调试输出（SUBSTYLE_GATE_DEBUG=1）：门禁判定与落盘时序排查用
-- ⚠ 必须挂 runtime 表：主 chunk 顶满 200 局部量上限，不得新增 local
runtime.style_list_dbg = os.getenv('SUBSTYLE_GATE_DEBUG') == '1'
function runtime.gate_log(tag, detail)
    if not runtime.style_list_dbg then return end
    print(string.format('[SLG] %s pt=%s pause=%s main=%q sec=%q %s', tag,
        tostring(mp.get_property_number('playback-time', -1)),
        tostring(mp.get_property_bool('pause', false)),
        mp.get_property('sub-text') or '', mp.get_property('secondary-sub-text') or '',
        detail or ''))
end

-- 是否处于「句中」（重建会丢当前句的窗口；仅流媒体适用，本地恒 false）
function runtime.style_list_busy()
    if not runtime.style_list_stream() then
        return false    -- 本地文件：包可重读，不丢句，立即写（v1.0.21 行为）
    end
    if (mp.get_property_number('playback-time', -1) or -1) < 0 then
        return false    -- 播放未开始：加载链写入正是为了让解码器 init 读到
    end
    local main = mp.get_property('sub-text')
    if main ~= nil and main ~= '' then return true end
    local sec = mp.get_property('secondary-sub-text')
    if sec ~= nil and sec ~= '' then return true end
    return false
end

-- 落盘挂起值（若有）
function runtime.style_list_flush()
    if runtime.style_list_timer then
        runtime.style_list_timer:kill()
        runtime.style_list_timer = nil
    end
    local v = runtime.style_list_pending
    if v == nil then return end
    runtime.style_list_pending = nil
    mp.set_property_native('sub-ass-style-overrides', v)
    runtime.gate_log('FLUSH', '#=' .. #v)
end

-- 丢弃挂起值（换文件：新文件的加载链会全量重算）
function runtime.style_list_reset()
    runtime.style_list_pending = nil
    -- v1.0.29：新文件在首句判定几何（layered / natural / 双行）之前一律不写
    -- 叠层——本地文件与流媒体统一（v1.0.28 曾对流媒体单独开窗，本地文件仍
    -- 走加载链直写叠层，属于不必要的兼容分支，已移除）
    runtime.single_geometry_unknown = true
    runtime.non_dialogue_wait = 0
    runtime.early_preapplied = false
    runtime.initial_sid_resolved = false
    if runtime.style_list_timer then
        runtime.style_list_timer:kill()
        runtime.style_list_timer = nil
    end
    if runtime.style_list_redisplay_timer then
        runtime.style_list_redisplay_timer:kill()
        runtime.style_list_redisplay_timer = nil
    end
end

-- 带防丢句的写入；force=true 绕过空档判断（end-file 清场）
function runtime.style_list_write(value, force)
    if force or not runtime.style_list_busy() then
        runtime.gate_log(force and 'WRITE(force)' or 'WRITE(immediate)', '#=' .. #value)
        runtime.style_list_flush()
        mp.set_property_native('sub-ass-style-overrides', value)
        return
    end
    runtime.gate_log('DEFER', '#=' .. #value)
    runtime.style_list_pending = value
    runtime.style_list_age = 0
    if not runtime.style_list_timer then
        -- mpv 的 Lua 定时器对象被 GC 后会停摆，必须保留引用（见 schedule_font_rebuild）
        runtime.style_list_timer = mp.add_periodic_timer(0.25, function()
            if not runtime.style_list_pending then return end
            -- 暂停中画面静止，推迟无害：不计龄（挂起等恢复播放后的空档）
            if mp.get_property_bool('pause', false) then return end
            runtime.style_list_age = runtime.style_list_age + 1
            if (not runtime.style_list_busy()) or runtime.style_list_age >= 20 then
                runtime.gate_log(runtime.style_list_busy() and 'FLUSH(age-cap)' or 'FLUSH(gap)')
                runtime.style_list_flush()
            end
        end)
    end
end

--------------------------------------------------------------------
-- v1.0.23 套用类写入的「立即生效 + 回退找回」路径
--   v1.0.22 门禁的代价：自动预设的检测（像素采样）必须等第一句显示后才能跑，
--   写入落在句中只能挂起 → 第一句保持原样式（用户报障「没有应用上第一句」）。
--   流上句中要让当前句立刻换样式，只有「立即写（触发重建丢包）→ seek 回句首
--   强制重新 demux」一条路：seek 会把已消费的字幕包重新投递给新解码器（用户
--   原始报障「seek 回去就有了」即此机制），当前句带新样式完整重显。
--   适用：runtime.style_list_eager 标记的「套用类」写入（apply_preset 自动/
--   手动、set_font/size/bold/color/outline 等用户操作）。条件（全部满足才走）：
--   流媒体 ∧ 句中（busy）∧ 能读到 sub-start ∧ 句龄 ≤ 2s（回退幅度有界）。
--   其余情况回落 style_list_write 原路径（本地立即 / 流上挂起）。
--   回退 seek 的可见代价：播放位置回跳句龄（≤2s，一般 ~1.2s），音视频从句首
--   重放；目标点在 demuxer 回退缓存内（默认 50MiB），不触发网络重缓冲。
function runtime.style_list_eager_write(value)
    local pt = mp.get_property_number('playback-time', -1) or -1
    local sub_start = mp.get_property_number('sub-start', -1) or -1
    local eligible = runtime.style_list_busy() and sub_start >= 0
        and (pt - sub_start) <= 2.0
        and not mp.get_property_bool('pause', false)
    if not eligible then
        return runtime.style_list_write(value)
    end
    -- 回退目标 = 当前句**所有事件**的最早起始时间 − 0.1s。⚠ 不能用 sub-start+ε：
    -- 单轨双语是 CN/JP 两个事件（起始可能相差零点几秒），mpv 的 sub-start 未必
    -- 是最早的那个，且目标若落在某包之后、关键帧又夹在中间，该包就不会被重投
    -- （真机实证：target=sub-start+0.05 只找回日文、中字仍丢）。目标早于最早包
    -- 则 seek 的关键帧重读必然覆盖全部字幕包。ass-full 解析失败时退回 sub-start。
    local target = sub_start - 0.3
    local full = mp.get_property('sub-text/ass-full')
    if type(full) == 'string' and full ~= '' then
        local earliest
        for line in full:gmatch('[^\r\n]+') do
            local start_text = line:match('^%s*Dialogue:%s*[^,]+,([^,]*),')
            if start_text then
                local h, m, s = start_text:match('^(%d+):(%d+):([%d%.]+)$')
                if h and m and s then
                    local t = tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s)
                    if t and (not earliest or t < earliest) then earliest = t end
                end
            end
        end
        if earliest then target = math.max(0, earliest - 0.1) end
    end
    runtime.gate_log('EAGER-WRITE', string.format('#=%d elapsed=%.2f target=%.3f',
        #value, pt - sub_start, target))
    runtime.style_list_flush()
    mp.set_property_native('sub-ass-style-overrides', value)
    if runtime.style_list_redisplay_timer then
        runtime.style_list_redisplay_timer:kill()
    end
    -- 0.1s 后回退 seek：让属性触发的解码器重建先落定，seek 重 demux 时新解码器
    -- 必读到新列表；重投的当前句即带新样式。定时器引用必须持有（GC 停摆教训）。
    runtime.style_list_redisplay_timer = mp.add_timeout(0.1, function()
        runtime.style_list_redisplay_timer = nil
        runtime.gate_log('REDISPLAY-SEEK', string.format('target=%.3f', target))
        mp.commandv('seek', string.format('%.3f', target), 'absolute+exact')
    end)
end

-- 「套用类」用户操作标记：标记期间的样式表写入走 eager 路径（见上）。
-- pcall 保证链中报错也不会把标记泄漏给后续后台写入。
function runtime.style_list_apply_eager(fn, ...)
    runtime.style_list_eager = true
    local ok, res = pcall(fn, ...)
    runtime.style_list_eager = nil
    if not ok then error(res, 0) end
    return res
end

local function style_equal(a, b)
    if a == b then return true end
    if not a or not b then return false end
    return a.font == b.font and a.size == b.size and a.bold == b.bold
end

-- 目标轨是否有任何样式覆盖
local function has_style(t)
    return t.font ~= nil or t.size ~= nil or t.bold ~= nil
        or t.color ~= nil or t.outline ~= nil or t.outline_color ~= nil
end

-- force 只对显式字号/描边有必要（v1.0.18 起字体/颜色不再触发 force：
-- force 用 sub-font-size 统一渲染对白，会把多 Style 字号层级压平——
-- 用户实机报障 Dial-CN=78/Dial-JP=52 渲染成同字号；字体走样式表
-- FontName、颜色走样式表 PrimaryColour/OutlineColour，字号层级保留）
local function needs_force(t)
    return t.size ~= nil or t.outline ~= nil
end

-- 某轨是否应当启用 force：该轨有字体/字号样式，且（它是目标轨 或 与目标轨样式相同）
local function wants_force(t)
    -- v1.0.18：双语文件禁用 force —— force 用 sub-font-size 统一渲染对白，
    -- 会把样式表的 CN/JP 字号层级压平、彩色样式被统一配色（用户实机报障实证：
    -- font=Noto 状态下 force 开启，Dial-CN=78 与 Dial-JP=52 渲染成同字号）。
    -- 字体/颜色改走样式表定向覆盖（per-style FontName / PrimaryColour）。
    -- 内联 \1c 强调词/歌词因此保留原色：歌词不是对白对话字幕，样式表
    -- 覆盖不了内联标签，用户确认接受（2026-12-15）。
    if bilingual_preserve then return false end
    return needs_force(t) and (t == cur() or style_equal(t, cur()))
end

--------------------------------------------------------------------
-- v1.0.9 内封定位 ASS 的缩放/字号通道
--
-- mpv 的 sub-ass-extradata 给出 ASS 头（[Script Info] + [V4+ Styles]），
-- 内封轨同样可读（示例 MKV 实测：PlayResY=288，Default Fontsize=21，
-- 另三条 style 为 14/18/11）。有了原始字号，缩放就能做「相对原样」的
-- 精确倍率，不必猜 720p↔PlayResY 的换算。
--------------------------------------------------------------------

-- 与后面 BAR_LINE_GAP 同值；这里必须前置声明，否则Lua 词法作用域会解析成全局 nil
local ASS_LINE_GAP = 1.2

-- 解析 ASS 头：PlayResY + 各 Style 的 Fontsize。
-- base_fontsize 优先取名为 Default 的样式（主对白），否则取最大值。
local function ass_style_info()
    local extra = mp.get_property('sub-ass-extradata')
    if type(extra) ~= 'string' or extra == '' then return nil end
    local playres_y, default_fs, max_fs
    local styles = {}
    local columns = nil
    for line in extra:gmatch('[^\r\n]+') do
        local y = line:match('^%s*PlayResY%s*:%s*(%d+%.?%d*)')
        if y then playres_y = tonumber(y) end
        local format = line:match('^%s*Format%s*:%s*(.*)$')
        if format and format:lower():find('fontsize', 1, true) then
            columns = {}
            local index = 0
            for field in format:gmatch('[^,]+') do
                index = index + 1
                columns[field:lower():gsub('^%s+', ''):gsub('%s+$', '')] = index
            end
        end
        if line:match('^%s*Style%s*:') then
            local name, fs = line:match(
                '^%s*Style%s*:%s*([^,]-),%s*[^,]-,%s*(%d+%.?%d*)')
            local n = fs and tonumber(fs) or nil
            local alignment, margin_v, fontname, outline
            if columns then
                local values = {}
                local body = line:match('^%s*Style%s*:%s*(.*)$') or ''
                for value in (body .. ','):gmatch('(.-),') do
                    values[#values + 1] = value:gsub('^%s+', ''):gsub('%s+$', '')
                end
                local a = columns.alignment and values[columns.alignment]
                local m = columns.marginv and values[columns.marginv]
                local ol = columns.outline and values[columns.outline]
                alignment = a and tonumber(a) or nil
                margin_v = m and tonumber(m) or nil
                outline = ol and tonumber(ol) or nil
                -- v1.0.18：@ 前缀 = 竖排字体（字形旋转 90°），覆盖字体时必须保住
                fontname = columns.fontname and values[columns.fontname] or nil
            end
            if n and n > 0 then
                styles[#styles + 1] = {
                    name = name or '', fontsize = n,
                    alignment = alignment, margin_v = margin_v,
                    fontname = fontname, outline = outline,
                }
                if not max_fs or n > max_fs then max_fs = n end
                if name and name:lower() == 'default' then default_fs = n end
            end
        end
    end
    if not (default_fs or max_fs) then return nil end
    return {playres_y = (playres_y and playres_y > 0) and playres_y or nil,
            base_fontsize = default_fs or max_fs,
            max_fontsize = max_fs,
            styles = styles}
end

-- v1.0.16：单轨双语的字幕组常用 Style 名区分语言（Chinese/Japanese、
-- 中文/日文、CN/JP…）。识别到后就别再用共享 Fontsize 压平它们的字号层级。
local function ass_style_lang_hint(name)
    local s = tostring(name or ''):lower()
    if s:find('english', 1, true) or s:find('eng', 1, true)
        or s:find('英文', 1, true) or s:find('英语', 1, true)
        or s:find('^en', 1) or s:find('[%-%s_]en$', 1)
        or s:find('[%-%s_]en[%-%s_]', 1) then
        return 'en'
    end
    if s:find('japanese', 1, true) or s:find('jpn', 1, true)
        or s:find('日本語', 1, true) or s:find('日文', 1, true)
        or s:find('日语', 1, true)
        or s:find('^jp', 1) or s:find('[%-%s_]jp$', 1)
        or s:find('[%-%s_]jp[%-%s_]', 1) then
        return 'jp'
    end
    if s:find('chinese', 1, true) or s:find('mandarin', 1, true)
        or s:find('chi', 1, true) or s:find('zho', 1, true)
        or s:find('中文', 1, true) or s:find('汉语', 1, true)
        or s:find('漢語', 1, true) or s:find('简体', 1, true)
        or s:find('簡體', 1, true) or s:find('繁体', 1, true)
        or s:find('繁體', 1, true)
        or s:find('^cn', 1) or s:find('[%-%s_]cn$', 1)
        or s:find('[%-%s_]cn[%-%s_]', 1) then
        return 'cn'
    end
    return nil
end

local function ass_single_bilingual()
    if not o.dual_layout or has_secondary_track() then return false end
    local info = ass_style_info()
    if not info or not info.styles or #info.styles < 2 then return false end
    local cn, lower = false, false
    for _, s in ipairs(info.styles) do
        local h = ass_style_lang_hint(s.name)
        if h == 'cn' then cn = true elseif h == 'jp' or h == 'en' then lower = true end
    end
    return cn and lower
end

-- v1.0.18：单轨双语的主对白 Style 排版。只选底部对齐的 CN/EN/JP Style，
-- 跳过 Top / OP / ED / IN / Staff / Sign 等非主对白，避免移动歌词和注释。

-- v1.0.24：非主对白 Style 名（Top/Staff/Sign/Title/OP/ED/IN…），
-- 挂在 runtime 上避免新增主 chunk 局部量（LuaJIT 200 locals 上限）
function runtime.non_dialogue_ass_style(style_name)
    local name = tostring(style_name or '')
    local lower = name:lower()
    if lower:find('top', 1, true) or lower:find('staff', 1, true)
        or lower:find('note', 1, true) or lower:find('screen', 1, true)
        or lower:find('title', 1, true) or lower:find('sign', 1, true)
        or lower:find('fx', 1, true) or lower:find('ruby', 1, true)
        or lower:find('comment', 1, true) or lower:find('karaoke', 1, true)
        or name:find('顶部', 1, true) or name:find('片头', 1, true)
        or name:find('片尾', 1, true) then return true end
    if lower:match('^op[%s%-_]') or lower:match('^ed[%s%-_]')
        or lower:match('^in[%s%-_]') or lower:match('^op$')
        or lower:match('^ed$') or lower:match('^in$') then return true end
    return false
end

local function main_dialogue_lang_hint(style_name, alignment)
    if alignment ~= 1 and alignment ~= 2 and alignment ~= 3 then return nil end
    if runtime.non_dialogue_ass_style(style_name) then return nil end
    return ass_style_lang_hint(style_name)
end

-- v1.0.27：当前显示的事件是否全是非对白字幕（OP / ED / IN / Staff / Title /
-- Screen / Note / Sign 等）。片头 OP 歌词常是白字黑边、正片对白才是灰紫描边；
-- 若把 OP 当作对白采样，inspect_done 会被锁死，之后正片对白永不套用预设。
-- 从 sub-text/ass-full 的 Dialogue: 行取 Style 名；解析不到时返回 false
-- （不改变旧行为，避免没有 Dialogue 行的片源/测试桩被误拦）。
function runtime.current_subtitle_is_non_dialogue()
    local full = mp.get_property('sub-text/ass-full')
    if type(full) ~= 'string' or full == '' then return false end
    local count, non_dialogue = 0, 0
    for line in full:gmatch('[^\r\n]+') do
        local style_name = line:match('^%s*Dialogue:%s*[^,]+,[^,]+,[^,]+,([^,]*),')
        if style_name then
            style_name = style_name:gsub('^%s+', ''):gsub('%s+$', '')
            count = count + 1
            if runtime.non_dialogue_ass_style(style_name) then
                non_dialogue = non_dialogue + 1
            end
        end
    end
    return count > 0 and count == non_dialogue
end

local function single_language_styles()
    if not o.dual_layout or has_secondary_track() or track_info() ~= 'ass' then return nil end
    local info = ass_style_info()
    if not info then return nil end
    local by_lang = {}
    for _, style in ipairs(info.styles) do
        local lang = main_dialogue_lang_hint(style.name, style.alignment)
        local candidate = lang and by_lang[lang]
        if lang and (not candidate or style.fontsize > candidate.fontsize) then
            by_lang[lang] = style
        end
    end
    if not by_lang.cn or not (by_lang.jp or by_lang.en) then return nil end
    return by_lang
end

-- v1.0.29：图片型视频（current-tracks/video.image=true）mpv 恒不填 sub-text /
-- sub-text-ass / sub-text/ass-full（真机实证），无法从对白判定 layered / natural
-- 几何；此时不阻塞默认叠层，否则图片 + 内封双语 ASS 的定向排版会永久失效。
function runtime.geometry_undeterminable()
    local video = mp.get_property_native('current-tracks/video')
    return type(video) == 'table' and video.image == true
end

local function single_language_style_entries()
    local by_lang = single_language_styles()
    if not by_lang or single_style.released then return {} end
    -- v1.0.25：加载期（首句之前）尚无法从 sub-text/ass-full 判定 layered /
    -- natural 几何；若照常写显式 MarginV 与 JP.Fontsize 叠层，会把原版紧贴排版
    -- 改成错误间距/缩小日文，且流上后续清理会被写入门推迟到空档 ⇒ 首句（乃至
    -- 整段）保持错误几何。此窗口内一律不写单语样式布局键，让解码器直接用
    -- 原生 ASS 几何。
    if runtime.single_geometry_unknown and not runtime.geometry_undeterminable() then
        return {}
    end
    local info = ass_style_info()
    local cn = by_lang.cn
    local bottom = by_lang.jp or by_lang.en
    local scale = clamp(o.dual_layout_scale, SCALE_MIN, SCALE_MAX)
    local jp_native = by_lang.jp and math.min(by_lang.jp.fontsize, cn.fontsize * scale) or nil
    local jp_ratio = single_style.jp_size_ratio
    local sizes = {jp = jp_native and math.max(1, math.floor(jp_native * jp_ratio + 0.5)) or nil}
    -- 主对白描边按默认预设上限 3（特粗）封顶，行盒 2×描边高度随之自适应；
    -- 原本小于上限的样式保持原样，不反向加粗（0/1 的细描边不被改厚）。
    local function single_outline(style)
        local original = style and style.outline
        if type(original) ~= 'number' then original = 2 end
        local cap = single_style.outline_cap
        if original > cap then return cap, true end
        return original, false
    end
    -- 自适应行距：下排行盒（字号 + 2×实际描边）+ 呼吸间距（≥2 单位，
    -- 或字号的 4% 向下取整），随字号 / 描边 / 日文限缩自动伸缩。
    local function single_stack_step(size, outline)
        local gap_ratio = single_style.line_gap_ratio
        local min_gap = single_style.min_line_gap
        return size + 2 * (outline or 0)
            + math.max(min_gap, math.floor(size * gap_ratio))
    end
    local margins = {}
    local entries = {}
    -- v1.0.21：用户可在菜单选择「双语行距预设」。native（默认）保留字幕组
    -- 原生紧贴几何；legacy 则显式叠层（此前的上下间距），选择后随 preset.json
    -- 持久化，后续自动套用同样生效。
    local legacy_spacing = preset.single_spacing == 'legacy'
    if runtime.single_layered_native and not legacy_spacing then
        local styled = {cn}
        if by_lang.jp then styled[#styled + 1] = by_lang.jp end
        if by_lang.en then styled[#styled + 1] = by_lang.en end
        for _, style in ipairs(styled) do
            local outline, capped = single_outline(style)
            if capped then
                entries[#entries + 1] = string.format('%s.Outline=%g', style.name, outline)
            end
        end
        return entries
    end
    -- 日文事件在前时 libass 会把后到的中文自动顶到日文上方：保留字幕组原生
    -- MarginV 即可得到紧贴行距，再写更大的 MarginV 反而把两行拉宽。
    local natural_order = runtime.single_natural_order and by_lang.jp
        and not by_lang.en and not legacy_spacing
    if not natural_order then
        local bottom_margin = bottom.margin_v or 0
        local cursor_margin = bottom_margin
        local previous_size = sizes[bottom == by_lang.jp and 'jp' or 'en'] or bottom.fontsize
        local previous_outline = (single_outline(bottom))
        margins[bottom] = bottom_margin
        if by_lang.jp and by_lang.en then
            cursor_margin = math.max(by_lang.en.margin_v or 0,
                math.ceil(bottom_margin + single_stack_step(previous_size, previous_outline)))
            margins[by_lang.en] = cursor_margin
            previous_size = by_lang.en.fontsize
            previous_outline = (single_outline(by_lang.en))
        end
        cursor_margin = math.max(cn.margin_v or 0,
            math.ceil(cursor_margin + single_stack_step(previous_size, previous_outline)))
        -- 极端样式 / 多行盒高放不下时，不把中文 MarginV 写成超过 PlayResY 的值。
        if info and info.playres_y then
            local cn_outline = (single_outline(cn))
            local required_from_bottom = cursor_margin
                + single_stack_step(cn.fontsize, cn_outline)
            if required_from_bottom > info.playres_y then return {} end
        end
        margins[cn] = cursor_margin
        for style, margin_v in pairs(margins) do
            entries[#entries + 1] = string.format('%s.MarginV=%d', style.name, math.ceil(margin_v))
        end
    end
    local styled = {cn}
    if by_lang.jp then styled[#styled + 1] = by_lang.jp end
    if by_lang.en then styled[#styled + 1] = by_lang.en end
    for _, style in ipairs(styled) do
        local outline, capped = single_outline(style)
        if capped then
            entries[#entries + 1] = string.format('%s.Outline=%g', style.name, outline)
        end
    end
    if sizes.jp and math.abs(sizes.jp - by_lang.jp.fontsize) >= 0.005 then
        entries[#entries + 1] = string.format('%s.Fontsize=%g', by_lang.jp.name, sizes.jp)
    end
    return entries
end

-- v1.0.12：切换内封轨会换掉 sub-ass-extradata（ASS 头），而写进
-- sub-ass-style-overrides 的 Fontsize / PlayResY 是**绝对值**（按上一条轨的
-- PlayResY 与字号算出来的）。不重算就会把旧轨的物理字号带到新轨，表现为
-- 「字体样式变了、也进了黑边，但大小不匹配」。
--   physical_px = (Fontsize / PlayResY覆盖) × 帧高
-- 记下本文件首次适配的「字号占比」base_fontsize/playres_y（无量纲 =
-- 字号占帧高的比例），之后每条轨按同一个目标反解补偿倍率。
local ass_ref_units = nil
local ass_applied_header = nil

-- 当前轨原生字号占比。基准只取 base_fontsize（Default = 最下面一行对白），
-- 不取全表 max_fontsize —— 后者常被顶部大标题 / signs 样式拉高（见 T58）。
local function ass_track_units()
    local info = ass_style_info()
    if not info or not info.playres_y or not info.base_fontsize then return nil end
    return info.base_fontsize / info.playres_y
end

-- 切换到另一条内封轨时返回 !=1 的补偿倍率，使物理字号与首次适配时一致。
local function ass_track_match()
    local u = ass_track_units()
    if not u or u <= 0 then return 1 end
    if not ass_ref_units or ass_ref_units <= 0 then
        ass_ref_units = u
        return 1
    end
    return clamp(ass_ref_units / u, 0.25, 4.0)
end

-- 公共判定：内封 + ASS + 能读到样式表。外挂字幕 / SRT / 图形字幕一律
-- 沿用原来的 sub-scale / sub-font-size / sub-margin-y 通道；
-- 单测桩不注入 sub-ass-extradata，故旧用例行为完全不变。
local function internal_ass_active()
    return track_info() == 'ass' and track_origin() == '内封'
        and ass_style_info() ~= nil
end

-- 字号通道（v1.0.9）：把缩放 / 字号折进 ASS Fontsize。
local function ass_channel_active()
    -- 双语必须保留每条轨/每条 Style 自己的字号，共享 Fontsize 会把它们抹平。
    return runtime.ass_fontsize and internal_ass_active() and not bilingual_preserve
end

-- 位移通道（v1.0.11）：把垂直位移折进 ASS PlayResY。
-- 必须能读到 PlayResY 才开，否则写不出覆盖项却会误补偿 Fontsize。
local function ass_pos_shift_active()
    -- PlayResY 也是解码器级共享：双语文件不能让两种语言一起上下平移。
    if bilingual_preserve then return false end
    if not (runtime.ass_pos_shift and internal_ass_active()) then return false end
    local info = ass_style_info()
    return info ~= nil and info.playres_y ~= nil
end

-- v1.0.15：PlayResY 位移倍率的安全上限（画面边界守护）。
-- \pos 的 Y 是 ASS 盒底对齐点（默认 \an2），盒底 ≈ anchor × 帧高 × ratio；
-- ratio 超过 1/anchor 就会被画面下边缘裁掉。真机实测（640×360 夹具）：
-- ratio 1.106 时底部对白只剩 5 行像素，1.213 时整条消失在视频外。
-- 默认 1.06 既容得下黑边贴合反解出的 1.057，又留出描边/下伸部余量。
local function y_ratio_limit()
    local lim = o.ass_pos_shift_max
    if type(lim) ~= 'number' or lim < 1 or lim > 1.5 then lim = 1.06 end
    return lim
end

-- 当前应施加的 Y 坐标系放大倍率（1 = 不位移，>1 = 整体下移）。
--   ① 黑边贴合优先：由 detect_bars 的结果反解，把对白锚点送进下黑边；
--   ② 否则跟随目标轨 sub-pos 相对默认值的偏移，1% 步长同步作用于 \pos 字幕。
-- 两条来源都过 y_ratio_limit()：黑边贴合的 target 已钳到 <1，但极端黑边 /
-- 用户改小 anchor 时仍可能算出过大的 ratio；手动分支旧版更是直接放到 2.0。
-- 刻意**即时求值不缓存**：set_pos / disable_barfit / reset 切换时不会留下
-- 上次的过期比例；ass_fontsize_override 与 ass_playres_y_override 取同一个值。
local function ass_y_ratio()
    if not ass_pos_shift_active() then return 1 end
    local hi = y_ratio_limit()
    if barfit_active() and barfit and barfit.y_ratio then
        return clamp(barfit.y_ratio, 0.5, hi)
    end
    local base_pos = is_sec() and (o.sec_pos_default or 0)
        or (o.pos_default or 100)
    local anchor = o.ass_anchor_ratio
    if type(anchor) ~= 'number' or anchor < 0.2 or anchor > 1.2 then
        anchor = 0.94
    end
    local delta = (cur().pos - base_pos) / 100
    return clamp(1 + delta / anchor, 0.5, hi)
end

-- 目标轨真正应生效的缩放倍率（黑边贴合 > 双语布局 > 用户设定）
local function effective_scale()
    if barfit_active() then return barfit.scale end
    local l = layout and layout[is_sec() and 'sec' or 'main']
    if l and l.scale ~= nil then return l.scale end
    return cur().scale
end

-- 折算出要写进 ASS 样式表的 Fontsize；返回 nil 表示**不写**（保留原样）。
--   size_factor：用户字号相对 mpv 基线字号的变化倍率（只对普通对白生效的那一份）
--   effective_scale：整体缩放 / 黑边限缩
-- force 模式下两条通道互不干扰（真机实测）；scale 模式下 apply_all 会把
-- sub-scale 归 1，避免普通对白被「sub-scale × Fontsize」双叠加。
local function ass_fontsize_override(target_style)
    local ch = ass_channel_active()
    local ratio = ass_y_ratio()
    -- 位移通道改 PlayResY 会让字体按同比例放大，必须用 Fontsize 反向补回来。
    -- 这个补偿与「字号通道是否开启」无关：用户关掉 ass-fontsize 只意味着
    -- 不再用 Fontsize 表达缩放/字号，不代表可以放任坐标系改动画面字号。
    local need_comp = ass_pos_shift_active() and math.abs(ratio - 1) >= 0.0005
    if not ch and not need_comp then return nil end
    -- v1.0.12：切轨后新样式表的原生字号占比不同，用补偿倍率把物理字号拉回
    -- 本文件首次适配时的大小。关掉字号通道时不补偿（那是有意回到轨道原样）。
    local match = ch and ass_track_match() or 1
    local sc = ch and effective_scale() or 1
    local base_px = baseline.size or o.size_baseline
    local size_factor = 1
    if ch and target_style.size and base_px > 0 then
        size_factor = target_style.size / base_px
    end
    -- 快路径：字号=原样、缩放=×1、没有 Y 位移、也不是另一条轨，不写 Fontsize
    if not need_comp and not (ch and target_style.size)
        and math.abs(sc - 1) < 0.001
        and math.abs(match - 1) < 0.0005 then return nil end
    local info = ass_style_info()
    local base_units = info and info.base_fontsize
        or (o.size_baseline * (o.ass_fontsize_ratio or 0.5625))
    -- y_render = y_ass × 帧高 / PlayResY；PlayResY 除以 ratio ⇒ 字体放大
    -- ratio 倍 ⇒ Fontsize 必须同时除以 ratio，物理字号才保持不变。
    local factor = clamp(size_factor * sc * match / ratio, 0.02, 20)
    -- 用户把字号点回基线、缩放点回 ×1（或黑边贴合刚被关掉）时，算出来正好
    -- 等于 ASS 原始字号。此时写 `Fontsize=20` 是无效覆盖，还会把多 style 的
    -- 原始字号层级压平成单一值 —— 必须清掉，让样式表回到原生状态。
    if math.abs(factor - 1) < 0.001 then return nil end
    return string.format('Fontsize=%g', base_units * factor)
end

-- v1.0.11：把「下移 / 进黑边」折成 ASS Script Info 的 PlayResY 覆盖。
-- 真机实测（force 模式同样成立）：PlayResY 360→200 让 \pos(320,60) 的
-- 字幕从 y41..58 移到 y87..107；配合 Fontsize 补偿后字宽 x266..372 不变。
-- 不写时（ratio==1）保持 ASS 原生坐标，绝不留残留。
local function ass_playres_y_override()
    if not ass_pos_shift_active() then return nil end
    local ratio = ass_y_ratio()
    if math.abs(ratio - 1) < 0.0005 then return nil end
    local info = ass_style_info()
    if not info or not info.playres_y then return nil end
    return string.format('PlayResY=%g', info.playres_y / ratio)
end

-- 当前对白的行数。mpv 的 sub-text 把 ASS \N 摊成换行；sub-text-ass 里仍是 \N，
-- 两种都认。只用于「整块盒别越出画面」，不参与字号基准的取值。
local ass_max_lines = 1
local function ass_line_count(text)
    if type(text) ~= 'string' or text == '' then return 1 end
    local t = text:gsub('\\[Nn]', '\n')
    local _, n = t:gsub('\n', '')
    return clamp(n + 1, 1, 6)
end

-- 黑边贴合时按 ASS 原始字号估算「缩放=×1」时的字幕盒物理高度。
-- 示例 MKV：21 × 1.2 × (2160/288) = 189px，黑条 120px ⇒ 自动限缩到 ~0.57。
-- v1.0.12 两条约定：
--   ① 只按最下面一行对白匹配字号 ⇒ 基准取 base_fontsize(Default)，
--      不再取 max_fontsize（截图那种大标题 / signs 样式会把盒高估大，
--      反而把对白压得过小、或让最下行被推出画面)。
--   ② 多行对白按本文件见过的最大行数累计整块盒高，保证所有行都在视频内。
local function ass_unit_px(frame_h)
    if not ass_channel_active() then return nil end
    local info = ass_style_info()
    if not info or not info.playres_y or not info.base_fontsize then return nil end
    local px = info.base_fontsize * ASS_LINE_GAP * (frame_h / info.playres_y)
        * ass_max_lines
    return px > 0 and px or nil
end

-- 写共享样式通道（font/size/bold + 列表）。target_style 为生效的那套样式
local function apply_style_channel(target_style)
    local previous_single_keys = single_style.managed_keys
    single_style.managed_keys = {}
    if target_style.font or baseline.font then
        mp.set_property_native('sub-font', target_style.font or baseline.font)
    end
    -- v1.0.9：内封定位 ASS 通道激活时 sub-scale 被归 1（见 apply_all），
    -- 普通对白的缩放改由这里并入 sub-font-size；\pos 定位字幕则由下面的
    -- Fontsize 承担，两条通道各自恰好拿到同一个倍率，不会双叠加。
    mp.set_property_native('sub-font-size',
        (target_style.size or baseline.size) *
        (ass_channel_active() and effective_scale() or 1))
    -- 主颜色：sub-color（force 的 COLORS 位）
    if target_style.color ~= nil then
        mp.set_property_native('sub-color', target_style.color)
    elseif baseline.color then
        mp.set_property_native('sub-color', baseline.color)
    end
    -- 描边：粗细走 sub-outline-size、颜色走 sub-outline-color（force 的
    -- BORDER/COLORS 位），同样是共享单值通道 → 只反映目标轨
    if target_style.outline ~= nil then
        mp.set_property_native('sub-outline-size', target_style.outline)
    elseif baseline.outline then
        mp.set_property_native('sub-outline-size', baseline.outline)
    end
    if target_style.outline_color ~= nil then
        mp.set_property_native('sub-outline-color', target_style.outline_color)
    elseif baseline.outline_color then
        mp.set_property_native('sub-outline-color', baseline.outline_color)
    end
    if target_style.bold ~= nil then
        mp.set_property_native('sub-bold', target_style.bold and 'yes' or 'no')
    else
        mp.set_property_native('sub-bold', baseline.bold)
    end

    -- 列表通道（解码器级共享，主/次轨同变）：
    --   Bold 一直走这里（force 的 flags 不含 ATTRIBUTES 位）；
    --   v1.0.6 起，开启全样式覆盖时再写 FontName / PrimaryColour / OutlineColour。
    -- force 的选择性覆盖只作用于 !explicit 事件，带 \pos 的顶部字幕 / signs 完全不受影响
    -- （真机实测：Netflix 内封 ASS 主色 #8B8B8B，force 前后差分像素一字不差）。
    -- 列表改写的是 track->styles 本身，所有引用该 style 的事件（含 \pos）都会拿到新值。
    -- 只在字段非 nil 时写入 ⇒ 「恢复字幕原样」自动清掉这些键，ASS 原色恢复。
    local want = {}
    if target_style.bold ~= nil then want[#want + 1] = 'Bold=' .. (target_style.bold and '1' or '0') end
    -- v1.0.9：内封定位 ASS 的唯一缩放/字号通道。独立于 override_all ——
    -- 后者只管颜色/字体是否覆盖 \pos 字幕，前者管字号，关掉颜色覆盖时
    -- 用户依然要能放大定位字幕。
    local fontsize_override = ass_fontsize_override(target_style)
    if fontsize_override then want[#want + 1] = fontsize_override end
    -- v1.0.11：Y 位移通道。与 Fontsize 同属 sub-ass-style-overrides，
    -- 一写一清都由上面的 MANAGED_OVERRIDE_KEYS 统一托管。
    local playres_override = ass_playres_y_override()
    if playres_override then want[#want + 1] = playres_override end
    -- v1.0.18：单轨双语只改 CN/EN/JP 主对白 Style，不使用全局 Fontsize。
    -- 先按上一轮的完整键名剔除旧定向项，切轨后即使新头没有同名 Style 也能清掉。
    local single_entries = single_language_style_entries()
    for _, entry in ipairs(single_entries) do
        want[#want + 1] = entry
        local key = entry:match('^%s*([^=]+)%s*=')
        if key then single_style.managed_keys[key] = true end
    end
    local single_styles = single_language_styles()
    if runtime.override_all then
        if target_style.font then
            -- 字体覆盖统一走 push：竖排(@)样式逐 Style 写回 @ 前缀，避免横竖排混写。
            local written_keys = {}
            local function push_font_entry(entry)
                local key = entry:match('^%s*([^=]+)%s*=')
                if key and not written_keys[key] then
                    written_keys[key] = true
                    want[#want + 1] = entry
                    single_style.managed_keys[key] = true
                end
            end
            if single_styles then
                -- 单轨/双轨双语：中文 Style 定向覆盖；中文本身是竖排时保留 @。
                local cn_font = target_style.font
                if (single_styles.cn.fontname or ''):sub(1, 1) == '@' then
                    cn_font = '@' .. cn_font
                end
                push_font_entry(string.format('%s.FontName=%s',
                    single_styles.cn.name, cn_font))
            else
                push_font_entry('FontName=' .. target_style.font)
            end
            -- v1.0.18：Aegisub 的 @ 前缀字体 = 竖排（字形旋转 90°）。全局
            -- FontName 会把它们压成横排，故对每个 @ 样式定向写回带 @ 的字体。
            local font_info = ass_style_info()
            if font_info then
                for _, st in ipairs(font_info.styles) do
                    if (st.fontname or ''):sub(1, 1) == '@' then
                        push_font_entry(string.format('%s.FontName=@%s',
                            st.name, target_style.font))
                    end
                end
            end
        end
        local primary = hex_to_ass_color(target_style.color)
        if primary then want[#want + 1] = 'PrimaryColour=' .. primary end
        local outline_col = hex_to_ass_color(target_style.outline_color)
        if outline_col then want[#want + 1] = 'OutlineColour=' .. outline_col end
        -- Fontsize 由上面的 ass_fontsize_override() 单独负责（需要读
        -- sub-ass-extradata 里的原始字号与 PlayResY，不能拿 720p px 直接写）。
        -- Outline 仍是脚本像素单位，只在 force + sub-outline-size 通道作用于普通对白。
    end

    local cur_list = runtime.style_list_current() or {}
    local function font_override_signature(list)
        local parts = {}
        for _, entry in ipairs(list or {}) do
            if entry:match('^%s*[^=]*FontName%s*=') then
                parts[#parts + 1] = entry:gsub('%s+', ' ')
            end
        end
        table.sort(parts)
        return table.concat(parts, '|')
    end
    local old_font_signature = font_override_signature(cur_list)
    local merged = strip_managed(cur_list)
    for key in pairs(previous_single_keys) do
        local old_pattern = '^%s*' .. key:gsub('[%-%+%.%{%}%[%]%(%)%^%$%%]', '%%%0') .. '%s*='
        for index = #merged, 1, -1 do
            if merged[index]:match(old_pattern) then table.remove(merged, index) end
        end
    end
    for _, v in ipairs(want) do merged[#merged + 1] = v end
    if not same_list(cur_list, merged) then
        if runtime.style_list_eager and not runtime.early_preapply_active then
            -- v1.0.23：套用类（预设/字体/颜色等）写入立即生效并回退找回当前句；
            -- v1.0.25：加载期 ASS 头预判绝不 seek（若首句竞态到达则挂起等空档）
            runtime.style_list_eager_write(merged)
        else
            runtime.style_list_write(merged)
        end
    end
    return old_font_signature ~= font_override_signature(merged)
end

-- 运行时推动重建：把目标轨 override 的最终值推迟一个 tick 设置。
-- 原因（本机实测）：sub-font-size 等没有 UPDATE flag，同一 tick 内先设属性、
-- 后设 override 触发的重建会读到**旧值**；sub-reload 虽然能重建但会让播放直接
-- 结束。override 的每次取值变化都会触发 UPDATE_SUB_HARD 重建，
-- 因此「先切到中间值 → 下一 tick 再切回目标值」，最后一次重建必读到新值。
-- 延迟时长可配（rebuild_delay，秒）。

-- 推动 mpv 重跑 configure_ass（**不重建解码器**）：OSD 状态变化会改变字幕的
-- osd_res，mpv 随即重跑 configure_ass，从而重新读取 --sub-* 属性。
-- 实测（tr3）：force 模式下改 sub-font-size 后调用本函数，0.2s 内画面即更新；
-- 而不调用则 2s 都不变（configure_ass 不会被触发）。
local function nudge_reconfigure()
    mp.commandv('show-text', ' ', 60)
end

-- 设置 override（会触发一次解码器重建）。仅在需要**切换** override 模式时调用。
local function schedule_override(prop, final_value)
    mp.add_timeout(o.rebuild_delay or 0.12, function()
        mp.set_property_native(prop, final_value)
    end)
end

-- v1.0.18：字体不再切 force 后，scale/yes 基线（渲染**真实 ASS 轨**）下的
-- 字体改动需要补一次轻量重建——configure_ass 的选择性覆盖在 scale/yes 下
-- 不含 FONT_NAME 位，样式表 FontName 也只在解码器 init 时写入
-- （sd_ass.c: mp_ass_add_default_styles → ass_process_force_style），故
-- 「顶部/定位字幕一并改样式」的 FontName 必须经历一次 UPDATE_SUB_HARD 重建
-- 才生效。override 取值变化本身就会触发该重建：先写一个不同于基线、
-- 也**不是 force** 的中间模式，下一 tick 写回基线，最后一次重建必读到新字体。
-- 全程不经过 force ⇒ sub-font-size 通道不参与，多 Style 字号层级不受影响；
-- 两跳只碰目标轨自己的 override 属性，另一轨不动。
-- 回写前校验当前值仍是中间值：期间若插入了其它样式动作（如显式字号切到
-- force），绝不覆盖它们的最终值。
-- strip 基线不走这里：shadow_track 的默认样式随 configure_ass 重烘（真机实测
-- show-text 微扰即可让 sub-font 生效）；force 基线的选择性覆盖本就含 FONT_NAME
-- 位，同样微扰即可——两条路保持「稳态零重建」。
local function schedule_font_rebuild(prop, baseline_value)
    local delay = o.rebuild_delay or 0.12
    local intermediate = baseline_value == 'yes' and 'scale' or 'yes'
    -- mpv 的 Lua 定时器在对象被 GC 后会停摆，必须保留返回值引用
    -- （真机实测：0.24s 的回写定时器不持引用时从未触发）。
    -- 定时器挂进既有 runtime 表，不再新增主 chunk 局部量（LuaJIT 200 上限）。
    runtime.font_rebuild_timers = runtime.font_rebuild_timers or {}
    local timers = runtime.font_rebuild_timers
    timers[#timers + 1] = mp.add_timeout(delay, function()
        mp.set_property_native(prop, intermediate)
    end)
    timers[#timers + 1] = mp.add_timeout(delay * 2, function()
        -- ⚠ 不能用 get_property_native：mpv 对 yes 返回布尔 true，与 'yes'
        -- 比较恒假，会导致两跳重建停在中间模式 yes 回不来。
        if mp.get_property(prop) == intermediate then
            mp.set_property_native(prop, baseline_value)
        end
    end)
end

--------------------------------------------------------------------
-- CN+JP 双语自动布局（per-file 覆盖层，不落状态、不跨文件泄漏）
-- 语言识别双路：内封轨读 track-list.lang；外挂轨 mpv 不给 lang(恒 nil)，
-- 改从文件名/标题的语言标记猜(.jpn./.chi./.sc./(JP)/(CHS)…)。
-- 识别为一中一日时：日文轨置底(100)+缩放 dual_layout_scale，中文轨在其上
-- (100-pos_min_gap)，两轨用避让间距分开。带 \pos 的注释幕(signs)对位置与
-- 缩放都豁免（真机实测），样式/位置不受影响。
--------------------------------------------------------------------
local function sub_track_by_id(track_id)
    local tl = mp.get_property_native('track-list') or {}
    for _, t in ipairs(tl) do
        if t.type == 'sub' and t.id == track_id then return t end
    end
    return nil
end

-- 语言码 → 'cn' | 'jp' | nil（兼容 639-1/2/3 与字幕组常见简写；去空格/下划线/连字符）
local function lang_code_class(code)
    code = tostring(code or ''):lower():gsub('[%s_%-]', '')
    if code == '' then return nil end
    if code:find('english', 1, true) or code:find('eng', 1, true)
        or code:find('英文', 1, true) or code:find('英语', 1, true)
        or code == 'en' then
        return 'en'
    end
    -- v1.0.16：内封轨 title 常直接写「简体中文 / 日本語」，以前只认 ISO 码，
    -- 于是双语被当成「未知语言」而完全不布局。
    if code:find('japanese', 1, true) or code:find('jpn', 1, true)
        or code:find('日本語', 1, true) or code:find('日文', 1, true)
        or code:find('日语', 1, true) or code:find('日本', 1, true)
        or code == 'ja' or code == 'jp' then
        return 'jp'
    end
    if code:find('chinese', 1, true) or code:find('mandarin', 1, true)
        or code:find('cantonese', 1, true) or code:find('chi', 1, true)
        or code:find('zho', 1, true) or code:find('中文', 1, true)
        or code:find('汉语', 1, true) or code:find('漢語', 1, true)
        or code:find('简体', 1, true) or code:find('簡體', 1, true)
        or code:find('繁体', 1, true) or code:find('繁體', 1, true)
        or code:find('国语', 1, true) or code:find('國語', 1, true)
        or code == 'zh' or code == 'cmn' or code == 'chs' or code == 'sc'
        or code == 'gb' or code == 'cn' or code == 'zhcn' or code == 'zhhans' then
        return 'cn'
    end
    return nil
end

-- 判定一条字幕轨的语言：先 track-list.lang，再文件名/标题的语言标记（点分段 + 括号段）
local function track_lang_class(t)
    if not t then return nil end
    local c = lang_code_class(t.lang)
    if c then return c end
    local name = tostring(t['external-filename'] or t.title or '')
    for seg in name:gmatch('[^%./]+') do
        c = lang_code_class(seg)
        if c then return c end
    end
    for seg in name:gmatch('%(([^%)]+)%)') do
        c = lang_code_class(seg)
        if c then return c end
    end
    return nil
end

-- 返回布局覆盖层 {main={pos,scale}, sec={pos,scale}}；非「一中一日」双语返回 nil
local function compute_layout()
    if not o.dual_layout then return nil end
    if not has_secondary_track() then return nil end
    local sid = mp.get_property_number('sid', -1)
    local ssid = mp.get_property_number('secondary-sid', -1)
    if sid < 0 or ssid < 0 then return nil end
    local mc = track_lang_class(sub_track_by_id(sid))
    local sc = track_lang_class(sub_track_by_id(ssid))
    local lower_key, lower_lang
    if mc == 'cn' and (sc == 'jp' or sc == 'en') then
        lower_key, lower_lang = 'sec', sc
    elseif (mc == 'jp' or mc == 'en') and sc == 'cn' then
        lower_key, lower_lang = 'main', mc
    else return nil end
    local cn_key = (lower_key == 'sec') and 'main' or 'sec'
    -- 双语下共享 ASS 通道会把两轨字号/位置重新绑在一起，必须让位给原生分轨通道。
    bilingual_preserve = true
    local lower_pos = PUSH_MAX                                       -- 英文/日文轨置底
    local cn_pos = clamp(lower_pos - o.pos_min_gap, POS_MIN, PUSH_MAX) -- 中文轨其上
    local lay = {}
    local lower_scale = lower_lang == 'jp'
        and clamp(o.dual_layout_scale, SCALE_MIN, SCALE_MAX) or nil
    lay[lower_key] = {pos = lower_pos, scale = lower_scale}
    lay[cn_key] = {pos = cn_pos, scale = nil}   -- nil = 不动中文轨缩放
    return lay
end

-- 全量应用。
--   dance=true, rebuild=true：字体/字号变化——需要推动目标轨解码器重建
--     （sub-font-size 无 UPDATE flag），并只触碰**真正需要变化**的轨道。
--     ⚠ 另一轨 or 无变化时绝不能 flink override：实测 mid-flink 会让目标轨
--     经历 重建→显示空白 ~0.3s（用户感知的"改了没反馈"），且会波及无辜轨道。
--   dance=true, rebuild=false：仅切换目标/复位——按需直接设目标值。
--   dance=false：文件加载阶段/pos、scale 变化——pos、scale 实测即时生效，
--     不碰 override，无闪烁。
local function apply_all(dance, rebuild)
    -- 对外 API：状态快照在任何属性回写之前发布（快照读的是 state 表，
    -- 不依赖 mpv 属性是否写完），保证订阅者拿到的是本次动作的意图。
    if publish_api_state then pcall(publish_api_state) end
    -- 位置：**只回写本脚本拥有（用户通过菜单设过）的轨**。
    -- 未拥有的保持 mpv 当前值（配置/默认），脚本不越权覆盖。
    -- 缩放同理（两轨独立、即时生效）。
    -- CN+JP 双语布局激活(layout)时，用布局值覆盖两轨（日轨置底+缩小，中轨其上）；
    -- 用户手动设位置/缩放即 layout=nil，回到下面的「拥有才回写」。
    local function apply_track_layout(key, pos_prop_, scale_prop_)
        local st = state[key]
        -- v1.0.9：内封定位 ASS 通道激活时，缩放全部折进 ASS Fontsize。
        -- 两轨 sub-scale 都归 1，避免 scale 模式（override != force）下
        -- 普通对白被「sub-scale × Fontsize」双叠加（真机 16px → 37px）。
        local neutral = ass_channel_active() and 1 or nil
        if barfit_active() then
            -- 黑边贴合优先：主轨贴下黑边(100)、次轨贴上黑边(0)，两轨同一限缩倍率
            write_prop(pos_prop_, key == 'main' and PUSH_MAX or POS_MIN)
            write_prop(scale_prop_, neutral or barfit.scale)
            return
        end
        local l = layout and layout[key]
        if l then
            write_prop(pos_prop_, l.pos)
            write_prop(scale_prop_, neutral or (l.scale ~= nil and l.scale or st.scale))
        else
            if st.pos_owned then write_prop(pos_prop_, st.pos) end
            write_prop(scale_prop_, neutral or st.scale)
        end
    end
    apply_track_layout('main', 'sub-pos', 'sub-scale')
    if has_secondary_track() then
        apply_track_layout('sec', 'secondary-sub-pos', 'secondary-sub-scale')
    end
    -- 共享属性：把字幕盒居中在黑条内（上下对称，故一条 margin 同时服务两轨）
    if barfit_active() then write_prop('sub-margin-y', barfit.margin_y) end

    -- 共享样式通道 = 目标轨的样式。v1.0.18 起字体不再切 force，这里记录
    -- sub-font 是否真的变了：变了且 override 无需切换时，要走两跳重建
    -- （schedule_font_rebuild），仅靠 OSD 微扰字体不生效（见该函数注释）。
    local font_before = mp.get_property('sub-font')
    local font_override_changed = apply_style_channel(cur())
    -- v1.0.18：生产 mpv.conf 的 sub-font 本身就是 Noto Sans CJK SC，选同一字体时
    -- sub-font 属性不变，但样式表 FontName= 覆盖仍新增/变更；只比较 sub-font 会
    -- 漏掉两跳重建，表现为「选字体后对白字体没变化」。
    local font_changed = mp.get_property('sub-font') ~= font_before
        or font_override_changed == true

    local t_final = wants_force(cur()) and 'force' or baseline_override()
    local o_final = wants_force(other()) and 'force'
        or (is_sec() and baseline.main_override or baseline.sec_override)

    if not dance then
        mp.set_property_native(override_prop(), t_final)
        mp.set_property_native(other_override_prop(), o_final)
        in_reset_window = false   -- 已按 state 重新应用，后续改动重新采纳
        return
    end

    if rebuild then
        -- 目标轨：override 模式需要切换（进入/退出 force）→ 延迟设一次，
        -- 这次取值变化触发的重建会读到新样式属性。已是目标模式时：
        -- scale/yes 基线 + 开启全样式覆盖 ⇒ 样式表 FontName 只在重建时生效，
        -- 用两跳重建补一次（schedule_font_rebuild，不经 force）；
        -- strip/force 基线与其余字号/描边/颜色改动仅用 OSD 微扰让
        -- configure_ass 重跑，0.2s 内生效且字幕流不中断（稳态零重建）。
        local t_now = mp.get_property(override_prop())
        if t_now ~= t_final then
            schedule_override(override_prop(), t_final)
        elseif font_changed and runtime.override_all
            and (t_now == 'scale' or t_now == 'yes') then
            schedule_font_rebuild(override_prop(), t_now)
        else
            nudge_reconfigure()
        end
        -- 另一轨：只在真正需要变化时才动
        local o_prop = other_override_prop()
        local o_now = mp.get_property(o_prop)
        if o_now ~= o_final then
            schedule_override(o_prop, o_final)
        end
    else
        mp.set_property_native(override_prop(), t_final)
        local o_prop = other_override_prop()
        local o_now = mp.get_property(o_prop)
        if o_now ~= o_final then
            schedule_override(o_prop, o_final)
        end
    end
end

--------------------------------------------------------------------
-- 上下黑边贴合（v1.0.7）
--
-- 为什么必须自己检测：示例视频 Dead-End...mkv 是 3840×2160，上下各 120px
-- 是**编码进画面**的黑条，osd-dimensions.mt/mb 实测为 0，mpv 的
-- sub-use-margins / sub-ass-force-margins 完全帮不上忙。只有读视频帧像素
-- 才知道黑条在哪。窗口 letterbox 黑边由 mpv 原生 margins 机制负责，这里不碰。
--
-- 怎么把字幕放进黑条（本机 2160p 实测标定）：
--   sub-pos=100 + sub-margin-y=34 ⇒ 字幕盒 y1858..2038，黑条从 y2040 开始，
--   字幕正好整条压在画面上。实测字幕盒高 181px ≈ sub-font-size(50) × 1.2
--   × (2160/720)=180px，因此可以用 sub-font-size 估算盒高而不必再截一次图。
--   ① scale = 黑条高×(1-pad) / 估算盒高 ⇒ 把字幕缩到黑条放得下；
--   ② sub-margin-y = (黑条高 - 缩后盒高)/2 / (帧高/720) ⇒ 居中在黑条内。
--   sub-margin-y 是共享属性且对上下对称生效，所以主轨 100 / 次轨 0 会分别
--   居中在下/上黑条内，互不遮挡画面内容。
-- ⚠ 带 \pos 的 explicit ASS 事件对 sub-pos/sub-scale 豁免，保持原位（mpv 硬边界）。
--------------------------------------------------------------------

local BAR_LUMA_R, BAR_LUMA_G, BAR_LUMA_B = 0.299, 0.587, 0.114
local BAR_LINE_GAP = 1.2

-- 逐行平均亮度 → 上下连续暗行厚度（占帧高比例）。
-- 守卫：中央区域必须明显亮于阈值，否则整帧暗场/淡入淡出会被误判成「全是黑边」。
local function detect_bars(img, dark_luma, step)
    if type(img) ~= 'table' or not img.data or not img.w or not img.h or img.h < 16 then
        return nil
    end
    local w, h, stride, data = img.w, img.h, img.stride or (img.w * 4), img.data
    step = math.max(1, math.floor(step or 8))
    local luma = {}
    for y = 0, h - 1 do
        local sum, n = 0, 0
        local base = y * stride + 1
        for x = 0, w - 1, step do
            local i = base + x * 4
            local bb, gg, rr = data:byte(i, i + 2)
            sum = sum + rr * BAR_LUMA_R + gg * BAR_LUMA_G + bb * BAR_LUMA_B
            n = n + 1
        end
        luma[y + 1] = n > 0 and (sum / n) or 0
    end
    local mid_sum, mid_n = 0, 0
    for y = math.floor(h * 0.4), math.ceil(h * 0.6) do
        mid_sum = mid_sum + luma[y + 1]; mid_n = mid_n + 1
    end
    if mid_n == 0 or mid_sum / mid_n < dark_luma * 2 then return nil end
    local top, bottom = 0, 0
    for y = 1, math.floor(h * 0.45) do
        if luma[y] <= dark_luma then top = y else break end
    end
    for y = h, math.ceil(h * 0.55), -1 do
        if luma[y] <= dark_luma then bottom = bottom + 1 else break end
    end
    return top / h, bottom / h
end

-- 由黑条比例算 per-file 覆盖层。纯计算，便于单测。
-- ass_unit_px（v1.0.9）：内封定位 ASS 时按原始 Fontsize/PlayResY 算出的
-- 「缩放=×1」字幕盒物理高度；缺省仍走 720p 等效估算。
local function compute_barfit(top_frac, bottom_frac, frame_h, font_size, unit_px)
    local min_bar = math.max(0, o.letterbox_min_bar or 0.03)
    if top_frac < min_bar or bottom_frac < min_bar then return nil end
    local pad = math.max(0, math.min(0.5, o.letterbox_pad or 0.10))
    -- 上下黑条不等高时取较薄的一侧，保证两条字幕都放得下
    local bar_frac = math.min(top_frac, bottom_frac)
    local usable_px = frame_h * bar_frac * (1 - pad)
    local unit = (unit_px and unit_px > 0) and unit_px
        or ((font_size > 0 and font_size or 38) * BAR_LINE_GAP * (frame_h / 720))
    if unit <= 0 then return nil end
    local scale = clamp(usable_px / unit, SCALE_MIN, SCALE_MAX)
    if scale > 1 then scale = 1 end   -- 黑条够宽时不放大字幕，只居中
    local box_px = unit * scale
    -- ⚠ sub-margin-y 是 INT 属性：真机实测 mp.set_property_native 传 2.4 会被
    --   mpv 静默忽略（属性仍停在命令行值 80），传整数才生效。必须四舍五入。
    local margin_y = math.max(0, math.floor(
        (frame_h * bar_frac - box_px) / 2 / (frame_h / 720) + 0.5))
    return {top = top_frac, bottom = bottom_frac, scale = scale, margin_y = margin_y}
end

-- 关闭贴合：还原共享的 sub-margin-y（它不在 reset-on-next-file 里，会跨文件泄漏）。
disable_barfit = function()
    barfit = nil
    if mp.get_property_number('sub-margin-y', -1) ~= baseline.margin_y then
        write_prop('sub-margin-y', baseline.margin_y)
        -- sub-margin-y 无 UPDATE flag：不触发 configure_ass 的话，关开关/手动让位
        -- 后画面上的字幕仍停在黑边里，要等 seek 才跳回默认位置。
        nudge_reconfigure()
    end
end

-- 检测一次并应用。检测依赖画面已渲染，故由 file-loaded 延迟触发 / 菜单手动触发。
refresh_barfit = function()
    if not runtime.bar_fit then
        disable_barfit()
        apply_all(false)
        return nil
    end
    local ok, img = pcall(mp.command_native, {'screenshot-raw', 'video'})
    if not ok or type(img) ~= 'table' then return nil end
    local top, bottom = detect_bars(img, o.letterbox_dark_luma or 20,
        o.letterbox_sample_step or 8)
    local fit = top and compute_barfit(top, bottom, img.h,
        baseline.size or mp.get_property_number('sub-font-size', 38),
        ass_unit_px(img.h))
    if not fit then
        if barfit then
            disable_barfit()
            apply_all(false)
        end
        return nil
    end
    -- v1.0.11：真机实测 sub-margin-y 在 ASS 下是**死通道**（改 22→100，
    -- \pos 字幕与普通对白像素都一字不差），所以内封 ASS 不能靠 margin_y
    -- 进黑边。改由 PlayResY 覆盖把对白锚点整体推进下黑边：
    --   盒底目标 = bar_top + (bar_h + 缩后盒高)/2
    --   ratio    = 盒底目标 / 原始锚点比例（ass_anchor_ratio）
    -- ratio 由 ass_y_ratio() 消费，Fontsize 同步补偿，字号不受影响。
    -- 外挂字幕仍走原来的 sub-margin-y 分支，两条路互不干扰。
    if ass_pos_shift_active() then
        local anchor = o.ass_anchor_ratio
        if type(anchor) ~= 'number' or anchor < 0.2 or anchor > 1.2 then
            anchor = 0.94
        end
        local unit = ass_unit_px(img.h)
            or ((baseline.size or mp.get_property_number('sub-font-size', 38))
                * BAR_LINE_GAP * (img.h / 720))
        local box_frac = unit * fit.scale / img.h
        local target = (1 - bottom) + (bottom + box_frac) / 2
        -- v1.0.12：整块盒（含上面几行）都必须留在视频内。盒顶不低于帧顶、
        -- 盒底留出一点余量给描边/下伸部，避免最下面一行被画面底边裁掉。
        target = clamp(target, box_frac, 1 - box_frac * 0.1)
        -- v1.0.15：反解结果同样受画面边界守护，极端黑边 / 改小 anchor 时
        -- 不会把 \pos 对白推出画面（原上限 2.0 是真机越界的另一条隐患）。
        fit.y_ratio = clamp(target / anchor, 0.5, y_ratio_limit())
        fit.anchor_target = target
    end
    barfit = fit
    apply_all(false)
    nudge_reconfigure()   -- sub-margin-y / sub-scale 无 UPDATE flag，需重跑 configure_ass
    -- v1.0.17：左上角报告已改走脚本私有 osd-overlay，空白微扰（show-text ' '）
    -- 清不到它，无需再像 show-text 时代那样补发报告。
    return fit
end

--------------------------------------------------------------------
-- 设置入口（全部作用于当前目标轨）
--------------------------------------------------------------------

local function flash(text)
    if publish_api_state then pcall(publish_api_state) end
    mp.commandv('show-text', text, 3000)
    -- 菜单开启了 keep_open：改完样式立即把 active/hint 刷新回菜单，
    -- 否则用户看不到「当前选中项」变化，会以为点击没生效。
    if refresh_menu then refresh_menu() end
end

local function describe()
    return string.format('%s：位置 %d%% · 缩放 ×%.2f', track_name(), cur().pos, cur().scale)
end

local function style_desc()
    local t = cur()
    local font = t.font or '原样'
    local size = t.size and string.format('%g', t.size) or '原样'
    local bold
    if t.bold == nil then bold = '原样'
    elseif t.bold then bold = '开'
    else bold = '关' end
    local outline = t.outline and string.format('%g', t.outline) or '原样'
    local ocolor = t.outline_color or '原样'
    local color = t.color or '原样'
    return string.format('%s：字体=%s · 字号=%s · 粗体=%s · 主色=%s · 描边=%s/%s',
        track_name(), font, size, bold, color, outline, ocolor)
end

-- 位置警告（图形字幕/override=no 时设置不生效）
local function position_warning()
    local kind = track_info()
    if kind == 'image' then
        return '图形字幕(PGS/VOBSUB)位置不可调'
    elseif not ass_override_ok() then
        return track_name() .. ' sub-ass-override=no 时位置不生效，请先选「修复」'
    end
    return nil
end

local function set_pos(v, quiet)
    layout = nil   -- 用户手动设位置 ⇒ 关闭本次文件的 CN+JP 自动布局
    single_style.released = true
    disable_barfit()  -- 用户手动调位置即让位，黑边贴合不再回写
    cur().pos = clamp(v, POS_MIN, POS_MAX)
    cur().pos_owned = true                       -- 用户显式设定 ⇒ 取得归属权
    local pushed = push_other_away(cur().pos)    -- 另一轨自动让位，避免重叠
    apply_all(false)
    -- v1.0.11：PlayResY 覆盖变化要推动 configure_ass 重跑，否则 \pos 字幕
    -- 会停在旧坐标系，用户又看到「点击下移没反应」。
    if ass_pos_shift_active() then nudge_reconfigure() end
    save_state()
    if not quiet then
        local w = position_warning()
        local text = describe()
        if pushed then
            text = text .. string.format('（%s已避让至 %d%%）',
                is_sec() and '主字幕' or '次字幕', pushed)
        end
        -- 位移通道开启后 \pos 字幕会跟着动，明确回显比例；关掉时明说
        -- 「保持原位」，避免再次被当成点击无效。
        if ass_pos_shift_active() then
            local ratio = ass_y_ratio()
            text = text .. string.format('（内封 \\pos 定位字幕同步位移 ×%.3f）', ratio)
            -- v1.0.15：到达画面边界上限后继续点「下移」，要明确说明是主动
            -- 保护而不是「点击没反应」（v1.0.10 的老报障）。
            local base_pos = is_sec() and (o.sec_pos_default or 0)
                or (o.pos_default or 100)
            if cur().pos > base_pos and ratio >= y_ratio_limit() - 0.0005 then
                text = text .. ' ⚠ 已到画面边界：再下移会让字幕落到视频外，位移已停在上限'
            end
        elseif ass_channel_active() then
            text = text .. ' ⚠ 内封 \\pos 定位字幕保持原位（请开启「定位字幕可下移」）'
        end
        flash(w and (text .. ' ⚠ ' .. w) or text)
    end
end

local function set_scale(v, quiet)
    layout = nil   -- 用户手动设缩放 ⇒ 关闭本次文件的 CN+JP 自动布局
    single_style.released = true
    disable_barfit()  -- 用户手动调缩放即让位，黑边贴合不再回写
    cur().scale = clamp(v, SCALE_MIN, SCALE_MAX)
    -- v1.0.9：内封定位 ASS 的缩放靠 sub-ass-style-overrides/Fontsize 与
    -- sub-font-size 落地，两者都没有 UPDATE flag，必须推动 configure_ass 重跑。
    if ass_channel_active() then apply_all(true, true) else apply_all(false) end
    save_state()
    if not quiet then
        local text = describe()
        if ass_channel_active() then
            local ov = ass_fontsize_override(cur())
            text = text .. (ov and ('（定位字幕 ' .. ov .. '）')
                or '（定位字幕保持原始字号）')
        end
        flash(text)
    end
end

local function size_label(v)
    for _, p in ipairs(SIZE_PRESETS) do
        if math.abs(p.size - v) < 0.001 then return p.label end
    end
    return nil
end

local function set_font(v, quiet)
    cur().font = v
    cur().auto = false
    runtime.style_list_apply_eager(apply_all, true, true)
    save_state()
    if not quiet then
        local text = track_name() .. (v and ('字体：' .. v) or '字体：恢复字幕原样')
        if v and track_info() == 'ass' then
            text = text .. '（对白幕将按 sub-* 配色，signs 不受影响）'
        end
        flash(text)
    end
end

local function set_size(v, quiet)
    cur().size = v
    cur().auto = false
    runtime.style_list_apply_eager(apply_all, true, true)
    save_state()
    if not quiet then
        if v then
            local label = size_label(v)
            local text = string.format('%s字号：%s（720p 等效 %gpx）',
                track_name(), label or tostring(v), v)
            if track_info() == 'ass' then
                text = text .. ' ⚠ 对白幕改按 sub-* 配色渲染（signs 不受影响）'
            end
            flash(text)
        else
            flash(track_name() .. '字号：恢复字幕原样')
        end
    end
end

local function set_bold(v, quiet)
    cur().bold = v
    cur().auto = false
    runtime.style_list_apply_eager(apply_all, true)
    save_state()
    if not quiet then
        local what
        if v == nil then what = '恢复字幕原样'
        elseif v then what = '加粗'
        else what = '常规' end
        flash(track_name() .. '粗体：' .. what)
    end
end

local function set_color(c, quiet)
    cur().color = c
    cur().auto = false
    runtime.style_list_apply_eager(apply_all, true, true)
    save_state()
    if not quiet then
        local label = c
        if c ~= nil then
            for _, p in ipairs(COLOR_PRESETS) do
                if p.color:lower() == c:lower() then label = p.label .. '(' .. c .. ')' break end
            end
        end
        flash(track_name() .. (c ~= nil and ('主颜色：' .. tostring(label))
            or '主颜色：恢复字幕原样'))
    end
end

local function set_outline(v, quiet)
    cur().outline = v
    cur().auto = false
    runtime.style_list_apply_eager(apply_all, true, true)
    save_state()
    if not quiet then
        local label
        if v ~= nil then
            for _, p in ipairs(OUTLINE_PRESETS) do
                if math.abs(p.size - v) < 0.001 then label = p.label break end
            end
        end
        flash(track_name() .. (v ~= nil
            and string.format('描边：%s（%g）', label or tostring(v), v)
            or '描边：恢复字幕原样'))
    end
end

local function set_outline_color(c, quiet)
    cur().outline_color = c
    cur().auto = false
    runtime.style_list_apply_eager(apply_all, true, true)
    save_state()
    if not quiet then
        local label = c
        if c ~= nil then
            for _, p in ipairs(OUTLINE_COLOR_PRESETS) do
                if p.color:lower() == c:lower() then label = p.label .. '(' .. c .. ')' break end
            end
        end
        flash(track_name() .. (c ~= nil and ('描边颜色：' .. tostring(label))
            or '描边颜色：恢复字幕原样'))
    end
end

-- 切换编辑目标轨道（样式通道随之迁移）
local function switch_target(name, quiet)
    if name ~= 'main' and name ~= 'sec' then return end
    if name == 'sec' and not has_secondary_track() then
        if not quiet then flash('未检测到次字幕轨，目标保持主字幕') end
        return
    end
    if name == state.target then
        if not quiet then flash('编辑目标已是' .. (name == 'sec' and '次字幕' or '主字幕')) end
        return
    end
    local from = cur()
    state.target = name
    -- v1.0.12：自动适配（彩色检测自动套用 / 黑边字号贴合）的样式属于「当前这条
    -- 字幕」，只是借目标轨落地；sub-font / sub-font-size / Fontsize 本来就是
    -- 解码器级共享值。切换编辑目标时若另一轨没有用户手动样式，不能把它打回
    -- baseline 默认值，否则用户看到「字体恢复默认了」。
    if from.auto then
        local empty = true
        for _, k in ipairs({'font', 'size', 'bold', 'color', 'outline',
                            'outline_color'}) do
            if cur()[k] ~= nil then empty = false; break end
        end
        if empty then
            for _, k in ipairs({'font', 'size', 'bold', 'color', 'outline',
                                'outline_color'}) do
                cur()[k] = from[k]
            end
            cur().auto = true
        end
    end
    apply_all(true, false)
    save_state()
    if not quiet then flash('编辑目标 → ' .. track_name() .. '（' .. style_desc() .. '）') end
end

-- 快捷预设
local function set_style_preset(name, quiet)
    if name == 'big-bold' then
        local max_size = 0
        for _, p in ipairs(SIZE_PRESETS) do
            if p.size > max_size then max_size = p.size end
        end
        cur().size = #SIZE_PRESETS > 0 and max_size or nil
        cur().bold = true
        cur().auto = false
        apply_all(true, true)
        save_state()
        if not quiet then
            flash(string.format('预设：%s 大字号%s + 加粗', track_name(),
                #SIZE_PRESETS > 0 and ('（' .. size_label(max_size) .. '）') or ''))
        end
    elseif name == 'original' then
        local t = cur()
        t.font, t.size, t.bold = nil, nil, nil
        t.auto = false
        apply_all(true, true)
        save_state()
        if not quiet then flash('样式预设：' .. track_name() .. '全部恢复字幕原样') end
    elseif name == 'sync-other' then
        -- 把目标轨的样式复制给另一轨（两轨一致 ⇒ 一起生效）
        local t = cur()
        other().font, other().size, other().bold = t.font, t.size, t.bold
        t.auto = false
        other().auto = false
        apply_all(true, true)
        save_state()
        if not quiet then flash('样式已同步到' .. (is_sec() and '主字幕' or '次字幕')) end
    end
end

local function reset_style()
    layout = nil
    single_style.released = true
    disable_barfit()   -- 恢复默认也要还原 sub-margin-y，别把黑边贴合带到下一个文件
    state.main = new_track(o.pos_default)
    state.sec = new_track(o.sec_pos_default)
    -- 「恢复默认」是用户显式动作 ⇒ 位置按 mpv 默认值回写并取得归属权
    state.main.pos_owned = true
    state.sec.pos_owned = true
    state.target = 'main'
    apply_all(true, true)
    save_state()
    -- v1.0.18：用户点「恢复默认」= 当前文件样式全原样；不再在 inspect_delay 后
    -- 自动重检并套回黑白预设。作废旧检测链并标记本文件保持原样；
    -- 换文件（file-loaded）或手动「重新检测字幕样式」时恢复自动检测。
    inspect_gen = inspect_gen + 1
    inspect_done = true
    runtime.reset_original = true
    flash('已恢复默认（主/次位置已避让 · 缩放 ×1.00 · 样式全原样）')
end

local function fix_override()
    local prop = override_prop()
    mp.set_property_native(prop, 'scale')
    -- 同步基线，否则「恢复原样」会把用户刚做的修复又退回旧值
    if is_sec() then baseline.sec_override = 'scale' else baseline.main_override = 'scale' end
    apply_all(true, true)
    flash(track_name() .. ' sub-ass-override 已设为 scale（位置/样式覆盖生效）')
end

--------------------------------------------------------------------
-- 本机字体枚举（字体选择器数据源）
-- 纯 Lua sfnt/TTC **区间读取**解析 name 表族名 + cmap 检测中文字形（U+4E2D）。
-- 要点（本机实测 + 源码核对）：
--   * TTC 内各字体的表目录偏移是**相对文件头的绝对偏移**，不是相对该字体基址；
--   * 只读 表目录 + name 表 + cmap 表区间，不整文件读（本机 223 个字体 719MB，
--     实测枚举约 0.5s；LuaJIT 比 Python 慢，故做懒加载 + 磁盘缓存）；
--   * 族名取 nameID 16（Typographic Family）优先于 1；
--   * 图标字体（Material Icons / uosc 等）对字幕无意义，按名字关键字过滤；
--   * @ 开头的是竖排变体，跳过。
--------------------------------------------------------------------

local FONT_CACHE_PATH = '~~/uosc-subtitle-style-fonts.json'
local ICON_FONT_MARKERS = {'icon', 'material', 'mdl2', 'uosc', 'modernx', 'wingding', 'webding'}
local CJK_PROBE_CODEPOINT = 0x4E2D  -- 「中」

local function ru16(d, o)
    local a, b = d:byte(o, o + 1)
    if not a or not b then return nil end
    return a * 256 + b
end

local function ru32(d, o)
    local a, b, c, e = d:byte(o, o + 3)
    if not a or not b or not c or not e then return nil end
    return ((a * 256 + b) * 256 + c) * 256 + e
end

local function utf16be_to_utf8(s)
    local out, n, i = {}, #s, 1
    while i + 1 <= n do
        local code = s:byte(i) * 256 + s:byte(i + 1)
        i = i + 2
        if code >= 0xD800 and code <= 0xDBFF and i + 1 <= n then
            local lo = s:byte(i) * 256 + s:byte(i + 1)
            if lo >= 0xDC00 and lo <= 0xDFFF then
                code = 0x10000 + (code - 0xD800) * 0x400 + (lo - 0xDC00)
                i = i + 2
            end
        end
        if code < 0x80 then
            out[#out + 1] = string.char(code)
        elseif code < 0x800 then
            out[#out + 1] = string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40)
        elseif code < 0x10000 then
            out[#out + 1] = string.char(0xE0 + math.floor(code / 0x1000),
                                        0x80 + math.floor(code / 0x40) % 0x40,
                                        0x80 + code % 0x40)
        else
            out[#out + 1] = string.char(0xF0 + math.floor(code / 0x40000),
                                        0x80 + math.floor(code / 0x1000) % 0x40,
                                        0x80 + math.floor(code / 0x40) % 0x40,
                                        0x80 + code % 0x40)
        end
    end
    return table.concat(out)
end

-- name 表 → 最佳族名（nameID 16 优先于 1，Windows/Unicode 平台优先）
local function parse_name_table(nt)
    local count = ru16(nt, 3)
    local storage = ru16(nt, 5)
    if not count or not storage or count > 512 then return nil end
    local best, best_score = nil, -1
    for i = 0, count - 1 do
        local rec = 7 + i * 12
        local pid = ru16(nt, rec)
        local nid = ru16(nt, rec + 6)
        local len = ru16(nt, rec + 8)
        local off = ru16(nt, rec + 10)
        if nid == 16 or nid == 1 then
            local raw = nt:sub(storage + 1 + off, storage + off + (len or 0))
            local name
            if pid == 3 or pid == 0 then
                name = utf16be_to_utf8(raw)
            else
                name = raw
            end
            name = name:gsub('^%s+', ''):gsub('%s+$', '')
            if name ~= '' then
                local score = (nid == 16 and 20 or 10) + ((pid == 3 or pid == 0) and 2 or 0)
                if score > best_score then best, best_score = name, score end
            end
        end
    end
    return best
end

-- ⚠ 解析子表必须带子表在 cmap 表内的偏移 so（0-based）。
-- 教训：初版固定从 cmap 表开头读，msyh 的 format 4 子表在 off=28，全部漏检。
local function cmap_f4_has(t, so, c)
    local seg = ru16(t, so + 7)          -- segCountX2
    if not seg or seg == 0 then return false end
    seg = seg / 2
    local endc_base = so + 15            -- endCode[0] 的 Lua 下标
    for i = 0, seg - 1 do
        local endc = ru16(t, endc_base + i * 2)
        if endc and c <= endc then
            local start = ru16(t, endc_base + seg * 2 + 2 + i * 2)
            if start and c >= start then return true end
            return false
        end
    end
    return false
end

local function cmap_f12_has(t, so, c)
    local n = ru32(t, so + 13)           -- nGroups
    if not n or n > 65536 then return false end
    for i = 0, n - 1 do
        local rec = so + 17 + i * 12
        local start = ru32(t, rec)
        local endc = ru32(t, rec + 4)
        if start and endc and c >= start and c <= endc then return true end
    end
    return false
end

local function cmap_supports(ct, cp)
    local count = ru16(ct, 3)
    if not count or count > 100 then return false end
    for i = 0, count - 1 do
        local rec = 5 + i * 8
        local pid = ru16(ct, rec)
        local off = ru32(ct, rec + 4)
        if off and (pid == 3 or pid == 0) then
            local fmt = ru16(ct, off + 1)
            if fmt == 12 then
                if cmap_f12_has(ct, off, cp) then return true end
            elseif fmt == 4 then
                if cmap_f4_has(ct, off, cp) then return true end
            end
        end
    end
    return false
end

-- 解析一个 sfnt 字体（base 为文件内偏移；TTC 传各字体基址）。
-- 返回 family, cjk
local function parse_font_at(f, base)
    f:seek('set', base)
    local head = f:read(12)
    if not head or #head < 12 then return nil end
    local tag = head:sub(1, 4)
    if tag ~= '\0\1\0\0' and tag ~= 'OTTO' and tag ~= 'true' then return nil end
    local num = ru16(head, 5)
    if not num or num == 0 or num > 64 then return nil end
    f:seek('set', base + 12)
    local dir = f:read(16 * num)
    if not dir or #dir < 16 * num then return nil end
    local name_off, name_len, cmap_off, cmap_len
    for i = 0, num - 1 do
        local rec = 1 + i * 16
        local t = dir:sub(rec, rec + 3)
        if t == 'name' then
            name_off, name_len = ru32(dir, rec + 8), ru32(dir, rec + 12)
        elseif t == 'cmap' then
            cmap_off, cmap_len = ru32(dir, rec + 8), ru32(dir, rec + 12)
        end
    end
    if not name_off then return nil end
    f:seek('set', name_off)   -- TTC 表偏移为绝对偏移（普通 TTF base=0 同理）
    local nt = f:read(math.min(name_len or 0, 65536))
    if not nt or #nt < 6 then return nil end
    local family = parse_name_table(nt)
    if not family then return nil end
    local cjk = false
    if cmap_off then
        f:seek('set', cmap_off)
        local ct = f:read(math.min(cmap_len or 0, 4 * 1024 * 1024))
        if ct and #ct >= 4 then cjk = cmap_supports(ct, CJK_PROBE_CODEPOINT) end
    end
    return family, cjk
end

local function font_dirs()
    local dirs = {}
    local function add(p)
        if p and p ~= '' then dirs[#dirs + 1] = p end
    end
    local cfg = mp.command_native({'expand-path', '~~/fonts'})
    add(cfg)
    local windir = os.getenv('WINDIR') or os.getenv('SYSTEMROOT')
    if windir then add((windir:gsub('\\', '/')) .. '/Fonts') end
    local localappdata = os.getenv('LOCALAPPDATA')
    if localappdata then
        add((localappdata:gsub('\\', '/')) .. '/Microsoft/Windows/Fonts')
    end
    -- 非 Windows 的常见位置
    add('/usr/share/fonts')
    add('/usr/local/share/fonts')
    local home = os.getenv('HOME')
    if home then
        add(home .. '/.fonts')
        add(home .. '/.local/share/fonts')
    end
    return dirs
end

local function font_files()
    local files = {}
    for _, d in ipairs(font_dirs()) do
        local ok, entries = pcall(utils.readdir, d)
        if ok and entries then
            for _, e in ipairs(entries) do
                local name = type(e) == 'table' and (e.name or e[1]) or e
                if type(name) == 'string' then
                    local lower = name:lower()
                    if lower:match('%.ttf$') or lower:match('%.otf$') or lower:match('%.ttc$') then
                        files[#files + 1] = d .. '/' .. name
                    end
                end
            end
        end
    end
    return files
end

local function dirs_signature(files)
    local total = 0
    for _, p in ipairs(files) do
        local f = io.open(p, 'rb')
        if f then
            local size = f:seek('end')
            f:close()
            total = total + (size or 0)
        end
    end
    return string.format('%d:%d', #files, total)
end

local function load_font_cache(sig)
    local path = mp.command_native({'expand-path', FONT_CACHE_PATH})
    if not path then return nil end
    local f = io.open(path, 'rb')
    if not f then return nil end
    local content = f:read('*a')
    f:close()
    local ok, data = pcall(utils.parse_json, content or '')
    if ok and type(data) == 'table' and data.sig == sig
        and type(data.fonts) == 'table' and type(data.cjk) == 'table' then
        return data
    end
    return nil
end

local function save_font_cache(data)
    if not o.persist then return end
    local path = mp.command_native({'expand-path', FONT_CACHE_PATH})
    if not path then return end
    local f = io.open(path, 'wb')
    if not f then return end
    f:write(utils.format_json(data))
    f:close()
end

local font_cache = nil   -- 懒加载：首次打开字体选择器时才枚举

local function enumerate_fonts(force)
    local files = font_files()
    local sig = dirs_signature(files)
    if not force then
        local cached = load_font_cache(sig)
        if cached then return cached end
    end

    local seen, cjk_seen = {}, {}
    local fonts, cjk = {}, {}
    for _, p in ipairs(files) do
        local f = io.open(p, 'rb')
        if f then
            local head = f:read(12)
            local bases = {0}
            if head and head:sub(1, 4) == 'ttcf' then
                local num = ru32(head, 9)
                if num and num > 0 and num <= 12 then
                    bases = {}
                    f:seek('set', 12)
                    local raw = f:read(4 * num)
                    if raw then
                        for i = 0, num - 1 do
                            local off = ru32(raw, 1 + i * 4)
                            if off then bases[#bases + 1] = off end
                        end
                    end
                    if #bases == 0 then bases = {0} end
                end
            end
            for _, base in ipairs(bases) do
                local family, has_cjk = parse_font_at(f, base)
                if family and family ~= '' and not family:match('^@') then
                    local lower = family:lower()
                    local is_icon = false
                    for _, m in ipairs(ICON_FONT_MARKERS) do
                        if lower:find(m, 1, true) then is_icon = true; break end
                    end
                    if not is_icon then
                        if not seen[family] then
                            seen[family] = true
                            fonts[#fonts + 1] = family
                        end
                        if has_cjk and not cjk_seen[family] then
                            cjk_seen[family] = true
                            cjk[#cjk + 1] = family
                        end
                    end
                end
            end
            f:close()
        end
    end
    table.sort(fonts)
    table.sort(cjk)
    local data = {sig = sig, fonts = fonts, cjk = cjk}
    save_font_cache(data)
    return data
end

local function font_data()
    if not font_cache then font_cache = enumerate_fonts(false) end
    return font_cache
end


--------------------------------------------------------------------
-- 预设样式（可修改 + 缓存）与字幕样式检测
--------------------------------------------------------------------

local PRESET_PATH = '~~/uosc-subtitle-style-preset.json'

local function preset_from_options()
    return {
        enabled = o.preset_enabled and true or false,
        only_colored = o.preset_only_colored and true or false,
        skip_dual = o.preset_skip_dual and true or false,
        color = o.preset_color,
        outline_color = o.preset_outline_color,
        outline = o.preset_outline,
        font = (o.preset_font ~= '' and o.preset_font) or nil,
        size = (o.preset_size > 0 and o.preset_size) or nil,
        bold = (o.preset_bold == 'on' and true) or (o.preset_bold == 'off' and false) or nil,
        single_spacing = 'native',
    }
end

preset = preset_from_options()
local preset_factory = preset_from_options()

-- 前向声明：全轨枚举 / 标准黑白判定的实现放在后面的「样式检测」区，
-- 但 needs_preset（预设区）要先引用；Lua 局部变量作用域从声明之后才开始，
-- 不占位会解析成全局 nil（踩过：attempt to call global 'current_internal_id'）。
local current_internal_id, is_standard_black_white

-- 判定「需要转成黑白样式」：
--   only_colored=false → 一律套用；
--   彩色字幕 → 套用；
--   灰色字幕（饱和度为 0 但既不是白也不是黑，如 Netflix 内封 ASS 的 #8B8B8B）→ 也套用；
--   v1.0.8：内封字幕轨除「标准白字黑边」外一律套用 —— 不再依赖单一颜色判据，
--   任何没落进「彩色 / 灰阶」窄区间的内封配色也不会被漏掉。
--   外挂字幕仍走上面的颜色判据（其样式来自文件解析，用户往往有意保留配色）。
local function needs_preset(info)
    if not preset.only_colored then return true end
    if info.colored then return true end
    if runtime.include_gray and is_gray_hex(info.color) then return true end
    -- v1.0.18：白字 + 非近黑描边（如深灰紫 #4A4243）不算标准黑白；内外挂都转黑白。
    if is_white_with_nonblack_outline(info) then return true end
    if o.preset_all_internal and current_internal_id()
        and not is_standard_black_white(info) then
        return true
    end
    return false
end

local function load_preset()
    local path = mp.command_native({'expand-path', PRESET_PATH})
    if not path then return end
    local f = io.open(path, 'rb')
    if not f then return end
    local content = f:read('*a')
    f:close()
    local ok, data = pcall(utils.parse_json, content or '')
    if not ok or type(data) ~= 'table' then return end
    if type(data.enabled) == 'boolean' then preset.enabled = data.enabled end
    if type(data.only_colored) == 'boolean' then preset.only_colored = data.only_colored end
    if type(data.skip_dual) == 'boolean' then preset.skip_dual = data.skip_dual end
    if type(data.color) == 'string' then preset.color = data.color end
    if type(data.outline_color) == 'string' then preset.outline_color = data.outline_color end
    if type(data.outline) == 'number' then preset.outline = data.outline end
    if type(data.font) == 'string' and data.font ~= '' then preset.font = data.font end
    if type(data.size) == 'number' and data.size > 0 then preset.size = data.size end
    if type(data.bold) == 'boolean' then preset.bold = data.bold end
    if data.single_spacing == 'legacy' or data.single_spacing == 'native' then
        preset.single_spacing = data.single_spacing
    end
end

local function save_preset()
    local path = mp.command_native({'expand-path', PRESET_PATH})
    if not path then return end
    local f = io.open(path, 'wb')
    if not f then return end
    f:write(utils.format_json(preset))
    f:close()
end

-- ASS 颜色 &HAABBGGRR → #RRGGBB（⚠ 多捕获的 string.match 返回多个值，不是表）
local function ass_color_to_hex(s)
    local aa, bb, gg, rr = tostring(s or ''):match('^&H(%x%x)(%x%x)(%x%x)(%x%x)$')
    if not rr then return nil end
    return '#' .. rr:upper() .. gg:upper() .. bb:upper()
end

-- 解析 ASS 文件：样式（字体/字号/主色/描边色）+ 内封字体（[Fonts] 段）
local function parse_ass_file(path)
    local f = io.open(path, 'rb')
    if not f then return nil end
    local txt = f:read('*a') or ''
    f:close()
    if #txt == 0 then return nil end
    local info = {embedded_fonts = {}}
    -- 内封字体：[Fonts] 段里每段以 fontname: 开头
    local fonts_sec = txt:match('%[Fonts%](.-)%[Events%]') or txt:match('%[Fonts%](.*)$')
    if fonts_sec then
        for name in fonts_sec:gmatch('fontname:%s*([^\r\n]+)') do
            info.embedded_fonts[#info.embedded_fonts + 1] = name
        end
    end
    -- 样式：优先名为 Default 的，否则第一条
    for line in (txt .. '\n'):gmatch('([^\n]*)\n') do
        local body = line:match('^Style:%s*(.*)$')
        if body then
            local fld = {}
            for v in (body .. ','):gmatch('([^,]*),') do fld[#fld + 1] = v end
            local cand = {
                name = fld[1], font = fld[2], size = tonumber(fld[3] or ''),
                color = ass_color_to_hex(fld[4]),
                outline_color = ass_color_to_hex(fld[6]),
            }
            if fld[1] == 'Default' then info.style = cand break end
            if not info.style then info.style = cand end
        end
    end
    return info
end

-- 当前目标轨的字幕文件路径（仅外挂轨有）
local function current_sub_path()
    local tl = mp.get_property_native('track-list') or {}
    local want = is_sec() and mp.get_property_number('secondary-sid', -1)
        or mp.get_property_number('sid', -1)
    for _, t in ipairs(tl) do
        if t.type == 'sub' and t.id == want and t.external then
            return t['external-filename']
        end
    end
    return nil
end

-- 是否「彩色」：饱和度 max-min(RGB) ≥ 阈值（前向声明，sample_rendered_colors 先引用）
local is_colored_hex

-- 像素采样：暂停后取「含字幕」与「纯视频」两帧做差分，统计字幕像素颜色。
-- 用于内封字幕（无法读取文件内容）时判断配色。
local function sample_rendered_colors()
    local function raw(kind)
        local ok, img = pcall(mp.command_native, {'screenshot-raw', kind})
        if ok and type(img) == 'table' and img.data then return img end
    end
    local a, b = raw('subtitles'), raw('video')
    if not a or not b or a.w ~= b.w or a.h ~= b.h then return nil end
    local counts, total = {}, 0
    for y = 0, a.h - 1, 2 do
        for x = 0, a.w - 1, 2 do
            local i = y * a.stride + x * 4 + 1
            local bb, gg, rr = a.data:byte(i, i + 2)
            local j = y * b.stride + x * 4 + 1
            local bb2, gg2, rr2 = b.data:byte(j, j + 2)
            if math.abs(bb - bb2) + math.abs(gg - gg2) + math.abs(rr - rr2) > 60 then
                total = total + 1
                local k = string.format('%02X%02X%02X', rr, gg, bb)
                counts[k] = (counts[k] or 0) + 1
            end
        end
    end
    if total == 0 then return nil end
    local arr = {}
    for k, v in pairs(counts) do arr[#arr + 1] = {k = '#' .. k, v = v} end
    table.sort(arr, function(p, q) return p.v > q.v end)
    -- 主色 = 出现最多的「亮色」；描边色 = 出现最多的「暗色」（亮度 < 100，与主色
    -- 阈值无缝衔接——v1.0.18 修：旧阈值 < 60 与主色 ≥ 100 之间存在 60~100 缝档，
    -- 白字 + 深灰紫描边 #4A4243（亮度 69）描边完全采不到，被误判成标准白字黑边）；
    -- accent = 出现最多的「高饱和」色（彩字或彩色描边都归它）
    local color, outline, accent, outline_from_accent
    for _, it in ipairs(arr) do
        local rr, gg, bb = it.k:match('^#(%x%x)(%x%x)(%x%x)$')
        if rr then
            local r2, g2, b2 = tonumber(rr, 16), tonumber(gg, 16), tonumber(bb, 16)
            local lum = (r2 + g2 + b2) / 3
            if not color and lum >= 100 then color = it.k end
            if not outline and lum < 100 then outline = it.k end
            if not accent and (math.max(r2, g2, b2) - math.min(r2, g2, b2)) >= o.colored_threshold then
                accent = it
            end
        end
    end
    -- 没有暗色描边、但存在高饱和色且不是主色本身时，把它当描边色报告（如紫描边白字）
    if not outline and accent and accent.k ~= color then
        outline = accent.k
        outline_from_accent = true   -- 该描边色由 accent 派生，其饱和度不可单独采信（防 fringe 误判）
    end
    -- 彩色判定（与文件解析路径 is_colored_hex 对齐，另补内封专用规则）：
    --   ① 主色饱和 = 彩字；② 「真实暗描边」饱和 = 深色饱和描边；
    --   ③ 存在非主色的高饱和元素（accent≠主色）且占比 ≥ colored_outline_min = 白字+彩描边。
    -- 彩描边是细线、占比常不足 2%（实测 06.mkv 粉描边 #ED74CF 仅 ~0.87%，旧 2% 阈值漏判），
    -- 故对细描边走更低的专用阈值；差分已剔除背景，计数里只剩字幕像素，≥0.5% 的单幅 saturated
    -- 基本即 deliberate 彩色元素，而非抗锯齿 fringe 的零星像素。
    local accent_frac = accent and (accent.v / total) or 0
    local colored = is_colored_hex(color)
        or (not outline_from_accent and is_colored_hex(outline))
        or (accent ~= nil and accent.k ~= color
            and accent_frac >= (o.colored_outline_min or 0.005))
    return {color = color, outline_color = outline, accent = accent and accent.k,
            outline_from_accent = outline_from_accent,
            total = total, colored = colored}
end

is_colored_hex = function(hex)
    local rr, gg, bb = tostring(hex or ''):match('^#(%x%x)(%x%x)(%x%x)$')
    if not rr then return false end
    rr, gg, bb = tonumber(rr, 16), tonumber(gg, 16), tonumber(bb, 16)
    return (math.max(rr, gg, bb) - math.min(rr, gg, bb)) >= o.colored_threshold
end

--------------------------------------------------------------------
-- v1.0.8「所有的内封字幕都要被检查」
--   track-list 里 type='sub' 且 external=false 的轨全部纳入检查范围；
--   当前目标轨若是内封轨，也返回其 id，用于按轨记录「已检查」状态。
--------------------------------------------------------------------
local function internal_subtitle_tracks()
    local out = {}
    local tl = mp.get_property_native('track-list') or {}
    for _, t in ipairs(tl) do
        if t.type == 'sub' and not t.external and t.id ~= nil then
            out[#out + 1] = t
        end
    end
    table.sort(out, function(a, b) return (a.id or 0) < (b.id or 0) end)
    return out
end

current_internal_id = function()
    local want = is_sec() and mp.get_property_number('secondary-sid', -1)
        or mp.get_property_number('sid', -1)
    if not want or want < 1 then return nil end
    for _, t in ipairs(internal_subtitle_tracks()) do
        if t.id == want then return want end
    end
    return nil
end

-- 「已经是标准白字黑边」是唯一保留原样的内封例外：
--   非彩色 + 主色接近纯白（各通道 ≥235）+ 描边接近纯黑（平均通道 ≤48）。
--   灰色 #8B8B8B、浅灰 #EAEAEA、白字 + 深灰紫描边 #4A4243（Fool Night 对白）
--   都不属于此例外。描边未采到（nil）时只按主色判定，避免误伤无描边白字。
--   彩色描边（如紫 #481081）已由 info.colored 拦下。
is_standard_black_white = function(info)
    if not info or info.colored then return false end
    local rr, gg, bb = tostring(info.color or ''):match('^#(%x%x)(%x%x)(%x%x)$')
    if not rr then return false end
    local r2, g2, b2 = tonumber(rr, 16), tonumber(gg, 16), tonumber(bb, 16)
    if math.min(r2, g2, b2) < 235 then return false end
    -- 由 accent 派生的 outline 只是零星抗锯齿 fringe（如白字 + 0.33% 粉边），
    -- 不是真实描边，不能拿来判「近黑描边」（T46b fringe 守卫）。
    if info.outline_color ~= nil and not info.outline_from_accent then
        local orr, ogg, obb = tostring(info.outline_color):match('^#(%x%x)(%x%x)(%x%x)$')
        if not orr then return false end
        local or2, og2, ob2 = tonumber(orr, 16), tonumber(ogg, 16), tonumber(obb, 16)
        if (or2 + og2 + ob2) / 3 > 48 then return false end
    end
    return true
end

-- v1.0.18：白字 + 非近黑描边 = 非标准黑白。内封（像素采样/解析）与外挂 ASS 都适用；
-- 只认「主色近纯白」这一窄条件，不扩大原有彩色 / 灰色判据（非白非彩的深色主色
-- 仍按旧规则保持原样，见 T28）。描边缺失时不触发。
is_white_with_nonblack_outline = function(info)
    if not info or info.colored then return false end
    local rr, gg, bb = tostring(info.color or ''):match('^#(%x%x)(%x%x)(%x%x)$')
    if not rr then return false end
    local r2, g2, b2 = tonumber(rr, 16), tonumber(gg, 16), tonumber(bb, 16)
    if math.min(r2, g2, b2) < 235 then return false end
    if info.outline_from_accent then return false end
    local orr, ogg, obb = tostring(info.outline_color or ''):match('^#(%x%x)(%x%x)(%x%x)$')
    if not orr then return false end
    local or2, og2, ob2 = tonumber(orr, 16), tonumber(ogg, 16), tonumber(obb, 16)
    return (or2 + og2 + ob2) / 3 > 48
end

-- 综合检测：优先解析外挂文件（精确），否则像素采样（内封可用）
local function inspect_style()
    local info = {source = nil}
    local path = current_sub_path()
    if path then
        local parsed = parse_ass_file(path)
        if parsed and parsed.style then
            info.source = 'file'
            info.font = parsed.style.font
            info.size = parsed.style.size
            info.color = parsed.style.color
            info.outline_color = parsed.style.outline_color
            info.embedded_fonts = parsed.embedded_fonts or {}
        end
    end
    if not info.color then
        -- 内封字幕：像素采样（要求字幕正在显示、且未处于我们的 force 配色）
        local txt = mp.get_property('sub-text') or ''
        if txt ~= '' and not wants_force(cur()) then
            -- v1.0.17：淡入/淡出中的事件不采样，本轮按「字幕未就绪」处理，
            -- 由 run_inspect 排重试等下一轮；连跳上限内不消耗重试额度。
            local ass = mp.get_property('sub-text-ass') or ''
            if fad_skip_count < INSPECT_FAD_SKIP_MAX
                and (ass:find('\\fad(', 1, true) or ass:find('\\fade(', 1, true)) then
                fad_skip_count = fad_skip_count + 1
                return {source = 'pixels', transition = true}
            end
            local s = sample_rendered_colors()
            if s then
                info.source = 'pixels'
                info.color = s.color
                info.outline_color = s.outline_color
                info.outline_from_accent = s.outline_from_accent
                info.accent = s.accent
                info.embedded_fonts = {}
                info.colored = s.colored
            end
        end
    end
    if not info.color and not info.font then return nil end
    -- 彩色判定：主色或描边色任一饱和即算「彩色」（白字+紫描边也要转黑白）。
    -- 像素采样路径已在 sample_rendered_colors 里按 accent 算好（info.colored 非 nil），
    -- 这里只兜底外挂 ASS 解析路径。
    if info.colored == nil then
        info.colored = is_colored_hex(info.color) or is_colored_hex(info.outline_color)
    end
    return info
end

-- 左上角消息（临时把 OSD 对齐设为 left/top，显示后还原）
-- v1.0.11：show_report=no（conf）或菜单关掉后这里是**唯一出口**直接返回，
-- 既不显示也不碰任何 OSD 属性。检测/预设逻辑在外层照常跑完。
-- v1.0.17：旧实现临时把全局 osd-align-x/y 改成 left/top 再 show-text —— 报告与
--   其它脚本 / 本脚本底部提示共用同一个 show-text 消息栈（互相顶掉；对齐被
--   劫持窗口内其它消息也会被画到左上角，堆叠在一起），还会被黑边贴合的空白
--   微扰（show-text ' '）清掉、需要「补报告」补救。改用脚本私有的 ass-events
--   overlay：\an7 锚定左上角、自持显示计时，与 show-text 流量完全隔离，
--   互不堆叠、互不清除。
local report_overlay = nil
local report_overlay_timer = nil
local function flash_tl(text, ms)
    if not runtime.show_report then return end
    runtime.report_shown = (runtime.report_shown or 0) + 1
    if publish_api_state then pcall(publish_api_state) end
    ms = ms or 6000
    if not report_overlay then report_overlay = mp.create_osd_overlay('ass-events') end
    -- overlay 的 res_* 取实时 OSD 像素（\pos 1 单位 = 1 物理像素）；
    -- mpv 的 OSD 字号 / 边距按 720p 基线随窗口高度缩放（osd-scale-by-height）。
    local w = mp.get_property_number('osd-width') or 0
    local h = mp.get_property_number('osd-height') or 0
    report_overlay.res_x = w > 0 and w or 1920
    report_overlay.res_y = h > 0 and h or 1080
    local shrink = report_overlay.res_y / 720
    local scale = mp.get_property_number('osd-scale') or 1
    local mx = (mp.get_property_number('osd-margin-x') or 25) * scale * shrink
    local my = (mp.get_property_number('osd-margin-y') or 22) * scale * shrink
    local fs = (mp.get_property_number('osd-font-size') or 55) * scale * shrink
    report_overlay.data = string.format('{\\an7\\pos(%d,%d)\\fs%.1f}%s',
        mx, my, fs, (text:gsub('\n', '\\N')))
    report_overlay:update()
    if report_overlay_timer then report_overlay_timer:kill() end
    report_overlay_timer = mp.add_timeout(ms / 1000, function()
        if report_overlay then report_overlay:remove() end
        report_overlay_timer = nil
    end)
end

-- is_auto=true：由「彩色检测」自动套用（标记 auto；切到非彩色文件时会被清除）；
-- is_auto=false/nil：用户手动 preset-apply（视为用户选择，跨文件持久，不清除）。
local function apply_preset(quiet, is_auto)
    local t = cur()
    t.color = preset.color
    t.outline_color = preset.outline_color
    -- v1.0.18：自动套用只改配色（走样式表 PrimaryColour/OutlineColour，不改字号
    -- 层级）；描边粗细会触发 force（needs_force），force 用 sub-font-size 统一
    -- 渲染对白，会把多 Style 字号层级压平。仅手动「套用预设样式」写入粗细。
    if not (is_auto == true) then
        t.outline = preset.outline
    end
    if preset.font then t.font = preset.font end
    if preset.size then t.size = preset.size end
    if preset.bold ~= nil then t.bold = preset.bold end
    t.auto = is_auto == true
    -- v1.0.23：预设套用（自动检测 / 手动按键）属「套用类」写入——流上句中
    -- 立即生效并回退找回当前句，第一句就带上预设样式（v1.0.22 只能挂起到空档）
    runtime.style_list_apply_eager(apply_all, true, true)
    save_state()
    if not quiet then
        flash(track_name() .. ' 已套用预设样式')
    end
    return true
end

-- 清除某轨由「自动预设」写入的样式（auto=true）：自动预设只对彩色字幕生效，
-- 不跨文件泄漏到非彩色字幕。用户手动设过样式的轨（auto=false）不受影响、依旧持久。
local function clear_auto_style(t)
    if not t.auto then return end
    t.font, t.size, t.bold = nil, nil, nil
    t.color, t.outline, t.outline_color = nil, nil, nil
    t.auto = false
end

local function preset_report(info, applied, skipped_dual)
    local lines = {}
    local src = info.source == 'file' and '外挂字幕' or (info.source == 'pixels' and '内封字幕(像素采样)' or '字幕')
    local accent_note = (info.accent and info.accent ~= info.color
        and info.accent ~= info.outline_color) and (' · 饱和 ' .. info.accent) or ''
    lines[#lines + 1] = string.format('%s：主色 %s · 描边 %s%s',
        src, info.color or '未知', info.outline_color or '未知', accent_note)
    local extra = {}
    if info.font then extra[#extra + 1] = '字体 ' .. info.font end
    if info.size then extra[#extra + 1] = '字号 ' .. string.format('%g', info.size) end
    if info.embedded_fonts and #info.embedded_fonts > 0 then
        extra[#extra + 1] = '内封字体 ' .. #info.embedded_fonts .. ' 个：'
            .. table.concat(info.embedded_fonts, '、')
    elseif info.source == 'file' then
        extra[#extra + 1] = '内封字体 无'
    end
    if #extra > 0 then lines[#lines + 1] = table.concat(extra, ' · ') end
    local reason
    if skipped_dual then
        reason = '双语字幕（双轨），保持原样不改颜色'
    elseif not preset.enabled then
        reason = '载入时自动套用未开启，保持原样'
    elseif info.colored then
        reason = '彩色字幕，但预设条件未通过'
    elseif is_gray_hex(info.color) then
        reason = runtime.include_gray and '灰色字幕，但预设条件未通过'
            or '灰色字幕（灰色识别已关闭），保持原样'
    else
        -- 保留「非彩色字幕，保持原样」措辞（历届 E2E/单测的判据），补注说明标准白字黑边
        reason = '非彩色字幕，保持原样（标准白字黑边）'
    end
    lines[#lines + 1] = applied and ('已套用预设样式（黑白：' .. preset.color .. ' / 描边 '
        .. preset.outline_color .. '）') or reason
    return table.concat(lines, '\n')
end

-- 载入后：检测 → 左上角报告 → 按需套用预设
-- 双语（同时存在次字幕轨）默认不套用：两条轨往往已经各有配色，强行统一反而破坏双语可读性
-- （菜单「双语时套用预设」或 conf 的 preset_skip_dual=no 可改回；手动 preset-apply 始终可用）。
-- gen：文件代号（缺省取当前）；非当前文件说明已切文件，放弃本次旧链。
-- inspect_done：本文件已检测过即不再因对白变化重检（避免每句对白都重跑/重复套用）。
run_inspect = function(gen, allow_retry)
    gen = gen or inspect_gen
    if gen ~= inspect_gen or inspect_done then return end
    if runtime.reset_original then
        inspect_done = true
        return
    end
    -- v1.0.27：加载期已按 ASS 头预判写好配色，无需再跑像素检测
    -- （避免片头 OP 期间重检、误弹报告或重复写样式表）
    if runtime.early_preapplied then
        inspect_done = true
        return
    end
    -- v1.0.27：前段 OP / ED / Staff / Title 等非对白字幕不参与预设判定。
    -- 不消耗 inspect_total / inspect_attempts，仅按 inspect_retry_delay
    -- 等待真正的主对白出现（有界 900 次 ≈ 15 分钟，防全程无对白时无限轮询）。
    if allow_retry ~= false and runtime.current_subtitle_is_non_dialogue() then
        runtime.non_dialogue_wait = (runtime.non_dialogue_wait or 0) + 1
        if runtime.non_dialogue_wait <= 900 and not inspect_scheduled then
            inspect_scheduled = true
            mp.add_timeout(o.inspect_retry_delay or 1.0, function()
                inspect_scheduled = false
                run_inspect(gen, true)
            end)
        end
        return
    end
    runtime.non_dialogue_wait = 0
    if inspect_total >= INSPECT_TOTAL_CAP then return end
    inspect_total = inspect_total + 1
    local info = inspect_style()
    if not info then
        -- 字幕尚未加载 / 片头尚无对白：排一次重试（防重复排程），等第一句对白出现
        -- （sub-text 观察器也会即时触发）再检，最多 inspect_retries 次。
        -- allow_retry=false（手动 inspect）不进重试循环——手动重检若因已处 force 采不到，重试也无益。
        if allow_retry ~= false and inspect_attempts < (o.inspect_retries or 15)
            and not inspect_scheduled then
            inspect_attempts = inspect_attempts + 1
            inspect_scheduled = true
            mp.add_timeout(o.inspect_retry_delay or 1.0, function()
                inspect_scheduled = false
                run_inspect(gen, true)
            end)
        end
        return
    end
    if info.transition then
        -- v1.0.17：淡入/淡出中的事件（见 inspect_style 内注释）本轮不采样：
        -- 每 1s 重试一次直到事件播完或出现干净对白。不消耗 inspect_attempts
        -- （额度留给真正「采不到」的场景），inspect_total 硬上限仍然兜底。
        if allow_retry ~= false and not inspect_scheduled then
            inspect_scheduled = true
            mp.add_timeout(o.inspect_retry_delay or 1.0, function()
                inspect_scheduled = false
                run_inspect(gen, true)
            end)
        end
        return
    end
    inspect_done = true
    inspect_attempts = 0
    fad_skip_count = 0
    -- v1.0.8：按轨记账。切换 sid 后若该内封轨尚未检查过，观察器会重新放行检测。
    local internal_id = current_internal_id()
    if internal_id then inspected_internal[internal_id] = true end
    local applied, skipped_dual = false, false
    if has_secondary_track() and preset.skip_dual then
        skipped_dual = true
    elseif preset.enabled and needs_preset(info) then
        applied = apply_preset(true, true)
    end
    local report = preset_report(info, applied, skipped_dual)
    -- v1.0.13：不再把「内封字幕轨：共 N 条，已检查 M 条」拼进左上角 OSD。
    --   这段文案是 v1.0.8「按轨记账放行重检」时代的进度提示；切轨改为一律重检后
    --   账本已不参与放行，切到外挂轨时恒显示「已检查 0 条（当前外挂）」，
    --   看着像漏检实则只是还没切过去，属于误导信息。
    --   逐轨进度仍保留在 inspected_internal，并由 api_snapshot() 的
    --   internal_tracks 字段结构化输出，外部脚本需要时可读（见 API 文档 §3）。
    -- v1.0.14：保持原样（未套用预设）时，默认不弹左上角 OSD，避免常用片源
    --   （标准白字黑边）每次切轨都刷「保持原样」干扰观看；conf 用
    --   show_keep_original=yes 可恢复显示。套用了预设（applied）则照常显示。
    --   与总开关 show_report 是「与」关系：show_report=no 仍会在此之上彻底关闭一切。
    runtime.last_report_show = runtime.show_report and (applied or o.show_keep_original)
    if runtime.last_report_show then flash_tl(report, o.report_ms or 6000) end
end

--------------------------------------------------------------------
-- uosc 菜单
--------------------------------------------------------------------

local function header(text, hint)
    return {title = text, hint = hint, italic = true, selectable = false,
            keep_open = true, bold = true, align = 'left'}
end

local function section(text)
    return {title = text, muted = true, selectable = false, keep_open = true, align = 'left'}
end

local function build_items()
    local items = {}
    local has_sec = has_secondary_track()
    local kind = track_info()
    local kind_text = KIND_TEXT[kind] or kind
    local origin = track_origin()

    items[#items + 1] = header('编辑目标：' .. track_name() .. '（' .. kind_text ..
        (origin and (' · ' .. origin) or '') .. '）',
        has_sec and '位置/缩放两轨独立；字体/字号/粗体为共享通道，只对目标轨生效'
                 or '未检测到次字幕轨')
    items[#items + 1] = header(string.format('位置 %d%% · 缩放 ×%.2f', cur().pos, cur().scale),
        style_desc())

    local warn = position_warning()
    if kind == 'none' then
        items[#items + 1] = section('未检测到字幕轨，先按 j 选择字幕轨')
    elseif warn then
        items[#items + 1] = section('⚠ ' .. warn)
    end

    -- 编辑目标切换
    items[#items + 1] = section('编辑目标（样式只对目标轨生效）')
    items[#items + 1] = {
        title = '主字幕', hint = 'sid', icon = 'subtitles',
        value = 'script-message-to uosc_subtitle_style target main',
        active = not is_sec(),
    }
    items[#items + 1] = {
        title = '次字幕', hint = has_sec and 'secondary-sid' or '当前文件无次字幕轨',
        icon = 'subtitles',
        value = 'script-message-to uosc_subtitle_style target sec',
        active = is_sec(),
        selectable = has_sec,
        muted = not has_sec,
    }

    items[#items + 1] = section('位置（作用于' .. track_name() .. '）')
    for _, p in ipairs(POS_PRESETS) do
        items[#items + 1] = {
            title = p.title, hint = p.hint, icon = p.icon,
            value = 'script-message-to uosc_subtitle_style pos ' .. p.pos,
            active = (cur().pos == p.pos),
        }
    end
    items[#items + 1] = {
        title = string.format('上移 %d%%（微调）', o.nudge),
        hint = '可连续点击 · 内封定位字幕同步', icon = 'arrow_upward', keep_open = true,
        value = 'script-message-to uosc_subtitle_style nudge ' .. (-o.nudge),
    }
    items[#items + 1] = {
        title = string.format('下移 %d%%（微调）', o.nudge),
        hint = '可连续点击 · 内封定位字幕同步', icon = 'arrow_downward', keep_open = true,
        value = 'script-message-to uosc_subtitle_style nudge ' .. o.nudge,
    }

    items[#items + 1] = section('整体缩放（相对字幕原始大小）')
    for _, p in ipairs(SCALE_PRESETS) do
        items[#items + 1] = {
            title = p.title,
            hint = ass_channel_active() and '内封 \\pos 定位字幕一并缩放（ASS Fontsize）'
                or '对白幕缩放，不含特效幕',
            icon = 'format_size',
            value = 'script-message-to uosc_subtitle_style scale ' .. string.format('%g', p.scale),
            active = (math.abs(cur().scale - p.scale) < 0.001),
        }
    end

    items[#items + 1] = section('字体')
    items[#items + 1] = {
        title = '字幕原样', hint = '用字幕文件指定字体', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style font reset',
        active = (cur().font == nil),
    }
    for _, name in ipairs(FONT_PRESETS) do
        items[#items + 1] = {
            title = name, hint = '含 \\pos 的字幕一并生效', icon = 'text_fields',
            value = menu_cmd('script-message-to', 'uosc_subtitle_style', 'font', name),
            active = (cur().font == name),
        }
    end
    items[#items + 1] = {
        title = '选择本机字体…', hint = '打开字体选择器（含中文字体筛选）', icon = 'find_in_page',
        value = 'script-message-to uosc_subtitle_style open-fonts',
    }

    items[#items + 1] = section('字号（720p 等效像素）')
    items[#items + 1] = {
        title = '字幕原样', hint = '用字幕文件指定字号', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style size reset',
        active = (cur().size == nil),
    }
    for _, p in ipairs(SIZE_PRESETS) do
        items[#items + 1] = {
            title = string.format('%s（%gpx）', p.label, p.size),
            hint = '只对目标轨生效；对白幕按 sub-* 配色', icon = 'height',
            value = 'script-message-to uosc_subtitle_style size ' .. string.format('%g', p.size),
            active = (cur().size ~= nil and math.abs(cur().size - p.size) < 0.001),
        }
    end
    -- v1.0.9：「整体缩放」是倍率、无法精准定位到某一字号；±1px 让用户逐次
    -- 把自动缩小后的字幕调到合适大小。keep_open 保证连点不关菜单。
    items[#items + 1] = section(string.format('字号微调（±%gpx，可连续点击）', o.size_step))
    items[#items + 1] = {
        title = string.format('字号 −%gpx', o.size_step),
        hint = string.format('从 %s 起算；当前 %s',
            string.format('%gpx', cur().size or baseline.size or o.size_baseline),
            cur().size and string.format('%gpx', cur().size) or '字幕原样'),
        icon = 'remove', keep_open = true,
        value = 'script-message-to uosc_subtitle_style size-step '
            .. string.format('%g', -o.size_step),
    }
    items[#items + 1] = {
        title = string.format('字号 +%gpx', o.size_step),
        hint = barfit_active() and '黑边贴合时自动存进全局预设，重启后仍是这个字号'
            or '精确定位字幕（\\pos）同样生效',
        icon = 'add', keep_open = true,
        value = 'script-message-to uosc_subtitle_style size-step '
            .. string.format('%g', o.size_step),
    }
    items[#items + 1] = {
        title = string.format('当前字号：%s',
            cur().size and string.format('%gpx', cur().size) or '字幕原样'),
        hint = string.format('范围 %g~%gpx；上限/下限会给出提示', o.size_min, o.size_max),
        icon = 'straighten', selectable = false, muted = true, keep_open = true,
    }

    items[#items + 1] = section('粗体')
    items[#items + 1] = {
        title = '字幕原样', hint = '用字幕文件指定粗体', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style bold reset',
        active = (cur().bold == nil),
    }
    items[#items + 1] = {
        title = '加粗', hint = 'Bold=1（共享通道：主/次字幕都会生效）', icon = 'format_bold',
        value = 'script-message-to uosc_subtitle_style bold on',
        active = (cur().bold == true),
    }
    items[#items + 1] = {
        title = '常规', hint = 'Bold=0（取消粗体）', icon = 'format_clear',
        value = 'script-message-to uosc_subtitle_style bold off',
        active = (cur().bold == false),
    }

    items[#items + 1] = section('主颜色')
    items[#items + 1] = {
        title = '字幕原样', hint = '用字幕文件指定主色', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style color reset',
        active = (cur().color == nil),
    }
    for _, p in ipairs(COLOR_PRESETS) do
        items[#items + 1] = {
            title = p.label .. '（' .. p.color .. '）',
            hint = '含 \\pos 的字幕一并生效', icon = 'palette',
            -- ⚠ 必须走 menu_cmd 给 #RRGGBB 加引号：mp.command 会把裸 # 当注释符，
            -- 参数被吞掉后脚本收到空值 → 显示「恢复字幕原样」且颜色不变。
            value = menu_cmd('script-message-to', 'uosc_subtitle_style', 'color', p.color),
            active = (cur().color ~= nil and cur().color:lower() == p.color:lower()),
        }
    end

    items[#items + 1] = section('描边粗细')
    items[#items + 1] = {
        title = '字幕原样', hint = '用字幕文件指定描边', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style outline reset',
        active = (cur().outline == nil),
    }
    for _, p in ipairs(OUTLINE_PRESETS) do
        items[#items + 1] = {
            title = string.format('%s（%g）', p.label, p.size),
            hint = '只对目标轨生效（force）', icon = 'border_outer',
            value = 'script-message-to uosc_subtitle_style outline ' .. string.format('%g', p.size),
            active = (cur().outline ~= nil and math.abs(cur().outline - p.size) < 0.001),
        }
    end

    items[#items + 1] = section('描边颜色')
    items[#items + 1] = {
        title = '字幕原样', hint = '用字幕文件指定描边颜色', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style outline-color reset',
        active = (cur().outline_color == nil),
    }
    for _, p in ipairs(OUTLINE_COLOR_PRESETS) do
        items[#items + 1] = {
            title = p.label .. '（' .. p.color .. '）',
            hint = '含 \\pos 的字幕一并生效', icon = 'format_color_text',
            value = menu_cmd('script-message-to', 'uosc_subtitle_style', 'outline-color', p.color),
            active = (cur().outline_color ~= nil
                and cur().outline_color:lower() == p.color:lower()),
        }
    end

    items[#items + 1] = section('快捷预设')
    if #SIZE_PRESETS > 0 then
        items[#items + 1] = {
            title = '大字号 + 加粗',
            hint = '取字号候选中的最大值并加粗', icon = 'tune',
            value = 'script-message-to uosc_subtitle_style style-preset big-bold',
        }
    end
    if has_sec then
        items[#items + 1] = {
            title = '样式同步到另一轨',
            hint = '两轨样式一致时一起生效（mpv 字体通道共享）', icon = 'sync',
            value = 'script-message-to uosc_subtitle_style style-preset sync-other',
        }
    end
    items[#items + 1] = {
        title = '全部恢复原样', hint = '字体/字号/粗体均不覆盖', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style style-preset original',
    }

    if not ass_override_ok() then
        items[#items + 1] = {
            title = '修复：' .. override_prop() .. ' → scale',
            hint = track_name() .. '位置/样式覆盖的前置条件', icon = 'restart_alt',
            value = 'script-message-to uosc_subtitle_style fix-override',
        }
    end

    items[#items + 1] = section('预设样式（载入时自动套用）')
    local spacing_legacy = preset.single_spacing == 'legacy'
    items[#items + 1] = {
        title = '双语行距预设：原版紧贴',
        hint = not spacing_legacy and '已选择：保留字幕组原生 MarginV，中/日紧贴'
            or '选择后此后自动套用原版紧贴行距',
        icon = not spacing_legacy and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style single-spacing native',
        active = not spacing_legacy,
    }
    items[#items + 1] = {
        title = '双语行距预设：旧版宽松',
        hint = spacing_legacy and '已选择：显式叠层 MarginV，此前自动预设的较大上下间距'
            or '选择后此后自动套用此前的较大上下间距',
        icon = spacing_legacy and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style single-spacing legacy',
        active = spacing_legacy,
    }
    items[#items + 1] = {
        title = '套用预设样式', hint = string.format('%s / 描边 %s / 粗细 %g',
            preset.color, preset.outline_color, preset.outline), icon = 'auto_fix_high',
        value = 'script-message-to uosc_subtitle_style preset-apply',
    }
    items[#items + 1] = {
        title = '把当前样式存为预设', hint = '用目标轨现有设置覆盖预设并缓存', icon = 'save',
        value = 'script-message-to uosc_subtitle_style preset-save',
    }
    items[#items + 1] = {
        title = '仅彩色/灰色字幕时套用',
        hint = preset.only_colored and '已开启：标准白字黑边字幕保持原样'
            or '已关闭：所有字幕都套用',
        icon = preset.only_colored and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style preset-toggle-colored',
        active = preset.only_colored,
    }
    items[#items + 1] = {
        title = '灰色字幕也自动转黑白',
        hint = runtime.include_gray and '已开启：灰字（如 #8B8B8B）识别为需转换'
            or '已关闭：只有彩色字幕才套用',
        icon = runtime.include_gray and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style toggle-gray',
        active = runtime.include_gray,
    }
    items[#items + 1] = {
        title = '顶部/定位字幕一并改样式',
        hint = runtime.override_all and '已开启：带 \\pos 的 signs 也改色改字体（主/次轨同变）'
            or '已关闭：只改普通对白（保持分轨）',
        icon = runtime.override_all and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style toggle-all',
        active = runtime.override_all,
    }
    items[#items + 1] = {
        title = '双语字幕保持原样',
        hint = preset.skip_dual and ('已开启：检测到次字幕轨时不套用、不改颜色')
            or '已关闭：双语字幕也套用预设（两轨强行统一配色）',
        icon = preset.skip_dual and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style preset-toggle-dual',
        active = preset.skip_dual,
        muted = not has_secondary_track(),
    }
    items[#items + 1] = {
        title = '载入时自动套用',
        hint = preset.enabled and '已开启' or '已关闭（只报告不修改）',
        icon = preset.enabled and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style preset-toggle-enabled',
        active = preset.enabled,
    }
    items[#items + 1] = {
        title = '重新检测字幕样式', hint = '再次输出主色/描边色/内封字体', icon = 'search',
        value = 'script-message-to uosc_subtitle_style inspect',
    }
    items[#items + 1] = {
        title = '恢复出厂预设', hint = '回到 uosc_subtitle_style.conf 的默认预设', icon = 'restart_alt',
        value = 'script-message-to uosc_subtitle_style preset-reset',
    }

    items[#items + 1] = section('其它')
    local bar_hint
    if not runtime.bar_fit then
        bar_hint = '已关闭：字幕按 mpv 默认位置显示'
    elseif barfit then
        bar_hint = string.format('已开启：黑边 上%.1f%% / 下%.1f%% · 限缩 ×%.2f',
            barfit.top * 100, barfit.bottom * 100, barfit.scale)
    else
        bar_hint = '已开启：当前画面没检测到上下黑边'
    end
    items[#items + 1] = {
        title = '上下黑边内显示字幕',
        hint = bar_hint .. (ass_pos_shift_active()
            and '（内封 \\pos 字幕按 PlayResY 位移进下黑边）'
            or (ass_channel_active()
                and '（内封 \\pos 字幕只限缩、不位移）'
                or '（\\pos 定位字幕受 mpv 限制保持原位）')),
        icon = runtime.bar_fit and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style letterbox-toggle',
        active = runtime.bar_fit,
    }
    items[#items + 1] = {
        title = '重新检测上下黑边', hint = '按当前画面重新扫描并立即贴合', icon = 'search',
        value = 'script-message-to uosc_subtitle_style letterbox-refresh',
    }
    items[#items + 1] = {
        title = '内封定位字幕可缩放/改字号',
        hint = runtime.ass_fontsize
            and '已开启：\\pos 字幕走 ASS Fontsize，缩放/字号/黑边限缩都生效（主次轨同变）'
            or '已关闭：回到 mpv 原生 sub-scale（\\pos 字幕不响应缩放）',
        icon = runtime.ass_fontsize and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style ass-fontsize-toggle',
        active = runtime.ass_fontsize,
    }
    items[#items + 1] = {
        title = '内封定位字幕可下移',
        hint = runtime.ass_pos_shift
            and '已开启：\\pos 字幕跟随 1% 微调与黑边贴合（保留 ASS 定位）'
            or '已关闭：\\pos 字幕保持原始定位（sub-margin-y 对它无效）',
        icon = runtime.ass_pos_shift and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style ass-pos-shift-toggle',
        active = runtime.ass_pos_shift,
    }
    items[#items + 1] = {
        title = '显示左上角检测报告',
        hint = runtime.show_report
            and '已开启：载入时显示采样/黑白预设/内封轨检查报告（可在 conf 用 show_report=no 永久关闭）'
            or '已关闭：只执行检测与黑白预设，不弹左上角 OSD（conf: show_report=yes 恢复）',
        icon = runtime.show_report and 'check_box' or 'check_box_outline_blank',
        value = 'script-message-to uosc_subtitle_style report-toggle',
        active = runtime.show_report,
    }
    items[#items + 1] = {
        title = '恢复默认', hint = '主/次位置 100% · 缩放 ×1.00 · 样式全原样', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style reset',
    }
    return items
end

-- 前向声明：refresh_menu 定义在 open_uosc_menu 之后，却要引用后面才定义的字体选择器
local open_font_picker

local function open_uosc_menu()
    local menu_props = {
        type = 'uosc_subtitle_style',
        title = '内封字幕样式',
        footnote = '主色/字体/描边色含 \\pos 字幕一并生效；内封定位字幕的缩放/字号走 ASS Fontsize · 字号可 ±1px 微调并保存',
        search_style = 'on_demand',
        -- 根级 keep_open 会被所有 item 继承（uosc Menu.lua 第 217 行），
        -- 配合 refresh_menu 的 update-menu，点击后可连续调整并实时看到选中态。
        keep_open = true,
        items = build_items(),
    }
    local json = utils.format_json(menu_props)
    local open_type = mp.get_property_native('user-data/uosc/menu/type')
    local cmd = 'open-menu'
    if open_type ~= nil and tostring(open_type) == 'uosc_subtitle_style' then cmd = 'update-menu' end
    mp.commandv('script-message-to', 'uosc', cmd, json)
end

-- 样式改动后刷新已打开的菜单（uosc 的 update-menu 会保留 selected_index/scroll_y/search）。
-- 仅在本脚本的菜单处于打开态时才发消息，避免打扰其它菜单/无 uosc 的降级路径。
refresh_menu = function()
    local t = mp.get_property_native('user-data/uosc/menu/type')
    if t == nil then return end
    local name = tostring(t)
    if name == 'uosc_subtitle_style' then
        open_uosc_menu()
    elseif name == 'uosc_subtitle_style_fonts' then
        open_font_picker(false)
    end
end

-- 本机字体选择器（懒加载枚举；中文/其他分两组；可重新扫描）
open_font_picker = function(force_rescan)
    local data
    if force_rescan then
        font_cache = enumerate_fonts(true)
        data = font_cache
    else
        data = font_data()
    end
    local items = {}
    items[#items + 1] = header('当前' .. track_name() .. '字体：' .. (cur().font or '字幕原样'),
        string.format('本机共 %d 款字体（含中文 %d 款）· 修改自动保存',
            #(data.fonts or {}), #(data.cjk or {})))

    local function add_font_items(list, title, hint)
        if #list == 0 then return end
        items[#items + 1] = section(title)
        for _, name in ipairs(list) do
            items[#items + 1] = {
                title = name, hint = hint, icon = 'text_fields',
                value = menu_cmd('script-message-to', 'uosc_subtitle_style', 'font', name),
                active = (cur().font == name),
            }
        end
    end

    add_font_items(data.cjk or {}, '中文字体（含「中」字字形）', '推荐用于中文字幕')
    local cjk_set, other = {}, {}
    for _, n in ipairs(data.cjk or {}) do cjk_set[n] = true end
    for _, n in ipairs(data.fonts or {}) do
        if not cjk_set[n] then other[#other + 1] = n end
    end
    add_font_items(other, '其他字体（可能无中文字形）', '中文将回退默认字体渲染')

    items[#items + 1] = section('操作')
    items[#items + 1] = {
        title = '恢复字幕原样', hint = '清除字体覆盖', icon = 'undo',
        value = 'script-message-to uosc_subtitle_style font reset',
        active = (cur().font == nil),
    }
    items[#items + 1] = {
        title = '重新扫描本机字体', hint = '字体目录有增减后使用', icon = 'refresh',
        value = 'script-message-to uosc_subtitle_style rescan-fonts',
    }

    local menu_props = {
        type = 'uosc_subtitle_style_fonts',
        title = '选择字体（本机）',
        footnote = '族名按 sfnt name 表解析；选中后对' .. track_name() .. '生效并自动保存',
        search_style = 'on_demand',
        keep_open = true,
        items = items,
    }
    local json = utils.format_json(menu_props)
    local open_type = mp.get_property_native('user-data/uosc/menu/type')
    local cmd = 'open-menu'
    if open_type ~= nil and tostring(open_type) == 'uosc_subtitle_style_fonts' then cmd = 'update-menu' end
    mp.commandv('script-message-to', 'uosc', cmd, json)
end

-- 循环切换目标轨的位置预设（亦用于无 uosc 时的降级）
local function cycle_pos()
    local next_index = 1
    for i, p in ipairs(POS_PRESETS) do
        if p.pos == cur().pos then
            next_index = (i % #POS_PRESETS) + 1
            break
        end
    end
    set_pos(POS_PRESETS[next_index].pos)
end

-- 无 uosc 时的降级：循环切换 + OSD 文本列表
local function fallback_menu()
    if not o.fallback_cycle then return end
    local lines = {'未检测到 uosc，字幕样式降级为循环切换（目标：' .. track_name() .. '）：'}
    for i, p in ipairs(POS_PRESETS) do
        lines[#lines + 1] = string.format('%d. %s（%d）%s', i, p.title, p.pos,
            p.pos == cur().pos and ' ← 当前' or '')
    end
    mp.commandv('show-text', table.concat(lines, '\n'), 6000)
    cycle_pos()
end

local function open_menu()
    if uosc_available then open_uosc_menu() else fallback_menu() end
end

--------------------------------------------------------------------
-- 入口注册
--------------------------------------------------------------------

-- 字体名含空格，消息参数会被 mpv 命令解析拆开 ⇒ 用 varargs 重新拼回
mp.register_script_message('open-menu', open_menu)
mp.register_script_message('cycle', cycle_pos)
mp.register_script_message('target', switch_target)
mp.register_script_message('pos', function(v)
    local n = tonumber(v)
    if n then set_pos(n) else msg.warn('pos: bad number: ' .. tostring(v)) end
end)
mp.register_script_message('scale', function(v)
    local n = tonumber(v)
    if n then set_scale(n) else msg.warn('scale: bad number: ' .. tostring(v)) end
end)
mp.register_script_message('nudge', function(v)
    local n = tonumber(v)
    if not n then msg.warn('nudge: bad number: ' .. tostring(v)) return end
    local before = cur().pos
    local target = clamp(before + n, POS_MIN, POS_MAX)
    -- 旧版把「已在 0% / 150% 边界」的点击喂给 clamp 后静默吞掉，用户看到的就是
    -- 「点了下移没反应」。这里必须给出明确反馈（v1.0.11 起步长为 1%）。
    if math.abs(target - before) < 0.001 then
        flash(string.format('%s已在位置边界（%d%%，范围 %d~%d），无法继续%s',
            track_name(), before, POS_MIN, POS_MAX, n > 0 and '下移' or '上移'))
        return
    end
    set_pos(target)
end)
mp.register_script_message('font', function(...)
    local v = table.concat({...}, ' '):gsub('^%s+', ''):gsub('%s+$', '')
    if v == '' or v == 'reset' then set_font(nil) else set_font(v) end
end)
mp.register_script_message('size', function(v)
    if v == nil or v == 'reset' then set_size(nil) return end
    local n = tonumber(v)
    if n then set_size(n) else msg.warn('size: bad number: ' .. tostring(v)) end
end)
-- v1.0.9 字号 ±1px 连续微调：「字幕原样」时以 baseline.size（mpv 当前的
-- sub-font-size，默认常为 55）起步，而不是脚本的 size_baseline=32——
-- 否则第一次点「+1」会跳到 33px，相对真实基准反而是**缩小**。
-- 之后每次点击都以当前值为基准，可连续点到 size_min/size_max。
-- 黑边贴合生效时顺手写进全局预设缓存：用户嫌自动缩小后的字太小，点几下
-- 放大即可，下一次（以及其它黑边视频）载入时预设会把这个字号还回来。
mp.register_script_message('size-step', function(v)
    local d = tonumber(v)
    if not d then msg.warn('size-step: bad number: ' .. tostring(v)) return end
    local base = cur().size or baseline.size or o.size_baseline
    local nv = clamp(base + d, o.size_min or 12, o.size_max or 96)
    if math.abs(nv - base) < 0.001 then
        flash(string.format('%s字号已在边界（%gpx，范围 %g~%g）',
            track_name(), base, o.size_min or 12, o.size_max or 96))
        return
    end
    -- quiet：下面按是否写入预设缓存拼一条完整提示，避免出现两次 flash
    set_size(nv, true)
    local text = string.format('%s字号：%gpx（%s%g）', track_name(), nv,
        d > 0 and '+' or '−', math.abs(d))
    if barfit_active() and o.size_step_saves_preset then
        preset.size = nv
        save_preset()
        text = text .. ' · 已存为全局预设'
    end
    flash(text)
end)
mp.register_script_message('ass-fontsize-toggle', function()
    runtime.ass_fontsize = not runtime.ass_fontsize
    runtime.style_list_apply_eager(apply_all, true, true)
    flash(runtime.ass_fontsize and '内封定位字幕缩放/字号通道：开（\\pos 字幕可缩放）'
        or '内封定位字幕缩放/字号通道：关（回到原生 sub-scale）')
end)
-- v1.0.11：垂直位移通道。关掉时 apply_all 会把 PlayResY 覆盖项从
-- MANAGED_OVERRIDE_KEYS 里一并清掉，\pos 字幕回到 ASS 原始定位。
mp.register_script_message('ass-pos-shift-toggle', function()
    runtime.ass_pos_shift = not runtime.ass_pos_shift
    runtime.style_list_apply_eager(apply_all, true, true)
    flash(runtime.ass_pos_shift
        and '内封定位字幕可下移：开（1% 微调与黑边贴合同步作用于 \\pos 字幕）'
        or '内封定位字幕可下移：关（\\pos 字幕保持原始定位）')
end)
-- v1.0.11：左上角 OSD 消息开关。只管显示，检测 / 黑白预设 / 黑边贴合全部照跑。
-- 用 flash()（屏幕底部居中）给一次性反馈，因为关闭后 flash_tl 不会再输出。
mp.register_script_message('report-toggle', function()
    runtime.show_report = not runtime.show_report
    if publish_api_state then pcall(publish_api_state) end
    flash(runtime.show_report
        and '左上角检测报告：开（下一个文件载入时显示）'
        or '左上角检测报告：关（检测与黑白预设仍照常执行）')
    if refresh_menu then refresh_menu() end
end)
mp.register_script_message('bold', function(v)
    if v == 'on' or v == '1' or v == 'yes' then set_bold(true)
    elseif v == 'off' or v == '0' or v == 'no' then set_bold(false)
    elseif v == 'reset' or v == nil or v == '' then set_bold(nil)
    else msg.warn('bold: bad value: ' .. tostring(v)) end
end)
mp.register_script_message('outline', function(v)
    if v == nil or v == 'reset' then set_outline(nil) return end
    local n = tonumber(v)
    if n then set_outline(n) else msg.warn('outline: bad number: ' .. tostring(v)) end
end)
-- 兼容不带 # 的 6 位 hex：input.conf 里写 `color FFFFFF` 不会被 mpv 当注释吞掉
local function normalize_color_arg(v)
    v = tostring(v or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if v:match('^%x%x%x%x%x%x$') then v = '#' .. v end
    return v
end
mp.register_script_message('outline-color', function(...)
    local v = normalize_color_arg(table.concat({...}, ' '))
    if v == '' or v == 'reset' then set_outline_color(nil) else set_outline_color(v) end
end)
mp.register_script_message('color', function(...)
    local v = normalize_color_arg(table.concat({...}, ' '))
    if v == '' or v == 'reset' then set_color(nil) else set_color(v) end
end)
mp.register_script_message('preset-apply', function() apply_preset(false, false) end)
mp.register_script_message('single-spacing', function(mode)
    mode = tostring(mode or ''):lower()
    if mode ~= 'legacy' and mode ~= 'native' then mode = 'native' end
    preset.single_spacing = mode
    save_preset()
    runtime.style_list_apply_eager(apply_all, true, true)
    if refresh_menu then refresh_menu() end
    flash(mode == 'legacy' and '双语行距预设：旧版宽松（已保存，此后自动套用）'
        or '双语行距预设：原版紧贴（已保存，此后自动套用）')
end)
mp.register_script_message('preset-save', function()
    local t = cur()
    preset.color = t.color or preset.color
    preset.outline_color = t.outline_color or preset.outline_color
    preset.outline = t.outline or preset.outline
    preset.font = t.font
    preset.size = t.size
    preset.bold = t.bold
    save_preset()
    flash_tl(string.format('预设已保存并缓存：%s / 描边 %s / 粗细 %g',
        preset.color, preset.outline_color, preset.outline), 4000)
end)
mp.register_script_message('preset-toggle-colored', function()
    preset.only_colored = not preset.only_colored
    save_preset()
    flash(preset.only_colored and '仅彩色/灰色字幕时套用：开' or '仅彩色/灰色字幕时套用：关')
end)
mp.register_script_message('toggle-gray', function()
    runtime.include_gray = not runtime.include_gray
    flash(runtime.include_gray and '灰色字幕自动转黑白：开' or '灰色字幕自动转黑白：关')
end)
mp.register_script_message('toggle-all', function()
    runtime.override_all = not runtime.override_all
    -- 开关直接决定列表里有没有 PrimaryColour/FontName，必须重新应用一次
    runtime.style_list_apply_eager(apply_all, true, true)
    flash(runtime.override_all and '顶部/定位字幕一并改样式：开（主/次轨同变）'
        or '顶部/定位字幕一并改样式：关（只改普通对白，保持分轨）')
end)
mp.register_script_message('letterbox-toggle', function()
    runtime.bar_fit = not runtime.bar_fit
    if runtime.bar_fit then
        local fit = refresh_barfit()
        flash(fit and string.format('上下黑边内显示字幕：开（黑边 上%.1f%% / 下%.1f%% · 限缩 ×%.2f）',
            fit.top * 100, fit.bottom * 100, fit.scale)
            or '上下黑边内显示字幕：开（当前画面未检测到上下黑边）')
    else
        disable_barfit()
        apply_all(false)
        flash('上下黑边内显示字幕：关（已还原默认位置与边距）')
    end
end)
mp.register_script_message('letterbox-refresh', function()
    if not runtime.bar_fit then
        flash('上下黑边贴合未开启，请先打开开关')
        return
    end
    local fit = refresh_barfit()
    flash(fit and string.format('已贴合上下黑边（上%.1f%% / 下%.1f%% · 限缩 ×%.2f）',
        fit.top * 100, fit.bottom * 100, fit.scale)
        or '未检测到上下黑边，保持 mpv 默认位置')
end)
mp.register_script_message('preset-toggle-dual', function()
    preset.skip_dual = not preset.skip_dual
    save_preset()
    flash(preset.skip_dual and '双语字幕（双轨）时保持原样：开' or '双语字幕（双轨）时也套用预设')
end)
mp.register_script_message('preset-toggle-enabled', function()
    preset.enabled = not preset.enabled
    save_preset()
    flash(preset.enabled and '载入时自动套用预设：开' or '载入时自动套用预设：关')
end)
mp.register_script_message('preset-reset', function()
    preset = preset_from_options()
    save_preset()
    flash('预设已恢复出厂值')
end)
mp.register_script_message('inspect', function()
    runtime.reset_original = false  -- 手动重检是显式动作：解除「恢复默认」的本文件抑制
    inspect_done = false      -- 手动重检：无视「本文件已检测过」守卫
    inspect_attempts = 0
    inspect_total = 0         -- 手动重检：重置总额度，确保不被硬上限拦住
    fad_skip_count = 0        -- 手动重检：连跳计数一并清零，从干净状态再检
    run_inspect(nil, false)   -- 手动重检不进入重试循环
end)
mp.register_script_message('style-preset', set_style_preset)
mp.register_script_message('open-fonts', function()
    flash('正在扫描本机字体…')
    if uosc_available then open_font_picker(false) end
end)
mp.register_script_message('rescan-fonts', function()
    flash('正在重新扫描本机字体…')
    if uosc_available then open_font_picker(true) end
end)
mp.register_script_message('reset', reset_style)
mp.register_script_message('fix-override', fix_override)
mp.register_script_message('uosc-version', function() uosc_available = true end)

--------------------------------------------------------------------
-- 生命周期：每个文件加载后重新应用（mpv.conf reset-on-next-file 会重置属性）
--------------------------------------------------------------------

load_state()
load_preset()

-- 预填「本脚本写入值」= 初始值，使观察器的首次回调成为 no-op
for prop, v in pairs(initial_props) do expected_value[prop] = v end

-- 外部改动采纳（用户 r/t 键位、其它脚本、配置文件）
mp.observe_property('sub-pos', 'number', adopt_external('sub-pos', 'main', 'pos'))
mp.observe_property('sub-scale', 'number', adopt_external('sub-scale', 'main', 'scale'))
mp.observe_property('secondary-sub-pos', 'number',
    adopt_external('secondary-sub-pos', 'sec', 'pos'))
mp.observe_property('secondary-sub-scale', 'number',
    adopt_external('secondary-sub-scale', 'sec', 'scale'))

--------------------------------------------------------------------
-- v1.0.12：切换内封轨后重算绝对字号覆盖
--
-- sub-ass-extradata 是**当前**字幕轨的 ASS 头（[Script Info] + [V4+ Styles]）。
-- 切轨后 PlayResY / Default.Fontsize 可能完全不同，而写进样式表的 Fontsize= /
-- PlayResY= 是按上一条轨算出的**绝对值**：不重算就会把旧轨的物理字号带过去。
-- 同一个头只应用一次（属性回写不会再改 extradata，但避免重复 OSD 微扰）；
-- 本文件首个头由 file-loaded / ass_pending 负责，只有「已适配过之后再换头」
-- 才补一次应用。
--------------------------------------------------------------------
-- v1.0.24 流媒体「加载期 ASS 头预判」（early preapply，消除 v1.0.23 回跳 seek）
--   真机实证（torrserver + CR WEB-DL 内封简日双语单轨）：sub-ass-extradata 在
--   pt=0（首句 pt=3.378）即到达，[V4+ Styles] 的 PrimaryColour / OutlineColour
--   已全部就位（Dial-CN=白字 + #4A4243 灰紫描边）。因此流媒体上无需等第一句
--   像素采样、也无需句中写入+回退 seek：在解码器 init 之前按 ASS 头配色判定并
--   写好样式表，第一句直接带预设样式，零重建、零丢包、零播放位置回跳。
--   适用范围严格限定：
--     ① 仅网络流（本地文件不受重建丢包影响，且保留「先看到原字幕再转黑白」时序）；
--     ② 仅内封 ASS（外挂字幕走 parse_ass_file 精确路径，行为不变）；
--     ③ 仅首个 ASS 头且未进句中（sub-text / secondary-sub-text 均空）；
--     ④ 仅「明确需要转黑白」的头（复用 needs_preset / is_colored_hex 等既有判据）；
--        判标准黑白或头迟到/缺色列时返回 nil，原像素检测 + v1.0.22 门禁 /
--        v1.0.23 eager 完整保留作回退（如内联 \1c 彩字仍由像素采样兜底）。
--   ⚠ 挂在 runtime 上，不新增主 chunk 顶层局部量（LuaJIT 200 locals 上限）。
function runtime.ass_header_preset_info(header)
    if type(header) ~= 'string' or header == '' then return nil end
    if current_sub_path() then return nil end
    local columns, styles_section = nil, false
    local styles = {}
    for line in header:gmatch('[^\r\n]+') do
        local section = line:match('^%s*%[([^%]]+)%]')
        if section then
            styles_section = section:lower():find('v4', 1, true) ~= nil
            columns = nil
        elseif styles_section then
            local format = line:match('^%s*Format%s*:%s*(.*)$')
            if format and format:lower():find('primarycolour', 1, true) then
                columns = {}
                local idx = 0
                for f in (format .. ','):gmatch('(.-),') do
                    idx = idx + 1
                    columns[f:lower():gsub('^%s+', ''):gsub('%s+$', '')] = idx
                end
            elseif columns and line:match('^%s*Style%s*:') then
                local body = line:match('^%s*Style%s*:%s*(.*)$') or ''
                local vals = {}
                for v in (body .. ','):gmatch('(.-),') do
                    vals[#vals + 1] = v:gsub('^%s+', ''):gsub('%s+$', '')
                end
                local function col(key)
                    local i = columns[key]
                    return i and vals[i] or nil
                end
                local function ass_color(s)
                    if type(s) ~= 'string' then return nil end
                    local b, g, r = s:match('^&H%x%x(%x%x)(%x%x)(%x%x)%s*$')
                    if not b then b, g, r = s:match('^&H(%x%x)(%x%x)(%x%x)%s*$') end
                    if not r then return nil end
                    return ('#%s%s%s'):format(r, g, b):upper()
                end
                local pc = ass_color(col('primarycolour'))
                if pc then
                    styles[#styles + 1] = {
                        name = col('name') or '',
                        primary = pc,
                        outline = ass_color(col('outlinecolour')) or '#000000',
                        fontsize = tonumber(col('fontsize')) or 0,
                        alignment = tonumber(col('alignment')) or 2,
                    }
                end
            end
        end
    end
    if #styles == 0 then return nil end
    -- 只取底部对齐的主对白 Style，排除 Top/Staff/Sign/Title/OP/ED/IN 等非对白配色
    local dialogue = {}
    for _, s in ipairs(styles) do
        if main_dialogue_lang_hint(s.name, s.alignment) then
            dialogue[#dialogue + 1] = s
        end
    end
    if #dialogue == 0 then
        for _, s in ipairs(styles) do
            if s.alignment >= 1 and s.alignment <= 3
                and not runtime.non_dialogue_ass_style(s.name) then
                dialogue[#dialogue + 1] = s
            end
        end
    end
    if #dialogue == 0 then dialogue = styles end
    -- 任一主对白 Style 命中 needs_preset 即提前套用（取字号最大的作报告配色）
    local hit, hit_size
    for _, s in ipairs(dialogue) do
        local info = {source = 'ass-header', color = s.primary,
            outline_color = s.outline}
        info.colored = is_colored_hex(info.color)
            or is_colored_hex(info.outline_color)
        if needs_preset(info) and (not hit or s.fontsize > hit_size) then
            hit, hit_size = info, s.fontsize
        end
    end
    return hit
end

local function reapply_ass_track(header)
    if type(header) ~= 'string' or header == '' then return end
    if header == ass_applied_header then return end
    local switching = ass_applied_header ~= nil
    ass_applied_header = header
    if not switching then
        -- v1.0.24：流媒体加载期预判——pt=0 拿到头即在解码器 init 前写好预设样式，
        -- 免掉「等第一句像素 → 句中重建 → 回跳 seek」整条链。
        -- ⚠ 只限真正冷启动窗口（pt ≤ 1s）：断点续播 / 定位起播时 ASS 头与首句
        -- 几乎同时到达，即便此刻 sub-text 还空，写样式表触发的解码器重建仍会与
        -- CN/JP 包投递撞车（真机实证只找回日文、中字整句丢失）。这类场景一律
        -- 不做加载期预判，交回原检测链 + v1.0.23 eager 回退 seek 重 demux。
        if runtime.style_list_stream()
            and (not runtime.style_list_busy()
                or runtime.current_subtitle_is_non_dialogue())
            and (mp.get_property_number('playback-time', -1) or -1) <= 1.0
            and preset.enabled and not runtime.reset_original
            and not (has_secondary_track() and preset.skip_dual) then
            local info = runtime.ass_header_preset_info(header)
            if info then
                -- 首句未到：几何未知标志已由 style_list_reset 置位，单语样式
                -- MarginV / JP.Fontsize 叠层自动延后到 ass_note_text 判定
                -- layered / natural 之后；预判期先禁止 eager seek（冷启动零回跳）。
                runtime.early_preapply_active = true
                apply_preset(true, true)
                runtime.early_preapply_active = nil
                -- 断点续播 / 定位起播时 ASS 头与首句几乎同时到达：预判调用期间
                -- 首句进入句中 ⇒ 写入被门禁挂起；此时必须立刻接管挂起值走 eager
                -- （立即写 + 回退句首重 demux）找回当前句，绝不能静默等到空档
                -- ——否则当前句仍是原配色（真机 resuming pt=20.35 复现）。
                if runtime.style_list_pending then
                    local pending = runtime.style_list_pending
                    runtime.style_list_pending = nil
                    if runtime.style_list_timer then
                        runtime.style_list_timer:kill()
                        runtime.style_list_timer = nil
                    end
                    runtime.style_list_eager_write(pending)
                end
                runtime.early_preapplied = true
                runtime.initial_sid_resolved = false
                inspect_done = true
                inspect_attempts = 0
                fad_skip_count = 0
                local internal_id = current_internal_id()
                if internal_id then inspected_internal[internal_id] = true end
                -- v1.0.25：加载期无感预判不弹左上角报告——此刻 uosc_danmaku 等
                -- 第三方脚本正显示 3s 启动提示，共用 \an7 左上 overlay 会互相
                -- 覆盖串行（真机截图实证）。自动套用结果直接体现在第一句画面上，
                -- 排查可用 SUBSTYLE_GATE_DEBUG=1 / API 快照。
                runtime.last_report_show = false
                runtime.gate_log('EARLY-PREAPPLY', info.color .. '/' .. info.outline_color)
            end
        end
        -- 首个 ASS 头可能在 file-loaded 之后才由首个字幕包填好：此时也要做
        -- 单轨双语识别并补应用一次，否则布局/字体覆盖要等用户手动操作才写。
        if not bilingual_preserve and ass_single_bilingual() then
            bilingual_preserve = true
        end
        apply_all(false)
        nudge_reconfigure()
        return
    end
    if not (ass_channel_active() or ass_pos_shift_active()) then return end
    apply_all(false)
    nudge_reconfigure()
end

mp.observe_property('sub-ass-extradata', 'string',
    function(_, header) reapply_ass_track(header) end)

-- 多行对白第一次出现时，按新的整块盒高重算一次黑边贴合（0.3s 去抖）。
local line_refit_timer = nil

-- v1.0.16：Style 名没有语言标记时，用对白内容兜底识别单轨双语。
-- UTF-8：日文假名 0xE3 0x81/0x82/0x83 开头；汉字 0xE4..0xE9 开头。
local function bilingual_text_seen(val)
    if not o.dual_layout or bilingual_preserve or has_secondary_track() then return false end
    local s = type(val) == 'string' and val or ''
    local kana = s:find('\227\129') or s:find('\227\130') or s:find('\227\131')
    local han = s:find('\230') or s:find('\231') or s:find('\232')
        or s:find('\233') or s:find('\234') or s:find('\235')
    return kana ~= nil and han ~= nil
end

local function preserve_bilingual_now()
    if bilingual_preserve then return end
    bilingual_preserve = true
    local cur = runtime.style_list_current() or {}
    local kept = strip_managed(cur)
    if not same_list(cur, kept) then
        runtime.style_list_write(kept)
    end
    apply_all(false)
    nudge_reconfigure()
end

-- v1.0.12：行数统计的统一入口。真机实测 mpv 对图片型视频 + 内封 ASS 的
-- sub-text 恒为 nil（不带本脚本也一样），所以 sub-text-ass（含 \N 的 ASS
-- 事件文本）与次轨文本各挂一路备用观察器：任一可用即可让整块盒高生效。
-- 只在行数变大时更新，重复触发无害；字号基准始终只取最下面一行。
local function ass_note_text(val)
    if type(val) ~= 'string' or val == '' then return end
    -- v1.0.28：几何未知窗口延长到真正判定出 layered / natural（或双行文本）
    -- 为止。首句若是单行（如片头屏幕字「小 钢 珠」/ 单语短句），此时仍无法
    -- 判定 CN/JP 排版，绝不能提前写 MarginV / JP.Fontsize 叠层——否则会先
    -- 显示「长上下间距 + 缩小日文」，等双行对白到达再撤销（用户截图复现）。
    if bilingual_text_seen(val) then preserve_bilingual_now() end
    -- 从 sub-text/ass-full 的原始 Dialogue 行判断中文/日文事件 Layer 是否不同：
    -- 不同 Layer 时 libass 不做碰撞重排，原生 MarginV 已是字幕组设计好的紧贴
    -- 排版，不再套用 single_style 的 MarginV / JP 字号覆盖。
    if not runtime.single_layered_native then
        local full = mp.get_property('sub-text/ass-full')
        if type(full) == 'string' and full ~= '' then
            local cn_layers, jp_layers = {}, {}
            local function add_layers(set, key, layer_text)
                set[key] = set[key] or {}
                set[key][tonumber(layer_text) or 0] = true
            end
            for line in full:gmatch('[^\r\n]+') do
                local layer_text, style_name = line:match(
                    '^%s*Dialogue:%s*([^,]+),[^,]*,[^,]*,([^,]*),')
                if layer_text and style_name then
                    local hint = ass_style_lang_hint(style_name)
                    if hint == 'cn' then
                        add_layers(cn_layers, 'cn', layer_text)
                    elseif hint == 'jp' or hint == 'en' then
                        add_layers(jp_layers, hint, layer_text)
                    end
                end
            end
            local layered = false
            local upper = cn_layers.cn
            if upper then
                for _, lower_set in pairs(jp_layers) do
                    local has_upper = false
                    for layer_value in pairs(upper) do
                        if lower_set[layer_value] then has_upper = true; break end
                    end
                    if not has_upper and next(lower_set) then layered = true; break end
                end
            end
            if layered then
                runtime.single_layered_native = true
                runtime.single_natural_order = false
                runtime.single_geometry_unknown = false
                if bilingual_preserve then
                    apply_all(false)
                    nudge_reconfigure()
                else
                    preserve_bilingual_now()
                end
            end
        end
    end
    -- 观察当前对白两行的顺序：首行是日文/英文、末行是中文时，libass 的原生
    -- 碰撞避让已能把中文放到日文上方并保持紧贴行距（字幕组原始排版），
    -- 此时 single_style 不再写 MarginV，避免把行距强制拉大。
    do
        local plain = val:gsub('{[^}]*}', ''):gsub('\\[Nn]', '\n'):gsub('\\h', ' ')
        local first_line, last_line, line_count = nil, nil, 0
        for line in (plain .. '\n'):gmatch('([^\n]*)\n') do
            if line:find('%S') then
                line_count = line_count + 1
                if line_count == 1 then first_line = line end
                last_line = line
            end
        end
        if line_count >= 2 then
            -- 拿到双行对白即完成几何判定（natural true/false 都算），此后按
            -- layered / natural 结果决定是否写叠层
            local geometry_was_unknown = runtime.single_geometry_unknown
            runtime.single_geometry_unknown = false
            local function has_kana(text)
                return text:find('\227\129') or text:find('\227\130') or text:find('\227\131')
            end
            local function has_han(text)
                return text:find('\230') or text:find('\231') or text:find('\232')
                    or text:find('\233') or text:find('\234') or text:find('\235')
            end
            local natural = has_han(last_line)
                and (has_kana(first_line) ~= nil or has_han(first_line) == nil)
            if natural ~= runtime.single_natural_order then
                runtime.single_natural_order = natural and true or false
                if natural and not bilingual_preserve then
                    preserve_bilingual_now()
                elseif bilingual_preserve then
                    apply_all(false)
                    nudge_reconfigure()
                end
            elseif geometry_was_unknown and bilingual_preserve then
                -- 首句双行且 natural=false（中文在前，与默认值相同）：几何已判定，
                -- 需补一次应用把显式叠层写出去（否则要等到下一次 apply_all）。
                apply_all(false)
                nudge_reconfigure()
            end
        end
    end
    local lines = ass_line_count(val)
    if lines <= ass_max_lines then return end
    ass_max_lines = lines
    if runtime.bar_fit and barfit then
        if line_refit_timer then line_refit_timer:kill() end
        line_refit_timer = mp.add_timeout(0.3, function()
            line_refit_timer = nil
            refresh_barfit()
        end)
    end
end

-- 第一句对白渲染出来即触发检测：内封字幕片头常无对白，inspect_delay 后的首检会采空；
-- 用户需求「按第一句底部对话字幕开始识别」——sub-text 由空转非空即是第一句对白出现。
-- inspect_armed：首检(inspect_delay)跑过才触发，避免对白刚渲染就提前检测、抢在 inspect_delay
-- 之前（守住「先看到原字幕、再转黑白」的时序）。inspect_done：检测成功后不再随每句对白重跑。
mp.observe_property('sub-text', 'string', function(_, val)
    ass_note_text(val)
    -- v1.0.9：file-loaded 当刻 demuxer 可能还没填好 sub-ass-extradata，
    -- 首个字幕包到达后补一次应用，让缩放/字号真正折进 Fontsize（只补一次）。
    if ass_pending and type(val) == 'string' and val ~= ''
        and ass_channel_active() then
        ass_pending = false
        apply_all(false)
        nudge_reconfigure()
        if runtime.bar_fit and barfit then refresh_barfit() end
    end
    if inspect_done or not inspect_armed then return end
    local is_empty = not (type(val) == 'string' and val ~= '')
    local new_segment = (not is_empty) and sub_text_was_empty
    sub_text_was_empty = is_empty
    if is_empty then return end
    -- v1.0.27：片头 OP 歌词 / Staff / Title 等非对白段不触发检测、不刷新额度
    if runtime.current_subtitle_is_non_dialogue() then return end
    -- 新一段对白开始（片头结束进正片、或 seek 到有字幕处后的第一句）：刷新重试额度。
    -- 否则片头/片尾无对白时首轮额度（inspect_retries）会被耗尽，此处再检时额度已满，
    -- 采样一次失败就永久放弃——表现为「拖动进度到正片后，彩色字幕既不识别也不转黑白」。
    if new_segment and inspect_total < INSPECT_TOTAL_CAP then
        inspect_attempts = 0
    end
    run_inspect()
end)

-- v1.0.12 备用文本通道：只补行数统计，不参与检测时序（inspect_* 仍只由
-- sub-text 由空转非空驱动），避免改变 v1.0.8 以来「第一句对白才检测」的行为。
mp.observe_property('sub-text-ass', 'string',
    function(_, val) ass_note_text(val) end)
mp.observe_property('secondary-sub-text', 'string',
    function(_, val) ass_note_text(val) end)

-- end-file 期间 mpv 会按 reset-on-next-file 重置 sub-pos/sub-scale，
-- 那不是用户意图 ⇒ 打开窗口期禁止采纳，file-loaded 应用完再关闭。
-- sub-margin-y 不在该重置列表里，必须在这里显式还原，否则黑边贴合会跨文件泄漏。
mp.register_event('end-file', function()
    in_reset_window = true
    bilingual_preserve = false
    barfit_gen = barfit_gen + 1
    disable_barfit()
    -- v1.0.17：左上角报告是自持 overlay（不再随 show-text 时长自然过期），
    -- 换文件必须显式清掉，否则旧文件的检测结果会挂到新文件画面上。
    if report_overlay_timer then report_overlay_timer:kill() end
    report_overlay_timer = nil
    if report_overlay then report_overlay:remove() end
    -- v1.0.13：sub-ass-style-overrides 是解码器级共享列表，黑边贴合写进来的
    -- PlayResY / Fontsize 是按上一部片子的 ASS 头算出的绝对值。字幕解码器卸载
    -- 后不清除，会一直留到下一个文件解码器初始化，表现为「位置还在黑边里、
    -- 字号还是上一部」。file-loaded 的 apply_all 虽会重写，但已晚于解码器 init。
    -- v1.0.22：换片时挂起值一并作废（其内容全是托管键，本就是清场目标）；
    -- 此刻播放已停止，强制立即写（绕过空档判断，sub-text 可能还留着旧值）。
    runtime.style_list_reset()
    local cur = mp.get_property_native('sub-ass-style-overrides') or {}
    local kept = strip_managed(cur)
    if not same_list(cur, kept) then
        runtime.style_list_write(kept, true)
    end
    single_style.managed_keys = {}
    single_style.released = false
    runtime.single_natural_order = false
    runtime.single_layered_native = false
end)

-- 启动即应用一次：让 style-overrides 列表在任何字幕轨初始化**之前**就位
-- （该列表只在解码器 init 时读取）
apply_all(false)

mp.register_event('file-loaded', function()
    -- v1.0.22：上个文件的挂起写入作废；本文件加载链（清自动预设 / 布局 /
    -- 字号参照）全部发生在播放开始前，playback-time < 0 时空档门自动直写。
    runtime.style_list_reset()
    -- v1.0.12：per-file 账本全部清零，别把上个文件的字号参照 / 行数带到新文件。
    ass_ref_units = nil
    ass_applied_header = nil
    ass_max_lines = 1
    bilingual_preserve = false
    single_style.released = false
    runtime.single_natural_order = false
    runtime.single_layered_native = false
    -- 自动预设只对彩色字幕生效，不跨文件泄漏：先清除上个文件由「彩色检测」写入的
    -- 样式（auto=true），使新文件从「字幕原样」起；随后 run_inspect 若判定彩色再套用。
    -- 附带好处：清除后内封字幕的像素检测能看到原配色，不被上一处 force+白字干扰而漏检。
    clear_auto_style(state.main)
    clear_auto_style(state.sec)
    layout = compute_layout()   -- CN+JP 双语自动布局（per-file；非中日双语为 nil）
    -- 单轨双语没有 secondary-sid，靠 ASS Style 名识别；识别后同样保留原字号层级。
    if not bilingual_preserve and ass_single_bilingual() then bilingual_preserve = true end
    apply_all(false)
    -- 登记本文件首个 ASS 头；之后 sub-ass-extradata 再变即视为「切轨」。
    reapply_ass_track(mp.get_property('sub-ass-extradata'))
    -- 每个文件重新检测：gen++ 作废上个文件遗留的检测链；首检在 inspect_delay 后，
    -- 字幕未就绪（未加载/片头无对白）则由 sub-text 观察器（第一句对白出现即触发）
    -- 与有界重试兜底，直到检出或超过 inspect_retries 次。
    inspect_gen = inspect_gen + 1
    inspect_done = false
    runtime.reset_original = false  -- 新文件恢复正常自动检测 / 黑白预设
    inspected_internal = {}     -- v1.0.8：新文件重置逐轨检查账本
    inspect_attempts = 0
    inspect_total = 0           -- 新文件的累计尝试额度（硬上限，见 INSPECT_TOTAL_CAP）
    fad_skip_count = 0          -- v1.0.17：淡入淡出连跳计数 per-file
    -- v1.0.13：上个文件可能留着待执行的重试 / 行数重排定时器。前者会让
    -- inspect_scheduled 一直为 true，新文件采样失败时不再排重试；后者会在
    -- 新文件里跑一次 refresh_barfit，把黑边状态带回来。
    inspect_scheduled = false
    if line_refit_timer then
        line_refit_timer:kill()
        line_refit_timer = nil
    end
    sub_text_was_empty = true   -- 新文件首句对白视为「新一段」
    inspect_armed = false       -- 首检跑过才允许 sub-text 观察器触发，避免提前于 inspect_delay
    ass_pending = runtime.ass_fontsize  -- v1.0.9：等 sub-ass-extradata 就绪后补应用
    local gen = inspect_gen
    mp.add_timeout(o.inspect_delay or 1.2, function()
        inspect_armed = true
        run_inspect(gen)
    end)
    -- 黑边检测在样式报告之后跑：报告 overlay 自持显示（show-text 时代需要
    -- 在微扰重绘后补发，v1.0.17 起不再需要）。
    barfit_gen = barfit_gen + 1
    local bgen = barfit_gen
    mp.add_timeout((o.inspect_delay or 1.2) + (o.letterbox_delay or 0.6), function()
        if bgen ~= barfit_gen then return end
        if runtime.bar_fit then refresh_barfit() end
    end)
end)
-- v1.0.13「切换字幕轨一律重新检测」：
--   v1.0.8 只放行「尚未检查过的内封轨」，切到外挂轨、或切回已检查过的轨时
--   inspect_done 仍为 true ⇒ 彩色（非黑白）字幕原样冒出来，自动预设也不会
--   随轨切换清除 / 重新套用。改为按「轨变化」触发，不再按轨 id 是否见过。
--   inspect_armed 仍防止抢在首检之前；inspect_total 在用户主动切轨时刷新额度，
--   让新轨拿到完整重试机会（反复切轨是显式动作，不属于采样失败的无界重试）。
local function reinspect_track()
    if not inspect_armed then return end
    inspect_done = false
    inspect_attempts = 0
    inspect_total = 0
    fad_skip_count = 0          -- 换轨后内容不同：淡入淡出连跳计数一并清零
    runtime.non_dialogue_wait = 0
    runtime.single_geometry_unknown = true   -- v1.0.28：换轨后几何需重新判定
    sub_text_was_empty = true
    -- 内封像素采样要求「还没被我们的 force 白字覆盖」：切到新轨前先撤掉上一条轨
    -- 的自动预设（只清 auto=true，用户手动设的样式不动），否则 inspect_style
    -- 会因 wants_force 直接放弃采样，新轨看起来「检查过了」其实什么都没采到。
    clear_auto_style(state.main)
    clear_auto_style(state.sec)
    apply_all(false)
    mp.add_timeout(0.1, function() run_inspect() end)
end
local function on_sub_track_change()
    runtime.gate_log('TRACK-CHANGE', string.format('sid=%s sec=%s',
        tostring(mp.get_property('sid')), tostring(mp.get_property('secondary-sid'))))
    -- v1.0.25：mpv 把 sid=auto 解析成实际轨（或从定位点起播后首报 sid）不是
    -- 用户切轨；加载期已按 ASS 头预判时不得撤销 inspect_done / 清自动预设重检
    -- （否则在句中重检套用会触发无谓的 eager 回退 seek）
    if runtime.early_preapplied and not runtime.initial_sid_resolved then
        local sid_now = mp.get_property('sid')
        if sid_now ~= nil and sid_now ~= 'auto' then
            runtime.initial_sid_resolved = true
            return
        end
    end
    reinspect_track()
    -- v1.0.12：部分 mpv 版本切轨不重发 sub-ass-extradata，延迟补读一次，
    -- 保证 Fontsize / PlayResY 不会残留上一条轨的绝对值。
    mp.add_timeout(0.1, function()
        reapply_ass_track(mp.get_property('sub-ass-extradata'))
    end)
end
mp.observe_property('sid', 'number', on_sub_track_change)
mp.observe_property('secondary-sid', 'number', on_sub_track_change)

-- playback-restart 覆盖 seek/reload 等造成的重载
mp.register_event('playback-restart', function() apply_all(false) end)

-- 拖动进度后重新给检测一次机会：片头/片尾无对白时首轮重试额度会被耗尽，
-- 之后 seek 到有字幕的正片若不再刷新额度，一次采样失败就永久放弃（即本次 bug）。
-- 0.3s 去抖，避免拖动过程中连续 seek 触发多次采样；inspect_armed 门保证不抢在首检之前。
local seek_rearm_timer = nil
mp.register_event('seek', function()
    if inspect_done or not inspect_armed then return end
    if inspect_total >= INSPECT_TOTAL_CAP then return end
    if seek_rearm_timer then seek_rearm_timer:kill() end
    seek_rearm_timer = mp.add_timeout(0.3, function()
        seek_rearm_timer = nil
        if inspect_done or inspect_total >= INSPECT_TOTAL_CAP then return end
        inspect_attempts = 0        -- 刷新重试额度
        run_inspect()               -- 立即再检；采样失败则按新额度继续重试
    end)
end)

msg.info(string.format('sub-style loaded (target=%s pos=%d scale=%.2f persist=%s) %s',
    state.target, state.main.pos, state.main.scale, tostring(o.persist), style_desc()))

--------------------------------------------------------------------
-- 对外 API 实现（只读快照 + 白名单动作转发）
-- 完整契约、字段表、调用示例见 docs/api-uosc-subtitle-style.md。
--------------------------------------------------------------------

-- 可安全由外部脚本触发的既有入口。刻意不包含 api / uosc-version，
-- 避免外部脚本递归进入 API 通道或伪造 uosc 可用性。
local API_CALLS = {
    ['open-menu'] = true, ['cycle'] = true, ['target'] = true,
    ['pos'] = true, ['scale'] = true, ['nudge'] = true,
    ['font'] = true, ['size'] = true, ['size-step'] = true,
    ['bold'] = true, ['outline'] = true, ['outline-color'] = true,
    ['color'] = true, ['preset-apply'] = true, ['preset-save'] = true,
    ['preset-reset'] = true, ['preset-toggle-colored'] = true,
    ['single-spacing'] = true,
    ['preset-toggle-dual'] = true, ['preset-toggle-enabled'] = true,
    ['toggle-gray'] = true, ['toggle-all'] = true,
    ['letterbox-toggle'] = true, ['letterbox-refresh'] = true,
    ['ass-fontsize-toggle'] = true, ['ass-pos-shift-toggle'] = true,
    ['report-toggle'] = true,
    ['inspect'] = true,
    ['style-preset'] = true, ['reset'] = true, ['fix-override'] = true,
}

-- v1.0.13：逐轨检查进度改为 API 只读字段，不再占左上角 OSD。
-- 这是「可选附加字段」，旧调用方不受影响（API 版本仍为 1.0.0）。
local function internal_track_progress()
    local tracks = internal_subtitle_tracks()
    local checked, pending = 0, {}
    for _, t in ipairs(tracks) do
        if inspected_internal[t.id] then checked = checked + 1
        else pending[#pending + 1] = tostring(t.id) end
    end
    local id = current_internal_id()
    return {total = #tracks, checked = checked,
            current_id = id, current_is_internal = id ~= nil,
            pending = pending}
end

local function api_snapshot()
    local function track(k)
        local s = state[k]
        return {pos = s.pos, scale = s.scale, size = s.size,
                font = s.font, bold = s.bold, color = s.color,
                outline = s.outline, outline_color = s.outline_color,
                pos_owned = s.pos_owned and true or false,
                auto = s.auto and true or false}
    end
    local bf
    if barfit then
        bf = {top = barfit.top, bottom = barfit.bottom,
              scale = barfit.scale, margin_y = barfit.margin_y,
              y_ratio = barfit.y_ratio, anchor_target = barfit.anchor_target}
    end
    return {
        api_version = API_VERSION,
        script_name = API_PREFIX,
        target = state.target,
        main = track('main'), sec = track('sec'),
        barfit = bf, barfit_active = barfit_active(),
        ass_fontsize_active = ass_channel_active(),
        ass_pos_shift_active = ass_pos_shift_active(),
        ass_y_ratio = ass_y_ratio(),
        ass_y_limit = y_ratio_limit(),
        internal_tracks = internal_track_progress(),
        runtime = {override_all = runtime.override_all,
                   include_gray = runtime.include_gray,
                   bar_fit = runtime.bar_fit,
                   ass_fontsize = runtime.ass_fontsize,
                   ass_pos_shift = runtime.ass_pos_shift,
                   show_report = runtime.show_report,
                   show_keep_original = runtime.show_keep_original,
                   last_report_show = runtime.last_report_show or false,
                   report_shown = runtime.report_shown},
        preset = {enabled = preset.enabled, only_colored = preset.only_colored,
                  skip_dual = preset.skip_dual, color = preset.color,
                  outline_color = preset.outline_color,
                  outline = preset.outline, font = preset.font,
                  size = preset.size, bold = preset.bold,
                  single_spacing = preset.single_spacing},
    }
end

local function api_get(snap, key)
    local node = snap
    for part in tostring(key or ''):gmatch('[^%.]+') do
        if type(node) ~= 'table' then return nil end
        node = node[part]
    end
    return node
end

local function valid_token(s)
    return type(s) == 'string' and s ~= '' and #s <= 128
        and s:match('^[%w_%.%-]+$') ~= nil
end

local function api_reply(reply_to, request_id, payload)
    local ok, json = pcall(utils.format_json, payload)
    if not ok then
        json = '{"ok":false,"error":"encode_failed"}'
    end
    -- command_native 数组形式不经命令字符串解析，JSON 里的空格/引号不会被拆开。
    pcall(mp.command_native, {'script-message-to', reply_to,
        API_PREFIX .. '-api-response', request_id, json})
end

publish_api_state = function()
    local ok, json = pcall(utils.format_json, api_snapshot())
    if not ok then return end
    mp.set_property_native('user-data/' .. API_PREFIX .. '/state', json)
end

local function api_action_list()
    local out = {}
    for name in pairs(API_CALLS) do out[#out + 1] = name end
    table.sort(out)
    return out
end

mp.register_script_message('api', function(reply_to, request_id, action, ...)
    -- 参数校验：回复目标/请求 id 缺失或含命令分隔符时只告警，不向未知目标发消息。
    if not valid_token(reply_to) or not valid_token(request_id) then
        msg.warn('api: bad reply_to/request_id: ' ..
            tostring(reply_to) .. '/' .. tostring(request_id))
        return
    end
    local function reply(p)
        p.request_id = request_id
        api_reply(reply_to, request_id, p)
    end
    local snap = api_snapshot()
    if action == 'get-state' then
        reply({ok = true, data = snap})
    elseif action == 'get' then
        local key = (...)
        if not valid_token(key) then
            reply({ok = false, error = 'bad_key'})
            return
        end
        local v = api_get(snap, key)
        if v == nil then
            reply({ok = false, error = 'unknown_key', key = key})
        else
            reply({ok = true, key = key, value = v})
        end
    elseif action == 'list-actions' then
        reply({ok = true, actions = api_action_list()})
    elseif action == 'call' then
        local name = (...)
        if not valid_token(name) then
            reply({ok = false, error = 'bad_action_name'})
            return
        end
        if not API_CALLS[name] then
            reply({ok = false, error = 'action_not_allowed', action = name})
            return
        end
        -- 转发给本脚本已注册的原生入口，复用既有参数处理与副作用。
        local args = {...}
        local cmd = {'script-message-to', API_PREFIX, name}
        for i = 2, #args do cmd[#cmd + 1] = tostring(args[i]) end
        local ok = pcall(mp.command_native, cmd)
        if not ok then
            reply({ok = false, error = 'dispatch_failed', action = name})
        else
            -- call 是异步派发：返回「已派发」，实际状态变化请用订阅通道观察。
            reply({ok = true, dispatched = name, async = true})
        end
    else
        reply({ok = false, error = 'unknown_action', action = tostring(action)})
    end
end)

-- 注册完成后发布初始状态，让晚于本脚本加载的订阅者也能立刻读到。
pcall(mp.set_property_native, 'user-data/' .. API_PREFIX .. '/version', API_VERSION)
pcall(publish_api_state)
msg.info('sub-style external API ready (v' .. API_VERSION .. ')')
