-- Progress toward an achievement by view (addon/Journal/TofuSeries.lua, ACHP): one number for everyone, and a number for each faction (every bounty target there is now). Run: lua tools/series_test.lua addon/Journal
local dir = arg and arg[1] or "addon/Journal"
local own, rows = "H", {}
Journal = {
	OwnFaction = function () return own end,
	Fire = function () end,
	On = function () end,
	Request = function (command, _, done) if command == "ACHP" then done({ rows = rows }) end end,
}
GetTime = function () return 0 end
assert(loadfile(dir .. "/TofuSeries.lua"))()
local S = Journal.Series
local function split(text) local out = {} for field in text:gmatch("[^,]+") do table.insert(out, field) end return out end
local function check(id, view, have, need, together)
	local h, n, _, _, _, t = S.AmountIn(id, view)
	assert(h == have and n == need and t == together, string.format("%d in %s: %s / %s, together %s", id, view, tostring(h), tostring(n), tostring(t)))
end

-- 60025: a Horde character with 12 of 58, an Alliance one with 20 of 55 (the furthest, so 55 stands for the account); 1723 has one number.
rows = { split("60025,N,55,1,12,20,3,12,1,20,3,24,12,24,55,58"), split("1723,N,100,5,37,37,1,0,0,37,1,37,0,37") }
S.LoadAmounts()
check(60025, "C", 12, 58, 12)
check(60025, "H", 12, 58, 12)
check(60025, "A", 20, 55, 24)
check(60025, "E", 20, 55, 24)
check(1723, "A", 37, 100, 37)
check(1723, "H", 0, 100, 0)
own = "A"
check(60025, "C", 12, 55, 12)
print("series test OK")
