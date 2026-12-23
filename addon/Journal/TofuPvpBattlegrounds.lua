-- Tofu Worldview fork: the PvP top tab's Battlegrounds sub-tab (key pvpbg; PvP silo build 1, Battlegrounds rework 2026-12-21). Shared code: TofuPvp.lua. Server: PVP (battleground rows, group sizes, Call to Arms), PVPA (achievement boxes), PVPM (marks), PVPG (the figures of Results by Battleground, by P.LoadFigures), PVPY bg (Sync).
--
-- From the top: the Sync row (core's J.CreateSyncBar), the queue, the general achievements, then two columns of cards. Row 1: this week's Call to Arms battleground (its own card, titled "Call to Arms: <name>", with a "?" for the time left and the next one) and Random Battleground. Then Warsong Gulch, Arathi Basin, Alterac Valley, Eye of the Storm, Strand of the Ancients, and Isle of Conquest, less the Call to Arms one, and last Wintergrasp (P.WintergraspCard, over its zone map).
-- A battleground card: the game's picture behind it at one brightness, levels, its mark, the game's description, Join and Group Join, its achievement box (core's, by P.BoxView), and its lore behind a link. The Call to Arms and Random cards add the game's win and loss rewards as icons and "First-win-of-the-day Bonus available." from their own client call.
-- Results by Battleground, the last section: one card per battleground with the view's win rate and statistics (P.Figure), and the figures of all battlegrounds at the right of the heading. No statistic is on the cards above. Another character's figures are as of its last save.
-- Queueing uses the stock window's calls (3.3.5 FrameXML PVPBattlegroundFrame.lua): RequestBattlegroundInstanceInfo(index) selects a battleground, and once the list arrives (PVPQUEUE_ANYWHERE_SHOW) JoinBattlefield(0, asGroup) queues for it. Group Join refuses a party or raid larger than the battleground's group size (the server's Q rows, BattlemasterList.dbc), which the core also refuses.
-- The descriptions are the stock window's, kept here (DESCRIPTIONS); the reward amounts are the game's times the server's Rate.Honor (the S row), as the server pays them.

local J = Journal
local P = J.Pvp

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

-- The stock window's description of each battleground (3.3.5a client text, as the game's Battlegrounds window shows it; Chris's screenshots, 2026-12-21). Isle of Conquest's is still to be added.
local DESCRIPTIONS = {
	[2] = "A valley bordering Ashenvale Forest and the Barrens, Warsong Gulch hosts a constant battle between the Horde and the Alliance.\n\nOrcs use their Warsong Mill to cut lumber reaped from Ashenvale, provoking the night elves of Silverwing Hold.\n\nEager to aid their allies, members of every race in Azeroth rush to the Gulch to lend sword, or spell, to the conflict.",
	[3] = "The Arathi Basin is one of the main staging points of war between the humans and the Forsaken in Azeroth.\n\nThe Defiler's elite troopers seek to sever the vital connection between the humans and their dwarven allies to the south.\n\nMeanwhile, the League of Arathor seek to reclaim lost lands for their benefactors in Stormwind.",
	[1] = "Hidden within the Alterac Mountains, Alterac Valley is the home of Thrall's own clan of orcs, the Frostwolves.\n\nThe Stormpike dwarves have established a foothold in the valley and seek to plumb its depths for riches and links to their ancestral past.\n\nThe territorial Frostwolves, unwilling to suffer the dwarven incursion, have rallied an army... an army eager for righteous slaughter.",
	[7] = "Hovering high above the ravaged landscape of Netherstorm is the island known as the Eye of the Storm.\n\nThis battlefield is coveted by the blood elves for its rich energy deposits.\n\nThe draenei seek to claim it due to its proximity to the naaru's mysterious vessel, Tempest Keep.",
	[9] = "To the south of Dragonblight lies the resting place of a legendary Titan artifact, known by the Alliance and Horde to possess critical information regarding the Titans and their methods.\n\nPrepare yourself for battle, for fate cannot determine success upon this Strand of the Ancients.",
}

-- The Call to Arms text (the client's BATTLEGROUND_HOLIDAY_EXPLANATION, with this copy when the client lacks it).
local CTA_TEXT = "Your urgent assistance is needed to combat our foes! Completing this Battleground will earn you extra rewards."

-- A paragraph of lore for each battleground (3.3.5a, written for the Journal).
local LORE = {
	[2] = "Warsong Gulch cuts through the southern edge of Ashenvale. The orcs of the Warsong clan log the forest to build their war machines, and the night elves' Silverwing Sentinels have sworn to stop them. Neither side can hold the gulch for long, so each raids the other's stronghold to carry off its banner.",
	[3] = "Arathi Basin was the breadbasket of the old kingdom of Arathor. The League of Arathor, men and women of Stromgarde's line, fight to take back its farm, lumber mill, blacksmith, mine, and stables, while the Forsaken-led Defilers mean to strip the basin bare for the Horde's war.",
	[1] = "High in the Alterac Mountains, the Frostwolf clan has lived in the valley since the orcs escaped the internment camps. When the Stormpike dwarves came to dig in its mines, war followed. Vanndar Stormpike and Drek'Thar command their armies from fortified halls at either end of the valley.",
	[7] = "Eye of the Storm floats on a shattered piece of Draenor at the heart of Netherstorm. Four towers draw power from the Twisting Nether, and whoever holds them controls the flow of that power. Between them, a flag at the center of the battleground is fought over without end.",
	[9] = "The Strand of the Ancients lies on the coast of the Dragonblight, where a titan relic waits behind five walls. One side lands its demolishers on the beach and breaks through the gates to reach the relic, while the other holds the walls with turrets and bombs. Then the two sides trade places.",
	[30] = "The Isle of Conquest lies off the coast of Icecrown. Its docks, workshop, hangar, oil refinery, and quarry give siege engines, glaive throwers, and gunships to whoever holds them. The Alliance and the Horde race to break each other's keep and cut down the commander inside.",
}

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

-- The stock window's crop of a picture (PVPBattlegroundFrame.xml and BattlefieldFrame.xml: 0.6504 of the texture's width, 0.9414 of its height, shown 333 x 241), and one brightness for every card.
local ART_W, ART_H, ART_RATIO = 0.6504, 0.9414, 333 / 241
local ART_SHADE = 0.42

-- The battlegrounds after the first row, in the stock order; 32 is Random Battleground.
local ORDER = { 2, 3, 1, 7, 9, 30 }
local RANDOM = 32
local GAP = 14

local REWARD_ROWS = {
	{ label = "Win", tint = { 0.12, 0.3, 0.1 } },
	{ label = "Loss", tint = { 0.35, 0.1, 0.08 } },
}

-- Members of the player's party or raid, the player included (1 alone).
local function groupSize()
	local raid = GetNumRaidMembers and GetNumRaidMembers() or 0
	if raid > 0 then return raid end
	return (GetNumPartyMembers and GetNumPartyMembers() or 0) + 1
end

-- Results by Battleground: each battleground's statistics after its win rate (label, the game's statistic, hover text). Its played and won statistics come with its B row. Isle of Conquest has no death count in the game. "On Players" follows Killing Blows and counts only the players among them.
local KILLS = "Honorable kills made in %s."
local BLOWS = "Killing blows in %s. The game counts every kill here, NPCs too, not only players; On Players counts those alone."
local DEATHS = "Deaths in %s."
local PLAYER_BLOWS = "Players killed by your own hand in %s, bots included. " .. P.OWN_SINCE
local FIGURES = {
	[2] = { { "Honorable Kills", 1115, KILLS }, { "Killing Blows", 1497, BLOWS }, { "On Players", P.OwnBattlegroundBlows(2), PLAYER_BLOWS }, { "Deaths", 56, DEATHS }, { "Flags Captured", 395, "Flags captured in %s." }, { "Flags Returned", 586, "Flags returned in %s." } },
	[3] = { { "Honorable Kills", 1114, KILLS }, { "Killing Blows", 1496, BLOWS }, { "On Players", P.OwnBattlegroundBlows(3), PLAYER_BLOWS }, { "Deaths", 59, DEATHS } },
	[1] = { { "Honorable Kills", 1113, KILLS }, { "Killing Blows", 1495, BLOWS }, { "On Players", P.OwnBattlegroundBlows(1), PLAYER_BLOWS }, { "Deaths", 57, DEATHS }, { "Towers Captured", 394, "Towers captured in %s." }, { "Towers Defended", 393, "Towers defended in %s." } },
	[7] = { { "Honorable Kills", 1112, KILLS }, { "Killing Blows", 1498, BLOWS }, { "On Players", P.OwnBattlegroundBlows(7), PLAYER_BLOWS }, { "Deaths", 1106, DEATHS }, { "Flags Captured", 585, "Flags captured in %s." } },
	[9] = { { "Honorable Kills", 1486, KILLS }, { "Killing Blows", 1499, BLOWS }, { "On Players", P.OwnBattlegroundBlows(9), PLAYER_BLOWS }, { "Deaths", 1500, DEATHS } },
	[30] = { { "Honorable Kills", 4779, KILLS }, { "Killing Blows", 4777, BLOWS }, { "On Players", P.OwnBattlegroundBlows(30), PLAYER_BLOWS } },
}
-- The figures of all battlegrounds: played, won, honorable kills, killing blows.
local ALL_PLAYED, ALL_WON, ALL_KILLS, ALL_BLOWS = 839, 840, 382, 1491
local BAND_HEIGHT, FIGURE_HEIGHT, VALUE_WIDTH = 44, 15, 46
local NONE = "|cff9d9d9d-|r"

local function build(panel)
	local pg = P.Page(panel)
	local data, boxes, marks, loading = nil, nil, nil, false
	local figures, figuresLoading, figuresFailed = nil, false, false
	local rightAligned = {}           -- the pooled texts a draw set to the right, set back before the next one
	local render
	local loreOpen = {}
	local answered                    -- the last index whose list arrived
	local inFlight = false            -- a list asked for and not yet in
	local pending                     -- a Join waiting for its battleground's list: { index, group, asked }
	local asked

	local function request(index)
		if not RequestBattlegroundInstanceInfo then return end
		asked, inFlight = index, true
		RequestBattlegroundInstanceInfo(index)
	end

	-- A list arrived (PVPQUEUE_ANYWHERE_SHOW): it is the one asked for, and a waiting Join can go.
	local function onList()
		answered = asked or answered
		inFlight = false
		if not pending then return end
		if not pending.asked then
			pending.asked = true
			request(pending.index)
			return
		end
		local p = pending
		pending = nil
		if JoinBattlefield then JoinBattlefield(0, p.group or nil) end
	end

	-- Asks for one list, so the reward amounts and first wins are current (every list carries both bonuses).
	local function refreshRewards()
		if inFlight or pending or not GetNumBattlegroundTypes or GetNumBattlegroundTypes() == 0 then return end
		request(1)
	end

	-- Joins a battleground: at once when its list is the last one in, else after asking for it.
	local function join(e, group)
		if not e or not JoinBattlefield then return end
		if answered == e.index and not pending then
			JoinBattlefield(0, group or nil)
			return
		end
		pending = { index = e.index, group = group }
		if not inFlight and RequestBattlegroundInstanceInfo then
			pending.asked = true
			request(e.index)
		end
	end

	local function maxGroupOf(id)
		return data and data.maxGroup[id]
	end

	local function joinButtons(e, id, x, cw, enabled)
		local top = pg.y
		local name = e and e.name or "it"
		pg:Button("Join", x, top, 100, function () join(e, false) end, "Queue for " .. name .. " alone.", enabled)
		local size, max = groupSize(), maxGroupOf(id)
		local canGroup = CanJoinBattlefieldAsGroup and CanJoinBattlefieldAsGroup()
		local tip
		if size <= 1 then
			tip = "Join with your party or raid. You're not in a group."
		elseif max and size > max then
			tip = string.format("|cffff5555Your group has %d players; %s allows %d.|r", size, name, max)
		elseif not canGroup then
			tip = "Only the party or raid leader can join as a group."
		else
			tip = "Queue for " .. name .. " with your party or raid" .. (max and (", up to " .. max .. " players.") or ".")
		end
		pg:Button("Group Join", x + 106, top, 110, function ()
			local s, m = groupSize(), maxGroupOf(id)
			if m and s > m then
				J.Print(string.format("|cffff5555Your group has %d players; %s allows %d. Make the group smaller to join together.|r", s, name, m))
				return
			end
			join(e, true)
		end, tip, enabled and size > 1 and canGroup and true or false)
		pg.y = top - 26
	end

	local function markLink(bg, x, cw)
		for _, c in ipairs(data.currencies) do
			if c.group == MARK_GROUP[bg.type] then
				return pg:Link(P.MarkText(c.item, c.name, marks and marks[c.item], "Mark"), x, P.OpenCurrency, P.MarkTip(c.name), { x, pg.y, cw })
			end
		end
	end

	-- The win and loss rewards as the stock window draws them (icons and amounts), and the first win of the day.
	local function rewards(x, cw, isRandom)
		local fn = isRandom and GetRandomBGHonorCurrencyBonuses or GetHolidayBGHonorCurrencyBonuses
		if not fn then return end
		local ok, hasWin, winHonor, winArena, lossHonor, lossArena = pcall(fn)
		if not ok or winHonor == nil then return end
		local honorIcon = "Interface\\PVPFrame\\PVP-Currency-" .. ((UnitFactionGroup and UnitFactionGroup("player")) or "Alliance")
		local rate = data.honorRate or 1
		for i, row in ipairs(REWARD_ROWS) do
			-- the server multiplies honor by Rate.Honor (Player::RewardHonor, cut to a whole number); arena points are paid as shown
			local honor, arena = math.floor((i == 1 and winHonor or lossHonor or 0) * rate), i == 1 and winArena or lossArena
			local top = pg.y
			pg:Texture("Interface\\Buttons\\WHITE8X8", x, top, cw, 24, nil, row.tint[1], row.tint[2], row.tint[3])
			pg:Cell(row.label, x + 10, top - 6, 50, GameFontHighlight)
			local ax = x + 70
			if (honor or 0) > 0 then
				pg:Texture(honorIcon, ax, top - 1, 22, 22)
				pg:Cell(J.Number(honor), ax + 26, top - 6, 70, GameFontHighlight)
				ax = ax + 110
			end
			if (arena or 0) > 0 then
				pg:Texture("Interface\\PVPFrame\\PVP-ArenaPoints-Icon", ax, top - 1, 22, 22)
				pg:Cell(J.Number(arena), ax + 26, top - 6, 60, GameFontHighlight)
			end
			pg.y = top - 26
		end
		if not hasWin then pg:Line("|cff40ff40First-win-of-the-day Bonus available.|r", GameFontHighlightSmall, x, nil, nil, nil, cw) end
	end

	-- the "?" on the Call to Arms card: the time left and the next one
	local function ctaHelp(x, top)
		local now, nextOne
		for _, c in ipairs(data.callToArms) do
			if c.active then now = c elseif not nextOne or c.seconds < nextOne.seconds then nextOne = c end
		end
		pg:Link("|cffffd200(?)|r", nil, nil, function (tip)
			tip:AddLine("Call to Arms")
			if now then tip:AddLine(now.name .. ": " .. J.Duration(now.seconds) .. " left.", 1, 1, 1) end
			if nextOne then tip:AddLine("Next: " .. nextOne.name .. " in " .. J.Duration(nextOne.seconds) .. ".", 1, 1, 1) end
			tip:AddLine("A win here pays extra honor, and its own first win of the day.", 0.8, 0.8, 0.8, true)
		end, { x, top, 30 })
	end

	-- A battleground card (bg: the server's B row; e: the client's entry; cta: this week's Call to Arms). Returns its lowest line.
	local function bgCard(bg, e, cta, x, cw, top)
		pg.y = top
		local level = UnitLevel and UnitLevel("player") or 80
		local lockLine
		if bg.locked then
			lockLine = P.LockText(bg.era)
		elseif bg.minLevel > 0 and level < bg.minLevel then
			lockLine = string.format("|cffff5555Opens at level %d (you are %d).|r", bg.minLevel, level)
		end
		local title = (cta and "Call to Arms: " or "") .. bg.name
		local tw, fs = pg:Cell("|cffffd200" .. title .. "|r", x, pg.y, cw - 36, GameFontNormalLarge)
		if cta then ctaHelp(x + math.min(cw - 30, (fs:GetStringWidth() or 0) + 6), pg.y) end
		pg.y = pg.y - tw - 4
		pg:Cell(string.format("Levels %d to %d", bg.minLevel, bg.maxLevel), x, pg.y, cw, GameFontHighlightSmall, 0.85, 0.85, 0.85)
		pg.y = pg.y - 18
		if markLink(bg, x, cw) then pg.y = pg.y - 18 end
		if lockLine then pg:Line(lockLine, GameFontHighlightSmall, x, nil, nil, nil, cw) end
		if cta then pg:Line(BATTLEGROUND_HOLIDAY_EXPLANATION or CTA_TEXT, GameFontHighlightSmall, x, 1, 0.82, 0, cw) end
		if DESCRIPTIONS[bg.type] then pg:Line(DESCRIPTIONS[bg.type], GameFontHighlightSmall, x, 0.95, 0.95, 0.95, cw) end
		pg.y = pg.y - 2
		if cta then rewards(x, cw, false) end
		joinButtons(e, bg.type, x, cw, e and e.canEnter ~= false and not lockLine)
		local box = pg:AchBox("pvpbg-" .. bg.type, "Achievements", boxes.entries(BOX[bg.type]), boxes.view, x, render, cw)
		local done, total = box:GetCounts()
		if total > 0 and done >= total then pg:Line("|cff40ff40All achievements earned.|r", GameFontHighlightSmall, x, nil, nil, nil, cw) end
		if LORE[bg.type] then
			if loreOpen[bg.type] then pg:Line(LORE[bg.type], GameFontHighlightSmall, x, 0.8, 0.75, 0.6, cw) end
			pg:Link("|cffffd200" .. (loreOpen[bg.type] and "Hide the lore" or "Read the lore") .. "|r", x, function () loreOpen[bg.type] = not loreOpen[bg.type] render() end, "The story of " .. bg.name .. ".", { x, pg.y, cw })
			pg.y = pg.y - 18
		end
		return pg.y, total > 0 and done >= total
	end

	local function randomCard(e, x, cw, top)
		pg.y = top
		local tw = pg:Cell("|cffffd200" .. (e.name or "Random Battleground") .. "|r", x, pg.y, cw, GameFontNormalLarge)
		pg.y = pg.y - tw - 4
		pg:Line(RANDOM_BATTLEGROUND_EXPLANATION or "Join a random battleground.", GameFontHighlightSmall, x, 0.95, 0.95, 0.95, cw)
		pg.y = pg.y - 2
		rewards(x, cw, true)
		joinButtons(e, RANDOM, x, cw, e.canEnter ~= false)
		pg:AchBox("pvpbg-CTA", "Call to Arms Achievements", boxes.entries("CTA"), boxes.view, x, render, cw)
		return pg.y, false
	end

	-- Fits a card's picture: the stock crop, cut to the card's shape, one brightness.
	local function fitArt(f, art, w, h)
		if not art or not f.art then return end
		local ratio = w / math.max(1, h)
		if ratio > ART_RATIO then
			f.art:SetTexCoord(0, ART_W, 0, ART_H * ART_RATIO / ratio)
		else
			f.art:SetTexCoord(0, ART_W * ratio / ART_RATIO, 0, ART_H)
		end
		f.art:SetVertexColor(ART_SHADE, ART_SHADE, ART_SHADE)
	end

	-- "56% (22 / 39)" of a won and a played statistic in a view, or a dash without a game.
	local function rate(won, played, v)
		local games, wins = P.Figure(figures, played, v), P.Figure(figures, won, v)
		if games <= 0 then return NONE end
		return string.format("%d%% (%d / %d)", math.floor(100 * wins / games), wins, games)
	end

	-- A statistic in a view: a dash while the view has no game there (played), 0 once it has.
	local function figure(id, played, v)
		local value = P.Figure(figures, id, v)
		if value <= 0 and P.Figure(figures, played, v) <= 0 then return NONE end
		return J.Number(value)
	end

	-- The hover of a figure: what it counts, and on the account view each faction's part (text(view) gives it).
	local function figureTip(title, what, v, text)
		return function (tip)
			tip:AddLine(title)
			tip:AddLine(what, 1, 1, 1, true)
			if v ~= "E" then return end
			for _, f in ipairs({ "H", "A" }) do tip:AddLine(P.FactionText(f) .. "  " .. text(f), 1, 1, 1) end
		end
	end

	-- Results by Battleground, under every queue card.
	local function results(byType)
		local start = pg.y
		local v = J.ViewFor("pvpbg")
		local top = pg.y
		pg:Cell("Results by Battleground", 0, top, 260, GameFontNormalLarge, 1, 0.82, 0)
		if not figures then
			pg.y = top - 24
			pg:Line(figuresFailed and "The results couldn't be loaded. Open this page again in a moment." or "Loading the results...", GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
			pg:Box(start)
			return
		end

		-- all battlegrounds, from the right edge of the heading's line leftward
		local right = pg.width
		local function total(label, what, text)
			local l = pg:Link("|cffccbf99" .. label .. "|r  " .. text(v), nil, nil, figureTip(label, what, v, text), { 0, top - 3, 260 })
			right = right - l:GetWidth()
			l:ClearAllPoints()
			l:SetPoint("TOPLEFT", pg.content, "TOPLEFT", right, top - 3)
			right = right - 16
		end
		total("Killing Blows", BLOWS:format("all battlegrounds"), function (view) return figure(ALL_BLOWS, ALL_PLAYED, view) end)
		total("Honorable Kills", KILLS:format("all battlegrounds"), function (view) return figure(ALL_KILLS, ALL_PLAYED, view) end)
		total("All Battlegrounds", "Battlegrounds won of battlegrounds played.", function (view) return rate(ALL_WON, ALL_PLAYED, view) end)

		-- a card per battleground in one row; a card reaches 6 past its text on both sides
		local list, most = {}, 0
		for _, t in ipairs(ORDER) do
			if byType[t] then
				table.insert(list, byType[t])
				most = math.max(most, #FIGURES[t])
			end
		end
		local gap = 18
		local w = math.floor((pg.width - 12 - gap * (#list - 1)) / math.max(1, #list))
		top = top - 32
		local bandW = w + 6
		-- a band from the middle of the picture's stock crop
		local bandH = ART_H * ART_RATIO * BAND_HEIGHT / bandW
		local coords = { 0, ART_W, (ART_H - bandH) / 2, (ART_H + bandH) / 2 }
		local nameTop, nameH = top - BAND_HEIGHT - 2, 0
		for i, bg in ipairs(list) do
			local x = 6 + (i - 1) * (w + gap)
			pg:Texture(ART[bg.type], x - 3, top + 3, bandW, BAND_HEIGHT, coords)
			nameH = math.max(nameH, (pg:Cell(bg.name, x, nameTop, w, GameFontNormalSmall, 1, 0.82, 0)))
		end
		local rateTop = nameTop - nameH - 3
		local bottom = rateTop - 18 - most * FIGURE_HEIGHT
		for i, bg in ipairs(list) do
			local x = 6 + (i - 1) * (w + gap)
			local function winRate(view) return rate(bg.won, bg.played, view) end
			pg:Link(winRate(v), nil, nil, figureTip(bg.name .. ", Win Rate", "Games won of games played in " .. bg.name .. ".", v, winRate), { x, rateTop, w })
			for k, f in ipairs(FIGURES[bg.type]) do
				local y = rateTop - 18 - (k - 1) * FIGURE_HEIGHT
				local function value(view) return figure(f[2], bg.played, view) end
				pg:Cell(f[1], x, y, w, GameFontHighlightSmall, 0.8, 0.75, 0.6)
				local _, fs = pg:Cell(value(v), x + w - VALUE_WIDTH, y, VALUE_WIDTH, GameFontHighlightSmall)
				fs:SetJustifyH("RIGHT")
				table.insert(rightAligned, fs)
				local l = pg:Link("", nil, nil, figureTip(bg.name .. ", " .. f[1], f[3]:format(bg.name), v, value), { x, y, w })
				l:SetWidth(w)
				l:SetHeight(FIGURE_HEIGHT)
			end
			pg.y = bottom
			pg:Card(top, x, w)
		end
		pg.y = bottom - 8
		pg:Box(start)
	end

	-- Asks for the figures (PVPG); the queue cards don't wait for them. The ones on screen stay until the new ones come.
	local function loadFigures()
		if figuresLoading then return end
		figuresLoading = true
		P.LoadFigures(function (f)
			figuresLoading = false
			figures = f or figures
			figuresFailed = not figures
			if panel:IsVisible() then render() end
		end)
	end

	local function draw()
		local w = pg.width
		local list = clientList()
		-- the queue
		local start = pg.y
		local q = P.QueueLines()
		pg:Line(#q > 0 and table.concat(q, "\n") or "|cff9d9d9dNot in a queue.|r", GameFontHighlightSmall)
		pg:Box(start)

		-- the achievements of no single battleground
		start = pg.y
		pg:AchBox("pvpbg-ANYBG", "General Battleground Achievements", boxes.entries("ANYBG"), boxes.view, 0, render)
		if pg.y ~= start then pg:Box(start) end

		-- the cards: row 1 Call to Arms and Random, then the stock order without the Call to Arms one
		local byType = {}
		for _, bg in ipairs(data.battlegrounds) do byType[bg.type] = bg end
		local ctaType = list.holiday and list.holiday.id
		if not (ctaType and byType[ctaType]) then
			ctaType = nil
			for _, c in ipairs(data.callToArms) do
				if c.active then
					for _, bg in ipairs(data.battlegrounds) do
						if c.name:find(bg.name, 1, true) then ctaType = bg.type end
					end
				end
			end
		end
		local cards = {}
		if ctaType then table.insert(cards, { kind = "bg", type = ctaType, cta = true }) end
		if list.random then table.insert(cards, { kind = "random" }) end
		for _, t in ipairs(ORDER) do
			if t ~= ctaType and byType[t] then table.insert(cards, { kind = "bg", type = t }) end
		end
		if data.wg then table.insert(cards, { kind = "wg" }) end

		local cw = math.floor((w - GAP) / 2)
		for i = 1, #cards, 2 do
			local top = pg.y
			local frames, bottom = {}, top
			for j = 0, 1 do
				local c = cards[i + j]
				if c then
					local x = j * (cw + GAP)
					local low, complete
					if c.kind == "random" then
						low, complete = randomCard(list.random, x, cw, top)
					elseif c.kind == "wg" then
						pg.y = top
						complete = P.WintergraspCard(pg, x, cw, data, marks, boxes, render, figures, J.ViewFor("pvpbg"))
						low = pg.y
					else
						low, complete = bgCard(byType[c.type], list.byType[c.type], c.cta, x, cw, top)
					end
					bottom = math.min(bottom, low)
					table.insert(frames, { x = x, art = ART[c.kind == "random" and RANDOM or c.type or 0], complete = complete, cta = c.cta, wg = c.kind == "wg" })
				end
			end
			pg.y = bottom
			for _, fr in ipairs(frames) do
				local tint
				if fr.wg then tint = nil elseif fr.complete then tint = { 0.1, 0.6, 0.1, 0.25 } elseif fr.cta then tint = { 0.6, 0.5, 0.1, 0.15 } end
				local f = pg:Card(top, fr.x, cw, { tint = tint, art = fr.art })
				fitArt(f, fr.art, cw + 6, top - bottom)
				-- Wintergrasp's picture is its zone map, which also shows the green of a finished card
				if fr.wg then pg:Map(f, P.WINTERGRASP_MAP, cw + 12, top - bottom + 6, fr.complete) end
			end
			pg.y = bottom - 20
		end
		results(byType)
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local view, boxView = P.View(), P.BoxView("pvpbg")
		if not figures and not figuresFailed then loadFigures() end
		if not data or not boxes or not marks or marks.team ~= view or boxes.view ~= boxView then
			pg:Status("Loading the battlegrounds...")
			if loading then return end
			loading = true
			P.LoadPvp(function (d)
				if not d then loading = false pg:Status("The battlegrounds couldn't be loaded. Try again in a moment.") return end
				P.LoadAchievements(boxView, function (b)
					P.LoadMarks(view, function (m)
						loading = false
						data, boxes, marks = d, b or P.Achievements(boxView), m or {}
						marks.team = view
						P.RefreshSyncBar()
						render()
					end)
				end)
			end)
			return
		end
		for _, fs in ipairs(rightAligned) do fs:SetJustifyH("LEFT") end
		rightAligned = {}
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		data, boxes, marks = nil, nil, nil
		figures, figuresFailed = nil, false
		refreshRewards()
		render()
	end
	-- The Sync row, as on every PvP page.
	local sync = P.TabSyncSpec("bg", "battleground achievement and reputation", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not boxes or P.View() ~= P.Own() then return end
			local open = {}
			for _, key in ipairs({ "CTA", "ANYBG", "WG", BOX[1], BOX[2], BOX[3], BOX[7], BOX[9], BOX[30] }) do
				for _, e in ipairs(boxes.entries(key)) do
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
			get = function () return P.auto and P.auto.bg end,
			set = function (on) P.LoadAutoSync("bg", on) end,
			tip = "When on, this character gets these achievements and reputations from your other " .. P.NAME[P.Own()] .. " characters each time it logs in, the achievements up to its progression stage, with their titles and rewards (reward items come by mail). On by default.",
		},
		tip = function ()
			return "Gives this character the battleground, Call to Arms, and Wintergrasp achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them), and raises each battleground reputation to your best " .. P.NAME[P.Own()] .. " character's standing: " .. (P.Own() == "H" and "Warsong Outriders, The Defilers, and Frostwolf Clan" or "Silverwing Sentinels, The League of Arathor, and Stormpike Guard") .. ". Nothing is taken away."
		end,
		run = sync.run,
	})
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - J.SYNC_BAR_HEIGHT)

	local events = CreateFrame("Frame")
	for _, ev in ipairs({ "PVPQUEUE_ANYWHERE_SHOW", "UPDATE_BATTLEFIELD_STATUS", "PARTY_MEMBERS_CHANGED", "RAID_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do events:RegisterEvent(ev) end
	events:SetScript("OnEvent", function (_, event)
		if event == "PVPQUEUE_ANYWHERE_SHOW" then onList() end
		-- after a game the rewards, first wins, and results change: ask for them again
		if event == "PLAYER_ENTERING_WORLD" and panel:IsVisible() then
			refreshRewards()
			if J.serverReady then loadFigures() end
		end
		if panel:IsVisible() and data then J.Debounce("pvpbg", 0.3, render) end
	end)
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then boxes, marks = nil, nil render() end end)
end

Journal.TofuTab("pvpbg", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.OnShow("pvpbg")
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvpbg") end,
})
