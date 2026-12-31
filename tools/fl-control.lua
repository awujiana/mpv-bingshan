local t0 = nil
local function ts() if not t0 then t0 = mp.get_time() end return mp.get_time() - t0 end
local function bands(tag)
    local ok1, sub = pcall(mp.command_native, {'screenshot-raw', 'subtitles'})
    local ok2, vid = pcall(mp.command_native, {'screenshot-raw', 'video'})
    if not (ok1 and ok2) or type(sub) ~= 'table' or type(vid) ~= 'table'
        or not sub.data or not vid.data or sub.w ~= vid.w or sub.h ~= vid.h then
        print('CTL ' .. tag .. ' NO_FRAME') return end
    local rows = {}
    for y = math.floor(sub.h * 0.45), sub.h - 1 do
        local n = 0
        for x = 0, sub.w - 1 do
            local i = y * sub.stride + x * 4 + 1
            local bb, gg, rr = sub.data:byte(i, i + 2)
            if rr > 225 and gg > 225 and bb > 225 then n = n + 1 end
        end
        rows[y] = n
    end
    local occ = {}
    for y, n in pairs(rows) do if n >= 3 then occ[#occ + 1] = y end end
    table.sort(occ)
    local bands = {}
    for _, y in ipairs(occ) do
        local b = bands[#bands]
        if not b or y > b.y1 + 2 then bands[#bands + 1] = {y0 = y, y1 = y}
        else b.y1 = y end
    end
    local d = {}
    for i, b in ipairs(bands) do d[i] = string.format('%d..%d', b.y0, b.y1) end
    print(string.format('CTL %-8s t=%5.2f bands=[%s] sub=%q sec=%q',
        tag, ts(), table.concat(d, ','),
        tostring(mp.get_property('sub-text')),
        tostring(mp.get_property('secondary-sub-text'))))
end
mp.register_event('file-loaded', function()
    t0 = mp.get_time()
    for _, t in ipairs({0.5, 1.0, 1.5, 2.0, 3.0, 5.0}) do
        mp.add_timeout(t, function() bands('t' .. t) end)
    end
    mp.add_timeout(5.5, function()
        print(string.format('PROBE SUMMARY pass=0 fail=0 DONE'))
        mp.commandv('quit')
    end)
end)
