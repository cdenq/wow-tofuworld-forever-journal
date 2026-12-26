-- The Statistics page (TofuStatistics.lua): the columns' order, short numbers and their full hover, the Journal's statistics in the stock categories and in their own, the replaced ones, and the search. Run: lua tools/statistics_test.lua addon/Journal (Lua 5.1 or later; the core doc's Testing section has the runner); expected: statistics test OK.
local dir = arg and arg[1] or "addon/Journal"

local function stub()
	return setmetatable({}, { __index = function (t, k)
		if k == "GetText" then return function (self) return rawget(self, "__text") or "" end end
		if k == "SetText" then return function (self, x) rawset(self, "__text", x) end end
		if k == "IsVisible" then return function () return true end end
		if k == "CreateFontString" or k == "CreateTexture" then return function () return stub() end end
		return function () end
	end })
end
function CreateFrame() return stub() end
JournalCharDB = {}
local own = { [60] = "7", [1125] = "Heavy Runecloth", [107] = "125952", [328] = "1234 coins" }
function GetStatistic(id) return own[id] or "--" end

local names = { [60] = "Total deaths", [107] = "Creatures killed", [318] = "Total deaths from opposite faction", [328] = "Total gold acquired", [1125] = "Bandage used most", [1501] = "Total deaths from other players", [1488] = "World Killing Blows" }
local tab, items, pick, railTop, failing
local answers = {
	STAT = { { "60", "N", 1200, 999999, 1001199, 7 }, { "107", "N", 0, 3400000000, 3400000000, 125952 }, { "328", "G", 651270, 1259522719, 1260173989, 1259522719 }, { "1125", "M", 0, 501, 501, 501 } },
	STATJ = { { "O182173", 1, 0, 12, 12, "The Overlook%2C East" }, { "K0", 5, 0, 5, 5 }, { "R2", 12, 0, 12, 12 }, { "C1", 3, 2, 4, 5 } },
}
Journal = {
	VIEW_NAMES = { E = "Account", H = "Horde", A = "Alliance", C = "Character" },
	On = function () end, SetTooltip = function () end,
	Unescape = function (s) return (s:gsub("%%(%x%x)", function (h) return string.char(tonumber(h, 16)) end)) end,
	Number = function (n) return (tostring(math.floor(tonumber(n))):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end,
	Money = function (c)
		local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
		local out = {}
		if g > 0 then table.insert(out, g .. "|Tgold|t") end
		if s > 0 then table.insert(out, s .. "|Tsilver|t") end
		if k > 0 or #out == 0 then table.insert(out, k .. "|Tcopper|t") end
		return table.concat(out, " ")
	end,
	Request = function (cmd, _, done) done(not failing and { rows = answers[cmd] } or nil) end,
	TofuTab = function (_, spec) tab = spec end,
	Pvp = {
		LoadFigures = function (done) done(not failing and { J1 = { C = 1, H = 2, A = 3 }, J5 = { C = 10, H = 20000, A = 5 }, all = { C = 4, H = 9, A = 6 }, players = { C = 3, H = 5, A = 2 }, J8 = { C = 1, H = 4, A = 4 }, J9 = { C = 0, H = 2, A = 1 } } or nil) end,
		Figure = function (f, key, view)
			local v = f[key]
			if not v then return 0 end
			return view == "E" and v.H + v.A or v[view]
		end,
	},
}
Journal.Accomplish = {
	TOP = 30, HEADER = {}, NOTE = {}, entries = {},
	CreatePage = function () return { body = stub(), Ready = function () return true end, Show = function () end, Say = function () end } end,
	CreateSearch = function () Journal.search = stub() return Journal.search end,
	CreateRail = function (_, fn) pick = fn return { Set = function (_, top) railTop = top end } end,
	CreateStage = function () return stub() end,
	CreateList = function () return { Set = function (_, list) items = list end } end,
	Info = function (id) return { name = names[id] or ("Statistic " .. id) } end,
	Criteria = function () return { { id = 501, description = "Heavy Runecloth" } } end,
	Tree = function ()
		local function c(id, name, ids, children)
			local out = { id = id, name = name, list = {}, children = children or {} }
			for _, s in ipairs(ids) do table.insert(out.list, { id = s }) end
			return out
		end
		local blows = c(137, "Killing Blows", { 1488 })
		local top = { c(130, "Character", { 328, 1125 }), c(128, "Kills", { 107 }, { blows }), c(122, "Deaths", { 60 }), c(21, "Player vs. Player", { 1501, 318 }) }
		local byId = { [137] = blows }
		for _, x in ipairs(top) do byId[x.id] = x end
		return top, byId
	end,
}
assert(loadfile(dir .. "/TofuStatistics.lua"))()

local function row(name)
	for _, i in ipairs(items) do if i.name == name then return i end end
end
local function check(name, want, full)
	local i = assert(row(name), "no row " .. name)
	assert(table.concat(i.values, " / ") == want, name .. ": " .. table.concat(i.values, " / "))
	if full then assert(table.concat(i.full, " / ") == full, name .. " in full: " .. table.concat(i.full, " / ")) end
	return i
end

local panel = stub()
tab.build(panel)
rawget(panel, "Load")()
-- Character, Horde, Alliance, Account.
check("Total gold acquired", "125.9K|Tgold|t / 125.9K|Tgold|t / 65|Tgold|t 12|Tsilver|t 70|Tcopper|t / 126.0K|Tgold|t", "125952|Tgold|t 27|Tsilver|t 19|Tcopper|t / 125952|Tgold|t 27|Tsilver|t 19|Tcopper|t / 65|Tgold|t 12|Tsilver|t 70|Tcopper|t / 126017|Tgold|t 39|Tsilver|t 89|Tcopper|t")
check("Bandage used most", "Heavy Runecloth / Heavy Runecloth / -- / Heavy Runecloth")
pick(122)
check("Total deaths", "7 / 999.9K / 1,200 / 1.0M", "7 / 999,999 / 1,200 / 1,001,199")
pick(128)
check("Creatures killed", "125.9K / 3.4B / -- / 3.4B", "125,952 / 3,400,000,000 / -- / 3,400,000,000")
assert(row("World Killing Blows").tip and not row("World Killing Blows").own, "the stock count's note")
assert(check("World Killing Blows on Players", "10 / 20.0K / 5 / 20.0K", "10 / 20,000 / 5 / 20,005").own, "the Journal's mark")
pick(21)
assert(check("Total deaths from opposite faction", "1 / 2 / 3 / 5").own, "318 is the Journal's")
check("Total honor earned", "-- / -- / -- / --")
assert(check("Total enemy faction kills", "4 / 9 / 6 / 15").own, "the enemy faction kills are the Journal's")
check("Enemy players killed", "3 / 5 / 2 / 7")
check("Enemy NPCs killed", "1 / 4 / 4 / 8")
check("Deaths to enemy NPCs", "-- / 2 / 1 / 3")
check("Workshops captured", "-- / -- / -- / --")
pick("objectives")
check("The Overlook, East", "1 / 12 / -- / 12")
pick("bounties")
check("Total bounty targets killed", "5 / 5 / -- / 5")
pick("collections")
check("Different mounts collected", "3 / 4 / 2 / 5")
pick("collections")
assert(#railTop == 7 and railTop[5].name == "PvP Objectives" and railTop[7].name == "Collections", "the Journal's categories come last")
rawset(Journal.search, "__text", "killing blows")
rawget(panel, "Load")()
assert(row("World Killing Blows") and row("World Killing Blows on Players") and not row("Total deaths"), "the search")

-- The biggest units, and a server that doesn't answer.
answers.STAT = { { "60", "N", 5e12, 7.25e15, 9e18, 7 } }
rawset(Journal.search, "__text", "")
pick(122)
rawget(panel, "Load")()
check("Total deaths", "7 / 7.2Qa / 5.0T / 9.0Qi")
panel = stub()
failing = true
tab.build(panel)
rawget(panel, "Load")()
pick(21)
check("Total deaths from opposite faction", "? / ? / ? / ?")
print("statistics test OK")
