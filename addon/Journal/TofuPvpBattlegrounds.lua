-- Tofu Worldview fork: the PvP top tab's Battlegrounds sub-tab (key pvpbg; PvP silo build 1, Battlegrounds rework 2026-12-21). Shared code: TofuPvp.lua. Server: PVP (battleground rows, group sizes, Call to Arms), PVPA (achievement boxes), PVPM (marks), PVPG (the figures of Results by Battleground, by P.LoadFigures), PVPY bg (Sync), PVPW (joining Wintergrasp).
--
-- From the top: the Sync row (core's J.CreateSyncBar), the queue, the general achievements and the level 19 bracket's, while no Call to Arms runs a slim card that says which is next, when it starts, and how long it lasts, then two columns of cards. Row 1: the Call to Arms battleground while one runs (its own card, with a small "Call to Arms" over its name and a "?" for the time left and the next one) and Random Battleground. Then Warsong Gulch, Arathi Basin, Alterac Valley, Eye of the Storm, Strand of the Ancients, and Isle of Conquest, less the Call to Arms one, and last Wintergrasp (P.WintergraspCard).
-- A battleground card: its loading screen behind it at one brightness, its name with the levels under it and Join and Group Join at the top right, its mark (P.MarkCounts), the first win of the day, its achievement box (core's, by P.BoxView), and Lore (pg:FoldLine), the game's description and the story, closed at first. The Call to Arms and Random cards add the game's win and loss rewards as icons, each from its own client call.
-- Results by Battleground, the last section: one card per battleground with the view's win rate and statistics (P.Figure), and the figures of all battlegrounds at the right of the heading. No statistic is on the cards above. Another character's figures are as of its last save.
-- Wintergrasp's Join and Group Join go to the server (P.JoinWintergrasp), which joins the battle or, in the last 15 minutes before one, its queue. Join leaves the player's own bots where they are; Group Join brings them. The page asks for the PVP answer again when the battle's state changes.
-- Queueing uses the stock window's calls (3.3.5 FrameXML PVPBattlegroundFrame.lua): RequestBattlegroundInstanceInfo(index) selects a battleground, and once the list arrives (PVPQUEUE_ANYWHERE_SHOW) JoinBattlefield(0, asGroup) queues for it. Group Join refuses a party or raid larger than the battleground's group size (the server's Q rows, BattlemasterList.dbc), which the core also refuses.
-- The descriptions are the stock window's, kept here (DESCRIPTIONS); the reward amounts are the game's times the server's Rate.Honor (the S row), as the server pays them.

local J = Journal
local P = J.Pvp

-- The battlegrounds' loading screens (Map.dbc and LoadingScreens.dbc), by battleground type (Chris, 2026-12-24: more like the place than the stock window's maps). Random Battleground has none and shows all six side by side.
local SCREENS = "Interface\\Glues\\LoadingScreens\\"
local ART = {
	[1] = SCREENS .. "LoadScreenPvpBattleground",
	[2] = SCREENS .. "LoadScreenWarsongGulch",
	[3] = SCREENS .. "LoadscreenArathiBasin",
	[7] = SCREENS .. "LoadScreenNetherBattlegrounds",
	[9] = SCREENS .. "LoadScreenNorthrendBG",
	[30] = SCREENS .. "LoadScreenIsleOfConquest",
}

-- The achievement box of each battleground type (server box keys).
local BOX = { [1] = "AV", [2] = "WS", [3] = "AB", [7] = "EY", [9] = "SA", [30] = "IC" }

-- The mark of each battleground type (the PVP answer's currency groups).
local MARK_GROUP = { [1] = "1", [2] = "2", [3] = "3", [7] = "7", [9] = "9", [30] = "30" }

-- The stock window's description of each battleground (3.3.5a client text, as the game's Battlegrounds window shows it; Chris's screenshots, 2026-12-21). Isle of Conquest's is written for the Journal (Chris, 2026-12-25).
local DESCRIPTIONS = {
	[2] = "A valley bordering Ashenvale Forest and the Barrens, Warsong Gulch hosts a constant battle between the Horde and the Alliance.\n\nOrcs use their Warsong Mill to cut lumber reaped from Ashenvale, provoking the night elves of Silverwing Hold.\n\nEager to aid their allies, members of every race in Azeroth rush to the Gulch to lend sword, or spell, to the conflict.",
	[3] = "The Arathi Basin is one of the main staging points of war between the humans and the Forsaken in Azeroth.\n\nThe Defiler's elite troopers seek to sever the vital connection between the humans and their dwarven allies to the south.\n\nMeanwhile, the League of Arathor seek to reclaim lost lands for their benefactors in Stormwind.",
	[1] = "Hidden within the Alterac Mountains, Alterac Valley is the home of Thrall's own clan of orcs, the Frostwolves.\n\nThe Stormpike dwarves have established a foothold in the valley and seek to plumb its depths for riches and links to their ancestral past.\n\nThe territorial Frostwolves, unwilling to suffer the dwarven incursion, have rallied an army... an army eager for righteous slaughter.",
	[7] = "Hovering high above the ravaged landscape of Netherstorm is the island known as the Eye of the Storm.\n\nThis battlefield is coveted by the blood elves for its rich energy deposits.\n\nThe draenei seek to claim it due to its proximity to the naaru's mysterious vessel, Tempest Keep.",
	[9] = "To the south of Dragonblight lies the resting place of a legendary Titan artifact, known by the Alliance and Horde to possess critical information regarding the Titans and their methods.\n\nPrepare yourself for battle, for fate cannot determine success upon this Strand of the Ancients.",
	[30] = "Off the frozen coast of Icecrown lies the Isle of Conquest, a mountainous island rich in oil, stone, and safe harbor.\n\nBoth the Alliance and the Horde need it as a staging ground for the war against the Lich King.\n\nHigh Commander Halford Wyrmbane and Overlord Agmar have raised their keeps at either end, and neither will share so great a prize.",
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

-- Each battleground's own icon, its victory achievement's.
local ICON = {}
for t, name in pairs({ [1] = "winAV", [2] = "winWSG", [3] = "winAB", [7] = "winEOS", [9] = "winSOA", [30] = "masterofallBGs" }) do ICON[t] = "Interface\\Icons\\Achievement_BG_" .. name end
-- A card's text stays this far inside its picture, on top of the card's own padding: the sides, the top and bottom, and further in for the description and the rewards (Chris, 2026-12-24).
local PAD_SIDE, PAD_TOP, PAD_TEXT = 12, 8, 24
local JOIN_WIDTH, GROUP_WIDTH, BUTTON_GAP = 60, 88, 6
-- A card's title: a name and its levels are TITLE_HEIGHT high, the small line over the Call to Arms one's OVER_HEIGHT more, and the buttons start BUTTON_DROP under the top. The name's font is the large one at 14, so that "Strand of the Ancients" fits on one line beside the buttons (Chris, 2026-12-25).
local TITLE_HEIGHT, OVER_HEIGHT, BUTTON_DROP = 30, 13, 5
local TITLE_FONT = GameFontNormalLarge
if CreateFont and TITLE_FONT and TITLE_FONT.GetFont then
	local file, _, flags = TITLE_FONT:GetFont()
	if file then
		TITLE_FONT = CreateFont("JournalPvpCardTitleFont")
		TITLE_FONT:SetFontObject(GameFontNormalLarge)
		TITLE_FONT:SetFont(file, 14, flags)
	end
end

-- The battlegrounds after the first row, in the stock order.
local ORDER = { 2, 3, 1, 7, 9, 30 }
local RANDOM = 32 -- the game's type of Random Battleground
-- The core opens Wintergrasp's queue this many seconds before a battle.
local QUEUE_OPENS = 15 * 60
-- What the server says to a Wintergrasp join (P.JoinWintergrasp).
local WG_RESULT = {
	ok = "You join the battle for Wintergrasp.",
	queued = "You're in the queue for Wintergrasp. The game asks you in when the battle starts.",
	off = "Wintergrasp is off on this server.",
	early = "Wintergrasp's queue opens 15 minutes before the battle.",
	already = "You're already in the battle or its queue.",
	stage = "Wintergrasp isn't open at your progression stage yet.",
	level = "Your level is too low for Wintergrasp.",
	gm = "Turn GM mode off first (.gm off).",
	dead = "You can't join Wintergrasp while dead.",
	combat = "You can't join Wintergrasp while in combat.",
	flight = "You can't join Wintergrasp on a flight path.",
	instance = "You can't join Wintergrasp from a dungeon, raid, battleground, or arena.",
	busy = "You can't join Wintergrasp right now. Try again in a moment.",
	alone = "You're not in a group.",
	leader = "Only the party or raid leader can join as a group.",
	full = "There isn't enough room on your side for that many players.",
	failed = "Wintergrasp didn't take you. Try again in a moment.",
	bad = "The server didn't understand the request.",
}
local ALL_SCREENS = {}
for i, t in ipairs(ORDER) do ALL_SCREENS[i] = ART[t] end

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

-- Results by Battleground: each battleground's statistics after its win rate (label, the statistic or the Journal's own count, hover text, icon). Its played and won statistics come with its B row. Killing blows and deaths are the Journal's own counts, because the game's count NPCs (Chris, 2026-12-24: only honorable kills, by or of players and bots).
local KILLS = "Enemy players and bots worth honor killed in %s by you, or by your group near you."
local BLOWS = "Honorable kills in %s where you landed the killing blow. Players and bots count. NPCs, pets, and enemies too low to give honor don't. " .. P.OWN_SINCE
local DEATHS = "Times an enemy player or bot killed you in %s. Falls and NPCs don't count. " .. P.OWN_SINCE
local WINS = "Games won of games finished in %s. A game you left early doesn't count."
local function figuresOf(battleground, kills, ...)
	return { { "Honorable Kills", kills, KILLS, "kills" }, { "Killing Blows", P.OwnBattlegroundBlows(battleground), BLOWS, "blows" }, { "Deaths", P.OwnBattlegroundDeaths(battleground), DEATHS, "deaths" }, ... }
end
local FIGURES = {
	[2] = figuresOf(2, 1115, { "Flags Captured", 395, "Flags you captured in %s.", "flags" }, { "Flags Returned", 586, "Flags of your side you returned in %s.", "flagsReturned" }),
	[3] = figuresOf(3, 1114),
	[1] = figuresOf(1, 1113, { "Towers Assaulted", 394, "Enemy towers and bunkers whose banner you took in %s, burned down later or not.", "towers" }, { "Towers Defended", 393, "Towers and bunkers of your side you took back in %s before they burned.", "towersDefended" }),
	[7] = figuresOf(7, 1112, { "Flags Captured", 585, "Flags you captured in %s.", "flagsEye" }),
	[9] = figuresOf(9, 1486),
	[30] = figuresOf(30, 4779),
}
-- The figures of all battlegrounds: played, won, and honorable kills; killing blows are the six added up.
local ALL_PLAYED, ALL_WON, ALL_KILLS = 839, 840, 382
local BAND_HEIGHT, FIGURE_HEIGHT, VALUE_WIDTH = 44, 18, 70
local NONE = "|cff9d9d9d-|r"

local function build(panel)
	local pg = P.Page(panel)
	local data, boxes, marks, loading = nil, nil, nil, false
	local figures, figuresLoading, figuresFailed = nil, false, false
	local rightAligned = {}           -- the pooled texts a draw set to the right, set back before the next one
	local render
	local answered                    -- the last index whose list arrived
	local inFlight = false            -- a list asked for and not yet in
	local pending                     -- a Join waiting for its battleground's list: { index, group, asked }
	local asked
	local reloading = false           -- the PVP answer asked for again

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

	-- Join and Group Join, at the top right of every card (Chris, 2026-12-25); top is the card's first line.
	local function joinButtons(e, id, x, cw, top, enabled)
		top = top - BUTTON_DROP
		local name = e and e.name or "it"
		local groupX = x + cw - GROUP_WIDTH
		pg:Button("Join", groupX - BUTTON_GAP - JOIN_WIDTH, top, JOIN_WIDTH, function () join(e, false) end, "Queue for " .. name .. " alone.", enabled)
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
		pg:Button("Group Join", groupX, top, GROUP_WIDTH, function ()
			local s, m = groupSize(), maxGroupOf(id)
			if m and s > m then
				J.Print(string.format("|cffff5555Your group has %d players; %s allows %d. Make the group smaller to join together.|r", s, name, m))
				return
			end
			join(e, true)
		end, tip, enabled and size > 1 and canGroup and true or false)
	end

	-- A card's title: the arrow that opens and closes the card named key, its framed icon, its name on one line, the levels under it, and over it, when there is one, a small line (over) with a "?" by help(x, y). The buttons at the right are the page's. Returns whether the card is open.
	local function titleLine(key, icon, text, levels, over, help, x, cw)
		local top, left = pg.y, x
		local h = TITLE_HEIGHT + (over and OVER_HEIGHT or 0)
		local w = cw - pg.FOLD_WIDTH - 34 - JOIN_WIDTH - GROUP_WIDTH - BUTTON_GAP - 10
		pg:FramedIcon(icon, x + pg.FOLD_WIDTH + 2, top - (h - 22) / 2, 22)
		x = x + pg.FOLD_WIDTH + 34
		local y = top
		if over then
			local _, fs = pg:Cell(over, x, y, w, GameFontHighlightSmall, 1, 0.72, 0.3)
			if help then help(x + (fs:GetStringWidth() or 0) + 5, y) end
			y = y - OVER_HEIGHT
		end
		-- without levels the name stands in the middle
		local _, fs = pg:Cell(text, x, levels and y or y - 8, w, TITLE_FONT, 1, 0.82, 0)
		-- the width of the whole name on one line (0 is no limit); a smaller font when even that is too wide
		fs:SetWidth(0)
		if (fs:GetStringWidth() or 0) > w then
			fs:SetFontObject(GameFontNormal)
			fs:SetTextColor(1, 0.82, 0)
		end
		fs:SetWidth(w)
		if levels then pg:Cell(levels, x, y - 18, w, GameFontHighlightSmall) end
		pg.y = top - h - 4
		-- up to the buttons, which have hovers of their own
		return pg:Fold(key, text, left, top, x + w - left, render, "This card.", h)
	end

	local function markLink(bg, x, cw)
		for _, c in ipairs(data.currencies) do
			if c.group == MARK_GROUP[bg.type] then
				pg:Link(P.MarkCounts(c, marks, J.ViewFor("pvpbg")), nil, P.OpenCurrency, P.MarkTip(c.name), { x, pg.y, cw })
				pg.y = pg.y - 20
				return
			end
		end
	end

	-- The client's bonuses of Random Battleground or of Call to Arms: whether today's first win is taken, then the win's and the loss's honor and arena points; nil without them.
	local function bonuses(isRandom)
		local fn = isRandom and GetRandomBGHonorCurrencyBonuses or GetHolidayBGHonorCurrencyBonuses
		if not fn then return end
		local ok, hasWin, winHonor, winArena, lossHonor, lossArena = pcall(fn)
		if not ok or winHonor == nil then return end
		return { hasWin = hasWin, winHonor = winHonor, winArena = winArena, lossHonor = lossHonor, lossArena = lossArena }
	end

	-- Under the marks, or under the name of a card without marks (Chris, 2026-12-24).
	local function firstWin(b, x, cw)
		if b and not b.hasWin then pg:Line("|cff40ff40First-win-of-the-day Bonus available.|r", GameFontHighlightSmall, x, nil, nil, nil, cw) end
	end

	-- The win and loss rewards as the stock window draws them: icons and amounts. The icons are in the text: as textures they share the row's tint's layer, where a pooled tint can end up over them.
	local function rewards(b, x, cw)
		if not b then return end
		local rate = data.honorRate or 1
		for i, row in ipairs(REWARD_ROWS) do
			-- the server multiplies honor by Rate.Honor (Player::RewardHonor, cut to a whole number); arena points are paid as shown
			local honor, arena = math.floor((i == 1 and b.winHonor or b.lossHonor or 0) * rate), i == 1 and b.winArena or b.lossArena
			local top = pg.y
			pg:Texture("Interface\\Buttons\\WHITE8X8", x, top, cw, 24, nil, row.tint[1], row.tint[2], row.tint[3])
			pg:Cell(row.label, x + 10, top - 6, 50, GameFontHighlight)
			local ax = x + 70
			if (honor or 0) > 0 then
				pg:Cell(P.Icon("honor", 20) .. " " .. J.Number(honor), ax, top - 3, 100, GameFontHighlight)
				ax = ax + 110
			end
			if (arena or 0) > 0 then
				pg:Cell(P.Icon("arena", 20) .. " " .. J.Number(arena), ax, top - 3, 90, GameFontHighlight)
			end
			pg.y = top - 26
		end
	end

	-- the "?" on the Call to Arms card: the time left and the next one
	local function ctaHelp(x, top)
		local now, nextOne
		for _, c in ipairs(data.callToArms) do
			if c.active then now = c elseif not nextOne or c.seconds < nextOne.seconds then nextOne = c end
		end
		pg:Link("|cffffd200(?)|r", nil, nil, function (tip)
			tip:AddLine("Call to Arms")
			if now then tip:AddLine(now.name .. ": " .. J.Duration(P.Left(data, now.seconds)) .. " left.", 1, 1, 1) end
			if nextOne then tip:AddLine("Next: " .. nextOne.name .. " in " .. J.Duration(P.Left(data, nextOne.seconds)) .. ".", 1, 1, 1) end
			tip:AddLine("A win here pays extra honor, and its own first win of the day.", 0.8, 0.8, 0.8, true)
		end, { x, top, 30 }):SetFrameLevel(pg.content:GetFrameLevel() + 2) -- over the title line's button
	end

	-- A battleground card (bg: the server's B row; e: the client's entry; cta: it is the running Call to Arms). Returns its lowest line, whether its achievements are all earned, and whether it is open.
	local function bgCard(bg, e, cta, x, cw, top)
		pg.y = top
		local level = UnitLevel and UnitLevel("player") or 80
		local lockLine
		if bg.locked then
			lockLine = P.LockText(bg.era)
		elseif bg.minLevel > 0 and level < bg.minLevel then
			lockLine = string.format("|cffff5555Opens at level %d (you are %d).|r", bg.minLevel, level)
		end
		local open = e and e.canEnter ~= false and not lockLine
		joinButtons(e, bg.type, x, cw, top, open)
		local shown = titleLine("bg-" .. bg.type, ICON[bg.type] or "battlegrounds", bg.name, string.format("(%d-%d)", bg.minLevel, bg.maxLevel), cta and "Call to Arms", ctaHelp, x, cw)
		if not shown then
			local done, total = P.CountBox(boxes.entries(BOX[bg.type]), boxes.view)
			return pg.y, total > 0 and done >= total, false
		end
		markLink(bg, x, cw)
		local bonus = cta and bonuses(false)
		firstWin(bonus, x, cw)
		if lockLine then pg:Line(lockLine, GameFontHighlightSmall, x, nil, nil, nil, cw) end
		pg.y = pg.y - 6
		local tx, tw = x + PAD_TEXT, cw - 2 * PAD_TEXT
		if cta then
			pg:Line(BATTLEGROUND_HOLIDAY_EXPLANATION or CTA_TEXT, GameFontHighlightSmall, tx, 1, 0.82, 0, tw)
			pg.y = pg.y - 4
		end
		rewards(bonus, tx, tw)
		local box = pg:AchBox("pvpbg-" .. bg.type, "Achievements", boxes.entries(BOX[bg.type]), boxes.view, x, render, cw)
		local done, total = box:GetCounts()
		if total > 0 and done >= total then pg:Line("|cff40ff40All achievements earned.|r", GameFontHighlightSmall, x, nil, nil, nil, cw) end
		-- the description and the story, folded away until asked for (Chris, 2026-12-25)
		if pg:FoldLine("lore-" .. bg.type, "Lore", x, cw, render, "What " .. bg.name .. " is and its story.") then
			if DESCRIPTIONS[bg.type] then pg:Line(DESCRIPTIONS[bg.type], GameFontHighlightSmall, tx, 0.95, 0.95, 0.95, tw) end
			if LORE[bg.type] then
				pg.y = pg.y - 6
				pg:Line(LORE[bg.type], GameFontHighlightSmall, tx, 0.8, 0.75, 0.6, tw)
			end
		end
		return pg.y, total > 0 and done >= total, true
	end

	local function randomCard(e, x, cw, top)
		pg.y = top
		joinButtons(e, RANDOM, x, cw, top, e.canEnter ~= false)
		if not titleLine("bg-random", "battlegrounds", e.name or "Random Battleground", nil, nil, nil, x, cw) then return pg.y, false, false end
		local bonus = bonuses(true)
		firstWin(bonus, x, cw)
		pg.y = pg.y - 6
		local tx, tw = x + PAD_TEXT, cw - 2 * PAD_TEXT
		pg:Line(RANDOM_BATTLEGROUND_EXPLANATION or "Join a random battleground.", GameFontHighlightSmall, tx, 0.95, 0.95, 0.95, tw)
		pg.y = pg.y - 6
		rewards(bonus, tx, tw)
		pg:AchBox("pvpbg-CTA", "Achievements", boxes.entries("CTA"), boxes.view, x, render, cw)
		return pg.y, false, true
	end

	-- Whether the player leads its party or raid.
	local function leads()
		if GetNumRaidMembers and GetNumRaidMembers() > 0 then return IsRaidLeader and IsRaidLeader() and true or false end
		return IsPartyLeader and IsPartyLeader() and true or false
	end

	-- Asks for the PVP answer again: the state of the battle and the Call to Arms changed. What is on screen stays until it comes.
	local function reloadData()
		if reloading or loading or not J.serverReady then return end
		reloading = true
		P.LoadPvp(function (d)
			reloading = false
			if not d then return end
			data = d
			if panel:IsVisible() then render() end
		end)
	end

	local function joinWintergrasp(group)
		P.JoinWintergrasp(group, function (result)
			if not result then
				J.Print("The server didn't answer. Try again in a moment.")
				return
			end
			local good = result == "ok" or result == "queued"
			J.Print((good and "|cff40ff40" or "|cffff5555") .. (WG_RESULT[result] or WG_RESULT.failed) .. "|r")
			reloadData()
		end)
	end

	-- Wintergrasp's title line, as a battleground card's: Join and Group Join work during a battle and in the 15 minutes before one, when they join its queue.
	local function wintergraspHead(x, cw)
		local wg = data.wg
		-- an older server can't be asked to join
		if not wg.canJoin then
			return titleLine("bg-wg", "wintergrasp", "Wintergrasp", nil, nil, nil, x, cw)
		end
		local top, left = pg.y, P.Left(data, wg.seconds)
		local off
		if not wg.loaded then
			off = "Wintergrasp is off on this server."
		elseif wg.locked then
			off = WG_RESULT.stage
		elseif (UnitLevel and UnitLevel("player") or 80) < wg.minLevel then
			off = "Opens at level " .. wg.minLevel .. "."
		elseif wg.inBattle then
			off = "You're in the battle."
		elseif wg.queued and not wg.war then
			off = "You're in the queue. The game asks you in when the battle starts."
		elseif not wg.war and left > QUEUE_OPENS then
			off = "The queue opens 15 minutes before the battle, in " .. J.Duration(left - QUEUE_OPENS) .. "."
		end
		local size = groupSize()
		local noGroup = size <= 1 and "You're not in a group." or not leads() and WG_RESULT.leader or nil
		local function button(text, bx, width, group, reason, tip)
			pg:Button(text, bx, top - BUTTON_DROP, width, function () joinWintergrasp(group) end, function (t)
				t:AddLine(text .. ": Wintergrasp")
				if reason then t:AddLine(reason, 1, 0.3, 0.3, true) end
				t:AddLine(tip, 1, 1, 1, true)
			end, not reason)
		end
		local groupX = x + cw - GROUP_WIDTH
		button("Join", groupX - BUTTON_GAP - JOIN_WIDTH, JOIN_WIDTH, false, off, wg.war and "Teleports you into the battle alone. You stay in your group, and your bots don't come along." or "Queues you alone. When the battle starts, accept the game's pop-up to be teleported in. Your bots don't come along.")
		button("Group Join", groupX, GROUP_WIDTH, true, off or noGroup, (wg.war and "Teleports you and your bots into the battle. " or "Queues you with your group. Your bots follow when you enter the battle. ") .. "Other players in the group get the game's own pop-up. Your side needs room for the whole group.")
		return titleLine("bg-wg", "wintergrasp", "Wintergrasp", string.format("(%d-80)", wg.minLevel), nil, nil, x, cw)
	end

	-- While no Call to Arms runs: which one is next, when it starts, and how long it lasts, in one slim card over the others (Chris, 2026-12-24). The battleground keeps its own card.
	local function nextCallToArms(bg, starts, lasts)
		local start = pg.y
		pg:FramedIcon(ICON[bg.type] or "battlegrounds", 2, start - 1, 20)
		pg:Cell("Next Call to Arms: " .. bg.name, 32, start - 3, pg.width - 32 - 300, GameFontNormalLarge, 1, 0.82, 0)
		local days = math.floor((lasts or 0) / 86400 + 0.5)
		local text = "Starts in " .. J.Duration(P.Left(data, starts)) .. (days > 0 and string.format(", lasts %d day%s", days, days == 1 and "" or "s") or "")
		local _, fs = pg:Cell(text, pg.width - 300, start - 5, 300, GameFontHighlight)
		fs:SetJustifyH("RIGHT")
		table.insert(rightAligned, fs)
		pg.y = start - 23
		pg:Box(start)
	end

	-- This week's Call to Arms by battleground type: the client's entry, else the server's running event; without one, the event that starts next. Returns type, "now" or "next", the seconds until it starts, and how long it lasts.
	local function callToArms(list, byType)
		local running = list.holiday and list.holiday.id
		if running and byType[running] then return running, "now" end
		local function typeOf(c)
			for t, bg in pairs(byType) do
				if c.name:find(bg.name, 1, true) then return t end
			end
		end
		local soonest, nextType, lasts
		for _, c in ipairs(data.callToArms) do
			local t = typeOf(c)
			if t and c.active then return t, "now" end
			if t and (not soonest or c.seconds < soonest) then soonest, nextType, lasts = c.seconds, t, c.lasts end
		end
		if nextType then return nextType, "next", soonest, lasts end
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
		local _, _, open = pg:FoldHeader("bg-results", "Results by Battleground", "battlegrounds", render, "Every battleground's win rate and statistics.", 260 + pg.FOLD_WIDTH)
		if not figures then
			pg:Line(figuresFailed and "The results couldn't be loaded. Open this page again in a moment." or "Loading the results...", GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
			pg:Box(start)
			return
		end

		-- all battlegrounds, from the right edge of the heading's line leftward
		local right = pg.width
		local function total(label, icon, what, text)
			local l = pg:Link(P.Icon(icon, 18) .. " " .. text(v), nil, nil, figureTip(label, what, v, text), { 0, top - 3, 260 })
			right = right - l:GetWidth()
			l:ClearAllPoints()
			l:SetPoint("TOPLEFT", pg.content, "TOPLEFT", right, top - 3)
			right = right - 20
		end
		total("Killing Blows", "blows", BLOWS:format("all battlegrounds"), function (view)
			local sum = 0
			for _, t in ipairs(ORDER) do sum = sum + P.Figure(figures, P.OwnBattlegroundBlows(t), view) end
			return sum <= 0 and P.Figure(figures, ALL_PLAYED, view) <= 0 and NONE or J.Number(sum)
		end)
		total("Honorable Kills", "kills", KILLS:format("all battlegrounds"), function (view) return figure(ALL_KILLS, ALL_PLAYED, view) end)
		total("Win Rate, All Battlegrounds", "wins", WINS:format("all battlegrounds"), function (view) return rate(ALL_WON, ALL_PLAYED, view) end)

		if not open then
			pg:Box(start)
			return
		end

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
		top = top - 36
		local bandW = w + 4
		local coords = P.ScreenCrop(bandW, BAND_HEIGHT)
		local nameTop, nameH = top - BAND_HEIGHT - 2, 0
		for i, bg in ipairs(list) do
			local x = 6 + (i - 1) * (w + gap)
			pg:Texture(ART[bg.type], x - 2, top + 2, bandW, BAND_HEIGHT, coords)
			nameH = math.max(nameH, (pg:Cell(bg.name, x + 2, nameTop, w - 4, GameFontNormalSmall, 1, 0.82, 0)))
		end
		local rateTop = nameTop - nameH - 3
		local bottom = rateTop - 20 - most * FIGURE_HEIGHT
		for i, bg in ipairs(list) do
			local x = 6 + (i - 1) * (w + gap)
			local function winRate(view) return rate(bg.won, bg.played, view) end
			pg:Link(P.Icon("wins") .. " " .. winRate(v), nil, nil, figureTip(bg.name .. ", Win Rate", WINS:format(bg.name), v, winRate), { x + 2, rateTop, w - 4 })
			for k, f in ipairs(FIGURES[bg.type]) do
				local y = rateTop - 20 - (k - 1) * FIGURE_HEIGHT
				local function value(view) return figure(f[2], bg.played, view) end
				pg:Cell(P.Icon(f[4]), x + 2, y, 24)
				local _, fs = pg:Cell(value(v), x + w - VALUE_WIDTH - 2, y - 2, VALUE_WIDTH, GameFontHighlightSmall)
				fs:SetJustifyH("RIGHT")
				table.insert(rightAligned, fs)
				local l = pg:Link("", nil, nil, figureTip(bg.name .. ", " .. f[1], f[3]:format(bg.name), v, value), { x, y, w })
				l:SetWidth(w)
				l:SetHeight(FIGURE_HEIGHT)
			end
			pg:CellCard(x - 6, top + 6, w + 12, top - bottom + 12)
		end
		pg.y = bottom - 6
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

		-- the achievements of no single battleground, and the level 19 bracket's
		start = pg.y
		pg:AchBox("pvpbg-ANYBG", "Achievements", boxes.entries("ANYBG"), boxes.view, 0, render)
		pg:AchBox("pvpbg-NINETEEN", "Achievements (Level 19 Bracket)", boxes.entries("NINETEEN"), boxes.view, 0, render)
		if pg.y ~= start then pg:Box(start) end

		-- the cards: row 1 the running Call to Arms and Random, then the stock order without the Call to Arms one
		local byType = {}
		for _, bg in ipairs(data.battlegrounds) do byType[bg.type] = bg end
		local ctaType, cta, starts, lasts = callToArms(list, byType)
		if cta == "next" then
			nextCallToArms(byType[ctaType], starts, lasts)
			ctaType = nil
		end
		local cards = {}
		if ctaType then table.insert(cards, { kind = "bg", type = ctaType, cta = true }) end
		if list.random then table.insert(cards, { kind = "random" }) end
		for _, t in ipairs(ORDER) do
			if t ~= ctaType and byType[t] then table.insert(cards, { kind = "bg", type = t }) end
		end
		if data.wg then table.insert(cards, { kind = "wg" }) end

		local cw = math.floor((w - pg.CARD_GAP) / 2)
		for i = 1, #cards, 2 do
			local top = pg.y
			local inner, frames = top - PAD_TOP, {}
			for j = 0, 1 do
				local c = cards[i + j]
				if c then
					local x, w2 = j * (cw + pg.CARD_GAP), cw - 2 * PAD_SIDE
					local low, complete, open
					if c.kind == "random" then
						low, complete, open = randomCard(list.random, x + PAD_SIDE, w2, inner)
					elseif c.kind == "wg" then
						pg.y = inner
						complete, open = P.WintergraspCard(pg, x + PAD_SIDE, w2, data, marks, boxes, render, figures, J.ViewFor("pvpbg"), wintergraspHead)
						low = pg.y
					else
						low, complete, open = bgCard(byType[c.type], list.byType[c.type], c.cta, x + PAD_SIDE, w2, inner)
					end
					table.insert(frames, { low = low - PAD_TOP, open = open, x = x, screens = c.kind == "random" and ALL_SCREENS or { c.kind == "wg" and P.WINTERGRASP_SCREEN or ART[c.type] }, complete = complete, cta = c.cta })
				end
			end
			local bottom = pg:RowEnds(frames)
			for _, fr in ipairs(frames) do
				pg.y = fr.bottom
				local f = pg:Card(top, fr.x, cw, { complete = fr.complete, tint = not fr.complete and fr.cta and { 0.6, 0.5, 0.1, 0.15 } or nil })
				pg:Screens(f, fr.screens)
			end
			pg.y = bottom - pg.CARD_NEXT
		end
		results(byType)
		pg:WorkCard("battlegrounds", "Battlegrounds to Come", "battlegrounds", {
			"Team tactics for bots in Alterac Valley, Eye of the Storm, Strand of the Ancients, and Isle of Conquest.",
		}, "You can play these battlegrounds now, but bots don't work as a team there yet. Their tactics are still being built.")
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local boxView = P.BoxView("pvpbg")
		if not figures and not figuresFailed then loadFigures() end
		if not data or not boxes or not marks or boxes.view ~= boxView then
			pg:Status("Loading the battlegrounds...")
			if loading then return end
			loading = true
			local function show(b)
				loading = false
				boxes = b or P.Achievements(boxView)
				P.RefreshSyncBar()
				render()
			end
			-- another view needs only its achievements
			if data and marks then P.LoadAchievements(boxView, show) return end
			P.LoadPvp(function (d)
				if not d then loading = false pg:Status("The battlegrounds couldn't be loaded. Try again in a moment.") return end
				-- both factions' marks at once, so a change of view asks for none; without an answer they read 0
				P.LoadMarks("H", function (h)
					P.LoadMarks("A", function (a)
						data, marks = d, { H = h or {}, A = a or {} }
						P.LoadAchievements(boxView, show)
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
	local sync = P.TabSyncSpec("bg", "battleground achievement", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not boxes or P.View() ~= P.Own() then return end
			local open = {}
			for _, key in ipairs({ "CTA", "ANYBG", "NINETEEN", "WG", BOX[1], BOX[2], BOX[3], BOX[7], BOX[9], BOX[30] }) do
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
			tip = "When on, this character gets these achievements from your other " .. P.NAME[P.Own()] .. " characters each time it logs in, up to its progression stage, with their titles and rewards (reward items come by mail). On by default.",
		},
		tip = function ()
			return "Gives this character the battleground, Call to Arms, and Wintergrasp achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them). Reputations, marks, and honor stay with each character. Nothing is taken away."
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
	-- The times on the page: drawn again once a minute; and when Wintergrasp's queue opens, a battle starts or ends, or a Call to Arms does, the server is asked again, at most every 10 seconds.
	local sinceLook, sinceDraw, sinceAsk = 0, 0, 0
	CreateFrame("Frame", nil, panel):SetScript("OnUpdate", function (_, elapsed)
		sinceLook, sinceDraw, sinceAsk = sinceLook + elapsed, sinceDraw + elapsed, sinceAsk + elapsed
		if sinceLook < 1 then return end
		sinceLook = 0
		if not data then return end
		local due = data.wg and data.wg.loaded and P.Left(data, data.wg.seconds) <= 0
		for _, c in ipairs(data.callToArms) do due = due or P.Left(data, c.seconds) <= 0 end
		if due and sinceAsk >= 10 then
			sinceAsk = 0
			reloadData()
		end
		local wg = data.wg
		local queueOpen = wg and not wg.war and P.Left(data, wg.seconds) <= QUEUE_OPENS or false
		if sinceDraw >= 60 or queueOpen ~= panel.queueOpen then
			sinceDraw, panel.queueOpen = 0, queueOpen
			if not loading then render() end
		end
	end)
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then boxes = nil render() end end)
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
