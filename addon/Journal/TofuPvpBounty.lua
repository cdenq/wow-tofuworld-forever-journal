-- Tofu Worldview fork: the PvP top tab's Bounty List sub-tab (key pvpbounty; PvP silo V2, reworked in build 1). Shared code: TofuPvp.lua. Server: PVPB (the list), PVPA (the Faction Leaders box), PVPY bounty (Sync).
--
-- Two sections. Hunters: the ganker bots of the other faction in collapsible groups by guild (map gankers, assassins), and Elites (the guild Method: not built yet). Each row: race and class icons, name, level, the average item level of what it wears, status (offline, online, or hunting in a zone), and the first kill by the viewed faction's characters (hover: the faction's kills of it and its kills of them). Killed rows are green; the rest are gray.
-- Faction Bosses: the other faction's four leaders the same way, and the Faction Leaders achievement box.
-- Kills count from the day each list was added: ganker kills from mod_forever_journal_tofu_pvp_kills, leader kills from the Bounty tab's kill table.

local J = Journal
local P = J.Pvp

local FILTERS = {
	{ key = "all", name = "All" },
	{ key = "notkilled", name = "Not killed yet" },
	{ key = "killed", name = "Killed" },
	{ key = "hunting", name = "Hunting now" },
}

local function build(panel)
	local pg = P.Page(panel)
	local list, boxes, loading = nil, nil, false
	local section, filter = "hunters", "all"
	local collapsed = {}
	local render

	local COLS = { icons = 0, name = 44, level = 200, gear = 250, status = 340, first = 0 }

	local function shown(h)
		if filter == "notkilled" then return h.kills == 0 end
		if filter == "killed" then return h.kills > 0 end
		if filter == "hunting" then return h.hunting end
		return true
	end

	local function rowTip(h)
		return function (tip)
			tip:AddLine(h.name)
			if h.kills > 0 then
				local d = P.Date(h.first)
				tip:AddLine((d and ("First killed " .. d) or "Killed") .. (h.firstBy ~= "-" and (" by " .. h.firstBy) or ""), 0.25, 1, 0.25)
			else
				tip:AddLine("None of your " .. P.NAME[P.View()] .. " characters has killed it yet.", 0.6, 0.6, 0.6)
			end
			tip:AddLine(string.format("Your %s characters killed it %d time%s; it killed them %d time%s.", P.NAME[P.View()], h.kills, h.kills == 1 and "" or "s", h.deaths, h.deaths == 1 and "" or "s"), 1, 1, 1, true)
		end
	end

	local function hunterRow(h)
		local w = pg.width
		local top = pg.y
		local killed = h.kills > 0
		local name = killed and P.ClassColored(h.name, h.class) or ("|cff8a8a8a" .. h.name .. "|r")
		local gray = killed and 1 or 0.55
		pg:Cell(P.RaceIcon(h.race, h.gender, 16) .. " " .. P.ClassIcon(h.class, 16), COLS.icons, top, 44)
		pg:Cell(name, COLS.name, top, 150, GameFontHighlight)
		pg:Cell(tostring(h.level), COLS.level, top, 44, GameFontHighlightSmall, gray, gray, gray)
		pg:Cell(h.itemLevel > 0 and ("item level " .. h.itemLevel) or "-", COLS.gear, top, 86, GameFontHighlightSmall, gray, gray, gray)
		local status = h.hunting and ("|cffff8040Hunting in " .. h.zone .. "|r") or (h.online and ("|cffe8e2d6Online in " .. h.zone .. "|r") or "|cff7a7a7aOffline|r")
		pg:Cell(status, COLS.status, top, w - COLS.status - 90, GameFontHighlightSmall)
		pg:Link(killed and (P.Date(h.first) or "Killed") or "|cff7a7a7a-|r", nil, nil, rowTip(h), { w - 80, top, 80 })
		pg.y = top - 20
		if killed then
			local t = pg:Texture("Interface\\Buttons\\WHITE8X8", -4, top + 2, w + 8, 20)
			t:SetVertexColor(0.1, 0.6, 0.1)
			t:SetAlpha(0.25)
			t:SetDrawLayer("BACKGROUND")
		end
	end

	local function header(key, title, guild, done, total)
		local w = pg.width
		local open = not collapsed[key]
		pg:Link((open and "- " or "+ ") .. "|cffffd200" .. title .. "|r" .. (guild and ("  |cffc9b88f<" .. guild .. ">|r") or ""), nil, function () collapsed[key] = open render() end,
			open and "Collapse this group." or "Expand this group.", { 0, pg.y, w - 200 })
		if total then
			pg:Cell(string.format("Killed %d / %d", done, total), w - 190, pg.y, 80, GameFontHighlightSmall, 0.85, 0.85, 0.85)
			pg:Bar(done, math.max(1, total), "", w - 104, done >= total and total > 0 and 0.25 or 0.9, done >= total and total > 0 and 1 or 0.7, 0.1, 100, pg.y - 1)
		end
		pg.y = pg.y - 22
		return open
	end

	local function columnHeads()
		local w = pg.width
		pg:Row({ { "", COLS.icons, 40 }, { "Name", COLS.name, 150 }, { "Level", COLS.level, 44 }, { "Gear", COLS.gear, 86 }, { "Status", COLS.status, w - COLS.status - 90 }, { "First kill", w - 80, 80 } }, GameFontNormalSmall, 0.7, 0.7, 0.7)
	end

	local function hunters()
		local enemy = P.View() == "H" and "A" or "H"
		pg:Line("Showing the " .. P.FactionText(enemy) .. " gankers, the ones your " .. P.FactionText(P.View()) .. " characters hunt.", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
		if not list.on then pg:Line("Gankers are off on this server right now.", GameFontHighlight, 0, 1, 0.5, 0.2) end
		local fx = 0
		for _, f in ipairs(FILTERS) do
			local l = pg:Link((f.key == filter and "|cffffd200" or "|cff9d9d9d") .. f.name .. "|r", nil, function () filter = f.key render() end, "Show " .. f.name:lower() .. ".", { fx, pg.y, 140 })
			fx = fx + l.text:GetStringWidth() + 16
		end
		pg.y = pg.y - 20
		for _, g in ipairs({ { tier = "M", title = "Map gankers", default = "Clanker Gankers" }, { tier = "A", title = "Assassins", default = "The Dark Brotherhood" } }) do
			local start = pg.y
			local rows, done, total = {}, 0, 0
			for _, h in ipairs(list.hunters) do
				if h.tier == g.tier then
					total = total + 1
					if h.kills > 0 then done = done + 1 end
					if shown(h) then table.insert(rows, h) end
				end
			end
			if header(g.tier, g.title, list.guilds[g.tier] or g.default, done, total) then
				table.sort(rows, function (a, b)
					if a.hunting ~= b.hunting then return a.hunting end
					if a.online ~= b.online then return a.online end
					if a.level ~= b.level then return a.level > b.level end
					return a.name < b.name
				end)
				if #rows == 0 then
					pg:Line(total == 0 and "None." or "None match the filter.", GameFontHighlightSmall, 8, 0.7, 0.7, 0.7)
				else
					columnHeads()
					for _, h in ipairs(rows) do hunterRow(h) end
				end
			end
			pg:Box(start)
		end

		local start = pg.y
		if header("E", "Elites", "Method") then
			pg:Line("|cffffd200Coming soon.|r The best-geared hunters on the server, some alone and some in groups that always hunt together.", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
			local half = math.floor((pg.width - 10) / 2)
			local top = pg.y
			pg:Cell("|cffffd200Solo elites|r\nNot built yet.", 8, top, half - 16, GameFontHighlightSmall, 0.7, 0.7, 0.7)
			pg:Cell("|cffffd200Elite groups|r\nOne box per group. Not built yet.", half + 18, top, half - 16, GameFontHighlightSmall, 0.7, 0.7, 0.7)
			pg.y = top - 36
		end
		pg:Box(start)
	end

	local function bosses()
		local enemy = P.View() == "H" and "A" or "H"
		local start = pg.y
		local done = 0
		for _, l in ipairs(list.leaders) do if l.killed then done = done + 1 end end
		if header("L", P.NAME[enemy] .. " leaders", nil, done, #list.leaders) then
			local w = pg.width
			pg:Row({ { "Leader", 0, 220 }, { "Where", 230, 200 }, { "First kill", w - 80, 80 } }, GameFontNormalSmall, 0.7, 0.7, 0.7)
			for _, l in ipairs(list.leaders) do
				local top = pg.y
				pg:Cell(l.killed and ("|cffffd200" .. l.name .. "|r") or ("|cff8a8a8a" .. l.name .. "|r"), 0, top, 220, GameFontHighlight)
				pg:Cell(l.city, 230, top, 200, GameFontHighlightSmall, 0.8, 0.75, 0.6)
				pg:Link(l.killed and (P.Date(l.first) or "Killed") or "|cff7a7a7a-|r", nil, nil, function (tip)
					tip:AddLine(l.name)
					if l.killed then
						local d = P.Date(l.first)
						tip:AddLine((d and ("First killed " .. d) or "Killed") .. (l.firstBy ~= "-" and (" by " .. l.firstBy) or ""), 0.25, 1, 0.25)
					else
						tip:AddLine("None of your " .. P.NAME[P.View()] .. " characters has killed this leader since the Bounty tab was added.", 0.6, 0.6, 0.6, true)
					end
				end, { w - 80, top, 80 })
				pg.y = top - 20
				if l.killed then
					local t = pg:Texture("Interface\\Buttons\\WHITE8X8", -4, top + 2, w + 8, 20)
					t:SetVertexColor(0.1, 0.6, 0.1)
					t:SetAlpha(0.25)
					t:SetDrawLayer("BACKGROUND")
				end
			end
		end
		pg:Box(start)

		start = pg.y
		pg:Line("Faction leader achievements", GameFontNormalLarge, 0, 1, 0.82, 0)
		pg:AchBox("pvpbounty-LEADERS", "Achievements", P.BoxEntries(boxes, "LEADERS"), P.View(), 0, render)
		pg:Box(start)
	end

	local function draw()
		pg:Button(section == "hunters" and "|cffffd200Hunters|r" or "Hunters", 0, pg.y, 100, function () section = "hunters" render() end, "The ganker bots.")
		pg:Button(section == "bosses" and "|cffffd200Faction Bosses|r" or "Faction Bosses", 106, pg.y, 130, function () section = "bosses" render() end, "The other faction's leaders.")
		pg.y = pg.y - 30
		if section == "bosses" then bosses() else hunters() end
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local view = P.View()
		if not list or list.team ~= view or not boxes then
			pg:Status("Loading the Bounty List...")
			if loading then return end
			loading = true
			P.LoadBounty(view, function (b)
				if not b then loading = false pg:Status("The Bounty List couldn't be loaded. Try again in a moment.") return end
				P.LoadBoxes(view, function (x)
					loading = false
					list, boxes = b, x or {}
					list.team = view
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
		list, boxes = nil, nil
		render()
	end
	panel.syncSpec = P.TabSyncSpec("bounty", "faction leader achievement", "", function () panel.Render() end)
	panel.syncSpec.tip = function ()
		return "Gives this character the faction leader achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles, mounts, and rewards come with them). Kills themselves stay with each character. Nothing is taken away."
	end
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvpbounty", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.OnShow("pvpbounty", p)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvpbounty") end,
})
