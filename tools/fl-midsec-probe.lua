
local t0 = nil
local function ts() if not t0 then t0 = mp.get_time() end return mp.get_time() - t0 end
local function bands(tag)
    local ok1, sub = pcall(mp.command_native, {'screenshot-raw', 'subtitles'})
    local ok2, vid = pcall(mp.command_native, {'screenshot-raw', 'video'})
    if not (ok1 and ok2) or type(sub) ~= 'table' or type(vid) ~= 'table'
        or not sub.data or not vid.data or sub.w ~= vid.w or sub.h ~= vid.h then
        print('CTL '..tag..' NO_FRAME') return end
    local rows = {}
    for y = math.floor(sub.h*0.35), sub.h-1 do
        local n = 0
        for x = 0, sub.w-1 do
            local i = y*sub.stride + x*4 + 1
            local j = y*vid.stride + x*4 + 1
            local bb,gg,rr = sub.data:byte(i,i+2)
            local b2,g2,r2 = vid.data:byte(j,j+2)
            if math.abs(bb-b2)+math.abs(gg-g2)+math.abs(rr-r2) > 60 then n = n+1 end
        end
        rows[y] = n
    end
    local occ = {}
    for y,n in pairs(rows) do if n>=3 then occ[#occ+1]=y end end
    table.sort(occ)
    local bands = {}
    for _,y in ipairs(occ) do
        local b = bands[#bands]
        if not b or y > b.y1+2 then bands[#bands+1]={y0=y,y1=y} else b.y1=y end
    end
    local d = {}
    for i,b in ipairs(bands) do d[i]=string.format('%d..%d',b.y0,b.y1) end
    print(string.format('CTL %-8s t=%5.2f bands=[%s] sub=%q sec=%q',
        tag, ts(), table.concat(d,','),
        tostring(mp.get_property('sub-text')),
        tostring(mp.get_property('secondary-sub-text'))))
end
mp.register_event('file-loaded', function()
    t0 = mp.get_time()
    mp.add_timeout(3.0, function()
        print(string.format('CTL %5.2f >>> set secondary-sid=2 (mid-sentence)', ts()))
        mp.commandv('set', 'secondary-sid', '2')
    end)
    for _, t in ipairs({2.5, 3.5, 4.0, 5.0, 6.0, 7.0, 7.5, 8.0, 9.0}) do
        mp.add_timeout(t, function() bands('t'..t) end)
    end
    mp.add_timeout(9.5, function()
        mp.commandv('seek','3.0','absolute')
        mp.add_timeout(1.5, function()
            bands('after-seek')
            mp.commandv('quit')
        end)
    end)
end)
