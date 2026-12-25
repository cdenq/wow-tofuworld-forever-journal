-- Tofu Worldview fork: what the sub-tabs of Accomplishments share (claude/cj/achievements.md): the account's achievements, whose records count (views), and the stock achievement window's look. Loads before TofuAchievements.lua, TofuStatistics.lua, TofuTitles.lua, TofuChallenges.lua, and TofuProgression.lua. Server: src/JournalTofuAchievements.cpp.
--
--   A.Load(done)                     the achievement list with who on the account has each; done(true) or done(false)
--   A.entries, A.byId                entries { id, flags, faction, scope, era, doneHere, first, by } for the shared done helpers (Widgets.lua); scope "faction": PvP, each faction's progress on its own
--   A.Info(id)                       the client's name, points, description, icon, reward, category, completed, and date
--   A.Count(list, view)              done, total
--   A.DateIn(entry, view)            "MM/DD/YY" and a sortable number, for the view's first earner
--   A.AmountIn(entry, view)          have, need, kind, of: progress toward an achievement that asks for more than one of something
--   entry.twin, A.VersionFor(e, side)   the other faction's version of a one-faction achievement; the version a faction can earn
--   A.LoadRewards(done)              asks once per session for what every achievement gives; A.RewardOf(id): nil until the server answered (an older one never does), false for none, else { item, quality, itemName, once, title, buff, buffName }
--   A.series                         { [achievement id] = series }, a series { root, list }: the steps in order
--   A.CreateTopBar(body, key, fn)    the row above a page (search, Filter); registers the four views with core's master view; bar.view() the view shown; fn() when the master view changes
--   A.CreateRail(parent, fn)         the category list at the left (core's J.CreateRail): rail:Set(tree, selected)
--   A.CreateRecent(parent)           the Recently earned card: recent:Set(list)
--   A.CreateList(parent, kinds)      a scrolling list that only draws what is visible: list:Set(items), items { kind, height, ... }
--   A.CreatePlate, A.CreateMini      an achievement plate and the summary page's small one: plate:Fill(spec)
--   A.CreateCell                     the Achievements list's card, border only, with a progress bar or an earned line
--   A.CreateDetail(parent, top)      the panel at the right: detail:Show(blocks), detail:SetFooter(text, tip)
--
-- The art is the client's own (Interface\AchievementFrame), with the sizes and colors of Blizzard_AchievementUI.

local J = Journal
local setShown = J.SetShown

local A = {}
J.Accomplish = A

A.FLAG_STATISTIC, A.FLAG_REALM_FIRST, A.FLAG_FEAT, A.FLAG_TOFU, A.FLAG_RETAIL = 0x01, 0x02, 0x04, 0x08, 0x10
A.TOP = 30 -- height of the row with the view buttons, search, and filter

local ART = "Interface\\AchievementFrame\\"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

function A.Has(flags, bit_) return bit.band(flags or 0, bit_) ~= 0 end

function A.MyFaction()
	local f = UnitFactionGroup("player")
	return f == "Alliance" and "A" or f == "Horde" and "H" or nil
end

-----------------------------------------
-- the client's side of an achievement

local infos = {}
A.texts = {} -- the server's { name, points, category } for faction achievements the client doesn't give

function A.Info(id)
	local inf = infos[id]
	if inf then return inf end
	local ok, _, name, points, completed, month, day, year, description, _, icon, rewardText = pcall(GetAchievementInfo, id)
	if ok and name then
		inf = { name = name, points = points or 0, completed = completed and true or false, month = month, day = day, year = year,
			description = description or "", icon = icon or QUESTION, reward = rewardText or "" }
	else
		local t = A.texts[id]
		inf = { name = t and t.name or ("Achievement " .. id), points = t and t.points or 0, completed = false, description = "", icon = QUESTION, reward = "", missing = true }
	end
	local okc, category = pcall(GetAchievementCategory, id)
	inf.category = okc and category or (A.texts[id] and A.texts[id].category) or nil
	infos[id] = inf
	return inf
end

-- The client's criteria with this character's progress.
function A.Criteria(id)
	local out = {}
	local ok, n = pcall(GetAchievementNumCriteria, id)
	for i = 1, (ok and n or 0) do
		local okc, description, _, completed, quantity, required, _, _, _, quantityString, criteriaId = pcall(GetAchievementCriteriaInfo, id, i)
		if okc then
			table.insert(out, { description = description or "", completed = completed and true or false, quantity = quantity or 0, required = required or 0, quantityString = quantityString, id = criteriaId })
		end
	end
	return out
end

-----------------------------------------
-- loading

A.entries, A.byId = nil, nil

local function loadIndex(done)
	local cache = J.Cache()
	if cache and cache.accomplishments then done(cache.accomplishments) return end
	J.Request("ACH", nil, function (result)
		if not result then done(nil) return end
		local idx = { list = {} }
		for _, r in ipairs(result.rows) do
			local first, last = tostring(r[1]):match("^(%d+)%-?(%d*)$")
			first = tonumber(first)
			last = tonumber(last) or first
			if first then
				for id = first, last do
					table.insert(idx.list, { id = id, flags = tonumber(r[2]) or 0, faction = tostring(r[3] or "-"), era = tonumber(r[4]) or 0, section = tostring(r[5] or "-") })
				end
			end
		end
		if cache then
			cache.accomplishments = idx
			cache.tofuAchievements = nil -- the list of an older version
		end
		done(idx)
	end)
end

-- The first earner of each faction as a list for J.Account.Fill, earliest first.
function A.Earners(allianceGuid, allianceDate, hordeGuid, hordeDate)
	local list = {}
	for _, e in ipairs({ { allianceGuid, allianceDate }, { hordeGuid, hordeDate } }) do
		local guid = tonumber(e[1]) or 0
		if guid > 0 then table.insert(list, { guid = guid, date = tonumber(e[2]) or 0, name = J.Account.Name(guid) }) end
	end
	table.sort(list, function (a, b) return a.date < b.date end)
	return list
end

local function fillAccount(rows)
	local who, mine = {}, {}
	for _, r in ipairs(rows or {}) do
		local id = tonumber(r[1]) or 0
		who[id] = A.Earners(r[2], r[3], r[4], r[5])
		mine[id] = tonumber(r[6]) == 1 -- the viewer has it, even when another character of its faction was first
	end
	for _, e in ipairs(A.entries) do
		J.Account.Fill(e, who[e.id])
		-- The client knows this character's own at once, the server's answer may be a moment old.
		if mine[e.id] or A.Info(e.id).completed then
			e.doneHere = true
			local me = { date = 0, name = UnitName("player") }
			e.first = e.first or me
			local side = A.MyFaction()
			if side then e.by[side] = e.by[side] or me end
		end
	end
end

local waiting
local function finish(ok)
	local list = waiting or {}
	waiting = nil
	for _, fn in ipairs(list) do fn(ok) end
end

local function loadTexts(done)
	for _, e in ipairs(A.entries) do
		if e.faction and A.Info(e.id).missing then
			J.Request("ACHF", nil, function (result)
				for _, r in ipairs(result and result.rows or {}) do
					A.texts[tonumber(r[1]) or 0] = { category = tonumber(r[2]), points = tonumber(r[3]) or 0, name = J.Unescape(tostring(r[4] or "-")) }
				end
				infos = {}
				done()
			end)
			return
		end
	end
	done()
end

-- Progress by view: core's (TofuSeries.lua).
function A.AmountIn(e, view)
	return J.Series.AmountIn(e.id, view)
end

function A.AmountText(value, kind)
	return kind == "G" and J.Money(value) or J.Number(value)
end

-- Achievements each faction has its own version of (Call to Arms! 908 and 909): e.twin is the other faction's. An older server doesn't know the command; then nothing is paired.
local pairsAsked
local function loadPairs(done)
	if pairsAsked then done() return end
	J.Request("ACHT", nil, function (result)
		for _, r in ipairs(result and A.byId and result.rows or {}) do
			local a, h = A.byId[tonumber(r[1]) or 0], A.byId[tonumber(r[2]) or 0]
			if a and h then a.twin, h.twin = h, a end
		end
		pairsAsked = result ~= nil and A.byId ~= nil
		done()
	end)
end

-- The version of an achievement that a faction can earn: itself, or its twin; nil when that faction has none.
function A.VersionFor(e, side)
	if not e.faction or e.faction == side then return e end
	return e.twin
end

-- The server's series (TofuSeries.lua) as this tab's entries: Level 10 to 80, the mount counts. A step both factions have a version of has both side by side.
A.series = {}
local function buildSeries()
	A.series = {}
	for _, ids in ipairs(J.Series.lists) do
		local s = { list = {} }
		for _, id in ipairs(ids) do
			if A.byId[id] then table.insert(s.list, A.byId[id]) end
		end
		if #s.list > 1 then
			s.root = s.list[1].id
			for _, e in ipairs(s.list) do A.series[e.id] = s end
		end
	end
end

-- What each achievement gives, by the server's own tables, for this character's faction and gender.
local rewards, rewardsWaiting
function A.LoadRewards(done)
	if rewards then done() return end
	if rewardsWaiting then table.insert(rewardsWaiting, done) return end
	rewardsWaiting = { done }
	J.Request("ACHI", nil, function (result)
		if result then
			rewards = {}
			for _, r in ipairs(result.rows) do
				local item, title = tonumber(r[2]) or 0, J.Unescape(tostring(r[7] or "-"))
				rewards[tonumber(r[1]) or 0] = {
					item = item > 0 and item or nil, quality = tonumber(r[3]) or 1, itemName = J.Unescape(tostring(r[6] or "-")), once = tonumber(r[5]) == 1,
					title = (tonumber(r[4]) or 0) > 0 and title ~= "" and title or nil,
					buff = (tonumber(r[8]) or 0) > 0 and tonumber(r[8]) or nil, buffName = J.Unescape(tostring(r[9] or "-")),
				}
			end
		end
		local list = rewardsWaiting or {}
		rewardsWaiting = nil
		for _, fn in ipairs(list) do fn() end
	end)
end

function A.RewardOf(id)
	if not rewards then return nil end
	return rewards[id] or false
end

-- PvP is not the same for both factions, so an achievement of it both can earn counts once for each (core's "faction" scope): on the account view it is done when both have it. Everything else both can earn counts once for the account. The three world event ones are earned by fighting players.
local PVP_CATEGORY = 95
local PVP_ELSEWHERE = { [252] = true, [1261] = true, [1786] = true }
local pvpCategory = {}
local function isPvpCategory(id)
	if not id then return false end
	if pvpCategory[id] == nil then
		local ok, _, parent = pcall(GetCategoryInfo, id)
		pvpCategory[id] = id == PVP_CATEGORY or (ok and parent and parent > 0 and parent ~= id and isPvpCategory(parent)) or false
	end
	return pvpCategory[id]
end

local function setScopes()
	for _, e in ipairs(A.entries) do
		if not e.faction and not A.Has(e.flags, A.FLAG_STATISTIC) and (PVP_ELSEWHERE[e.id] or isPvpCategory(A.Info(e.id).category)) then e.scope = "faction" end
	end
end

function A.Load(done)
	if waiting then table.insert(waiting, done) return end
	waiting = { done }
	loadIndex(function (idx)
		if not idx then finish(false) return end
		if not A.entries then
			A.entries, A.byId = {}, {}
			for _, r in ipairs(idx.list) do
				local e = { id = r.id, flags = r.flags, era = r.era, section = r.section, faction = r.faction ~= "-" and r.faction or nil }
				table.insert(A.entries, e)
				A.byId[e.id] = e
			end
		end
		infos = {}
		loadTexts(function ()
			if A.entries then setScopes() end
			J.Account.Roster(function ()
				J.Request("ACHA", nil, function (result)
					if not A.entries then finish(false) return end -- the cache was reset meanwhile
					fillAccount(result and result.rows)
					J.Series.Load(function ()
						if not A.entries then finish(false) return end
						buildSeries()
						loadPairs(function () J.Series.LoadAmounts(function () finish(A.entries ~= nil) end) end)
					end)
				end)
			end)
		end)
	end)
end

J.On("CACHE_RESET", function ()
	A.entries, A.byId, pairsAsked, rewards = nil, nil, nil, nil
	infos = {}
end)

-----------------------------------------
-- counting

function A.Count(list, view)
	local c = J.CountDone(list, view)
	return c.done, c.total
end

-- Feats of Strength are listed and counted on their own, but not toward completion, as in the stock window: many can no longer be earned.
function A.Counted()
	local out = {}
	for _, e in ipairs(A.entries or {}) do
		if not A.Has(e.flags, A.FLAG_STATISTIC) and not A.Has(e.flags, A.FLAG_FEAT) then table.insert(out, e) end
	end
	return out
end

function A.DateIn(entry, view)
	if view == "C" then
		local inf = A.Info(entry.id)
		if not entry.doneHere or not inf.month then return nil, 0 end
		return string.format("%02d/%02d/%02d", inf.month, inf.day, inf.year), inf.year * 10000 + inf.month * 100 + inf.day
	end
	local first = (view == "A" or view == "H") and entry.by and entry.by[view] or view == "E" and entry.first or nil
	local text = first and J.FormatDate(first.date)
	if not text then return nil, 0 end
	return text, tonumber(date("%y%m%d", first.date)) or 0
end

-- The window title: the account's achievements, whichever sub-tab is shown.
function A.ReportTop()
	if not A.entries then
		if J.serverReady then A.Load(function (ok) if ok then A.ReportTop() end end) end
		return
	end
	local done, total = A.Count(A.Counted(), J.ViewFor("achievements"))
	Journal.SetTopProgress("achievements", total > 0 and (math.floor(done * 100 / total) .. "%") or nil, total > 0 and done >= total)
end

-----------------------------------------
-- the row above the panes

-- Every sub-tab of Accomplishments shows the four views of core's master view ("Viewing:" in the title bar; claude/cj/core.md, Master view).
A.VIEWS = { E = true, H = true, A = true, C = true }
-- Registered at load, so the title bar's menu knows them before a sub-tab is first built. Statistics registers none: it shows a column per view.
for _, key in ipairs({ "achievements", "titles", "challenges", "progression" }) do J.RegisterViews(key, A.VIEWS) end

-- The row above a sub-tab's page: room for its search and Filter. bar.view() is the view the sub-tab shows; onChange() runs when the master view changes while the sub-tab is shown.
function A.CreateTopBar(body, key, onChange)
	J.RegisterViews(key, A.VIEWS)
	local bar = CreateFrame("Frame", nil, body)
	bar:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
	bar:SetHeight(A.TOP)
	function bar.view() return J.ViewFor(key) end
	function bar.Update() end
	J.On("MASTER_VIEW", function () if body:IsVisible() then onChange() end end)
	return bar
end

function A.CreateSearch(bar, onChange)
	local box = J.CreateEditBox(bar, 140)
	box.hint = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	box.hint:SetPoint("LEFT", box, "LEFT", 2, 0)
	box.hint:SetText("Search")
	box.hint:SetTextColor(0.6, 0.6, 0.6)
	local id = J.UniqueName("TofuAccomplishSearch")
	box:SetScript("OnTextChanged", function (self)
		setShown(self.hint, self:GetText() == "" and not self:HasFocus())
		J.Debounce(id, 0.25, onChange)
	end)
	box:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	box:SetScript("OnEditFocusLost", function (self) setShown(self.hint, self:GetText() == "") end)
	return box
end

-- The body of a sub-tab with its waiting text: page.Ready() is true once the server answers.
function A.CreatePage(panel)
	local page = { body = CreateFrame("Frame", nil, panel) }
	page.body:SetAllPoints(panel)
	page.status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	page.status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	page.status:SetWidth(520)
	function page.Say(text)
		page.body:Hide()
		page.status:SetText(text)
		page.status:Show()
	end
	function page.Show()
		page.status:Hide()
		page.body:Show()
	end
	function page.Ready()
		if J.serverReady then return true end
		page.Say(J.noServer and "The journal's server part isn't answering." or "Loading...")
		return false
	end
	return page
end

-----------------------------------------
-- the category list at the left

-- Each category's icon in the sidebar, by the client's category id (Achievement_Category.dbc) or the Journal's own; a tree's own icon comes first, and one missing here gets its parent's. Every file is in the 3.3.5a client's SpellIcon.dbc.
local CATEGORY_ICONS = {
	[92] = "Achievement_General", [96] = "Achievement_Quests_Completed_08", [97] = "INV_Misc_Map02", [95] = "Achievement_BG_winWSG", [168] = "Achievement_Boss_LichKing", [169] = "Trade_BlackSmithing", [201] = "Achievement_Reputation_01", [155] = "Achievement_WorldEvent_Lunar", [81] = "Achievement_Level_80",
	[14861] = "Achievement_Zone_EasternKingdoms_01", [14862] = "Achievement_Zone_Outland_01", [14863] = "Achievement_Zone_Northrend_01",
	[14777] = "Achievement_Zone_EasternKingdoms_01", [14778] = "Achievement_Zone_Kalimdor_01", [14779] = "Achievement_Zone_Outland_01", [14780] = "Achievement_Zone_Northrend_01",
	[165] = "Achievement_Arena_2v2_7", [14801] = "Achievement_BG_winAV", [14802] = "Achievement_BG_winAB", [14803] = "Achievement_BG_winEOS", [14804] = "Achievement_BG_winWSG", [14881] = "Achievement_BG_winSOA", [14901] = "Spell_Frost_ChillingBlast", [15003] = "INV_Shield_61",
	[14808] = "Achievement_Boss_EdwinVancleef", [14805] = "Achievement_Boss_OmarTheUnscarred_01", [14806] = "Achievement_Dungeon_UtgardeKeep_Normal", [14921] = "Achievement_Dungeon_UtgardeKeep_Heroic", [14922] = "INV_Trinket_Naxxramas04", [14923] = "INV_Trinket_Naxxramas04",
	[14961] = "Achievement_Dungeon_UlduarRaid_Archway_01", [14962] = "Achievement_Dungeon_UlduarRaid_Archway_01", [15001] = "Achievement_Reputation_ArgentChampion", [15002] = "Achievement_Reputation_ArgentChampion", [15041] = "achievement_dungeon_icecrown_icecrownentrance", [15042] = "achievement_dungeon_icecrown_icecrownentrance",
	[170] = "INV_Misc_Food_15", [171] = "Trade_Fishing", [172] = "INV_Misc_Bandage_04", [14864] = "INV_Jewelry_Talisman_07", [14865] = "Spell_Fire_FelFireward", [14866] = "INV_Jewelry_Talisman_08",
	[160] = "Achievement_WorldEvent_Lunar", [187] = "Achievement_WorldEvent_Valentine", [159] = "INV_Egg_09", [163] = "INV_Misc_Toy_04", [161] = "INV_SummerFest_Symbol_High", [162] = "INV_Drink_08", [158] = "Achievement_Halloween_Smiley_01", [14981] = "Achievement_Profession_ChefHat", [156] = "Achievement_WorldEvent_Reindeer", [14941] = "INV_Spear_05",
	-- Challenges and Progression, this server's own rows of Achievement_Category.dbc
	[15200] = "Achievement_Boss_Kiljaedan", [15201] = "INV_Misc_Bone_HumanSkull_01", [15202] = "Trade_BlackSmithing", [15203] = "INV_Misc_Gem_Emerald_02", [15204] = "INV_Misc_PocketWatch_01", [15205] = "Achievement_Quests_Completed_08", [15206] = "INV_Crown_02", [15207] = "Achievement_Boss_LichKing",
	-- statistics
	[130] = "Achievement_Character_Human_Male", [140] = "INV_Misc_Coin_01", [145] = "INV_Potion_54", [147] = "Achievement_Reputation_01", [191] = "INV_Chest_Plate16", [141] = "Ability_DualWield", [128] = "Ability_Rogue_FeignDeath", [135] = "Ability_Hunter_BeastCall02", [136] = "Achievement_PVP_P_01", [137] = "INV_Sword_39",
	[122] = "INV_Misc_Bone_HumanSkull_01", [123] = "Achievement_Arena_2v2_7", [124] = "Achievement_BG_winWSG", [125] = "Achievement_Boss_EdwinVancleef", [126] = "INV_Misc_Map02", [127] = "Spell_Holy_Resurrection", [133] = "Achievement_Quests_Completed_08", [14807] = "Achievement_Boss_LichKing", [14821] = "Achievement_Boss_EdwinVancleef", [14822] = "Achievement_Boss_Illidan", [14823] = "INV_Trinket_Naxxramas04", [14963] = "Achievement_Dungeon_UlduarRaid_Archway_01", [15021] = "Achievement_Reputation_ArgentChampion", [15062] = "achievement_dungeon_icecrown_icecrownentrance",
	[132] = "INV_Misc_Book_08", [178] = "Trade_Fishing", [173] = "Trade_BlackSmithing", [134] = "Ability_Mount_RidingHorse", [131] = "INV_Misc_GroupLooking", [21] = "Achievement_BG_winWSG", [152] = "Achievement_Arena_2v2_7", [153] = "Achievement_BG_winAB", [154] = "INV_BannerPVP_02",
	-- the Journal's own statistics (TofuStatistics.lua)
	objectives = "INV_BannerPVP_01", bounties = "Ability_Hunter_BeastCall02", collections = "Ability_Mount_RidingHorse",
}
for id, name in pairs(CATEGORY_ICONS) do CATEGORY_ICONS[id] = "Interface\\Icons\\" .. name end

-- Core's sidebar (J.CreateRail) under the search row, or from opts.top.
function A.CreateRail(parent, onSelect, opts)
	opts = opts or {}
	return J.CreateRail(parent, onSelect, { top = opts.top or A.TOP, icons = CATEGORY_ICONS })
end

-- The Recently earned card, A.SUMMARY high; the page places it. recent:Set(list) shows the first five of list, { name, icon, who, click, tip(tooltip) }.
A.SUMMARY = 100
function A.CreateRecent(parent)
	local recent = J.CreateInset(parent)
	recent:SetHeight(A.SUMMARY)
	local title = recent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	title:SetPoint("TOPLEFT", recent, "TOPLEFT", 10, -9)
	title:SetText("Recently earned")
	local none = recent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	none:SetPoint("CENTER", recent, "CENTER", 0, -6)
	none:SetText("Nothing earned yet.")
	local tiles = {}
	for i = 1, 5 do
		local b = CreateFrame("Button", nil, recent)
		b:SetHeight(A.SUMMARY - 36)   -- 26 above, 10 below, as at the sides
		b:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, edgeSize = 10, tileSize = 16, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
		b:SetBackdropBorderColor(0.4, 0.4, 0.4)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(24, 24)
		b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -6)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.name:SetPoint("TOPLEFT", b.icon, "BOTTOMLEFT", 0, -3)
		b.name:SetPoint("RIGHT", b, "RIGHT", -5, 0)
		b.name:SetHeight(12)
		b.name:SetJustifyH("LEFT")
		b.who = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		b.who:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -1)
		b.who:SetPoint("RIGHT", b, "RIGHT", -5, 0)
		b.who:SetHeight(12)
		b.who:SetJustifyH("LEFT")
		b:SetScript("OnClick", function (self) if self.recent and self.recent.click then self.recent.click() end end)
		J.SetTooltip(b, function (tip, self) if self.recent then self.recent.tip(tip) end end)
		tiles[i] = b
	end
	recent:SetScript("OnSizeChanged", function (self, w)
		local width = math.floor(((w or self:GetWidth()) - 20 - 4 * 6) / 5)
		for i, b in ipairs(tiles) do
			b:SetWidth(width)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", recent, "TOPLEFT", 10 + (i - 1) * (width + 6), -26)
		end
	end)
	function recent:Set(list)
		for i, b in ipairs(tiles) do
			local item = list[i]
			b.recent = item
			setShown(b, item ~= nil)
			if item then
				b.icon:SetTexture(item.icon)
				b.name:SetText(item.name)
				b.who:SetText(item.who or "")
			end
		end
		setShown(none, #list == 0)
	end
	return recent
end

-- The pane right of the category list; right: the width to leave for a detail panel.
function A.CreateStage(body, rail, right)
	local pane = J.CreateInset(body)
	pane:SetPoint("TOPLEFT", rail, "TOPRIGHT", 4, 0)
	pane:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -(right or 0), 0)
	return pane
end

-----------------------------------------
-- a list that only draws its visible items

-- kinds: { name = { make = function (parent) return frame end, fill = function (frame, item) end } }. An item's frame gets its width from the list and its height from item.height.
function A.CreateList(parent, kinds)
	local list = CreateFrame("Frame", nil, parent)
	list:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -6)
	list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -28, 6)
	local area = J.CreateScrollArea(list)
	area:SetAllPoints(list)
	local pools = {}
	for name, k in pairs(kinds) do pools[name] = J.CreatePool(function () return k.make(area.content) end) end
	local items, tops, shownFirst, shownLast = {}, {}, 0, 0

	function list.Width()
		local w = area:GetWidth() or 0
		return w > 300 and (w - 6) or 630
	end

	local function draw(force)
		local height = area:GetHeight() or 0
		if height < 150 then height = 480 end
		local from = area:GetVerticalScroll() or 0
		local first, last = nil, 0
		for i, item in ipairs(items) do
			if tops[i] + item.height >= from and tops[i] <= from + height then
				first = first or i
				last = i
			elseif first then
				break
			end
		end
		first = first or 1
		if not force and first == shownFirst and last == shownLast then return end
		shownFirst, shownLast = first, last
		for _, pool in pairs(pools) do pool:Reset() end
		for i = first, last do
			local item = items[i]
			local f = pools[item.kind]:Get()
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", area.content, "TOPLEFT", item.indent or 0, -tops[i])
			f:SetWidth(list.Width() - (item.indent or 0))
			f:SetHeight(item.height)
			kinds[item.kind].fill(f, item)
		end
	end

	area:HookScript("OnVerticalScroll", function () draw(false) end)
	area:HookScript("OnSizeChanged", function () draw(true) end)

	function list:Set(newItems, keepScroll)
		items, tops = newItems, {}
		local y = 0
		for i, item in ipairs(items) do
			tops[i] = y
			y = y + item.height + (item.gap or 0)
		end
		if not keepScroll then area:SetVerticalScroll(0) end
		area:SetContentHeight(y + 4)
		draw(true)
	end

	-- Scrolls so that the first item test(item) accepts is at the top.
	function list:ScrollTo(test)
		for i, item in ipairs(items) do
			if test(item) then
				if i > 1 and items[i - 1].kind == "header" then i = i - 1 end -- with its heading
				local limit = math.max(0, (tops[#items] or 0) + items[#items].height + 4 - (area:GetHeight() or 0))
				area:SetVerticalScroll(math.min(tops[i], limit))
				draw(true)
				return
			end
		end
	end
	return list
end

-----------------------------------------
-- plates

local RED, GRAY, GOLD = { 0.7, 0.15, 0.05 }, { 0.5, 0.5, 0.5 }, { 1, 0.675, 0.125 }
local SIDE = 92 -- the icon's and the shield's columns
local DESCRIPTION_TOP = 32
local ROW = 17

local measure
local function textHeight(text, font, width)
	if not measure then measure = UIParent:CreateFontString(nil, "ARTWORK") measure:Hide() end
	measure:SetFontObject(font)
	measure:SetWidth(width)
	measure:SetText(text)
	return measure:GetStringHeight() or 12
end

local function rowsHeight(spec)
	local n = spec.rows and #spec.rows or 0
	if n == 0 then return 0 end
	return math.ceil(n / (spec.columns or 1)) * ROW + 6
end

-- 84 closed, as stock; open, as tall as its text and rows need.
function A.PlateHeight(spec, width)
	if not spec.expanded then return 84 end
	local h = DESCRIPTION_TOP + textHeight(spec.description or "", AchievementDescriptionFont, width - 2 * SIDE) + 8 + rowsHeight(spec)
	if spec.items and #spec.items > 0 then h = h + 36 end
	return math.max(84, h + ((spec.reward or "") ~= "" and 28 or 8))
end

local function texture(frame, layer, file, l, r, t, b)
	local tex = frame:CreateTexture(nil, layer)
	tex:SetTexture(ART .. file)
	if l then tex:SetTexCoord(l, r, t, b) end
	return tex
end

-- The parts a plate and a mini share: parchment, title bar, icon in its frame, shield.
local function dress(p, iconSize, shieldSize)
	p:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, edgeSize = 16, tileSize = 16 })
	p.paper = texture(p, "BACKGROUND", "UI-Achievement-Parchment-Horizontal")
	p.paper:SetPoint("TOPLEFT", p, "TOPLEFT", 3, -3)
	p.paper:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -3, 3)
	p.bar = texture(p, "ARTWORK", "UI-Achievement-Title")
	p.bar:SetPoint("TOPLEFT", p, "TOPLEFT", 5, -5)
	p.bar:SetPoint("TOPRIGHT", p, "TOPRIGHT", -5, -5)
	p.bar:SetAlpha(0.8)

	p.iconFrame = CreateFrame("Frame", nil, p)
	p.iconFrame:SetSize(iconSize + 10, iconSize + 10)
	p.icon = p.iconFrame:CreateTexture(nil, "ARTWORK")
	p.icon:SetSize(iconSize, iconSize)
	p.icon:SetPoint("CENTER", p.iconFrame, "CENTER", 0, iconSize * 0.06)
	p.frame = p.iconFrame:CreateTexture(nil, "OVERLAY")
	p.frame:SetTexture(ART .. "UI-Achievement-IconFrame")
	p.frame:SetTexCoord(0, 0.5625, 0, 0.5625)
	p.frame:SetSize(iconSize * 1.44, iconSize * 1.44)
	p.frame:SetPoint("CENTER", p.iconFrame, "CENTER", -1, 2)

	p.shieldFrame = CreateFrame("Frame", nil, p)
	p.shieldFrame:SetSize(shieldSize, shieldSize)
	p.shield = p.shieldFrame:CreateTexture(nil, "BACKGROUND")
	p.shield:SetAllPoints(p.shieldFrame)
	p.points = p.shieldFrame:CreateFontString(nil, "OVERLAY")
	p.points:SetPoint("CENTER", p.shieldFrame, "CENTER", -shieldSize * 0.02, shieldSize * 0.06)

	p.name = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	p.tag = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	p.description = p:CreateFontString(nil, "OVERLAY")
	p.description:SetFontObject(AchievementDescriptionFont)
	p.description:SetJustifyV("TOP")
	p.date = p.shieldFrame:CreateFontString(nil, "OVERLAY")
	p.date:SetFontObject(AchievementDateFont)

	p:SetScript("OnEnter", function (self)
		self:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3])
		local spec = self.spec
		if not spec or not spec.tip then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		spec.tip(GameTooltip)
		GameTooltip:Show()
	end)
	p:SetScript("OnLeave", function (self)
		GameTooltip:Hide()
		self:Color()
	end)
	p:SetScript("OnClick", function (self)
		if self.spec and self.spec.click then self.spec.click() end
	end)

	function p:Color()
		local spec = self.spec or {}
		local c = spec.selected and GOLD or spec.done and RED or GRAY
		self:SetBackdropBorderColor(c[1], c[2], c[3])
	end

	-- Full color when done, the stock gray look when not.
	function p:Saturate(done)
		self.paper:SetTexture(ART .. (done and "UI-Achievement-Parchment-Horizontal" or "UI-Achievement-Parchment-Horizontal-Desaturated"))
		if done then self.bar:SetTexCoord(0, 0.9765625, 0, 0.3125) else self.bar:SetTexCoord(0, 0.9765625, 0.34375, 0.65625) end
		local i, f = done and 1 or 0.55, done and 1 or 0.75
		self.icon:SetVertexColor(i, i, i)
		self.frame:SetVertexColor(f, f, f)
		local n = done and 1 or 0.65
		self.name:SetTextColor(n, n, n)
		self.points:SetTextColor(n, n, n)
		if done then
			self.description:SetTextColor(0, 0, 0)
			self.description:SetShadowOffset(0, 0)
		else
			self.description:SetTextColor(1, 1, 1)
			self.description:SetShadowOffset(1, -1)
		end
	end

	function p:FillCommon(spec)
		self.spec = spec
		self:Saturate(spec.done)
		self:Color()
		self.name:SetText(spec.name or "")
		self.tag:SetText(spec.tag or "")
		self.icon:SetTexture(spec.icon or QUESTION)
		local c = spec.iconCoords or { 0, 1, 0, 1 }
		self.icon:SetTexCoord(c[1], c[2], c[3], c[4])
		self.description:SetText(spec.description or "")
		local points = tonumber(spec.points) or 0
		self.shield:SetTexture(ART .. (points > 0 and "UI-Achievement-Shields" or "UI-Achievement-Shields-NoPoints"))
		if spec.done then self.shield:SetTexCoord(0, 0.5, 0, 1) else self.shield:SetTexCoord(0.5, 1, 0, 1) end
		self.points:SetText(points > 0 and points or "")
		setShown(self.shieldFrame, not spec.noShield)
		self.date:SetText(spec.date or "")
		J.SetLocked(self.iconFrame, spec.locked and not spec.done, { size = iconSize * 0.45, point = { "BOTTOMRIGHT", self.iconFrame, "BOTTOMRIGHT", -2, 4 } })
	end
end

-- A full plate. spec: name, description, icon, points, done, date, reward, tag, locked, note, expanded, selected, rows, columns, items, tip(tooltip), click.
-- A row: text, done, right, tip, click. An item: { item, count }.
function A.CreatePlate(parent)
	local p = CreateFrame("Button", nil, parent)
	dress(p, 50, 64)
	p.bar:SetHeight(24)
	p.iconFrame:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -11)
	p.shieldFrame:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -6)
	p.points:SetFontObject(AchievementPointsFont)
	p.name:SetPoint("TOP", p.bar, "TOP", 0, -5)
	p.name:SetWidth(330)
	p.name:SetHeight(14)
	p.tag:SetPoint("RIGHT", p.bar, "RIGHT", -72, 0)
	p.date:SetPoint("TOP", p.shieldFrame, "BOTTOM", -2, 4)
	p.reward = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	p.rewardBg = texture(p, "ARTWORK", "UI-Achievement-Reward-Background", 0, 0.69, 0, 0.75)
	p.rewardBg:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 5, 5)
	p.rewardBg:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -5, 5)
	p.rewardBg:SetHeight(20)
	p.reward:SetPoint("CENTER", p.rewardBg, "CENTER", 0, 0)
	p.reward:SetHeight(14)
	p.note = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	p.note:SetPoint("BOTTOM", p, "BOTTOM", 0, 9)
	p.note:SetHeight(12)
	p.plus = texture(p, "OVERLAY", "UI-Achievement-PlusMinus")
	p.plus:SetSize(15, 15)
	p.plus:SetPoint("TOPLEFT", p, "TOPLEFT", 76, -9)

	p.rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, p)
		b:SetHeight(ROW)
		b.check = b:CreateTexture(nil, "ARTWORK")
		b.check:SetTexture(ART .. "UI-Achievement-Criteria-Check")
		b.check:SetTexCoord(0, 0.625, 0, 1)
		b.check:SetSize(20, 16)
		b.check:SetPoint("LEFT", b, "LEFT", 0, -1)
		b.right = b:CreateFontString(nil, "OVERLAY")
		b.right:SetFontObject(AchievementCriteriaFont)
		b.right:SetJustifyH("RIGHT")
		b.right:SetPoint("RIGHT", b, "RIGHT", -2, 0)
		b.text = b:CreateFontString(nil, "OVERLAY")
		b.text:SetFontObject(AchievementCriteriaFont)
		b.text:SetPoint("LEFT", b, "LEFT", 22, 0)
		b.text:SetJustifyH("LEFT")
		b.text:SetHeight(12)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b:SetScript("OnEnter", function (self)
			local r = self.row
			if r and r.item then J.ShowItemTooltip(self, r.item) return end
			if not r or not r.tip then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(r.text, 1, 0.82, 0, 1, true)
			GameTooltip:AddLine(r.tip, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		b:SetScript("OnClick", function (self)
			if self.row and self.row.click then self.row.click() elseif p.spec and p.spec.click then p.spec.click() end
		end)
		return b
	end)
	p.items = J.CreatePool(function ()
		local b = J.CreateItemButton(p, 28)
		b:SetScript("OnEnter", function (self) if self.item then J.ShowItemTooltip(self, self.item) end end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		b:SetScript("OnClick", function (self) if self.item then J.HandleItemClick(self.item) end end)
		return b
	end)

	function p:Fill(spec)
		self:FillCommon(spec)
		local width, height = self:GetWidth(), self:GetHeight()
		self.paper:SetTexCoord(0, 1, math.max(0, 1 - height / 256), 1)
		self.description:ClearAllPoints()
		self.description:SetPoint("TOP", self, "TOP", 0, -DESCRIPTION_TOP)
		self.description:SetWidth(width - 2 * SIDE)
		local descriptionHeight = spec.expanded and textHeight(spec.description or "", AchievementDescriptionFont, width - 2 * SIDE) or 24
		self.description:SetHeight(descriptionHeight + 2)

		local reward = spec.reward or ""
		setShown(self.rewardBg, reward ~= "")
		setShown(self.reward, reward ~= "")
		self.reward:SetText(reward)
		self.reward:SetWidth(width - 40)
		local v = spec.done and 1 or 0.35
		self.rewardBg:SetVertexColor(v, v, v)
		if spec.done then self.reward:SetTextColor(1, 0.82, 0) else self.reward:SetTextColor(0.8, 0.8, 0.8) end
		-- The lock line, or a tab's own note, where there is no reward.
		local note = spec.note or ""
		setShown(self.note, reward == "" and note ~= "" and not spec.expanded)
		self.note:SetText(note)
		self.note:SetWidth(width - 2 * SIDE)

		setShown(self.plus, spec.expandable)
		local left = spec.done and 0 or 0.5
		if spec.expanded then self.plus:SetTexCoord(left, left + 0.5, 0.5, 1) else self.plus:SetTexCoord(left, left + 0.5, 0, 0.5) end

		self.rows:Reset()
		local y = -(DESCRIPTION_TOP + descriptionHeight + 8)
		if spec.expanded and spec.rows and #spec.rows > 0 then
			local columns = spec.columns or 1
			local rowWidth = math.floor((width - 2 * SIDE + 60) / columns)
			for i, r in ipairs(spec.rows) do
				local b = self.rows:Get()
				b.row = r
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", self, "TOPLEFT", SIDE - 10 + ((i - 1) % columns) * rowWidth, y - math.floor((i - 1) / columns) * ROW)
				b:SetWidth(rowWidth - 6)
				b.right:SetText(r.right or "")
				b.text:SetText(r.text)
				b.text:SetWidth(math.max(40, rowWidth - 34 - ((r.right or "") ~= "" and (b.right:GetStringWidth() + 6) or 0)))
				setShown(b.check, r.done)
				if spec.done then
					b.text:SetTextColor(0, 0, 0)
					b.text:SetShadowOffset(0, 0)
					b.right:SetTextColor(0.25, 0.2, 0.15)
					b.right:SetShadowOffset(0, 0)
				else
					if r.done then b.text:SetTextColor(0, 1, 0) else b.text:SetTextColor(0.75, 0.75, 0.75) end
					b.text:SetShadowOffset(1, -1)
					b.right:SetTextColor(0.6, 0.6, 0.6)
					b.right:SetShadowOffset(1, -1)
				end
			end
			y = y - rowsHeight(spec)
		end

		self.items:Reset()
		local items = spec.expanded and spec.items or {}
		local x = math.floor((width - #items * 34) / 2)
		for _, it in ipairs(items) do
			local b = self.items:Get()
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", self, "TOPLEFT", x, y)
			local _, _, quality = GetItemInfo(it.item)
			if not quality then J.QueryItem(it.item) end
			b:SetItem(J.ItemIcon(it.item), quality, it.count)
			b.item = it.item
			x = x + 34
		end
	end
	return p
end

-- The summary page's small plate, 48 high: icon, name, one line, shield or a button at the right. spec as above, plus button = { text, click }.
function A.CreateMini(parent)
	local p = CreateFrame("Button", nil, parent)
	dress(p, 32, 40)
	p.bar:SetHeight(20)
	p.iconFrame:SetPoint("LEFT", p, "LEFT", 9, 0)
	p.shieldFrame:SetPoint("RIGHT", p, "RIGHT", -10, 1)
	p.points:SetFontObject(GameFontHighlightSmall)
	p.name:SetPoint("TOP", p.bar, "TOP", 0, -3)
	p.name:SetWidth(330)
	p.name:SetHeight(14)
	p.tag:SetPoint("LEFT", p.bar, "LEFT", 54, 0)
	p.description:SetPoint("TOP", p, "TOP", 0, -28)
	p.description:SetHeight(12)
	p.date:SetPoint("RIGHT", p.shieldFrame, "LEFT", -6, -8)
	p.button = J.CreateButton(p, "", 70, 20)
	p.button:SetPoint("RIGHT", p, "RIGHT", -10, 0)
	p.button:SetScript("OnClick", function () if p.spec.button then p.spec.button.click() end end)

	function p:Fill(spec)
		self:FillCommon(spec)
		self.paper:SetTexCoord(0, 1, 1 - 48 / 256, 1)
		self.description:SetWidth(self:GetWidth() - 230)
		if spec.done then self.date:SetTextColor(0.2, 0.15, 0.1) else self.date:SetTextColor(0.8, 0.8, 0.8) end
		setShown(self.button, spec.button ~= nil)
		if spec.button then self.button:SetText(spec.button.text) end
	end
	return p
end

-- The Achievements list's card (claude/cj/achievements.md, Decisions): green with a light green fill when completed in the view, yellow when started, gray when not, gray with a padlock when past the stage. 62 high, 74 with a series' pips.
-- spec: name, description, icon, points, state ("done", "started", "open", "locked"), line (the text under the description: "Zhaal 11/02/26", "Brannoc 37 / 100", or the lock line), amount = { have, need } for a bar, pips = { true, "part", or false, ... }, series = { open }, tag, selected, click, tip(tooltip).
local CELL_COLORS = { done = { 0.25, 0.8, 0.25 }, started = { 1, 0.82, 0 }, open = { 0.45, 0.45, 0.45 }, locked = { 0.3, 0.3, 0.3 } }
function A.CreateCell(parent)
	local p = CreateFrame("Button", nil, parent)
	p:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, edgeSize = 12, tileSize = 16, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	p.fill = p:CreateTexture(nil, "BACKGROUND")
	p.fill:SetPoint("TOPLEFT", p, "TOPLEFT", 3, -3)
	p.fill:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -3, 3)
	p.fill:SetTexture(0.25, 0.8, 0.25, 0.12)
	p.iconFrame = CreateFrame("Frame", nil, p)
	p.iconFrame:SetSize(40, 40)
	p.iconFrame:SetPoint("LEFT", p, "LEFT", 6, 0)
	p.icon = p.iconFrame:CreateTexture(nil, "ARTWORK")
	p.icon:SetSize(30, 30)
	p.icon:SetPoint("CENTER", p.iconFrame, "CENTER", 0, 1)
	p.frame = texture(p.iconFrame, "OVERLAY", "UI-Achievement-IconFrame", 0, 0.5625, 0, 0.5625)
	p.frame:SetSize(43, 43)
	p.frame:SetPoint("CENTER", p.iconFrame, "CENTER", -1, 2)
	p.shieldFrame = CreateFrame("Frame", nil, p)
	p.shieldFrame:SetSize(40, 40)
	p.shieldFrame:SetPoint("RIGHT", p, "RIGHT", -6, 0)
	p.shield = p.shieldFrame:CreateTexture(nil, "BACKGROUND")
	p.shield:SetAllPoints(p.shieldFrame)
	p.points = p.shieldFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	p.points:SetPoint("CENTER", p.shieldFrame, "CENTER", -1, 2)
	p.name = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	p.name:SetPoint("TOPLEFT", p, "TOPLEFT", 52, -7)
	p.name:SetPoint("RIGHT", p.shieldFrame, "LEFT", -4, 0)
	p.name:SetHeight(14)
	p.name:SetJustifyH("LEFT")
	p.description = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	p.description:SetPoint("TOPLEFT", p.name, "BOTTOMLEFT", 0, -1)
	p.description:SetPoint("RIGHT", p.shieldFrame, "LEFT", -4, 0)
	p.description:SetHeight(12)
	p.description:SetJustifyH("LEFT")
	p.check = p:CreateTexture(nil, "OVERLAY")
	p.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
	p.check:SetSize(14, 14)
	p.line = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	p.line:SetHeight(12)
	p.line:SetJustifyH("LEFT")
	p.progress = CreateFrame("StatusBar", nil, p)
	p.progress:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	p.progress:SetHeight(6)
	local track = p.progress:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints(p.progress)
	track:SetTexture(0, 0, 0, 0.6)
	p.pips = J.CreatePool(function ()
		local dot = p:CreateTexture(nil, "OVERLAY")
		dot:SetSize(12, 5)
		return dot
	end)
	p.plus = texture(p, "OVERLAY", "UI-Achievement-PlusMinus")
	p.plus:SetSize(12, 12)

	p:SetScript("OnEnter", function (self)
		self:SetBackdropBorderColor(1, 1, 1)
		local spec = self.spec
		if not spec or not spec.tip then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		spec.tip(GameTooltip)
		GameTooltip:Show()
	end)
	p:SetScript("OnLeave", function (self)
		GameTooltip:Hide()
		self:Color()
	end)
	p:SetScript("OnClick", function (self) if self.spec and self.spec.click then self.spec.click() end end)

	function p:Color()
		local spec = self.spec or {}
		local c = spec.selected and { 0.4, 0.6, 1 } or CELL_COLORS[spec.state or "open"]
		self:SetBackdropBorderColor(c[1], c[2], c[3])
	end

	function p:Fill(spec)
		self.spec = spec
		local earned = spec.state == "done"
		J.SetShown(self.fill, earned)
		local locked = spec.state == "locked"
		self:Color()
		self.name:SetText(spec.name or "")
		if spec.tag and spec.tag ~= "" then self.name:SetText((spec.name or "") .. "  " .. spec.tag) end
		self.description:SetText(spec.description or "")
		self.icon:SetTexture(spec.icon or QUESTION)
		self.icon:SetDesaturated(not earned)
		local v = earned and 1 or 0.6
		self.icon:SetVertexColor(v, v, v)
		local points = tonumber(spec.points) or 0
		self.shield:SetTexture(ART .. (points > 0 and "UI-Achievement-Shields" or "UI-Achievement-Shields-NoPoints"))
		if earned then self.shield:SetTexCoord(0, 0.5, 0, 1) else self.shield:SetTexCoord(0.5, 1, 0, 1) end -- AchievementShield_Saturate and _Desaturate
		self.points:SetText(points > 0 and points or "")
		if earned then self.name:SetTextColor(1, 1, 1) elseif locked then self.name:SetTextColor(0.5, 0.5, 0.5) else self.name:SetTextColor(0.9, 0.9, 0.9) end
		self.description:SetTextColor(locked and 0.5 or 0.8, locked and 0.5 or 0.8, locked and 0.5 or 0.8)
		J.SetLocked(self.iconFrame, locked, { size = 14, point = { "BOTTOMRIGHT", self.iconFrame, "BOTTOMRIGHT", -2, 3 } })

		local amount = not earned and not locked and spec.amount or nil
		J.SetShown(self.check, earned)
		local y = -36
		self.check:ClearAllPoints()
		self.check:SetPoint("TOPLEFT", self, "TOPLEFT", 50, y + 1)
		self.line:ClearAllPoints()
		self.line:SetPoint("TOPLEFT", self, "TOPLEFT", earned and 66 or 52, y)
		self.line:SetPoint("RIGHT", self.shieldFrame, "LEFT", -4, 0)
		self.line:SetText(spec.line or "")
		local c = spec.state == "done" and { 0.3, 1, 0.3 } or spec.state == "started" and { 1, 0.82, 0 } or locked and J.LOCK_LINE_COLOR or { 0.65, 0.65, 0.65 }
		self.line:SetTextColor(c[1], c[2], c[3])
		J.SetShown(self.progress, amount ~= nil)
		if amount then
			self.progress:ClearAllPoints()
			self.progress:SetPoint("TOPLEFT", self, "TOPLEFT", 52, y - 14)
			self.progress:SetPoint("RIGHT", self.shieldFrame, "LEFT", -8, 0)
			self.progress:SetMinMaxValues(0, math.max(1, amount.need))
			self.progress:SetValue(math.min(amount.have, amount.need))
			self.progress:SetStatusBarColor(0.9, 0.7, 0)
		end
		self.pips:Reset()
		for i, done in ipairs(spec.pips or {}) do
			local dot = self.pips:Get()
			dot:ClearAllPoints()
			dot:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 52 + (i - 1) * 15, 7)
			if done == "part" then dot:SetTexture(1, 0.82, 0, 1) elseif done then dot:SetTexture(0.25, 0.8, 0.25, 1) else dot:SetTexture(0.3, 0.3, 0.3, 0.8) end
		end
		J.SetShown(self.plus, spec.series ~= nil)
		if spec.series then
			self.plus:ClearAllPoints()
			self.plus:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -52, 5)
			local left = earned and 0 or 0.5
			if spec.series.open then self.plus:SetTexCoord(left, left + 0.5, 0.5, 1) else self.plus:SetTexCoord(left, left + 0.5, 0, 0.5) end
		end
	end
	return p
end
A.CELL = { make = A.CreateCell, fill = function (f, item) f:Fill(item.spec) end }

-----------------------------------------
-- the detail panel at the right

A.DETAIL_WIDTH = 258

-- detail:Show(blocks, keepScroll). A block is one of:
--   { kind = "head", name, icon, done }                       icon and title
--   { kind = "text", text, color = { r, g, b }, font }        a paragraph
--   { kind = "title", text }                                  a small heading over a rule
--   { kind = "bar", have, need, text, toggle = { open, click } }   a status bar; toggle: a caret after it that opens or closes a list
--   { kind = "row", text, sub, done, check, tip, click, item } a line with a check mark; sub: a gray second line; check = false: no mark
--   { kind = "button", text, click }
-- A row: text, done, sub, tip, click, item (its tooltip on hover) with note (a line under that tooltip), and icon (in place of the check mark; check = false for neither).
function A.CreateDetail(body, top)
	local pane = J.CreateInset(body)
	pane:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -(top or A.TOP))
	pane:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	pane:SetWidth(A.DETAIL_WIDTH)
	local area = J.CreateScrollArea(pane)
	area:SetPoint("TOPLEFT", pane, "TOPLEFT", 9, -9)
	area:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -28, 24)
	local content = area.content
	-- The achievement ID, gray, at the bottom right: its range tells where it comes from.
	local footer = CreateFrame("Frame", nil, pane)
	footer:SetSize(80, 14)
	footer:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -10, 7)
	footer:EnableMouse(true)
	footer.text = footer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	footer.text:SetPoint("RIGHT", footer, "RIGHT", 0, 0)
	footer.text:SetJustifyH("RIGHT")
	J.SetTooltip(footer, function (tip) if footer.tip then tip:AddLine(footer.tip) end end)
	local WIDTH = A.DETAIL_WIDTH - 46

	local icon = content:CreateTexture(nil, "ARTWORK")
	icon:SetSize(36, 36)
	local frame = texture(content, "OVERLAY", "UI-Achievement-IconFrame", 0, 0.5625, 0, 0.5625)
	frame:SetSize(52, 52)
	frame:SetPoint("CENTER", icon, "CENTER", -1, 0)
	local texts = J.CreatePool(function ()
		local fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetJustifyH("LEFT")
		return fs
	end)
	local rules = J.CreatePool(function ()
		local rule = content:CreateTexture(nil, "ARTWORK")
		rule:SetTexture(1, 0.82, 0, 0.25)
		rule:SetHeight(1)
		return rule
	end)
	local bars = J.CreatePool(function ()
		local b = CreateFrame("StatusBar", nil, content)
		b:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
		b:SetHeight(14)
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(b)
		bg:SetTexture(0, 0, 0, 0.6)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
		return b
	end)
	local buttons = J.CreatePool(function ()
		local b = J.CreateButton(content, "", WIDTH, 22)
		b:SetScript("OnClick", function (self) if self.block.click then self.block.click() end end)
		return b
	end)
	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, content)
		b.check = b:CreateTexture(nil, "ARTWORK")
		b.check:SetSize(14, 14)
		b.check:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetJustifyH("LEFT")
		b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		b.sub:SetJustifyH("LEFT")
		b.sub:SetPoint("TOPLEFT", b.text, "BOTTOMLEFT", 0, -1)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b:SetScript("OnEnter", function (self)
			local r = self.block
			if r.item then
				J.ShowItemTooltip(self, r.item)
				if r.note then
					GameTooltip:AddLine(r.note, 0.5, 0.85, 1, true)
					GameTooltip:Show()
				end
				return
			end
			if not r.tip then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(r.text, 1, 0.82, 0, 1, true)
			GameTooltip:AddLine(r.tip, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		b:SetScript("OnClick", function (self) if self.block.click then self.block.click() end end)
		return b
	end)

	local toggles = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, content)
		b:SetSize(16, 16)
		b.arrow = b:CreateTexture(nil, "ARTWORK")
		b.arrow:SetAllPoints(b)
		b:SetScript("OnClick", function (self) if self.block.toggle.click then self.block.toggle.click() end end)
		J.SetTooltip(b, function (tip, self) tip:AddLine(self.block.toggle.open and "Hide what counts" or "Show everything that counts") end)
		return b
	end)
	local detail = { pane = pane }
	function detail:SetFooter(text, tip)
		footer.text:SetText(text or "")
		footer.tip = tip
	end
	function detail:Show(blocks, keepScroll)
		for _, pool in ipairs({ texts, rules, bars, buttons, rows, toggles }) do pool:Reset() end
		icon:Hide()
		frame:Hide()
		local y = 0
		local function place(f, x)
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", content, "TOPLEFT", x or 0, -y)
		end
		for _, b in ipairs(blocks) do
			if b.kind == "head" then
				y = y + 6
				place(icon, 6)
				icon:SetTexture(b.icon or QUESTION)
				local v = b.done and 1 or 0.6
				icon:SetVertexColor(v, v, v)
				icon:Show()
				frame:Show()
				local fs = texts:Get()
				place(fs, 56)
				fs:SetFontObject(GameFontNormal)
				fs:SetTextColor(1, 0.82, 0)
				fs:SetWidth(WIDTH - 56)
				fs:SetText(b.name)
				y = y + math.max(44, fs:GetStringHeight() + 8)
			elseif b.kind == "text" then
				local fs = texts:Get()
				place(fs)
				fs:SetFontObject(b.font or GameFontHighlightSmall)
				local c = b.color or { 1, 1, 1 }
				fs:SetTextColor(c[1], c[2], c[3])
				fs:SetWidth(WIDTH)
				fs:SetText(b.text)
				y = y + fs:GetStringHeight() + 6
			elseif b.kind == "title" then
				y = y + 6
				local fs = texts:Get()
				place(fs)
				fs:SetFontObject(GameFontNormalSmall)
				fs:SetTextColor(1, 0.82, 0)
				fs:SetWidth(WIDTH)
				fs:SetText(b.text)
				y = y + fs:GetStringHeight() + 2
				local rule = rules:Get()
				place(rule)
				rule:SetWidth(WIDTH)
				y = y + 6
			elseif b.kind == "bar" then
				local f = bars:Get()
				place(f)
				f:SetWidth(b.toggle and WIDTH - 20 or WIDTH)
				if b.toggle then
					local arrow = toggles:Get()
					arrow.block = b
					arrow:ClearAllPoints()
					arrow:SetPoint("LEFT", f, "RIGHT", 3, 0)
					J.SetCaret(arrow.arrow, b.toggle.open)
				end
				f:SetMinMaxValues(0, math.max(1, b.need))
				f:SetValue(b.have)
				if b.have >= b.need then f:SetStatusBarColor(1, 0.7, 0) else f:SetStatusBarColor(0, 0.6, 0) end
				f.text:SetText(b.text)
				y = y + 20
			elseif b.kind == "button" then
				local f = buttons:Get()
				f.block = b
				place(f)
				f:SetText(b.text)
				y = y + 28
			elseif b.kind == "row" then
				local f = rows:Get()
				f.block = b
				place(f)
				local x = b.icon and 20 or b.check == false and 0 or 18
				f:SetWidth(WIDTH)
				f.text:ClearAllPoints()
				f.text:SetPoint("TOPLEFT", f, "TOPLEFT", x, -1)
				f.text:SetWidth(WIDTH - x)
				f.text:SetText(b.text)
				if b.done then f.text:SetTextColor(0.4, 1, 0.4) else f.text:SetTextColor(0.85, 0.85, 0.85) end
				setShown(f.check, x > 0)
				f.check:SetTexture(b.icon or b.done and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\Buttons\\UI-CheckBox-Up")
				f.check:SetSize(b.icon and 16 or 14, b.icon and 16 or 14)
				if b.icon then f.check:SetTexCoord(0.07, 0.93, 0.07, 0.93) else f.check:SetTexCoord(0, 1, 0, 1) end
				f.sub:SetWidth(WIDTH - x)
				f.sub:SetText(b.sub or "")
				local h = f.text:GetStringHeight() + ((b.sub or "") ~= "" and (f.sub:GetStringHeight() + 1) or 0) + 4
				h = math.max(b.icon and 19 or 16, h)
				f:SetHeight(h)
				y = y + h
			end
		end
		area:SetContentHeight(y + 6)
		if not keepScroll then area:ScrollToTop() end
	end
	return detail
end

A.PLATE = { make = A.CreatePlate, fill = function (f, item) f:Fill(item.spec) end }
A.MINI = { make = A.CreateMini, fill = function (f, item) f:Fill(item.spec) end }

-- A heading in the stock statistics style.
A.HEADER = {
	make = function (parent)
		local f = CreateFrame("Frame", nil, parent)
		local file = "UI-Achievement-Stat-Buttons"
		local left = texture(f, "BACKGROUND", file, 0, 0.08984375, 0, 0.1796875)
		left:SetSize(23, 23)
		left:SetPoint("LEFT", f, "LEFT", 0, 0)
		local right = texture(f, "BACKGROUND", file, 0.91015625, 1, 0, 0.1796875)
		right:SetSize(23, 23)
		right:SetPoint("RIGHT", f, "RIGHT", 0, 0)
		local middle = texture(f, "BACKGROUND", file, 0.08984375, 0.91015625, 0, 0.1796875)
		middle:SetHeight(23)
		middle:SetPoint("LEFT", left, "RIGHT", 0, 0)
		middle:SetPoint("RIGHT", right, "LEFT", 0, 0)
		f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		f.title:SetPoint("CENTER", f, "CENTER", 0, 0)
		return f
	end,
	fill = function (f, item) f.title:SetText(item.text) end,
}

-- Plain centered text.
A.NOTE = {
	make = function (parent)
		local f = CreateFrame("Frame", nil, parent)
		f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		f.text:SetPoint("TOPLEFT", f, "TOPLEFT", 40, -8)
		f.text:SetPoint("RIGHT", f, "RIGHT", -40, 0)
		return f
	end,
	fill = function (f, item) f.text:SetText(item.text) end,
}

-- The summary page's status bars, two to a row. item.bars: { { text, done, total, right, click, tip } }, one or two.
local function createStatusBar(parent)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
	bar:SetStatusBarColor(0, 0.6, 0)
	bar:SetHeight(19)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(bar)
	bg:SetTexture(0, 0, 0, 0.5)
	local top = CreateFrame("Button", nil, bar)
	top:SetAllPoints(bar)
	local left = texture(top, "BORDER", "UI-Achievement-Header", 0.423828125, 0.486, 0.56640625, 0.75)
	left:SetSize(32, 48)
	left:SetPoint("LEFT", top, "LEFT", -15, 2)
	local right = texture(top, "BORDER", "UI-Achievement-Header", 0.486, 0.423828125, 0.56640625, 0.75)
	right:SetSize(32, 48)
	right:SetPoint("RIGHT", top, "RIGHT", 15, 2)
	local middle = texture(top, "BORDER", "UI-Achievement-Header", 0.889224609375, 0.486, 0.56640625, 0.75)
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0)
	middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", 0, 0)
	bar.text = top:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	bar.text:SetPoint("LEFT", top, "LEFT", 8, 1)
	bar.right = top:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	bar.right:SetPoint("RIGHT", top, "RIGHT", -8, 1)
	top:SetScript("OnClick", function () if bar.data and bar.data.click then bar.data.click() end end)
	J.SetTooltip(top, function (tip)
		if not bar.data or not bar.data.tip then return end
		tip:AddLine(bar.data.text)
		tip:AddLine(bar.data.tip, 1, 1, 1, true)
	end)
	function bar:Fill(data)
		self.data = data
		self:SetMinMaxValues(0, math.max(1, data.total))
		self:SetValue(data.done)
		self.text:SetText(data.text)
		self.right:SetText(data.right or (data.done .. " / " .. data.total))
	end
	return bar
end

A.BARS = {
	make = function (parent)
		local f = CreateFrame("Frame", nil, parent)
		f[1], f[2] = createStatusBar(f), createStatusBar(f)
		return f
	end,
	fill = function (f, item)
		local n = #item.bars
		local width = f:GetWidth()
		for i = 1, 2 do
			local bar = f[i]
			setShown(bar, item.bars[i] ~= nil)
			if item.bars[i] then
				local w = n == 1 and not item.half and (width - 24) or (width - 48) / 2
				bar:ClearAllPoints()
				bar:SetPoint("LEFT", f, "LEFT", 12 + (i - 1) * (w + 24), 0)
				bar:SetWidth(w)
				bar:Fill(item.bars[i])
			end
		end
	end,
}

-- Bars two to a row, as list items.
function A.BarItems(bars, single)
	local out = {}
	if single then
		for _, b in ipairs(bars) do table.insert(out, { kind = "bars", height = 32, bars = { b } }) end
		return out
	end
	for i = 1, #bars, 2 do table.insert(out, { kind = "bars", height = 32, bars = { bars[i], bars[i + 1] }, half = true }) end
	return out
end

-----------------------------------------
-- the client's category tree for achievements or statistics

-- Returns the top categories, each { id, name, children, list }, with the entries test(entry) accepts in the client's own order.
function A.Tree(stats, test)
	local ok, ids = pcall(stats and GetStatisticsCategoryList or GetCategoryList)
	ids = ok and ids or {}
	local byId, top = {}, {}
	for _, cid in ipairs(ids) do
		local okc, name, parent = pcall(GetCategoryInfo, cid)
		byId[cid] = { id = cid, name = okc and name or ("Category " .. cid), parent = okc and parent or -1, children = {}, list = {} }
	end
	for _, cid in ipairs(ids) do
		local c = byId[cid]
		local parent = c.parent and c.parent > 0 and byId[c.parent]
		table.insert(parent and parent.children or top, c)
	end
	local other = { id = "other", name = "Other", icon = "Interface\\Icons\\INV_Misc_Bag_08", children = {}, list = {} }
	for _, e in ipairs(A.entries or {}) do
		if A.Has(e.flags, A.FLAG_STATISTIC) == stats and test(e) then
			table.insert((byId[A.Info(e.id).category or 0] or other).list, e)
		end
	end
	if #other.list > 0 then
		byId.other = other
		table.insert(top, other)
	end
	for _, c in pairs(byId) do
		local order = {}
		local okn, n = pcall(GetCategoryNumAchievements, c.id)
		for i = 1, (okn and n or 0) do
			local oki, id = pcall(GetAchievementInfo, c.id, i)
			if oki and id and not order[id] then order[id] = i end
		end
		table.sort(c.list, function (a, b)
			local x, y = order[a.id] or 100000 + a.id, order[b.id] or 100000 + b.id
			return x < y
		end)
	end
	return top, byId
end

-- The subcategories of Realm Firsts, on Achievements and Titles alike; a row's id is prefix with the server's section (SectionOf in src/JournalTofuAchievements.cpp).
function A.RealmFirstGroups(prefix)
	local icons = "Interface\\Icons\\"
	return {
		{ id = prefix .. "1", name = "Level 80", icon = icons .. "Achievement_Level_80" },
		{ id = prefix .. "2", name = "Classes", icon = icons .. "INV_Chest_Plate16", tip = "Level 80 with each class." },
		{ id = prefix .. "3", name = "Races", icon = icons .. "Achievement_Character_Human_Male", tip = "Level 80 with each race." },
		{ id = prefix .. "4", name = "Professions", icon = icons .. "Trade_BlackSmithing" },
		{ id = prefix .. "5", name = "Raids and Reputation", icon = icons .. "INV_Trinket_Naxxramas04" },
	}
end

-- Every entry of a category and its children.
function A.Everything(c, out)
	out = out or {}
	for _, e in ipairs(c.list) do table.insert(out, e) end
	for _, child in ipairs(c.children) do A.Everything(child, out) end
	return out
end
