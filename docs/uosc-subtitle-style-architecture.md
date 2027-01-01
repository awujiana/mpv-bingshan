# uosc_subtitle_style.lua 架构文档

> 版本：2026-12-02（当前脚本 `-- @version: 1.0.17`：主/次分轨 + 字体选择器 +
> 描边 + 位置避让 + 灰色/`\pos` 字幕样式表覆盖 + 视频内嵌上下黑边贴合 +
> 全内封轨检查 + 内封定位 ASS 的 `Fontsize` 缩放/字号通道 + ±1px 字号微调 +
> `PlayResY` 位移 + 切轨/换片重检 + 对外 API + 画面边界守护 +
> **淡入淡出不采样 + 报告独立 OSD 层**）
> 适用范围：`scripts/uosc_subtitle_style.lua` 及其配置、测试与工具链。
> 结论均标注「源码依据」或「本机实测」，未经验证的推断不写入本文件。
> 版本演进见 §15~§25；§19 表格里的 `-- @version:` 行写于 v1.0.10，
> 当时的 `1.0.11` 只是后续修订注记，**当前值以脚本头为准**。

---

## 1. 定位与目标

`uosc_subtitle_style.lua` 是 mpv 的**字幕样式快速切换脚本**，解决「看番时临时把字幕挪位置 / 改字体字号描边」
的需求，UI 完全复用 uosc 菜单（不引入额外 UI 框架）。

三条硬约束（决定了整个架构）：

1. **主/次字幕可分别调整**（双语字幕常见：主字幕日文、次字幕中文）；
2. **改动要即时可见**（用户明确抱怨过「改了没反应」）；
3. **绝不打断字幕流**（用户明确报障过「编辑时字幕定住不跳句」）。

第 3 条是架构的分水岭：mpv 里绝大多数字幕样式参数都只能通过**重建解码器**生效，
而重建会让字幕流重新读包。因此整个应用引擎围绕「**能不动解码器就不动**」设计。

---

## 2. 文件与目录

| 路径 | 角色 |
| --- | --- |
| `scripts/uosc_subtitle_style.lua` | 主脚本（单文件，无外部依赖，纯 Lua 5.1/LuaJIT） |
| `script-opts/uosc_subtitle_style.conf` | 选项：持久化开关、默认值、字体/字号/描边候选表、预设样式 |
| `input.conf` | `ALT+Q` 打开菜单 |
| `script-opts/uosc.conf` | 工具栏按钮（`<has_sub>command:tune:script-message-to uosc_subtitle_style open-menu`） |
| `~~/uosc-subtitle-style-state.json` | 运行时状态（主/次分轨记忆，自动生成） |
| `~~/uosc-subtitle-style-preset.json` | 预设样式缓存（载入时套用的目标样式，自动生成） |
| `~~/uosc-subtitle-style-fonts.json` | 字体枚举缓存（带签名，自动生成） |
| `tools/sub-style-test.lua` | 单元测试（stub mpv 运行时 + 虚拟文件系统），**290 项** |
| `tools/sub-style-e2e.py` | 真机 E2E 编排（双轨视觉 / 字幕流连续性 / 预设 A–F / v1.0.6 报障 / v1.0.7 黑边 / v1.0.9 内封 `\pos` ASS） |
| `tools/sub-style-probe.lua` | E2E 阶段一探针（双字幕轨、25 条断言） |
| `tools/sub-style-probe-stream.lua` | 多句 fixture，字幕流连续性 |
| `tools/sub-style-probe-preset.lua` / `-save.lua` | 预设套用 / 保持 / 存盘断言 + 前后对比截图 |
| `tools/sub-style-probe-pos.lua` | v1.0.6 灰色 `#8B8B8B` + 带 `\pos` 顶部字幕转黑白 |
| `tools/sub-style-probe-bars.lua` | v1.0.7 上下黑边贴合（双轨 SRT，15 断言 + Python 侧独立复核） |
| `tools/sub-style-probe-fontsize.lua` | v1.0.9 内封 `\pos` ASS 缩放 / 字号 / 黑边限缩（plain+bars 共 27 断言） |
| `tools/sub-style-mkv-fixture.py` | 纯 Python 最小 Matroska muxer：生成带**内封** ASS 轨的 MKV（不依赖 ffmpeg） |
| `tools/sub-style-smoke.ass` / `-sec.ass` / `-multi.ass` / `-colored.ass` | fixture（主轨 / 次轨 / 多句 / 彩色） |
| `tools/sub-style-smoke-pos-gray.ass` / `-bars-{main,sec}.srt` | 定位灰色字幕 / 双轨黑边夹具 |

---

## 3. 数据模型

### 3.1 状态结构

```lua
state = {
    main = { pos, scale, font, size, bold, color, outline, outline_color },
    sec  = { pos, scale, font, size, bold, color, outline, outline_color },
    target = 'main' | 'sec',   -- 当前编辑目标（样式通道的归属轨）
}

-- 预设样式（与 state 分离：state 是「当前编辑到哪」，preset 是「要套用的目标」）
preset = {
    enabled = bool,        -- 载入时自动套用总开关
    only_colored = bool,   -- 仅当检测到彩色字幕才套用
    color = '#RRGGBB', outline_color = '#RRGGBB', outline = number,
    font = string|nil, size = number|nil, bold = bool|nil,
}
```

字段语义：

| 字段 | 类型 | 含义 | `nil` 的含义 |
| --- | --- | --- | --- |
| `pos` | number 0-150 | `sub-pos`（100=原位，越大越靠上） | — |
| `pos_owned` | bool | 该轨位置是否由**本脚本**设定（见 §6.2） | — |
| `scale` | number 0.1-3 | `sub-scale`（相对缩放） | — |
| `font` | string | 字体族名（`sub-font`） | 用字幕自带字体 |
| `size` | number | 字号，**720p 等效像素**（`sub-font-size`） | 用字幕自带字号 |
| `bold` | bool | `Bold=` 列表项 | 不覆盖 |
| `outline` | number | `sub-outline-size` | 用字幕自带描边 |
| `outline_color` | string `#RRGGBB` | `sub-outline-color` | 用字幕自带描边色 |
| `color` | string `#RRGGBB` | `sub-color`（主颜色） | 用字幕自带主色 |

### 3.2 持久化格式

```json
{
  "main": {"pos": 100, "scale": 1, "font": "...", "size": 24, "outline": 2, "outline_color": "#FF0000"},
  "sec":  {"pos": 75,  "scale": 1},
  "target": "main"
}
```

- 写入时机：任何修改后立即写（`save_state`）；`persist=no` 时完全不写。
- **旧格式迁移**：早期版本是扁平结构 `{pos, scale, sec_pos, font, size, bold}`，
  `load_state` 检测到无 `main`/`sec` 键即按旧格式读入主轨、`sec_pos` 进次轨。
- 重新应用时机：`file-loaded` / `playback-restart`。原因：用户 `mpv.conf` 的
  `reset-on-next-file` 会重置 `sub-pos/sub-scale` 等，必须在每个文件加载后补回。

### 3.4 预设文件格式（`~~/uosc-subtitle-style-preset.json`）

```json
{"enabled": true, "only_colored": true, "skip_dual": true, "color": "#FFFFFF",
 "outline_color": "#000000", "outline": 2, "font": "Noto Sans CJK SC", "size": 40, "bold": false}
```

- 缺省值来自 `script-opts/uosc_subtitle_style.conf` 的 `preset_*`（`preset_font=''`/`preset_size=0`/
  `preset_bold=keep` 表示不指定）；`load_preset()` 逐字段覆盖，字段缺失保留现值。
- `skip_dual=true`：双语字幕（双轨）时保持原样、不改颜色（详见 §10）。
- 写入时机：`preset-save` / `preset-reset` / 三个开关切换。与 state 文件**分离存储**，
  互不影响（换文件不重置预设，改预设不记忆到当前编辑）。

### 3.3 基线（baseline）

脚本加载时快照 mpv 当前值（`sub-ass-override`、`sub-font`、`sub-font-size`、`sub-bold`、
`sub-outline-size`、`sub-outline-color`、`secondary-sub-ass-override`），
作为「字幕原样」的还原目标。`sub-bold` 读不到时回落 mpv 文档默认值 `no`。

---

## 4. mpv 能力矩阵（架构的物理边界）

依据 `mpv v0.41` 源码：`sub/dec_sub.c: sub_create()` 给**主/次解码器同一份**
`mp_subtitle_opts`；只有 `mp_subtitle_shared_opts` 按 order 索引（`[2]` 数组）。

| 能力 | 主/次独立 | 通道 | 依据 |
| --- | --- | --- | --- |
| 位置 | ✅ | `sub-pos` / `secondary-sub-pos` | `shared_opts->sub_pos[order]` |
| 缩放 | ✅ | `sub-scale` / `secondary-sub-scale` | `shared_opts->sub_scale[order]` |
| override 模式 | ✅ | `sub-ass-override` / `secondary-sub-ass-override` | `shared_opts->ass_style_override[order]` |
| 字体 / 字号 / 描边 | ✅（仅目标轨） | force 模式 + `sub-font` / `sub-font-size` / `sub-outline-*` | `configure_ass` 的 `mp_ass_set_style(&style, 288, opts->uosc_subtitle_style)` + libass 选择性覆盖（FONT_NAME / FONT_SIZE_FIELDS / COLORS / BORDER 位） |
| 粗体 | ❌ 共享 | `sub-ass-style-overrides` 列表 `Bold=` | force 的 flags **不含** ATTRIBUTES 位；列表是解码器级共享 |

**结论**：位置/缩放天然分轨；字体/字号/描边靠 force 的「按轨生效」特性实现分轨；
粗体在 mpv 层面无法分轨，只能共享（菜单 hint 已明示）。

**v1.0.6 补充通道（本机实测）**：`sub-ass-override=force` 的选择性覆盖只作用于
`!explicit` 事件；带 `\pos` 的顶部 signs / 定位对白是 `explicit`，字体、主色、描边色
**完全不受 force 影响**。唯一能改它们的通道是 `sub-ass-style-overrides` 列表
（改写 ASS 样式表本身）：`FontName=` / `PrimaryColour=` / `OutlineColour=`。
该列表是**解码器级共享**，主/次轨会一起变，代价由菜单「顶部/定位字幕一并改样式」
（`toggle-all`）显式暴露，用户可关掉回到纯分轨模式。颜色格式是 ASS 的
`&H00BBGGRR`（BGR 倒序），`#FF8040` → `&H004080FF`。

**v1.0.7 补充属性**：`sub-margin-y` 是**共享的 INT 属性**，且不在
`reset-on-next-file` 列表里 —— 写入非整数（如 2.4）会被 mpv **静默忽略**，
必须四舍五入；改过之后必须在关闭/让位/切文件时显式还原，否则跨文件泄漏。
`sub-use-margins` / `sub-ass-force-margins` 只处理窗口 letterbox（`osd-dimensions.mt/mb`），
对**编码进画面的黑条**（mt/mb=0）无能为力。

---

## 5. 应用引擎

### 5.1 三条应用路径

```
apply_all(dance, rebuild)
├─ separate_tracks()                  # 位置不重叠不变量（见 §6）
├─ 位置/缩放：sub-pos / secondary-sub-pos ...   # 即时生效，不碰 override
├─ apply_style_channel(cur())         # 共享样式通道 = 目标轨的样式
└─ override 决策
   ├─ dance=false（文件加载 / 位置缩放）→ 直接设 override
   └─ dance=true（样式编辑）
      ├─ 目标轨 override 需切换（进入/退出 force）→ 延迟 0.12s 设（**一次重建**）
      └─ 已是目标模式 → nudge_reconfigure()（**零重建**，见 §5.3）
```

### 5.2 为什么必须避免重建解码器

`player/sub.c: reinit_sub()` 注释明说「wait for packets … but this will have a delay」；
`player/command.c: mp_option_run_callback()` 在 UPDATE_SUB_HARD 时对**现有解码器**
调 `sub_redecode_cached_packets()` —— 但重建后的新解码器**没有缓存包**：

- **外挂字幕**：`update_subtitles` 里 `if (track->demuxer->fully_read && sub_can_preload)`
  → `demux_seek(0) + sub_preload()` 全量重载，所以重建后仍然正确（历届测试因此一直没暴露问题）；
- **内封字幕**：不满足 preload 条件，主解复用器已消费掉的当前事件包拿不到
  → 当前句丢失/滞留 = 用户看到的「字幕定住在一句」。

### 5.3 OSD 微扰：不重建也能让新样式生效

`sd_ass.c: get_bitmaps()` 中 `configure_ass()` 只在 `!ass_configured || osd_res 变化` 时重跑；
`configure_ass` 会重新读取 `--sub-*` 属性并重建 libass 的选择性覆盖样式。
**OSD 状态变化会改变字幕的 osd_res**，因此：

```lua
local function nudge_reconfigure()
    mp.commandv('show-text', ' ', 60)   -- 一个不可见的 OSD 消息
end
```

实测（`tools/` 外的临时探针，2026-10-21）：force 模式下改 `sub-font-size`，
不调用微扰时 **2s 画面都不变**；调用后 **0.2s 内画面更新**，且字幕流完全不受影响。

### 5.4 样式通道（`apply_style_channel`）

按目标轨的样式逐项写属性；未设置项回落 baseline：

```
sub-font        ← target.font or baseline.font
sub-font-size   ← target.size or baseline.size
sub-outline-size ← target.outline or baseline.outline
sub-outline-color ← target.outline_color or baseline.outline_color
sub-bold        ← target.bold 解析结果 or baseline.bold
sub-ass-style-overrides 列表 ← 读-改-写，保留用户其它条目
```

**列表写回必须「先读再写」**：`m_config_set_option_node` 对列表是**严格替换**
（`options/m_config_frontend.c`），直接写会冲掉用户 `-append` 的条目（如 `Encoding=-1`）。
因此每次先剔除本脚本管理的键再合并。

`MANAGED_OVERRIDE_KEYS` 在 v1.0.6 扩为
`FontName / Fontsize / Bold / PrimaryColour / OutlineColour / Outline`：

| 开关 | 列表里写什么 | 效果 |
| --- | --- | --- |
| `style_override_all=no` | 仅 `Bold=`（沿用旧行为，纯分轨） | 普通对白靠 force 换字体/配色；`\pos` signs 保持原样 |
| `style_override_all=yes`（默认） | 追加 `FontName=` / `PrimaryColour=` / `OutlineColour=` | 连 `\pos` signs 一起换字体/配色；两轨同变（共享列表代价） |

`hex_to_ass_color()` 把 `#RRGGBB` 转成 `&H00BBGGRR`。列表变化本身会触发一次
解码器重建 —— 这是覆盖 `\pos` 字幕必须付出的代价，用 `toggle-all` 可退回零重建路径。

---

## 6. 位置：默认值、归属权与不重叠

### 6.1 位置默认值（踩过的坑）

mpv 的原生默认是 **主字幕 `sub-pos=100`（底部）、次字幕 `secondary-sub-pos=0`（顶部）**——
这是 mpv 有意让双语字幕天然不重叠。早期版本把两轨都硬编码成 100，
导致「加载次字幕轨 → 编辑主字幕样式」时次字幕从顶部被拽到底部/中部（用户报障）。

现规则：**优先级 = 状态文件（用户设过的）> mpv 当前值（配置/默认）> 配置项默认值**
（`pos_default=100` / `sec_pos_default=0`）。脚本启动时先读当前值，而不是假设。

### 6.2 归属权（`pos_owned`）——脚本不越权

`pos_owned=false` 时脚本**只观察、不回写**该轨位置。含义：

| 场景 | 行为 |
| --- | --- |
| 用户从未用本脚本调过位置 | `pos_owned=false` ⇒ 完全不碰 `sub-pos`，mpv 配置/默认值原样保留 |
| 用户在菜单里选了位置预设 | `pos_owned=true` ⇒ 之后每个文件加载都回写该值 |
| 用户用 mpv 自己的键位（`R`/`T`）改位置 | 观察器把新值**采纳**进 state 并保存，下次编辑不会覆盖回去 |
| 用户「恢复默认」 | 两轨都按 mpv 默认值（100/0）回写并取得归属权 |
| `end-file` 时 mpv 按 `reset-on-next-file` 重置 | 窗口期内**禁止采纳**（那不是用户意图），`file-loaded` 应用完再解除 |

观察器（`adopt_external`）用 `expected_value` 记录「本脚本最后写入值」，
以此区分「自己写的」与「外部改的」；写入统一走 `write_prop`。

### 6.3 不重叠（`pos_min_gap`，默认 25）

- 实测一档（25 个 sub-pos 单位）≈ 84px（640×360 下），足够放两行字幕。
- **`push_other_away(target_pos)`**：用户设位置后若与另一轨距离 < `o.pos_min_gap`，
  把**另一轨**推到最近的不重叠位置（候选 `target±gap`，限定 0-100，同距取较小值），
  并对该轨取得归属权。目标轨位置永不被改动，OSD 提示「次字幕已避让至 75%」。
  ⚠ 实现坑：`push_other_away` 内有局部变量 `o`（= `other().pos`）遮蔽选项表，
  `local gap = o.pos_min_gap` 必须在遮蔽**之前**取出。
- **加载/复位不做强制分离**：mpv 默认本身不重叠；若用户配置把两轨设成同一位置，
  那是用户的选择，脚本不抢方向盘（早期版本在加载期强制分离，正是踩坑来源之一）。

---

## 7. 本机字体枚举（字体选择器数据源）

```
font_dirs()  →  ~~/fonts, %WINDIR%/Fonts, %LOCALAPPDATA%/Microsoft/Windows/Fonts,
                /usr/share/fonts, ~/.fonts …
   ↓ utils.readdir（返回纯字符串数组）
font_files() → 过滤 .ttf/.otf/.ttc
   ↓ 签名 = 文件数:总字节
load_font_cache() → 命中即返回（~~/uosc-subtitle-style-fonts.json）
   ↓ 未命中：逐文件区间读取
parse_font_at()  → sfnt 头(12B) → 表目录(16B×n) → name 表 → 族名
                 → cmap 表 → 是否含 U+4E2D（中文字体判定）
   ↓
{ fonts = {...}, cjk = {...}, sig = "223:753984030" }
```

关键实现约束（都是踩过的坑）：

1. **TTC 内各字体的表目录偏移是相对「文件头」的绝对偏移**，不是该字体 sfnt 基址；
2. **cmap 子表解析必须带子表偏移**（msyh 的 format 4 在 off=28，固定从表头读会全漏检）；
3. 族名取 `nameID 16`（Typographic Family）优先于 `nameID 1`；Windows/Unicode 平台优先；
4. 图标字体按族名关键字过滤（`icon/material/mdl2/uosc/modernx/wingding/webding`）；
5. 竖排变体（族名以 `@` 开头）跳过；
6. 懒加载（首次打开选择器才枚举）+ 磁盘缓存（签名变化自动重扫，也可手动「重新扫描」）。

本机实测：223 个字体文件 / 719MB，**区间读取总耗时 < 0.5s**，119 款族名、51 款含中文。

---

## 8. 菜单系统（uosc 集成）

菜单 JSON 通过 `script-message-to uosc open-menu <json>` 发送；`type` 区分两个页面：

| 页面 | type | 内容 |
| --- | --- | --- |
| 主菜单 | `uosc_subtitle_style` | 目标切换 + 位置 + 缩放 + 字体 + 字号 + 粗体 + 描边粗细 + 描边颜色 + 快捷预设 + 其它 |
| 字体选择器 | `uosc_subtitle_style_fonts` | 中文字体 / 其他字体 两组 + 恢复原样 + 重新扫描 |

菜单项结构：`{title, hint, icon, value, active, keep_open, selectable, muted}`；
`value` 一律是 `script-message-to uosc_subtitle_style <入口> <参数>`（点击即回灌到脚本）。
已打开同类型菜单时改用 `update-menu`（避免重复 open 的动画抖动）。

图标名需存在于 `fonts/MaterialIconsRound-Regular.otf`（PUA cmap + rlig 连字三角树），
否则会渲染成字面文字——新增图标前用 fontTools 校验过（本文件用到的 20+ 个已验）。

---

## 9. 消息接口（完整）

| 消息 | 参数 | 作用 |
| --- | --- | --- |
| `open-menu` | — | 打开主菜单（无 uosc 时降级为循环切换 + OSD 列表） |
| `cycle` | — | 循环切换目标轨位置预设 |
| `target` | `main`/`sec` | 切换编辑目标轨 |
| `pos` | 0-150 | 设目标轨位置（自动避让） |
| `scale` | 0.1-3 | 设目标轨缩放 |
| `nudge` | ±整数 | 位置微调 |
| `font` | 字体名 / `reset` | 字体覆盖（多词名字自动拼回） |
| `size` | 数值 / `reset` | 字号覆盖（720p 等效像素） |
| `bold` | `on`/`off`/`reset` | 粗体 |
| `outline` | 数值 / `reset` | 描边粗细 |
| `outline-color` | `#RRGGBB` / `reset` | 描边颜色 |
| `color` | `#RRGGBB` / `reset` | 主颜色（sub-color） |
| `style-preset` | `big-bold`/`original`/`sync-other` | 快捷预设 / 同步到另一轨 |
| `open-fonts` / `rescan-fonts` | — | 字体选择器 / 重新扫描 |
| `reset` | — | 恢复默认（两轨） |
| `fix-override` | — | 把目标轨 override 修成 `scale`（用户设过 `no` 时的前置条件） |
| `preset-apply` | — | 立即把预设样式套到目标轨 |
| `preset-save` | — | 把目标轨当前样式存为预设并写缓存 |
| `preset-reset` | — | 恢复出厂预设（conf 的 `preset_*` 默认值） |
| `preset-toggle-colored` | — | 开关「仅彩色字幕时套用」 |
| `preset-toggle-dual` | — | 开关「双语字幕（双轨）保持原样」 |
| `preset-toggle-enabled` | — | 开关「载入时自动套用」 |
| `inspect` | — | 重新检测字幕样式并输出左上角报告 |
| `toggle-gray` | — | v1.0.6：开关「灰色字幕也自动转黑白」 |
| `toggle-all` | — | v1.0.6：开关「顶部/定位（`\pos`）字幕一并改样式」 |
| `letterbox-toggle` | — | v1.0.7：开关「上下黑边内显示字幕」 |
| `letterbox-refresh` | — | v1.0.7：立即重新检测上下黑边 |

> ⚠ **uosc 菜单 `value` 是命令字符串**，由 uosc 用 `mp.command()` 执行；mpv 命令
> 解析器把裸 `#` 当注释起始符，所以 `color #FFFFFF` 的参数会被整段吞掉，脚本收到
> 空参数并退化成「恢复字幕原样」。所有含 `#RRGGBB` 的 value 必须用 `menu_cmd()`
> 给参数加**双引号**（`color "#FFFFFF"`），含空格的字体名同理。

## 10. 预设样式与样式检测（载入时自动）

```
file-loaded ──► apply_all(false)（恢复记忆的位置/样式）
             └─► +inspect_delay(1.2s) run_inspect()
                     ├─ inspect_style()  检测主色/描边色/字体/字号/内封字体
                     │    ① 外挂轨：parse_ass_file()（[V4+ Styles] Default + [Fonts] 段）
                     │    ② 内封轨：sample_rendered_colors()（screenshot-raw 双帧差分）
                     ├─ is_colored_hex()   饱和度 max-min(RGB) ≥ colored_threshold(40)
                     ├─ 分支一：has_secondary_track() 且 preset.skip_dual
                     │     → 双语跳过：不套用、不改颜色（报告第三行说明原因）
                     ├─ 分支二：preset.enabled 且 (非 only_colored 或 colored)
                     │     → apply_preset()
                     └─ flash_tl(preset_report())  左上角三行报告，report_ms(6s) 后消失
```

**双语（双轨）默认不改颜色**：同时存在次字幕轨（`secondary-sid`）时直接跳过套用——
两条轨往往已各有配色，强行统一反而破坏双语可读性。`preset.skip_dual` 是运行时开关
（菜单「双语字幕保持原样」/ `preset-toggle-dual` 消息，与 only_colored/enabled 同模式：
切换即落盘），conf 的 `preset_skip_dual=no` 可改出厂默认。**手动 `preset-apply` 始终可用**。
E2E 用差分证明：同一个彩色 fixture，单轨（A）套用变白、双轨（E）保持黄色。

**数据源优先级**：外挂文件解析（精确）> 像素采样（内封可用，要求 `sub-text` 非空且
当前未处于我方 force 配色——force 会把 ASS 配色扁平化，采出来全是预设色）。

**预设缓存**：`~~/uosc-subtitle-style-preset.json`（enabled/only_colored/skip_dual/color/
outline_color/outline/font/size/bold）。启动时 `load_preset()` 读取并逐字段覆盖出厂值；
`preset-save`/`preset-reset`/三个开关都会立即落盘。状态文件（`uosc-subtitle-style-state.json`）
与预设文件**分离**：前者是「当前编辑到哪了」，后者是「要套用的目标样式」。

**左上角报告的对齐安全**：v1.0.17 起 `flash_tl` 走脚本私有 `osd-overlay`
（`\an7` 左上角锚点），**完全不碰** `osd-align-x/y`，也不占 `show-text` 消息栈——
旧实现「临时改对齐 + 定时器还原」会劫持其它 OSD 消息的位置、与其他 show-text
互相顶掉（v1.0.17 报障的堆显示根因，见 §25.3）。E2E / 单测有「对齐恒不变 +
报告进 overlay」断言（T32 / T57①）。

---

## 11. 测试体系

### 11.1 单元测试（`tools/sub-style-test.lua`，290 项）

自建 stub：`mp`（全局注入，非 `package.loaded`）、`mp.msg/utils/options`、
可 `seek` 的虚拟文件系统、计时器队列（`flush_timers()` 验证延迟设置）、
合成 sfnt/TTC 字节流（验证字体解析）。

覆盖：分轨模型 / 目标切换 / 共享通道 / 列表读改写 / 状态持久化与旧格式迁移 /
菜单 JSON / 字体解析（name 表、cmap format 4+12、TTC 绝对偏移、图标过滤、缓存命中与失效）/
描边 / 位置避让 / **稳态编辑不重建** / ASS 解析与 `&HAABBGGRR→#RRGGBB` /
像素采样（合成 bgr0 帧）/ 饱和度阈值边界（39 不彩色、40 彩色）/ 预设读写缓存 /
开关与恢复出厂 / `flash_tl` 对齐还原 /
**双语跳过与开关（T34-T35）/ 避让间距可配（T36）/ 报告时长可配（T37）** /
v1.0.6 灰阶识别与共享样式表覆盖 / v1.0.7 黑边贴合（T48-T51）/
v1.0.8 全内封轨检查（T52，13 条：报告统计、切轨重检、灰色识别关闭仍套用、
标准白字 / 外挂 / 开关关闭保持旧行为）/
v1.0.9 内封定位 ASS 通道（T53，31 条：`sub-ass-extradata` 的 `PlayResY`/`Style`
解析、无偏差不写 `Fontsize`、缩放与字号折算、`sub-scale` 归 1、
`sub-font-size` 折入倍率、失效覆盖清理、±1px 连续微调与上下限、
点回基线清掉无效 `Fontsize`、外挂 ASS / 无样式表零回归、
`ass-fontsize-toggle` 开关、菜单入口、黑边按 ASS 原始字号估算盒高、
`size-step` 写全局预设）。

T48-T51 用 32×200 合成帧（上下各 12 行纯黑、中央 128 灰）走 `screenshot-raw('video')`
逐行亮度检测，覆盖：主轨 100 / 次轨 0 / 两轨限缩倍率 / `sub-margin-y` 居中且为整数 /
开关关闭还原基线 / 手动改位置缩放与外部改属性让位 / `reset` 与 `end-file` 还原 /
暗场、无黑边、黑边过薄、单侧黑边四类误判守卫 / 菜单入口。
其中 `t48-report-restored-after-osd-nudge` 验证黑边重绘的 OSD 微扰不会清掉左上角检测报告。

变异验证（2026-10-22，证明上述新用例有牙）：
双语跳过恒不生效 → 3 用例红；`pos_min_gap` 硬编码 25 → T36 红；
`report_ms` 硬编码 6000 → T37 红。

### 11.2 真机 E2E（`tools/sub-style-e2e.py`）

**阶段一（双字幕轨 + 视觉判据）**：25 条探针断言 + 截图波段分析
（主字幕带 y136-161、次字幕带 y220-244，证明分轨字体/字号互不影响）。

**阶段二（字幕流连续性回归）**：多句 fixture（每 2s 一句），
按 `playback-time` 逐句校验「显示文本 == 期望事件」，
覆盖基线 / 字号编辑后 / 字体编辑后三个窗口（实测各 15 个采样 0 失配）。

**阶段三（预设样式五用例，每次独立运行）**：

| 用例 | fixture | 预期 | 断言 |
| --- | --- | --- | --- |
| A | colored（主色 #FFFF00） | 套用出厂预设 | override=force / 粗细 2 / 白字；左上角报告出现；字幕带黄→白 |
| B | multi（白字） | 保持原样 | override=scale / 粗细 0.5；报告出现；字幕带仍白 |
| C | multi | 修改并保存 | preset.json 落盘含 #FF00FF/#00FF00/4；当前轨样式不被 save 反向覆盖 |
| D | colored + C 的缓存 | 套用缓存预设 | sub-color=#FF00FF / 粗细 4；字幕带出现洋红像素 |
| E | colored + 次轨（双语） | 双轨跳过不套用 | `dual-track-present`（防真空：确认 secondary-sid 真的加载）/ override=scale / 粗细 0.5；报告出现；字幕带**保持黄色**（与 A 同 fixture 差分） |

> ⚠ 每个用例前必须清 `uosc-subtitle-style-state.json`：persist=true 会让上一个用例退出时
> `save_state()` 写下的状态被下一个进程继承（产品设计，测试要干净起点）。
> ⚠ 视觉判据依赖 Pillow，用系统 Python（`C:\Python314\python.exe`）运行 E2E。

**阶段四（v1.0.6 回归，`sub-style-probe-pos.lua`）**：`sub-style-smoke-pos-gray.ass`
把灰色主色 `#8B8B8B` 和带 `\pos` 的顶部字幕放进同一夹具，10 条断言集中复现用户报障：
灰色自动转白、顶部 `\pos` 字幕随样式表变色、`color "#000000"` 不再被注释吞掉、
`FontName` 写进共享列表。顶部字幕像素由 `screenshot-raw` 差分统计。

**阶段五（v1.0.7 黑边贴合，`sub-style-probe-bars.lua`）**：
用 Pillow 生成 640×360、上下各 24px **编码进画面**的黑条图片当视频帧，加载双轨 SRT
（普通对白，无 `\pos`），命令行给 `--sub-margin-y=80` 让关闭贴合时字幕明显压在画面上。
探针**轮询**等自动检测落定（图片 + pause 模式 `file-loaded` 会晚到，固定延时会造成
「先关开关、timer 后到」竞态），然后对比开关前后 `screenshot-raw` 差分像素分布。
本机实测：

| 状态 | 上黑边 top | 画面区 mid | 下黑边 bottom |
| --- | --- | --- | --- |
| 关闭贴合（BASE） | 362 | **653** | 0 |
| 开启贴合（FIT，`scale=0.72`、`margin=2`） | 230 | **0** | 319 |

画面区差分归零，即字幕完全不遮挡视频内容；上下黑边各有一条字幕。
Python 侧另解析 `BARS BASE/FIT` 行做独立复核，不依赖探针自身判定。

> ⚠ 第三方 submodule（`uosc_danmaku` 等）自身的 Lua error 由 `lua_errors()` 按日志
> 标签隔离，被测脚本与探针的任何报错仍然 FAIL；PASS 明细里显式输出忽略行数。

### 11.3 配置门禁（`tools/sub-style-conf-verify.py`）

**mpv conf 不支持行尾注释**（2026-10-22 真机踩坑，冒烟测试才发现）：
`preset_enabled=yes  # 注释` 会把「yes  # 注释」整段当值——布尔/数值项报
`error converting value` 并回落到脚本默认值（**默认值恰好等于期望值时被巧合掩盖**，
E2E 全绿但配置实际没生效）；字符串项则静默把注释吃进值里（`preset_color` 变成
`"#FFFFFF  # 预设主色"`，包含匹配的断言也发现不了）。

门禁按 mpv 解析语义静态复算 conf：R1 键集合与脚本 o 表对齐 / R2 布尔项必须恰好
yes|no|true|false / R3 数值项必须能 parse / R4 字符串项值含 `#` 即报（候选列表键
除外；单色键必须恰好一个 `#RRGGBB`）。变异验证：布尔与单色字符串两类行尾注释均能被抓。
**conf 的注释一律写在独立行。**

### 11.4 尺子纪律（截图不是纯字幕画面）

- 每张截图前先 `show-text ''` 清 OSD——否则 OSD 文字带会与字幕 tiny text 差 2px 被合并
  （**预设报告的探针例外**：报告正是被测对象，用 `subtitles+osd` 一并截取）；
- uosc 底部 UI 区（y>300）与顶栏（y<40）会混入 → 用**按 y 区间找带**代替带序索引；
- 所有 lavfi 真机测试必须 `--watch-later-dir=<tmp> --save-position-on-quit=no --no-resume-playback`
  （否则 watch-later 的 resume 状态会让 file-loaded 多次触发、偶发提前 EOF）。

---

## 12. 关键实证结论（本机，mpv v0.41）

| 结论 | 影响 |
| --- | --- |
| `sub-pos` 地理：5→y9-33 贴顶 / 25→y52-77 / 50→y136-161 / 75→y220-244 / 100→y304-328；**92 一带压 OSC 进度条** | 位置预设据此标定，不做 92 档 |
| `sub-pos/sub-scale` 无 UPDATE flag 但**即时生效** | 位置/缩放不需要重建 |
| `sub-font-size` 无 UPDATE flag，**同 tick 设属性 + 触发重建会读到旧值** | override 的最终值必须延迟一个 tick |
| `configure_ass` 只在 osd_res 变化时重跑 | 用 OSD 微扰推动重配置（0.2s 生效） |
| `sub-reload` 对**内封**字幕直接失败（`cmd_track_reload` 只处理 external） | 不能作为通用重载手段 |
| 重建会打断内封字幕流（外挂靠 preload 免疫） | 架构上「能不重建就不重建」 |
| ffmpeg `ass_probe` 只读首 13 字节 | 外部 .ass 首字节必须是 `[Script Info]`，前置注释会打不开 |
| `script-message-to` 是**异步入队**派发 | 长任务（如首次冷枚举字体）会推迟目标脚本的消息处理；测试等待要覆盖最坏路径 |
| 首次字体枚举冷扫 ~~/fonts（719MB）可超过 1.5s | 探针对首次 `open-fonts` 的检查等待放到 3.5s |
| Pillow 只在系统 Python（`C:\Python314`）可用 | E2E 视觉判据须用系统 Python 跑；缺 PIL 时明确退出 |
| **mpv conf 不支持行尾注释**（`key=value  # 注释` 整段被当值） | conf 注释一律独立行；`sub-style-conf-verify.py` 门禁防回归（布尔报错回落默认值、字符串静默吃注释，都会被默认值/包含匹配巧合掩盖） |
| `mp.command('... color #FFFFFF')` 里 `#` 起注释，参数整段丢失 | uosc 菜单 value 必须 `menu_cmd()` 加双引号；实测裸值收到 `["color"]`，加引号收到 `["color","#FFFFFF"]` |
| `force` 对带 `\pos` 的 `explicit` ASS 事件完全无效 | 顶部 signs 不换字体/颜色；`strip` 会丢 `\pos`；只有 `sub-ass-style-overrides` 的 `FontName/PrimaryColour/OutlineColour` 能改（TOP 黄 1037px → 白 727px 实证） |
| `sub-margin-y` 是 INT，`set_property_native` 传 `2.4` 被静默忽略（属性停在 80），传 `5` 生效 | `compute_barfit` 的 margin 必须四舍五入；本 bug 曾让「属性看得到、画面不动」 |
| 示例视频 3840×2160 上下各 120px 黑条是**编码进画面**的，`osd-dimensions.mt/mb=0` | mpv 原生 margins 帮不上忙；只能逐行亮度扫描视频帧。实测自动贴合后 `scale=0.6`、`margin=2` |
| 灰色 `#8B8B8B` 饱和度为 0，旧「彩色」判据会当成标准白字黑边跳过 | `is_gray_hex()` + `preset_include_gray` 单独识别非纯白/纯黑灰阶 |

---

## 13. 已知边界

1. **粗体不分轨**（mpv 无分轨粗体通道），加粗会触发一次解码器重建；
2. **图形字幕（PGS/VOBSUB）** 不走 libass，位置/缩放/样式均不可调（菜单会提示）；
3. **force 模式的副带效果**：目标轨普通对白幕同时按 `--sub-*` 配色渲染；
   带 `\pos` 的 signs 因 `explicit` 豁免，不受 force 影响 —— v1.0.6 起可用
   `style_override_all=yes` 改写 `sub-ass-style-overrides` 让它们一起变（两轨同变）；
4. **首次样式编辑**必然重建一次（进入 force），此后稳态编辑零重建；
5. 字体族名以 sfnt name 表为准；若某字体族名与实际渲染名不一致，可能匹配失败；
6. **次字幕若是文本字幕（SRT）或处于 `strip` 模式**，其外观由共享的 `--sub-*` 通道决定，
   因此调主字幕的字体/字号会连带影响它的外观（位置不受影响，位置是分轨的）。
   这是 mpv 的「转换/剥离渲染」机制，非本脚本引入。
7. **像素采样的边界**：要求字幕正在显示且当前未处于我方 force 配色；
   若整段采样窗口落在同一句上（长句），采到的可能只是局部像素（已把窗口拉到 3s+ 缓解）；
8. **preset-save 与自动套用的竞态**：载入后 `inspect_delay`（1.2s）内手动改样式再存预设，
   可能被随后触发的自动套用覆盖——属极端时序，正常编辑远晚于该窗口；
9. **E2E 各用例间**：`persist=true` 会跨进程继承状态，测试每个用例前必须清
   `uosc-subtitle-style-state.json`（否则上个用例的 force/白字会被带进下个用例）。
10. **conf 行尾注释**（见 §11.3）：mpv 不支持 `key=value  # 注释`；改 conf 后
    必须跑 `python tools/sub-style-conf-verify.py` + 真机冒烟（grep `error converting`）。
11. **带 `\pos` 的 explicit ASS 事件位置不可调**：`sub-pos` / `sub-scale` /
    `sub-margin-y` 对它全部豁免（本机对示例视频做 9 组参数标定，字幕盒 y 范围恒为
    1858..2038）。黑边贴合只承诺普通 ASS 对白 / SRT / 双轨默认位置；这类 signs
    保持原位，不 strip、不重写事件（strip 会丢定位）。
12. **黑边检测的画面依赖**：靠 `screenshot-raw('video')` 逐行亮度，若画面尚未渲染
    （刚 file-loaded / 全黑淡入）会检测失败；中央亮度守卫防整帧暗场误判，
    失败时不改写任何属性，可用菜单「重新检测上下黑边」手动触发。
13. **`sub-ass-style-overrides` 列表变化会重建一次解码器**：这是覆盖 `\pos` 字幕的
    代价；不希望两轨同变或想零重建时，关掉「顶部/定位字幕一并改样式」。

---

## 14. 检测与布局增补（v1.0.3 ~ v1.0.5）

> 本节记录 §10 之后新增的三条链路：**检测重试**、**auto 标记**、**双语布局**，
> 以及彩色判定的像素阈值演进。§10 讲的是「怎么检测」，本节讲的是「检测失败之后怎么办」。

### 14.1 检测的重试链（v1.0.3）

检测原先只在 `file-loaded` + `inspect_delay`（1.2s）跑一次，字幕没就绪就**永久失败**。修后：

- `run_inspect` 在 `inspect_style` 返 `nil` 时按 `inspect_retry_delay` 重试，上限 `inspect_retries` 次；
- 观察 `sub-text`：**第一句对白由空转非空即触发检测**（对应需求「按第一句底部对话开始识别」）；
- `inspect_armed` 门：首检跑过之前观察器不触发。否则会抢在 `inspect_delay` 前就把字幕转黑白，
  E2E 用例 A/F 的早期截图会红；
- `inspect_gen` 防切文件时旧链继续跑；`inspect_done` 防每句对白重跑；`reset_style` 后重检；
  手动 inspect 强制重检（`allow_retry=false`）。

### 14.2 seek 后重新检测（2026-10-27 修复）

**症状**：片头是 OP/ED 没有底部对白时打开，然后 seek 进正片，彩色字幕**不再被替换**。

**根因**：重试额度是**每文件一次性**的。内封字幕走像素采样，字幕未渲染时 `total==0` → 返 `nil`；
片头 15s 内把额度耗尽后，seek 到正片也**无法再排重试**，一次采样失败就永久放弃。
（外挂 ASS 走文件解析、不受影响，**只有内封会**。）

**修法**：

- `seek` 事件（0.3s 去抖）在 `not inspect_done and inspect_armed` 时刷新 `inspect_attempts=0` 并 `run_inspect`；
- `sub-text` 观察器用 `sub_text_was_empty` 识别「空→非空」的新段，同样刷新额度；
- 新增 `inspect_total` + `INSPECT_TOTAL_CAP=100` 硬上限，防止无界截图；
- `reset_style` / 手动 inspect 也重置总额度。

**测试陷阱**：测「重试兜底」必须让**第一次采样失败**。把「字幕已渲染」设在 seek 之前，
首采即成功、根本走不到重试额度 ⇒ 用例无牙（第一版 T47 就这么写的）。
真实时序是 seek 落地后、字幕**下一帧**才画出来。
另：`sub-ass-override=force` 在**延迟重建定时器**里才写，断言前须再 `flush_timers()`。

### 14.3 彩色判定的像素路径（v1.0.4 修复细彩描边）

外挂 ASS 直接解析 `Default` 样式与 `[Fonts]` 段；内封只能靠 `screenshot-raw` 双帧差分成色
（要求 `sub-text` 非空且当前未处于我方 force）。

判定式：

```
is_colored_hex(主色) or is_colored_hex(真实暗描边)
  or (accent ≠ 主色 and accent 占比 ≥ colored_outline_min[默认 0.5%])
```

- **主色或描边色任一饱和即彩色**（白字 + 紫描边 `#481081` 也判为彩色 → 转黑白）；
- 细彩描边占比常 <2%：实测 `06.mkv` 粉描边 `#ED74CF` 仅 **0.87%**，
  旧的 2% 阈值把它漏判成「非彩色、保持原样」。阈值因此降到 0.5% 且可配；
- `outline_from_accent` 守卫：防止抗锯齿 fringe 被当成描边色而误判；
- 报告新增「饱和 `#xxxxxx`」一行，便于现场核对判定依据；
- **仅彩色才套用预设**，白字保持原样；**双语默认不改颜色**——
  `has_secondary_track() and preset.skip_dual` 时跳过并在报告里说明原因。
  该开关三路可达：`preset-toggle-dual` 消息 / 菜单项 / conf `preset_skip_dual`。

报告用 `flash_tl` 显示在左上角，时长 `report_ms`（6s）；v1.0.11~v1.0.16 的实现是
临时改 `osd-align` 用完还原，**v1.0.17 起改脚本私有 `osd-overlay`，不再碰对齐**
（§25.3）。

### 14.4 `auto` 标记：防跨文件串台

轨上加 `auto` 标记，语义是「这条轨的样式是脚本自己套的」：

| 动作 | `auto` |
|---|---|
| 彩色检测自动套用 | `true` |
| 用户手动改样式 | `false` |

`file-loaded` 时先 `clear_auto_style` 清掉带 `auto` 的轨，再 `apply_all` ⇒ 新文件从**原样**起，
这也保证内封轨的像素检测能看到影片原配色。用户手动设过的样式不带 `auto`，仍跨文件持久。

### 14.5 中日双语布局 `dual_layout`（默认开）

- `compute_layout()` 识别「一条中文 + 一条日文」：内封读 `track-list.lang`；
  **外挂轨的 `lang` 恒为 `nil`**，只能从文件名猜（`.chi.` / `.jpn.` / `.sc.` / `（JP）` / `（CHS）`）；
- 布局：日轨置底（`pos=100`）并 ×`dual_layout_scale`（0.8），中轨放它上方（`100 - pos_min_gap`）；
- 结果写进 per-file 覆盖层 `layout`：**不写状态文件、不跨文件泄漏**；
  `set_pos` / `set_scale` / `adopt_external` 都把 `layout` 置 `nil`（用户一动手就退出自动布局）；
- 与颜色预设**正交**（一个管位置缩放，一个管颜色）；
- **`\pos` 注释幕对 `sub-scale` 豁免**：scale 1→0.4 时对白行高 30→11，而 `\pos` 注释行恒定 30。

### 14.6 E2E 视觉尺子军规

- 截图前先 `show-text ''`，否则 OSD 残留会污染判据；
- 按 y 区间找字幕带：排除顶栏 `y<40` 与底栏 `y>348`；
- **每个用例前删 `uosc-subtitle-style-state.json`**：`persist=true` 会跨进程继承，
  上个用例的 force/白字会被带进下个用例；
- 双语用例（E）必须加 `dual-track-present` 断言，否则「没找到第二轨」也会静默通过；
- 视觉判据用**同 fixture 差分**：单轨 A 变白 vs 双轨 E 保持黄。

### 14.7 仓库与发布

- 独立仓库 <https://github.com/awujiana/uosc_subtitle_style>（AGPL-3.0，v1.0.0 → v1.0.5；
  v1.0.5 起仓库根带 `version.json` 标准清单）。仓库 = `scripts` + `script-opts` + `docs` + `tools`。
- 安装 = 把 `scripts/uosc_subtitle_style.lua` 拖进 mpv 配置目录的 `scripts/`
  （别套成 `scripts/scripts/`），conf 放 `script-opts/`。
- **自 v1.0.5 起 Release 不打包 zip**：直接上传 `uosc_subtitle_style.lua` +
  `uosc_subtitle_style.conf` 两个文件；`version.json` 只留在仓库根，不作为 Release 资产。
- **跨仓库同步前先 diff 基线**：主项目 ↔ 独立仓库的 script/test/fixture 同源可整文件覆盖，
  但 e2e 是**仓库模式变体**（仓库版 `--config-dir=ROOT`，主项目版是用户配置模式），
  直接 `cp` 会悄悄毁掉仓库模式。做法：`git checkout HEAD -- <file>` 恢复仓库版，
  再按仓库版重打（fixture 路径用 `ROOT` 而非 `PORTABLE`），改完 `cmp` 逐个校验。

---

## 15. v1.0.6：四条报障的根因与修复链路

用户报障：点击样式没反应 / 字体切换后内封与外挂字幕都没变化 / 点主颜色左上角显示
「恢复字幕原样」/ 顶部对话字幕有时不转黑白 / 主颜色没有黑色 / 灰色字幕也要自动转黑白。

| 现象 | 实证根因 | 修复 |
| --- | --- | --- |
| 点主颜色变成「恢复原样」 | uosc 菜单 value 是命令字符串，`mp.command()` 把裸 `#FFFFFF` 当注释，参数丢失 → `set_color(nil)` | `menu_cmd()` 给含 `#`/`;` 的参数加双引号；注册器兼容无 `#` 的裸 hex |
| 字体/主色对内封 ASS 无效；顶部字幕不变 | `force` 只覆盖 `!explicit`，示例视频 `sid=3` 是带 `\pos` 的 explicit ASS；实测 force 前后差分像素不变 | `style_override_all` 打开时把 `FontName/PrimaryColour/OutlineColour` 写入 `sub-ass-style-overrides` |
| 灰色 `#8B8B8B` 不自动转黑白 | 旧判据只看饱和度，灰阶饱和度为 0 被当成「标准白字黑边」 | `is_gray_hex()` + `preset_include_gray` + `needs_preset()`，并加 `toggle-gray` |
| 点完样式菜单就关、看不到选中态 | uosc 根级 `keep_open` 未开，且改完没有刷新菜单 | 根级 `keep_open=true`；`flash()` 调 `refresh_menu()`（`update-menu` 保留滚动与搜索状态） |

同时：`colors` 候选补 `黑=#000000` 与三级灰阶（脚本内 `o.colors` 默认值同步，
避免无 conf 环境缺黑色）；新增 `toggle-all` 让用户可以退出「共享样式表」模式。

回归：`tools/sub-style-smoke-pos-gray.ass`（灰主色 + `\pos` 顶部事件）、
`tools/sub-style-probe-pos.lua`（10 条真机断言）、E2E 阶段四、
`sub-style-probe.lua` 的判据从 `font-not-leaked-to-shared-list` 改成
`font-in-shared-list-for-pos-signs` + `toggle-all-clears-shared-style`
（视觉分轨字体断言前先关共享覆盖，否则主轨像素会被共享 `FontName` 带偏）。

---

## 16. v1.0.7：视频内嵌上下黑边贴合

### 16.1 为什么必须自己检测黑边

示例视频 `Dead-End...mkv` 是 3840×2160，上下各 120px 黑条**编码在画面里**，
`osd-dimensions.mt/mb = 0`；`sub-use-margins` / `sub-ass-force-margins` 处理的是
窗口/全屏 letterbox，对这类 baked-in bars 完全无效。只有读视频帧像素才知道黑条在哪。

### 16.2 检测与布局

```
detect_bars(screenshot-raw('video'))
  逐行平均亮度 = 0.299R + 0.587G + 0.114B（列步长 letterbox_sample_step）
  守卫：中央 40%~60% 平均亮度 < dark_luma×2 ⇒ 整帧暗场/淡入淡出，返回 nil
  顶部扫前 45% 的连续暗行、底部倒扫后 45% ⇒ top_frac / bottom_frac
        ↓ compute_barfit（纯函数，可单测）
  min_bar 过滤过薄黑边；取上下较薄一侧 bar_frac
  usable_px = frame_h × bar_frac × (1 - pad)
  unit      = sub-font-size × 1.2 × (frame_h / 720)      # 实测字幕盒高估算
  scale     = clamp(usable_px / unit, 0.1, 3)，且不超过 1（黑条够宽不放大）
  margin_y  = round((frame_h×bar_frac - unit×scale) / 2 / (frame_h/720))   # 必须取整
        ↓ apply_all
  主轨 sub-pos=100 / 次轨 secondary-sub-pos=0，两轨 scale 相同
  共享 sub-margin-y = margin_y（上下对称，一条 margin 同时服务两轨）
        ↓ nudge_reconfigure()
  sub-margin-y / sub-scale 无 UPDATE flag，需 show-text ' ' 60 触发 configure_ass
```

### 16.3 生命周期（per-file 覆盖层，不落状态文件）

- `barfit` 只在当前文件有效，优先级高于 CN+JP 双语布局；
- `barfit_gen` 在 `end-file` / `file-loaded` 自增，作废上个文件遗留的检测定时器；
- 触发时机：`file-loaded` 后 `inspect_delay + letterbox_delay`；菜单
  「重新检测上下黑边」可随时手动重跑；
- **让位**：用户手动 `set_pos` / `set_scale`、`adopt_external`（r/t 键或别的脚本改属性）、
  `reset_style` 都会 `disable_barfit()`；
- **还原**：`disable_barfit()` 把共享的 `sub-margin-y` 还回 `baseline.margin_y`
  并 `nudge_reconfigure()`，否则会跨文件泄漏、且画面停在上个位置不动；
- **报告不受微扰影响**：v1.0.11~v1.0.16 的空白微扰会清掉 show-text 报告、
  需要在 `refresh_barfit()` 末尾补发一遍；**v1.0.17 起报告是独立 `osd-overlay`，
  微扰清不到，补发路径已删**（§25.3）。

### 16.4 配置（`script-opts/uosc_subtitle_style.conf`）

`letterbox_fit` / `letterbox_min_bar` / `letterbox_dark_luma` / `letterbox_pad` /
`letterbox_sample_step` / `letterbox_delay`，默认开启、菜单可关。

### 16.5 硬边界与真机结果

带 `\pos` 的 explicit ASS 事件对 `sub-pos` / `sub-scale` / `sub-margin-y` 全部豁免，
保持原位（v1.0.7 当时确认的实现范围，不 strip、不重写事件）；窗口 letterbox 交给 mpv 原生。
> ⚠ **v1.0.11 已更新**：不 strip、不重写事件的前提不变，但改由 `PlayResY` 覆盖让
> `\pos` 对白可整体位移、落进黑边。见 §20，本节的「保持原位」只描述 v1.0.7 结论。

| 场景 | 结果 |
| --- | --- |
| 合成 640×360 上下 24px 黑条 + 双轨 SRT | BASE 画面区 653 字幕像素 → FIT **0**；上黑边 230 / 下黑边 319（E2E 阶段五） |
| 示例视频 4K 上下 120px 黑条、内封 ASS | 自动检测 `scale=0.6` / `margin=2` / 主轨 `pos=100`，无脚本报错，播放不中断（osd mt/mb=0） |

E2E 阶段五还会校验 `sub-margin-y` 是整数 —— 这是真机踩过的坑：
`mp.set_property_native('sub-margin-y', 2.4)` 会被 mpv 静默忽略。

## 17. v1.0.8：所有的内封字幕都要被检查

### 17.1 报障与真机事实

用户截图（示例 `Dead-End...mkv`）：左上角报告
`内封字幕(像素采样)：主色 #8B8B8B · 描边 #000000 · 饱和 #001A29` /
`非彩色字幕，保持原样` —— 灰色内封字幕没有转成白字黑边。

两个独立原因叠加：

1. **截图里的文案是 v1.0.5 旧版**（新版为「非彩色字幕，保持原样（标准白字黑边）」）。
   自更新器曾把本地 v1.0.7 降级成远端 v1.0.5，用户当时 mpv 内存里跑的是旧脚本；
   该事故已由 `ae34ba8`（`@version` 版本守卫 + 禁止降级）修复，**需要重启 mpv 才加载新脚本**。
2. 即便加载新版，检测范围仍不完整：`inspect_style()` 只看**当前选中的一条轨**
   （`current_sub_path()` 取 `sid`/`secondary-sid`），成功后 `inspect_done=true`
   使本文件不再重检；套用又依赖「彩色 / 灰阶」两个窄颜色判据。

真机实测（`screenshot-raw` 探针，2026-11-05）：这支 4K MKV **有 42 条内封字幕轨**
（`id=1..42`，当前 `sid=3`）。旧逻辑只检查 1 条，其余 41 条切换过去时永远不会被检查，
也不会按规则套用样式。这是「所有的内封字幕都要被检查」的直接依据。

### 17.2 实现

| 新增 | 作用 |
| --- | --- |
| `internal_subtitle_tracks()` | 枚举 `track-list` 中 `type=sub` 且 `external=false` 的全部轨，按 id 排序 |
| `current_internal_id()` | 当前目标轨若是内封，返回 id；外挂返回 nil |
| `inspected_internal` | per-file 账本（key=轨 id），`file-loaded` 时清空 |
| `is_standard_black_white(info)` | 唯一保留原样的内封例外：非彩色 + 主色各通道 ≥ 235 |
| `sid` / `secondary-sid` 观察器 | 切到尚未检查过的内封轨 → 重置 `inspect_done`、刷新重试额度、重跑检测 |

检测报告新增一行 `内封字幕轨：共 N 条，已检查 M 条（当前 X），待检查 …`；
待检查列表**最多列 6 个 id**，其余用「等 N 条」概括 —— 42 条轨全列会把左上角 OSD 撑出屏幕。

切轨重检前必须先 `clear_auto_style(state.main/sec)` + `apply_all(false)`：
内封像素采样要求「还没被我们的 force 白字覆盖」，否则 `wants_force()` 为真会让
`inspect_style()` 直接放弃采样，看起来「检查过了」其实什么都没采到。
`clear_auto_style` 只清 `auto=true`，用户手动设过的样式不动。

### 17.3 套用判据（不破坏历史规则）

`needs_preset()` 顺序不变，只在末尾追加内封分支：

```
only_colored=false → 一律套用
info.colored       → 套用（白字+彩描边 / 薄彩描边 / 饱和阈值边界）
include_gray && is_gray_hex(color) → 套用（v1.0.6；区间放宽到亮度 [30,235]）
preset_all_internal && 当前是内封轨 && !is_standard_black_white(info) → 套用（v1.0.8）
其余 → 保持原样
```

- 外挂字幕不受 `preset_all_internal` 影响（样式来自文件解析，用户常有意保留配色）。
- 「标准白字」例外**不查描边色**：像素采样会把少量高饱和抗锯齿 fringe 记成 accent
  并派生 `outline_color`（白字 + 0.33% 粉边），拿它判「非黑描边」会误转；
  真彩描边由 `info.colored` 负责，T46b 守卫继续有效。
- `preset.skip_dual`（双语双轨保持原样）与「检查」是两件事：双轨仍会全部检查并报告，
  只是不改颜色（用户此前确认的默认行为）。

### 17.4 配置与真机结果

`script-opts/uosc_subtitle_style.conf` 新增 `inspect_all_internal=yes` /
`preset_all_internal=yes`，两项都关即回到 v1.0.7 行为（T52 有回归断言）。

真机（示例视频，`--pause=yes --start=00:12:30`，`persist=no` 隔离状态文件）：

```text
INTERNAL_TRACKS=42 IDS=1..42
SID=3  SUB_COLOR=#FFFFFFFF  ASS_OVERRIDE=force  SHARED_PRIMARY=true
```

即灰色内封字幕被检出并套用，`PrimaryColour=&H00FFFFFF` 已写入共享
`sub-ass-style-overrides`（带 `\pos` 的顶部字幕 / signs 也会变色）。
`uosc_danmaku` 的 `sites/iqiyi.lua:17` 报错是第三方 submodule 已知问题，与本次改动无关。

---

## 18. v1.0.9：内封定位 ASS 的缩放 / 字号通道与 ±1px 微调

### 18.1 报障与真机定位

用户报障：菜单里「上移/下移 5%（微调）」和「整体缩放 ×0.80/×1.00/×1.25/×1.50」
点了都没反应，只有切换字体生效；同时要求「上下黑边视频默认把字幕缩小到能放进黑边、
嫌小可以点放大并保存」，并质疑整体缩放不能精准放大字号。

真机（示例 MKV `--pause=yes`，seek 到 `t=120` 有字幕，注入诊断脚本逐项写属性再取
`screenshot-raw` 差分）结论：

```text
BEFORE       pos=150 scale=1.5 margin=34 fontsize=60 px=5408
nudge -5  →  pos=145 scale=1.5                    px=5408   ← 画面不变
scale 1.5 →            scale=1.5                 px=5408   ← 画面不变
size 60   →                        fontsize=60  px=5408   ← 画面不变
font Arial →  sub-ass-style-overrides/FontName    px=7825  ← 只有这条变了
```

`--no-config` 隔离复验：带 `\pos` 的 **explicit ASS 事件**对 `sub-pos` /
`sub-scale` / `sub-font-size` 全部豁免；`sub-ass-style-overrides` 的 `FontName` /
`Fontsize` 有效。`sub-pos` 初值已是 `POS_MAX=150`，`nudge +5` 被 `clamp` 静默吞掉，
是「下移没反应」的第二个独立 bug。

### 18.2 为什么用 `Fontsize` 而不是 `ScaleX/ScaleY`

`sub-ass-style-overrides` 支持 `ScaleX` / `ScaleY`，看起来更像「相对倍率」，但真机
实测 `125` / `150` 时字幕**直接消失**（超出 ASS 事件布局盒被裁），不适合作为倍率通道。
`Fontsize` 稳定且支持小数：`18 → 18.5 → 19` 时字幕盒高度 `114 → 118 → 122px`，
足以承载 ±1px 精细调节。

基准字号不再硬编码 720p 比例：mpv 在有 ASS 轨时暴露 `sub-ass-extradata`
（ASS 头全文），`ass_style_info()` 从中读 `PlayResY` 与 `Style: ...,Fontsize`，
取 `Default` 样式字号为 `base_units`、`max` 为盒高估算用；读不到时才退回
`size_baseline × ass_fontsize_ratio` 兜底。示例 MKV 实测：

```text
PlayResX: 384   PlayResY: 288   Style: Default,Microsoft YaHei,21,...
```

### 18.3 折算与双叠加防护

```text
factor      = (target_style.size / baseline.size) × effective_scale()
Fontsize    = base_units × clamp(factor, 0.02, 20)
sub-font-size = (target_style.size or baseline.size) × (通道激活 and effective_scale() or 1)
sub-scale / secondary-sub-scale = 1     （仅通道激活时）
```

- `effective_scale()` 优先取 `barfit.scale`（黑边限缩），否则取目标轨 `layout`/`cur().scale`。
- `factor == 1` 时**不写** `Fontsize`：否则会把 ASS 里多个 Style 的原始字号层级压平成
  单一值（真机 E2E 关闭黑边贴合后暴露出残留 `Fontsize=20`，已修 + T53 回归）。
- `force` 模式下 `Fontsize` 管 explicit 事件、`sub-font-size` 管普通对白，互不叠加；
  `scale` 模式下若同时保留 `sub-scale=1.5` 与 `Fontsize=36`，普通对白会被双叠加
  `16px → 37px`。故通道激活时把两轨 `sub-scale` 归 1，倍率统一折进两条通道。

真机叠加实验（`--no-config`，同一帧）：

```text
EXP 00-baseline          top(n=1143 h=16)  bot(n=1616 h=16)
EXP 01-scale1.5          top(n=1143 h=16)  bot(n=3362 h=25)
EXP 02-fontsize36        top(n=2348 h=25)  bot(n=3362 h=25)
EXP 03-scale1.5+fs36     top(n=2348 h=25)  bot(n=7351 h=37)   ← 双叠加
```

### 18.4 黑边贴合扩展到内封定位 ASS

v1.0.7 的 `barfit.scale` 只写 `sub-scale`/`sub-margin-y`，对 `\pos` 事件无效。
v1.0.9 让 `effective_scale()` 直接读 `barfit.scale`，因此限缩倍率自动进入
`Fontsize`；`compute_barfit()` 新增 `unit_px` 参数，内封 ASS 时按
`max(Fontsize) × 1.2 × frame_h / PlayResY` 估算单行物理高度，避免拿 720p 等效字号
去估 `PlayResY=288` 的内封轨。v1.0.9 位置仍**保持原位**，不 `strip`、不重写事件
（v1.0.11 起由 `PlayResY` 覆盖把对白送进黑边，见 §20）。

黑边贴合激活时 `size-step` 会把放大后的字号写进 `preset.size` 并 `save_preset()`，
作用范围是**全局预设**（下一个黑边视频沿用同一字号），对应「嫌自动缩小太小、点几下
放大就记住」的诉求。

### 18.5 `ass_pending` 与共享通道代价

`file-loaded` 时 `sub-ass-extradata` 可能尚未就绪，故置 `ass_pending`，等首个
`sub-text` 到达且样式表可读时补一次 `apply_all(false)` / `nudge_reconfigure()` /
必要时 `refresh_barfit()`。

`sub-ass-style-overrides` 是**解码器级共享列表**：写 `Fontsize` 会让主/次轨同变，
且列表变化本身会触发一次重建（与 §10 的「稳态零重建」不同）。这是为覆盖 `\pos`
字幕付出的既定代价，与 v1.0.6 的 `FontName`/`PrimaryColour` 一致；菜单
「其它 → 内封定位字幕可缩放/改字号」(`ass-fontsize-toggle`) 可随时退回原生通道。
外挂 ASS / 非 ASS / 拿不到 `sub-ass-extradata` 时 `ass_channel_active()` 为假，
保持 v1.0.8 行为不变（T53 有零回归断言）。

### 18.6 真机 E2E：不依赖 ffmpeg 的内封 ASS 夹具

新通道只在 **`current-tracks/sub.external == false`** 时启用。用 `--sub-file=x.ass`
加载的是外挂轨，测不到；`mpv x.ass` 因无视频/音频流被拒绝；示例 MKV 4.1GB 且不在
仓库里；本机没有 ffmpeg。`tools/sub-style-mkv-fixture.py` 于是直接按 EBML 写最小
Matroska（约 5KB）：一条 `V_MJPEG` 单帧视频轨（Pillow 生成 `640×360`，可带上下
24px 黑条）+ 一条 `S_TEXT/ASS` 轨（`CodecPrivate` 存 ASS 头，`BlockGroup` 存
`{\pos(320,60)}TOPDIALOG` 与 `BOTTOMDIALOG`）。mpv 解析后
`track-list` 中该轨 `external=false`，`sub-ass-extradata` 可读。

`tools/sub-style-probe-fontsize.lua` 跑 plain / bars 两轮，只统计上字幕带
`y20..130` 的 `screenshot-raw('subtitles')` 与 `('video')` 逐像素差分
（避开底部 OSD 提示与 uosc 控件），共 27 条探针断言 + Python 侧独立复核：

```text
PLAIN  00-baseline            n=1509 h=18 ov=-            scale=1   fsz=50
       01-scale150            n=2660 h=24 ov=Fontsize=30  scale=1   fsz=75
       02-scale100            n=1510 h=18 ov=-            scale=1   fsz=50
       03-sizeplus8           n=1846 h=20 ov=Fontsize=23.2           fsz=58
       05-nudge               n=1511 h=18 y1=58  pos=150  ← \pos 不位移
       07-off-scale-no-visual n=1509 h=18 ov=-   scale=1.5 ← 复现原报障
       09-toggle-on-restores  n=2660 h=24 ov=Fontsize=30
BARS   00-fit                 n=1265 h=17 ov=Fontsize=18  ← 自动缩小
       01-sizeplus8           n=1591 h=19 ov=Fontsize=20.88（已存全局预设）
       03-fit-off             n=1508 h=18 ov=-            ← 还原
```

### 18.7 配置

`script-opts/uosc_subtitle_style.conf` 新增 `ass_fontsize` /
`ass_fontsize_ratio` / `size_baseline` / `size_step` / `size_min` / `size_max` /
`size_step_saves_preset` 七项；`ass_fontsize=no` 即回到 v1.0.8 的原生 `sub-scale` 行为。
`sub-style-conf-verify.py` 强制 conf 键集合与脚本 `o` 表一致。

> ⚠ 改本脚本功能必须同步递增文件头 `-- @version: X.Y.Z`：
> `script-modules/updater.lua` 以它判定本地版本，本地 ≥ 远端时不更新、禁止降级。
> 本次 v1.0.8 → **v1.0.9**。

## 19. v1.0.10：对外 API 与上下黑边双对话字幕自适应判据

> 完整调用契约（字段表、错误码、示例、版本兼容承诺）见同目录的
> [`api-uosc-subtitle-style.md`](api-uosc-subtitle-style.md)。
> 姊妹实现：[`uosc-staff-credits/docs/EXTERNAL_API.md`](https://github.com/awujiana/uosc-staff-credits/blob/main/docs/EXTERNAL_API.md)（独立公开仓库，故用绝对链接，本脚本仓库同步后不会断链）。

### 19.1 为什么要做对外 API

v1.0.7 之后，脚本内部积累了大量「外部脚本想知道但拿不到」的状态：
黑边是否贴合、限缩倍率是多少、两轨各自的 `pos/scale/size`、`\pos` 通道是否激活、
运行时开关与预设内容。这些值散落在 `state` / `runtime` / `preset` / `barfit` 四个局部表里，
且部分需要调 `barfit_active()` / `ass_channel_active()` 才能求出真值。
外部脚本此前只能靠 `script-message-to` 盲发动作再读 mpv 属性反推，
对 `sub-ass-style-overrides` 这类共享覆盖尤其容易推错。

设计约束（与 §4「mpv 能力矩阵」、§10「稳态零重建」保持一致）：

- **纯附加**：不改动任何既有 `script-message` 入口的参数与副作用；
- **只读优先**：`get-state` / `get` 只读内存表，**不写任何字幕属性**；
- **不新增写入路径**：`call` 只是把请求转发给**已注册**的原生入口，由原入口负责写属性，
  因此不会绕过归属权模型、让位逻辑、`nudge_reconfigure()`、`factor == 1` 清理等既有不变量；
- **不依赖 uosc**：`user-data` + `script-message` 是 mpv 原生能力，无 uosc 时全部可用。

### 19.2 三条通道的实现

| 通道 | 代码 | 关键点 |
| --- | --- | --- |
| 状态广播 | `publish_api_state()` | `utils.format_json(api_snapshot())` → `mp.set_property_native('user-data/uosc_subtitle_style/state', json)` |
| 请求-响应 | `mp.register_script_message('api', ...)` | `api_reply()` 用 `mp.command_native` **数组形式**发 `script-message-to`，JSON 中的空格/引号不经命令字符串解析 |
| 动作转发 | `API_CALLS` 白名单 | 28 项既有入口；**刻意不含 `api` / `uosc-version`**，防外部递归或伪造 uosc 可用性 |

`publish_api_state` 用**前向声明**（脚本第 204 行）：`apply_all()` 与 `flash()` 的定义位置
在它之前，必须在两处入口以 `if publish_api_state then pcall(publish_api_state) end` 调用，
这样任何菜单动作、自动预设、黑边重算、OSD 提示都会自动刷新广播，无需在每个 handler 里补一行。
快照读的是 `state` 表而非 mpv 属性，所以放在 `apply_all()` **最开头**发布也不会读到半写入状态——
订阅者拿到的是「本次动作的意图」，属性写完后的真值由下一次广播或 `get-state` 给出。

> ⚠ **`user-data` 是 mpv 的 node 属性**。真机首轮探针 5 条失败全部源于此：
> `mp.get_property()` 得到 `"1.0.0"`（带引号），`state` 直接 `parse_json` 报错；
> `observe_property(..., 'string')` 同理。必须 `get_property_native()` /
> `observe_property(..., 'native')`。修正后 14/14 PASS，见
> `tools/sub-style-probe-api.lua` 的 `api-userdata-version-is-native-string` /
> `api-subscribe-native-observer` 断言。

**失败隔离**：`format_json` / `set_property_native` / `command_native` 全部 `pcall`；
`reply_to` / `request_id` 用 `valid_token()` 限制 `[A-Za-z0-9_.-]` 且 ≤128 字符，
非法时只写 `warn` **不向未知目标发消息**（避免命令注入）；
`call` 转发失败回 `dispatch_failed`，不影响字幕主流程。
旧版 mpv 不支持写 `user-data` 时广播通道静默失效，但请求-响应仍可用。

### 19.3 API 版本与脚本版本解耦

| 标识 | 当前值 | 何时递增 |
| --- | --- | --- |
| `-- @version:`（脚本头） | `1.0.17`（本节撰写时为 `1.0.10`；v1.0.11 见 §20，v1.0.15 见 §23，v1.0.16 见 §24，v1.0.17 见 §25） | **任何**功能改动，否则自更新器误判本地版本（§18.7） |
| `API_VERSION`（对外契约） | `1.0.0` | 仅不兼容改动：删字段/改类型 → MINOR，改调用格式或回复消息名 → MAJOR |

新增可选字段不升 API 版本；`list-actions` 动态返回白名单，调用方不必硬编码数量。

### 19.4 T55：上下黑边双对话字幕字号自适应

T48~T51 只验证 `12/12` 对称黑边下的**一档**限缩与让位，
回答不了「上下黑边不等高时按哪一侧算」「两条对白是不是同样大」「会不会溢出」。
T55 用 `bars_env()` 合成 `32×200` 帧（中段亮度 128），横向比较四种黑边：

```text
font_size=50 ⇒ unit = 50 × 1.2 × (200/720) = 16.667px
usable      = 200 × min(top,bottom)/200 × (1 - pad=0.10)
```

| 黑边 top/bottom | 期望 `sub-scale` | 判据 |
| --- | --- | --- |
| `12/12` | `0.648` | 对照组，与 T48 一致 |
| `6/6` | `0.324` | 黑边减半，倍率同比减半 |
| `18/6` | `0.324` | **取较薄一侧**，与 `6/6` 完全一致 |
| `30/30` | `1` | 够宽时**不放大**，只居中 |

18 条断言分八组：① 对称基线；② 薄黑边同比缩小；③ 不等高取较薄侧 +
两轨 `sub-scale` 完全相等；④ 宽黑边不放大；⑤ 四种情况逐一验证
`box = scale × unit ≤ bar_px × (1-pad)`（自适应不溢出）；
⑥ 主轨 `sub-pos=100` 占下黑边、次轨 `secondary-sub-pos=0` 占上黑边，
`sub-margin-y` 为整数（§16 的 INT 硬约束）且非负；
⑦ **T54 ↔ T55 联动**：`get-state` 快照里的 `barfit_active` / `barfit.scale` /
`barfit.top` / `barfit.bottom` 必须与真实属性一致；
⑧ 关贴合后 `sub-margin-y` 还原基线 `34`、`sub-scale` 还原 `1`——
保证「用户手动放大保存到全局预设」不会被自动缩放再次压回去（呼应 §18.4）。

### 19.5 门禁与真机

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 | `tools/sub-style-test.lua` T54（20 条）+ T55（18 条） | 290 → **328 条全绿** |
| 真机 E2E | `tools/sub-style-e2e.py` 第 5f 组 + `tools/sub-style-probe-api.lua` | 两个脚本共 **21 条**（字幕 14 + 职员表 7）全绿 |
| 子仓库自测 | `scripts/uosc_staff_credits/tests/external_api/main.lua` | **26 条全绿**（含 `build-no-token-leak` 字面量检查） |
| 语法 / 配置 | `lua-syntax-check.lua`（196 文件）/ `sub-style-conf-verify.py` | 全绿；v1.0.10 **未新增 conf 键** |

> 本次 v1.0.9 → **v1.0.10**。

## 20. v1.0.11：内封 `\pos` 对白落进黑边、1% 微调与可关闭的左上角报告

两条同源报障 + 一条新需求一起收口：① 用户截图里「对话轨道字幕没在黑边内输出」——
对白「这到底是…」上半截压在画面内容上，只有下半截探进下黑边；② 「内封字幕点下移
没反应，只有外挂字幕有反应」；③ 用户追加「配置文件可关闭左上角消息输出」。

### 20.1 真机逐通道定位：`\pos` 对白也是 explicit，唯一能动 Y 的是 `PlayResY`

用纯 Python 最小 Matroska 夹具（`tools/sub-style-mkv-fixture.py`，MJPEG 单帧 +
内封 `S_TEXT/ASS` 轨）复现：两条事件都带 `\pos`（顶部注释 `\pos(320,60)` +
底部对白 `\pos(320,338)`），上下各 24px 内嵌黑条。这与示例视频里「底部对白点下移
毫无反应」是同构的——普通对白 `sub-pos` 本来有效，只有 explicit 定位事件才会失效。

`tools/sub-style-probe-shift.lua` / 临时 `probe-shift.lua` 逐通道真机实测
（640×360，`screenshot-raw('subtitles')` 与 `('video')` 逐像素差分）：

| 施加项 | `\pos` 字幕像素 | 结论 |
| --- | --- | --- |
| `sub-pos` 50 / 150 | `y41..58` 纹丝不动 | 只动普通对白 |
| `sub-margin-y` 22→100 | 两者都不动 | **ASS 下是死通道**，v1.0.7 的 margin 方案对内封无效 |
| `sub-scale` 1.5 | 不动 | 显式定位豁免 |
| `PlayResY` 360→200 | `y41..58 → y87..107`（下移 46px） | ✅ 唯一有效通道 |
| `PlayResY=200` + `Fontsize=11` | 字宽 `x266..372` 不变 | 字号需反向补偿 |
| `sub-ass-override=strip` | 顶部注释消失、对白重叠 | 会删 `\pos` 且让 style-overrides 整体失效，**禁用** |

`sub-ass-style-overrides` 不仅能改 `[V4+ Styles]`，也能覆盖 `[Script Info]` 的
`PlayResY`；`force` 模式下同样生效，且不影响 `PrimaryColour` 等颜色覆盖（真机验证）。

### 20.2 位移公式与字号补偿

```
y_render = y_ass × 帧高 / PlayResY
PlayResY写入值 = 原始 PlayResY / ratio     (ratio > 1 ⇒ 整体下移)
Fontsize写入值 = 原始 Fontsize × size_factor × effective_scale / ratio
```

缩小 `PlayResY` 相当于所有 `\pos` 的 Y 按 `ratio` 放大：**底部对白位移大、顶部 signs
位移小**，正好符合「对白下移进黑边、signs 别乱跑」的需求。代价是字体也按同比例
放大，必须用 `Fontsize` 除以 `ratio` 补回物理字号。脚本里：

- `ass_pos_shift_active()`：`runtime.ass_pos_shift` 且目标轨是内封 ASS 且能从
  `sub-ass-extradata` 读到 `PlayResY`；读不到就不写覆盖、也不误补偿。
- `ass_y_ratio()`：**即时求值不缓存**，切换 `set_pos` / `disable_barfit` / `reset`
  不会留下过期比例；`ass_fontsize_override()` 与 `ass_playres_y_override()` 取同一个值。
- 补偿与「字号通道是否开启」无关：关掉 `ass-fontsize` 只是不再用 `Fontsize` 表达
  缩放/字号，不代表可以放任坐标系改动画面字号。
- `ratio == 1` 时两个覆盖都不写，保留 ASS 原生坐标与多 style 的原始字号层级。

### 20.3 `ass_y_ratio` 的两条来源与黑边反解

1. **黑边贴合优先**：`refresh_barfit()` 在 `ass_pos_shift_active()` 时反解
   ```
   box_frac = unit × fit.scale / 帧高
   target   = (1 - bottom) + (bottom + box_frac) / 2
   y_ratio  = clamp(target / ass_anchor_ratio, 0.5, 2.0)
   ```
   `target` 是「对白盒底越过下黑边上沿、且整条字幕落入黑边」的锚点比例；
   `ass_anchor_ratio=0.94` 是未覆盖时 `\pos` 对白盒底相对帧高的实测比例
   （示例 MKV 2160p 盒底 y2038 ⇒ 0.943）。有偏差时用 1% 微调自行校准。
2. **否则跟随 `sub-pos`**：`ratio = 1 + (cur().pos - 默认pos)/100 / anchor`，
   让「上移/下移」也能同步推动 `\pos` 字幕，clamp 到 `[0.5, 2.0]` 防极端值。

外挂字幕仍走原来的 `sub-margin-y` 分支，两条路互不干扰。⚠ `PlayResY` 是解码器级
共享项，主/次轨同变；且它是「以画面顶部为原点的比例位移」，次轨 `\pos` 字幕无法
同时进上黑边（此前 `sub-margin-y` 对 ASS 本就没生效，不构成回退）。

### 20.4 步长 5% → 1%

`o.nudge` 与 conf 的 `nudge` 由 `5` 改为 `1`，菜单标题由模板自动生成
「上移 1%（微调）」/「下移 1%（微调）」。`set_pos()` 里新增 `nudge_reconfigure()`
（`sub-margin-y` / `sub-scale` 无 UPDATE flag，需重跑 `configure_ass`），并在启用
位移通道时于提示里标注「内封 `\pos` 定位字幕同步位移 ×N」。新增菜单项
「内封定位字幕可下移」与消息 `ass-pos-shift-toggle`，默认开，关掉即回到
v1.0.10 的「保持原位」，用于复现原报障。

### 20.5 `show_report`：只关显示，不关功能（用户新需求）

conf 新增 `show_report=yes`（`no` 永久关闭）。设计要点：

- `flash_tl()` 是左上角 `show-text` 的**唯一出口**，关闭时直接 `return`：不
  `show-text`、**不临时改 `osd-align-x` / `osd-align-y`**（避免影响别的 OSD）。
  （本节为 v1.0.11 的历史设计；v1.0.17 起 `flash_tl` 改走 `osd-overlay`，
  见 §25.3，但「唯一出口 + 关闭即 return」的语义不变。）
- `refresh_barfit()` 里「OSD 微扰后补回报告」的路径同样加 `runtime.show_report`
  判断，否则关掉的报告会被这条路径偷偷放回来。（该补发路径 v1.0.17 已删除，
  见 §25.3。）
- 只管显示：样式检测、灰色/彩色识别、自动黑白预设、全内封轨检查、上下黑边贴合、
  位置/字号通道**全部照常执行**，功能一点不少。
- 菜单「显示左上角检测报告」+ 消息 `report-toggle` 是**运行时**开关（不落盘，
  重启回到 conf 值），也进了对外 API 白名单。
- `runtime.report_shown` 计数供 API / 真机门禁验证开关是否真的生效；
  `api_snapshot()` 暴露 `runtime.show_report`、`runtime.report_shown`、
  `ass_pos_shift_active`、`ass_y_ratio`、`barfit.y_ratio`、`barfit.anchor_target`。

⚠ 真机判据修正：`show-text` 不写入 `osd-msg1/2/3`（实测三者恒空），
`screenshot-raw('window')` 与 `('video')` 分辨率又不同（768×432 vs 640×360）
无法逐像素差分，因此改用脚本自身的 `report_shown` 计数判断「是否真的输出过」。

### 20.6 门禁与真机

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 | `tools/sub-style-test.lua` T56（1% 步长 / PlayResY / Fontsize 补偿 / 黑边反解 / API）+ T57（报告开关） | 360 → **373 条全绿** |
| 真机 5g | `tools/sub-style-probe-shift.lua MODE=bars` + `sub-style-e2e.py` 第 5g 组 | **15 条**：对白整条进下黑边、1% 位移生效、关通道复现「点下移没反应」、开关可逆 |
| 真机 5h | `MODE=report` + `--script-opts=...-show_report=yes\|no` 两轮对照 | 各 **11 条**：conf 读到、关闭零输出、检测链照跑、`report-toggle` 双向生效 |
| 语法 / 配置 | `lua-syntax-check.lua`（196 文件）/ `sub-style-conf-verify.py`（含 `nudge` / `ass_pos_shift` / `ass_anchor_ratio` / `show_report`） | 全绿 |

⚠ 5h 用 `preset-save`（另一条必然经过 `flash_tl` 的入口）做正对照，而不是等自动
检测链：本夹具是 MJPEG 单帧 + 内封 ASS，真机实测 mpv 对图片型内封字幕**不暴露
`sub-text`（恒为 nil）**，`inspect_style()` 的像素采样分支被守门条件挡住，自动报告
根本不会走到 `flash_tl`。这样把「开关是否管住输出」与「检测链能否触发」两个变量
彻底分开，避免对照组假阴性。⚠ 每次真机前必须清状态文件：残留 `pos=105/150`
会让 `ass_y_ratio()` 误判成用户位移，造成「关贴合不清残留」的假失败。

> 本次 v1.0.10 → **v1.0.11**。

### 20.7 `show_keep_original`：保持原样默认静音（v1.0.14）

「保持原样」（标准白字黑边 / 双语不改色 / 灰度识别关闭等**未套用预设**的情形）原本也会走
`flash_tl()` 弹左上角报告，常用片源切轨时频繁刷「非彩色字幕，保持原样」干扰观看。v1.0.14
起该情形**默认静音**：

- `o.show_keep_original`（conf `show_keep_original=no`）为 `false` 时，`run_inspect()` 末尾
  把 `runtime.last_report_show` 置为 `runtime.show_report and (applied or o.show_keep_original)`；
  保持原样（`applied=false`）且未开开关 ⇒ `last_report_show=false` ⇒ 不调 `flash_tl`，无 OSD。
- 与总开关 `show_report` 是**「与」关系**：`show_report=no` 仍会在此之上彻底关闭一切左上角输出。
- 套用了预设（`applied=true`，「已套用预设样式」）**不受**此开关影响，照常显示。
- `refresh_barfit()` 里「OSD 微扰后补回报告」的路径同样以 `runtime.last_report_show` 为门槛，
  静音时不会把关掉的报告偷偷放回来。
- 门禁：`runtime.last_report_show` 供 API / 单测断言静音是否真的生效；`api_snapshot()` 暴露
  `runtime.show_keep_original` / `runtime.last_report_show`。单测 T27d（默认静音）/
  T27e（开启后显示）对照，T32/T37/T48/T59b/T59c 在保持原样场景下显式打开开关以验证报告路径。

> 该改动只影响「保持原样」这一种报告的**显示**；样式检测、灰色/彩色识别、自动黑白预设、
> 全内封轨检查、上下黑边贴合、位置/字号通道**全部照常执行**，与 `show_report` 的「只关显示」
> 语义一致。

## 21. v1.0.12：切内封轨字号自动匹配、多行最下行基准与自动样式迁移

### 21.1 报障与根因：绝对覆盖值 × 可变坐标系

用户样本 `Dead-End.Job.S01E03...2160p.NF.WEB-DL...` 带多条内封字幕。切换内封轨后
字体样式跟着变了、对白也落进了黑边，**唯独字号不匹配**。

根因是「写入的是绝对值，坐标系却随轨道变」：

| 覆盖项 | 写入值 | 依赖 |
| --- | --- | --- |
| `Fontsize` | `base_units × size_factor × sc × match / ratio` | 当前轨 `Default.Fontsize` |
| `PlayResY` | 当前轨 `PlayResY / ratio` | 当前轨 `[Script Info] PlayResY` |

`sub-ass-extradata` 是**当前**字幕轨的 ASS 头（`[Script Info]` + `[V4+ Styles]`），
切轨后 `PlayResY` 与 `Default.Fontsize` 都可能完全不同；而
`sub-ass-style-overrides` 是解码器级共享列表，里面躺着按**上一条轨**算出的
绝对数值。不重算就会把旧轨的物理字号带到新轨。

物理字号（归一化到帧高）：

```text
physical = Fontsize / PlayResY_effective
         = (base_fontsize / playres_y) × size_factor × sc × match
```

令 `u = base_fontsize / playres_y`（无量纲，字号占帧高的比例）。`ass_ref_units`
记本文件首次适配时的 `u_ref`，切到新轨时取
`match = clamp(u_ref / u_new, 0.25, 4.0)`，于是 `u_new × match = u_ref`，
`physical` 恒定。注意 `factor` 乘的是**当前轨**的 `base_units`，所以补偿倍率
必须按两条轨的占比之比来算，而不是直接改绝对字号。

真机实测（拓展后的三轨夹具，上下 24px 内嵌黑边）：

| 轨 | PlayResY | Default | Fontsize | PlayResY_ov | Fontsize / PlayResY_ov |
| --- | --- | --- | --- | --- | --- |
| A | 360 | 20 | 17.0221 | 340.443 | 0.05 |
| B | 720 | 48 | 34.0443 | 680.885 | 0.05 |
| C | 240 | 14 | 11.3481 | 226.962 | 0.05 |

三轨绝对覆盖值各不相同，物理字号完全一致 —— 这正是用户要的「自动匹配字体大小」。
E2E 5i 刻意不启用黑边贴合（无 `PlayResY` 覆盖），实测三轨 `Fontsize=30/60/20`、
`Fontsize / PlayResY` 恒为 `0.0833`；两组数据绝对值不同是因为 `size_factor` /
黑边 `ratio` 不同，但「切轨前后归一化物理字号恒定」这一不变量一致。

### 21.2 生命周期：什么时候重算

| 时机 | 动作 |
| --- | --- |
| 脚本加载 / `file-loaded` | `ass_ref_units` / `ass_applied_header` / `ass_max_lines` 三个 per-file 账本清零，不跨文件泄漏 |
| 首个 ASS 头到达 | 由 `file-loaded` 末尾与 `sub-text` 的 `ass_pending` 分支登记；`ass_track_match()` 记下 `u_ref` |
| `sub-ass-extradata` 变化 | `reapply_ass_track()` 判定「已适配过之后再换头」才补一次 `apply_all(false)` + `nudge_reconfigure()` |
| `sid` / `secondary-sid` 变化 | 部分 mpv 版本切轨不重发 `sub-ass-extradata`，故 0.1s 后主动补读一次头作双保险 |
| 稳态刷新 | 只写属性 + `show-text ' ' 60` 重跑 `configure_ass`，**不重建解码器** |

同一个头只应用一次（`ass_applied_header` 去重），避免重复 OSD 微扰。
`ass_track_match()` 只在字号通道开启时参与；关掉 `ass_fontsize` 是「有意回到
轨道原样」，此时不补偿。

### 21.3 多行对白：只按最下行匹配字号，整块盒仍要留在视频内

用户截图中两行对白的第二行被画面底边裁掉，同时 `[V4+ Styles]` 里常有
`Sign` / `Title` 这类远大于 `Default` 的字号。两件事必须解耦：

1. **字号基准只取最下面一行**：`ass_unit_px()` 从 `max_fontsize` 改为
   `base_fontsize`（`Default`）。`sub-ass-extradata` 只有样式表头、不含
   `[Events]`，无法可靠知道某一行实际引用了哪个 Style；取全表最大值会被
   顶部大标题拉偏，把对白压得过小甚至推出画面。
2. **行数另计进整块盒高**：`ass_line_count()` 认 `\N` / `\n` / 换行，上限 6 行；
   `ass_max_lines` 取本文件见过的最大值（保守但字号稳定，不会随单句对白
   单行↔双行来回跳），乘进 `ass_unit_px()` 让 `compute_barfit()` 按整块限缩。
   `refresh_barfit()` 再把盒底目标钳进画面：`clamp(target, box_frac, 1 - box_frac × 0.1)`，
   下界保证盒顶不低于帧顶，上界给描边 / 下伸部留余量。

行数来源做了三路冗余：`sub-text` / `sub-text-ass` / `secondary-sub-text`
都汇入 `ass_note_text()`。⚠ 真机实测 **MJPEG 单帧 + 内封 ASS 夹具下
`sub-text` 与 `sub-text-ass` 恒为 nil**（不带主脚本也一样，是 mpv 对该
图片型视频的特性，见 §20.5）；常规视频（用户的 H.265 内封 ASS）会暴露
`sub-text`。因此备用通道只为稳健性而加，两路备用观察器**不参与** `inspect_*`
检测时序；多行盒高的正确性由单测 T58 覆盖，真机探针把实测值打进日志作诊断。

### 21.4 自动适配样式不随「编辑目标」丢失

`FontName` / `sub-font-size` / `Fontsize` 都是解码器级共享值，只反映 `cur()`。
用户从主轨点菜单「编辑目标 → 次字幕」时，若次轨没有手动样式，`cur()` 为空，
`FontName=` 会被移出 overrides 列表、字号回落 baseline —— 表现为「之前自动
适配的字体恢复默认了」。

`switch_target()` 现在在来源轨 `auto=true`（彩色检测自动套用预设）且目标轨
六个样式字段全为 nil 时，把样式与 `auto` 标记一起复制过去；目标轨已有用户
手动样式时仍以用户选择为准。这只改「自动样式归属」，不动分轨模型本身。

### 21.5 夹具拓展与门禁

`tools/sub-style-mkv-fixture.py` 由「单内封 ASS 轨」拓展为可组合夹具：
`styles` 追加额外 `Style:` 行，`extra_subs` 追加任意多条内封轨（各自指定
`fontsize` / `playres_y` / `events` / `styles`），`events` 可带 `\N` 多行与
`\pos` 定位。不传新参数时行为与旧夹具完全一致。

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 | `tools/sub-style-test.lua` T58 | 373 → **388 条全绿** |
| 真机 5i | `sub-style-probe-tracks.lua MODE=switch` + 三轨夹具 | 15 条探针断言：三轨头可读 / 绝对覆盖逐轨重算 / 物理字号恒为 `0.0833` / 切回还原 |
| 真机 5j | `MODE=styles` + 多 Style + 多行对白 + 黑边夹具 | 4 条探针断言：`Default` 基准不被 `Sign=60` 拉偏（`Fontsize≈17.02`，误用 max 会是 `≈5.67`） |
| E2E 全套 | `tools/sub-style-e2e.py` | 独立仓库 226 → **250 条 PASS**（生产整合包 233 → 257），`SUMMARY sub-style-e2e PASS fail=0`，无 Lua error |
| 语法 / 配置 | `lua-syntax-check.lua` / `sub-style-conf-verify.py` | 全绿 |

⚠ 5i / 5j 场景刻意分开：前者不带多 Style、后者只有单轨，避免把「切轨」
与「多样式表」两个变量混进同一组（沿用 §20.5 的对照原则）。
本次不新增 conf 键、不新增 `script-message`、不新增 API 字段，
对外 API 版本仍为 `1.0.0`。

> 本次 v1.0.11 → **v1.0.12**。

## 22. v1.0.13：跨文件状态生命周期与「切轨一律重检」

### 22.1 报障与真机证据

用户报障：**先播有黑边的片子，关掉再开无黑边的片子，字幕样式还是黑边的** ——
位置仍偏下，字号也没有从「检测到非黑白字幕时套用的预设」切回基线。

真机同会话 `loadfile` 换片，逐属性 dump 到的关键事实：

| 时刻 | `sub-ass-style-overrides` | `sub-margin-y` |
| --- | --- | --- |
| 黑边贴合生效中 | `[Fontsize=17.0221, PlayResY=340.443]` | 已按贴合改写 |
| `end-file` 之后 | **仍是** `[Fontsize=17.0221, PlayResY=340.443]` | 已还原 |
| 新文件 `file-loaded` 之后 | `[]` | 基线 |

结论：`sub-ass-style-overrides` 是**解码器级共享列表**，字幕解码器卸载时不会清；
`PlayResY` / `Fontsize` 又是按上一部片子 ASS 头算出的**绝对值**。旧逻辑只在
`file-loaded` 里 `apply_all()` 重写，但那时新文件的字幕解码器已经 init 完、
已经把旧覆盖读进去了 —— 写得太晚。

### 22.2 修复：`end-file` 清场 + `file-loaded` 复位定时器

```lua
mp.register_event('end-file', function()
    ...
    local cur = mp.get_property_native('sub-ass-style-overrides') or {}
    local kept = strip_managed(cur)     -- 只删 MANAGED_OVERRIDE_KEYS
    if not same_list(cur, kept) then
        mp.set_property_native('sub-ass-style-overrides', kept)
    end
end)
```

`strip_managed()` 从 `apply_style_channel()` 里抽出来，两处共用同一判据：
**只剔除本脚本托管的键，用户 / 其它脚本写入的项原样保留**。这条边界很重要 ——
清场不能变成「清空整张表」。

`file-loaded` 另外复位两个跨文件残留：

- `inspect_scheduled = false`：上个文件排在途中的重试计时器会让新文件的采样失败
  路径误判「已有重试在排队」，从此不再排重试，等于静默放弃检测；
- `line_refit_timer:kill()`：行数重排定时器会在新文件里跑一次 `refresh_barfit()`，
  把黑边状态带回来。

### 22.3 切轨重检：从「按轨去重」到「按轨变化」

v1.0.8 的 `reinspect_internal_track()` 只在「切到**尚未检查过**的内封轨」时放行。
这条规则有两个洞：

- 切到**外挂**轨时 `inspect_done` 仍是 `true`，彩色字幕原样冒出来；
- **切回**已检查过的内封轨时同样不重检，而自动预设已被上一条轨清掉，
  于是「切一次非黑白字幕」之后样式就再也回不来。

v1.0.13 改为 `reinspect_track()`，触发条件只剩「`sid` / `secondary-sid` 变化」：

```text
sid 变化
  └─ clear_auto_style(main) / clear_auto_style(sec)   -- 只清 auto=true
     └─ apply_all(false)
        └─ 0.1s 后 run_inspect()                       -- inspect_total 归零，给满重试额度
```

三个不变量：

1. **先清自动预设再采样**：`wants_force()` 看到 force 白字会直接放弃像素采样，
   不清就等于「看起来检查过了，其实什么都没采到」；
2. **只清 `auto=true`**：用户手动设的字体 / 颜色 / 位置一概不动；
3. **`inspect_armed` 仍然拦在最前**：首检（`inspect_delay`）之前切轨不触发，
   避免抢跑；`inspect_total` 在用户主动切轨时归零 —— 反复切轨是显式动作，
   不属于「采样失败无界重试」那种要设硬上限的场景。

### 22.4 信息分层：OSD 只留结论，逐轨进度走 API

`inspected_internal` 账本原先有两个消费者：切轨放行判断（已移除）与
左上角报告的「内封字幕轨：共 N 条，已检查 M 条（当前 X）」。

切轨一律重检后，这行文案恒在切到外挂轨时显示「已检查 0 条（当前外挂）」，
看着像漏检、实际只是还没切过去，属**误导信息**，因此从 OSD 移除。
账本本身保留（仍是「本文件哪些内封轨检出过」的唯一记录），改由
`api_snapshot()` 的 `internal_tracks` 结构化输出：

```json
"internal_tracks": {"total": 2, "checked": 1, "current_id": 1,
                    "current_is_internal": true, "pending": ["2"]}
```

这是**可选附加只读字段**：API 版本仍为 `1.0.0`，不新增 `script-message`、
不改动作白名单。OSD 与 API 的分工因此固定为：**OSD 只说结论（检测到什么、
套没套预设），过程与进度走 API**。

### 22.5 门禁矩阵

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 T59 | `tools/sub-style-test.lua` | 换片残留 / 外挂切轨 / 内封切轨 / 切回重检 / 定时器复位 |
| 单测 T52（改写） | 同上 | OSD 不再含逐轨进度；`internal_tracks` 五项随切轨记账 |
| 真机 5k | `sub-style-probe-reinspect.lua MODE=tracks` | 12 条：1 内封 + 2 外挂逐轨切换，`report_shown` 逐次递增（1→2→3→4），彩色→套预设 / 白字→清预设 / 切回→重新套用 / 内封→清预设 / 再切回→重新套用；API `internal_tracks.total=1`、切到外挂时 `current_is_internal=false` |
| 真机 5l | `MODE=files` | 8 条：`end-file` 后 `overrides=[]`、新文件 `barfit_active=false`、无 `PlayResY`/`Fontsize`、`sub-margin-y` 34→34、`sub-font-size` 38→38、`ass_y_ratio=1` |
| 单测总量 | `tools/sub-style-test.lua` | 388 → **406 条全绿** |
| E2E 全套 | `tools/sub-style-e2e.py` | 250 → **275 条 PASS**（生产整合包 282），`SUMMARY sub-style-e2e PASS fail=0`，无 Lua error |
| 语法 | `lua-syntax-check.lua` | 扫描根新增 `tools/`，27 → **40 个文件 FAIL 0** |

> 本次 v1.0.12 → **v1.0.13**。

---

## 23. v1.0.15：`\pos` 对白不得越过画面边界（用户截图回归）

### 23.1 报障与截图判据

用户截图（960×540）里底部中文对白「我们那只是在比腕力而已」从 `y≈518` 一直延伸到 `y=539`，
`y=538/539` 两行仍分别有 **182 / 177 个近白像素**，字形下半截被画面下边缘直接水平切掉；
顶部两条 signs「不是cosplay?」「这也太直白了」完整。逐行亮度也未发现连续纯黑边。

所以这次**不是**「字幕没进黑边」，而是字幕盒底越过了视频帧：v1.0.7~v1.0.11 的黑边贴合
处理的是「别挡画面主体」，v1.0.11 的 `PlayResY` 位移则第一次让 `\pos` 对白**有能力**被推到帧外。

### 23.2 真机复现：ratio 与裁切是线性关系

`tools/sub-style-mkv-fixture.py` 生成 640×360 最小 Matroska（内封 ASS，`\pos(320,60)` 顶部
signs + `\pos(320,338)` 底部对白；`bars=24` 上下 24px 内嵌黑条 / `bars=0` 无黑条两种），
用 `screenshot-raw('subtitles')` 与 `('video')` 逐像素差分统计 BOT 波段：

| `sub-pos` | 旧 `ratio = 1 + Δ/0.94` | BOT 像素 | 结论 |
| --- | --- | --- | --- |
| 100 | 1.000 | `n=785  y342..354`（bars=24） | 完整 |
| 110 | 1.106 | `n=243  y357..359` | 只剩 5 行，下半截被裁（**截图场景**） |
| 120 | 1.213 | `n=0` | 整条对白消失在视频外 |
| 150 | 1.532 | `n=0` | 整条对白消失在视频外 |

无黑条夹具同样复现（`pos=100` 时 `y340..357`，`pos=110` 时只剩贴边几行）。

`\pos` 的 Y 是 ASS 事件**对齐点**（默认 `\an2`，盒底中心），`PlayResY` 除以 `ratio`
等价于把 Y 按 `ratio` 线性放大，盒底 ≈ `ass_anchor_ratio × 帧高 × ratio`。
`ass_anchor_ratio` 默认 0.94 ⇒ 理论裁切阈值 `1/0.94 ≈ 1.064`，与实测 `1.106` 已裁、
`1.057`（黑边反解目标）完好完全吻合。

### 23.3 根因：两条来源都缺边界守护

```lua
-- 修复前（v1.0.11~v1.0.14）
return clamp(1 + delta / anchor, 0.5, 2.0)             -- ass_y_ratio() 手动分支
fit.y_ratio = clamp(target / anchor, 0.5, 2.0)         -- refresh_barfit() 反解
```

`2.0` 是当初为「别让极端值炸掉」随手取的宽松上限，实际含义却是「允许把对白推到
画面外两倍高度」。手动点下移 / pos 预设走第一条；黑边贴合的 `target` 虽已钳到 `<1`，
但用户调小 `ass_anchor_ratio` 或遇到极端黑边时仍会算出 `>1.064`，走第二条越界。

### 23.4 修复：单一上限 + 显式告知

新增 conf `ass_pos_shift_max=1.06`（有效范围 `1.0~1.5`，越界 / 非数字回退 `1.06`）：

```lua
local function y_ratio_limit()
    local lim = o.ass_pos_shift_max
    if type(lim) ~= 'number' or lim < 1 or lim > 1.5 then lim = 1.06 end
    return lim
end
```

`ass_y_ratio()` 与 `refresh_barfit()` 的 `fit.y_ratio` **都**改为 `clamp(..., 0.5, y_ratio_limit())`，
三条来源（手动 1% 微调、pos 预设、黑边反解）统一受管。`ass_playres_y_override()` 与
`ass_fontsize_override()` 仍取同一个 `ass_y_ratio()`，因此 `PlayResY=原始值/ratio`、
`Fontsize=原始字号/ratio` 的补偿关系不变，物理字号不漂移。

`set_pos()` 在 `ratio` 到达上限且用户仍在下移时追加
`⚠ 已到画面边界：再下移会让字幕落到视频外，位移已停在上限`——v1.0.10 的老报障
「点击没反应」教会我们：主动保护必须可解释，不能静默吞掉点击。
`api_snapshot()` 新增只读字段 `ass_y_limit`，API 版本仍 `1.0.0`。

默认取 1.06 而非理论 1.064，是给描边 / 下伸部留余量；黑边贴合反解实测 `1.057`
仍能完整生效，不会被误伤。片源对白锚点明显高于 0.94 时可适当调小该值。

修复后两种夹具的 `pos=110/120/150` 都停在 `PlayResY=339.623`（ratio 1.060），
BOT `y342..355`（bars=24）/ `y340..357`（bars=0），`n≈935 / 2137`，盒高与像素数不缩水；
`pos=100` 复位时 `PlayResY` / `Fontsize` 覆盖项清空。

### 23.5 测试流程：视觉判据必须能识破「贴边裁切」

`tools/sub-style-probe-bounds.lua`（E2E 第 **5m** 组，`SUBSTYLE_BOUNDS_KIND=bars|nobars`）
按 `00-fit → pos 110 → nudge 1 ×2 → pos 150 → pos 100` 逐步采样。关键判据：

```lua
local ok = s.bot.n > 100
    and s.bot.n >= b.n * 0.75        -- 像素数不得骤减
    and s.bot.y0 >= 0
    and s.bot.y1 <= s.h - 1
    and h >= base_h - 2              -- 盒高不得缩水
```

**只看 `y1 <= h-1` 会漏判**：被裁时盒底恰好贴到画面最后一行，`y1` 仍「在帧内」，
但盒高从 13 行塌成 5 行。这正是修复前 `pos=110` 的形态，必须同时查像素数与盒高。
探针还断言 `BASE_PRY / PlayResY <= 1.06`、顶部 signs 仍可见、API `ass_y_limit=1.06`、
复位后覆盖项清空；`pos110` 与 `pos150` 的 `PlayResY` 必须相同（钳位生效）。

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 T60 | `tools/sub-style-test.lua` | conf / 脚本默认 1.06、API、pos 110/150 钳位、Fontsize 补偿、边界提示、连续 12 次 nudge、非法值回退、自定义 1.03/1.2、黑边反解双上限；412 → **446 条全绿** |
| 真机 5m | `tools/sub-style-probe-bounds.lua` | bars=24 / bars=0 两夹具，`PROBE SUMMARY pass=18 fail=0 ALL_OK`，E2E 逐条复核 + `lua_errors()` 为零 |
| 语法 | `tools/lua-syntax-check.lua` | 221 → **222 个文件，OK 222，FAIL 0** |
| conf | `tools/sub-style-conf-verify.py` | `SUMMARY sub-style-conf-verify PASS fail=0` |

> 本次 v1.0.14 → **v1.0.15**。这是一条**不变量**：`ass_y_ratio()` 恒 ≤ `ass_y_limit`，
> 任何新增位移来源都必须过 `y_ratio_limit()`，且新增真机断言必须检查「盒高不缩水」。

## 24. v1.0.16：中日双语字幕保留原字号层级

### 24.1 用户报障与根因

用户提供两张对照截图：脚本自动适配后，中文对白与日语对白变成**同一字号**且几乎贴在一起；点「恢复默认」后，字幕组自带的样式恢复为「中文大、日语小、两行有行距」。

根因是 v1.0.9 引入的内封 ASS 共享通道：

| 通道 | 作用域 | 双语副作用 |
| --- | --- | --- |
| `sub-ass-style-overrides` 的 `Fontsize=` | 改写解码器级 `track->styles` | 一张 ASS 样式表只有一个 `Fontsize` 覆盖 ⇒ 多 Style 的中文/日文字号层级被压平 |
| `PlayResY=` | 同样是解码器级共享 | 两轨 `_pos` 一起位移，原本分开的两行贴到一起 |
| `sub-scale` 被归 1 | 避免普通对白「scale × Fontsize」双叠加 | 吃掉 `dual_layout_scale=0.8`，日语轨不再被缩小 |

换言之，v1.0.9 的通道对「单语种内封对白」是对的，但遇到「字幕组已经排好版的中日双语」就是破坏性覆盖。v1.0.12 的 `ass_track_match()` 又会按首次适配的字号占比把后续轨归一化，进一步把双轨差异抹掉。

### 24.2 修复：双语让位给原生通道

新增 per-file 状态 `bilingual_preserve`：

- `end-file` / `file-loaded` 清零，不写状态文件、不跨文件泄漏；
- `compute_layout()` 识别为「一中一日」双轨时置 `true`；
- 单轨 ASS 由 `ass_single_bilingual()` 识别：Style 名含 Chinese/Japanese/CN/JP/中文/日文等标记；
- 若 Style 名没有语言信息，`ass_note_text()` 在对白里同时检出日文假名（UTF-8 `E3 81/82/83`）与汉字（`E4..E9`）时兜底识别，并撤回此前写入的共享覆盖。

置位后：

```lua
ass_channel_active()   -> false   -- 不写 Fontsize
ass_pos_shift_active() -> false   -- 不写 PlayResY
barfit_active()        -> false   -- 双语不使用黑边贴合的同倍率
```

双轨布局随之自然落到 mpv 原生通道：

| 轨 | `sub-pos` | `sub-scale` | 说明 |
| --- | --- | --- | --- |
| 中文 | `PUSH_MAX - pos_min_gap` = 75 | 1（不动） | 位于日语之上，默认间距 25% 屏高 |
| 日语 | `PUSH_MAX` = 100 | `dual_layout_scale` = 0.8 | mpv 原生缩放，视觉上小于中文 |

单轨双语不写任何 `Fontsize` / `PlayResY`，字幕组原本的 Style 字号与 `\N` 行距完整保留。轨道语言识别也从只认 ISO 639 扩到 title 常见写法（`简体中文`、`日本語`、`Chinese`、`Japanese` 等）。

### 24.3 门禁

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 T61 | `tools/sub-style-test.lua` | 双轨 title 识别、`sub-pos=75/100`、`secondary-sub-scale=0.8`、无 `Fontsize`/`PlayResY`；单轨多 Style 在用户改位置后仍不写覆盖；假名+汉字兜底识别并清场；446 → **458 条全绿** |
| 真机 5n | `tools/sub-style-probe-tracks.lua` `MODE=bilingual` | 两条 `lang=chi/jpn` 内封 ASS 轨，断言无共享覆盖、原生位置与原生日语缩放；夹具 `sub-style-mkv-fixture.py` 新增 `lang=` |
| 回归 | E2E 5a–5m | 既有 318 条全部保持 PASS；加上 5n 后独立仓库 **325 条 PASS / 0 FAIL**，`sub-style-test` 全部旧用例不变 |

> v1.0.15 → **v1.0.16** 的不变量：中日双语文件不得写 `Fontsize` / `PlayResY`；
> 双轨必须用 `secondary-sub-scale` 而非共享通道缩小日语。API 版本不变。

## 25. v1.0.17：淡入淡出事件不采样、左上角报告改独立 OSD 层

### 25.1 用户报障与根因

用户报障（`E:\下载的影视资源\09.mkv`，两截图）：

1. **内封字幕本来就是正确的白字黑边，却被套用了预设样式**：左上角报告显示「内封字幕(像素采样)：主色 #728392 · 描边 #0E2232 · 饱和 #1E3648 → 已套用预设样式（黑白）」，而实际对白是标准白字黑边（第二张截图）。
2. **左上角报告与其他消息堆显示**：报告画在职员表字幕（`\fad(1000,200)` 淡入淡出的顶部居中事件）第一行上，两层文字互相叠写。

真机复现（mpv 从 0 播放、1x 速率）把两个问题钉成同一条时序链：

| 时间点 | 观察 |
| --- | --- |
| 0 ~ 11.0s | 片头无对白，检测重试链每 1s 采一次空 |
| 11.0 ~ 16.1s | 本片**第一句字幕事件**是职员表：`{\fad(1000,200)\bord1.5\blur1}本字幕由…`，顶部居中 |
| ~11.7s | sub-text 由空转非空 → 观察器触发 `run_inspect` → **淡入仅 ~70% 透明度时立即采样** |
| 13.5s | `sub-ass-style-overrides` 已写入 `PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000` —— 预设错误套上 |

根因（采样物理）：`\fad` 淡入中字形是半透明的，2px 步进差分阈值（|ΔB|+|ΔG|+|ΔR| > 60）在低透明度阶段**只有深色描边混色像素能过阈**，白色字芯被排除 ⇒ 采到 #728392 / #0E2232 一类「灰蓝彩色」⇒ `is_standard_black_white=false` ⇒ `needs_preset()` 判彩色 ⇒ 对一部根本不需要改的字幕套了预设。报告在 11.7s 弹出、显示 6s，与职员表（显示到 16.1s）同屏 ⇒ 堆叠。

第二个问题的机制层根因：`flash_tl()` 旧实现**临时改全局 `osd-align-x/y` 再 `show-text`**——报告与其它脚本 / 本脚本底部提示共用同一个 show-text 消息栈（互相顶掉；对齐被劫持窗口内其它消息也会被画到左上角），且会被黑边贴合的空白微扰（`show-text ' '`）清掉、需要「补报告」补救。

### 25.2 修复一：`\fad` / `\fade` 事件不采样

- `inspect_style()` 像素采样入口读 `sub-text-ass`，含 `\fad(` / `\fade(` 的事件本轮**不采样**（返回 `transition` 标记），按「字幕未就绪」处理；
- `run_inspect()` 收到 `transition` 后每 1s 重试一次，**不消耗 `inspect_attempts`**（额度留给真正采不到的场景），`inspect_total` 硬上限 100 仍然兜底；
- 连续跳过 `INSPECT_FAD_SKIP_MAX=3` 次后照常采样——保住「每句对白都带 `\fad` 的彩色字幕」（部分字幕组给所有对白加淡入淡出）仍能识别转黑白；跳过计数 per-file，`file-loaded` / `inspect` / `reinspect_track` 清零，检测成功后也清零；
- 效果（09.mkv）：淡入 1s + 重试节奏 1s ⇒ 实际采样落在淡入完成后的职员表（白字黑边、透明度 100%）⇒ 判「标准白字黑边」保持原样，`show_keep_original=no`（默认）下**连报告都不弹**——截图里的堆叠与错套预设同时消失。

### 25.3 修复二：左上角报告改独立 `osd-overlay`

`flash_tl()` 改用 `mp.create_osd_overlay('ass-events')`：

- `\an7\pos(mx,my)` 锚定左上角，`mx/my/fs` 按 mpv 的 OSD 720p 基线随 `osd-height` 缩放（等价旧版 show-text 的 left/top + 默认边距观感）；
- `res_x/res_y` 取实时 `osd-width/height`（1 单位 = 1 物理像素）；多行报告的 `\n` 转 `\N`；
- **不 show-text、不改 `osd-align-*`**：与其它脚本的 show-text 流量完全隔离，互不顶掉、互不堆叠；黑边贴合的空白微扰清不到它，`refresh_barfit()` 的「补报告」路径随之删除；
- 自持显示计时（`report_ms` 后移除），`end-file` 显式杀定时器并 `remove()`，旧文件的报告不再挂进新文件；
- `runtime.report_shown` 计数、`runtime.last_report_show`、`show_report` / `show_keep_original` 开关语义全部不变（探针 / E2E 判据沿用）。

### 25.4 门禁

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 T62 | `tools/sub-style-test.lua` | `\fad` 职员表轮次不采样、不套预设、不出报告（彩色帧夹具反证）；干净对白轮次采样成功并出「保持原样」报告 |
| 单测 T63 | 同上 | 连跳 3 次后第 4 次照常采样：每句 `\fad` 的彩色字幕仍被转黑白（`sub-color=#FFFFFF`） |
| 单测改写 | T32 / T37 / T48 / T57① | T32 改「永不改 osd-align + 报告进 overlay」；T37 改断言移除定时器延迟跟随 `report_ms`；T48 改「空白微扰后 overlay 仍存报告」（补报告路径已删）；T57① 同语义改写；stub 新增 `create_osd_overlay` / `timer_durs` |
| 真机回归 | E2E 5a–5n + probe-shift report | 报告区像素判据（y<36, x<420）在 overlay 下依旧命中；`sh-report-no-osd-align-change` 由「条件成立」变「恒成立」；全套 **PASS fail=0** |

> v1.0.16 → **v1.0.17** 的不变量：检测采样不得采「正在淡入 / 淡出的事件」；
> 左上角报告不得占用 show-text 消息栈、不得改全局 `osd-align-*`。API 版本不变。

## 26. v1.0.18：单轨双语按 Style 排版、竖排(@)字体保向

### 26.1 报障与根因

用户报障（《Fool Night 02》截图）：字幕轨只有一条「简日双语」ASS，`sub-text-ass`
显示为「中文\N日文」两行同屏，中文 `Dial-CN=78/MarginV50` 与日文 `Dial-JP=52/MarginV10`
在画面上大面积重叠。v1.0.16 对所有单轨双语一律「完全不写覆盖」，无法只移动其中一种语言。
真机读 `sub-ass-extradata` 确认该片是多 Style 结构（`Dial-CN` / `Dial-JP` / OP / ED / Note / Ruby …），
具备按 Style 定向覆盖的条件。

第二起报障：脚本选过字体后，OP/ED 两侧的竖排职员表变横排。根因是 ASS 竖排靠
**字体名 `@` 前缀**（字形旋转 90°，Aegisub 里显示为 `@` 开头的字体），全局
`FontName=` 覆盖把所有样式统一成横排字体。

### 26.2 实现

- `ass_style_info()` 解析 `[V4+ Styles]` 的 Format 列名，取每个 Style 的
  Alignment / MarginV / **Fontname**；
- `main_dialogue_lang_hint()` 只认底部对齐（Alignment 1/2/3）且语言可识别的
  Style，排除 Top / OP / ED / IN / Staff / Note / Screen / Title / Sign / FX /
  Ruby / Comment / Karaoke 与中性名；
- `single_language_style_entries()` 生成定向覆盖：中文在上、日文最下、英文居中
  （日文先按 `CN×dual_layout_scale` 限缩、再 ×`jp_size_ratio=0.85` 四舍五入；
  主对白描边按默认预设 `outline_cap=3` 封顶（原 >3 压到 3，原 <3 保持）；`MarginV` 按 **自适应行距**向上堆叠：
  下排行盒 `字号 + 2×实际描边` + `max(2, floor(4%×字号))`，详见 §26.5；
  总高度放不下时整体放弃）；
- 字体覆盖统一 `push_font_entry()`：中文 Style 定向写 `CN.FontName`（中文本身
  是 `@` 字体时保前缀），再对**每个 `@` 开头的样式**写 `Style.FontName=@新字体`
  保向，去重后纳入 `single_style.managed_keys`，每轮按完整键名清理、`end-file` 清空；
- 语言识别扩展：`Dial-CN` / `Dial-JP` / `Dial-EN` 等带分隔符词段、`english/eng/英文/英语/en`；
  双轨 `compute_layout()` 新增中英组合（EN 置底、不缩放）。

### 26.3 边界与门禁

| 项 | 结论 |
| --- | --- |
| 事件内联 `\pos` / 同事件 `\N` 双语 | 不拆（不解析 Dialogue 文本、不改事件），保持原样。若某句片源把双语写成同一事件 `\N` 双行共用 `Dial-CN=78`，这一句无法按行缩放（libass 无按行覆盖通道，事件改写需重建解码器，属禁区）；但《Fool Night 11》真机 IPC 与墨迹行高（中文 50px、日文 34px = 78/52 比例）确认该片对白是**两条独立 Style 事件**，`Dial-CN` / `Dial-JP` 定向分离有效（v1.0.18 §26.5 实测） |
| 共用同一 Style 的双语 | 无法识别语言，不写定向覆盖 |
| 总高度 > `PlayResY` | 不强制重排（防把中文推出画面，T65 回退用例） |
| 用户手动调位置 / 缩放 | `single_style.released=true`，本文件内 MarginV/Fontsize 让位；CN 字体覆盖保留 |
| API / conf | 不新增字段、动作或键；API 仍 `1.0.0` |

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 T64 / T65 / T66 | `tools/sub-style-test.lua` | 78/52 真实片源布局、EN 三行顺序、JP 限字号、字体作用域、手动让位、换片清场、超高回退、竖排 `@` 保向（无字体时不写 FontName） |
| 真机 5o（layout 轮） | `tools/sub-style-probe-bilingual-layout.lua` | 无预置状态 + 重载对照：原始 / 排版两帧差分，检查覆盖项、分离带、中文在上、日文贴底、**对白带行距收紧（gap≤8px）**、JP 像素缩小 |
| 真机 5o（font 轮） | 同上（`SUBSTYLE_BL_MODE=font`） | 预置 state 字体：`Vert-CN.FontName=@Noto Sans CJK SC`（竖排保向）、`Dial-CN.FontName` 无 `@`、无全局 `FontName=` |
| 门禁 | 全套 | 单测 **529** 条全绿；E2E 15 组 5a–5o **374 条 PASS / 0 FAIL** |

> ⚠ **本机实测（mpv 0.41，exp-fontsize 实验）**：按 Style 的 `Fontsize` 覆盖
> **只在字幕解码器 init 时生效**；会话中途改写 `sub-ass-style-overrides` 列表，
> 同一解码器只会重新应用 `MarginV` / `FontName` 等字段，`Fontsize` 保持 init 时的值
> （实验：init 时写 `Dial-JP.Fontsize=62.4` 生效；中途改写为 `20` 后带位置不变）。
> 因此布局像素判据必须走「重载文件 → 覆盖随新解码器 init」的 5o layout 轮，
> 不能用「同一会话内先删后写回」的 A/B 对照。这与 §19「override 变化触发
> UPDATE_SUB_HARD 重建」并不矛盾——重建会重读属性，但 per-style Fontsize
> 的应用时机在 mpv 内部绑定于 track 样式表的首次构建。

> v1.0.17 → **v1.0.18** 的不变量：单轨双语禁止全局 `Fontsize` / `PlayResY`；
> 字体覆盖不得丢失 `@` 竖排前缀；**双语文件禁用 force 渲染**（force 用
> `sub-font-size` 统一渲染对白，压平 CN/JP 字号层级——用户实机实证：
> `font=Noto` 状态启动时切 force，Dial-CN=78 与 Dial-JP=52 渲染成同字号；
> `wants_force()` 在 `bilingual_preserve` 时短路，file-loaded 识别双语后
> force→scale 切回，样式表字号随新渲染立即恢复；**force 触发条件进一步
> 收紧到显式 `size` / `outline`（全部文件）**——字体/颜色不再切 force，
> 彩色→黑白经样式表完成、字号层级全程保留，黑白字幕不动）。样式级彩色仍由黑白预设
> 经样式表 `PrimaryColour` / `OutlineColour` 替换（不走 force）；**内联
> `\1c` 逐词彩色（强调词/歌词）在双语文件上保留原色**——歌词不是对白
> 对话字幕，样式表覆盖不了内联标签（用户确认，2026-12-15）。定向键必须
> 可完整清理。API 版本不变。

### 26.4 补：标准白字黑边的描边判据 / 自动预设不写描边粗细

报障（用户截图《Fool Night 09》「不要 / やめろ」）：取消 force 渲染后字幕仍是白字 +
`#4A4243` 深灰紫描边，预设没有把它转成黑白。真机 IPC 证据：`sub-ass-style-overrides`
无颜色项、`sub-ass-override=scale`、`sub-ass-extradata` 中 `Dial-CN` / `Dial-JP`
均为 `PrimaryColour=&H00FFFFFF`、`OutlineColour=&H0043424A`（RGB 74,66,67，亮度 69、
饱和度 8）。

| 项 | 结论（源码 + 真机实证） |
| --- | --- |
| 采样缝档 | `sample_rendered_colors()` 旧逻辑主色 `lum ≥ 100`、描边 `lum < 60`，`#4A4243`（lum 69）落在 60~100 既不进主色也不进描边，`info.outline_color=nil`、`colored=false` |
| 标准黑白判据 | 旧 `is_standard_black_white()` 只查主色 ≥235，不查描边；白字 + 深灰紫描边被误判为标准白字黑边 → 预设跳过。现改为「主色近白（各通道 ≥235）+ 描边近纯黑（平均通道 ≤48）」；描边阈值改成 `lum < 100` 与主色无缝衔接；`outline_from_accent` 派生的虚假描边（少量抗锯齿 fringe）不参与近黑判定（T46b 守住） |
| 内外挂 | 新增 `is_white_with_nonblack_outline(info)`（主色近白 + 描边存在且非近黑），内封像素/外挂解析都走；不扩大原有彩色/灰色窄判据（T28 深色主色保持原样） |
| 自动预设不切 force | `apply_preset(quiet, is_auto)` 自动套用（`is_auto=true`）只写主色/描边色，不写 `t.outline`——否则 `needs_force()` 因显式 outline 成立而切 force，`sub-font-size` 会压平多 Style 字号层级；手动「套用预设样式」仍完整写入 `preset.outline` |
| scale 模式颜色即时生效 | 本机实测（mpv 0.41，640×360 外挂 ASS，override=scale 不变）：中途把 `PrimaryColour=&H00FFFFFF` / `OutlineColour=&H00000000` 写进 `sub-ass-style-overrides`，前后帧差分显示描边 `#4A4243` → `#000000`、白字像素数不变；不依赖设置 override 或微扰。`Outline=` 键同样可在 scale 模式改写样式表描边粗细（实验：`Outline=5` 描边像素 2742 → 5549），但自动预设未采用它（会改到所有 Style 的粗细） |
| 真机夹具边界 | 图片型（单帧 MJPEG、`--image-display-duration=inf`）内封 ASS 夹具下 mpv 不暴露 `sub-text`（恒 `nil`），像素采样检测无法触发；E2E 的 preset-g 改用 `video_frames=250, fps=25` 生成多帧真实视频流（mpv 判为 `Video`），并把字幕块排在视频块之前（否则 250 帧末尾的 tc=0 字幕块延迟 5s+ 才解码），默认样式配色用 `primary_ass='&H00FFFFFF'` / `outline_ass='&H0043424A'` 复现报障 |

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 T69 | `tools/sub-style-test.lua` | 内封白字 + `#4A4243` 描边检出并套预设、不写 outline-size、保持 scale、样式表写入配色且无 Fontsize/PlayResY；标准白字黑边保持原样；外挂解析路径同判 |
| 真机 preset-g | `tools/sub-style-e2e.py` + `probe-preset.lua` | 内封多帧 MKV：override=scale、`sub-outline-size` 保持基线 1.65、样式表含 `PrimaryColour` / `OutlineColour`；截图灰紫描边 1830 → 281、纯黑 1822、白字 1567、报告区差分 4234 |
| 门禁 | 全套 | 单测 **529** 条全绿；E2E 15 组 5a–5o **374 条 PASS / 0 FAIL** |

### 26.5 补：单轨双语行距自适应收紧（1.3 → 30px → 25px）

报障一（用户截图《Fool Night 11》「是她逼我妹妹转花的… / その人は妹を転花させた…」）：
白字黑边已正确，但中文与日文两行上下空白偏大（约 37px），要求「缩小一点，要能自动适应间距」。
真机 IPC 证据：覆盖列表含 `Dial-CN.MarginV=78` / `Dial-JP.MarginV=10`，样式表
`Dial-CN 78/MarginV50`、`Dial-JP 52/MarginV10`；1080p 同字号复现墨迹带中文
941..990、日文 1029..1062，可见间距 38px，与截图一致（确认是两条独立 Style 事件）。

| 项 | 结论（源码 + 真机实证） |
| --- | --- |
| 根因 | `single_style.line_gap = 1.3` 按 `ceil(下排 margin + 1.3×下排字号)` 堆叠，比 libass 行盒多留约 `0.2×字号`（52 字号约 10px） |
| 第一轮实现 | 自适应行距 `1.10×下排字号 + max(2, 4%×字号)`；1080p margin78 → margin70，间距 38 → **30px**（中文 949..998、日文 1029..1062） |
| libass 碰撞阈值（真机细化） | 逐字体/描边扫描：行盒碰撞阈值 = **下排字号 + 2×描边**（Noto 52/描边3 → diff58；52/描边1 → diff54；52/描边0 → diff52；六种字体一致）。低于阈值时 libass 把后一个事件（JP）整行推到中文上方，出现「日文在上、中文在下」错序 |
| 无法绕过碰撞 | 直接改事件 Layer 为 1 可绕过碰撞（0/1 层 m60：CN 959..1008、JP 1029..1062，不换序），但 mpv 样式覆盖不支持改事件 Layer（实测 `Dial-JP.Layer=1` / `Layer=1` / `Dialogue.Layer=1` 均被忽略）；`Collisions: Reverse` / mpv `--sub-line-spacing` / `--sub-ass-force-margins` 也不改变单行碰撞盒；`ScaleY` 等比例缩放同样按视觉字号计算行盒，无收益 |
| 报障二 | 第一轮 30px 后用户仍反馈「还是上下行距很宽」。给出可量化取舍后用户选择「描边减细 + 日文略小」：主对白描边 3 → 1、日文字号 52 → 44（间距 25px） |
| 报障三 | 用户随后要求「默认预设的黑色描边再厚一点」：出厂预设 `preset_outline` 2 → **3（特粗）**，主对白 `outline_cap` 同步 1 → **3**（原描边 >3 封顶到 3；原 0/1/2 保持原样不反向加粗；Top/OP/Sign/Vert 不动） |
| 最终实现（自适应） | `single_style = {outline_cap=3, jp_size_ratio=0.85, line_gap_ratio=0.04, min_line_gap=2}`；JP 有效字号 = `round(min(原字号, CN×dual_layout_scale) × 0.85)`（52 → 44）；主对白 Style 原描边 >3 时定向写 `Style.Outline=3`；`single_stack_step(size, outline) = size + 2×outline + max(2, floor(4%×size))`，EN/CN/三行堆叠/总高度检查同一公式，全部定向键仍纳入 `managed_keys` 清理 |
| 最终真机对照（1080p Noto 78/52） | 旧：中文 941..990、日文 1029..1062、间距 **38px**；描边1 方案 `Dial-CN.MarginV=58` 间距 25px；当前默认预设描边3：`Dial-JP.Fontsize=44` + `Dial-CN.Outline=3` / `Dial-JP.Outline=3` + `Dial-CN.MarginV=62`，中文 957..1006、日文 1036..1063、间距 **29px**（黑边明显加粗） |
| 探针修正 | 旧 5o 用 `bands[1]` 当「中文带」，实际是画面中部 175..187 的竖排 `Vert-CN` 职员表，中文在上的判据被弱化；现 `dialogue_bands()` 只取下半部（`y0 ≥ 60%` 帧高）对白带，断言 CN 带在 JP 带上方且 `1 ≤ gap ≤ 8px`，夹具原描边 5 封顶后断言 `Dial-CN.Outline=3` / `Dial-JP.Outline=3` / `Vert-CN.Outline=nil`。360 帧夹具最终 `Dial-JP.Fontsize=53`、`Dial-CN.MarginV=71`、gap=5px |
| 单测 | T64/T65/T66 期望按最终公式更新；新增 `t64-jp-size-tightened`（52→44）、`t64-outline-capped-at-preset`（原 5 → CN/JP 描边=3）、`t65-jp-tightened-in-three-lines`（三行场景同为 44）；小字号用例 40→34 时 CN MarginV 取 52（公式值已高于原生下限 50），证明非写死像素 |

| 层 | 位置 | 结果 |
| --- | --- | --- |
| 单测 | `tools/sub-style-test.lua` | T64/T65/T66 共 32 条，覆盖描边收紧、日文缩小、行距自适应与清理；总 **529 条全绿** |
| 真机 5o | `tools/sub-style-probe-bilingual-layout.lua` | `Dial-CN.MarginV=71`、`Dial-JP.Fontsize=53`、CN/JP `Outline=3`、对白带 `gap=5px`、中文在上 / 日文贴底 / 日文缩小全部 PASS |
| 门禁 | 全套 | 语法 42 文件 FAIL 0；单测 **529**；conf 52 项 PASS；E2E 15 组 **374 条 PASS / 0 FAIL** |

### 26.6 补：恢复默认后被自动预设顶回（reset 应按当前文件保持原样）

用户报障 + 截图：点菜单「恢复默认」后，左上角仍显示「已套用预设样式（黑白：主色 #FFFFFF / 描边 #000000）」，
字幕仍被强制转黑白。复现链：`reset()` 清空 state、`apply_all(true,true)` 把字幕还原为原始样式后，
旧代码在末尾写 `inspect_done=false` 并 `mp.add_timeout(inspect_delay=1.2, run_inspect)`；
1.2s 后像素采样再次识别到原始字幕（如白字 `#4A4243` 描边）为非标准黑白，自动 `apply_preset` 把样式表
`PrimaryColour/OutlineColour` 写回纯白/纯黑，于是「恢复默认」只生效了 1.2 秒。

| 项 | 结论（源码 + 真机实证） |
| --- | --- |
| 修复 | `reset()` 不再预约 `run_inspect`：`inspect_gen=inspect_gen+1` 作废旧检测链，`inspect_done=true`；新增 per-file `runtime.reset_original=true`，`run_inspect()` 看到即直接保持完成状态；`file-loaded`（新文件）清 `reset_original=false`，手动 `inspect` 消息也先清该标记，从而换文件或手动重检仍恢复自动检测/预设 |
| 单测 | 新增 T45e 4 条：首次自动套用 → `reset` 立即清掉 `PrimaryColour/OutlineColour` 覆盖 → `flush_timers()` 后仍保持原样 → `file-loaded` 换文件后自动预设恢复；总 **529 条全绿** |
| 真机 preset-a-reset | 在原有 preset-a（外挂彩色 fixture）自动套用后发送 `script-message reset`：0.5s 后 `sub-ass-style-overrides` 中 `PrimaryColour/OutlineColour` 为空；再等待 1.6s（超过 `inspect_delay=1.2s`）仍为空；截图字幕带回到原黄色（yellow=1840、white=0） |
| 门禁 | 语法 42 文件 FAIL 0；单测 **529**；conf 52 项 PASS；E2E 15 组 5a–5o **374 条 PASS / 0 FAIL**（生产整合包预计 381） |

### 26.7 补：选字体不生效 / 自动预设行距比恢复原样后套预设大

用户报障 + 截图：选 `Noto Sans CJK SC` 后对白字体没有变化，套用预设样式后字体才变；首次自动套用预设的上下间距很大，点「恢复默认」再手动「套用预设样式」间距就正常。

| 项 | 根因与修复（源码 + 真机实证） |
| --- | --- |
| Bug 1：选字体不生效 | ① `apply_all` 只用 `sub-font` 属性前后是否变化判定 `font_changed`；生产 `mpv.conf` 默认 `sub-font=Noto Sans CJK SC`，再选同一字体时属性不变，但样式表新增 `Dial-CN.FontName=...`，两跳重建未排队，FontName 只在解码器 init 生效 → 选字体看起来没反应。修复：`apply_style_channel` 返回 `FontName=` 覆盖签名是否变化，`apply_all` 把它并入 `font_changed`。② 顺带发现 `schedule_font_rebuild` 第二跳用 `mp.get_property_native('sub-ass-override')` 读 choice，mpv 对 `yes` 返回布尔 `true`，与字符串 `'yes'` 比较恒假，override 会卡在 `yes` 回不到 `scale`；现在统一用 `mp.get_property()` 读 choice（`apply_all` 的 `t_now/o_now` 同样修正）。 |
| Bug 2：自动预设行距大 | 单轨双语默认走 `single_style` 显式 `MarginV` 堆叠（`CN.MarginV=62`），把两行强制拉开；而「恢复默认」后 `single_style.released=true` 不再写 `MarginV`，手动套预设只改配色/字体，于是保留字幕组原生布局（libass 碰撞紧贴）。修复：`ass_note_text` 根据当前对白实际行顺序置 `runtime.single_natural_order`——首行日文/英文、末行中文时（日文事件在前），libass 原生碰撞已能把中文顶到日文上方并保持紧贴间距，`single_language_style_entries` 不再输出 `MarginV`（仍写 `JP.Fontsize` 缩小与 `Outline` 封顶）；中文事件在前才保留显式 `MarginV` 防止碰撞换序。另修复 `reapply_ass_track` 首次收到 `sub-ass-extradata` 直接 return 的漏应用。 |
| 单测 | 新增 5 条：`t64-natural-order-keeps-native-margins`、`t64-cn-first-keeps-explicit-margins`、`t64-layered-native-keeps-original-geometry`、`t68-same-subfont-still-queues-rebuild`、`t68-same-subfont-rebuild-returns-scale`；总 **529 条全绿** |
| 真机 5o | 新增 `font` 轮运行时选 Noto（`--sub-font` 基线同名）断言两跳重建 `saw_yes=true final=scale`；新增 `natural` 轮（日文事件在前夹具）断言无 `Dial-CN.MarginV`/`Dial-JP.MarginV`、`JP.Fontsize=53`、`Outline=3`、中文在上且 gap=8px；新增 `layered` 轮（CN Layer=1 / JP Layer=0 夹具）断言无 `Dial-CN.MarginV`/`Dial-JP.MarginV`/`Dial-JP.Fontsize`、白字分带中文在上紧贴；E2E 15 组 5a–5o **374 条 PASS / 0 FAIL** |

### 26.8 补：分层事件（CN Layer=1 / JP Layer=0）导致自动预设间距仍偏大

实际用户片源（`简日双语` 内封 ASS）事件为 `Dialogue: 1,...,Dial-CN` 与 `Dialogue: 0,...,Dial-JP`，libass 对不同 Layer 不做碰撞重排，原版靠 Style 自带 `MarginV`（CN50 / JP10）紧贴。旧 `single_natural_order` 只看 `sub-text` 首行语言，而该片源 `sub-text` 首行是中文，未命中，仍然写 `Dial-CN.MarginV=62` + `Dial-JP.Fontsize=44` 把间距拉大；「恢复原版后再手动套预设」只是因为 `single_style.released=true` 不再写布局覆盖。

修复：`ass_note_text` 解析 `sub-text/ass-full` 的 `Dialogue:` 层号与 Style，CN 层集合与 JP/EN 层集合不相交时置 `runtime.single_layered_native=true`，`single_language_style_entries` 跳过所有 `MarginV` 与 `Dial-JP.Fontsize`，仅保留 `Outline > 3 → 3` 封顶；单测 `t64-layered-native-keeps-original-geometry`；真机 `layered` 轮 `white_bands=2 cn=323..338 jp=344..353 gap=5` PASS。

### 26.9 v1.0.21：双语行距预设可选择并持久生效

用户希望把「此前的上下间距」（显式叠层 `MarginV` + 缩小日文）保留为可选预设，选择后之后自动套用都按它执行。设计：

| 项 | 实现 |
| --- | --- |
| 数据模型 | `preset.single_spacing`：`native`（默认，原版紧贴）/ `legacy`（旧版宽松）；保存在 `uosc-subtitle-style-preset.json`，`load_preset` 仅接受这两个值（旧缓存缺字段保持 `native`）；`preset-reset` 恢复 `native` |
| 应用逻辑 | `single_language_style_entries` 读取 `preset.single_spacing`：`legacy` 时无视 `single_layered_native` 与 `single_natural_order`，照常写显式叠层（夹具 78/52/描边3 → `CN.MarginV=62` / `JP.Fontsize=44` / `Outlines=3`）；`native` 时沿用 v1.0.20 分层/自然贴紧 |
| 菜单/消息 | 「预设样式」区新增两项可选预设「双语行距预设：原版紧贴 / 旧版宽松」；`single-spacing native|legacy` 立即保存、重新 `apply_all` 并刷新菜单；API 快照补 `preset.single_spacing`，白名单新增 `single-spacing`（31 个入口） |
| 单测 | 新增 4 条：`t64-layered-legacy-preset-stacks-spacing`、`t64-layered-legacy-preset-persisted`、`t64-spacing-preset-native-clears-stack`、`t64-legacy-spacing-preset-reloaded`（模拟重启读取缓存）；总 **529 条全绿** |
| 真机 5o | `layered` 轮新增「选择旧版预设立即写 `CN.MarginV`/`JP.Fontsize=44`」与「`preset.json` 已保存 `single_spacing=legacy`」两条断言；E2E 15 组 **374 条 PASS / 0 FAIL** |


### 26.10 v1.0.22：流媒体首句双语中字丢失（样式表写入门）

用户报障：torrserver 流播放 CR WEB-DL（内封「简日双语」单轨，CN+JP 同轨、CN 高 Layer 在上），初次打开视频转预设样式时**第一句双语的中字丢失**（只剩日文），seek 回去重播才恢复；本地文件从未复现。

| 项 | 内容 |
| --- | --- |
| 根因（真机实证） | 第一句双语显示期间（pt≈3.4–6.9），双语识别 / `preserve_bilingual_now` / 预设套用链写 `sub-ass-style-overrides` → 字幕解码器重建；**流上已消费的字幕包无法从 demuxer 队列重读**（内封字幕不支持向后 demux），重建后新解码器拿不到该包 → 首句中字整句丢失，seek 重新 demux 才恢复。本地文件播放中包仍可重读，历届 E2E 因此从未复现。补充实验：**暂停中本地文件**写列表同样丢当前句（重建后渲染层立即清空，重读要等恢复播放 demux） |
| 复现方法学 | 本地夹具此前永远复现不了：① 单 Cluster 夹具里 mpv 重建后按 Cluster 粒度重读包，所有包永远可重取 → 改为按 2s 切多 Cluster、字幕块归入其时间码所在簇（块时间码为**簇内相对值**，Matroska 规范）；② 差分带检测不能用白芯阈值（彩色黄字 RGB>225 看不见）→ 改字幕层 vs 视频层差分；③ **多 Cluster 夹具的簇内块序必须字幕块先于视频帧**（与单簇分支既有约定一致），否则 `--pause=yes` / 起播 ~2s 内 demuxer 读不到字幕块、`sub-text` 恒空，探针断言全面失真（v1.0.22 开发期间 39 项 E2E 假失败的根因之一） |
| 门禁设计 | **仅流媒体**（URL 网络协议头或 `demuxer-via-network`；`av://lavfi:` 等本地合成源不算流——误判曾让 E2E preset/pos/probe 组 26 项写入被错误挂起）：句中（`sub-text` / `secondary-sub-text` 非空且 `playback-time ≥ 0`）写入挂起 `runtime.style_list_pending`；0.25s 周期轮询，句间空档（`busy()==false`）落盘；连续对白 20 tick（5s）兜底；**暂停不计龄**（暂停中落盘清空画面字幕）；挂起值经 `style_list_current()` 作为「当前应生效列表」供后写者合并，防止互相冲掉；加载链（`playback-time < 0`，解码器 init 必须读到）与 `end-file` 清场强制直写。本地文件一律立即写，行为与 v1.0.21 完全一致，E2E 374 项契约零回退 |
| 实现 | 三个写入点全部改走 `runtime.style_list_write`（`apply_style_channel` / `preserve_bilingual_now` / end-file），状态与函数挂既有 `runtime` 表（主 chunk 顶满 LuaJIT 200 局部量上限，**不得新增顶层 local**——开发期间两次踩坑：`local style_list_gate`、`local function gate_log` 都直接炸加载）；`SUBSTYLE_GATE_DEBUG=1` 输出 `[SLG]` WRITE/DEFER/FLUSH 时序 |
| 单测 | `stylegate-*` 9 条：句中挂起 / 空档落盘+轮询停止 / 次轨句中挂起 / 19 tick 仍挂起、20 tick 兜底 / 暂停不计龄、恢复后兜底 / 加载链直写 / end-file 强制剥托管键 / **本地文件句中立即写**；总 **540 条全绿** |
| 真机验证 | torrserver 真实流：首句双语全程 `sub="会合\…"`，差分直方图 **CN 950–990 与 JP 1000–1070 双带全程在场**；两次句中写入 `DEFER`（pt 3.37/3.47），落盘移至句间空档（pt 6.92 `FLUSH(gap)`，`sub=""`）；seek 回看正常。E2E 15 组 **374 条 PASS / 0 FAIL** |

### 26.11 v1.0.23：第一句双语没有套上预设样式（套用类写入「立即生效 + 回退找回」）

v1.0.22 写入门的遗留代价：自动预设的检测（像素采样）必须等第一句显示后才能跑，写入落在句中只能挂起到空档 → 第一句永远保持原样式（用户报障「没有应用上第一句」：报告 OSD 显示已套用、渲染未变，描边 `#4A4243` ≠ 预设 `#000000`）。

| 项 | 内容 |
| --- | --- |
| 物理约束 | 流上句中换样式只有一条路：立即写（触发重建丢包）→ **seek 重 demux** 把已消费包重新投递给新解码器——用户原始报障「seek 回去就有了」即此机制；seek 目标点在 demuxer 回退缓存（默认 50MiB）内，不触发网络重缓冲 |
| 回退目标 | `sub-text/ass-full` 的 Dialogue 行解析当前句**所有事件的最早起始时间 −0.1s**。⚠ 真机教训：用 `sub-start`+0.05 只找回日文、中字仍丢——单轨双语是 CN/JP 两个事件、起始可差零点几秒，目标落在某包之后且关键帧夹在中间时该包不会被重投；目标早于最早包则关键帧重读必然覆盖全部字幕包。ass-full 解析失败退回 `sub-start−0.3` |
| 适用范围 | `runtime.style_list_apply_eager` 标记的「套用类」写入：`apply_preset`（自动检测 / 手动按键共用）、`set_font/size/bold/color/outline/outline_color`、`single-spacing`、`toggle-all`、`ass-fontsize-toggle`、`ass-pos-shift-toggle`。条件：流媒体 ∧ 句中（busy）∧ 句龄 ≤2s ∧ 未暂停；其余回落 `style_list_write` 原路径（本地立即 / 流上挂起）。暂停中不做 eager——seek 后字幕包不解码，画面字幕会消失 |
| 单测 | `stylegate-eager-*` 4 条：流上句中立即写 + seek 到解析目标（3.36−0.1=3.26）/ 句龄 >2s 回落挂起且不 seek / 本地立即写不 seek / 空档立即写不 seek；总 **547 条全绿** |
| 真机验证 | torrserver 流：EAGER-WRITE pt=3.44 → REDISPLAY-SEEK target=3.26（ass-full 解析 CN 3.36 / JP 3.44 取最早）→ 整句找回 `sub="待ち合わせ\n会合"`，CN 带（960–990 桶 ~1000px）与 JP 带（1000–1070）全程在场，seek 回看正常 |
| 可见代价 | 套用瞬间播放位置回跳句龄（≤2s，一般 ~1.2s），音视频从句首重放一次 |

### 26.12 v1.0.24：流媒体加载期 ASS 头预判（更好的首句解法，免回跳 seek）

v1.0.23 的 eager 路径能保住第一句，但以「套用瞬间回跳句龄 ≤2s 从句首重放」为代价。用户追问是否有更好解法，真机探针给出关键证据：`sub-ass-extradata` 在 torrserver 流 `t=0.03, pt=0` 即到达且含全部 `[V4+ Styles]` 颜色字段（`Dial-CN: PrimaryColour=&H00FFFFFF, OutlineColour=&H0043424A`），而首句 `sub-text` 到 `pt=3.378` 才出现。这意味着预设判定无需等待第一句像素。

| 项 | 内容 |
| --- | --- |
| 核心思路 | 在解码器 init 之前把样式表写好：解码器直接带新配色渲染第一句，句中根本不写 `sub-ass-style-overrides`，因此既不触发重建丢包、也不需要回退 seek 重 demux |
| 适用范围 | 严格限定「网络流 ∧ 内封 ASS ∧ 首个头 ∧ `not style_list_busy()` ∧ 明确判需要转黑白」。本地文件保留「先看到原字幕、再转黑白」时序与 E2E 契约；外挂字幕走 `parse_ass_file` 精确路径；标准黑白头、双轨跳过、迟到头返回 nil 回退原检测链；内联 `\1c` 彩字仍由像素采样兜底 |
| 实现 | `runtime.ass_header_preset_info(header)` 按 `[V4+ Styles]` 的 Format 列解析 `PrimaryColour` / `OutlineColour`（`&HAABBGGRR` → `#RRGGBB`），只取底部对齐主对白 Style（`main_dialogue_lang_hint`，非对白判定抽到 `runtime.non_dialogue_ass_style`），复用 `is_colored_hex` / `needs_preset` 判据；`reapply_ass_track` 在首个头分支提前 `apply_preset(true,true)` + `inspect_done=true` + 左上角报告。状态/函数挂 `runtime` 表，不新增主 chunk 顶层 local（LuaJIT 200 locals 上限） |
| 单测 | `early-preapply-*` 9 条：流上提前写 `PrimaryColour=&H00FFFFFF` / `OutlineColour=&H00000000` 且无 seek/二次检测 / 标准黑白不套 / 本地 / 外挂 / 双轨 / 迟到头跳过；总 **556 条全绿** |
| 真机对照 | 冷启动（清空持久化 state）首句 `pt=3.587`：关闭自动预设 `white=3027 black=0 graypurple=3530`；v1.0.24 `white=2924 black=3743 graypurple=261`；`[SLG]` 只有加载期 `EARLY-PREAPPLY` + `WRITE(immediate)`，无 `EAGER-WRITE` / `REDISPLAY-SEEK`。E2E 15 组 **374 条 PASS / 0 FAIL** |

### 26.13 v1.0.25：加载期预判的两个初次启动回归（原生几何 + 静默报告）

v1.0.24 上线后用户三图对照发现两处回归：正确套用版与原片版都保持字幕组原生紧贴行距/日文字号，而错误版出现「高间距 + 更小的日语字幕」（`Dial-CN.MarginV=62 / Dial-JP.MarginV=10 / Dial-JP.Fontsize=44`），且左上角报告与 uosc_danmaku 启动提示重叠串行。

| 项 | 内容 |
| --- | --- |
| 几何回归根因 | 预判发生在首句 `sub-text/ass-full` 之前，`single_layered_native` / `single_natural_order` 尚未判定，`single_language_style_entries()` 按默认分支写显式叠层；流上首句的清理写入又被 v1.0.22 门禁推迟到空档，错误几何跨句残留 |
| 修复 | 新增 `runtime.single_geometry_unknown`：预判期置 true，首句 `ass_note_text` / `style_list_reset` 复位；`single_language_style_entries()` 在该窗口返回 `{}`，解码器 init 只拿原生 ASS 几何 + 配色覆盖 |
| 报告撞字根因 | 预判 `pt≈0.2` 弹 6s 左上 `ass-events` 报告，uosc_danmaku 同时弹 3s「匹配内容 / 弹幕加载完成」提示，两者 `n7` 同位置互相覆盖 |
| 修复 | 加载期无感预判不弹报告（`runtime.last_report_show=false`）；保留 `[SLG] EARLY-PREAPPLY` 调试与 API 快照 |
| 竞态守卫 | `runtime.early_preapply_active` 期间禁止 eager seek（首句竞态到达走门禁挂起）；`sid=auto→1` 初始解析不触发 `reinspect_track()`，避免定位起播撤销预判并重检 eager seek |
| 验证 | 单测 **557 条全绿**（新增 `early-preapply-no-layout-override` / `early-preapply-no-osd-report`）；真实流冷启动与 `--start=19` 样式表只剩 `PrimaryColour=&H00FFFFFF \| OutlineColour=&H00000000`，无 `MarginV` / `Fontsize` / `EAGER-WRITE` / `REDISPLAY-SEEK`，截图像素几何与原片紧贴排版一致 |

### 26.14 v1.0.26：冷启动窗口硬边界（断点续播自动预设不生效）

生产配置 `save-position-on-quit=yes` + `watch-later-options=start,vid,aid,sid` 让重开文件直接恢复到上次位置（实测 `start=20.32, sid=1`）。此时 `sub-ass-extradata` 到达时首句已在同一时刻 demux，v1.0.25 预判的配色写入要么被写入门挂起等空档（当前句「没变化」），要么重建撞上 CN/JP 包投递只剩日文行。

| 项 | 内容 |
| --- | --- |
| 根因 | 加载期零 seek 预判成立的前提是「解码器 init 时尚无任何字幕包被消费」；冷启动 pt≈0 满足，断点续播 pt>1 不满足 |
| 修复 | 预判硬边界 `playback-time ≤ 1.0 ∧ not style_list_busy()`；续播 / 定位起播一律跳过，交回原像素检测 + v1.0.23 eager 回退 seek 重 demux |
| 竞态兜底 | 若预判调用期内首句到达产生 `runtime.style_list_pending`，清空挂起值并立即 `style_list_eager_write(pending)`，不静默挂起 |
| 验证 | 单测 **558 条全绿**（新增 `early-preapply-resume-not-early`）；真实流 `start=20.32/sid=1` 复现→修复：检测链 EAGER-WRITE / REDISPLAY-SEEK 后白字黑边生效、中日语双行完整、原生紧贴几何 |

### 26.15 v1.0.27：非对白字幕守卫（前面有 OP / 前段无对白时正片不套用）

用户报障：前面有 OP 或前段没有对白字幕时，正片对白（如 01:33「原来只是个光会耍嘴皮子的杂碎」）仍是原灰紫描边。复现片（OP Style `OP - CN` 白字黑边 0.5–5.5s → 对白 Style `Dial-CN` 白字 `#4A4243` 7s 起）证明 v1.0.26 首检采 OP 判「标准黑白」并锁死 `inspect_done=true`，对白出现后检测链不再运行；「前段没有对白字幕」实为片头只有 Staff / Title / Screen 等非对白字幕，同一锁死机制。

| 项 | 内容 |
| --- | --- |
| 守卫 | `runtime.current_subtitle_is_non_dialogue()` 解析 `sub-text/ass-full` 的 `Dialogue:` 第 4 列 Style 名，仅当全部命中 `runtime.non_dialogue_ass_style`（OP/ED/IN/Staff/Title/Screen/Note/Sign/Top 等）时返回 true；解析不到 Style 时返回 false，保持旧行为 |
| 检测链 | `run_inspect` 与 `sub-text` 观察器遇非对白段跳过采样、不置 `inspect_done`、不消耗 `inspect_total` / `inspect_attempts`，按 `inspect_retry_delay` 有界等待（900 次）；`runtime.early_preapplied` 为真时短路像素检测；`file-loaded` / 切轨经 `style_list_reset` 清零 `non_dialogue_wait` |
| 加载期预判 | `pt ≤ 1.0` 冷启动硬边界不变；允许「句中但全为非对白」时仍走零 seek ASS 头预判 |
| 验证 | 单测 **563 条全绿**（T70 五条：OP→对白两条 + ED→小剧场三条，`ed-then-omake-applies-preset` 有空档、`ed-omake-nogap-applies-preset` 无空档紧接）；ED→小剧场复现片有空档 `pt=5.08`、无空档 `pt=4.60` 均写入 `PrimaryColour` / `OutlineColour`；复现片 7.08s 正片对白即写入 `PrimaryColour=&H00FFFFFF` / `OutlineColour=&H00000000`；真实流冷启动零 seek 预判、定位起播 EAGER-WRITE + REDISPLAY-SEEK 均完好；E2E 15 组 **374 条 PASS / 0 FAIL** |

### 26.16 v1.0.28：流媒体几何未知窗口（修复 07 集先长间距后原样式）

用户报障 07 集「一开始是长上下间距，后面又变回原字幕样式」。07 集首句是片头单行屏幕字「小 钢 珠」（pt=0.04），对白从 pt=2.84 起。真机两条路径复现：

| 路径 | 现象 | 根因 | 修复 |
| --- | --- | --- | --- |
| 冷启动（pt≈0 预判） | pt=2.71 样式表 = 叠层 + 配色 → 「能不能别约在这里见面」长上下间距 + 缩小日文（图 1） | 首句单行到达时 `ass_note_text` 立即清 `single_geometry_unknown`，此时 layered / natural 尚未判定，`single_language_style_entries()` 按默认分支写 `Dial-CN.MarginV=62 / Dial-JP.MarginV=10 / Dial-JP.Fontsize=44` | `single_geometry_unknown` 只在 layered 判定成功或拿到 ≥2 行对白（natural 判定完成）时清除；单行/空档期间保持 true，只写配色不写叠层 |
| 续播（start=5.238） | pt=5.24 样式表 = 叠层（无配色）→ pt=6.42 空档清空 → 原样式紧贴（图 2）→ 之后才 EAGER 写配色 | `file-loaded` 加载链在几何未知时直接写叠层，空档 `FLUSH #=0` 清空造成「叠层→原样→黑边」跳变 | `style_list_reset()` 置 `single_geometry_unknown=true`；`reinspect_track()` 换轨重新置 true。v1.0.28 当时只对流媒体开窗（本地文件保留旧行为），该兼容分支已在 v1.0.29 移除 |

| 验证 | 结果 |
| --- | --- |
| 单测 | **569 条全绿**（T71 六条：预判无叠层 / 单行无叠层 / layered 无叠层 / 续播加载链无叠层 / natural 无 MarginV / 同 Layer 判定后才写叠层） |
| 真机 07 集 | 冷启动与续播 GPU 截屏：`能不能别约在这里见面`、`而且我讨厌小钢珠` 均白字纯黑描边 + 原生紧贴行距；`STYLE` 全程只有 `PrimaryColour=&H00FFFFFF \| OutlineColour=&H00000000`，无 `MarginV` / `Fontsize` 叠层 |
| E2E | 15 组 **374 条 PASS / 0 FAIL** |

### 26.17 v1.0.29：几何未知窗口统一与不必要兜底清理

v1.0.28 把几何未知窗口限定为流媒体（`style_list_reset()` 写 `runtime.style_list_stream()`），本地文件仍走加载链直写叠层——目的只是保留本地文件旧行为与 T64 / E2E 契约，属于不必要的兼容分支。v1.0.29 移除该分支并把相关兜底清理干净：

| 项目 | v1.0.28 | v1.0.29 |
| --- | --- | --- |
| 几何未知标志初始化 | 仅流媒体新文件置 true | 流媒体与本地文件统一：`style_list_reset()` 一律置 true，`reinspect_track()` 换轨置 true；`runtime.single_geometry_unknown` 初值即 true |
| 清除条件 | layered 判定成功或拿到 ≥2 行对白 | 不变；另修复首句双行且 `natural=false`（中文在前，与默认值相同）时清除标志后不触发应用的缺口——补一次 `apply_all(false)` + `nudge_reconfigure()` |
| 加载期预判内赋值 | 预判入口再写一次 `single_geometry_unknown = true` | 删除：reset 已置位；若首句已判定几何，预判不得把它回退为未知 |
| 单语样式兜底 | `single_style.jp_size_ratio or 0.85` / `outline_cap or 3` / `line_gap_ratio or 0.04` / `min_line_gap or 2`、`preset and preset.single_spacing`、`dual_layout_scale` 类型回退 | 删除（`single_style` 初始化即含这四项，`preset` 恒为表，`dual_layout_scale` 由 conf 数字项解析；范围仍由 `clamp(SCALE_MIN, SCALE_MAX)` 守护） |
| 保留的「仅流媒体」分支 | 样式表写入门、eager 回退 seek、加载期 ASS 头预判 | 保留：前两者因为本地文件字幕包可重读、重建不丢句；预判是流媒体零回跳 seek 的优化，本地文件走原检测链无代价 |
| 图片型视频例外 | 无（本地加载链直接写叠层，恰好掩盖） | 新增 `runtime.geometry_undeterminable()`：`current-tracks/video.image=true` 时 mpv 恒不填 `sub-text` / `sub-text-ass` / `sub-text/ass-full`，几何无法判定，窗口不得阻塞默认叠层（否则图片 + 内封双语 ASS 的定向排版永久失效；E2E 5o layout 轮单帧图片夹具暴露） |
| 5o 竖排夹具修正 | 单行 `@` 文本被 libass 横向重叠成不可读宽扁条 | 夹具事件改逐字 `\N` 竖列；探针 `stats()` 单独统计左侧 25% 区域 bbox、新增 `bl-vertical-staff-column`（高 ≥ 2×宽，实测 `count=604 bbox=14x74`），左侧竖排像素不再计入对白分带 |
| 验证 | 569 条 | 单测 **574 条全绿**（新增 T72 本地文件几何窗口 4 条：加载无叠层 / 单行无叠层 / CN 在前双行即写叠层 / 图片型视频不阻塞；T64 补 `t64-file-loaded-reopens-geometry-window`，T64/T65 夹具在 file-loaded 后补首句双行对白）；E2E 15 组 **375 条 PASS / 0 FAIL** |
