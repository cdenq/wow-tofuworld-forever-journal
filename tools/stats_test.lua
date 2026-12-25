-- The Character Stats page (TofuStats.lua) on the smoke test's stand-in for the game: every stat of the page is one the server sends, the two lists, the figures, the slots, more than 10 enemies, the target's gear and talents, and the character window's buttons. Runs addon_smoke_test.lua with its own server answers and its own step in place of the others. Run: lua tools/stats_test.lua addon/Journal (Lua 5.3 or later); expected: stats test OK.
local dir = arg and arg[1] or "addon/Journal"
arg = { dir }
local function read(path) local f = assert(io.open(path)) local s = f:read("*a") f:close() return s end
local source = read("tools/addon_smoke_test.lua")
local function swap(find, with)
	local a, b = source:find(find, 1, true)
	assert(a, "addon_smoke_test.lua no longer has: " .. find)
	source = source:sub(1, a - 1) .. with .. source:sub(b + 1)
end

SERVER = read("src/JournalTofuStats.cpp")
swap('	elseif cmd == "SVCS" then', [==[
	elseif cmd:find("^CST") and CST[cmd] then
		local meta, rows = CST[cmd](args)
		if rows then list(cmd, req, #rows .. (meta ~= "" and ":" .. meta or ""), rows) else reply("ERR:" .. req .. ":" .. meta) end
	elseif cmd == "SVCS" then]==])
-- The login and the opening of the window stay; the page's own steps replace the rest.
local first = assert(source:find('\nstep("raids tab', 1, true), "addon_smoke_test.lua no longer has its raids step")
source = source:sub(1, first) .. [==[
CHECK({ step = step, tick = tick, find = find, sent = sent, errors = function () return errors end, tips = function () return tipLines end, fire = fire })
]==]

local PLAYER = "Tester:80:6:6"
local OTHER = "Foe:80:1:1"
CST = {
	CSTS = function (args)
		if args[3] == "T" then return OTHER .. ":P", { "str,100", "hp,20000", "mhDmg,10,20", "run,7,100" } end
		return PLAYER .. ":P", { "str,1200", "strPct,0", "hp,30000", "power,130", "powerType,6", "mhDmg,1000,1500", "ohDmg,0,0", "mhit,8,164,5,3", "defense,400,0,0,400", "missMelee,1", "run,9.1,130", "size,100", "reach,1.5", "water,0" }
	end,
	CSTD = function (args)
		if args[3] == "T" and not HAS_TARGET then return "none" end
		return "", { "target,83,10643,0,0", "mh,0,6.5,0,0,24,20,49.5,1250,2.5,500,300,43", "oh,0,6.5,0,0,24,20,49.5,600,2.5,240,140,43", "rw,8,0,0,0,0,20,72,400,2,200,110,43",
			"capMelee,8,8,0", "capSpell,8,17,236.1", "capDodge,20,26,49.2", "capArp,0,100,1400", "spell,9,10,5,95,1.5", "avoid,5,10,5,0",
			"ehp_phys,60000,50", "ehp_holy,30000,0", "ehp_fire,31000,3", "ehp_nature,30000,0", "ehp_frost,40000,25", "ehp_shadow,30000,0", "ehp_arcane,30000,0" }
	end,
	CSTL = function () return "", { "49909,S,D", "49930,W,D", "48785,S,H", "48505,S,U" } end,
	CSTB = function (args)
		local area = args[3] == "49909" and 1 or 0
		return "", { "direct,1000", "over,0", "paperDirect,1500", "paperOver,0", "miss,8", "crit,20", "stopped,0", "area," .. area, "sharesDirect," .. area, "sharesOver,0", "most," .. (area == 1 and 0 or 1), "chain,1", "duration,0", "cast,0", "cooldown,0", "every,2", "perSecond,500", "notes,2" }
	end,
	CSTH = function () return "", { "48263,10,p" } end,
	CSTI = function () return OTHER, { "I,1,1973,3817,3621,0,0,0,0", "I,16,1973,0,0,0,0,-41,77", "P,1,51", "P,2,20", "P,3,0", "T,1,1,2,12282,3,3", "T,2,1,1,12321,2,2", "G,1,58367", "G,0,58098" } end,
}

date = date or os.date
function GetItemQualityColor() return 1, 1, 1 end
local function spellName(id) return "Spell " .. tostring(id), "Rank 1", "Interface\\Icons\\S" end
function CHECK(t)
	GetSpellInfo = spellName
	GetInventoryItemTexture = function () return "Interface\\Icons\\W" end
	local J = Journal
	local function texts() -- everything written on the page
		local out = {}
		t.find(function (f)
			if f.__kind == "FontString" and f:IsVisible() and f.__text ~= "" then table.insert(out, (f.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) end
		end)
		return "\n" .. table.concat(out, "\n") .. "\n"
	end
	local function shows(what) local all = texts() assert(all:find("\n" .. what .. "\n", 1, true), "not on the page: " .. what .. "\n" .. all) end
	local function hides(what) assert(not texts():find("\n" .. what .. "\n", 1, true), "still on the page: " .. what) end
	local function button(label) return assert(t.find(function (f) return f.__kind == "Button" and f:IsVisible() and f:GetText() == label end), "no button " .. label) end
	local function click(label) local b = button(label) b.__scripts.OnClick(b) t.tick(1) end

	t.step("every stat of the page comes from the server", function ()
		local n, seen = 0, {}
		for _, g in ipairs(J.StatsList) do
			for _, r in ipairs(g.rows) do
				n = n + 1
				assert(not seen[r.key], "twice in the list: " .. r.key)
				seen[r.key] = true
				local head, tail = r.key:match("^(%a+)_(%a+)$")
				local hand, part = r.key:match("^([mor][hw])(%u%a+)$")
				local ok = SERVER:find('"' .. r.key .. '"', 1, true) or (head and SERVER:find('"' .. head .. '_"', 1, true) and SERVER:find('"' .. tail .. '"', 1, true)) or (hand and SERVER:find('"' .. hand .. '"', 1, true) and SERVER:find('"' .. part .. '"', 1, true)) or (hand and SERVER:find('"' .. part .. ',"', 1, true)) or (r.key:match("^%l%l%lPct$") and SERVER:find('"Pct"', 1, true))
				assert(ok, "the server never sends " .. r.key)
			end
		end
		assert(n > 130, "only " .. n .. " stats")
	end)
	t.step("the page", function ()
		assert(J.OpenTab("stats"))
		t.tick(1)
		shows("White DPS") shows("440") shows("740 on paper") -- both hands
		shows("95%") shows("60,000") shows("30,000")
	end)
	t.step("caps, lists, and hovers", function ()
		shows("237 more hit rating") shows("Your abilities never miss") shows("50 more expertise rating") hides("Armor Penetration")
		shows("Strength") shows("Runic Power") shows("164 = 5%") shows("130%, 9.1 yd/sec") hides("Off Hand Damage")
		click("Every Stat")
		shows("Off Hand Damage") shows("Water Breathing *")
		local row = t.find(function (f) return f.r and f.r.key == "mhit" and f:IsVisible() end)
		row.__scripts.OnEnter(row) t.tick(1)
		local tip = table.concat(t.tips(), "\n")
		assert(tip:find("From 164 rating | 5%%") and tip:find("Spell 48263 | %+10%%"), tip)
		click("Only What I Have")
	end)
end

local function run(text) local f = assert(load(text, "smoke")) f() end
PaperDollFrame, MagicResFrame5, PlayerTitleFrame, PlayerTitleFrameButton = nil
local before = source:find("for line in io.lines(dir", 1, true)
source = source:sub(1, before - 1) .. 'for _, n in ipairs({ "PaperDollFrame", "MagicResFrame5", "PlayerTitleFrame", "PlayerTitleFrameButton" }) do CreateFrame("Frame", n) end\n' .. source:sub(before)
local OLD = CHECK
function CHECK(t)
	OLD(t)
	local J, s = Journal, JournalCharDB.stats
	local function visible(kind, test) return t.find(function (f) return f.__kind == kind and f:IsVisible() and test(f) end) end
	local function written(what) return visible("FontString", function (f) return f.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == what end) end
	t.step("an area ability in the spell slot, and more than 10 enemies", function ()
		s.spell = { id = 49909, mode = "D" }
		J.OpenSection("dungeons", true) t.tick(1) J.OpenTab("stats") t.tick(1)
		assert(written("Spell DPS") and written("500"), "no Spell DPS")
		local slider = assert(visible("Slider", function (f) return f.__name == "JournalStatsEnemiesspell" end), "no slider")
		slider.__scripts.OnValueChanged(slider, 20) t.tick(1)
		assert(written("5,000"), "20 enemies do not share the damage of 10") -- 500 a second on one: 10 full shares
	end)
	t.step("the picker: an ability that can't be worked out is gray", function ()
		local slot = visible("Button", function (f) return f.__scripts.OnReceiveDrag and f.__parent.name == "spell" end)
		slot.__scripts.OnClick(slot, "LeftButton") t.tick(0.5)
		local note = assert(written("Can't be worked out"), "not marked")
		note.__parent.__scripts.OnClick(note.__parent)
		assert(s.spell.id == 49909, "it went into the slot")
		local heal = assert(written("Healing")).__parent
		heal.__scripts.OnClick(heal) t.tick(1)
		assert(s.spell.id == 48785 and s.spell.mode == "H" and written("Healing per Second"), "the healing spell didn't go in")
	end)
	t.step("the damage of many enemies", function ()
		local work = { direct = 1000, over = 200, sharesDirect = 1, sharesOver = 0, area = 1, most = 0, chain = 1, perSecond = 600 }
		local n, each, all, dps = J.StatsToEnemies(work, 20)
		assert(n == 20 and each == 700 and all == 14000 and dps == 7000, n .. " " .. each .. " " .. all .. " " .. dps)
		work.most = 2
		n, each, all = J.StatsToEnemies(work, 20)
		assert(n == 2 and each == 1200 and all == 2400)
		n, each, all = J.StatsToEnemies({ direct = 100, over = 0, sharesDirect = 0, sharesOver = 0, area = 0, most = 3, chain = 0.5, perSecond = 10 }, 3)
		assert(n == 3 and each == 100 and all == 175)
	end)
	t.step("no target, then an enemy player", function ()
		s.target = "T"
		J.OpenSection("dungeons", true) t.tick(1) J.OpenTab("stats") t.tick(1)
		assert(written("Target a player or a creature you can see, or pick another target above."), "no word on the missing target")
		HAS_TARGET = true
		t.fire("PLAYER_TARGET_CHANGED") t.tick(1.5)
		assert(written("White DPS"), "the target didn't load")
		local b = visible("Button", function (f) return f:GetText() == "My Target" and f.key == "T" and f.__parent ~= nil end)
		b.__scripts.OnClick(b) t.tick(1.5)
		assert(written("Talents: 51 / 20 / 0") and written("Spell 12282") and written("Glyphs"), "no gear or talents of the target")
		assert(written("20,000"), "no stats of the target")
	end)
	t.step("the character window's buttons", function ()
		assert(JournalStatsButton and JournalTitlesButton)
		JournalTitlesButton.__scripts.OnClick(JournalTitlesButton) t.tick(1)
		assert(J.view.section == "titles", "Titles opened " .. tostring(J.view.section))
		JournalStatsButton.__scripts.OnClick(JournalStatsButton) t.tick(1)
		assert(J.view.section == "stats")
	end)
	print(t.errors() == 0 and "stats test OK" or t.errors() .. " error(s)")
end
run(source)
