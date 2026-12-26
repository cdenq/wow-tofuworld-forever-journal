-- The Professions sub-tabs (TofuProfessions.lua) on the smoke test's stand-in for the game: the counts of the four sub-tabs, whose recipes each view lists, the filters, the lists by source and place, who knows a recipe, Poisons, the recipes nobody can learn with their notice, and the crafting queue. Runs addon_smoke_test.lua with its own server answers (field order as src/JournalTofuProfessions.cpp sends it) and its own step in place of the others. Run: lua tools/professions_test.lua addon/Journal (Lua 5.3 or later); expected: professions test OK.
local dir = arg and arg[1] or "addon/Journal"
arg = { dir }
local function read(path) local f = assert(io.open(path)) local s = f:read("*a") f:close() return s end
local source = read("tools/addon_smoke_test.lua")
-- Its own answers of these two commands go, whatever they are.
local a = assert(source:find('\n\telseif cmd == "PROF" then', 1, true), "addon_smoke_test.lua no longer answers PROF")
local b = assert(source:find('\n\telse\n\t\tprint("  !! unknown command', a, true), "addon_smoke_test.lua no longer has its last branch")
source = source:sub(1, a) .. [==[
	elseif cmd == "PROF" then
		list("PROF", req, "12:13", { "S,171,1,120,150,Alchemy", "V,171,C,1,3,0,0,0,0", "V,171,E,2,3,1,1,0,1", "V,171,A,1,3,0,0,0,1", "V,171,H,1,3,1,1,0,0", "S,185,2,0,0,Cooking", "V,185,E,0,1,0,0,0,0", "V,185,A,0,1,0,0,0,0", "V,185,H,0,1,0,0,0,0",
			"S,40,3,0,0,Poisons", "V,40,E,1,2,0,0,0,0", "U,2" })
	elseif cmd == "PROFL" then
		list("PROFL", req, args[3], ({
			["171"] = { "C,1,Tester,8,A,120,150", "C,2,Zhaal,7,H,300,300", "P,Trainers", "P,Westfall", "R,2330,118,1,1,55,95,5,0,0,2447*1,-,1/2,-", "R,2337,858,1,55,85,125,0,0,34,118*1,-,2,1/2", "R,28590,22861,1,335,350,370,2,8,2,22786*3,-,-,2", "R,60866,41508,1,450,480,490,18,0,1,-,H,2,-", "R,60867,44413,1,450,480,490,0,0,1,-,A,-,-" },
			["185"] = { "R,2538,2679,1,1,45,85,0,0,32,2672*1,-,-,1" },
			["40"] = { "C,3,Selwyn,4,A,20,0", "O,6947,20,0,1,1,Instant Poison", "O,2892,30,0,1,-,Deadly Poison" },
			["0"] = { "M,2336,171,2460,1,2,-", "M,53857,755,40001,2,1,-" },
		})[args[3]] or {})]==] .. source:sub(b)
-- The login and the opening of the window stay; the page's own steps replace the rest.
local first = assert(source:find('\nstep("raids tab', 1, true), "addon_smoke_test.lua no longer has its raids step")
source = source:sub(1, first) .. [==[
CHECK({ step = step, tick = tick, find = find, textShown = textShown, buttonShown = buttonShown, clickRail = clickRail, errors = function () return errors end })
]==]

date = date or os.date

function CHECK(t)
	local J, tick, find, textShown, buttonShown, clickRail = Journal, t.tick, t.find, t.textShown, t.buttonShown, t.clickRail
	local function label(name)
		local b = find(function (f) return f.__kind == "Button" and f.__text and (f.__text:gsub("|c%x%x%x%x%x%x%x%x", "")):find("^" .. name .. " %(") and f:IsVisible() end)
		return b and b.__text or "none"
	end
	t.step("Professions", function ()
		local names = { [2330] = "Minor Healing", [2337] = "Lesser Healing", [28590] = "Fel Mana" }
		local base = GetSpellInfo
		GetSpellInfo = function (id) if names[id] then return names[id], "", "Interface\\Icons\\X" end return base(id) end
		J.OpenSection("professions", true)
		tick(3)
		if J.NoticeShown() then buttonShown("Okay").__scripts.OnClick() end
		assert(label("Primary"):find("2/4", 1, true) and label("Primary"):find("1/4", 1, true) and label("Secondary"):find("0%", 1, true) and label("Other"):find("50%", 1, true), "labels: " .. label("Primary") .. "; " .. label("Secondary") .. "; " .. label("Other"))
		assert(buttonShown("Catalog"), "no Catalog")
		assert(textShown("^Minor Healing$") and textShown("^Lesser Healing$") and textShown("^Fel Mana$"), "the list")
		J.SetFilterShown("professions", "vendor", false)
		assert(textShown("^Lesser Healing$") and textShown("^Fel Mana$"), "a recipe hid while one of its sources is ticked")
		J.SetFilterShown("professions", "drop", false)
		assert(textShown("^Lesser Healing$") and not textShown("^Fel Mana$"), "Drop")
		J.ResetFilters("professions")
		J.SetFilterShown("professions", "known", false)
		assert(not textShown("^Minor Healing$") and textShown("^Fel Mana$"), "Known")
		J.ResetFilters("professions")
		-- The views, the lists, who knows a recipe, Other's rows, and the notice of the recipes nobody can learn.
		local function press(name)
			local b = assert(find(function (f) return f.__kind == "Button" and type(rawget(f, "name")) == "table" and rawget(f, "caret") and rawget(f, "side") and f.name.__text == name and f:IsVisible() end), "no row " .. name)
			b.__scripts.OnClick(b)
			tick(0.5)
		end
		for id, name in pairs({ [2336] = "Tongues", [53857] = "Mystic Sun", [60866] = "Horde Hog", [60867] = "Alliance Hog" }) do names[id] = name end
		J.OpenSection("mounts", true) J.OpenSection("professions", true)
		tick(0.5)
		if J.NoticeShown() then buttonShown("Okay").__scripts.OnClick() end
		assert(textShown("^Horde Hog$") and textShown("^Alliance Hog$") and textShown("^3 of 5 known$") and textShown("^1 / 1$"), "both factions' recipes on Account")
		J.SetMasterView("A")
		tick(0.5)
		assert(not textShown("^Horde Hog$") and textShown("^Alliance Hog$") and textShown("^1 of 4 known$"), "the Alliance view")
		J.SetMasterView("C")
		tick(0.5)
		assert(not textShown("^Horde Hog$") and textShown("^1 of 3 known$"), "the character view")
		J.SetMasterView("E")
		tick(0.5)
		press("Lesser Healing")
		tick(0.5)
		assert(textShown("^Known by$") and textShown("Zhaal.*Alchemy 300") and textShown("^Reagents$"), "who knows a recipe")
		JournalCharDB.tofuProfessions.listBy = "place"
		J.SetMasterView("E")
		tick(0.5)
		assert(textShown("^Trainers$") and textShown("^Westfall$") and textShown("^Learned with the skill$") and textShown("^No place known$"), "the list by place")
		press("Westfall")
		assert(not textShown("^Fel Mana$") and textShown("^Lesser Healing$"), "a heading didn't fold")
		JournalCharDB.tofuProfessions.listBy = "source"
		J.SetMasterView("E")
		tick(0.5)
		assert(textShown("^Trainer$") and textShown("^Drop$"), "the list by source")
		JournalCharDB.tofuProfessions.listBy = nil
		J.OpenSection("profother", true)
		tick(0.5)
		if J.NoticeShown() then buttonShown("Okay").__scripts.OnClick() end
		assert(textShown("^Instant Poison$") and textShown("^1 of 2 usable$"), "Poisons")
		clickRail(0)
		tick(0.5)
		assert(textShown("^Tongues$") and textShown("^Mystic Sun$") and textShown("^2 recipes, not counted$") and textShown("^Work in Progress$"), "Unobtainable and its notice")
		buttonShown("Okay").__scripts.OnClick()
		assert(not textShown("^Work in Progress$"), "its notice stayed")
		press("Tongues")
		assert(textShown("it does nothing") and textShown("No trainer, item, or quest"), "why it can't be learned")
		J.OpenSection("profcatalog", true)
		tick(0.5)
		assert(textShown("trophy room"), "Catalog")
		-- The queue: a known recipe goes in, and the button counts it.
		J.OpenSection("professions", true)
		tick(3)
		if J.NoticeShown() then buttonShown("Okay").__scripts.OnClick() end
		press("Minor Healing")
		local add = assert(buttonShown("Add to queue"), "no Add to queue")
		add.__scripts.OnClick(add)
		tick(2)
		local queue = assert(buttonShown("Crafting queue: 1 entry"), "the queue's count")
		queue.__scripts.OnClick(queue)
		tick(2)
		assert(textShown("^Missing materials$") and buttonShown("Craft next"), "the queue's page")
		GetSpellInfo = base
		if t.errors() == 0 then print("professions test OK") end
	end)
end

local run = assert(load(source, "smoke"))
run()
