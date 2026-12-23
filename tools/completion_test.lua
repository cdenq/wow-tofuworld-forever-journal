-- Completion scopes and views of the addon (Widgets.lua, TofuAccount.lua), against the rules of src/JournalAccount.h. Run: lua tools/completion_test.lua addon/Journal
local dir = arg[1] or "addon/Journal"
bit = bit or { band = function (a, b)
	local out, p = 0, 1
	while a > 0 and b > 0 do
		if a % 2 == 1 and b % 2 == 1 then out = out + p end
		a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
	end
	return out
end }
unpack = unpack or table.unpack
local function frame() return setmetatable({}, { __index = function () return function () end end }) end
function CreateFrame() return frame() end
UIParent = frame()
GameTooltip = frame()
local faction, class = "Alliance", "WARRIOR"
function UnitFactionGroup() return faction end
function UnitClass() return class, class end
function UnitRace() return "Human", "Human" end
JournalCharDB = {}
JournalDB = {}

local fired, answers = {}, {}
Journal = {
	state = 3, HELLO_PROGRESSION = 4,
	Has = function () return true end,
	Fire = function (...) table.insert(fired, { ... }) end,
	On = function () end, After = function () end,
	Unescape = function (s) return s end,
	Request = function (cmd, _, done) done(answers[cmd] and { rows = answers[cmd] } or nil) end,
	Dragon = function () return nil end,
}
local J = Journal
assert(loadfile(dir .. "/Widgets.lua"))()
assert(loadfile(dir .. "/TofuAccount.lua"))()

local function check(what, got, want)
	if got ~= want then error(what .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2) end
end

-- The viewer 1 is an Alliance warrior, 2 another Alliance character, and 3 and 4 are Horde.
answers.ACCT = { { "C", 1, "Ann", 1, 1, 0, 80, 0, 3, 1 }, { "C", 2, "Bob", 3, 8, 0, 70, 0, 3, 0 }, { "C", 3, "Cat", 2, 1, 0, 60, 1, 0, 0 }, { "C", 4, "Dan", 8, 7, 0, 50, 1, 0, 0 } }
J.Account.Roster()

local function entry(fields, ...)
	local list = {}
	for _, w in ipairs({ ... }) do table.insert(list, { guid = w[1], date = w[2] or 0, name = J.Account.Name(w[1]) }) end
	return J.Account.Fill(fields, list)
end

-- { entry, C, E, A, H } as "done/total"
local rows = {
	{ "account, open", entry({}), "0/1", "0/1", "0/1", "0/1" },
	{ "account, viewer", entry({}, { 1, 10 }), "1/1", "1/1", "1/1", "0/1" },
	{ "account, Horde alt", entry({}, { 3, 10 }), "0/1", "1/1", "0/1", "1/1" },
	{ "faction, open", entry({ scope = "faction" }), "0/1", "0/2", "0/1", "0/1" },
	{ "faction, one side", entry({ scope = "faction" }, { 2, 10 }), "0/1", "1/2", "1/1", "0/1" },
	{ "faction, both sides", entry({ scope = "faction" }, { 1, 10 }, { 4, 20 }), "1/1", "2/2", "1/1", "1/1" },
	{ "faction, Horde only", entry({ scope = "faction", faction = "H" }, { 4, 20 }), "0/0", "1/1", "0/0", "1/1" },
	{ "account, Horde only", entry({ faction = "H" }, { 3, 20 }), "0/0", "1/1", "0/0", "1/1" },
	{ "account, Mage only", entry({ classMask = 128 }, { 2, 20 }), "0/0", "1/1", "1/1", "0/1" },
	{ "account, Orc only", entry({ raceMask = 2 }, { 2, 20 }), "0/0", "1/1", "0/0", "0/1" },
	{ "character, viewer", entry({ scope = "character" }, { 1, 10 }), "1/1", "1/1", "1/1", "0/0" },
	{ "character, alt", entry({ scope = "character" }, { 2, 10 }), "0/1", "0/1", "0/1", "0/0" },
}
local all, sums = {}, { C = { 0, 0 }, E = { 0, 0 }, A = { 0, 0 }, H = { 0, 0 } }
for _, r in ipairs(rows) do
	table.insert(all, r[2])
	for i, view in ipairs({ "C", "E", "A", "H" }) do
		local done, total = J.CountIn(r[2], view)
		check(r[1] .. " in " .. view, done .. "/" .. total, r[2 + i])
		sums[view][1], sums[view][2] = sums[view][1] + done, sums[view][2] + total
	end
end
for view, s in pairs(sums) do
	local c = J.CountDone(all, view)
	check("CountDone " .. view, c.done .. "/" .. c.total, s[1] .. "/" .. s[2])
end
check("half a faction entry is not done", J.DoneIn(rows[5][2], "E"), false)
check("not in the view is not done", J.DoneIn(rows[7][2], "C"), false)

-- first done
check("earliest", entry({}, { 3, 10 }, { 1, 20 }).first.guid, 3)
check("first of a faction", entry({}, { 3, 10 }, { 1, 20 }).by.A.guid, 1)
check("a missing date leaves no first date", entry({}, { 3, 10 }, { 1, 0 }).first.date, 0)

-- Who with a view
answers.ACCTW = { { "W", 3, 10 }, { "W", 1, 20 } }
J.Account.Who("A", 6, function (list) check("Who, everyone", #list, 2) end)
J.Account.Who("A", 6, function (list) check("Who, Alliance", #list == 1 and list[1].name, "Ann") end, "A")
J.Account.Who("A", 6, function (list) check("Who, this character", #list == 1 and list[1].guid, 1) end, "C")

-- filters
check("no view: the whole list", #J.FilterEntries(all, "t"), #all)
check("character view", #J.FilterEntries(all, "t", nil, "C"), 8)
check("Horde view", #J.FilterEntries(all, "t", nil, "H"), 10)
J.SetFilterShown("t", "notDone", false)
check("Horde view, done only", #J.FilterEntries(all, "t", nil, "H"), 4)
J.SetFilterShown("t", "notDone", true)
J.SetFilterShown("t", "doneAccount", false)
check("account view without other characters' entries", #J.FilterEntries(all, "t", nil, "E"), 7)

-- the chosen view
check("default view", J.CompletionView("quests"), "E")
check("a tab's default", J.CompletionView("quests", "C"), "C")
fired = {}
J.SetCompletionView("quests", "A")
check("saved view", J.CompletionView("quests", "C"), "A")
check("event", fired[1][1] .. fired[1][2] .. fired[1][3], "COMPLETION_VIEWquestsA")
check("then the master view event", fired[2][1] .. fired[2][2], "MASTER_VIEWA")

-- the master view: one choice for every tab, each tab showing its nearest view
check("master view", J.MasterView(), "A")
J.RegisterViews("pvptest", { A = true, H = true })
J.RegisterViews("quests", { C = true, E = true })
check("a tab that has it", J.ViewFor("pvptest"), "A")
check("a faction a tab lacks falls back to Account", J.ViewFor("quests"), "E")
J.SetMasterView("E")
check("Account falls back to the own faction", J.ViewFor("pvptest"), "A")
check("CompletionView follows the master view", J.CompletionView("quests", "C"), "E")
J.SetMasterView("C")
check("Character falls back to the own faction", J.ViewFor("pvptest"), "A")
faction = "Horde"
check("a Horde character's own faction", J.ViewFor("pvptest"), "H")
faction = "Alliance"
J.RegisterViews("charonly", { C = true })
J.SetMasterView("H")
check("Horde falls back to Account, then Character", J.ViewFor("charonly"), "C")
check("a tab with no views registered shows the choice", J.ViewFor("unregistered"), "H")
J.SetMasterView("X")
check("an unknown view is refused", J.MasterView(), "H")
JournalCharDB.masterView = nil
check("Account until a choice is made", J.MasterView(), "E")
print("completion test OK")
