-- The Compendium (the end of TofuProfessions.lua) on the smoke test's stand-in for the game: the map's rows, slots, and arrows, putting in and taking out, Put in all with its question, the search, the card, and the count on the sub-tab. Runs addon_smoke_test.lua with its own server answers (field order as src/JournalTofuCompendium.cpp sends it) and its own step in place of the others. Run: lua tools/compendium_test.lua addon/Journal (Lua 5.3 or later); expected: compendium test OK.
local dir = arg and arg[1] or "addon/Journal"
arg = { dir }
local function read(path) local f = assert(io.open(path)) local s = f:read("*a") f:close() return s end
local source = read("tools/addon_smoke_test.lua")
local b = assert(source:find('\n\telse\n\t\tprint("  !! unknown command', 1, true), "addon_smoke_test.lua no longer has its last branch")
source = source:sub(1, b) .. [==[
	elseif cmd:sub(1, 3) == "CMP" then
		COMPENDIUM(cmd, req, args, list)]==] .. source:sub(b)
local first = assert(source:find('\nstep("raids tab', 1, true), "addon_smoke_test.lua no longer has its raids step")
source = source:sub(1, first) .. [==[
CHECK({ step = step, tick = tick, find = find, textShown = textShown, buttonShown = buttonShown, clickRail = clickRail, errors = function () return errors end })
]==]

date = date or os.date

local ITEMS = COMPENDIUM_ROWS or {
	"I,2770,1,1,0,1,0,0,0,0,Copper Ore", "I,2771,1,1,0,1,0,0,0,0,Tin Ore", "I,2840,1,1,0,1,0,35,2770,0,Copper Bar", "I,3576,1,1,0,1,0,0,2771,0,Tin Bar", "I,2841,1,1,0,1,0,36,3576,0,Bronze Bar", "I,3857,1,1,0,1,0,0,0,0,Coal", "I,23424,1,2,0,1,8,0,0,0,Fel Iron Ore",
	"I,765,3,1,0,1,0,3,0,39151,Silverleaf", "I,2447,3,1,0,1,0,3,0,39151,Peacebloom", "I,39151,3,1,0,1,0,0,0,39151,Alabaster Pigment", "I,39469,3,1,0,1,0,5,39151,0,Moonglow Ink", "I,3371,3,1,10,1,0,9,0,0,Empty Vial",
	"I,774,6,1,0,2,0,7,0,2770,Malachite", "I,818,6,1,0,2,0,7,0,2770,Tigerseye",
	"W,S,186,2840,1,2770*1", "W,S,186,3576,1,2771*1", "W,S,186,2841,2,2840*1/3576*1", "W,S,773,39469,1,39151*1", "L,M,765,39151", "L,M,2447,39151", "L,P,2770,774/818",
}
local filled = { [2770] = "Zhaal" }
local held = { [2840] = { 1, "B" }, [2841] = { 20, "K" }, [774] = { 3, "B" } }
local asked = {}

function COMPENDIUM(cmd, req, args, list)
	asked[cmd] = (asked[cmd] or 0) + 1
	asked.last = table.concat(args, ":")
	if cmd == "CMPI" then
		list(cmd, req, #ITEMS .. ":77", ITEMS)
	elseif cmd == "CMPL" then
		local rows = {}
		for id, by in pairs(filled) do table.insert(rows, "F," .. id .. ",5," .. by .. ",1700000000") end
		for id, h in pairs(held) do if not filled[id] then table.insert(rows, "H," .. id .. "," .. h[1] .. "," .. h[2]) end end
		list(cmd, req, #rows .. ":0:-:77", rows)
	elseif cmd == "CMPH" then
		list(cmd, req, "1", { "H,3857,Selwyn" })
	elseif cmd == "CMPS" then
		list(cmd, req, "2", { "K,393,12,10,20,Wolf%2C Bear", "D,2,16,20" })
	else
		local id = tonumber(args[3])
		local message = "-"
		if cmd == "CMPP" then filled[id] = "Tester" held[id] = nil
		elseif cmd == "CMPW" then filled[id] = nil
		elseif cmd == "CMPA" then
			local n = 0
			for item, h in pairs(held) do if args[4] == "0" or h[1] > 1 then filled[item] = "Tester" held[item] = nil n = n + 1 end end
			message = tostring(n)
		end
		list(cmd, req, "0:ok:" .. message, {})
	end
end

function CHECK(t)
	local J, tick, find, textShown, buttonShown = Journal, t.tick, t.find, t.textShown, t.buttonShown
	local function slot(name)
		return find(function (f) return f.__kind == "Button" and rawget(f, "compendium") and type(rawget(f, "name")) == "table" and f.name.__text == name and f:IsVisible() end)
	end
	t.step("the Compendium", function ()
		J.OpenSection("profcatalog", true)
		tick(3)
		if J.NoticeShown() then buttonShown("Okay").__scripts.OnClick() end
		if COMPENDIUM_LOOK then COMPENDIUM_LOOK(t) return end
		local tab = assert(find(function (f) return f.__kind == "Button" and f.__text and f.__text:find("^Compendium") and f:IsVisible() end), "no sub-tab Compendium")
		assert(tab.__text:find("1/14", 1, true), "its label: " .. tab.__text)
		assert(asked.CMPI == 1 and JournalDB.tofuCompendium.stamp == "77", "the items weren't asked once and kept")
		for _, name in ipairs({ "Copper Ore", "Copper Bar", "Tin Ore", "Tin Bar", "Bronze Bar", "Coal", "Fel Iron Ore" }) do assert(slot(name), "no slot for " .. name) end
		assert(not slot("Silverleaf") and textShown("^Classic$") and textShown("^The Burning Crusade$") and textShown("^Ore and Bars"), "the page's headings")
		local arrow = assert(find(function (f) return rawget(f, "parts") and rawget(f, "point") and f:IsVisible() and f.text:find("Bronze Bar", 1, true) end), "no arrow to Bronze Bar")
		assert(arrow.text == "Mining: 1 Copper Bar + 1 Tin Bar = 2 Bronze Bar", arrow.text)
		-- A gold slot puts one in at a click; the count follows.
		slot("Copper Bar").__scripts.OnClick(slot("Copper Bar"), "LeftButton")
		tick(1)
		assert(asked.CMPP == 1 and filled[2840] and textShown("2 / 7"), "a click didn't put it in")
		-- A filled slot opens its card, with Take out.
		slot("Copper Bar").__scripts.OnClick(slot("Copper Bar"), "LeftButton")
		tick(1)
		assert(textShown("In its slot") and textShown("^Made from$") and textShown("^Turns into$") and textShown("Used by 35") == nil and textShown("And used by 35 recipes") and textShown("Skinned from 12 kinds of creature, level 10 to 20, such as Wolf, Bear"), "the card")
		buttonShown("Take out").__scripts.OnClick()
		tick(1)
		assert(asked.CMPW == 1 and not filled[2840], "Take out")
		-- A missing one's card says who has it.
		tick(1)
		slot("Coal").__scripts.OnClick(slot("Coal"), "LeftButton")
		tick(1)
		assert(textShown("Selwyn has one"), "who has one")
		-- Put in all: only spares, after a question.
		held[2840] = { 1, "B" }
		local shown
		StaticPopup_Show = function (which, text, _, data) shown = { which = which, text = text, data = data } end
		J.Fire("BAGS")
		tick(3)
		local all = assert(buttonShown("Put in all (1)"), "Put in all doesn't count the spares")
		all.__scripts.OnClick(all)
		tick(1)
		assert(shown and shown.which == "JOURNAL_COMPENDIUM_ALL" and shown.text:find("Bronze Bar", 1, true) and not shown.text:find("Copper Bar", 1, true) and not shown.text:find("Malachite", 1, true), "its question: " .. tostring(shown and shown.text))
		StaticPopupDialogs.JOURNAL_COMPENDIUM_ALL.OnAccept(nil, shown.data)
		tick(1)
		assert(asked.CMPA == 1 and filled[2841], "Put in all didn't run")
		-- Dropping an item anywhere on the page.
		GetCursorInfo = function () return "item", 2840 end
		slot("Coal").__scripts.OnReceiveDrag(slot("Coal"))
		GetCursorInfo = function () return nil end
		tick(1)
		assert(filled[2840], "a dropped item didn't go in its own slot")
		-- The other pages: herbs before their pigment, gems behind their ore.
		t.clickRail(3)
		tick(1)
		assert(slot("Silverleaf") and slot("Peacebloom") and slot("Alabaster Pigment") and slot("Moonglow Ink") and textShown("^Vials$"), "Herbs and Inks")
		t.clickRail(6)
		tick(1)
		assert(slot("Malachite") and slot("Copper Ore"), "Raw Gems with their ore")
		slot("Copper Ore").__scripts.OnClick(slot("Copper Ore"), "LeftButton")
		tick(1)
		assert(slot("Tin Bar"), "the ore didn't open its own page")
		if t.errors() == 0 then print("compendium test OK") end
	end)
end

local run = assert(load(source, "smoke"))
run()
