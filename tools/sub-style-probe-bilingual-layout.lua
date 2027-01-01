-- sub-style-probe-bilingual-layout.lua —— v1.0.18 单轨双语 Style 排版真机探针
--
-- 由 sub-style-e2e.py 5o 组运行，分两轮（SUBSTYLE_BL_MODE 环境变量选择）：
--   layout（默认，无预置状态）：重载对照。夹具 Dial-CN 78/MarginV50、
--     Dial-JP 80/MarginV10（故意让 JP > CN×0.8），脚本应写：
--       Dial-JP.Fontsize=53 / Dial-JP.MarginV=10 / Dial-CN.MarginV=71
--       Dial-CN.Outline=3 / Dial-JP.Outline=3
--     （v1.0.18 用户调整：默认预设描边 3（特粗），夹具原 5 封顶到 3；
--       80 先限缩到 62.4，再 ×0.85 取整为 53；
--       行盒 = 字号 + 2×描边 + max(2, floor(4%字号)) = 53+6+2=61 → margin=71）
--     基线帧剔除托管键，排版帧为重载后解码器带着覆盖 init 的渲染。
--     ⚠ 本机 mpv 实证：按 Style 的 Fontsize 只在解码器 init 时生效，
--       会话中途改写列表只对 MarginV / FontName 生效（exp-fontsize 实验），
--       因此布局像素判据必须走重载轮。
--   font（E2E 预置 state 字体）：只验属性——竖排(@)字体保向
--     （Vert-CN.FontName=@Noto Sans CJK SC）、Dial-CN.FontName 无 @、
--     无全局 FontName=（全局 FontName 会把 @ 样式压成横排）。
--
-- 探针自行 quit，不要在生产配置常驻加载。

local SETTLE = 1.2
local PREFIX = 'script-message-to uosc_subtitle_style '
local MODE = (os.getenv('SUBSTYLE_BL_MODE') or 'layout'):lower()

local pass, fail = 0, 0
local failures = {}
local ctx_original = nil
local font_rebuild_saw_yes = false
mp.observe_property('sub-ass-override', 'string', function(_, value)
    if value == 'yes' then font_rebuild_saw_yes = true end
end)

local function record(name, ok, detail)
    if ok then pass = pass + 1 else
        fail = fail + 1
        failures[#failures + 1] = name
    end
    print(string.format('PROBE %s %s%s', ok and 'PASS' or 'FAIL', name,
        detail and (' | ' .. tostring(detail)) or ''))
end

local function after(sec, fn) mp.add_timeout(sec, fn) end
local function cmd(c) mp.command(PREFIX .. c) end

local function override_value(key)
    for _, entry in ipairs(mp.get_property_native('sub-ass-style-overrides') or {}) do
        local value = entry:match('^%s*' .. key:gsub('%-', '%%-') .. '%s*=(.+)$')
        if value then return tonumber(value) or value end
    end
    return nil
end

local function override_raw(key)
    for _, entry in ipairs(mp.get_property_native('sub-ass-style-overrides') or {}) do
        local value = entry:match('^%s*' .. key:gsub('%-', '%%-') .. '%s*=(.+)$')
        if value then return value end
    end
    return nil
end

local function has_global_fontname()
    for _, entry in ipairs(mp.get_property_native('sub-ass-style-overrides') or {}) do
        if entry:match('^%s*FontName%s*=') then return true end
    end
    return false
end

local function stats(tag)
    local ok1, subtitles = pcall(mp.command_native, {'screenshot-raw', 'subtitles'})
    local ok2, video = pcall(mp.command_native, {'screenshot-raw', 'video'})
    if not (ok1 and ok2) or type(subtitles) ~= 'table' or type(video) ~= 'table'
        or not subtitles.data or not video.data
        or subtitles.w ~= video.w or subtitles.h ~= video.h then
        print('BL ' .. tag .. ' NO_FRAME')
        return nil
    end
    local w, h = subtitles.w, subtitles.h
    local sa, sb = subtitles.stride, video.stride
    local da, db = subtitles.data, video.data
    local rows = {}
    local count = 0
    -- 左侧竖排职员表区域（Vert-CN，Alignment=4）的 bbox：竖排应高远大于宽；
    -- 单行 @ 文本会横向重叠成宽扁条（用户截图指正），据此断言夹具确为竖列。
    local left = {x0 = w, x1 = -1, y0 = h, y1 = -1, count = 0}
    local left_x_limit = math.floor(w * 0.25)
    local left_y_limit = math.floor(h * 0.55)
    for y = 0, h - 1 do
        local row_count = 0
        for x = 0, w - 1 do
            local i, j = y * sa + x * 4 + 1, y * sb + x * 4 + 1
            local bb, gg, rr = da:byte(i, i + 2)
            local b2, g2, r2 = db:byte(j, j + 2)
            if math.abs(bb - b2) + math.abs(gg - g2) + math.abs(rr - r2) > 60 then
                if x < left_x_limit and y < left_y_limit then
                    left.count = left.count + 1
                    if x < left.x0 then left.x0 = x end
                    if x > left.x1 then left.x1 = x end
                    if y < left.y0 then left.y0 = y end
                    if y > left.y1 then left.y1 = y end
                elseif x >= left_x_limit then
                    -- 只把右侧对白区计入行带，左侧竖排职员表不干扰对白分带
                    row_count = row_count + 1
                end
            end
        end
        rows[y] = row_count
        count = count + row_count
    end
    local occupied = {}
    for y, n in pairs(rows) do if n >= 2 then occupied[#occupied + 1] = y end end
    table.sort(occupied)
    local bands = {}
    for _, y in ipairs(occupied) do
        local band = bands[#bands]
        if not band or y > band.y1 + 2 then
            bands[#bands + 1] = {y0 = y, y1 = y}
        else
            band.y1 = y
        end
    end
    local result = {tag = tag, w = w, h = h, count = count, rows = rows, bands = bands,
        left = left}
    local descriptions = {}
    for i, band in ipairs(bands) do
        descriptions[i] = string.format('%d..%d', band.y0, band.y1)
    end
    print(string.format('BL %-10s n=%d bands=[%s] CN.MarginV=%s JP.Fontsize=%s',
        tag, count, table.concat(descriptions, ','),
        tostring(override_value('Dial-CN.MarginV')),
        tostring(override_value('Dial-JP.Fontsize'))))
    return result
end

local function band_count(s, y0, y1)
    local n = 0
    for y = y0, y1 do n = n + (s.rows[y] or 0) end
    return n
end

local function finish()
    print(string.format('PROBE SUMMARY pass=%d fail=%d %s', pass, fail,
        fail == 0 and 'ALL_OK' or ('FAILED: ' .. table.concat(failures, ','))))
    mp.commandv('quit')
end

----------------------------------------------------------------
-- font 模式：预置 state 字体，只验字体作用域属性。
----------------------------------------------------------------
local function run_font_mode()
    record('bl-vertical-font-kept',
        override_raw('Vert-CN.FontName') == '@Noto Sans CJK SC',
        tostring(override_raw('Vert-CN.FontName')))
    record('bl-cn-font-plain',
        override_raw('Dial-CN.FontName') == 'Noto Sans CJK SC',
        tostring(override_raw('Dial-CN.FontName')))
    record('bl-no-global-fontname', not has_global_fontname(),
        tostring(has_global_fontname()))
    -- 生产 --sub-font 本身就是 Noto Sans CJK SC：选同一字体时 sub-font 属性不变，
    -- 但样式表 FontName= 覆盖新增必须仍触发两跳重建（中间 yes → 回 scale）。
    record('bl-font-rebuild-two-hop-returned-scale',
        font_rebuild_saw_yes and mp.get_property('sub-ass-override') == 'scale',
        string.format('saw_yes=%s final=%s', tostring(font_rebuild_saw_yes),
            tostring(mp.get_property('sub-ass-override'))))
    finish()
end

----------------------------------------------------------------
-- natural 模式：日文事件在前，libass 原生碰撞贴身排版；不写 MarginV。
----------------------------------------------------------------
local function run_natural_mode()
    record('bl-natural-no-cn-margin-override',
        override_value('Dial-CN.MarginV') == nil,
        tostring(override_value('Dial-CN.MarginV')))
    record('bl-natural-no-jp-margin-override',
        override_value('Dial-JP.MarginV') == nil,
        tostring(override_value('Dial-JP.MarginV')))
    record('bl-natural-jp-fontsize-override',
        math.abs((override_value('Dial-JP.Fontsize') or 0) - 53) < 0.01,
        tostring(override_value('Dial-JP.Fontsize')))
    record('bl-natural-outline-preset-capped',
        math.abs((override_value('Dial-CN.Outline') or 0) - 3) < 0.1
        and math.abs((override_value('Dial-JP.Outline') or 0) - 3) < 0.1,
        string.format('CN=%s JP=%s', tostring(override_value('Dial-CN.Outline')),
            tostring(override_value('Dial-JP.Outline'))))
    local s = stats('natural')
    if not s then
        record('bl-natural-frame-available', false, 'missing screenshot')
        finish()
        return
    end
    local db = {}
    for _, band in ipairs(s.bands) do
        if band.y0 >= math.floor(s.h * 0.6) then db[#db + 1] = band end
    end
    local cn_band, jp_band = db[1], db[#db]
    local gap = (cn_band and jp_band) and (jp_band.y0 - cn_band.y1 - 1) or -1
    record('bl-natural-chinese-above-japanese',
        #db >= 2 and cn_band and jp_band and cn_band.y0 < jp_band.y0
        and gap >= 1 and gap <= 8,
        string.format('bands=%d cn=%s jp=%s gap=%d', #db,
            cn_band and string.format('%d..%d', cn_band.y0, cn_band.y1) or 'nil',
            jp_band and string.format('%d..%d', jp_band.y0, jp_band.y1) or 'nil',
            gap))
    finish()
end

----------------------------------------------------------------
-- layered 模式：中文事件 Layer=1、日文 Layer=0；libass 不碰撞重排，
-- 必须完全保留字幕组原生 MarginV 与 JP 原字号（与恢复原版后一致）。
----------------------------------------------------------------
local function run_layered_mode()
    record('bl-layered-no-cn-margin-override',
        override_value('Dial-CN.MarginV') == nil,
        tostring(override_value('Dial-CN.MarginV')))
    record('bl-layered-no-jp-margin-override',
        override_value('Dial-JP.MarginV') == nil,
        tostring(override_value('Dial-JP.MarginV')))
    record('bl-layered-no-jp-fontsize-override',
        override_value('Dial-JP.Fontsize') == nil,
        tostring(override_value('Dial-JP.Fontsize')))
    local s = stats('layered')
    if not s then
        record('bl-layered-frame-available', false, 'missing screenshot')
        finish()
        return
    end
    -- 原版行距很紧，低分辨率下黑色描边会让差分带连成一条；改按白色字芯
    -- （RGB 都 >225）分带，验证中文在上、日文在下且保持紧贴。
    local ok_shot, shot = pcall(mp.command_native, {'screenshot-raw', 'subtitles'})
    if not ok_shot or type(shot) ~= 'table' or not shot.data then
        record('bl-layered-white-bands', false, 'no raw subtitles frame')
        finish()
        return
    end
    local w, h, stride, data = shot.w, shot.h, shot.stride, shot.data
    local occupied = {}
    for y = math.floor(h * 0.6), h - 1 do
        local nw = 0
        for x = 0, w - 1 do
            local i = y * stride + x * 4 + 1
            local bb, gg, rr = data:byte(i, i + 2)
            if rr > 225 and gg > 225 and bb > 225 then nw = nw + 1 end
        end
        if nw >= 3 then occupied[#occupied + 1] = y end
    end
    local bands = {}
    for _, y in ipairs(occupied) do
        local band = bands[#bands]
        if not band or y > band.y1 + 1 then
            bands[#bands + 1] = {y0 = y, y1 = y}
        else
            band.y1 = y
        end
    end
    local cn_band, jp_band = bands[1], bands[#bands]
    local gap = (cn_band and jp_band) and (jp_band.y0 - cn_band.y1 - 1) or -1
    record('bl-layered-chinese-above-japanese-tight',
        #bands >= 2 and cn_band and jp_band and cn_band.y0 < jp_band.y0
        and gap >= 1 and gap <= 12,
        string.format('white_bands=%d cn=%s jp=%s gap=%d', #bands,
            cn_band and string.format('%d..%d', cn_band.y0, cn_band.y1) or 'nil',
            jp_band and string.format('%d..%d', jp_band.y0, jp_band.y1) or 'nil',
            gap))
    -- v1.0.21：选择「旧版宽松」行距预设，应立即写入显式叠层并持久保存。
    cmd('single-spacing legacy')
    after(1.0, function()
        record('bl-layered-legacy-preset-stacks-spacing',
            override_value('Dial-CN.MarginV') ~= nil
            and override_value('Dial-JP.Fontsize') == 44,
            string.format('CN.MarginV=%s JP.Fontsize=%s',
                tostring(override_value('Dial-CN.MarginV')),
                tostring(override_value('Dial-JP.Fontsize'))))
        local preset_path = mp.command_native(
            {'expand-path', '~~/uosc-subtitle-style-preset.json'})
        local f = preset_path and io.open(preset_path, 'rb')
        local content = f and f:read('*a') or ''
        if f then f:close() end
        record('bl-layered-legacy-preset-saved',
            content:find('"single_spacing":"legacy"', 1, true) ~= nil,
            content)
        finish()
    end)
end

----------------------------------------------------------------
-- layout 模式：无状态，重载对照像素判据。
----------------------------------------------------------------
local function check_layout(original, arranged)
    record('bl-cn-margin-override',
        math.abs((override_value('Dial-CN.MarginV') or 0) - 71) < 0.1,
        tostring(override_value('Dial-CN.MarginV')))
    record('bl-jp-margin-override',
        math.abs((override_value('Dial-JP.MarginV') or 0) - 10) < 0.1,
        tostring(override_value('Dial-JP.MarginV')))
    record('bl-jp-fontsize-override',
        math.abs((override_value('Dial-JP.Fontsize') or 0) - 53) < 0.01,
        tostring(override_value('Dial-JP.Fontsize')))
    record('bl-outline-preset-capped',
        math.abs((override_value('Dial-CN.Outline') or 0) - 3) < 0.1
        and math.abs((override_value('Dial-JP.Outline') or 0) - 3) < 0.1
        and override_value('Vert-CN.Outline') == nil,
        string.format('CN=%s JP=%s Vert=%s',
            tostring(override_value('Dial-CN.Outline')),
            tostring(override_value('Dial-JP.Outline')),
            tostring(override_value('Vert-CN.Outline'))))
    record('bl-no-global-fontsize', override_value('Fontsize') == nil,
        tostring(override_value('Fontsize')))
    record('bl-no-global-playres', override_value('PlayResY') == nil,
        tostring(override_value('PlayResY')))
    if not original or not arranged then
        record('bl-frames-available', false, 'missing screenshot')
        finish()
        return
    end
    record('bl-original-two-language-lines-visible',
        original.count > 500 and #original.bands >= 1,
        string.format('n=%d bands=%d', original.count, #original.bands))
    -- 只取画面下半部的对白带（排除 175..187 的竖排 Vert-CN 职员表），
    -- 避免旧逻辑误把 Vert 带当成「中文在上」而没真正校验中/日两条对白。
    local function dialogue_bands(s)
        local out = {}
        for _, band in ipairs(s.bands) do
            if band.y0 >= math.floor(s.h * 0.6) then out[#out + 1] = band end
        end
        return out
    end
    local db = dialogue_bands(arranged)
    local cn_band = db[1]
    local jp_band = db[#db]
    local gap = (cn_band and jp_band) and (jp_band.y0 - cn_band.y1 - 1) or -1
    record('bl-arranged-two-separated-bands',
        #db >= 2 and cn_band and jp_band and gap > 0,
        string.format('dialogue_bands=%d cn=%s jp=%s gap=%d',
            #db,
            cn_band and string.format('%d..%d', cn_band.y0, cn_band.y1) or 'nil',
            jp_band and string.format('%d..%d', jp_band.y0, jp_band.y1) or 'nil',
            gap))
    record('bl-chinese-above-japanese',
        cn_band and jp_band and cn_band.y0 < jp_band.y0
        and cn_band.y1 < jp_band.y0
        and band_count(arranged, cn_band.y0, cn_band.y1) > 100,
        string.format('cn=%s jp=%s',
            cn_band and string.format('%d..%d', cn_band.y0, cn_band.y1) or 'nil',
            jp_band and string.format('%d..%d', jp_band.y0, jp_band.y1) or 'nil'))
    record('bl-arranged-gap-tight', gap >= 1 and gap <= 8,
        string.format('gap=%dpx (v1.0.18 自适应收紧后应 ≤8px)', gap))
    record('bl-japanese-remains-bottom',
        band_count(arranged, math.floor(arranged.h * 0.91), arranged.h - 1) > 100,
        tostring(band_count(arranged, math.floor(arranged.h * 0.91), arranged.h - 1)))
    record('bl-japanese-shrinks',
        arranged.count < original.count * 0.9,
        string.format('original=%d arranged=%d', original.count, arranged.count))
    -- 左侧竖排职员表：夹具必须真的是可读竖列（高 ≥ 2×宽），不能是单行 @ 文本
    -- 横向重叠成宽扁条（用户截图指正「左边的字不可读，应竖着」）。
    local lb = arranged.left
    local lb_w = (lb and lb.x1 >= 0) and (lb.x1 - lb.x0 + 1) or 0
    local lb_h = (lb and lb.y1 >= 0) and (lb.y1 - lb.y0 + 1) or 0
    record('bl-vertical-staff-column',
        lb ~= nil and lb.count > 80 and lb_h >= lb_w * 2,
        string.format('count=%d bbox=%dx%d', lb and lb.count or 0, lb_w, lb_h))
    finish()
end

local loaded_files = 0
mp.register_event('file-loaded', function()
    if MODE == 'font' then
        -- 运行时选字体（生产 --sub-font 已是 Noto Sans CJK SC，属性不变仍需重建）
        after(3.0, function()
            mp.commandv('script-message-to', 'uosc_subtitle_style', 'font',
                'Noto Sans CJK SC')
        end)
        after(4.5, run_font_mode)
        return
    end
    if MODE == 'natural' then
        after(4.5, run_natural_mode)
        return
    end
    if MODE == 'layered' then
        after(4.5, run_layered_mode)
        return
    end
    loaded_files = loaded_files + 1
    if loaded_files > 2 then return end
    after(4.5, function()
        if loaded_files == 2 then
            check_layout(ctx_original, stats('arranged'))
            return
        end
        -- 临时移除脚本托管的定向项，取得原始排版基线；不调用 reset，
        -- 以免改变用户状态或触发黑边 / 字号等无关通道。
        local kept = {}
        for _, entry in ipairs(mp.get_property_native('sub-ass-style-overrides') or {}) do
            if not entry:match('^Dial%-[CNJP]+%.') then kept[#kept + 1] = entry end
        end
        mp.set_property_native('sub-ass-style-overrides', kept)
        mp.commandv('show-text', ' ', 60)
        after(SETTLE, function()
            ctx_original = stats('original')
            -- 同文件重新加载：按 Style 的 Fontsize 只在解码器 init 时生效，
            -- 必须让主脚本在 file-loaded 写好覆盖后随新解码器一起 init。
            mp.commandv('loadfile', mp.get_property('path'))
        end)
    end)
end)
