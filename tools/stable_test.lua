-- The Stable sub-tab (TofuCollectStable.lua) on the smoke test's stand-in for the game, as a hunter: the five stock pets and the stored ones, every move's message and what the page does with its answer, talents by family, why a move is refused, the looks in each view, the filter, and Back. Its own fake server keeps the pets, so a move changes the next list. Run: lua tools/stable_test.lua addon/Journal (Lua 5.3 or later); expected: stable test OK.
local dir = arg and arg[1] or "addon/Journal"
arg = { dir }
local function read(path) local f = assert(io.open(path)) local s = f:read("*a") f:close() return s end
local source = read("tools/addon_smoke_test.lua")
-- Its own answers in place of the smoke test's.
local a = assert(source:find('\n\telseif cmd == "STB" then', 1, true), "addon_smoke_test.lua no longer answers STB")
local b = assert(source:find('\n\telseif cmd == "BTY" then', a, true), "addon_smoke_test.lua no longer answers BTY after STB")
source = source:sub(1, a) .. [==[
	elseif cmd:sub(1, 3) == "STB" then
		STABLE(cmd, req, args, list, reply)]==] .. source:sub(b)
source = source:gsub('function UnitClass%(%) return "Warrior", "WARRIOR" end', 'function UnitClass() return "Hunter", "HUNTER" end', 1)
local first = assert(source:find('\nstep("raids tab', 1, true), "addon_smoke_test.lua no longer has its raids step")
source = source:sub(1, first) .. [==[
CHECK({ step = step, tick = tick, find = find, textShown = textShown, buttonShown = buttonShown, menu = function () return lastMenu end, errors = function () return errors end })
]==]

date = date or os.date

-- number = { home, slot, creature, look, family, level, exotic, stored, name, talents }
local pets = {
	[1] = { "A", 0, 308, 1000001, 1, 80, 0, 0, "Biscuit", "61682/61683/61684" },
	[2] = { "S", 1, 308, 2000001, 2, 80, 0, 0, "Mochi", "" },
	[3] = { "S", 2, 308, 7000001, 7, 70, 0, 0, "Beaky", "23145" },
	[11] = { "J", 0, 308, 2000002, 2, 80, 0, 1766700000, "Noodle", "61682" },
	[12] = { "J", 0, 308, 39000001, 39, 80, 1, 1766700000, "Rexy", "" },
}
local server = { slots = 2, exotic = 0, why = "-", sent = {}, fail = nil }

function STABLE(cmd, req, args, list, reply)
	if cmd == "STB" then
		local rows = {}
		for n, p in pairs(pets) do
			table.insert(rows, table.concat({ "P", n, p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9] }, ","))
			if p[10] ~= "" then table.insert(rows, "T," .. n .. "," .. p[10]) end
		end
		table.sort(rows)
		list("STB", req, #rows .. ":1:1:" .. server.slots .. ":" .. server.exotic .. ":" .. server.why, rows)
	elseif cmd == "STBL" then
		list("STBL", req, nil, { "L,2000001,2,0,0,1,308,Tiger%3A black", "L,2000002,2,0,0,1,308,Tiger%3A white", "L,1000001,1,0,0,1,308,Wolf%3A timber", "L,39000001,39,13,1,1,308,Devilsaur%3A white",
			"O,2000001,1,A,Tester,Mochi", "O,2000002,1,A,Tester,Noodle", "O,1000001,2,H,Zhaal,Rex" })
	elseif cmd == "STBW" then
		list("STBW", req, args[3], { "C,0,308,20,21,2,0,Frostsaber,Winterspring,0", "C,1,308,80,80,1,13,Cave Cat,Zul'Gurub,1" })
	elseif cmd == "STBM" then
		reply("STBMR:" .. req .. ":0:ok:Winterspring (50%2C 20)")
		reply("STBME:" .. req)
	else
		table.insert(server.sent, cmd .. ":" .. table.concat(args, ":", 3))
		local x, y = tonumber(args[3]), tonumber(args[4])
		if server.fail then
			reply(cmd .. "R:" .. req .. ":0:err:" .. server.fail)
		else
			if cmd == "STBS" then pets[x][1], pets[x][2] = "J", 0
			elseif cmd == "STBT" then pets[x][1], pets[x][2] = y == 0 and "A" or "S", y == 0 and 0 or 2
			else pets[x][1], pets[x][2], pets[y][1], pets[y][2] = pets[y][1], pets[y][2], "J", 0 end
			reply(cmd .. "R:" .. req .. ":0:ok:-")
		end
		reply(cmd .. "E:" .. req)
	end
end

function CHECK(t)
	local J, tick, find, textShown, buttonShown = Journal, t.tick, t.find, t.textShown, t.buttonShown
	local function row(name)
		return find(function (f) return f.__kind == "Button" and rawget(f, "label") and rawget(f, "side") and f.label.__text == name and f:IsVisible() end)
	end
	local function press(b) assert(b, "nothing to press").__scripts.OnClick(b) tick(1.5) end
	local function last() return server.sent[#server.sent] end
	local function talentShown(rank) return find(function (f) return f.__kind == "FontString" and f.__text == rank and f:IsVisible() end) end

	t.step("Stable", function ()
		ClosePetStables = function () error("closed a stock window that is not open") end
		J.OpenSection("stable", true)
		tick(3)
		if J.NoticeShown() then buttonShown("Okay").__scripts.OnClick() end
		assert(textShown("^With Me$") and textShown("^Stable Slots %(2/2%)$") and textShown("^Journal Stable$"), "the three groups")
		assert(row("Biscuit") and row("Mochi") and row("Noodle") and row("Rexy"), "the pets")
		-- The pet with the hunter: its talents, and the one move it has.
		assert(textShown("^Ferocity Talents: 3 points spent$") and talentShown("2/2") and talentShown("1/1"), "Biscuit's talents")
		assert(buttonShown("Put in Journal Stable") and not buttonShown("Take Out") and not buttonShown("Swap With Mine"), "Biscuit's moves")
		-- A bird has Dive where a wolf has Dash.
		press(row("Beaky"))
		assert(textShown("^Ferocity Talents: 1 point spent$"), "Beaky's talents")
		for _, x in ipairs(J.PetTalentsOf({ family = 7, spells = { [23145] = true } })) do assert(x.talent.id ~= 2109, "a bird has a wolf's talent") end
		for id, f in pairs(J.PET_FAMILIES) do
			local places = {}
			for _, x in ipairs(J.PetTalentsOf({ family = id, spells = {} })) do
				local place = x.talent.row .. "," .. x.talent.col
				assert(not places[place], f.name .. " has two talents at " .. place)
				places[place] = true
			end
		end
		-- A stored pet, with a pet out and the slots full.
		press(row("Noodle"))
		local swapMine = assert(buttonShown("Swap With Mine"), "no swap")
		assert(swapMine:IsEnabled() and not buttonShown("To a Stable Slot"):IsEnabled(), "a full stable takes another pet")
		press(swapMine)
		assert(last() == "STBX:11:1" and pets[11][1] == "A" and pets[1][1] == "J", "the swap: " .. tostring(last()))
		assert(buttonShown("Put in Journal Stable"), "Noodle isn't shown where it is now")
		-- Swapping with a pet in a slot, from the menu.
		press(row("Biscuit"))
		press(buttonShown("Swap With..."))
		local menu = t.menu()
		assert(#menu == 4 and menu[3].text:find("Mochi") and menu[4].text:find("Beaky"), "the swap menu")
		menu[3].func()
		tick(1.5)
		assert(last() == "STBX:1:2" and pets[1][1] == "S" and pets[1][2] == 1, "the swap with a slot")
		-- Storing one, then taking one out to the free slot and one to go along.
		press(row("Beaky"))
		press(buttonShown("Put in Journal Stable"))
		assert(last() == "STBS:3" and textShown("^Stable Slots %(1/2%)$"), "storing")
		press(buttonShown("To a Stable Slot"))
		assert(last() == "STBT:3:5" and textShown("^Stable Slots %(2/2%)$"), "to a free slot")
		press(row("Noodle"))
		press(buttonShown("Put in Journal Stable"))
		press(buttonShown("Take Out"))
		assert(last() == "STBT:11:0" and pets[11][1] == "A", "taking out")
		-- An exotic pet without Beast Mastery.
		press(row("Rexy"))
		assert(not buttonShown("Swap With Mine"):IsEnabled() and buttonShown("Swap With..."):IsEnabled() and textShown("Beast Mastery"), "an exotic pet")
		-- The server refuses, and its words show; the list is asked for again.
		press(row("Mochi"))
		server.fail = "Your last move isn't done yet."
		press(buttonShown("Swap With Mine"))
		assert(textShown("^Your last move isn't done yet%.$") and pets[2][1] == "J" and row("Mochi"), "a refusal")
		server.fail = nil
		-- Away from a stable master: everything shows, nothing moves.
		server.why = "Visit a stable master to move pets."
		J.OpenSection("mounts", true)
		tick(1)
		J.OpenSection("stable", true)
		tick(1.5)
		if J.NoticeShown() then buttonShown("Okay").__scripts.OnClick() end
		press(row("Mochi"))
		assert(textShown("^Visit a stable master") and not buttonShown("Swap With Mine"):IsEnabled() and not buttonShown("Swap With..."):IsEnabled(), "away from a stable master")

		-- Looks.
		press(find(function (f) return f.__kind == "Button" and f.__text and f.__text:find("^|c%x+Looks|r$") and f:IsVisible() end))
		assert(textShown("^Cat %(2/2%)$") and textShown("^Wolf %(1/1%)$") and textShown("^Devilsaur %(0/1%)$"), "the looks of the account")
		press(row("Tiger: white"))
		assert(textShown("^Noodle, Tester's$") and textShown("Frostsaber.*20%-21 rare elite.*Winterspring"), "who has a look and where it lives")
		local maps = 0
		find(function (f) if f.__kind == "Button" and f.__text == "Map" and f:IsVisible() then maps = maps + 1 end end)
		assert(maps == 1, "a map button for a place inside an instance: " .. maps)
		J.SetMasterView("H")
		tick(1)
		assert(textShown("^Cat %(0/2%)$") and textShown("^Wolf %(1/1%)$"), "the Horde view")
		J.SetMasterView("C")
		tick(1)
		assert(textShown("^Cat %(2/2%)$") and textShown("^Wolf %(0/1%)$"), "the character view")
		J.SetMasterView("E")
		tick(1)
		J.SetFilterShown("stable", "collected", false)
		assert(not row("Tiger: white") and row("Devilsaur: white"), "the filter")
		J.ResetFilters("stable")
		-- Back: to the look, then to My Stable.
		press(row("Tiger: black"))
		J.OpenSection("mounts", true)
		tick(1)
		Journal.Back()
		tick(1.5)
		assert(textShown("^Mochi, Tester's$"), "Back to the look")
		Journal.Back()
		tick(1.5)
		assert(J.view.section == "stable" and textShown("^Journal Stable$"), "Back to My Stable")
		if t.errors() == 0 then print("stable test OK") end
	end)
end

local run = assert(load(source, "smoke"))
run()
