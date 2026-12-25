-- Tofu Worldview fork: the Challenges and Progression sub-tab of Accomplishments (key challenges; claude/cj/achievements.md): one board for mod-challenge-modes' challenges and the progression mode. Shared parts: TofuAccomplish.lua. Server prefix CHL (src/JournalTofuChallenges.cpp).
--
-- Left: a row per class with a mark for each challenge and for progression: a check when done, the level or tier of the furthest character at it, X for one that died. Right: the class picked, a row per goal with the furthest character at the top right. Everyone else on a goal, the full rules, and the rewards are in the hovers.
-- While this character may still choose (the server says so), its own class's goals that it does not hold have a Take button (CHLT); the Shrine of Challenge only points here.
-- Also here: the lists under the status buffs Oathbound and Oathkeeper (CHLB).
-- A challenge done on a paladin counts for the paladin's set only. Names, rules, rewards, and tier names are the server's, and the board takes as many challenges as it sends.

local J = Journal
local A = J.Accomplish

local KEY = "challenges"
local PROGRESSION = 10 -- mod-challenge-modes' index of Progression
local ICONS = "Interface\\Icons\\"

J.RegisterViews(KEY, { E = true, H = true, A = true })

local CLASSES = { { 1, "WARRIOR" }, { 2, "PALADIN" }, { 3, "HUNTER" }, { 4, "ROGUE" }, { 5, "PRIEST" }, { 6, "DEATHKNIGHT" }, { 7, "SHAMAN" }, { 8, "MAGE" }, { 9, "WARLOCK" }, { 11, "DRUID" } }
local CLASS_ART = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local DEATH_KNIGHT = 6

-- The expansions of progression by the tier that ends each (claude/cj/achievements.md, Specs, A21).
local EXPANSIONS = { { name = "Classic", last = 7, goal = 6 }, { name = "Outland", last = 13, goal = 7 }, { name = "Northrend", last = 18, goal = 8 } }

-- The achievements for a class: 60100 + 100 for the Horde + 11 x goal + the class's place in CLASSES; Exiled's 60300 + 11 for the Horde + the place (src/JournalTofuGoals.h). GOAL_OF: a challenge's goal by its index; a challenge without one opens its own achievement.
local GOAL_OF = { [0] = 0, [2] = 1, [3] = 2, [9] = 3, [6] = 4, [14] = 9 }
local LORD_GOAL, EXILED_GOAL = 5, 9
local FIRST_GOAL, LAST_GOAL, FIRST_EXILED = 60100, 60321, 60300

local COLORS = { done = { 1, 0.82, 0 }, active = { 0.25, 1, 0.25 }, dead = { 1, 0.4, 0.35 }, none = { 0.6, 0.57, 0.52 } }
local TEAM_COLOR = { H = "|cffff5555", A = "|cff6699ff" }

local function has(mask, index) return bit.band(mask or 0, 2 ^ index) ~= 0 end

-----------------------------------------
-- data

local function loadChallenges(done)
	J.Request("CHL", nil, function (result)
		if not result then done(nil) return end
		local meta = result.meta
		local out = { on = tonumber(meta[2]) == 1, master = tonumber(meta[3]) or 0, masterGold = tonumber(meta[4]) or 0, sender = J.Unescape(tostring(meta[5] or "-")), canTake = tonumber(meta[6]) == 1,
			list = {}, byIndex = {}, tiers = {}, characters = {} }
		for _, r in ipairs(result.rows) do
			local kind, index = r[1], tonumber(r[2]) or -1
			local c = out.byIndex[index]
			if kind == "C" then
				c = { index = index, endLevel = tonumber(r[3]) or 0, talents = tonumber(r[4]) or 0, gold = tonumber(r[5]) or 0, achievement = tonumber(r[6]) or 0,
					name = J.Unescape(tostring(r[8] or "-")), title = J.Unescape(tostring(r[9] or "-")), rules = "", items = {}, codes = {} }
				out.byIndex[index] = c
				if index ~= PROGRESSION then table.insert(out.list, c) end
			elseif kind == "R" and c then
				c.rules = c.rules .. J.Unescape(tostring(r[3] or "-"))
			elseif kind == "I" and c then
				table.insert(c.items, { item = tonumber(r[3]) or 0, count = tonumber(r[4]) or 1 })
			elseif kind == "K" and c then
				table.insert(c.codes, J.Unescape(tostring(r[3] or "-")))
			elseif kind == "T" then
				table.insert(out.tiers, { tier = index, name = J.Unescape(tostring(r[3] or "-")), next = J.Unescape(tostring(r[4] or "-")) })
			elseif kind == "S" then
				table.insert(out.characters, { guid = index, name = J.Unescape(tostring(r[3] or "-")), team = tonumber(r[4]) == 1 and "H" or "A", class = tonumber(r[5]) or 0, level = tonumber(r[6]) or 0,
					active = tonumber(r[7]) or 0, completed = tonumber(r[8]) or 0, dead = tonumber(r[9]) == 1, master = tonumber(r[10]) == 1, tier = tonumber(r[11]) or -1 })
			end
		end
		out.lastTier = out.tiers[#out.tiers] and out.tiers[#out.tiers].tier or 18
		done(out)
	end)
end

-- When each character finished each challenge, from the challenge's own achievement; asked for the finished ones only. done() after every answer.
local function loadDates(data, done)
	for _, c in ipairs(data.list) do
		local finished = false
		for _, who in ipairs(data.characters) do finished = finished or has(who.completed, c.index) end
		if finished and c.achievement > 0 then
			J.Account.Who("A", c.achievement, function (list)
				c.dates = {}
				for _, w in ipairs(list or {}) do if (w.date or 0) > 0 then c.dates[w.guid] = w.date end end
				done()
			end)
		end
	end
end

-- Everyone of a class in a view who is on a goal or finished it, the furthest first: { who, state, rank, date }. On a tie the earlier date, one without a date after those with one, then the name.
local function standings(data, view, class, goal)
	local out = {}
	for _, who in ipairs(data.characters) do
		if who.class == class and (view == "E" or who.team == view) then
			local state, rank
			if goal.index == PROGRESSION then
				if who.tier >= 0 then
					state = who.tier >= data.lastTier and "done" or who.dead and "dead" or "active"
					rank = who.tier
				end
			elseif has(who.completed, goal.index) then
				state, rank = "done", 0
			elseif has(who.active, goal.index) then
				state, rank = who.dead and "dead" or "active", who.level
			end
			if state then table.insert(out, { who = who, state = state, rank = rank + (state == "done" and 2000 or state == "active" and 1000 or 0), date = goal.dates and goal.dates[who.guid] }) end
		end
	end
	table.sort(out, function (a, b)
		if a.rank ~= b.rank then return a.rank > b.rank end
		if a.date ~= b.date then return (a.date or math.huge) < (b.date or math.huge) end
		return a.who.name < b.who.name
	end)
	return out
end

local function stateText(s)
	if not s then return "Not taken" end
	if s.state == "done" then return "Completed: " .. s.who.name .. (s.date and (" " .. J.FormatDate(s.date)) or "") end
	return (s.state == "dead" and "Died: " or "In progress: ") .. s.who.name .. " (level " .. s.who.level .. ")"
end

-- The tier a number stands for; one the server has no name for is the one below it.
local function tierAt(data, number)
	local out
	for _, t in ipairs(data.tiers) do if t.tier <= number then out = t end end
	return out
end

-- The most challenges one character of a class finished, and whether that is all of them.
local function lordOf(data, view, class)
	local best, done = 0, false
	for _, who in ipairs(data.characters) do
		if who.class == class and (view == "E" or who.team == view) then
			local n = 0
			for _, c in ipairs(data.list) do if has(who.completed, c.index) then n = n + 1 end end
			best = math.max(best, n)
			done = done or who.master
		end
	end
	return done and #data.list or best, done or #data.list > 0 and best == #data.list
end

-- The achievement of a goal for a class and faction, or fallback when the server has none.
local function achievementOf(goal, class, team, fallback)
	for slot, c in ipairs(CLASSES) do
		if goal and c[1] == class then
			local id = goal == EXILED_GOAL and FIRST_EXILED + (team == "H" and 11 or 0) + slot - 1 or FIRST_GOAL + (team == "H" and 100 or 0) + 11 * goal + slot - 1
			if A.byId and A.byId[id] then return id end
		end
	end
	return (fallback or 0) > 0 and fallback or nil
end

local function opener(id)
	return id and function () Journal.OpenAchievement(id) end or nil
end

-----------------------------------------
-- the sub-tab's label: every achievement of Challenges and Progression in the view, those for all classes included

local function report()
	local list = {}
	for _, e in ipairs(A.entries or {}) do if e.id >= FIRST_GOAL and e.id <= LAST_GOAL then table.insert(list, e) end end
	local done, total = A.Count(list, J.ViewFor(KEY))
	if total == 0 then Journal.SetTabProgress(KEY, nil) return end
	Journal.SetTabProgress(KEY, done, total, "Achievements for challenges and progression: each class has its own, and so has each faction.")
end

J.ProvideProgress(KEY, function ()
	if A.entries then report() else A.Load(function (ok) if ok then report() end end) end
end)

-----------------------------------------
-- hovers

local function addStandings(tip, list)
	if #list == 0 then tip:AddLine("No character has taken it.", 0.7, 0.7, 0.7) end
	for _, s in ipairs(list) do
		local c = COLORS[s.state]
		tip:AddDoubleLine((TEAM_COLOR[s.who.team] or "") .. s.who.name .. "|r", s.state == "done" and ("Completed" .. (s.date and (" " .. J.FormatDate(s.date)) or "")) or (s.state == "dead" and "Died at level " or "Level ") .. s.who.level .. (s.who.tier >= 0 and s.progression and (", tier " .. s.who.tier) or ""), 1, 1, 1, c[1], c[2], c[3])
	end
end

local function addRewards(tip, data, c)
	local lines = {}
	if c.talents > 0 then table.insert(lines, "+" .. c.talents .. " talent point" .. (c.talents == 1 and "" or "s")) end
	if c.title ~= "" then table.insert(lines, "Title: " .. (c.title:gsub("%%s", UnitName("player")))) end
	if c.gold > 0 then table.insert(lines, J.Money(c.gold)) end
	for _, it in ipairs(c.items) do
		local name = GetItemInfo(it.item)
		if not name then J.QueryItem(it.item) end
		table.insert(lines, (it.count > 1 and (it.count .. " x ") or "") .. (name or "an item"))
	end
	for _, code in ipairs(c.codes) do table.insert(lines, "Redemption code: " .. code) end
	if #lines == 0 then return end
	tip:AddLine(" ")
	tip:AddLine("Rewards" .. (c.endLevel > 0 and (" at level " .. c.endLevel) or ""), 1, 0.82, 0)
	for _, line in ipairs(lines) do tip:AddLine(line, 1, 1, 1, true) end
	if (#c.items > 0 or #c.codes > 0) and data.sender ~= "" then tip:AddLine("Items and codes come in a letter from " .. data.sender .. ".", 0.7, 0.7, 0.7, true) end
end

-----------------------------------------
-- taking a challenge

StaticPopupDialogs["JOURNAL_TAKE_CHALLENGE"] = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	OnAccept = function (self, data) if data then data() end end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
	showAlert = 1,
}

-- Asks first, then takes it; reload() after the server answered.
local function askToTake(c, reload)
	StaticPopup_Show("JOURNAL_TAKE_CHALLENGE", "|cffffd200" .. c.name .. "|r\n\n" .. c.rules .. "\n\n" .. UnitName("player") .. " takes this for good. It cannot be undone.", nil, function ()
		J.Request("CHLT", { c.index }, function (result)
			local answer = result and tostring(result.meta[1] or "")
			if answer ~= "ok" then
				local reason = result and J.Unescape(tostring(result.meta[2] or "-")) or ""
				UIErrorsFrame:AddMessage(reason ~= "" and reason or "The challenge couldn't be taken. Try again in a moment.", 1, 0.1, 0.1)
			end
			reload()
		end)
	end)
end

-----------------------------------------
-- the status buffs with a list (mod-challenge-modes, ChallengeStatusBuff): under its own text, Oathbound's tooltip gets what that character is on, Oathkeeper's the challenges it finished, on anyone's buff bar or target frame. The client can't fill a buff's text from the server by itself.

local LISTED_BUFFS = { [900080] = true, [900084] = true }
local STATUS_FRESH = 15 -- seconds an answer is used
local statusOf, shownBuff = {}, nil

local function addStatusLines(tip, unit, index, filter)
	local spell = select(11, UnitAura(unit, index, filter))
	if not spell or not LISTED_BUFFS[spell] then return end
	local id = UnitGUID(unit)
	local guid = id and tonumber(id:sub(-8), 16)
	if not guid then return end
	local key = guid .. ":" .. spell
	shownBuff = { tip = tip, owner = tip:GetOwner(), unit = unit, index = index, filter = filter, key = key }
	local known = statusOf[key]
	if known and known.lines then
		for _, line in ipairs(known.lines) do tip:AddLine("> " .. line, 1, 1, 1) end
		tip:Show()
	end
	if known and GetTime() - known.at < STATUS_FRESH then return end
	statusOf[key] = { at = GetTime(), lines = known and known.lines }
	J.Request("CHLB", { guid, spell }, function (result)
		if not result then return end
		local lines = {}
		for _, r in ipairs(result.rows) do table.insert(lines, J.Unescape(tostring(r[2] or "-"))) end
		statusOf[key] = { at = GetTime(), lines = lines }
		local s = shownBuff
		if s and s.key == key and s.tip:IsShown() and s.owner and s.tip:IsOwned(s.owner) then s.tip:SetUnitAura(s.unit, s.index, s.filter) end
	end)
end

if hooksecurefunc then
	hooksecurefunc(GameTooltip, "SetUnitAura", addStatusLines)
	hooksecurefunc(GameTooltip, "SetUnitBuff", function (tip, unit, index, filter) addStatusLines(tip, unit, index, filter and ("HELPFUL|" .. filter) or "HELPFUL") end)
	GameTooltip:HookScript("OnTooltipCleared", function () shownBuff = nil end)
end

-----------------------------------------
-- the rows at the right

local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local GOAL_HEIGHT, RUN_HEIGHT = 58, 100

-- A goal: icon, name, its rules in one sentence, and who is furthest at the top right. item.spec: name, text, icon, state, status, tip(tooltip), click, take (function: a Take button under the status), bars (progression: { { name, color, done, total, steps = { { filled, tip } } } }).
local function createGoal(parent)
	local b = CreateFrame("Button", nil, parent)
	local line = b:CreateTexture(nil, "BACKGROUND")
	line:SetTexture(0.45, 0.36, 0.2, 0.5)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
	line:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(b)
	hl:SetTexture(1, 0.82, 0, 0.07)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(38, 38)
	b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 4, -10)
	b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	b.status = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.status:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, -10)
	b.status:SetJustifyH("RIGHT")
	b.take = CreateFrame("Button", nil, b, "UIPanelButtonTemplate")
	b.take:SetSize(62, 21)
	b.take:SetPoint("TOPRIGHT", b, "TOPRIGHT", -2, -28)
	b.take:SetText("Take")
	b.take:SetScript("OnClick", function () if b.spec.take then b.spec.take() end end)
	b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 52, -9)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
	b.text:SetPoint("RIGHT", b, "RIGHT", -4, 0)
	b.text:SetJustifyH("LEFT")
	b.steps = J.CreatePool(function ()
		local f = CreateFrame("Button", nil, b)
		f:SetHeight(14)
		local edge = f:CreateTexture(nil, "BACKGROUND")
		edge:SetAllPoints(f)
		edge:SetTexture(0.42, 0.35, 0.2, 1)
		f.fill = f:CreateTexture(nil, "ARTWORK")
		f.fill:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
		f.fill:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
		J.SetTooltip(f, function (tip, self) tip:AddLine(self.tip, 1, 1, 1, true) end)
		f:SetScript("OnClick", function () if b.spec.click then b.spec.click() end end)
		return f
	end)
	b.labels = J.CreatePool(function ()
		local f = CreateFrame("Frame", nil, b)
		f:SetHeight(14)
		f.name = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.name:SetPoint("LEFT", f, "LEFT", 0, 0)
		f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.count:SetPoint("RIGHT", f, "RIGHT", 0, 0)
		return f
	end)
	b:SetScript("OnClick", function (self) if self.spec.click then self.spec.click() end end)
	J.SetTooltip(b, function (tip, self) self.spec.tip(tip) end)
	return b
end

local function fillGoal(b, item)
	local spec = item.spec
	b.spec = spec
	local color = COLORS[spec.state]
	b.icon:SetTexture(spec.icon)
	b.icon:SetDesaturated(spec.state == "none")
	local v = spec.state == "none" and 0.6 or 1
	b.icon:SetVertexColor(v, v, v)
	b.name:SetText(spec.name)
	b.text:SetText(spec.text)
	b.status:SetText(spec.status)
	b.status:SetTextColor(color[1], color[2], color[3])
	J.SetShown(b.take, spec.take ~= nil)
	b.text:SetPoint("RIGHT", b, "RIGHT", spec.take and -70 or -4, 0)
	b.steps:Reset()
	b.labels:Reset()
	if not spec.bars then return end
	local gap, steps = 10, 0
	for _, bar in ipairs(spec.bars) do steps = steps + #bar.steps end
	local width = (b:GetWidth() - 8 - gap * (#spec.bars - 1)) / math.max(1, steps)
	local x = 4
	for _, bar in ipairs(spec.bars) do
		local label = b.labels:Get()
		label:ClearAllPoints()
		label:SetPoint("TOPLEFT", b, "TOPLEFT", x, -76)
		label:SetWidth(width * #bar.steps - 2)
		label.name:SetText(bar.name)
		label.count:SetText(bar.done .. " / " .. #bar.steps)
		local c = bar.done == #bar.steps and COLORS.active or { 0.85, 0.82, 0.75 }
		label.name:SetTextColor(c[1], c[2], c[3])
		for _, step in ipairs(bar.steps) do
			local f = b.steps:Get()
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", b, "TOPLEFT", x, -59)
			f:SetWidth(width - 2)
			f.tip = step.tip
			if step.filled then f.fill:SetTexture(0.18, 0.68, 0.24, 1) else f.fill:SetTexture(0.08, 0.07, 0.04, 1) end
			x = x + width
		end
		x = x + gap
	end
end

local GOAL = { make = createGoal, fill = fillGoal }

-- The rules' first sentence; the hover has them all.
local function firstSentence(text)
	return text:match("^(.-%.)%s") or text
end

local function challengeIcon(c)
	return c.achievement > 0 and A.Info(c.achievement).icon or ICONS .. "INV_Misc_QuestionMark"
end

-----------------------------------------
-- the board

local LEFT, NAME_WIDTH, TIER_WIDTH, HEAD = 392, 132, 46, 44

local function build(panel)
	local db = JournalCharDB.tofuChallenges or {}
	JournalCharDB.tofuChallenges = db
	local page = A.CreatePage(panel)
	local body = page.body
	local data
	local render

	local left = J.CreateInset(body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(LEFT)
	local heading = left:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	heading:SetPoint("LEFT", left, "TOPLEFT", 14, -HEAD / 2 - 4)
	heading:SetText("Classes")

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 4, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	local classIcon = right:CreateTexture(nil, "ARTWORK")
	classIcon:SetTexture(CLASS_ART)
	classIcon:SetSize(30, 30)
	classIcon:SetPoint("LEFT", right, "TOPLEFT", 14, -HEAD / 2 - 4)
	local className = right:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	className:SetPoint("LEFT", classIcon, "RIGHT", 9, 0)
	local lord = CreateFrame("Button", nil, right)
	lord:SetSize(170, 26)
	lord:SetPoint("RIGHT", right, "TOPRIGHT", -30, -HEAD / 2 - 4)
	lord.count = lord:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	lord.count:SetPoint("RIGHT", lord, "RIGHT", 0, 0)
	lord.name = lord:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	lord.name:SetPoint("RIGHT", lord.count, "LEFT", -7, 0)
	lord.name:SetText("Lord of Azeroth")
	lord.icon = lord:CreateTexture(nil, "ARTWORK")
	lord.icon:SetSize(22, 22)
	lord.icon:SetPoint("RIGHT", lord.name, "LEFT", -6, 0)
	lord.icon:SetTexture(ICONS .. "INV_Crown_02")
	lord.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	lord:SetScript("OnClick", function (self) if self.click then self.click() end end)
	J.SetTooltip(lord, function (tip)
		tip:AddLine("Lord of Azeroth", 1, 0.82, 0)
		tip:AddLine("Finish all " .. #data.list .. " challenges on one character. The count is the character with the most.", 1, 1, 1, true)
		if data.masterGold > 0 then tip:AddLine((data.sender ~= "" and ("A letter from " .. data.sender .. ": ") or "") .. J.Money(data.masterGold), 1, 1, 1, true) end
		local reward = A.RewardOf(data.master)
		if reward and reward.extras then tip:AddLine((data.sender ~= "" and ("A letter from " .. data.sender .. ": ") or "") .. A.ExtrasText(reward.extras), 1, 1, 1, true) end
		tip:AddLine("Click to open its achievement.", 0.4, 1, 0.4)
	end)
	local listHost = CreateFrame("Frame", nil, right)
	listHost:SetPoint("TOPLEFT", right, "TOPLEFT", 4, -HEAD)
	listHost:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
	local list = A.CreateList(listHost, { goal = GOAL })

	-- The goals in the board's order: the challenges, then progression.
	local function goals()
		local out = {}
		for _, c in ipairs(data.list) do table.insert(out, c) end
		if data.byIndex[PROGRESSION] then table.insert(out, data.byIndex[PROGRESSION]) end
		return out
	end

	-- A mark's place: the challenges share the room between the names and progression.
	local function markPlace(i, n)
		local isRun = data.byIndex[PROGRESSION] and i == n
		local challenges = math.max(1, #data.list)
		local step = math.min(40, (LEFT - 20 - NAME_WIDTH - TIER_WIDTH) / challenges)
		if isRun then return NAME_WIDTH + step * challenges, TIER_WIDTH end
		return NAME_WIDTH + step * (i - 1), step
	end

	local heads = J.CreatePool(function ()
		local f = CreateFrame("Frame", nil, left)
		f:EnableMouse(true)
		f:SetSize(26, 26)
		f.icon = f:CreateTexture(nil, "ARTWORK")
		f.icon:SetAllPoints(f)
		f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		J.SetTooltip(f, function (tip, self)
			tip:AddLine(self.goal.name, 1, 0.82, 0)
			tip:AddLine(self.goal.rules, 1, 1, 1, true)
		end)
		return f
	end)

	local rows = {}
	for i, c in ipairs(CLASSES) do
		local row = CreateFrame("Button", nil, left)
		row.class = c[1]
		row.back = row:CreateTexture(nil, "BACKGROUND")
		row.back:SetAllPoints(row)
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(row)
		hl:SetTexture(1, 0.82, 0, 0.1)
		local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[c[2]] or { 0, 0.25, 0, 0.25 }
		local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[c[2]] or { r = 1, g = 1, b = 1 }
		row.look = { coords = coords, color = color, name = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c[2]] or J.ClassName(c[1]) }
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetTexture(CLASS_ART)
		row.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
		row.icon:SetSize(26, 26)
		row.icon:SetPoint("LEFT", row, "LEFT", 5, 0)
		row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 7, 0)
		row.name:SetText(row.look.name)
		row.name:SetTextColor(color.r, color.g, color.b)
		local function pick()
			db.class = row.class
			render()
		end
		row:SetScript("OnClick", pick)
		row.marks = J.CreatePool(function ()
			local m = CreateFrame("Button", nil, row)
			m.check = m:CreateTexture(nil, "ARTWORK")
			m.check:SetTexture(CHECK)
			m.check:SetSize(18, 18)
			m.check:SetPoint("CENTER", m, "CENTER", 0, 0)
			m.text = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			m.text:SetPoint("CENTER", m, "CENTER", 0, 0)
			m:SetScript("OnClick", pick)
			m:SetScript("OnEnter", function (self)
				row:LockHighlight()
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(row.look.name .. ": " .. self.goal.name, 1, 0.82, 0)
				addStandings(GameTooltip, self.standings)
				GameTooltip:Show()
			end)
			m:SetScript("OnLeave", function ()
				row:UnlockHighlight()
				GameTooltip:Hide()
			end)
			return m
		end)
		rows[i] = row
	end

	local function standingsOf(view, class, goal)
		local out = standings(data, view, class, goal)
		for _, s in ipairs(out) do s.progression = goal.index == PROGRESSION end
		return out
	end

	local function drawClasses(view, selected)
		local all = goals()
		local height = left:GetHeight() or 0
		if height < 200 then height = 520 end
		local rowHeight = math.max(28, math.min(48, math.floor((height - HEAD - 14) / #CLASSES)))
		heads:Reset()
		for i, goal in ipairs(all) do
			local x, w = markPlace(i, #all)
			local f = heads:Get()
			f.goal = goal
			f:ClearAllPoints()
			f:SetPoint("CENTER", left, "TOPLEFT", 8 + x + w / 2, -HEAD / 2 - 4)
			f.icon:SetTexture(goal.index == PROGRESSION and ICONS .. "Achievement_Boss_LichKing" or challengeIcon(goal))
		end
		for r, row in ipairs(rows) do
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -HEAD - 4 - (r - 1) * rowHeight)
			row:SetPoint("RIGHT", left, "RIGHT", -8, 0)
			row:SetHeight(rowHeight)
			if row.class == selected then row.back:SetTexture(1, 0.82, 0, 0.2) elseif r % 2 == 1 then row.back:SetTexture(1, 1, 1, 0.05) else row.back:SetTexture(0, 0, 0, 0) end
			row.marks:Reset()
			for i, goal in ipairs(all) do
				local x, w = markPlace(i, #all)
				local m = row.marks:Get()
				m:ClearAllPoints()
				m:SetPoint("LEFT", row, "LEFT", x, 0)
				m:SetSize(w, rowHeight)
				m.goal, m.standings = goal, standingsOf(view, row.class, goal)
				local top = m.standings[1]
				local state = top and top.state or "none"
				J.SetShown(m.check, state == "done")
				m.text:SetText(state == "done" and "" or state == "none" and "-" or state == "dead" and "X" or goal.index == PROGRESSION and ("T" .. top.who.tier) or top.who.level)
				local c = COLORS[state]
				m.text:SetTextColor(c[1], c[2], c[3])
			end
		end
	end

	-- The bars of progression, one per expansion with a step for each tier.
	local function expansionBars(class, tier)
		local out, from = {}, 0
		for _, e in ipairs(EXPANSIONS) do
			local bar = { name = e.name, done = 0, steps = {} }
			for _, t in ipairs(data.tiers) do
				if t.tier > from and t.tier <= e.last then
					local filled = t.tier <= tier
					if filled then bar.done = bar.done + 1 end
					table.insert(bar.steps, { filled = filled, tip = "Tier " .. t.tier .. ": " .. t.name .. (class == DEATH_KNIGHT and e.name == "Classic" and ". Death knights start past Classic." or "") })
				end
			end
			from = e.last
			if #bar.steps > 0 then table.insert(out, bar) end
		end
		return out
	end

	local function goalItem(view, class, goal)
		local all = standingsOf(view, class, goal)
		local top = all[1]
		local team = top and top.who.team or view ~= "E" and view or J.OwnFaction()
		local spec = { name = goal.name, text = firstSentence(goal.rules), state = top and top.state or "none", status = stateText(top) }
		local id
		if goal.index == PROGRESSION then
			local tier = top and top.who.tier or 0
			spec.icon = ICONS .. "Achievement_Boss_LichKing"
			spec.bars = expansionBars(class, tier)
			local now = top and tierAt(data, tier)
			if now then spec.text = (tier > 0 and ("Tier " .. tier .. ": ") or "") .. now.name .. (tier < data.lastTier and (". Next: " .. now.next .. ".") or ".") end
			for _, e in ipairs(EXPANSIONS) do
				if not id and (tier < e.last or e == EXPANSIONS[#EXPANSIONS]) then id = achievementOf(e.goal, class, team) end
			end
		else
			spec.icon = challengeIcon(goal)
			id = achievementOf(GOAL_OF[goal.index], class, team, goal.achievement)
		end
		spec.click = opener(id)
		local me = data.characters[1]
		if data.canTake and me and me.class == class and not has(me.active, goal.index) and not has(me.completed, goal.index) then
			spec.take = function () askToTake(goal, function () panel.Load() end) end
		end
		spec.tip = function (tip)
			tip:AddLine(goal.name, 1, 0.82, 0)
			tip:AddLine(goal.rules, 1, 1, 1, true)
			tip:AddLine(" ")
			addStandings(tip, all)
			addRewards(tip, data, goal)
			if spec.take then tip:AddLine("Take: " .. UnitName("player") .. " starts it now, for good.", 0.4, 1, 0.4, true) end
			if id then tip:AddLine("Click to open its achievement.", 0.4, 1, 0.4) end
		end
		return { kind = "goal", height = spec.bars and #spec.bars > 0 and RUN_HEIGHT or GOAL_HEIGHT, spec = spec }
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not data then page.Say("Loading challenges...") return end
		if not data.on or #goals() == 0 then page.Say(data.on and "No challenges are offered on this server." or "Challenges are off on this server.") return end
		page.Show()
		report()
		local view = J.ViewFor(KEY)
		local _, own = UnitClass("player")
		local selected, mine
		for i, c in ipairs(CLASSES) do
			if c[1] == db.class then selected = rows[i] end
			if c[2] == own then mine = rows[i] end
		end
		selected = selected or mine or rows[1]
		drawClasses(view, selected.class)

		local look = selected.look
		classIcon:SetTexCoord(look.coords[1], look.coords[2], look.coords[3], look.coords[4])
		className:SetText(look.name)
		className:SetTextColor(look.color.r, look.color.g, look.color.b)
		J.SetShown(lord, #data.list > 0)
		local count, complete = lordOf(data, view, selected.class)
		lord.count:SetText(count .. " / " .. #data.list)
		if complete then lord.count:SetTextColor(0.25, 1, 0.25) else lord.count:SetTextColor(1, 1, 1) end
		lord.click = opener(achievementOf(LORD_GOAL, selected.class, view ~= "E" and view or J.OwnFaction(), data.master))

		local items = {}
		for _, goal in ipairs(goals()) do table.insert(items, goalItem(view, selected.class, goal)) end
		list:Set(items, keepScroll)
	end

	panel.Load = function ()
		if not page.Ready() then return end
		A.ReportTop()
		render(true)
		local function redraw() if panel:IsVisible() then render(true) end end
		if not A.entries then A.Load(function (ok) if ok then redraw() end end) end
		loadChallenges(function (d)
			if not d then
				if not data then page.Say("The challenges couldn't be loaded. Try again in a moment.") end
				return
			end
			-- A new character comes here to choose, so its own class opens first.
			if d.canTake and not data and d.characters[1] then db.class = d.characters[1].class end
			data = d
			redraw()
			loadDates(d, function () if data == d then redraw() end end)
		end)
	end
	J.On("READY", function () if panel:IsVisible() then panel.Load() end end)
	J.On("MASTER_VIEW", function () if panel:IsVisible() then render(true) end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	name = "Challenges and Progression",
	icon = ICONS .. "INV_Misc_Bone_HumanSkull_01",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})
