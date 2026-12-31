-- sub-style-probe-firstline.lua —— 真机探针：初次打开双语视频时第一句中字是否丢失
--
-- 用户报障（v1.0.21）：初次打开视频、脚本自动处理（转预设样式）时，第一句
-- 双语字幕的中字整句丢失（只剩日文），跳回去重播中字才出现。
--
-- 脚本自身的设计注释（uosc_subtitle_style.lua 头部）早就记录了 mpv 行为：
--   「override 切换 / 列表变化都会让字幕解码器重建，重建后新解码器拿不到
--     已消费的包 → 当前句丢失。外挂字幕会被 sub_preload 全量重载而侥幸无恙，
--     内封字幕则必然中招。」
-- 本探针做时间线观测：每个 rebuild 相关属性的变化都打时间戳，并在多个
-- 检查点统计「中文带 + 日文带」是否都在（差分白色字芯聚带），从而把
-- 「哪次写入打掉了首句」与「是否真的丢」关联起来。
--
-- 夹具（sub-style-repro-firstline.py）：CN(lang=chi)+JP(lang=jpn) 双内封轨，
-- 事件 t=0 起持续 60s —— 首检链全程落在第一句双语事件显示期内。
--
-- 探针自行 quit，不要在生产配置常驻加载。

local pass, fail = 0, 0
local failures = {}

-- SUBSTYLE_FL_APPLY=1：t≈1.5s 显式发 preset-apply（复刻用户「转预设样式」动作），
-- 让 style-overrides 列表写入（→解码器重建）确定性落在第一句事件显示期内。
local APPLY_MODE = (os.getenv('SUBSTYLE_FL_APPLY') or '') == '1'

local function record(name, ok, detail)
    if ok then pass = pass + 1 else
        fail = fail + 1
        failures[#failures + 1] = name
    end
    print(string.format('PROBE %s %s%s', ok and 'PASS' or 'FAIL', name,
        detail and (' | ' .. tostring(detail)) or ''))
end

local t0 = nil
local function ts()
    if not t0 then t0 = mp.get_time() end
    return mp.get_time() - t0
end

-- 时间线：rebuild 相关属性一变就打点（对齐预设套用时刻与丢句时刻）
local WATCH = {
    'sub-text', 'secondary-sub-text',
    'sub-ass-override', 'secondary-sub-ass-override',
    'sub-pos', 'secondary-sub-pos',
    'sub-scale', 'secondary-sub-scale',
    'sub-ass-style-overrides', 'secondary-sub-delay',
}
for _, prop in ipairs(WATCH) do
    mp.observe_property(prop, 'native', function(_, val)
        local v = tostring(val)
        if #v > 120 then v = v:sub(1, 120) .. '...' end
        print(string.format('TL %5.2f %s = %s', ts(), prop, v))
    end)
end

-- 差分聚带（subtitles 层 vs video 层，diff>60）：任意颜色的字幕都能看见
--（白色字芯检测看不见黄/彩字，会造成假阳性）。只看画面下半部（对白区）。
local function diff_bands(tag)
    local ok1, sub = pcall(mp.command_native, {'screenshot-raw', 'subtitles'})
    local ok2, vid = pcall(mp.command_native, {'screenshot-raw', 'video'})
    if not (ok1 and ok2) or type(sub) ~= 'table' or type(vid) ~= 'table'
        or not sub.data or not vid.data or sub.w ~= vid.w or sub.h ~= vid.h then
        print('FL ' .. tag .. ' NO_FRAME')
        return nil
    end
    local w, h = sub.w, sub.h
    local rows = {}
    for y = math.floor(h * 0.45), h - 1 do
        local n = 0
        for x = 0, w - 1 do
            local i = y * sub.stride + x * 4 + 1
            local j = y * vid.stride + x * 4 + 1
            local bb, gg, rr = sub.data:byte(i, i + 2)
            local b2, g2, r2 = vid.data:byte(j, j + 2)
            if math.abs(bb - b2) + math.abs(gg - g2) + math.abs(rr - r2) > 60 then
                n = n + 1
            end
        end
        rows[y] = n
    end
    local occupied = {}
    for y, n in pairs(rows) do if n >= 3 then occupied[#occupied + 1] = y end end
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
    local desc = {}
    for i, b in ipairs(bands) do desc[i] = string.format('%d..%d', b.y0, b.y1) end
    print(string.format('FL %-10s t=%5.2f bands=[%s] sub=%q sec=%q',
        tag, ts(), table.concat(desc, ','),
        tostring(mp.get_property('sub-text')),
        tostring(mp.get_property('secondary-sub-text'))))
    return {bands = bands}
end

local checkpoints = {1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0}
local done = {}

mp.register_event('file-loaded', function()
    t0 = mp.get_time()
    if APPLY_MODE then
        mp.add_timeout(1.5, function()
            print(string.format('TL %5.2f >>> preset-apply (explicit)', ts()))
            mp.commandv('script-message-to', 'uosc_subtitle_style',
                        'preset-apply')
        end)
    end
    local function at(i)
        if i > #checkpoints then
            -- 终判：最后一个检查点两带俱在才算健康；中途丢过 = 复现
            local last = diff_bands('final')
            local n = last and #last.bands or 0
            record('firstline-both-bands-visible', n >= 2,
                string.format('bands=%d', n))
            print(string.format('PROBE SUMMARY pass=%d fail=%d %s', pass, fail,
                fail == 0 and 'ALL_OK' or
                ('FAILED: ' .. table.concat(failures, ','))))
            mp.commandv('quit')
            return
        end
        local delay = checkpoints[i] - ts()
        if delay < 0 then delay = 0 end
        mp.add_timeout(delay, function()
            local s = diff_bands(string.format('t%.1f', checkpoints[i]))
            done[i] = s and #s.bands or 0
            at(i + 1)
        end)
    end
    at(1)
end)
