-- Tofu Worldview fork: the PvP top tab's Arena sub-tab (key pvparena). Shared code: TofuPvp.lua. Server: PVP (season, teams and members), PVPA (achievement boxes), PVPY arena (Sync), and PVPF, PVPQ, and PVPT (JournalTofuPvpArena.cpp).
--
-- From the top: arena points with the general achievements, the queue (the server joins it, so no arena battlemaster is needed; entering stays with the game's own pop-up and minimap icon), a box per team size with the team's banner, record, achievements, and members, and this character's rated results on each arena.
-- Teams, peaks, and results belong to the character, so they show on its own faction's view only; the achievement boxes are the viewed faction's.
-- Peak ratings are the game's own statistics (the highest rating this character reached with any team of that size). Best ranks and results by arena are kept by the server from the day it began to.

local J = Journal
local P = J.Pvp

local SIZES = { 2, 3, 5 }

-- The statistics "Highest <size> man team rating" and "Highest <size> man personal rating".
local TEAM_PEAK = { [2] = 374, [3] = 590, [5] = 589 }
local PERSONAL_PEAK = { [2] = 370, [3] = 595, [5] = 596 }

-- The arenas' loading screens (LoadingScreens.dbc), by map.
local ART = {
	[559] = "Interface\\Glues\\LoadingScreens\\LoadScreenNagrandArenaBattlegrounds",
	[562] = "Interface\\Glues\\LoadingScreens\\LoadScreenBladesEdgeArena",
	[572] = "Interface\\Glues\\LoadingScreens\\LoadScreenRuinsofLordaeronBattlegrounds",
	[617] = "Interface\\Glues\\LoadingScreens\\LoadScreenDalaranSewersArena",
	[618] = "Interface\\Glues\\LoadingScreens\\LoadScreenOrgrimmarArena",
}

-- What the server's answer to joining a queue means; "refused" comes with the game's own message.
local JOIN_RESULT = {
	stage = "This character's progression has not reached the arenas yet.",
	level = "This character's level can't enter an arena.",
	disabled = "Arenas are turned off on this server.",
	battle = "You are already in a battleground or arena.",
	queued = "You are already in a queue. Leave it from the minimap icon first.",
	leader = "Only the leader of a group can queue it.",
	team = "You have no arena team of that size.",
	season = "No arena season is running, so there are no rated games.",
	refused = "The arena queue didn't take you.",
	bad = "The server didn't understand the request.",
}

local function bracketName(size) return size .. "v" .. size end

local function percentWon(wins, games)
	return games > 0 and string.format("%d%%", math.floor(100 * wins / games)) or nil
end

local function record(wins, games)
	local pct = percentWon(wins, games)
	return string.format("%d / %d won%s", wins, games, pct and (" (" .. pct .. ")") or "")
end

local function build(panel)
	local pg = P.Page(panel)
	local data, boxes, arena, loading = nil, nil, nil, false
	local size = 2        -- the bracket to queue for
	local closed = {}     -- team boxes the player collapsed, by size
	local render

	-- The client's copy of the team, for the banner's colors and emblem (as PVPFrame.lua reads it).
	local function clientTeam(teamSize)
		if not GetArenaTeam then return nil end
		for i = 1, 3 do
			local t = { pcall(GetArenaTeam, i) }
			if t[1] and t[2] and t[3] == teamSize then
				return { background = { t[13], t[14], t[15] }, emblem = t[16], emblemColor = { t[17], t[18], t[19] }, border = t[20], borderColor = { t[21], t[22], t[23] } }
			end
		end
	end

	-- The stock banner: the cloth, its border, and its emblem, layered and placed as in the PvP window; plain and dark without a team.
	local function banner(teamSize, top, hasTeam)
		local path = "Interface\\PVPFrame\\PVP-Banner-" .. teamSize
		local c = hasTeam and clientTeam(teamSize)
		local bg = c and c.background or (hasTeam and { 1, 1, 1 } or { 0.3, 0.3, 0.3 })
		pg:Texture(path, 0, top, 45, 90, nil, bg[1], bg[2], bg[3]):SetDrawLayer("BORDER")
		if not c then return end
		if c.border and c.border ~= -1 then
			pg:Texture(path .. "-Border-" .. c.border, 0, top, 45, 90, nil, c.borderColor[1], c.borderColor[2], c.borderColor[3])
		end
		if c.emblem and c.emblem ~= -1 then
			pg:Texture("Interface\\PVPFrame\\Icons\\PVP-Banner-Emblem-" .. c.emblem, 5, top - 16, 24, 24, nil, c.emblemColor[1], c.emblemColor[2], c.emblemColor[3]):SetDrawLayer("OVERLAY")
		end
	end

	local function join(mode)
		P.JoinArena(size, mode, function (result)
			if result == nil then
				J.Print("The arena queue didn't answer. Try again in a moment.")
			elseif result ~= "ok" then
				J.Print(JOIN_RESULT[result] or JOIN_RESULT.refused)
			end
			render()
		end)
	end

	local function queueBox(teams)
		local start = pg.y
		local w = pg.width
		pg:Cell("Queue", 0, start, 60, GameFontNormalLarge, 1, 0.82, 0)
		for i, s in ipairs(SIZES) do
			local on = s == size
			pg:Button((on and "|cffffd200" or "|cff9d9d9d") .. bracketName(s) .. "|r", 64 + (i - 1) * 50, start, 48, function () size = s render() end, "Queue for " .. bracketName(s) .. ".")
		end
		local members = (GetNumPartyMembers and GetNumPartyMembers() or 0) + 1
		local leads = members > 1 and (not IsPartyLeader or IsPartyLeader() and true or false)
		local lines = P.QueueLines()
		local free = #lines == 0 and not data.arena.locked
		local full = leads and members == size
		pg:Button("Skirmish", w - 366, start, 90, function () join("S") end, "A practice game alone: you are put in a team with others in the queue. It changes no rating and isn't counted below.", free)
		pg:Button("Skirmish as group", w - 272, start, 132, function () join("G") end, "A practice game with your party. It changes no rating and isn't counted below.", free and full)
		pg:Button("Join Rated (team)", w - 136, start, 136, function () join("R") end, "A rated game with your " .. bracketName(size) .. " arena team.", free and full and teams[size] ~= nil)
		pg.y = start - 26
		if data.arena.locked then
			pg:Line(P.LockText(data.arena.era), GameFontHighlightSmall)
		elseif #lines > 0 then
			pg:Line(table.concat(lines, "\n"), GameFontHighlightSmall)
		else
			local need
			if not teams[size] then
				need = "Rated games need a " .. bracketName(size) .. " team."
			end
			if not full then
				need = (need and need .. " " or "") .. "To queue as a group or for a rated game, lead a party of exactly " .. size .. "."
			end
			pg:Line("|cff9d9d9dNot in a queue." .. (need and " " .. need or "") .. "|r", GameFontHighlightSmall)
		end
		pg:Box(start, { tint = { 0.6, 0.5, 0.1, 0.18 } })
	end

	local function ratingTip(t, peak, best)
		return function (tip)
			tip:AddLine(t.name)
			tip:AddLine("Peak rating: the highest " .. bracketName(t.size) .. " team rating this character has reached, with this or any earlier team.", 1, 1, 1, true)
			tip:AddLine((peak or 0) > 0 and ("Its own highest personal rating: " .. J.Number(P.Statistic(PERSONAL_PEAK[t.size]) or 0) .. ".") or "No rated game has raised it yet.", 0.8, 0.8, 0.8, true)
			tip:AddLine("Peak rank: the best place among this server's " .. bracketName(t.size) .. " teams right after one of its rated games" .. (best and best.date > 0 and (", reached " .. P.Date(best.date)) or "") .. ". Counted since the Journal began keeping it.", 1, 1, 1, true)
		end
	end

	local MEMBER_COLUMNS = { { "Name", 0, 130 }, { "Class", 134, 96 }, { "Status", 234, 56 }, { "Week played", 294, 80 }, { "Season played", 378, 88 }, { "Season won", 470, 76 }, { "Personal rating", 550, 100 } }

	local function memberTable(t)
		local function row(values, font, r, g, b)
			local cells = {}
			for i, col in ipairs(MEMBER_COLUMNS) do cells[i] = { values[i], col[2], col[3] } end
			pg:Row(cells, font, r, g, b)
		end
		local heads = {}
		for i, col in ipairs(MEMBER_COLUMNS) do heads[i] = col[1] end
		row(heads, GameFontNormalSmall, 0.7, 0.7, 0.7)
		table.sort(t.members, function (a, b)
			if a.rating ~= b.rating then return a.rating > b.rating end
			return a.name < b.name
		end)
		for _, m in ipairs(t.members) do
			local file = P.CLASS_FILE[m.class]
			row({ P.ClassIcon(m.class, 14) .. " " .. P.ClassColored(m.name, m.class), file and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file] or "-", m.online and "|cff40ff40Online|r" or "|cff9d9d9dOffline|r",
				tostring(m.weekGames), tostring(m.seasonGames), tostring(m.seasonWins), J.Number(m.rating) }, GameFontHighlightSmall)
		end
	end

	local function teamBox(t)
		local start = pg.y
		local open = not closed[t.size]
		banner(t.size, start, true)
		pg:Cell(t.name .. "  |cff9d9d9d" .. bracketName(t.size) .. "|r", 60, start - 4, pg.width - 150, GameFontNormalLarge, 1, 0.82, 0)
		pg:Link("|cffffd200" .. (open and "Collapse" or "Expand") .. "|r", nil, function () closed[t.size] = open render() end, open and "Hide the achievements and members." or "Show the achievements and members.", { pg.width - 70, start - 4, 70 })
		local peak = P.Statistic(TEAM_PEAK[t.size])
		local best = arena.bestRank[t.size]
		pg:Link(string.format("Rating %s (Peak: %s) · Rank %s (Peak: %s)", J.Number(t.rating), (peak or 0) > 0 and J.Number(peak) or "-", t.rank > 0 and t.rank or "-", best and best.rank or "-"),
			nil, nil, ratingTip(t, peak, best), { 60, start - 28, pg.width - 60 })
		pg:Cell("This week " .. record(t.weekWins, t.weekGames) .. " · Season " .. record(t.seasonWins, t.seasonGames), 60, start - 46, pg.width - 60, GameFontHighlightSmall, 0.8, 0.75, 0.6)
		pg.y = start - 94
		if open then
			pg:AchBox("pvparena-" .. t.size, bracketName(t.size) .. " achievements", P.BoxEntries(boxes, "ARENA" .. t.size), P.View(), 0, render)
			memberTable(t)
		end
		pg:Box(start)
	end

	local function findOrganizer()
		P.FindOrganizer(function (found, where)
			if found == nil then
				J.Print("The server didn't answer. Try again in a moment.")
			elseif found then
				J.Print("Nearest Arena Organizer: " .. where .. ". A red flag marks the spot on your map.")
			else
				J.Print("There is no Arena Organizer on this continent. Look in Gadgetzan, at the Ring of Trials in Nagrand, at the Circle of Blood in Blade's Edge Mountains, or in Dalaran.")
			end
		end)
	end

	local function emptyBox(s, own)
		local start = pg.y
		banner(s, start, false)
		if own then
			pg:Cell("No " .. bracketName(s) .. " team", 60, start - 4, pg.width - 250, GameFontNormalLarge, 0.6, 0.6, 0.6)
			pg:Button("Nearest Arena Organizer", pg.width - 180, start - 2, 180, findOrganizer, "Marks the nearest Arena Organizer with a flag on your map. The organizer sells the team charter.")
			pg:Cell("Rated games need a team; an Arena Organizer sells the charter. Skirmishes need no team.", 60, start - 30, pg.width - 60, GameFontHighlightSmall, 0.7, 0.7, 0.7)
		else
			pg:Cell(bracketName(s), 60, start - 4, pg.width - 60, GameFontNormalLarge, 0.6, 0.6, 0.6)
			pg:Cell("Teams belong to a character. The achievements below are your " .. P.NAME[P.View()] .. " characters'.", 60, start - 30, pg.width - 60, GameFontHighlightSmall, 0.7, 0.7, 0.7)
		end
		pg.y = start - 94
		pg:AchBox("pvparena-" .. s, bracketName(s) .. " achievements", P.BoxEntries(boxes, "ARENA" .. s), P.View(), 0, render)
		pg:Box(start)
	end

	local function resultsBox()
		local start = pg.y
		pg:Heading("Results by arena")
		local gap = 8
		local cardW = math.floor((pg.width - gap * (#arena.arenas - 1)) / math.max(1, #arena.arenas))
		local artH = math.floor(cardW * 0.5)
		local top = pg.y
		for i, a in ipairs(arena.arenas) do
			local x = (i - 1) * (cardW + gap)
			-- A band from the middle of the loading screen.
			if ART[a.map] then pg:Texture(ART[a.map], x, top, cardW, artH, { 0, 1, 0.3, 0.72 }) end
			pg:Cell(a.name, x, top - artH - 4, cardW, GameFontNormalSmall, 1, 0.82, 0)
			local by = arena.results[a.map] or {}
			for k, s in ipairs(SIZES) do
				local y = top - artH - 32 - (k - 1) * 16
				local r = by[s]
				pg:Cell("|cffc9b88f" .. bracketName(s) .. "|r", x, y, 30)
				local text = r and r.games > 0 and string.format("%s (%d / %d)", percentWon(r.wins, r.games), r.wins, r.games) or "-"
				pg:Link(text, nil, nil, r and string.format("%d won of %d rated %s games on this arena, since %s.", r.wins, r.games, bracketName(s), P.Date(r.first) or "?") or ("No rated " .. bracketName(s) .. " game on this arena yet."), { x + 32, y, cardW - 32 })
			end
		end
		pg.y = top - artH - 32 - #SIZES * 16 - 4
		pg:Line("Win rate (wins / games) of this character's rated games. Skirmishes are practice and don't count, and neither do games from before the Journal began keeping this.", GameFontHighlightSmall, 0, 0.6, 0.6, 0.6)
		pg:Box(start)
	end

	local function draw()
		local own = P.View() == P.Own()
		local start = pg.y
		pg:Link(string.format("Arena points |cffffd200%s / %s|r", J.Number(data.arenaPoints), J.Number(data.arenaCap)), 0, P.OpenCurrency, "View in Currency tab.")
		pg:Line(string.format("Season %d. The season titles (Gladiator, Duelist, Rival, and Challenger) are awarded when a season ends, and this server doesn't end seasons yet.", data.season), GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
		pg:AchBox("pvparena-general", "Arena achievements", P.BoxEntries(boxes, "ARENA"), P.View(), 0, render)
		pg:Box(start)

		local teams = {}
		for _, t in ipairs(data.teams) do teams[t.size] = t end
		queueBox(teams)
		for _, s in ipairs(SIZES) do
			if own and teams[s] then teamBox(teams[s]) else emptyBox(s, own) end
		end
		if own then
			resultsBox()
		else
			start = pg.y
			pg:Heading("Results by arena")
			pg:Line("Results belong to this character, so they show on the " .. P.NAME[P.Own()] .. " view.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
			pg:Box(start)
		end
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local view = P.View()
		if not data or not arena or not boxes or boxes.view ~= view then
			pg:Status("Loading your arena record...")
			if loading then return end
			loading = true
			local function failed()
				loading = false
				pg:Status("Your arena record couldn't be loaded. Try again in a moment.")
			end
			P.LoadPvp(function (d)
				if not d then failed() return end
				P.LoadArenaRecord(function (a)
					if not a then failed() return end
					P.LoadBoxes(view, function (b)
						loading = false
						data, arena, boxes = d, a, b or {}
						boxes.view = view
						render()
					end)
				end)
			end)
			return
		end
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		data, boxes, arena = nil, nil, nil
		render()
	end
	panel.syncSpec = P.TabSyncSpec("arena", "arena achievement", "", function () panel.Render() end)
	panel.syncSpec.tip = function ()
		return "Gives this character the arena achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them), once its progression has reached the arenas. Nothing is taken away."
	end

	-- The queue, the party, and the team change while the page is open.
	local events = CreateFrame("Frame")
	for _, ev in ipairs({ "UPDATE_BATTLEFIELD_STATUS", "PARTY_MEMBERS_CHANGED", "PARTY_LEADER_CHANGED", "ARENA_TEAM_UPDATE" }) do events:RegisterEvent(ev) end
	events:SetScript("OnEvent", function () if panel:IsVisible() and data then J.Debounce("pvparena", 0.3, render) end end)
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvparena", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.OnShow("pvparena", p)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvparena") end,
})
