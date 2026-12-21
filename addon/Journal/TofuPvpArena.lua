-- Tofu Worldview fork: the PvP top tab's Arena sub-tab (key pvparena; PvP silo build 1). Shared code: TofuPvp.lua. Server: PVP (season, teams), PVPA (achievement boxes), PVPY arena (Sync).
--
-- Build 1 keeps the earlier Arena section (season, the character's teams and their members) and adds the arena achievement boxes: the general arena achievements and one box per team size. The arena window drawn in the mockups (queueing, team banners, results by arena, peak ratings) is build 2 (claude/todo/journal/pvp.md).

local J = Journal
local P = J.Pvp

local function build(panel)
	local pg = P.Page(panel)
	local data, boxes, loading = nil, nil, false
	local render

	local function teamBox(t)
		local start = pg.y
		pg:Line(string.format("%dv%d: %s", t.size, t.size, t.name), GameFontNormalLarge, 0, 1, 0.82, 0)
		local wr = t.seasonGames > 0 and string.format(" (%d%%)", math.floor(100 * t.seasonWins / t.seasonGames)) or ""
		pg:Line(string.format("Rating %d · Rank %d · This week %d / %d won · This season %d / %d won%s", t.rating, t.rank, t.weekWins, t.weekGames, t.seasonWins, t.seasonGames, wr), GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
		table.sort(t.members, function (a, b) return a.rating > b.rating end)
		for _, m in ipairs(t.members) do
			pg:Line(string.format("%s %s  personal rating %d, %d of %d won this season", P.ClassIcon(m.class, 14), P.ClassColored(m.name, m.class), m.rating, m.seasonWins, m.seasonGames), GameFontHighlightSmall, 12)
		end
		P.AchBox(pg, "pvparena-" .. t.size, t.size .. "v" .. t.size .. " achievements", boxes["ARENA" .. t.size], 0, render)
		pg:Box(start)
	end

	local function draw()
		local start = pg.y
		pg:Line(string.format("Arena points |cffffd200%s / %s|r", J.Number(data.arenaPoints), J.Number(data.arenaCap)), GameFontHighlight)
		pg:Line(string.format("Arena season %d. Season titles (Gladiator, Duelist, Rival, Challenger, and the rest) are given only when a season ends, and this server doesn't end seasons, so they can't be earned here.", data.season), GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
		P.AchBox(pg, "pvparena-general", "Arena achievements", boxes.ARENA, 0, render)
		pg:Box(start)

		if data.arena.locked then
			start = pg.y
			pg:Line(P.LockText(data.arena.era), GameFontHighlightSmall)
			pg:Box(start)
		end
		local have = {}
		table.sort(data.teams, function (a, b) return a.size < b.size end)
		if P.View() == P.Own() then
			for _, t in ipairs(data.teams) do
				have[t.size] = true
				teamBox(t)
			end
		end
		for _, size in ipairs({ 2, 3, 5 }) do
			if not have[size] then
				start = pg.y
				pg:Line(string.format("%dv%d", size, size), GameFontNormalLarge, 0, 0.6, 0.6, 0.6)
				pg:Line(P.View() == P.Own() and "No team. An Arena Organizer in a capital city or Dalaran sells the charter." or ("Teams belong to a character; the counts below are your " .. P.NAME[P.View()] .. " characters'."), GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
				P.AchBox(pg, "pvparena-" .. size, size .. "v" .. size .. " achievements", boxes["ARENA" .. size], 0, render)
				pg:Box(start)
			end
		end
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local view = P.View()
		if not data or not boxes or boxes.view ~= view then
			pg:Status("Loading your arena record...")
			if loading then return end
			loading = true
			P.LoadPvp(function (d)
				if not d then loading = false pg:Status("Your arena record couldn't be loaded. Try again in a moment.") return end
				P.LoadBoxes(view, function (b)
					loading = false
					data, boxes = d, b or {}
					boxes.view = view
					render()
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
		data, boxes = nil, nil
		render()
	end
	panel.syncSpec = P.TabSyncSpec("arena", "arena achievement", "", function () panel.Render() end)
	panel.syncSpec.tip = function ()
		return "Gives this character the arena achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them). Nothing is taken away."
	end
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvparena", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.ShowTitleBar("pvparena", p.syncSpec)
		if p.Render then p.Render() end
	end,
	onHide = function () P.HideTitleBar("pvparena") end,
})
