-- The Character Stats page (TofuStats.lua), GearScore (TofuGearScore.lua), and Inspect for enemies (TofuInspect.lua) on the smoke test's stand-in for the game: every stat of the page is one the server sends, the cards, the slots, the caps, the Filter, folding, more than 10 enemies, scores that match GearScoreLite's, the menu's line, and the character window's buttons. Runs addon_smoke_test.lua with its own server answers and its own steps in place of the others. Run: lua tools/stats_test.lua addon/Journal (Lua 5.3 or later); expected: stats test OK.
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

CST = {
	CSTS = function ()
		return "", { "str,1200", "strPct,0", "hp,30000", "power,130", "powerType,6", "mhDmg,1000,1500", "ohDmg,0,0", "mhit,8,164,5,3", "shit,8,210,8,0", "expMh,20,123,15,5", "defense,400,0,0,400", "missMelee,1", "run,9.1,130", "size,100", "reach,1.5", "water,0" }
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
	CSTH = function (args) return "", args[3] == "run" and { "0,30,p", "48263,10,f" } or { "48263,10,p" } end,
}

date = date or os.date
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
	t.step("the cards", function ()
		assert(J.OpenTab("stats"))
		t.tick(1)
		shows("Melee Damage") shows("440") shows("740") -- both hands
		shows("Main Hand") shows("300 DPS")
		shows("Spell Output") shows("95%") shows("Effective Health") shows("60,000")
		local flame = t.find(function (f) return f.key == "spell" and f.__kind == "Button" and f:IsVisible() end)
		flame.__scripts.OnClick(flame) t.tick(0.5)
		shows("Holy, your lowest")
		button("Against: Raid Boss, Behind")
	end)
	t.step("caps, the Filter, and folding", function ()
		shows("8% / 17%, 237 more hit rating") shows("Capped: your abilities never miss") shows("20 / 26, 50 more expertise rating")
		shows("Strength") shows("Runic Power") shows("164 = 5%") shows("130%, 9.1 yd/sec") hides("Off Hand Damage")
		J.SetFilterShown("stats", "zero", true) t.tick(0.5)
		shows("Off Hand Damage") shows("Water Breathing *")
		J.SetFilterShown("stats", "hidden", false) t.tick(0.5)
		hides("Water Breathing *")
		J.ResetFilters("stats") t.tick(0.5)
		local melee = t.find(function (f) return f.group == "Melee" and f:IsVisible() end)
		melee.__scripts.OnClick(melee) t.tick(0.5)
		hides("Melee Hit") shows("Strength")
		assert(JournalCharDB.stats.closed.Melee, "the fold isn't kept")
		click("   Expand all") shows("Melee Hit")
		click("   Collapse all") hides("Strength") shows("Attributes")
		click("   Expand all") shows("Strength")
	end)
	t.step("a stat's hover", function ()
		local row = t.find(function (f) return f.r and f.r.key == "mhit" and f:IsVisible() end)
		row.__scripts.OnEnter(row) t.tick(1)
		local tip = table.concat(t.tips(), "\n")
		assert(tip:find("From 164 rating | 5%%") and tip:find("Spell 48263 | %+10%%"), tip)
		row = t.find(function (f) return f.r and f.r.key == "run" and f:IsVisible() end)
		row.__scripts.OnEnter(row) t.tick(1)
		tip = table.concat(t.tips(), "\n")
		assert(tip:find("Tofu Worldview (everyone) | +30%", 1, true) and not tip:find("Spell 0", 1, true), tip)
	end)
end

local function run(text) local f = assert(load(text, "smoke")) f() end
local before = source:find("for line in io.lines(dir", 1, true)
source = source:sub(1, before - 1) .. 'for _, n in ipairs({ "PaperDollFrame", "CharacterModelFrame", "MagicResFrame5", "PlayerTitleFrame", "DropDownList1", "DropDownList1Button1", "DropDownList1Button2", "DropDownList1Button3", "DropDownList1Button4" }) do CreateFrame("Frame", n) end\nGEAR_SETUP()\n' .. source:sub(before)
-- What the game has for the gear and the menu. Four items: an enchanted epic head of level 264, an epic ring of 251, heirloom shoulders of 80 and a legendary two-hander of 277, both without an enchant.
local ITEMS = { { 4, 264, "INVTYPE_HEAD", 3817 }, { 4, 251, "INVTYPE_FINGER", 0 }, { 7, 80, "INVTYPE_SHOULDER", 0 }, { 5, 277, "INVTYPE_2HWEAPON", 0 } }
local WORN = { [1] = 1, [11] = 2, [3] = 3, [16] = 4 }
GEAR_EXPECT = 0 -- GearScoreLite's formula, written out
for _, part in ipairs({ { (264 - 91.45) / 0.65 * 1.8618, 1 }, { (251 - 91.45) / 0.65 * 0.5625 * 1.8618, 1 }, { (187.05 - 81.375) / 0.8125 * 0.75 * 1.8618, 0.985 }, { (277 - 91.45) / 0.65 * 2 * 1.8618 * 1.3, 0.96 } }) do GEAR_EXPECT = GEAR_EXPECT + math.floor(math.floor(part[1]) * part[2]) end
function GEAR_SETUP()
	local info = GetItemInfo
	GetItemInfo = function (link)
		local id = tonumber(tostring(link):match("|Hitem:(%d+)"))
		local it = id and ITEMS[id]
		if not it then return info(link) end
		return "Item " .. id, link, it[1], it[2], 80, "", "", 1, it[3], ""
	end
	GetInventoryItemLink = function (_, slot) local id = WORN[slot] return id and "|cffffffff|Hitem:" .. id .. ":" .. ITEMS[id][4] .. ":0:0:0:0:0:0:80|h[x]|h|r" or nil end
	UnitIsPlayer = function () return true end
	UnitIsUnit = function (a, b) return a == b end
	INSPECT, UIDROPDOWNMENU_BUTTON_HEIGHT, UIDROPDOWNMENU_BORDER_HEIGHT, UIDROPDOWNMENU_MENU_LEVEL = "Inspect", 16, 15, 1
	UnitPopupMenus = { PLAYER = { "SET_FOCUS", "WHISPER", "INSPECT", "CANCEL" }, OTHER = { "CANCEL" } }
	UnitPopup_ShowMenu = function () end
	UIDropDownMenu_Initialize = function () end
	UIDropDownMenu_StopCounting, UIDropDownMenu_StartCounting = function () end, function () end
	InspectUnit = function (unit) INSPECTED = unit end
	for i = 1, 4 do
		local b = _G["DropDownList1Button" .. i]
		function b:SetPoint(...) self.__at = { ... } end
		function b:GetPoint() return table.unpack(self.__at) end
	end
	local create = CreateFrame
	CreateFrame = function (kind, name, parent, ...)
		local f = create(kind, name, parent, ...)
		if parent == DropDownList1 then function f:SetPoint(p, _, _, _, y) if p == "TOPLEFT" then self.__top = y end end end
		return f
	end
end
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
	t.step("no target, then one", function ()
		s.target = "T"
		J.OpenSection("dungeons", true) t.tick(1) J.OpenTab("stats") t.tick(1)
		assert(written("Target a player or a creature you can see, or pick another target at the top right."), "no word on the missing target")
		HAS_TARGET = true
		t.fire("PLAYER_TARGET_CHANGED") t.tick(1.5)
		assert(written("Melee Damage"), "the target didn't load")
	end)
	t.step("GearScore: the addon's scores", function ()
		local score, level, known = J.GearScore("player")
		assert(score == GEAR_EXPECT and known, "GearScore " .. score .. ", not " .. GEAR_EXPECT)
		assert(math.abs(level - (264 + 251 + 80 + 277) / 4) < 0.01, "item level " .. level)
		local plain = J.GearScoreText("player"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		assert(plain == "GearScore " .. J.Number(score) .. "   Item Level 218.0", plain)
	end)
	t.step("the menu has Inspect for an enemy, in its place", function ()
		local function top(b) return b.__at[5] end
		for i, value in ipairs({ "Foe", "SET_FOCUS", "WHISPER", "CANCEL" }) do
			local b = _G["DropDownList1Button" .. i]
			b.value = value
			b:SetPoint("TOPLEFT", DropDownList1, "TOPLEFT", 15, -(i - 1) * 16 - 15)
		end
		DropDownList1.numButtons = 4
		local function open(enemy, which)
			UnitCanAttack = function () return enemy end
			UnitPopup_ShowMenu({}, which or "PLAYER", "target")
			UIDropDownMenu_Initialize({})
		end
		local function line() return t.find(function (f) return f.unit == "target" and f.__parent == DropDownList1 and f:IsVisible() end) end
		open(false)
		assert(not line(), "a second Inspect for a friend")
		open(true)
		local l = assert(line(), "no Inspect for an enemy")
		assert(l.__top == -63 and top(DropDownList1Button4) == -79 and top(DropDownList1Button3) == -47, "Inspect isn't after Whisper")
		l.__scripts.OnClick(l)
		assert(INSPECTED == "target")
		open(true, "OTHER")
		assert(not line(), "Inspect stays on another menu")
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
