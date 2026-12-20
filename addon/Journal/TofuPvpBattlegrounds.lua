-- Tofu Worldview fork: the PvP top tab's Battlegrounds sub-tab (key pvpbg; PvP silo build 1). Shared code: TofuPvp.lua. Server: PVP (battleground rows, Call to Arms), PVPA (achievement boxes), PVPM (marks), PVPY bg (Sync).
--
-- Queues like the game's own PvP window, with the same calls (3.3.5 FrameXML PVPBattlegroundFrame.lua): clicking a card selects that battleground (RequestBattlegroundInstanceInfo), and Join Battle or Join as Group queues for the selected one (JoinBattlefield(0, asGroup)).
-- Each battleground's card: the game's own picture (Interface\PVPFrame\PvpBg-*), its mark (this character and the viewed faction's account total; click opens the Currency tab), levels, win rate (the game's statistics), its achievement box, the game's description and a lore paragraph when selected; gray with the condition when locked by level or progression; green when every achievement is earned.

local J = Journal
local P = J.Pvp
local n = P.n

-- The game's battleground pictures, by battleground type (as PVPBattlegroundFrame.lua lists them).
local ART = {
	[1] = "Interface\\PVPFrame\\PvpBg-AlteracValley",
	[2] = "Interface\\PVPFrame\\PvpBg-WarsongGulch",
	[3] = "Interface\\PVPFrame\\PvpBg-ArathiBasin",
	[7] = "Interface\\PVPFrame\\PvpBg-EyeOfTheStorm",
	[9] = "Interface\\PVPFrame\\PvpBg-StrandOfTheAncients",
	[30] = "Interface\\PVPFrame\\PvpBg-IsleOfConquest",
	[32] = "Interface\\PVPFrame\\PvpRandomBg",
}

-- The achievement box of each battleground type (server box keys).
local BOX = { [1] = "AV", [2] = "WS", [3] = "AB", [7] = "EY", [9] = "SA", [30] = "IC" }

-- The mark of each battleground type (the PVP answer's currency groups).
local MARK_GROUP = { [1] = "1", [2] = "2", [3] = "3", [7] = "7", [9] = "9", [30] = "30" }

-- A paragraph of lore for each battleground (3.3.5a, written for the Journal).
local LORE = {
	[2] = "Warsong Gulch cuts through the southern edge of Ashenvale. The orcs of the Warsong clan log the forest to build their war machines, and the night elves' Silverwing Sentinels have sworn to stop them. Neither side can hold the gulch for long, so each raids the other's stronghold to carry off its banner.",
	[3] = "Arathi Basin was the breadbasket of the old kingdom of Arathor. The League of Arathor, men and women of Stromgarde's line, fight to take back its farm, lumber mill, blacksmith, mine, and stables, while the Forsaken-led Defilers mean to strip the basin bare for the Horde's war.",
	[1] = "High in the Alterac Mountains, the Frostwolf clan has lived in the valley since the orcs escaped the internment camps. When the Stormpike dwarves came to dig in its mines, war followed. Vanndar Stormpike and Drek'Thar command their armies from fortified halls at either end of the valley.",
	[7] = "Eye of the Storm floats on a shattered piece of Draenor at the heart of Netherstorm. Four towers draw power from the Twisting Nether, and whoever holds them controls the flow of that power. Between them, a flag at the center of the battleground is fought over without end.",
	[9] = "The Strand of the Ancients lies on the coast of the Dragonblight, where a titan relic waits behind five walls. One side lands its demolishers on the beach and breaks through the gates to reach the relic, while the other holds the walls with turrets and bombs. Then the two sides trade places.",
	[30] = "The Isle of Conquest lies off the coast of Icecrown. Its docks, workshop, hangar, oil refinery, and quarry give siege engines, glaive throwers, and gunships to whoever holds them. The Alliance and the Horde race to break each other's keep and cut down the commander inside.",
}

local function statistic(id)
	if not id or id == 0 or not GetStatistic then return nil end
	local ok, value = pcall(GetStatistic, id)
	if not ok or value == nil then return nil end
	return tonumber((tostring(value):gsub("[^%d]", ""))) or 0
end

-- The client's battleground list: index by battleground type, and the random and holiday entries.
local function clientList()
	local out = { byType = {} }
	if not GetNumBattlegroundTypes then return out end
	for i = 1, GetNumBattlegroundTypes() do
		local ok, name, canEnter, isHoliday, isRandom, id = pcall(GetBattlegroundInfo, i)
		if ok and name then
			local e = { index = i, name = name, canEnter = canEnter, isHoliday = isHoliday, isRandom = isRandom, id = id }
			if isRandom then out.random = e end
			if isHoliday then out.holiday = e end
			if id then out.byType[id] = e end
		end
	end
	return out
end

local function queueLines()
	local out = {}
	if not GetBattlefieldStatus then return out end
	for i = 1, MAX_BATTLEFIELD_QUEUES or 2 do
		local ok, status, mapName = pcall(GetBattlefieldStatus, i)
		if ok and status and status ~= "none" and status ~= "error" then
			if status == "queued" then
				local waited = (GetBattlefieldTimeWaited and GetBattlefieldTimeWaited(i) or 0) / 1000
				local expected = (GetBattlefieldEstimatedWaitTime and GetBattlefieldEstimatedWaitTime(i) or 0) / 1000
				table.insert(out, string.format("|cff40ff40In queue:|r %s · %s waited%s", mapName or "?", J.Duration(waited), expected > 0 and (" · about " .. J.Duration(expected) .. " expected") or ""))
			elseif status == "confirm" then
				table.insert(out, "|cffffd200Ready:|r " .. (mapName or "?") .. " · enter from the minimap icon")
			elseif status == "active" then
				table.insert(out, "|cffffd200In battle:|r " .. (mapName or "?"))
			end
		end
	end
	return out
end

local function build(panel)
	local pg = P.Page(panel)
	local data, boxes, marks, loading = nil, nil, nil, false
	local selected   -- battleground type, or "random"
	local loreOpen = {}
	local render

	local function select(e, key)
		selected = key
		if e and RequestBattlegroundInstanceInfo then RequestBattlegroundInstanceInfo(e.index) end
		render()
	end

	local function joinButtons(e, x, top, w)
		local canGroup = CanJoinBattlefieldAsGroup and CanJoinBattlefieldAsGroup()
		pg:Button("Join Battle", x + w - 236, top, 112, function () if JoinBattlefield then JoinBattlefield(0) end end, "Queue for it alone.", e and e.canEnter ~= false)
		pg:Button("Join as Group", x + w - 118, top, 118, function () if JoinBattlefield then JoinBattlefield(0, true) end end, "Queue with your party or raid.", e and e.canEnter ~= false and canGroup and true or false)
	end

	local function markLink(bg, x, top)
		for _, c in ipairs(data.currencies) do
			if c.group == MARK_GROUP[bg.type] then
				return pg:Link(P.MarkText(c.item, c.name, marks and marks[c.item], "Mark"), nil, P.OpenCurrency, P.MarkTip(c.name), { x, top, 260 })
			end
		end
	end

	local function draw()
		local w = pg.width
		local list = clientList()

		-- Call to Arms and the queue
		local start = pg.y
		local now, nextOne
		for _, c in ipairs(data.callToArms) do
			if c.active then now = c elseif not nextOne or c.seconds < nextOne.seconds then nextOne = c end
		end
		pg:Line((now and ("|cffffd200Call to Arms: " .. now.name .. "|r · " .. J.Duration(now.seconds) .. " left") or "No Call to Arms right now")
			.. (nextOne and (" · next: " .. nextOne.name .. " in " .. J.Duration(nextOne.seconds)) or ""), GameFontHighlight)
		local q = queueLines()
		pg:Line(#q > 0 and table.concat(q, "\n") or "|cff9d9d9dNot in a queue.|r", GameFontHighlightSmall)
		pg:Box(start)

		-- Random Battleground and the Call to Arms battleground: rewards and joining
		for _, entry in ipairs({ { e = list.random, key = "random" }, { e = list.holiday, key = "holiday" } }) do
			local e = entry.e
			if e then
				start = pg.y
				local isSel = selected == entry.key
				pg:Link("|cffffd200" .. e.name .. "|r", nil, function () select(e, entry.key) end, "Select it to queue.", { 0, pg.y, w - 250 })
				pg.y = pg.y - 20
				local ok, hasWin, winHonor, winArena, lossHonor, lossArena = pcall(e.isRandom and GetRandomBGHonorCurrencyBonuses or GetHolidayBGHonorCurrencyBonuses)
				if ok and winHonor then
					pg:Line(string.format("Win: %s honor%s · Loss: %s honor%s%s", J.Number(winHonor), (winArena or 0) > 0 and (", " .. winArena .. " arena points") or "",
						J.Number(lossHonor or 0), (lossArena or 0) > 0 and (", " .. lossArena .. " arena points") or "", hasWin and "" or "  |cff40ff40(first win of the day not taken yet)|r"), GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
				end
				local explain = e.isRandom and RANDOM_BATTLEGROUND_EXPLANATION or BATTLEGROUND_HOLIDAY_EXPLANATION
				if isSel and explain then pg:Line(explain, GameFontHighlightSmall, 0, 0.8, 0.8, 0.8) end
				if isSel then joinButtons(e, 0, start, w) end
				if entry.key == "holiday" or not list.holiday then
					P.AchBox(pg, "pvpbg-CTA", "Call to Arms achievements", boxes.CTA, 0, render)
				end
				pg:Box(start, { tint = isSel and { 0.6, 0.5, 0.1, 0.18 } or nil })
			end
		end

		-- the battlegrounds
		for _, bg in ipairs(data.battlegrounds) do
			start = pg.y
			local e = list.byType[bg.type]
			local level = UnitLevel and UnitLevel("player") or 80
			local lockLine
			if bg.locked then
				lockLine = P.LockText(bg.era)
			elseif bg.minLevel > 0 and level < bg.minLevel then
				lockLine = string.format("|cffff5555Opens at level %d (you are %d).|r", bg.minLevel, level)
			end
			local boxList = boxes[BOX[bg.type]] or {}
			local done, total = P.BoxCount(boxList)
			local complete = total > 0 and done >= total
			local isSel = selected == bg.type
			local nameColor = lockLine and "|cff8a8a8a" or "|cffffd200"
			pg:Link(nameColor .. bg.name .. "|r", nil, function () if not lockLine then select(e, bg.type) end end,
				lockLine and "Locked." or "Select it to see its description and queue.", { 0, pg.y, 200 })
			markLink(bg, 210, pg.y)
			local played, won = statistic(bg.played), statistic(bg.won)
			local rate = (played and played > 0) and string.format("Win rate %d%% (%d / %d)", math.floor(100 * (won or 0) / played), won or 0, played) or "No games yet"
			pg:Cell(string.format("Levels %d to %d · %s", bg.minLevel, bg.maxLevel, rate), w - 260, pg.y, 260, GameFontHighlightSmall, 0.85, 0.85, 0.85)
			pg.y = pg.y - 22
			if lockLine then pg:Line(lockLine, GameFontHighlightSmall) end
			if complete then pg:Line("|cff40ff40All achievements earned.|r", GameFontHighlightSmall) end
			P.AchBox(pg, "pvpbg-" .. bg.type, "Achievements", boxList, 0, render)
			if isSel and not lockLine then
				local _, desc = nil, nil
				if GetBattlefieldInfo then
					local ok, mapName, mapDescription = pcall(GetBattlefieldInfo)
					if ok and mapName == bg.name then desc = mapDescription end
				end
				pg:Line(desc or "|cff9d9d9dLoading the description...|r", GameFontHighlightSmall, 0, 0.95, 0.95, 0.95)
				joinButtons(e, 0, start, w)
			end
			if LORE[bg.type] then
				if loreOpen[bg.type] then pg:Line(LORE[bg.type], GameFontHighlightSmall, 0, 0.8, 0.75, 0.6) end
				pg:Link("|cffffd200" .. (loreOpen[bg.type] and "Hide the lore" or "Read the lore") .. "|r", 0, function () loreOpen[bg.type] = not loreOpen[bg.type] render() end, "The story of " .. bg.name .. ".")
			end
			local tint
			if complete then tint = { 0.1, 0.6, 0.1, 0.3 } elseif isSel then tint = { 0.6, 0.5, 0.1, 0.18 } end
			pg:Box(start, { tint = tint, art = ART[bg.type], dim = lockLine and true or false })
		end
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local view = P.View()
		if not data or not boxes or not marks or marks.team ~= view then
			pg:Status("Loading the battlegrounds...")
			if loading then return end
			loading = true
			P.LoadPvp(function (d)
				if not d then loading = false pg:Status("The battlegrounds couldn't be loaded. Try again in a moment.") return end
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
	panel.syncSpec = P.TabSyncSpec("bg", "battleground achievement and reputation",
		"Gives this character the battleground and Call to Arms achievements your other characters of this faction have earned (titles and rewards come with them), and raises each battleground reputation to your best character's standing. Nothing is taken away.",
		function () panel.Render() end)
	panel.syncSpec.tip = function ()
		return "Gives this character the battleground and Call to Arms achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them), and raises each battleground reputation to your best " .. P.NAME[P.Own()] .. " character's standing: " .. (P.Own() == "H" and "Warsong Outriders, The Defilers, and Frostwolf Clan" or "Silverwing Sentinels, The League of Arathor, and Stormpike Guard") .. ". Nothing is taken away."
	end

	local events = CreateFrame("Frame")
	for _, ev in ipairs({ "PVPQUEUE_ANYWHERE_SHOW", "UPDATE_BATTLEFIELD_STATUS", "PARTY_MEMBERS_CHANGED" }) do events:RegisterEvent(ev) end
	events:SetScript("OnEvent", function () if panel:IsVisible() and data then J.Debounce("pvpbg", 0.3, render) end end)
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then boxes, marks = nil, nil render() end end)
end

Journal.TofuTab("pvpbg", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.ShowTitleBar("pvpbg", p.syncSpec)
		if p.Render then p.Render() end
	end,
	onHide = function () P.HideTitleBar("pvpbg") end,
})
