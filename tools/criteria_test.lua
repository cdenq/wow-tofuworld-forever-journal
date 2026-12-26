-- The CRITERIA of an achievement (TofuAchievements.lua) on the smoke test's stand-in for the game: names, "Any one of these", one row per thing, ways without a source, numbers, the Progression line, and the two factions' versions of the very same achievement as one.
-- Usage (any Lua 5.3+): lua tools/criteria_test.lua
local dir = arg and arg[1] or "addon/Journal"
arg = { dir }
local function read(path) local f = assert(io.open(path)) local s = f:read("*a") f:close() return s end
local source = read("tools/addon_smoke_test.lua")
local function swap(find, with)
	local a, b = source:find(find, 1, true)
	assert(a, "addon_smoke_test.lua no longer has: " .. find)
	source = source:sub(1, a - 1) .. with .. source:sub(b + 1)
end
swap('	elseif cmd == "ACCTW" then', [==[
	elseif CRIT[cmd] then
		local meta, rows = CRIT[cmd](tonumber(args[3]))
		list(cmd, req, meta or tostring(#rows), rows)
	elseif cmd == "ACCTW" then]==])
-- The login and the opening of the window stay; this file's steps replace the rest.
local first = assert(source:find('\nstep("raids tab', 1, true), "addon_smoke_test.lua no longer has its raids step")
source = source:sub(1, first) .. [==[
CHECK({ step = step, tick = tick, find = find, errors = function () return errors end })
]==]

-- 4784 and 4785 are the same for both factions, 547 is Alliance only; guid 1 is the player (Alliance), 2 Zhaal (Horde).
local HOW = {
	[684] = { 1, 0, { "1,0,U,10184,1,0,Onyxia,Onyxia's Lair,-,1,0", "2,42,I,17068,1,0,Deathbringer,Drop,-,2,0", "3,27,Q,7495,0,0,Victory for the Alliance,-,-,3,0" } },
	[1436] = { 1, 0, { "11,34,S,49322,0,0,Swift Zhevra,-,-,11,0", "12,36,I,37719,1,0,Swift Zhevra,No source,-,11,0" } },
	[621] = { 1, 0, { "21,57,I,1,1,0,Good Tabard,Vendor,-,21,0", "22,57,I,2,1,0,Lost Tabard,No source,-,22,2", "23,57,I,3,1,0,Lost but Owned,No source,-,23,2" } },
	[429] = { 0, 0, { "31,36,I,5,1,0,Left Half,Drop,-,31,0", "32,36,I,6,1,0,Left Half,Drop,-,31,0", "33,36,I,7,3,0,Dust,Drop,-,33,0" } },
	[432] = { 0, 18, { "41,27,Q,10888,0,0,Trial of the Naaru: Magtheridon,-,-,41,0", "42,74,-,0,0,0,Champion of the Naaru,-,-,42,0" } },
	[1563] = { 0, 0, { "51,8,A,1781,0,0,Critter Gitter,-,-,51,0", "52,8,A,1782,0,0,Our Daily Bread,-,-,52,1" } },
	[1723] = { 0, 0, { "61,70,-,0,0,0,Kills from a vehicle or cannon in Wintergrasp,-,-,61,1" } },
	[4784] = { 1, 0, { "71,41,I,8,1,0,Emblem A,Vendor,-,71,0", "72,41,I,9,1,0,Emblem B,Vendor,-,72,0" } },
	[4785] = { 1, 0, { "81,41,I,8,1,0,Emblem A,Vendor,-,81,0", "82,41,I,9,1,0,Emblem B,Vendor,-,82,0" } },
}
local MASKS = { [23] = 9, [31] = 9, [82] = 12, [72] = 0 }
local HAVE = { [33] = 2 }
CRIT = {
	ACH = function () return nil, { "429,0,-,0", "432,4,-,0,18", "547,0,A,0", "621,0,-,0", "684,0,-,0", "1436,0,-,0", "1563,64,-,0,0", "1723,0,-,0", "4784,32,A,0", "4785,32,H,0" } end,
	ACHA = function () return nil, OWNED or {} end,
	ACHT = function () return nil, { "4784,4785" } end,
	ACHG = function () return nil, {} end,
	ACHN = function () return nil, {} end,
	ACHI = function () return nil, {} end,
	ACHP = function () return nil, { "1723,N,100,5,37,37,1,0,0,37,1,37,0,37" } end,
	ACHC = function (id) local rows = {} for _, r in ipairs(HOW[id][3]) do local c = tonumber(r:match("^%d+")) local n = HAVE[c] or (MASKS[c] or 0) > 0 and 1 or 0 table.insert(rows, table.concat({ c, MASKS[c] or 0, n, n, n, n }, ",")) end return id .. ":" .. #rows, rows end,
	ACHW = function (id) local h = HOW[id] return id .. ":" .. #h[3] .. ":" .. h[1] .. ":" .. h[2], h[3] end,
}

date = date or os.date
function CHECK(t)
	local J = Journal
	local NAMES = { [429] = "Halves", [432] = "Champion of the Naaru", [547] = "Alliance Only", [621] = "Represent", [684] = "Onyxia's Lair (Level 60)", [1436] = "Friends In High Places", [1563] = "Hail to the Chef", [1723] = "Vehicular Gnomeslaughter", [4784] = "Emblematic", [4785] = "Emblematic" }
	GetAchievementInfo = function (id) if NAMES[id] then return id, NAMES[id], 10, false, nil, nil, nil, "About " .. id .. ".", 0, "Interface\\Icons\\A", "" end end
	GetAchievementCategory = function () return 92 end
	GetCategoryList = function () return { 92 } end
	GetStatisticsCategoryList = function () return {} end
	GetCategoryInfo = function () return "General", -1, 0 end
	GetCategoryNumAchievements = function () return 0 end
	GetAchievementNumCriteria = function (id) return id == 1563 and 2 or 0 end
	GetAchievementCriteriaInfo = function (_, i) return "Critter Gitter", 8, false, 0, 1, "", 0, 0, "", 50 + i end
	local function texts()
		local out = {}
		t.find(function (f)
			if f.__kind == "FontString" and f:IsVisible() and f.__text ~= "" then table.insert(out, (f.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) end
		end)
		return "\n" .. table.concat(out, "\n") .. "\n"
	end
	local function count(what) local n, at, all = 0, 1, texts() while true do local a, b = all:find("\n" .. what .. "\n", at, true) if not a then return n end n, at = n + 1, b end end
	local function shows(what) assert(count(what) > 0, "not on the page: " .. what .. "\n" .. texts()) end
	local function hides(what) assert(not texts():find(what, 1, true), "still on the page: " .. what .. "\n" .. texts()) end
	local function open(id) Journal.OpenAchievement(id) t.tick(2) hides("Criterion") end
	local function fresh(owned) OWNED = owned J.Account.Refresh() J.Fire("CACHE_RESET") J.SetMasterView("E") t.tick(2) end

	fresh()
	t.step("any one of several", function ()
		open(684)
		shows("Any one of these proves it.") shows("Deathbringer") shows("Victory for the Alliance")
		open(1436)
		hides("Any one of these") hides("proves it") -- an item and the spell it teaches are one thing
		shows("Swift Zhevra")
		open(621)
		shows("Any one of these is enough.") shows("Good Tabard") hides("Lost Tabard") shows("Lost but Owned")
	end)
	t.step("all of several", function ()
		open(429)
		shows("1 / 2") shows("Dust") shows("2 / 3")
		hides("Any one of these")
		open(1563)
		shows("Our Daily Bread") shows("Critter Gitter") -- ours wins over the client's text, which has Critter Gitter twice
		open(1723)
		shows("Kills from a vehicle or cannon in Wintergrasp") shows("37 / 100")
		open(432)
		shows("Progression: only a Progression character can earn this, and only before stage 18/18.") shows("Feat of Strength: it gives no achievement points.") shows("Trial of the Naaru: Magtheridon")
	end)
	t.step("marks and notes", function ()
		local A = J.Accomplish
		local function hover(id)
			open(id)
			local card = t.find(function (f) return f.__kind == "Button" and rawget(f, "spec") and f.spec.tip and f.spec.name == NAMES[id] and f:IsVisible() end)
			assert(card, "no card of " .. id)
			local lines = {}
			card.spec.tip({ AddLine = function (_, text, r) table.insert(lines, { text, r }) end, AddDoubleLine = function () end })
			return card, lines
		end
		local card, lines = hover(432)
		assert(card.name:GetText():find("Feat|r  |cffc299ffProgression", 1, true), "the marks: " .. card.name:GetText())
		assert(lines[#lines][1] == A.GoneNote(A.byId[432]) and lines[#lines][2] == A.PROGRESSION_COLOR[1] and lines[#lines - 1][1] == A.FEAT_NOTE, "the notes of a feat that goes away")
		hides(A.SHARED_NOTE)
		card, lines = hover(1563)
		assert(card.name:GetText() == NAMES[1563], "a mark on a plain one")
		assert(lines[#lines][1] == A.SHARED_NOTE and lines[#lines][2] == A.SHARED_COLOR[1] and lines[#lines - 1][1] == " ", "the shared note stands by itself")
		shows(A.SHARED_NOTE)
		card, lines = hover(684)
		for _, l in ipairs(lines) do assert(l[1] ~= A.SHARED_NOTE and l[1] ~= A.FEAT_NOTE, "a note on a plain one") end
		local function counted(id) for _, e in ipairs(A.Counted()) do if e.id == id then return true end end end
		assert(counted(684), "684 counts")
		hides(A.SHARED_NOTE)
	end)
	t.step("the same for both factions", function ()
		local A = J.Accomplish
		assert(A.byId[4784].same == A.byId[4785] and not A.byId[547].same, "which are the same")
		local own = J.OwnFaction()
		local mine, other = own == "A" and 4784 or 4785, own == "A" and 4785 or 4784
		assert(select(2, J.CountIn(A.byId[mine], "E")) == 1 and select(2, J.CountIn(A.byId[other], "E")) == 0, "counted once")
		assert(select(2, J.CountIn(A.byId[4785], "H")) == 1 and select(2, J.CountIn(A.byId[4784], "H")) == 0 and select(2, J.CountIn(A.byId[4784], "A")) == 1, "a faction view has its own")
		open(other)
		shows(tostring(mine)) hides("Horde") -- the player's own of the two, without a faction
		fresh({ "4785,0,0,2,1766016000,0" })
		assert(J.DoneIn(A.byId[4784], "E") == (own == "A") and J.DoneIn(A.byId[4785], "H") and not J.DoneIn(A.byId[4784], "A"), "done when either is")
		assert(A.byId[4784].first and A.byId[4784].first.guid == 2, "the first of both")
		open(4784)
		shows("Emblem B") hides("WHERE")
		hides("no longer keeps")
		fresh({ "684,1,1766016000,0,0,1" })
		open(684)
		shows("Earned. The game no longer keeps which one counted.") hides("WHERE")
	end)
	print(t.errors() == 0 and "criteria test OK" or t.errors() .. " error(s)")
	os.exit(t.errors() == 0 and 0 or 1)
end
assert(load(source, "@tools/addon_smoke_test.lua"))()
