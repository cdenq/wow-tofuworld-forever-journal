-- Tofu Worldview fork: the PvP top tab's World PvP sub-tab (key pvpworld; PvP silo build 1). Shared code: TofuPvp.lua. Server: PVP (Wintergrasp, Gurubashi Arena, world PvP zones, currencies), PVPA (achievement boxes), PVPM (marks), PVPY world (Sync).
--
-- Two sections: Objectives (Wintergrasp, the Gurubashi Arena chest, and every world PvP zone, each with its marks and tokens, what holding it gives, and its achievement box) and World Combat (duels won of fought, the World Combat achievement box, and the game's PvP statistics).
-- World objectives (towers, beacons, Halaa, Venture Bay, Silithyst) come with the PVPA answer: each one counts for the viewed faction once one of its characters captured it (core patch 0010) or turned Silithyst in.

local J = Journal
local P = J.Pvp

-- What holding each world PvP objective gives (3.3.5a, from recall), by the server's zone key.
local WORLD_GIVES = {
	WG = "Holding Wintergrasp opens the Vault of Archavon to your faction and the fortress vendors, who take Wintergrasp Marks of Honor and Stone Keeper's Shards.",
	HP = "Holding the three towers gives your faction a damage buff in Hellfire Peninsula and its dungeons; capturing them earns Marks of Honor Hold or Marks of Thrallmar.",
	ZM = "Holding both beacons lets your faction take the battle standard at Twin Spire Ruins, which opens its graveyard and gives a damage buff in Zangarmarsh and its dungeons.",
	TF = "Holding all five spirit towers gives your faction a buff in Terokkar Forest and its dungeons; Spirit Shards from Auchindoun buy gear from the tower vendors.",
	NA = "Holding Halaa opens its vendors, who take Halaa Battle Tokens and Halaa Research Tokens, and its bombing-run wyverns.",
	EP = "Each of the four towers your faction holds gives a damage buff in Eastern Plaguelands, and each one adds a reward of its own (flight path, guards, graveyard).",
	SI = "Bringing Silithyst to your faction's camp gives honor, reputation, and a damage buff in Silithus.",
	GH = "Holding Venture Bay gives your faction a buff in Grizzly Hills; Venture Coins from its quests buy goods there.",
}

-- The client's statistics: every one in the categories named and in their subcategories (at any depth), by category name; names nil = every statistics category.
local function statistics(names)
	local out = {}
	if not GetStatisticsCategoryList then return out end
	local ok, ids = pcall(GetStatisticsCategoryList)
	if not ok or type(ids) ~= "table" then return out end
	local info = {}
	for _, id in ipairs(ids) do
		local okc, name, parent = pcall(GetCategoryInfo, id)
		if okc then info[id] = { name = name, parent = parent } end
	end
	local function wanted(id)
		local depth = 0
		while id and info[id] and depth < 8 do
			if names[info[id].name] then return true end
			id, depth = info[id].parent, depth + 1
		end
		return false
	end
	for _, id in ipairs(ids) do
		if info[id] and (not names or wanted(id)) then
			local okn, count = pcall(GetCategoryNumAchievements, id)
			for i = 1, (okn and count) or 0 do
				local oka, sid, sname = pcall(GetAchievementInfo, id, i)
				if oka and sid then
					local okv, value = pcall(GetStatistic, sid)
					table.insert(out, { id = sid, name = sname or ("Statistic " .. sid), value = okv and value or "--", category = info[id].name })
				end
			end
		end
	end
	return out
end

local function number(v)
	return tonumber((tostring(v or ""):gsub("[^%d]", ""))) or 0
end

local function build(panel)
	local pg = P.Page(panel)
	local data, boxes, marks, loading = nil, nil, nil, false
	local section = "objectives"
	local render

	local function chips(group, top, x)
		local cx = x
		for _, c in ipairs(data.currencies) do
			if c.group == group then
				local short = c.name:gsub("^Wintergrasp ", ""):gsub("^Halaa ", "")
				local l = pg:Link(P.MarkText(c.item, c.name, marks and marks[c.item], short), nil, P.OpenCurrency, P.MarkTip(c.name), { cx, top, 300 })
				cx = cx + math.min(300, l.text:GetStringWidth() + 18)
			end
		end
	end

	local function zoneCard(name, key, loaded, locked, era, lines, box, boxLabel)
		local start = pg.y
		pg:Cell((locked or not loaded) and ("|cff8a8a8a" .. name .. "|r") or name, 0, pg.y, 220, GameFontNormalLarge, 1, 0.82, 0)
		chips(key, pg.y + 1, 230)
		pg.y = pg.y - 22
		if not loaded then
			pg:Line("Off on this server.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
		else
			if lines then lines() end
			if locked then pg:Line(P.LockText(era), GameFontHighlightSmall) end
		end
		if WORLD_GIVES[key] then pg:Line(WORLD_GIVES[key], GameFontHighlightSmall, 0, 0.8, 0.75, 0.6) end
		if box then pg:AchBox("pvpworld-" .. box, boxLabel or "Achievements", P.BoxEntries(boxes, box), P.View(), 0, render) end
		pg:Box(start, { tint = locked and { 0, 0, 0, 0.35 } or nil })
	end

	local function vaultText()
		local wg = data.wg or {}
		if wg.war then return "|cffff8040Vault of Archavon: closed while the battle is on.|r" end
		if wg.defender == P.Own() then return "|cff40ff40Vault of Archavon: open to your faction.|r" end
		return "|cffff5555Vault of Archavon: closed to your faction until it takes Wintergrasp.|r"
	end

	local function objectives()
		local wg = data.wg or {}
		zoneCard("Wintergrasp", "WG", wg.loaded, wg.locked, wg.era or 0, function ()
			pg:Line("Held by " .. P.FactionText(wg.defender) .. (wg.war and (". The battle is on: " .. J.Duration(wg.seconds) .. " left.") or (". Next battle in " .. J.Duration(wg.seconds) .. ".")), GameFontHighlight)
			pg:Line(vaultText(), GameFontHighlightSmall)
		end, "WG", "Wintergrasp achievements")

		local g = data.gurubashi
		zoneCard("Gurubashi Arena", "GURU", g and g.valid, g and g.locked, g and g.era or 0, function ()
			if g.chests > 0 then
				pg:Line("A chest is waiting in the arena. First to open it takes it.", GameFontHighlight, 0, 0.4, 1, 0.4)
			elseif g.running then
				pg:Line("Short John Mithril is on his way with the chest.", GameFontHighlight, 0, 1, 0.82, 0)
			else
				pg:Line("No chest right now.", GameFontHighlight, 0, 0.85, 0.85, 0.85)
			end
			pg:Line("Next run in " .. J.Duration(g.seconds) .. ". Short John Mithril brings a chest every 3 hours; it holds the Arena Master trinket.", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
		end, "GURU", "Gurubashi Arena achievements")

		local here = GetRealZoneText and GetRealZoneText() or ""
		for _, z in ipairs(data.zones) do
			zoneCard(z.name, z.key, z.loaded, z.locked, z.era, function ()
				if here == z.name and GetNumWorldStateUI then
					local shown = false
					local okn, count = pcall(GetNumWorldStateUI)
					for i = 1, (okn and count) or 0 do
						local ok, _, state, text = pcall(GetWorldStateUIInfo, i)
						if ok and state and state > 0 and text and text ~= "" then pg:Line(text, GameFontHighlight) shown = true end
					end
					if not shown then pg:Line("No objective is being fought over right now.", GameFontHighlightSmall, 0, 0.8, 0.8, 0.8) end
				else
					pg:Line("Visit the zone to see who holds it.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
				end
				local list = boxes.objectives and boxes.objectives[z.key]
				if not boxes.objectivesTracked and z.key ~= "SI" then
					pg:Line("|cff9d9d9dObjectives captured: not tracked on this server.|r", GameFontHighlightSmall)
				elseif list and #list > 0 then
					local done = 0
					for _, o in ipairs(list) do if o.done then done = done + 1 end end
					pg:Line(string.format("Objectives captured by your %s characters: %d / %d", P.NAME[P.View()], done, #list), GameFontNormalSmall, 0, 1, 0.82, 0)
					for _, o in ipairs(list) do
						local when = J.FormatDate and J.FormatDate(o.date)
						local text = o.done and ("|cff40ff40" .. o.name .. "|r  |cffa0a0a0" .. (when and ("first " .. when .. " by ") or "by ") .. o.by .. "|r") or ("|cff8a8a8a" .. o.name .. ": not captured yet|r")
						pg:Line(text, GameFontHighlightSmall, 12)
					end
				end
			end)
		end
	end

	local function combat()
		local stats = statistics({ ["Player vs. Player"] = true })
		local won, lost
		-- Duels won and Duels lost, wherever the client files them.
		for _, s in ipairs(statistics(nil)) do
			local lname = s.name:lower()
			if lname == "duels won" then won = number(s.value) elseif lname == "duels lost" then lost = number(s.value) end
		end
		local start = pg.y
		pg:Line("Duels", GameFontNormalSmall, 0, 0.7, 0.7, 0.7)
		if won or lost then
			local fought = (won or 0) + (lost or 0)
			pg:Line(string.format("%d won / %d fought", won or 0, fought), GameFontNormalHuge, 0, 1, 0.82, 0)
			pg:Bar(won or 0, math.max(1, fought), fought > 0 and (math.floor(100 * (won or 0) / fought) .. "% won") or "No duels yet", 0, 0.9, 0.7, 0.1, 380)
		else
			pg:Line("The game's duel statistics aren't there.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
		end
		pg:Box(start)

		start = pg.y
		pg:Line("World combat achievements", GameFontNormalLarge, 0, 1, 0.82, 0)
		pg:AchBox("pvpworld-COMBAT", "Achievements", P.BoxEntries(boxes, "COMBAT"), P.View(), 0, render)
		pg:Box(start)

		start = pg.y
		pg:Line("Statistics", GameFontNormalLarge, 0, 1, 0.82, 0)
		pg:Line("This character's, from the game's own statistics.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
		if #stats == 0 then pg:Line("None found.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7) end
		for _, s in ipairs(stats) do
			pg:Row({ { s.name, 0, 360 }, { tostring(s.value), 370, pg.width - 370 } }, GameFontHighlightSmall)
		end
		pg:Box(start)
	end

	local function draw()
		local w = pg.width
		pg:Button(section == "objectives" and "|cffffd200Objectives|r" or "Objectives", 0, pg.y, 110, function () section = "objectives" render() end, "Wintergrasp, the Gurubashi Arena, and the world PvP zones.")
		pg:Button(section == "combat" and "|cffffd200World Combat|r" or "World Combat", 116, pg.y, 120, function () section = "combat" render() end, "Duels, world combat achievements, and statistics.")
		pg.y = pg.y - 30
		if section == "combat" then combat() else objectives() end
		local _ = w
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local view = P.View()
		if not data or not boxes or not marks or marks.team ~= view then
			pg:Status("Loading world PvP...")
			if loading then return end
			loading = true
			P.LoadPvp(function (d)
				if not d then loading = false pg:Status("World PvP couldn't be loaded. Try again in a moment.") return end
				P.LoadBoxes(view, function (b)
					P.LoadMarks(view, function (m)
						loading = false
						data, boxes, marks = d, b or {}, m or {}
						marks.team = view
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
		data, boxes, marks = nil, nil, nil
		render()
	end
	panel.syncSpec = P.TabSyncSpec("world", "world PvP achievement", "", function () panel.Render() end)
	panel.syncSpec.tip = function ()
		return "Gives this character the Wintergrasp, Gurubashi Arena, and World Combat achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them). Nothing is taken away."
	end
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then boxes, marks = nil, nil render() end end)
end

Journal.TofuTab("pvpworld", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.OnShow("pvpworld", p)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvpworld") end,
})
