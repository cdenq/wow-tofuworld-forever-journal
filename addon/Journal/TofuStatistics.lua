-- Tofu Worldview fork: the Statistics sub-tab of Accomplishments (claude/cj/achievements.md): every stock statistic in the stock categories, and the Journal's own beside them, with a column each for Character, Horde, Alliance, and Account. Shared parts: TofuAccomplish.lua. Server prefix STAT (src/JournalTofuStatistics.cpp); the Journal's PvP counts are PVPG's (P.LoadFigures in TofuPvp.lua).
--
-- A stock statistic's own value is the client's (GetStatistic), as the stock window shows it. The other columns come from the server: counters add up over the characters, records take the best one.
-- A Journal statistic carries the Journal's book and stands after the stock one it belongs with, in a stock category, or in a category of its own (OWN_CATEGORIES). It takes the place of a stock one that this core counts wrong or never (REPLACED).
-- Rows shorten numbers from 10,000 on (125.9K); the hover has them in full.

local J = Journal
local A = J.Accomplish

local KEY = "statistics"
local ART = "Interface\\AchievementFrame\\UI-Achievement-Stat-Buttons"
local COLUMN = 96
local BOOK = "|TInterface\\Icons\\INV_Misc_Book_09:14:14:0:0:64:64:5:59:5:59|t "

-----------------------------------------
-- short numbers

local UNITS = { { 1e18, "Qi" }, { 1e15, "Qa" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }

-- 9,412, then 10.0K, 125.9K, 3.4M, and on. Always rounded down, so 999,999 never reads as a million.
local function short(n)
	n = math.floor(tonumber(n) or 0)
	if n < 10000 then return J.Number(n) end
	for _, u in ipairs(UNITS) do
		if n >= u[1] then
			local tenths = math.floor(n / (u[1] / 10))
			return math.floor(tenths / 10) .. "." .. (tenths % 10) .. u[2]
		end
	end
end

-- Silver and copper go from 1,000 gold on.
local GOLD = J.Money(10000):gsub("^1", "")
local function shortMoney(copper)
	local gold = math.floor((tonumber(copper) or 0) / 10000)
	if gold < 1000 then return J.Money(copper) end
	return short(gold) .. GOLD
end

-----------------------------------------
-- the Journal's own statistics
--
-- { key, name, tip }: key is a figure of PVPG ("J5", "duelHonor", "all", "players"; several are added up) or of STATJ ("O182173", "K1", "R2", "C1"). A name of nil is the server's.

local BLOWS = "Enemy players and bots you landed the killing blow on. NPCs, pets, and enemies too low to give honor don't count."
local ARENA_BLOWS = "Enemies you landed the killing blow on. Pets don't count."
local ARENA_KILLS = "Enemies killed by you or by a team mate near you. Pets don't count."
local DEATHS = "Deaths to enemy players and bots there. NPCs and falls don't count."
local RANK = "The best rank a team of this size reached while the character was on it. 1 is the best."
local UNIQUE = "Each one counts once, however many of your characters have it."
local CAPTURE = "Times a character stood at the objective when it turned to their side."

local function own(key, name, tip) return { key = key, name = name, tip = tip } end

-- In the place of a stock statistic: 318 counts every death (claude/cj/pvp.md, P18), and the core gives no honorable kills in arenas.
local REPLACED = {
	[318] = own("J1", "Total deaths from opposite faction", "Deaths to players and bots of the other faction, in the world and in battlegrounds, not in arenas. Deaths to their pets count."),
	[383] = own({ "J302", "J303", "J305" }, "Arena Honorable Kills", ARENA_KILLS),
	[1111] = own("J302", "2v2 Arena Honorable Kills", ARENA_KILLS),
	[1110] = own("J303", "3v3 Arena Honorable Kills", ARENA_KILLS),
	[1109] = own("J305", "5v5 Arena Honorable Kills", ARENA_KILLS),
}

-- After a stock statistic.
local AFTER = {
	[1488] = { own("J5", "World Killing Blows on Players", BLOWS) },
	[1492] = { own("J202", "2v2 Arena Killing Blows on Players", ARENA_BLOWS) },
	[1493] = { own("J203", "3v3 Arena Killing Blows on Players", ARENA_BLOWS) },
	[1494] = { own("J205", "5v5 Arena Killing Blows on Players", ARENA_BLOWS) },
	[1495] = { own("J101", "Alterac Valley Killing Blows on Players", BLOWS) },
	[1496] = { own("J103", "Arathi Basin Killing Blows on Players", BLOWS) },
	[1497] = { own("J102", "Warsong Gulch Killing Blows on Players", BLOWS) },
	[1498] = { own("J107", "Eye of the Storm Killing Blows on Players", BLOWS) },
	[1499] = { own("J109", "Strand of the Ancients Killing Blows on Players", BLOWS) },
	[4777] = { own("J130", "Isle of Conquest Killing Blows on Players", BLOWS) },
	[57] = { own("J401", "Deaths to players in Alterac Valley", DEATHS) },
	[59] = { own("J403", "Deaths to players in Arathi Basin", DEATHS) },
	[56] = { own("J402", "Deaths to players in Warsong Gulch", DEATHS) },
	[1106] = { own("J407", "Deaths to players in Eye of the Storm", DEATHS) },
	[1500] = { own("J409", "Deaths to players in Strand of the Ancients", DEATHS), own("J430", "Deaths to players in Isle of Conquest", DEATHS) },
	[1501] = { own("J6", "Total deaths from players' pets", "Deaths to another player's pet or totem, which total deaths from other players leaves out.") },
	[320] = { own("duelHonor", "Honor from duels", "Honor gained from duels won.") },
	[374] = { own("R5", "Best 5 man team rank", RANK), own("R3", "Best 3 man team rank", RANK), own("R2", "Best 2 man team rank", RANK) },
}

-- At the end of a stock category (its client ID), and new sub-categories of one.
local PVP = 21
local APPENDED = {
	[PVP] = {
		own("all", "Total enemy faction kills", "Enemy players of any level and the enemy faction's NPCs, killed by you or by your group near you. Honorable kills are counted in."),
		own("players", "Enemy players killed", "Of any level, in the world, battlegrounds, and arenas. Every honorable kill is one."),
		own("J8", "Enemy NPCs killed", "The enemy faction's guards, townsfolk, soldiers, and leaders, of any level. Wild creatures and monsters don't count."),
		own("J9", "Deaths to enemy NPCs", "Times one of the enemy faction's NPCs killed you."),
		own("J2", "Total honor earned", "Every point of honor earned, spent or not: kills, battlegrounds, quests, and duels. Other characters' as of their last save."),
	},
}
local SUBCATEGORIES = {
	[PVP] = {
		{ id = "wintergrasp", name = "Wintergrasp", list = {
			own("J3", "Workshops captured", "A workshop counts for every character standing at it when it turns to their side during a battle."),
			own("J4", "Towers destroyed", "A tower counts for whoever lands the last hit, siege engines included."),
		} },
	},
}

-- Objectives have no name here: the server sends it.
local function captures(id, name, ids, tip)
	local c = { id = id, name = name, list = {} }
	for _, o in ipairs(ids) do table.insert(c.list, own("O" .. o, nil, tip or CAPTURE)) end
	return c
end

-- Categories of the Journal's own, after the stock ones. The zones' order is PvP's Objectives'.
local OWN_CATEGORIES = {
	{ id = "objectives", name = "PvP Objectives", children = {
		captures("grizzly", "Grizzly Hills", { 189310 }),
		captures("hellfire", "Hellfire Peninsula", { 182175, 182174, 182173 }),
		captures("zangarmarsh", "Zangarmarsh", { 182523, 182522 }),
		captures("terokkar", "Terokkar Forest", { 183104, 183411, 183412, 183413, 183414 }),
		captures("nagrand", "Nagrand", { 182210 }),
		captures("plaguelands", "Eastern Plaguelands", { 182097, 181899, 182098, 182096 }),
		captures("silithus", "Silithus", { 4162 }, "Times Silithyst was turned in."),
		captures("gurubashi", "Gurubashi Arena", { 179697 }, "Times the arena's chest was looted."),
	} },
	{ id = "bounties", name = "Bounties", children = {
		{ id = "bountykills", name = "Bounties Killed", list = {
			own("K0", "Total bounty targets killed", "Kills of the PvP tab's Bounties targets. A pet's kill counts."),
			own("K1", "Gankers killed", "Kills of the Bounties gankers. A pet's kill counts."),
			own("K2", "Assassins killed", "Kills of the Bounties assassins. A pet's kill counts."),
			own("K3", "Elites killed", "Kills of the Bounties elites. A pet's kill counts."),
		} },
		{ id = "bountydeaths", name = "Deaths to Bounties", list = {
			own("X0", "Total deaths to bounty targets", "Times a Bounties target killed a character."),
			own("X1", "Deaths to gankers", "Times a Bounties ganker killed a character."),
			own("X2", "Deaths to assassins", "Times a Bounties assassin killed a character."),
			own("X3", "Deaths to elites", "Times a Bounties elite killed a character."),
		} },
	} },
	{ id = "collections", name = "Collections", list = {
		own("C1", "Different mounts collected", UNIQUE),
		own("C2", "Different companion pets collected", UNIQUE),
		own("C3", "Toys in trophy slots", "Toys put in their slot under Collections. A faction's count is what its characters put in."),
		own("C4", "Different recipes known", UNIQUE),
		own("C5", "Different lore entries found", UNIQUE),
		own("C6", "Different books read", UNIQUE),
	} },
}

-- What a stock count really counts, where the name says something else.
local EVERY_BLOW = "The game's own count: every creature, NPCs and pets included."
local EVERY_DEATH = "The game's own count: every death there, falls and NPCs included."
local NOTES = {}
for _, id in ipairs({ 1487, 1488, 1489, 1490, 1491, 1492, 1493, 1494, 1495, 1496, 1497, 1498, 1499, 1716, 4777 }) do NOTES[id] = EVERY_BLOW end
for _, id in ipairs({ 56, 57, 59, 1106, 1500 }) do NOTES[id] = EVERY_DEATH end

-----------------------------------------
-- loading

local function loadStatistics(done)
	J.Request("STAT", nil, function (result)
		if not result then done(nil) return end
		local out = {}
		for _, r in ipairs(result.rows) do
			out[tonumber(r[1]) or 0] = { kind = tostring(r[2] or "N"), A = tonumber(r[3]) or 0, H = tonumber(r[4]) or 0, E = tonumber(r[5]) or 0, C = tonumber(r[6]) }
		end
		done(out)
	end)
end

-- The figures of STATJ by key, each { C, A, H, E, name }.
local function loadRecords(done)
	J.Request("STATJ", nil, function (result)
		if not result then done(nil) return end
		local out = {}
		for _, r in ipairs(result.rows) do
			out[tostring(r[1])] = { C = tonumber(r[2]) or 0, A = tonumber(r[3]) or 0, H = tonumber(r[4]) or 0, E = tonumber(r[5]) or 0, name = r[6] and J.Unescape(tostring(r[6])) or nil }
		end
		done(out)
	end)
end

local function build(panel)
	local db = JournalCharDB.tofuStatistics or {}
	JournalCharDB.tofuStatistics = db
	local page = A.CreatePage(panel)
	local body = page.body
	local COLUMNS = {} -- a column per view, so the master view has nothing to pick here
	for _, v in ipairs({ "C", "H", "A", "E" }) do table.insert(COLUMNS, { v, J.VIEW_NAMES[v] }) end
	local values, failed
	local figures, figuresFailed -- PVPG's
	local records, recordsFailed -- STATJ's
	local render

	local bar = CreateFrame("Frame", nil, body)
	bar:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
	bar:SetHeight(A.TOP)
	local search = A.CreateSearch(bar, function () if panel:IsVisible() then render() end end)
	search:SetPoint("TOPLEFT", bar, "TOPLEFT", 12, -5)

	local rail = A.CreateRail(body, function (id)
		db.category = id
		if search:GetText() ~= "" then search:SetText("") search:ClearFocus() end
		render()
	end)
	local stage = A.CreateStage(body, rail)

	local list = A.CreateList(stage, {
		header = A.HEADER, note = A.NOTE,
		stat = {
			make = function (parent)
				local f = CreateFrame("Button", nil, parent)
				f.bg = f:CreateTexture(nil, "BACKGROUND")
				f.bg:SetTexture(ART)
				f.bg:SetAllPoints(f)
				local hl = f:CreateTexture(nil, "HIGHLIGHT")
				hl:SetTexture(ART)
				hl:SetTexCoord(0, 1, 0.5546875, 0.7265625)
				hl:SetBlendMode("ADD")
				hl:SetAllPoints(f)
				f.values = {}
				for i = 1, #COLUMNS do
					local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
					fs:SetPoint("RIGHT", f, "RIGHT", -8 - (#COLUMNS - i) * COLUMN, 0)
					fs:SetWidth(COLUMN - 6)
					fs:SetHeight(12)
					fs:SetJustifyH("RIGHT")
					f.values[i] = fs
				end
				f.name = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				f.name:SetPoint("LEFT", f, "LEFT", 6, 0)
				f.name:SetPoint("RIGHT", f, "RIGHT", -10 - #COLUMNS * COLUMN, 0)
				f.name:SetHeight(14)
				f.name:SetJustifyH("LEFT")
				J.SetTooltip(f, function (tip, self)
					if not self.item then return end
					tip:AddLine(self.item.name)
					for i, c in ipairs(COLUMNS) do tip:AddDoubleLine(c[2], self.item.full[i], 0.7, 0.7, 0.7, 1, 1, 1) end
					if self.item.tip then tip:AddLine(self.item.tip, 0.7, 0.7, 0.7, true) end
					if self.item.own then tip:AddLine("Tracked by the Journal.", 0.7, 0.7, 0.7, true) end
				end)
				return f
			end,
			fill = function (f, item)
				f.item = item
				-- Stock colors every other line.
				if item.odd then
					f.bg:SetTexCoord(0, 1, 0.1875, 0.3671875)
					f.bg:SetBlendMode("BLEND")
					f.bg:SetAlpha(1)
				else
					f.bg:SetTexCoord(0, 1, 0.375, 0.5390625)
					f.bg:SetBlendMode("ADD")
					f.bg:SetAlpha(0.5)
				end
				f.name:SetText((item.own and BOOK or "") .. item.name)
				for i, fs in ipairs(f.values) do fs:SetText(item.values[i]) end
			end,
		},
	})

	-- The column heads line up with the rows of the list (its right edge is 34 in from the pane's: scroll bar and row margin).
	for i, c in ipairs(COLUMNS) do
		local fs = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		fs:SetPoint("BOTTOMRIGHT", stage, "TOPRIGHT", -42 - (#COLUMNS - i) * COLUMN, 7)
		fs:SetWidth(COLUMN - 6)
		fs:SetJustifyH("RIGHT")
		fs:SetText(c[2])
	end

	local function criterionName(id, criterion)
		for _, c in ipairs(A.Criteria(id)) do if c.id == criterion then return c.description end end
		return "--"
	end

	-- A stock statistic's text in a column: short for the row, full for the hover.
	local function valueText(id, view)
		local v = values and values[id]
		if view == "C" then
			if v and v.kind == "G" and v.C and v.C > 0 then return shortMoney(v.C), J.Money(v.C) end
			local ok, value = pcall(GetStatistic, id)
			value = ok and value and tostring(value) or "--"
			if value:find("^%d+$") then return short(value), J.Number(value) end
			return value, value
		end
		if not values then
			local text = failed and "?" or "..."
			return text, text
		end
		if not v or v[view] == 0 then return "--", "--" end
		if v.kind == "G" then return shortMoney(v[view]), J.Money(v[view]) end
		if v.kind == "M" then
			local name = criterionName(id, v[view])
			return name, name
		end
		return short(v[view]), J.Number(v[view])
	end

	-- The same for a Journal statistic.
	local function ownText(s, view)
		local n, missing = 0, false
		for _, key in ipairs(type(s.key) == "table" and s.key or { s.key }) do
			if key == "duelHonor" or key == "all" or key == "players" or key:find("^J") then
				if figures then n = n + J.Pvp.Figure(figures, key, view) else missing = figuresFailed and "?" or "..." end
			elseif records then
				n = n + (records[key] and records[key][view] or 0)
			else
				missing = recordsFailed and "?" or "..."
			end
		end
		if missing then return missing, missing end
		if n == 0 then return "--", "--" end
		return short(n), J.Number(n)
	end

	local function statName(s)
		if s.id then return A.Info(s.id).name end
		return s.name or records and records[s.key] and records[s.key].name
	end

	-- s: a stock entry (id) or a Journal statistic (key).
	local function statItem(s, odd)
		local item = { kind = "stat", height = 24, name = statName(s), odd = odd, own = not s.id, tip = s.id and NOTES[s.id] or s.tip, values = {}, full = {} }
		for i, c in ipairs(COLUMNS) do
			if s.id then item.values[i], item.full[i] = valueText(s.id, c[1]) else item.values[i], item.full[i] = ownText(s, c[1]) end
		end
		return item
	end

	-- The stock tree with the Journal's statistics in it.
	local function tree()
		local top, byId = A.Tree(true, function () return true end)
		for _, c in pairs(byId) do
			local out = {}
			for _, e in ipairs(c.list) do
				table.insert(out, REPLACED[e.id] or e)
				for _, s in ipairs(AFTER[e.id] or {}) do table.insert(out, s) end
			end
			for _, s in ipairs(APPENDED[c.id] or {}) do table.insert(out, s) end
			c.list = out
			for _, child in ipairs(SUBCATEGORIES[c.id] or {}) do table.insert(c.children, child) end
		end
		for _, c in ipairs(OWN_CATEGORIES) do table.insert(top, c) end
		local function index(c)
			c.list, c.children = c.list or {}, c.children or {}
			byId[c.id] = c
			for _, child in ipairs(c.children) do index(child) end
		end
		for _, c in ipairs(top) do index(c) end
		return top, byId
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not A.entries then page.Say("Loading statistics...") return end
		page.Show()
		local top, byId = tree()
		local selected = byId[db.category or 0] and db.category or top[1] and top[1].id
		db.category = selected
		local text = (search:GetText() or ""):lower()
		local items, odd = {}, false
		local function add(c, match)
			local head = false
			for _, e in ipairs(c.list) do
				local name = statName(e) -- none: an objective before the server named it
				if name and (not match or name:lower():find(match, 1, true)) then
					if not head then table.insert(items, { kind = "header", height = 24, text = c.name }) end
					head = true
					odd = not odd
					table.insert(items, statItem(e, odd))
				end
			end
		end
		-- As stock: a category's own statistics, then its sub-categories' under their headings.
		local function walk(c, match)
			add(c, match)
			for _, child in ipairs(c.children) do walk(child, match) end
		end
		if text ~= "" then
			for _, c in ipairs(top) do walk(c, text) end
		elseif selected then
			walk(byId[selected])
		end
		if #items == 0 then table.insert(items, { kind = "note", height = 40, text = text ~= "" and "Nothing matches." or not records and not recordsFailed and "Loading statistics..." or "Nothing here." }) end
		rail:Set(top, text == "" and selected or nil)
		list:Set(items, keepScroll)
	end

	local function load()
		if not page.Ready() then return end
		local function values_()
			loadStatistics(function (v)
				failed = v == nil
				values = v or values
				if panel:IsVisible() then render(true) end
			end)
			J.Pvp.LoadFigures(function (v)
				figuresFailed = v == nil
				figures = v or figures
				if panel:IsVisible() then render(true) end
			end)
			loadRecords(function (v)
				recordsFailed = v == nil
				records = v or records
				if panel:IsVisible() then render(true) end
			end)
		end
		if A.entries then
			render(true)
			values_()
			return
		end
		page.Say("Loading statistics...")
		A.Load(function (ok)
			if not ok then page.Say("The statistics couldn't be loaded. Try again in a moment with /journal refresh.") return end
			if panel:IsVisible() then render() end
			values_()
		end)
	end
	panel.Load = load
	J.On("READY", function () if panel:IsVisible() then load() end end)
	J.On("CACHE_RESET", function () if panel:IsVisible() then load() end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Note_01",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})
