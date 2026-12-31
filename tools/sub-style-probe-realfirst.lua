-- sub-style-probe-realfirst.lua —— 真实片源时间线探针 v2（单轨双语、用户真实流程）
--
-- 已知：CR WEB-DL 内封「简日双语」单轨（CN+JP 同轨，CN 事件高 Layer 在上）。
-- 用户流程：打开视频（不选次轨），第一句双语显示中脚本自动处理，中字丢失；
-- seek 回去恢复。
--
-- 本探针：记录 sub-text 跳变（带 playback-time）、记录脚本相关属性写入、
-- 在首句显示期密集做差分带统计（10px 桶行数直方图，能看出 CN 上带/JP 下带），
-- 首句结束后 seek 回句首重拍对比。
--
-- SUBSTYLE_RF_NOSCRIPT=1 时本探针仍工作，用于无脚本对照轮。

local t0 = nil
local function ts() if not t0 then t0 = mp.get_time() end return mp.get_time() - t0 end

local function pt() return mp.get_property_number('playback-time', -1) end

local function bands(tag)
    local ok1, sub = pcall(mp.command_native, {'screenshot-raw', 'subtitles'})
    local ok2, vid = pcall(mp.command_native, {'screenshot-raw', 'video'})
    if not (ok1 and ok2) or type(sub) ~= 'table' or type(vid) ~= 'table'
        or not sub.data or not vid.data then
        print(string.format('RF %7.2f %s NO_FRAME', ts(), tag)) return
    end
    local h, stride, vs = sub.h, sub.stride, vid.stride
    -- 10px 桶直方图（0.4h..h），每桶累计差分行内像素数
    local bucket = {}
    for y = math.floor(h * 0.4), h - 1 do
        local n = 0
        for x = 0, sub.w - 1 do
            local i = y * stride + x * 4 + 1
            local j = y * vs + x * 4 + 1
            local bb, gg, rr = sub.data:byte(i, i + 2)
            local b2, g2, r2 = vid.data:byte(j, j + 2)
            if math.abs(bb - b2) + math.abs(gg - g2) + math.abs(rr - r2) > 60 then
                n = n + 1
            end
        end
        if n >= 3 then
            local k = math.floor(y / 10)
            bucket[k] = (bucket[k] or 0) + n
        end
    end
    local parts = {}
    for k, v in pairs(bucket) do parts[#parts + 1] = string.format('%d0:%d', k, v) end
    table.sort(parts)
    print(string.format('RF %7.2f %s pt=%7.2f hist=[%s] sub=%q',
        ts(), tag, pt(), table.concat(parts, ','),
        tostring(mp.get_property('sub-text'))))
end

for _, prop in ipairs({'sub-text', 'sub-ass-style-overrides',
                       'sub-ass-override', 'sub-pos', 'sub-scale'}) do
    mp.observe_property(prop, 'native', function(_, val)
        local v = tostring(val)
        if #v > 70 then v = v:sub(1, 70) .. '...' end
        print(string.format('RF %7.2f W %s = %s', ts(), prop, v))
    end)
end

local first_seen = nil      -- 首句首见时刻（wall）
local first_pt = nil        -- 首句首见 playback-time
local observed_end = false

mp.observe_property('sub-text', 'string', function(_, val)
    local now = ts()
    if val and val ~= '' and val ~= 'nil' and not first_seen then
        first_seen = now
        first_pt = pt()
        print(string.format('RF %7.2f FIRST pt=%7.2f text=%q', now, first_pt,
            tostring(val)))
    end
end)

mp.register_event('file-loaded', function()
    t0 = mp.get_time()
    print(string.format('RF %7.2f file-loaded sid=%s sec=%s tracks=%s', ts(),
        tostring(mp.get_property('sid')),
        tostring(mp.get_property('secondary-sid')),
        tostring(mp.get_property('track-list/count'))))
    -- 每 0.7s 一次带统计
    mp.add_periodic_timer(0.7, function()
        if not first_seen then bands('pre') return end
        if mp.get_time() - first_seen < 12 then bands('dur') end
    end)
    -- 首句出现 12s 后：seek 回首句起点前 0.3s，重拍对比
    mp.add_periodic_timer(0.5, function()
        if first_seen and not observed_end and mp.get_time() - first_seen > 12 then
            observed_end = true
            local back = math.max(0, (first_pt or 0) - 0.3)
            print(string.format('RF %7.2f SEEK-BACK to %.2f', ts(), back))
            mp.commandv('seek', tostring(back), 'absolute')
            mp.add_timeout(2.0, function() bands('after-seek') end)
            mp.add_timeout(3.5, function() bands('after-seek2') end)
            mp.add_timeout(5.0, function() mp.commandv('quit') end)
        end
    end)
    mp.add_timeout(420, function()
        print('RF NO-DIALOGUE within 420s')
        mp.commandv('quit')
    end)
end)
