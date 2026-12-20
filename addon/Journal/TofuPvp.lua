-- Tofu Worldview fork: the PvP tab (batch dec18-journal, wave 3, from T8's spec in claude/todo/mod-forever-journal-expansion.md). Server prefix PVP (src/JournalTofuPvp.cpp).
-- The Rank section (V6, claude/todo/journal/pvp.md): the account's vanilla honor rank from the summed honorable kills of its characters (PVPK), Sync and Auto-sync (PVPS), and two tooltip lines on every item Buffian sells.
--
-- A PvP record and checklist for the character: honor, ranks and titles, battlegrounds, arena teams, world PvP, PvP achievements, and currencies. It queues for nothing; the "Default window" button in the title bar (TofuRedirect.lua) opens the stock PvP window for that.
-- Titles come from the Achievements tab's title list (TTL, src/JournalTofuAchievements.cpp) and achievements from the client, so the tab keeps no copy of either. Gear waits for the Gear tab (T4).

local J = Journal

local SECTIONS = {
	{ key = "rank", name = "Rank" },
	{ key = "overview", name = "Overview" },
	{ key = "battlegrounds", name = "Battlegrounds" },
	{ key = "arena", name = "Arena" },
	{ key = "world", name = "World PvP" },
	{ key = "hunters", name = "Hunter List" },
	{ key = "titles", name = "Ranks and Titles" },
	{ key = "achievements", name = "Achievements" },
	{ key = "gear", name = "Gear" },
	{ key = "currencies", name = "Currencies" },
}

local ARENA_SEASON_TITLES = {
	["Gladiator"] = true, ["Merciless Gladiator"] = true, ["Vengeful Gladiator"] = true, ["Brutal Gladiator"] = true,
	["Deadly Gladiator"] = true, ["Furious Gladiator"] = true, ["Relentless Gladiator"] = true, ["Wrathful Gladiator"] = true,
	["Duelist"] = true, ["Rival"] = true, ["Challenger"] = true,
}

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

-- What each currency is spent on, by the server's group (a battleground type, WG, or a world PvP zone key).
local CURRENCY_USE = {
	["1"] = "Alterac Valley", ["2"] = "Warsong Gulch", ["3"] = "Arathi Basin", ["7"] = "Eye of the Storm", ["9"] = "Strand of the Ancients", ["30"] = "Isle of Conquest",
	WG = "Wintergrasp vendors", HP = "Hellfire Peninsula vendors", NA = "Halaa vendors", TF = "Terokkar Forest vendors", GH = "Venture Bay vendors",
}

local RACE_FACTION = { [1] = "A", [3] = "A", [4] = "A", [7] = "A", [11] = "A", [2] = "H", [5] = "H", [6] = "H", [8] = "H", [10] = "H" }

local CLASS_FILE = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK", nil, "DRUID" }

local function eraName(era)
	if era >= 13 then return "Wrath of the Lich King" end
	if era >= 8 then return "The Burning Crusade" end
	return "Classic"
end

local function lockText(era)
	return "|cffff5555Locked: " .. eraName(era) .. ". Your progression has not reached this yet.|r"
end

local function factionName(letter)
	if letter == "A" then return "|cff4a9effAlliance|r" end
	if letter == "H" then return "|cffff4a4aHorde|r" end
	return "Neutral"
end

local function n(v) return tonumber(v) or 0 end

-----------------------------------------
-- data

local function loadPvp(done)
	J.Request("PVP", nil, function (result)
		if not result then done(nil) return end
		local out = { team = tostring(result.meta[2] or "A"), teams = {}, bySlot = {}, battlegrounds = {}, zones = {}, currencies = {}, callToArms = {}, arena = { locked = false, era = 0 } }
		for _, r in ipairs(result.rows) do
			local kind = r[1]
			if kind == "S" then
				out.honor, out.honorCap, out.arenaPoints, out.arenaCap = n(r[2]), n(r[3]), n(r[4]), n(r[5])
				out.kills, out.today, out.yesterday, out.season = n(r[6]), n(r[7]), n(r[8]), n(r[9])
			elseif kind == "W" then
				out.wg = { loaded = n(r[2]) == 1, defender = tostring(r[3] or "N"), war = n(r[4]) == 1, seconds = n(r[5]), locked = n(r[6]) == 1, era = n(r[7]) }
			elseif kind == "T" then
				local t = { slot = n(r[2]), size = n(r[3]), rating = n(r[4]), weekGames = n(r[5]), weekWins = n(r[6]), seasonGames = n(r[7]), seasonWins = n(r[8]), rank = n(r[9]), name = J.Unescape(tostring(r[10] or "-")), members = {} }
				table.insert(out.teams, t)
				out.bySlot[t.slot] = t
			elseif kind == "M" then
				local t = out.bySlot[n(r[2])]
				if t then table.insert(t.members, { class = n(r[3]), rating = n(r[4]), seasonGames = n(r[5]), seasonWins = n(r[6]), name = J.Unescape(tostring(r[7] or "-")) }) end
			elseif kind == "B" then
				table.insert(out.battlegrounds, { type = tostring(r[2] or ""), map = n(r[3]), minLevel = n(r[4]), maxLevel = n(r[5]), played = n(r[6]), won = n(r[7]), locked = n(r[8]) == 1, era = n(r[9]), name = J.Unescape(tostring(r[10] or "-")) })
			elseif kind == "A" then
				out.arena = { locked = n(r[2]) == 1, era = n(r[3]) }
			elseif kind == "Z" then
				table.insert(out.zones, { key = tostring(r[2] or ""), zone = n(r[3]), loaded = n(r[4]) == 1, locked = n(r[5]) == 1, era = n(r[6]), name = J.Unescape(tostring(r[7] or "-")) })
			elseif kind == "G" then
				out.gurubashi = { valid = n(r[2]) == 1, running = n(r[3]) == 1, seconds = n(r[4]), chests = n(r[5]), locked = n(r[6]) == 1, era = n(r[7]) }
			elseif kind == "V" then
				local name = J.Unescape(tostring(r[5] or "-")):gsub("^Call to Arms:%s*", ""):gsub("!$", "")
				table.insert(out.callToArms, { id = n(r[2]), active = n(r[3]) == 1, seconds = n(r[4]), name = name })
			elseif kind == "C" then
				table.insert(out.currencies, { item = n(r[2]), count = n(r[3]), group = tostring(r[4] or ""), name = J.Unescape(tostring(r[5] or "-")) })
			end
		end
		done(out)
	end)
end

-- The Rank section (PVPK): the account rank, the 14 ranks, Buffian's unlocks and item ranks, and the account's characters; nil when the server doesn't answer.
local rankCache = { items = {}, ranks = {} }

local function loadRank(done)
	J.Request("PVPK", nil, function (result)
		if not result then done(nil) return end
		local out = { team = tostring(result.meta[2] or "A"), ranks = {}, unlocks = {}, items = {}, characters = {} }
		for _, r in ipairs(result.rows) do
			local kind = r[1]
			if kind == "K" then
				out.on, out.rank, out.kills, out.honor = n(r[2]) == 1, n(r[3]), n(r[4]), n(r[5])
				out.ownKills, out.ownHonor, out.honorCap = n(r[6]), n(r[7]), n(r[8])
				out.todayKills, out.todayHonor, out.yesterdayKills, out.yesterdayHonor = n(r[9]), n(r[10]), n(r[11]), n(r[12])
				out.held, out.auto, out.hasUnlocks = n(r[13]), n(r[14]) == 1, n(r[15]) == 1
			elseif kind == "R" then
				out.ranks[n(r[2])] = { rank = n(r[2]), need = n(r[3]), title = n(r[4]), name = J.Unescape(tostring(r[5] or "-")) }
			elseif kind == "U" then
				out.unlocks[n(r[2])] = J.Unescape(tostring(r[3] or "-"))
			elseif kind == "I" then
				out.items[n(r[2])] = n(r[3])
			elseif kind == "P" then
				table.insert(out.characters, { guid = n(r[2]), level = n(r[3]), class = n(r[4]), kills = n(r[5]), honor = n(r[6]), own = n(r[7]), me = n(r[8]) == 1, name = J.Unescape(tostring(r[9] or "-")) })
			end
		end
		if out.rank == nil then done(nil) return end
		rankCache.items, rankCache.ranks = out.items, out.ranks
		done(out)
	end)
end

-- Sync (grant 1: the account rank's titles now) and the Auto-sync setting (auto true or false; nil leaves it). done(granted) or done(nil).
local function syncRank(grant, auto, done)
	local autoField = auto == nil and "-" or (auto and "1" or "0")
	J.Request("PVPS", { grant and "1" or "0", autoField }, function (result)
		done(result and n(result.meta[1]) or nil)
	end)
end

-- Two lines on the tooltip of every item Buffian sells (the server's item list, from TofuBuffVendorRanks.h): the level-19 limit and the rank title it needs with its number ("Requires Master Sergeant (Rank 4)"; Chris, 2026-12-20), red when this character falls short. The server enforces both; these only show them.
local RED, WHITE = { 1, 0.125, 0.125 }, { 1, 1, 1 }
local function rankTooltip(tip)
	local _, itemLink = tip:GetItem()
	local id = itemLink and tonumber(itemLink:match("item:(%d+)"))
	local need = id and rankCache.items[id]
	if not need then return end
	local c = (UnitLevel("player") or 0) <= 19 and WHITE or RED
	tip:AddLine("Usable at level 19 and below", c[1], c[2], c[3])
	if need > 0 then
		local held = false
		for r = need, 14 do
			local t = rankCache.ranks[r]
			if t and IsTitleKnown(t.title) then held = true break end
		end
		local t = rankCache.ranks[need]
		c = held and WHITE or RED
		tip:AddLine("Requires " .. ((t and t.name ~= "" and t.name ~= "-") and (t.name .. " (Rank " .. need .. ")") or ("Rank " .. need)), c[1], c[2], c[3])
	end
	tip:Show()
end
for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
	if tip and tip.HookScript then tip:HookScript("OnTooltipSetItem", rankTooltip) end
end

-- The item list is asked for once after login, so the lines show before the tab is ever opened.
local rankAsked = false
J.On("READY", function ()
	if rankAsked then return end
	rankAsked = true
	J.After(8, function () loadRank(function () end) end)
end)

-- The Achievements tab's title list (TTL): { titles = { ... }, kills = lifetime honorable kills }, or nil when that tab's server part doesn't answer.
local function loadTitles(done)
	J.Request("TTL", nil, function (result)
		if not result then done(nil) return end
		local out = { titles = {}, kills = n(result.meta[2]) }
		for _, r in ipairs(result.rows) do
			table.insert(out.titles, {
				id = n(r[1]), bit = n(r[2]), known = n(r[3]) == 1, kind = tostring(r[4] or "-"), source = n(r[5]), need = n(r[6]),
				faction = tostring(r[7] or "-"), name = J.Unescape(tostring(r[8] or "-")), sourceName = J.Unescape(tostring(r[9] or "-")),
			})
		end
		done(out)
	end)
end

-- The Hunter List (PVPH): { on, guilds = { M = name, A = name }, hunters = { ... } }, or nil when the server doesn't answer.
local function loadHunters(done)
	J.Request("PVPH", nil, function (result)
		if not result then done(nil) return end
		local out = { on = n(result.meta[2]) == 1, guilds = {}, hunters = {} }
		for _, r in ipairs(result.rows) do
			if r[1] == "N" then
				out.guilds[tostring(r[2])] = J.Unescape(tostring(r[3] or "-"))
			elseif r[1] == "H" then
				table.insert(out.hunters, {
					tier = tostring(r[2] or "M"), guid = n(r[3]), level = n(r[4]), class = n(r[5]), race = n(r[6]), online = n(r[7]) == 1, hunting = n(r[8]) == 1,
					kills = n(r[9]), deaths = n(r[10]), first = n(r[11]), zone = J.Unescape(tostring(r[12] or "-")), name = J.Unescape(tostring(r[13] or "-")),
				})
			end
		end
		done(out)
	end)
end

-- The client's PvP achievement categories: the "Player vs. Player" category and its children, as { id, name, parent }.
local function pvpCategories()
	local ok, ids = pcall(GetCategoryList)
	if not ok or type(ids) ~= "table" then return {}, nil end
	local root
	for _, id in ipairs(ids) do
		local okc, name, parent = pcall(GetCategoryInfo, id)
		if okc and name == "Player vs. Player" and (parent or -1) == -1 then root = id break end
	end
	if not root then return {}, nil end
	local out, set = {}, { [root] = true }
	for _, id in ipairs(ids) do
		local okc, name, parent = pcall(GetCategoryInfo, id)
		if okc and (id == root or parent == root) then
			table.insert(out, { id = id, name = name or ("Category " .. id), parent = parent })
			set[id] = true
		end
	end
	return out, set
end

-- Every achievement the client lists in a category: { id, name, completed }.
local function categoryAchievements(cat)
	local list = {}
	local ok, total = pcall(GetCategoryNumAchievements, cat)
	if not ok then return list end
	for i = 1, total or 0 do
		local oka, id, name, _, completed = pcall(GetAchievementInfo, cat, i)
		if oka and id then table.insert(list, { id = id, name = name or ("Achievement " .. id), completed = completed and true or false }) end
	end
	return list
end

local function statistic(id)
	if not id or id == 0 then return nil end
	local ok, value = pcall(GetStatistic, id)
	if not ok or value == nil then return nil end
	local v = tonumber((tostring(value):gsub("[^%d]", "")))
	return v or 0
end

local function titleText(t)
	local name = t.name ~= "" and t.name ~= "-" and t.name or ((GetTitleName and GetTitleName(t.bit)) or ("Title " .. t.id))
	return (name:gsub("%%s", UnitName("player") or ""):gsub("^%s+", ""):gsub("[%s,]+$", ""))
end

local function titleBareName(t)
	return ((t.name or ""):gsub("%%s", ""):gsub("^[%s,]+", ""):gsub("[%s,]+$", ""))
end

-----------------------------------------
-- the page

local function build(panel)
	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(560)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	-- header line: honor, arena points, kills
	local head = J.CreateInset(body)
	head:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	head:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
	head:SetHeight(30)
	local headText = head:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	headText:SetPoint("LEFT", head, "LEFT", 12, 0)
	headText:SetPoint("RIGHT", head, "RIGHT", -12, 0)
	headText:SetJustifyH("LEFT")

	-- the section list on the left
	local nav = J.CreateInset(body)
	nav:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
	nav:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	nav:SetWidth(150)
	local navButtons = {}

	-- the section itself
	local area = J.CreateScrollArea(body)
	area:SetPoint("TOPLEFT", nav, "TOPRIGHT", 10, -4)
	area:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -22, 0)
	local content = area.content

	local fonts = J.CreatePool(function ()
		local fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetJustifyH("LEFT")
		return fs
	end)
	local links = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, content)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
		b.text:SetJustifyH("LEFT")
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		return b
	end)
	local bars = J.CreatePool(function ()
		local bar = CreateFrame("StatusBar", nil, content)
		bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		bar:SetHeight(14)
		bar.bg = bar:CreateTexture(nil, "BACKGROUND")
		bar.bg:SetAllPoints(bar)
		bar.bg:SetTexture(0, 0, 0, 0.5)
		bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bar.text:SetPoint("CENTER", bar, "CENTER", 0, 0)
		return bar
	end)
	local insets = J.CreatePool(function ()
		local f = J.CreateInset(content)
		f:SetFrameLevel(content:GetFrameLevel())
		return f
	end)

	local data, titles, rk
	local ladderAll, accountAll = false, false
	local hunters, huntersLoading = nil, false
	local hunterFilter = "all"
	local loading = false
	local current = "rank"
	local y, width = 0, 600

	-- layout helpers: everything is placed top to bottom at y, indented by x
	local function line(str, font, x, r, g, b)
		local fs = fonts:Get()
		fs:SetFontObject(font or GameFontHighlightSmall)
		fs:SetTextColor(r or 1, g or 1, b or 1)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", content, "TOPLEFT", x or 0, y)
		fs:SetWidth(width - (x or 0))
		fs:SetText(str)
		y = y - fs:GetStringHeight() - 4
		return fs
	end
	local function heading(str)
		if y < 0 then y = y - 6 end
		line(str, GameFontNormalLarge, 0, 1, 0.82, 0)
		y = y - 2
	end
	local function link(str, x, onClick, tip)
		local b = links:Get()
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", content, "TOPLEFT", x or 0, y)
		b:SetWidth(width - (x or 0))
		b.text:SetWidth(width - (x or 0))
		b.text:SetText(str)
		b:SetHeight(b.text:GetStringHeight() + 2)
		b:SetScript("OnClick", onClick)
		J.SetTooltip(b, tip or "Click to open it.")
		y = y - b:GetHeight() - 3
		return b
	end
	local function bar(value, max, label, x, r, g, b)
		local s = bars:Get()
		s:ClearAllPoints()
		s:SetPoint("TOPLEFT", content, "TOPLEFT", x or 0, y)
		s:SetWidth(math.min(380, width - (x or 0)))
		s:SetMinMaxValues(0, math.max(1, max))
		s:SetValue(math.min(value, max))
		s:SetStatusBarColor(r or 0.9, g or 0.7, b or 0.1)
		s.text:SetText(label)
		y = y - 20
		return s
	end
	local function box(startY)
		-- a card behind everything placed since startY
		local f = insets:Get()
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", content, "TOPLEFT", -6, startY + 6)
		f:SetWidth(width + 12)
		f:SetHeight(startY - y + 6)
		y = y - 14
		return f
	end

	local function openAchievement(id)
		return function () if Journal.OpenAchievement then Journal.OpenAchievement(id) end end
	end

	-----------------------------------------
	-- the sections

	-- Vanilla ranks for the character's faction, lowest first.
	local function ranks()
		local list = {}
		if not titles then return list end
		for _, t in ipairs(titles.titles) do
			if t.kind == "H" and (t.faction == data.team or t.faction == "-") then table.insert(list, t) end
		end
		table.sort(list, function (a, b) return a.need < b.need end)
		return list
	end

	local selectSection, renderSection

	-- place one text at an exact spot (columns, tiles); returns its height
	local function cell(str, x, top, w, font, r, g, b)
		local fs = fonts:Get()
		fs:SetFontObject(font or GameFontHighlightSmall)
		fs:SetTextColor(r or 1, g or 1, b or 1)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", content, "TOPLEFT", x, top)
		fs:SetWidth(w)
		fs:SetText(str)
		return fs:GetStringHeight()
	end
	local function row(cols, font, r, g, b)
		local h = 0
		for _, col in ipairs(cols) do
			h = math.max(h, cell(col[1], col[2], y, col[3], font, col[4] or r, col[5] or g, col[6] or b))
		end
		y = y - h - 4
	end

	local function rankName(r)
		local t = rk and rk.ranks[r]
		return t and t.name ~= "" and t.name or ("Rank " .. r)
	end

	-- the bar of the account's kills toward the next rank
	local function rankBar()
		local nextRank = rk.ranks[rk.rank + 1]
		local s
		if nextRank then
			local base = rk.rank > 0 and rk.ranks[rk.rank].need or 0
			s = bar(rk.kills - base, nextRank.need - base, J.Number(rk.kills) .. " / " .. J.Number(nextRank.need) .. " honorable kills", 0)
		else
			s = bar(1, 1, J.Number(rk.kills) .. " honorable kills", 0)
		end
		J.SetTooltip(s, "Your account's rank: the honorable kills of all your characters, added up. Every kill counts, bots included.")
		s:EnableMouse(true)
	end

	local function classColored(name, class)
		local file = CLASS_FILE[class]
		local c = file and RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
		return c and string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), name) or name
	end

	local function doSync(grant, auto)
		syncRank(grant, auto, function (granted)
			if grant then
				if granted == nil then
					J.Print("Sync didn't answer. Try again in a moment.")
				elseif granted > 0 then
					J.Print(string.format("Sync: %d rank title%s added to this character.", granted, granted == 1 and "" or "s"))
				else
					J.Print("Sync: this character already has every rank title your account has earned.")
				end
			end
			loadRank(function (k)
				if k then rk = k end
				if panel:IsVisible() and (current == "rank" or current == "overview") then renderSection() end
			end)
		end)
	end

	local function syncLinks()
		link("|cffffd200Sync now|r", 0, function () doSync(true, nil) end, "Give this character every rank title your account has earned. Honor and honorable kills stay with each character.")
		link((rk.auto and "|cff40ff40[on]|r" or "|cff808080[off]|r") .. " Auto-sync", 0, function () doSync(false, not rk.auto) end,
			"When on, this character gets your account's rank titles at login and after each honorable kill.")
	end

	local function rankCard()
		local start = y
		line("Rank", GameFontNormalLarge, 0, 1, 0.82, 0)
		if not rk then
			line("Your rank couldn't be loaded. Try again in a moment.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
		elseif not rk.on then
			line("Honor ranks are off on this server.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
		else
			line(rk.rank > 0 and string.format("Rank %d: %s", rk.rank, rankName(rk.rank)) or "No rank yet.", GameFontHighlight)
			rankBar()
			link("Open the Rank section", 0, function () selectSection("rank") end, "Your rank ladder, your account's characters, and Sync.")
		end
		box(start)
	end

	local function rankSection()
		if not rk then
			line("Your rank couldn't be loaded. Try again in a moment.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
			return
		end
		if not rk.on then
			line("Honor ranks are off on this server.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
			return
		end

		-- out of sync: the account has a rank this character's titles don't show
		if rk.held < rk.rank then
			local start = y
			local holds = rk.held > 0 and string.format("%s (rank %d)", rankName(rk.held), rk.held) or "no rank title"
			line(string.format("This character is out of sync with your account: it holds %s, and your account is %s (rank %d).", holds, rankName(rk.rank), rk.rank), GameFontHighlight, 0, 1, 0.82, 0)
			line(string.format("Sync to get the titles, so Buffian sells you rank %d items.", rk.rank), GameFontHighlightSmall, 0, 0.9, 0.9, 0.9)
			syncLinks()
			box(start)
		end

		-- the rank, the account's honor, and the bar
		local start = y
		line(rk.rank > 0 and string.format("Rank %d: %s", rk.rank, rankName(rk.rank)) or "No rank yet", GameFontNormalLarge, 0, 1, 0.82, 0)
		line(J.Number(rk.honor) .. " honor held across your account", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
		rankBar()
		if rk.held >= rk.rank then syncLinks() end
		box(start)

		-- four tiles: the account, this character, today, yesterday
		start = y
		local w = math.floor(width / 4)
		local tiles = {
			{ "Account", J.Number(rk.kills) .. " honorable kills", J.Number(rk.honor) .. " honor" },
			{ "This character", J.Number(rk.ownKills) .. " honorable kills", J.Number(rk.ownHonor) .. " / " .. J.Number(rk.honorCap) .. " honor" },
			{ "Today", J.Number(rk.todayKills) .. " honorable kills", J.Number(rk.todayHonor) .. " honor" },
			{ "Yesterday", J.Number(rk.yesterdayKills) .. " honorable kills", J.Number(rk.yesterdayHonor) .. " honor" },
		}
		local tallest = 0
		for i, t in ipairs(tiles) do
			local x = (i - 1) * w
			local h = cell(t[1], x, y, w - 8, GameFontNormalSmall, 0.75, 0.75, 0.75)
			h = h + 3 + cell(t[2], x, y - h - 3, w - 8, GameFontHighlight)
			h = h + 3 + cell(t[3], x, y - h - 3, w - 8, GameFontHighlightSmall)
			tallest = math.max(tallest, h)
		end
		y = y - tallest - 4
		box(start)

		-- the ladder: two ranks either side of this one, or all 14
		start = y
		line("Rank ladder", GameFontNormalLarge, 0, 1, 0.82, 0)
		link(ladderAll and "Collapse" or "Expand (ranks 1 to 14)", 0, function () ladderAll = not ladderAll renderSection() end,
			ladderAll and "Show only the ranks around yours." or "Show every rank.")
		local cols = rk.hasUnlocks and { 0, 50, 230, 320 } or { 0, 50, 260 }
		local unlockW = width - 320
		local headCols = { { "Rank", cols[1], 46 }, { "Title", cols[2], cols[3] - cols[2] - 4 }, { "Kills", cols[3], 86 } }
		if rk.hasUnlocks then table.insert(headCols, { "Unlocks (level 19 bracket)", cols[4], unlockW }) end
		row(headCols, GameFontNormalSmall, 0.75, 0.75, 0.75)
		local lo, hi = 1, 14
		if not ladderAll then
			lo = math.max(1, rk.rank - 2)
			hi = math.min(14, math.max(rk.rank, 1) + 2)
		end
		for r = lo, hi do
			local t = rk.ranks[r]
			if t then
				local cr, cg, cb = 0.55, 0.55, 0.55
				local mark = ""
				if r == rk.rank then cr, cg, cb, mark = 1, 0.82, 0, "  (your rank)"
				elseif r < rk.rank then cr, cg, cb = 0.4, 1, 0.4 end
				local cells = { { tostring(r), cols[1], 46 }, { rankName(r) .. mark, cols[2], cols[3] - cols[2] - 4 }, { J.Number(t.need), cols[3], 86 } }
				if rk.hasUnlocks then table.insert(cells, { rk.unlocks[r] or "Nothing", cols[4], unlockW }) end
				row(cells, GameFontHighlightSmall, cr, cg, cb)
			end
		end
		box(start)

		-- the account's characters: the top 3 by kills, or all
		start = y
		local list = {}
		for _, c in ipairs(rk.characters) do table.insert(list, c) end
		table.sort(list, function (a, b)
			if a.kills ~= b.kills then return a.kills > b.kills end
			return a.name < b.name
		end)
		line("Your account", GameFontNormalLarge, 0, 1, 0.82, 0)
		if #list > 3 then
			link(accountAll and "Show the top 3" or string.format("Show all (%d)", #list), 0, function () accountAll = not accountAll renderSection() end,
				"Every character on your account and what it adds to your rank.")
		end
		row({ { "Character", 0, 220 }, { "Kills", 230, 80 }, { "Honor", 320, 80 }, { "Own rank", 410, width - 410 } }, GameFontNormalSmall, 0.75, 0.75, 0.75)
		for i, c in ipairs(list) do
			if not accountAll and i > 3 then break end
			local own = c.own > 0 and string.format("%d %s", c.own, rankName(c.own)) or "-"
			row({
				{ string.format("%s  %d%s", classColored(c.name, c.class), c.level, c.me and "  (you)" or ""), 0, 220 },
				{ J.Number(c.kills), 230, 80 }, { J.Number(c.honor), 320, 80 }, { own, 410, width - 410 },
			}, GameFontHighlightSmall)
		end
		line("Own rank: the rank a character's own kills would give it alone.", GameFontHighlightSmall, 0, 0.6, 0.6, 0.6)
		box(start)
	end

	local function teamLines(t, withMembers)
		line(string.format("%dv%d: %s", t.size, t.size, t.name), GameFontHighlight, 8)
		line(string.format("Team rating %d.  This week %d games, %d wins.  This season %d games, %d wins.", t.rating, t.weekGames, t.weekWins, t.seasonGames, t.seasonWins), GameFontHighlightSmall, 16, 0.85, 0.85, 0.85)
		if withMembers then
			table.sort(t.members, function (a, b) return a.rating > b.rating end)
			for _, m in ipairs(t.members) do
				local file = CLASS_FILE[m.class]
				local c = file and RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
				local name = c and string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), m.name) or m.name
				line(string.format("%s  personal rating %d, %d of %d won this season", name, m.rating, m.seasonWins, m.seasonGames), GameFontHighlightSmall, 24)
			end
		end
	end

	local function arenaCard(withMembers)
		local start = y
		line("Arena", GameFontNormalLarge, 0, 1, 0.82, 0)
		if data.arena.locked then
			line(lockText(data.arena.era), GameFontHighlightSmall)
		elseif #data.teams == 0 then
			line("You have no arena team yet. Make one with an Arena Organizer in a capital city or Dalaran.", GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
		else
			table.sort(data.teams, function (a, b) return a.size < b.size end)
			for _, t in ipairs(data.teams) do teamLines(t, withMembers) end
		end
		box(start)
	end

	-- The Vault of Archavon follows Wintergrasp: open to the holder's faction, closed while the battle is on.
	local function vaultText()
		local wg = data.wg or {}
		if wg.war then return "|cffff8040Vault of Archavon: closed while the battle is on.|r" end
		if wg.defender == data.team then return "|cff40ff40Vault of Archavon: open to your faction.|r" end
		return "|cffff5555Vault of Archavon: closed to your faction until it takes Wintergrasp.|r"
	end

	local function wintergraspCard()
		local start = y
		line("Wintergrasp", GameFontNormalLarge, 0, 1, 0.82, 0)
		local wg = data.wg
		if not wg or not wg.loaded then
			line("Off on this server.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
		elseif wg.locked then
			line(lockText(wg.era), GameFontHighlightSmall)
		else
			line("Held by " .. factionName(wg.defender) .. ".", GameFontHighlight)
			if wg.war then
				line("The battle is on: " .. J.Duration(wg.seconds) .. " left.", GameFontHighlightSmall, 0, 1, 0.5, 0.2)
			else
				line("Next battle in " .. J.Duration(wg.seconds) .. ".", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
			end
			line(vaultText(), GameFontHighlightSmall)
		end
		box(start)
	end

	local function gurubashiLines()
		local g = data.gurubashi
		if not g or not g.valid then
			line("Off on this server.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
			return
		end
		if g.locked then
			line(lockText(g.era), GameFontHighlightSmall)
			return
		end
		if g.chests > 0 then
			line("A chest is waiting in the arena. First to open it takes it.", GameFontHighlight, 0, 0.4, 1, 0.4)
		elseif g.running then
			line("Short John Mithril is on his way with the chest.", GameFontHighlight, 0, 1, 0.82, 0)
		else
			line("No chest right now.", GameFontHighlight, 0, 0.85, 0.85, 0.85)
		end
		line("Next run in " .. J.Duration(g.seconds) .. ". Short John Mithril brings a chest every 3 hours; it holds the Arena Master trinket.", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
	end

	local function gurubashiCard()
		local start = y
		line("Gurubashi Arena", GameFontNormalLarge, 0, 1, 0.82, 0)
		gurubashiLines()
		box(start)
	end

	local function callToArmsLines()
		local now, nextOne
		for _, c in ipairs(data.callToArms) do
			if c.active then now = c
			elseif not nextOne or c.seconds < nextOne.seconds then nextOne = c end
		end
		if now then
			line("This weekend: " .. now.name .. " (bonus honor, " .. J.Duration(now.seconds) .. " left).", GameFontHighlight, 0, 0.4, 1, 0.4)
		else
			line("No Call to Arms right now.", GameFontHighlight, 0, 0.85, 0.85, 0.85)
		end
		if nextOne then
			line("Next: " .. nextOne.name .. " in " .. J.Duration(nextOne.seconds) .. ".", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
		end
	end

	local function countTitles()
		if not titles then return nil end
		local _, set = pvpCategories()
		local known, total = 0, 0
		for _, t in ipairs(titles.titles) do
			local pvp = t.kind == "H" and (t.faction == data.team or t.faction == "-") or t.kind == "X"
			if not pvp and t.kind == "A" and set then
				local ok, cat = pcall(GetAchievementCategory, t.source)
				pvp = ok and set[cat] or false
			end
			if pvp then
				total = total + 1
				if t.known then known = known + 1 end
			end
		end
		return known, total
	end

	local function countAchievements()
		local cats = pvpCategories()
		local done, total = 0, 0
		for _, c in ipairs(cats) do
			for _, a in ipairs(categoryAchievements(c.id)) do
				total = total + 1
				if a.completed then done = done + 1 end
			end
		end
		return done, total
	end


	local function overview()
		rankCard()
		arenaCard(false)
		wintergraspCard()
		gurubashiCard()
		if #data.callToArms > 0 then
			local start = y
			line("Call to Arms", GameFontNormalLarge, 0, 1, 0.82, 0)
			callToArmsLines()
			box(start)
		end
		local done, total = countAchievements()
		link(string.format("PvP achievements: %d / %d", done, total), 0, function () selectSection("achievements") end, "Click to see them.")
		local known, totalT = countTitles()
		if known then
			link(string.format("PvP titles: %d / %d", known, totalT), 0, function () selectSection("titles") end, "Click to see them.")
		end
	end

	-- The achievements in a category the client names like this battleground: { done, total, list }.
	local function bgAchievements(name)
		local cats = pvpCategories()
		for _, c in ipairs(cats) do
			if c.name == name then
				local list = categoryAchievements(c.id)
				local done = 0
				for _, a in ipairs(list) do if a.completed then done = done + 1 end end
				return done, #list
			end
		end
		return nil
	end

	local function marksOf(group)
		for _, c in ipairs(data.currencies) do
			if c.group == group then return c end
		end
	end

	local function battlegrounds()
		if #data.callToArms > 0 then
			local start = y
			line("Call to Arms", GameFontNormalLarge, 0, 1, 0.82, 0)
			callToArmsLines()
			box(start)
		end
		for _, bg in ipairs(data.battlegrounds) do
			local start = y
			line(bg.name, GameFontNormalLarge, 0, 1, 0.82, 0)
			if bg.minLevel > 0 then line(string.format("Levels %d to %d", bg.minLevel, bg.maxLevel), GameFontHighlightSmall, 0, 0.8, 0.8, 0.8) end
			if bg.locked then line(lockText(bg.era), GameFontHighlightSmall) end
			local played, won = statistic(bg.played), statistic(bg.won)
			if played or won then
				line(string.format("Played %s, won %s", J.Number(played or 0), J.Number(won or 0)), GameFontHighlight)
			end
			local done, total = bgAchievements(bg.name)
			if done then line(string.format("Achievements: %d / %d", done, total), GameFontHighlightSmall) end
			local mark = marksOf(bg.type)
			if mark then line(string.format("%s: %s", mark.name, J.Number(mark.count)), GameFontHighlightSmall) end
			box(start)
		end
	end

	local function arena()
		local start = y
		line(string.format("Arena season %d", data.season), GameFontNormalLarge, 0, 1, 0.82, 0)
		line("Season titles (Gladiator, Duelist, Rival, Challenger, and the rest) are given only when a season ends. This server doesn't end seasons, so they are unobtainable here.", GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
		box(start)
		arenaCard(true)
		heading("Arena achievements")
		local done, total = bgAchievements("Arena")
		if done then
			local cats = pvpCategories()
			for _, c in ipairs(cats) do
				if c.name == "Arena" then
					for _, a in ipairs(categoryAchievements(c.id)) do
						link((a.completed and "|cff40ff40" or "|cff808080") .. a.name .. "|r", 8, openAchievement(a.id))
					end
				end
			end
		else
			line("None found.", GameFontHighlightSmall, 8, 0.7, 0.7, 0.7)
		end
	end

	-- The zone's world state lines (the capture bars' text), while the player is in it.
	local function worldStateLines()
		local out = {}
		local okn, count = pcall(GetNumWorldStateUI)
		if not okn or not count then return out end
		for i = 1, count do
			local ok, _, state, text = pcall(GetWorldStateUIInfo, i)
			if ok and state and state > 0 and text and text ~= "" then table.insert(out, text) end
		end
		return out
	end

	local function zoneCard(name, key, loaded, locked, era, extra)
		local start = y
		line(name, GameFontNormalLarge, 0, 1, 0.82, 0)
		if not loaded then
			line("Off on this server.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
		elseif locked then
			line(lockText(era), GameFontHighlightSmall)
		else
			if extra then extra() end
			if WORLD_GIVES[key] then line(WORLD_GIVES[key], GameFontHighlightSmall, 0, 0.85, 0.85, 0.85) end
			for _, c in ipairs(data.currencies) do
				if c.group == key then line(string.format("%s: %s", c.name, J.Number(c.count)), GameFontHighlightSmall, 8) end
			end
		end
		box(start)
	end

	local function world()
		local wg = data.wg or {}
		zoneCard("Wintergrasp", "WG", wg.loaded, wg.locked, wg.era or 0, function ()
			line("Held by " .. factionName(wg.defender) .. (wg.war and (". The battle is on: " .. J.Duration(wg.seconds) .. " left.") or (". Next battle in " .. J.Duration(wg.seconds) .. ".")), GameFontHighlight)
			line(vaultText(), GameFontHighlightSmall)
		end)
		gurubashiCard()
		local here = GetRealZoneText and GetRealZoneText() or ""
		for _, z in ipairs(data.zones) do
			zoneCard(z.name, z.key, z.loaded, z.locked, z.era, function ()
				if here == z.name then
					local lines = worldStateLines()
					if #lines > 0 then
						for _, l in ipairs(lines) do line(l, GameFontHighlight) end
					else
						line("No objective is being fought over right now.", GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
					end
				else
					line("Visit the zone to see who holds it.", GameFontHighlightSmall, 0, 0.7, 0.7, 0.7)
				end
			end)
		end
	end

	local function titleSection(name, list, sourceText)
		if #list == 0 then return end
		heading(name)
		for _, t in ipairs(list) do
			local mark = t.known and "|cff40ff40" or "|cff808080"
			local text = mark .. titleText(t) .. "|r  |cffb0b0b0" .. sourceText(t) .. "|r"
			if t.kind == "A" then
				link(text, 8, openAchievement(t.source))
			else
				line(text, GameFontHighlightSmall, 8)
			end
		end
	end

	local function titleSectionAll()
		if not titles then
			line("The titles come from the Achievements tab, and its server part isn't answering.", GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
			return
		end
		local rankList = ranks()
		if #rankList > 0 then
			heading("Honor ranks")
			line("Every honorable kill counts toward your rank, bots included. Ranks are kept for life.", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
			for _, t in ipairs(rankList) do
				local mark = t.known and "|cff40ff40" or "|cff808080"
				line(mark .. titleText(t) .. "|r", GameFontHighlight, 8)
				if not t.known then bar(data.kills, t.need, J.Number(math.min(data.kills, t.need)) .. " / " .. J.Number(t.need), 16) end
			end
		end
		local cats, set = pvpCategories()
		local catName = {}
		for _, c in ipairs(cats) do catName[c.id] = c.name end
		local season, battleground, arenaList = {}, {}, {}
		for _, t in ipairs(titles.titles) do
			if t.kind == "X" or ARENA_SEASON_TITLES[titleBareName(t)] then
				table.insert(season, t)
			elseif t.kind == "A" and set then
				local ok, cat = pcall(GetAchievementCategory, t.source)
				if ok and set[cat] then
					if catName[cat] == "Arena" then table.insert(arenaList, t) else table.insert(battleground, t) end
				end
			end
		end
		local function achievementSource(t)
			return "Achievement: " .. (t.sourceName ~= "" and t.sourceName ~= "-" and t.sourceName or ("#" .. t.source))
		end
		titleSection("Battleground and world PvP titles", battleground, achievementSource)
		titleSection("Arena titles", arenaList, achievementSource)
		titleSection("Arena season titles", season, function () return "Unobtainable" end)
	end

	local function achievements()
		local cats = pvpCategories()
		if #cats == 0 then
			line("The client has no Player vs. Player achievement category.", GameFontHighlightSmall, 0, 0.8, 0.8, 0.8)
			return
		end
		for _, c in ipairs(cats) do
			local list = categoryAchievements(c.id)
			if #list > 0 then
				local done = 0
				for _, a in ipairs(list) do if a.completed then done = done + 1 end end
				heading(string.format("%s  (%d / %d)", c.name, done, #list))
				for _, a in ipairs(list) do
					link((a.completed and "|cff40ff40" or "|cffc0c0c0") .. a.name .. "|r", 8, openAchievement(a.id))
				end
			end
		end
	end

	local function gear()
		line("Coming soon.", GameFontNormalHuge, 0)
		line("PvP gear by season will show here once the Gear tab is built.", GameFontHighlight, 0, 0.85, 0.85, 0.85)
	end

	local function currencies()
		heading("Honor and arena points")
		line(string.format("Honor: %s / %s", J.Number(data.honor), J.Number(data.honorCap)), GameFontHighlight, 8)
		line(string.format("Arena points: %s / %s", J.Number(data.arenaPoints), J.Number(data.arenaCap)), GameFontHighlight, 8)
		line("Honor and arena points buy PvP gear from the vendors in the capital cities, Dalaran, and Wintergrasp.", GameFontHighlightSmall, 8, 0.85, 0.85, 0.85)
		heading("Marks and tokens")
		for _, c in ipairs(data.currencies) do
			local use = CURRENCY_USE[c.group]
			line(string.format("%s: %s", c.name, J.Number(c.count)) .. (use and ("  |cffb0b0b0(" .. use .. ")|r") or ""), GameFontHighlight, 8)
		end
	end

	local HUNTER_FILTERS = {
		{ key = "all", name = "All" },
		{ key = "notkilled", name = "Not killed yet" },
		{ key = "killed", name = "Killed" },
		{ key = "hunting", name = "Hunting now" },
	}

	local function hunterShown(h)
		if hunterFilter == "notkilled" then return h.kills == 0 end
		if hunterFilter == "killed" then return h.kills > 0 end
		if hunterFilter == "hunting" then return h.hunting end
		return true
	end

	local function hunterRow(h)
		local file = CLASS_FILE[h.class]
		local c = file and RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
		local name = c and string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), h.name) or h.name
		local mark = h.kills > 0 and "|cff40ff40[x]|r " or "|cff808080[ ]|r "
		local faction = RACE_FACTION[h.race]
		local text = string.format("%s%s  level %d %s", mark, name, h.level, faction and factionName(faction) or "")
		local fs = line(text, GameFontHighlight, 8)
		local detail = string.format("Killed %d / Killed you %d", h.kills, h.deaths)
		if h.first > 0 then detail = detail .. "  |cffb0b0b0first kill " .. (date and date("%m/%d/%y", h.first) or "") .. "|r" end
		if h.hunting then
			detail = detail .. "  |cffff8040hunting in " .. h.zone .. "|r"
		elseif not h.online then
			detail = detail .. "  |cff808080offline|r"
		end
		line(detail, GameFontHighlightSmall, 32, 0.85, 0.85, 0.85)
		return fs
	end

	local function hunterSection()
		if not hunters then
			line(huntersLoading and "Loading the Hunter List..." or "The Hunter List couldn't be loaded. Open this section again in a moment.", GameFontHighlight, 0, 0.8, 0.8, 0.8)
			return
		end
		line("Every ganker bot on the server: map gankers hunt the map they're on, assassins travel to their victims. A ganker is checked off the first time you kill it; kills and deaths count from the day this list was added, and your pet's or totem's kills count as yours.", GameFontHighlightSmall, 0, 0.85, 0.85, 0.85)
		if not hunters.on then
			line("Gankers are off on this server right now.", GameFontHighlight, 0, 1, 0.5, 0.2)
		end
		for _, f in ipairs(HUNTER_FILTERS) do
			link((f.key == hunterFilter and "|cffffd200> " or "  ") .. f.name .. (f.key == hunterFilter and "|r" or ""), 0, function () hunterFilter = f.key renderSection() end, "Show " .. f.name:lower() .. ".")
		end
		local groups = { { tier = "M", title = "Map gankers" }, { tier = "A", title = "Assassins" } }
		for _, g in ipairs(groups) do
			local list, done = {}, 0
			for _, h in ipairs(hunters.hunters) do
				if h.tier == g.tier then
					if h.kills > 0 then done = done + 1 end
					if hunterShown(h) then table.insert(list, h) end
				end
			end
			local count = 0
			for _, h in ipairs(hunters.hunters) do if h.tier == g.tier then count = count + 1 end end
			heading(string.format("%s (%s)  %d / %d", g.title, hunters.guilds[g.tier] or (g.tier == "M" and "Clanker Gankers" or "The Dark Brotherhood"), done, count))
			table.sort(list, function (a, b)
				if a.hunting ~= b.hunting then return a.hunting end
				if a.level ~= b.level then return a.level > b.level end
				return a.name < b.name
			end)
			if #list == 0 then line(count == 0 and "None." or "None match the filter.", GameFontHighlightSmall, 8, 0.7, 0.7, 0.7) end
			for _, h in ipairs(list) do hunterRow(h) end
		end
	end

	local function hunterEntry()
		if not hunters and not huntersLoading then
			huntersLoading = true
			loadHunters(function (h)
				huntersLoading = false
				hunters = h
				if current == "hunters" then renderSection() end
			end)
		end
		hunterSection()
	end

	local RENDER = {
		rank = rankSection,
		hunters = hunterEntry,
		overview = overview, battlegrounds = battlegrounds, arena = arena, world = world,
		titles = titleSectionAll, achievements = achievements, gear = gear, currencies = currencies,
	}

	renderSection = function ()
		fonts:Reset()
		links:Reset()
		bars:Reset()
		insets:Reset()
		y = 0
		width = math.max(400, (area:GetWidth() or 640) - 16)
		for key, b in pairs(navButtons) do
			if key == current then b:LockHighlight() else b:UnlockHighlight() end
		end
		local ok, err = pcall(RENDER[current] or overview)
		if not ok then line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		area:SetContentHeight(-y + 8)
	end

	selectSection = function (key)
		current = key
		area:ScrollToTop()
		renderSection()
	end

	local navY = -8
	for _, s in ipairs(SECTIONS) do
		local b = J.CreateButton(nav, s.name, 134, 24)
		b:SetPoint("TOP", nav, "TOP", 0, navY)
		b:SetScript("OnClick", function () selectSection(s.key) end)
		navButtons[s.key] = b
		navY = navY - 28
	end

	local function render()
		if not J.serverReady then
			body:Hide()
			status:SetText(J.noServer and "The journal's server part isn't answering." or "Loading...")
			status:Show()
			return
		end
		if not data then
			body:Hide()
			status:SetText("Loading your PvP record...")
			status:Show()
			if loading then return end
			loading = true
			loadPvp(function (d)
				if not d then
					loading = false
					status:SetText("Your PvP record couldn't be loaded. Try again in a moment.")
					return
				end
				loadTitles(function (t)
					loadRank(function (k)
						loading = false
						data, titles, rk = d, t, k
						render()
					end)
				end)
			end)
			return
		end
		status:Hide()
		body:Show()
		headText:SetText(string.format("Honor %s / %s     Arena points %s / %s     Lifetime honorable kills %s     Today %s",
			J.Number(data.honor), J.Number(data.honorCap), J.Number(data.arenaPoints), J.Number(data.arenaCap), J.Number(data.kills), J.Number(data.today)))
		renderSection()
	end

	panel.Render = function ()
		-- Honor, kills, teams, and Wintergrasp change as you play: ask again each time the tab is shown.
		data, titles, rk, hunters = nil, nil, nil, nil
		render()
	end

	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
end

Journal.TofuTab("pvp", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p) if p.Render then p.Render() end end,
})
