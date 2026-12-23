-- Tofu Worldview fork: the PvP top tab's General sub-tab (key pvpgeneral; layout from Chris's draft, 2026-12-22). Shared code: TofuPvp.lua. Server: PVPG (statistics and duel honor, JournalTofuPvpGeneral.cpp), PVPA (achievement boxes DUEL, COMBAT, and LEADERS), PVPY general (Sync).
--
-- Views (the master view), all four. PVPG brings every figure for this character and for each faction once, and the page picks: Character this character's own, Horde and Alliance the faction's characters added up, Account both factions added up (a rating is the highest, never a sum). Achievements count by the view as on Battlegrounds: Character counts the player's own faction, the account view each neutral achievement once per faction.
-- From the top: the Sync row (core's J.CreateSyncBar); Duels with its own achievements; the world combat achievements; and the game's own PvP statistics, their names, headings, and order read from the client.
-- Honor from duels is counted from the day the server began to: the game keeps no total of it.

local J = Journal
local P = J.Pvp
local n = P.n

J.RegisterViews("pvpgeneral", { E = true, H = true, A = true, C = true })

-- The game's statistics: the category that holds them, and the two duel counters.
local PVP_CATEGORY = 21
local DUELS_WON, DUELS_LOST = 319, 320

local TILE_GAP, TILE_HEIGHT = 18, 54
local COLUMN_GAP = 24
local HEAD_HEIGHT, ROW_HEIGHT = 20, 15
local VALUE_WIDTH = 150

local WHOSE = { E = "Horde and Alliance added together", H = "All your Horde characters", A = "All your Alliance characters", C = "This character" }

-- The client's statistics under Player vs. Player, by category in the client's order: { { name, rows = { { id, name }, ... } }, ... }.
local function statisticGroups()
	local groups = {}
	if not GetStatisticsCategoryList then return groups end
	local ok, ids = pcall(GetStatisticsCategoryList)
	if not ok or type(ids) ~= "table" then return groups end
	local info = {}
	for _, id in ipairs(ids) do
		local okc, name, parent = pcall(GetCategoryInfo, id)
		if okc and name then info[id] = { name = name, parent = parent } end
	end
	local function under(id)
		for _ = 1, 8 do
			if id == PVP_CATEGORY then return true end
			if not id or not info[id] then return false end
			id = info[id].parent
		end
		return false
	end
	for _, id in ipairs(ids) do
		if info[id] and under(id) then
			local g = { name = info[id].name, rows = {} }
			local okn, count = pcall(GetCategoryNumAchievements, id)
			for i = 1, (okn and count) or 0 do
				local oka, sid, sname = pcall(GetAchievementInfo, id, i)
				if oka and sid then table.insert(g.rows, { id = sid, name = sname or ("Statistic " .. sid) }) end
			end
			if #g.rows > 0 then table.insert(groups, g) end
		end
	end
	return groups
end

-- The groups in two columns of about the same height, longest first into the shorter column (the last one used on a tie); each column keeps the client's order, and the one with the first group is at the left.
local function columns(groups)
	local order, height, column, last = {}, { 0, 0 }, {}, 1
	for i in ipairs(groups) do order[i] = i end
	table.sort(order, function (a, b)
		if #groups[a].rows ~= #groups[b].rows then return #groups[a].rows > #groups[b].rows end
		return a < b
	end)
	for _, i in ipairs(order) do
		local c = height[1] < height[2] and 1 or height[2] < height[1] and 2 or last
		column[i], last = c, c
		height[c] = height[c] + #groups[i].rows + 2
	end
	local out = { {}, {} }
	for i, g in ipairs(groups) do table.insert(out[column[i] == column[1] and 1 or 2], g) end
	return out
end

-- The server's figures (PVPG): stats[id] = { C, H, A, best }, most[id] = { C, H, A, E } (a battleground's name or "-"), and duelHonor = { C, H, A }. done(figures) or done(nil).
local function loadFigures(done)
	J.Request("PVPG", nil, function (result)
		if not result then done(nil) return end
		local out = { stats = {}, most = {}, duelHonor = { C = 0, H = 0, A = 0 } }
		for _, r in ipairs(result.rows) do
			if r[1] == "S" then
				out.stats[n(r[2])] = { C = n(r[3]), H = n(r[4]), A = n(r[5]), best = n(r[6]) == 1 }
			elseif r[1] == "M" then
				-- "-" is no battleground (J.Unescape makes it an empty text)
				local function name(v) local text = J.Unescape(tostring(v or "-")) return text ~= "" and text or "-" end
				out.most[n(r[2])] = { C = name(r[3]), H = name(r[4]), A = name(r[5]), E = name(r[6]) }
			elseif r[1] == "D" then
				out.duelHonor = { C = n(r[2]), H = n(r[3]), A = n(r[4]) }
			end
		end
		done(out)
	end)
end

-- A figure in a view.
local function pick(f, v)
	if not f then return 0 end
	if v ~= "E" then return f[v] or 0 end
	return f.best and math.max(f.H, f.A) or f.H + f.A
end

local function shown(value) return value > 0 and J.Number(value) or "--" end

local function build(panel)
	local pg = P.Page(panel)
	local figures, groups, ach, loading = nil, nil, nil, false
	local render

	local function view() return J.ViewFor("pvpgeneral") end

	-- "Horde n, Alliance n" under a hover on the account view.
	local function split(tip, f, v, text)
		if v ~= "E" or not f then return end
		text = text or shown
		tip:AddLine(P.FactionText("H") .. "  " .. text(f.H), 1, 1, 1)
		tip:AddLine(P.FactionText("A") .. "  " .. text(f.A), 1, 1, 1)
	end

	-- A section's title, with whose figures it shows at the right.
	local function title(text, v)
		local top = pg.y
		pg:Cell(text, 0, top, 200, GameFontNormalLarge, 1, 0.82, 0)
		local _, fs = pg:Cell(v == "E" and WHOSE.E or v == "C" and WHOSE.C or ("|cff" .. P.COLOR[v] .. WHOSE[v] .. "|r"), pg.width - 300, top - 2, 300, GameFontHighlightSmall, 0.85, 0.8, 0.65)
		fs:SetJustifyH("RIGHT")
		pg.y = top - 22
	end

	-- The duel figures side by side: { label, value, hover(tip), gold }.
	local function tiles(list)
		local top = pg.y - 6
		local w = math.floor((pg.width - 12 - TILE_GAP * (#list - 1)) / #list)
		for i, t in ipairs(list) do
			local x = 6 + (i - 1) * (w + TILE_GAP)
			pg:Cell(t[1], x + 4, top - 1, w - 8, GameFontHighlightSmall, 0.8, 0.75, 0.6)
			local l = pg:Link("", nil, nil, t[3], { x, top, w })
			l:SetWidth(w)
			l:SetHeight(TILE_HEIGHT - 12)
			pg:Cell(t[2], x + 4, top - 16, w - 8, GameFontNormalHuge or GameFontNormalLarge, 1, t[4] and 0.82 or 1, t[4] and 0 or 1)
			pg.y = top - TILE_HEIGHT + 12
			pg:Card(top, x, w)
		end
		pg.y = top - TILE_HEIGHT - 2
	end

	local function duels(v)
		local start = pg.y
		title("Duels", v)
		local won, lost, honor = figures.stats[DUELS_WON], figures.stats[DUELS_LOST], figures.duelHonor
		local w, l = pick(won, v), pick(lost, v)
		local fought = w + l
		local function both(tip, text)
			if v ~= "E" or not won or not lost then return end
			for _, f in ipairs({ "H", "A" }) do tip:AddLine(P.FactionText(f) .. "  " .. text(won[f], won[f] + lost[f]), 1, 1, 1) end
		end
		tiles({
			{ "Duels won, percent", fought > 0 and math.floor(100 * w / fought) .. "%" or "--", function (tip)
				tip:AddLine("Duels won, percent")
				tip:AddLine("Duels won of duels fought. A duel that ends because someone fled counts for neither side, as in the game's own statistics.", 1, 1, 1, true)
				both(tip, function (a, b) return b > 0 and math.floor(100 * a / b) .. "%" or "--" end)
			end, true },
			{ "Duels won", J.Number(w), function (tip)
				tip:AddLine("Duels won")
				tip:AddLine("Duels against bots count.", 1, 1, 1, true)
				both(tip, function (a) return J.Number(a) end)
			end },
			{ "Duels fought", J.Number(fought), function (tip)
				tip:AddLine("Duels fought")
				tip:AddLine("Duels won and duels lost.", 1, 1, 1, true)
				both(tip, function (_, b) return J.Number(b) end)
			end },
			{ "Honor gained from duels", J.Number(pick(honor, v)), function (tip)
				tip:AddLine("Honor gained from duels")
				tip:AddLine("Winning a duel pays honor on this server. The game keeps no total of it, so the Journal counts it, only from the day this page was added.", 1, 1, 1, true)
				split(tip, honor, v, J.Number)
			end },
		})
		pg:AchBox("pvpgeneral-DUEL", "Dueling achievements", ach.entries("DUEL"), ach.view, 0, render)
		pg:Box(start)
	end

	-- The world combat achievements, then For The Horde! and For The Alliance!.
	local function combatEntries()
		local out = {}
		for _, key in ipairs({ "COMBAT", "LEADERS" }) do
			for _, e in ipairs(ach.entries(key)) do table.insert(out, e) end
		end
		return out
	end

	local function combat()
		local start = pg.y
		pg:AchBox("pvpgeneral-COMBAT", "World combat achievements", combatEntries(), ach.view, 0, render)
		if pg.y ~= start then pg:Box(start) end
	end

	local function statisticRow(s, x, w, top, v)
		local f, most = figures.stats[s.id], figures.most[s.id]
		pg:Cell(s.name, x + 4, top, w - VALUE_WIDTH - 8, GameFontHighlightSmall, 0.88, 0.85, 0.77)
		local text
		if most then
			text = most[v] ~= "-" and most[v] or "--"
		elseif f then
			text = shown(pick(f, v))
		else
			text = "--"
		end
		local grey = text == "--"
		local _, fs = pg:Cell(text, x + w - VALUE_WIDTH - 4, top, VALUE_WIDTH, GameFontHighlightSmall, grey and 0.6 or 1, grey and 0.6 or 1, grey and 0.6 or 1)
		fs:SetJustifyH("RIGHT")
		if v ~= "E" or not (f or most) then return end
		local l = pg:Link("", nil, nil, function (tip)
			tip:AddLine(s.name)
			split(tip, f or most, v, most and function (name) return name ~= "-" and name or "--" end)
			if f and f.best then tip:AddLine("The highest of your characters.", 0.7, 0.7, 0.7) end
		end, { x, top, w })
		l:SetWidth(w)
		l:SetHeight(ROW_HEIGHT)
	end

	local function statistics(v)
		local start = pg.y
		title("Statistics", v)
		if #groups == 0 then
			pg:Line("The game's statistics aren't there.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
			pg:Box(start)
			return
		end
		local w = math.floor((pg.width - COLUMN_GAP) / 2)
		local top, bottom = pg.y, pg.y
		for i, list in ipairs(columns(groups)) do
			local x, y = (i - 1) * (w + COLUMN_GAP), top
			for _, g in ipairs(list) do
				local band = pg:Texture("Interface\\Buttons\\WHITE8X8", x, y, w, HEAD_HEIGHT - 3, nil, 0.23, 0.18, 0.1)
				band:SetDrawLayer("BACKGROUND")
				pg:Cell(g.name, x + 4, y - 3, w - 8, GameFontNormalSmall, 1, 0.82, 0)
				y = y - HEAD_HEIGHT
				for _, s in ipairs(g.rows) do
					statisticRow(s, x, w, y, v)
					y = y - ROW_HEIGHT
				end
				y = y - 8
			end
			bottom = math.min(bottom, y)
		end
		pg.y = bottom + 4
		pg:Box(start)
	end

	local function draw()
		local v = view()
		duels(v)
		combat()
		statistics(v)
	end

	-- The Sync row. This page sets no panel.syncSpec, so the title bar shows no Sync for it.
	local sync = P.TabSyncSpec("general", "dueling or world combat achievement", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not ach or P.View() ~= P.Own() then return end
			local open = {}
			for _, list in ipairs({ ach.entries("DUEL"), combatEntries() }) do
				for _, e in ipairs(list) do
					if not J.StageLocked(e.era) then table.insert(open, e) end
				end
			end
			local missing = P.MissingHere({ open })
			if missing > 0 then
				return string.format("This character is missing %d achievement%s your %s characters have; sync to get %s.", missing, missing == 1 and "" or "s", P.NAME[P.Own()], missing == 1 and "it" or "them")
			end
		end,
		blocked = function ()
			local own = P.NAME[P.Own()]
			if P.View() ~= P.Own() then
				return string.format("You're on a %s character, so Sync works only on the %s view. Pick %s at the top left to sync.", own, own, own)
			end
		end,
		auto = {
			get = function () return P.auto and P.auto.general end,
			set = function (on) P.LoadAutoSync("general", on) end,
			tip = "When on, this character gets these achievements from your other " .. P.NAME[P.Own()] .. " characters each time it logs in, up to its progression stage, with their titles and rewards (reward items come by mail). On by default.",
		},
		tip = function ()
			return "Gives this character the dueling and world combat achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles, mounts, and rewards come with them). Duels, honor, and statistics stay with each character. Nothing is taken away."
		end,
		run = sync.run,
	})
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - J.SYNC_BAR_HEIGHT)

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local boxView = P.BoxView("pvpgeneral")
		if not figures or not ach or ach.view ~= boxView then
			pg:Status("Loading your PvP statistics...")
			if loading then return end
			loading = true
			local function failed()
				loading = false
				pg:Status("Your PvP statistics couldn't be loaded. Try again in a moment.")
			end
			local function boxes()
				P.LoadAchievements(boxView, function (a)
					if not a then failed() return end
					loading = false
					ach = a
					P.RefreshSyncBar()
					render()
				end)
			end
			-- another view needs only its achievements
			if figures then boxes() return end
			loadFigures(function (f)
				if not f then failed() return end
				figures, groups = f, statisticGroups()
				boxes()
			end)
			return
		end
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		figures, ach = nil, nil
		render()
	end

	-- A duel ends while the page may be open; the honor and the statistics follow within the second.
	local events = CreateFrame("Frame")
	events:RegisterEvent("DUEL_FINISHED")
	events:SetScript("OnEvent", function ()
		if panel:IsVisible() and figures then J.Debounce("pvpgeneral", 2, function () if panel:IsVisible() then panel.Render() end end) end
	end)
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvpgeneral", {
	enabled = true,
	icon = "Interface\\Icons\\Ability_DualWield",
	build = build,
	onShow = function (p)
		P.OnShow("pvpgeneral", p) -- also refreshes the Sync row (J.RefreshTitleSync)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvpgeneral") end,
})
