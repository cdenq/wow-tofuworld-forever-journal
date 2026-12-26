-- Quest lists: each quest with your status on it (to pick up, in your log, ready to turn in,
-- done, too low, needs an earlier quest, not in your era yet; Tofu: a breadcrumb you went past is
-- Missed, a repeatable done before shows "Done before"), who gives it and where, the XP and
-- money it pays you and its reward items, and for a quest in a chain where the chain starts (click
-- it for a map flag on that giver). Click a quest for its objectives and a map flag on its
-- giver. J.CreateQuestList makes one, for the instance page's Quests tab (below); the journal's
-- Quests window tab (QuestTab.lua) has a list of its own (TofuQuestLog.lua) with the same look, J.QuestLook. Tofu: a chain's quests are drawn as one group
-- under a header (its name, how many of its quests and breadcrumbs are done, where it starts),
-- collapsed until clicked open; its breadcrumbs come first in the group. Tofu: a quest only some
-- characters can do has its faction's crest and its races' and classes' icons after its name, which is
-- in the faction's color, or in the class's when both factions can do it; the level keeps the
-- difficulty color. Special quests have a tag (Group, Dungeon, Raid, PvP, ...). One that leaves for good
-- at a later progression stage, or when the character passes its highest level, has a violet hourglass.
-- Tofu: on the Account view a quest both factions can do counts once for each; done by one of them only
-- (q.half), it says which faction still has it to do, and is not done.

local J = Journal
local Q = J.QUEST

local STATE = {
	[Q.AVAILABLE] = { icon = "Interface\\GossipFrame\\AvailableQuestIcon", text = "Available", color = { 1, 0.82, 0 } },
	[Q.ACTIVE] = { icon = "Interface\\GossipFrame\\IncompleteQuestIcon", text = "In your quest log", color = { 0.5, 0.75, 1 } },
	[Q.COMPLETE] = { icon = "Interface\\GossipFrame\\ActiveQuestIcon", text = "Ready to turn in", color = { 0.3, 1, 0.3 } },
	[Q.DONE] = { icon = "Interface\\RaidFrame\\ReadyCheck-Ready", text = "Done", color = { 0.55, 0.55, 0.55 } },
	[Q.LOW_LEVEL] = { icon = "Interface\\GossipFrame\\AvailableQuestIcon", text = "Level too low", color = { 1, 0.35, 0.35 }, grey = true },
	[Q.PREREQ] = { icon = "Interface\\GossipFrame\\AvailableQuestIcon", text = "Needs an earlier quest", color = { 0.8, 0.6, 0.4 }, grey = true },
	[Q.LOCKED] = { icon = "Interface\\GossipFrame\\AvailableQuestIcon", text = "Not available to you now", color = { 0.7, 0.7, 0.7 }, grey = true },
	[Q.ERA] = { icon = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK", text = "Later progression stage", color = { 1, 0.33, 0.33 } },
	-- Tofu: gone for good for this character: a breadcrumb gone past, a stage passed, a level range outgrown.
	[Q.MISSED] = { icon = "Interface\\RaidFrame\\ReadyCheck-NotReady", text = "Missed", color = { 1, 0.3, 0.25 } },
}

-- Tofu: a repeatable turned in before (flag 128 on its Q row).
local function doneBefore(q)
	return bit.band(q.flags or 0, 128) ~= 0
end

-- Tofu: which chain groups are open: JournalCharDB.questGroups[group] true or false, else
-- JournalCharDB.questGroupsOpen (Expand all / Collapse all); closed by default.
local function groupOpen(key)
	local open = JournalCharDB.questGroups and JournalCharDB.questGroups[key]
	if open == nil then open = JournalCharDB.questGroupsOpen and true or false end
	return open
end

local function setGroupOpen(key, open)
	JournalCharDB.questGroups = JournalCharDB.questGroups or {}
	JournalCharDB.questGroups[key] = open
end

function J.SetAllQuestGroups(open)
	JournalCharDB.questGroups = {}
	JournalCharDB.questGroupsOpen = open or nil
end

-- Tofu: a quest or breadcrumb that counts as done in its group.
local function memberDone(m)
	return m.state == Q.DONE and not m.half or doneBefore(m)
end
J.QUEST_STATES = STATE

-----------------------------------------
-- Tofu: who can do a quest, when it leaves, and what kind it is (the V row, Data.lua)

local TIMED = { available = "Interface\\AddOns\\Journal\\Art\\QuestTimedAvailable", turnIn = "Interface\\AddOns\\Journal\\Art\\QuestTimedTurnIn" }
local DAILY = { available = "Interface\\GossipFrame\\DailyQuestIcon", turnIn = "Interface\\GossipFrame\\DailyActiveQuestIcon" }
local VIOLET = { 0.76, 0.6, 1 }
local TEAM = {
	A = { name = "Alliance", color = { 0.45, 0.68, 1 }, crest = "Interface\\TargetingFrame\\UI-PVP-Alliance" },
	H = { name = "Horde", color = { 1, 0.4, 0.33 }, crest = "Interface\\TargetingFrame\\UI-PVP-Horde" },
}
J.QUEST_TEAM_COLOR = { A = TEAM.A.color, H = TEAM.H.color }
local RACES = { 1, 3, 4, 7, 11, 2, 5, 6, 8, 10 }
local CLASSES = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 11 }
local TYPES = { [1] = "Group", [41] = "PvP", [62] = "Raid", [81] = "Dungeon", [82] = "World event", [84] = "Escort", [85] = "Heroic",
	[88] = "Raid 10", [89] = "Raid 25", [1001] = "Dungeon Finder", [1002] = "Dungeon Finder", [1003] = "Dungeon Finder" }

local function has(q, bitValue)
	return bit.band(q.bits or 0, bitValue) ~= 0
end

local function idsOf(mask, all)
	local out = {}
	if not mask or mask == 0 then return out end
	for _, id in ipairs(all) do
		if bit.band(mask, 2 ^ (id - 1)) ~= 0 then table.insert(out, id) end
	end
	return out
end

local function namesOf(ids, nameOf)
	local names = {}
	for _, id in ipairs(ids) do table.insert(names, nameOf(id) or "?") end
	if #names < 3 then return table.concat(names, " or ") end
	return table.concat(names, ", ", 1, #names - 1) .. ", or " .. names[#names]
end

local function raceNames(q) return namesOf(idsOf(q.races, RACES), function (id) return J.RACE_NAME[id] end) end
local function classNames(q) return namesOf(idsOf(q.classes, CLASSES), function (id) return J.ClassName(id) end) end

local function an(word)
	return (word:match("^[AEIOU]") and "an " or "a ") .. word
end

local function playerClassId()
	local _, token = UnitClass("player")
	for id, file in pairs(J.CLASS_FILE) do if file == token then return id end end
	return 0
end

-- What a quest this character can't do needs: "Needs an Orc or Troll", "Needs an Alliance character".
local function needText(q, view)
	local own = J.OwnFaction and J.OwnFaction()
	local who = raceNames(q)
	if who == "" then
		local team = q.team or ((view == "A" or view == "H") and view) or nil
		if team and team ~= own then who = TEAM[team].name end
	end
	local class = playerClassId()
	if (q.classes or 0) ~= 0 and (class == 0 or bit.band(q.classes, 2 ^ (class - 1)) == 0) then
		who = (who ~= "" and (who .. " ") or "") .. classNames(q)
	elseif who == "Alliance" or who == "Horde" then
		who = who .. " character"
	end
	return who ~= "" and ("Needs " .. an(who)) or "Not for this character"
end

-- Whether a quest is about to be gone for this character: at a later progression stage, or within two
-- levels of the highest it can be done at. The text says when.
local function leaving(q)
	if q.state == Q.DONE or q.state == Q.MISSED or has(q, 1) or has(q, 2) then return nil end
	if (q.endStage or 0) > 0 and J.Has(J.HELLO_PROGRESSION) and (J.state or 18) < q.endStage then
		return "Leaves at stage " .. q.endStage
	end
	local level = UnitLevel("player") or 0
	if (q.endLevel or 0) > 0 and level <= q.endLevel and level >= q.endLevel - 1 then
		return "Leaves after level " .. q.endLevel
	end
	return nil
end

-- A quest's icon, and whether it is drawn gray.
local function iconOf(q)
	if q.half and q.state == Q.DONE then return "Interface\\RaidFrame\\ReadyCheck-Waiting", false end
	if (q.unobtainable or 0) > 0 and q.state == Q.LOCKED then return "Interface\\RaidFrame\\ReadyCheck-NotReady", true end
	local st = STATE[q.state] or STATE[Q.LOCKED]
	local open = q.state == Q.AVAILABLE or q.state == Q.LOW_LEVEL or q.state == Q.PREREQ or q.state == Q.LOCKED
	if leaving(q) then
		if q.state == Q.COMPLETE then return TIMED.turnIn, false end
		if open then return TIMED.available, false end
	end
	if bit.band(q.flags or 0, 7) ~= 0 then
		if q.state == Q.COMPLETE then return DAILY.turnIn, false end
		-- as over the giver's head: blue ! for a daily or weekly one, blue ? for one that can be turned in again and again
		if q.state == Q.AVAILABLE then return bit.band(q.flags, 3) == 0 and DAILY.turnIn or DAILY.available, false end
	end
	return st.icon, st.grey and true or false
end

local function statusOf(q, view)
	local st = STATE[q.state] or STATE[Q.LOCKED]
	local text, color = st.text, st.color
	if q.half and q.state == Q.DONE then return "To do on " .. TEAM[q.half == "A" and "H" or "A"].name, { 1, 0.82, 0 } end
	if q.state == Q.DONE then return text, color end
	if (q.unobtainable or 0) > 0 and q.state == Q.LOCKED then return "Unobtainable", { 0.65, 0.6, 0.6 } end
	if has(q, 1) and q.state == Q.LOCKED then return needText(q, view), color end
	if has(q, 2) then return "Missed here", color end
	if has(q, 8) and q.state == Q.LOCKED then return "Not offered today", color end
	if q.state == Q.LOW_LEVEL then text = "Needs level " .. (q.minLevel or "?") end
	if q.state == Q.ERA and q.era and q.era > 0 then text = "Progression stage " .. q.era end
	if q.state == Q.AVAILABLE then
		local soon = leaving(q)
		if soon then return soon, VIOLET end
		if doneBefore(q) then text = "Done before, can repeat" end
	end
	return text, color
end

-- The color of a quest's name: its faction's, else its class's when only one class can do it.
local function nameColor(q)
	if q.team then return unpack(TEAM[q.team].color) end
	local classes = idsOf(q.classes, CLASSES)
	local file = #classes == 1 and J.CLASS_FILE[classes[1]]
	local c = file and RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
	if c then return c.r, c.g, c.b end
	return 0.95, 0.92, 0.87
end

-- What kind of quest it is, for its tags.
local function tagsOf(q)
	local tags = {}
	local flags = q.flags or 0
	local name = TYPES[q.type or 0]
	if not name and not q.type then
		name = bit.band(flags, 16) ~= 0 and "Heroic" or bit.band(flags, 32) ~= 0 and "Raid" or bit.band(flags, 8) ~= 0 and "Group" or nil
	end
	if name then table.insert(tags, name) end
	if has(q, 4) and name ~= "World event" then table.insert(tags, "World event") end
	if bit.band(flags, 1) ~= 0 and (q.type or 0) < 1001 then table.insert(tags, "Daily")
	elseif bit.band(flags, 2) ~= 0 then table.insert(tags, "Weekly")
	elseif bit.band(flags, 4) ~= 0 then table.insert(tags, "Repeatable") end
	if q.leadsTo then table.insert(tags, "Breadcrumb") end
	if (q.unobtainable or 0) > 0 then table.insert(tags, "Unobtainable") end
	return tags
end

-- Who alone can do a quest: "Orc or Troll, Warrior", or nil.
local function whoOf(q)
	local who = {}
	if raceNames(q) ~= "" then table.insert(who, raceNames(q)) elseif q.team then table.insert(who, TEAM[q.team].name) end
	if classNames(q) ~= "" then table.insert(who, classNames(q)) end
	return #who > 0 and table.concat(who, ", ") or nil
end

-- When a quest leaves, whether it is missed, and who has done it, a line each.
local function notesOf(q, view)
	local lines = {}
	local function add(label, text) table.insert(lines, "|cffffd200" .. label .. ":|r " .. text) end
	if q.state ~= Q.DONE and q.state ~= Q.MISSED and (q.endStage or 0) > 0 and J.Has(J.HELLO_PROGRESSION) then
		local tier = J.TIER_NAMES and J.TIER_NAMES[q.endStage]
		table.insert(lines, "|cffc299ffLeaves for good when a character reaches progression stage " .. q.endStage .. "/18" .. (tier and (" (" .. tier .. ")") or "") .. ".|r")
	end
	if q.state ~= Q.DONE and q.state ~= Q.MISSED and (q.endLevel or 0) > 0 then
		table.insert(lines, "|cffc299ffCan't be done after level " .. q.endLevel .. ".|r")
	end
	if q.state == Q.MISSED then
		table.insert(lines, "|cffff5040Missed for good on this character.|r")
	elseif has(q, 2) then
		table.insert(lines, "This character missed it. Another one can still do it.")
	end
	if q.half then table.insert(lines, "Done on " .. TEAM[q.half].name .. ". Still to do on " .. TEAM[q.half == "A" and "H" or "A"].name .. ".") end
	if has(q, 8) then table.insert(lines, "One of a rotation: not on offer today.") end
	if view and view ~= "C" and q.doneBy then
		add("Done by", q.doneBy .. ((q.doneCount or 0) > 1 and (" and " .. (q.doneCount - 1) .. " more") or ""))
	end
	if (q.unobtainable or 0) > 0 then table.insert(lines, "Nobody can do it, so it counts in no total.") end
	return lines
end

-- The lines of an opened quest's card that say what it is, before its objectives.
local function cardLines(q, view)
	local lines = {}
	local function add(label, text) table.insert(lines, "|cffffd200" .. label .. ":|r " .. text) end
	local tags = tagsOf(q)
	if #tags > 0 then add("Type", table.concat(tags, ", ")) end
	local who = whoOf(q)
	if who then add("For", who .. " only") end
	if (q.steps or 0) > 1 then add("Chain", "part " .. ((q.step or 0) + 1) .. " of " .. q.steps) end
	for _, line in ipairs(notesOf(q, view)) do table.insert(lines, line) end
	return lines
end

-- A quest's objectives, a line each: its text, then what to slay, use, and bring.
local function objectivesOf(detail)
	local lines = {}
	if detail.objectives ~= "" then table.insert(lines, detail.objectives) end
	for _, k in ipairs(detail.kills) do
		table.insert(lines, "|cffffd200-|r " .. (k.target < 0 and "Use " or "Slay ") .. k.name .. (k.count and k.count > 1 and (" x" .. k.count) or ""))
	end
	for _, it in ipairs(detail.items) do
		table.insert(lines, "|cffffd200-|r " .. (GetItemInfo(it.item) or it.name) .. (it.count > 1 and (" x" .. it.count) or ""))
	end
	return lines
end

-----------------------------------------
-- rows

local function makeRewardButton(parent)
	local b = J.CreateItemButton(parent, 24)
	b:SetScript("OnEnter", function (self)
		if self.entry then
			J.ShowItemTooltip(self, self.entry)
			if self.choice then GameTooltip:AddLine("One of these rewards, your choice.", 0.8, 0.8, 0.8) end
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function () GameTooltip:Hide() end)
	b:SetScript("OnClick", function (self)
		if self.entry then J.HandleItemClick(self.entry, GetItemInfo(self.entry), select(3, GetItemInfo(self.entry))) end
	end)
	return b
end

local function makeRow(c, list)
	local r = CreateFrame("Button", nil, c)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(18, 18)
	r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -5)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 28, -6)
	r.name:SetJustifyH("LEFT")
	r.marks, r.tags = {}, {} -- Tofu: restriction icons and type tags after the name
	r.pay = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.pay:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -6)
	r.pay:SetJustifyH("RIGHT")
	r.giver = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.giver:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
	r.giver:SetJustifyH("LEFT")
	r.giver:SetTextColor(0.75, 0.75, 0.75)
	r.status = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.status:SetPoint("TOPRIGHT", r.pay, "BOTTOMRIGHT", 0, -3)
	r.status:SetJustifyH("RIGHT")
	r.rewards = {}
	r.detail = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.detail:SetJustifyH("LEFT")
	r.detail:SetJustifyV("TOP")
	r.chain = CreateFrame("Button", nil, r)
	r.chain:SetHeight(14)
	r.chain.text = r.chain:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.chain.text:SetAllPoints(r.chain)
	r.chain.text:SetJustifyH("LEFT")
	r.chain.text:SetTextColor(0.75, 0.75, 0.75)
	r.chain:SetScript("OnClick", function (self)
		local q = self:GetParent().quest
		if q and q.start and self.pin then J.ShowOnMap("Q", q.start.id) end
	end)
	r.chain:SetScript("OnEnter", function (self)
		local q = self:GetParent().quest
		if not (q and q.start) then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:SetText(q.start.name, 1, 0.82, 0)
		GameTooltip:AddLine("The first of the " .. q.steps .. " quests in this chain.", 1, 1, 1, true)
		if self.pin then GameTooltip:AddLine("Click to flag " .. q.start.giver .. " on your map.", 0.5, 0.85, 1, true) end
		GameTooltip:Show()
	end)
	r.chain:SetScript("OnLeave", function () GameTooltip:Hide() end)
	r.mapButton = J.CreateButton(r, "Show source on map", 150, 20)
	r.mapButton:SetScript("OnClick", function (self)
		local q = self:GetParent().quest
		if q then J.ShowOnMap("Q", q.id) end
	end)
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	hl:SetBlendMode("ADD")
	hl:SetVertexColor(1, 1, 1, 0.15)
	hl:SetAllPoints(r)
	r.band = r:CreateTexture(nil, "BACKGROUND")
	r.band:SetAllPoints(r)
	r.band:SetTexture(1, 1, 1, 0.04)
	r:SetScript("OnClick", function (self)
		local q = self.quest
		if not q then return end
		if IsModifiedClick("CHATLINK") then
			local link = string.format("|cffffff00|Hquest:%d:%d|h[%s]|h|r", q.id, q.level or 0, q.name)
			if not ChatEdit_InsertLink(link) then ChatFrame_OpenChat(link) end
			return
		end
		list.open = list.open ~= q.id and q.id or nil
		list:Render(list.quests, list.all)
	end)
	return r
end

-- Tofu: the n-th restriction icon of a row, 16 x 16, with its text on hover. A click on it is a
-- click on the row.
local function markOf(r, n)
	local m = r.marks[n]
	if m then return m end
	m = CreateFrame("Button", nil, r)
	m:SetSize(16, 16)
	m.icon = m:CreateTexture(nil, "OVERLAY")
	m.icon:SetAllPoints(m)
	m.text = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	m.text:SetPoint("CENTER", m, "CENTER", 0, 0)
	m:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.tip or "", 1, 1, 1)
		GameTooltip:Show()
	end)
	m:SetScript("OnLeave", function () GameTooltip:Hide() end)
	m:SetScript("OnClick", function (self, ...)
		local row = self:GetParent()
		local click = row:GetScript("OnClick")
		if click then click(row, ...) end
	end)
	r.marks[n] = m
	return m
end

local function tagOf(r, n)
	local t = r.tags[n]
	if t then return t end
	t = CreateFrame("Frame", nil, r)
	t:SetHeight(14)
	t:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	t:SetBackdropBorderColor(0.66, 0.56, 0.36, 1)
	t.text = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	t.text:SetPoint("CENTER", t, "CENTER", 0, 0)
	t.text:SetTextColor(0.94, 0.86, 0.66)
	r.tags[n] = t
	return t
end

-- Fills a row's icons and tags, and places them after its name, which gets what is left of width.
local function placeMarks(r, q, width)
	local marks, tags = {}, tagsOf(q)
	if q.team then table.insert(marks, { crest = TEAM[q.team].crest, tip = TEAM[q.team].name .. " only" }) end
	for _, id in ipairs(idsOf(q.races, RACES)) do table.insert(marks, { text = J.RaceIcon(id, 0, 16), tip = raceNames(q) .. " only" }) end
	for _, id in ipairs(idsOf(q.classes, CLASSES)) do table.insert(marks, { text = J.ClassIcon(id, 16), tip = classNames(q) .. " only" }) end
	local taken = #marks * 18
	for n, text in ipairs(tags) do
		local t = tagOf(r, n)
		t.text:SetText(text)
		t:SetWidth((t.text:GetStringWidth() or 40) + 8)
		taken = taken + t:GetWidth() + 4
	end
	r.name:SetWidth(0)
	local wanted = (r.name:GetStringWidth() or width) + 2
	local nameWidth = math.max(60, math.min(wanted, width - taken - 6))
	r.name:SetWidth(nameWidth)
	r.name:SetHeight(14)
	local x = 28 + nameWidth + 4
	for n, mark in ipairs(marks) do
		local m = markOf(r, n)
		m.tip = mark.tip
		m.text:SetText(mark.text or "")
		if mark.crest then
			m.icon:SetTexture(mark.crest)
			m.icon:SetTexCoord(0, 0.62, 0, 0.62)
			m.icon:Show()
		else
			m.icon:Hide()
		end
		m:ClearAllPoints()
		m:SetPoint("TOPLEFT", r, "TOPLEFT", x, -5)
		m:Show()
		x = x + 18
	end
	for n = #marks + 1, #r.marks do r.marks[n]:Hide() end
	for n = 1, #tags do
		local t = r.tags[n]
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", r, "TOPLEFT", x, -6)
		t:Show()
		x = x + t:GetWidth() + 4
	end
	for n = #tags + 1, #r.tags do r.tags[n]:Hide() end
end

-- Tofu: a breadcrumb of a chain group that isn't in the list itself (another zone's): icon,
-- name, giver and where, state; click flags its giver.
local function makeCrumbRow(c)
	local b = CreateFrame("Button", nil, c)
	b:SetHeight(30)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(16, 16)
	b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 4, -5)
	b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 26, -5)
	b.name:SetJustifyH("LEFT")
	b.giver = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.giver:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
	b.giver:SetJustifyH("LEFT")
	b.giver:SetTextColor(0.75, 0.75, 0.75)
	b.status = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.status:SetPoint("TOPRIGHT", b, "TOPRIGHT", -6, -6)
	b.status:SetJustifyH("RIGHT")
	b.band = b:CreateTexture(nil, "BACKGROUND")
	b.band:SetAllPoints(b)
	b.band:SetTexture(1, 1, 1, 0.03)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	hl:SetBlendMode("ADD")
	hl:SetVertexColor(1, 1, 1, 0.15)
	hl:SetAllPoints(b)
	b:SetScript("OnClick", function (self)
		if self.crumb and self.pin then J.ShowOnMap("Q", self.crumb.id) end
	end)
	b:SetScript("OnEnter", function (self)
		local cr = self.crumb
		if not cr then return end
		local st = STATE[cr.state] or STATE[Q.LOCKED]
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:SetText(cr.name, 1, 0.82, 0)
		GameTooltip:AddLine("A breadcrumb: an optional quest that sends you to this chain. It counts as a quest.", 1, 1, 1, true)
		GameTooltip:AddLine(st.text, st.color[1], st.color[2], st.color[3])
		if cr.state == Q.MISSED then
			GameTooltip:AddLine("You took the quest it leads to first, so it can't be taken anymore.", 0.8, 0.8, 0.8, true)
		elseif cr.state ~= Q.DONE then
			GameTooltip:AddLine("Take it before the quest it leads to, or it is missed.", 0.8, 0.8, 0.8, true)
		end
		if self.pin then GameTooltip:AddLine("Click to flag " .. cr.giver .. " on your map.", 0.5, 0.85, 1, true) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function () GameTooltip:Hide() end)
	return b
end

-- Tofu: a chain group's header: open or closed, the chain's name, done of total, level range,
-- the next step's state, and where the chain starts when its first quest is elsewhere.
local function makeGroupRow(c, list)
	local g = CreateFrame("Button", nil, c)
	g.toggle = g:CreateTexture(nil, "ARTWORK")
	g.toggle:SetSize(J.CARET_SIZE, J.CARET_SIZE)
	g.toggle:SetPoint("TOPLEFT", g, "TOPLEFT", 5, -7)
	g.icon = g:CreateTexture(nil, "ARTWORK")
	g.icon:SetSize(16, 16)
	g.icon:SetPoint("LEFT", g.toggle, "RIGHT", 4, 0)
	g.name = g:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	g.name:SetPoint("LEFT", g.icon, "RIGHT", 6, 0)
	g.name:SetJustifyH("LEFT")
	g.count = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	g.count:SetPoint("TOPRIGHT", g, "TOPRIGHT", -6, -7)
	g.count:SetJustifyH("RIGHT")
	g.start = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	g.start:SetPoint("TOPLEFT", g, "TOPLEFT", 44, -24)
	g.start:SetJustifyH("LEFT")
	g.start:SetTextColor(0.75, 0.75, 0.75)
	g.band = g:CreateTexture(nil, "BACKGROUND")
	g.band:SetAllPoints(g)
	g.band:SetTexture(1, 0.82, 0, 0.08)
	local hl = g:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	hl:SetBlendMode("ADD")
	hl:SetVertexColor(1, 1, 1, 0.15)
	hl:SetAllPoints(g)
	g:SetScript("OnClick", function (self)
		if not self.key then return end
		setGroupOpen(self.key, not self.open)
		list:Render(list.quests, list.all)
	end)
	return g
end

-- Tofu: the list as items in the order given: { quest = q } for a quest in no chain, else one
-- { group = key, quests = {...}, crumbs = {...} } per chain where its first quest in the list is.
-- A breadcrumb that's in the list itself goes into its chain's group, first. all: every quest of
-- the heading, filtered or not, for the groups' done counts.
local function groupKey(q)
	if q.group then return q.group end
	if q.breadcrumbs and #q.breadcrumbs > 0 then return q.id end
	return nil
end

local function buildItems(quests, all)
	local crumbGroup = {}
	for _, q in ipairs(all) do
		local key = groupKey(q)
		if key then
			for _, b in ipairs(q.breadcrumbs or {}) do crumbGroup[b.id] = crumbGroup[b.id] or key end
		end
	end
	local items, groups = {}, {}
	local function groupFor(key)
		local g = groups[key]
		if not g then
			g = { group = key, quests = {}, crumbs = {}, seen = {}, counted = {}, total = 0, done = 0 }
			groups[key] = g
			table.insert(items, g)
		end
		return g
	end
	for _, q in ipairs(quests) do
		local key = groupKey(q) or crumbGroup[q.id]
		if key then
			local g = groupFor(key)
			if crumbGroup[q.id] == key and not q.group then
				table.insert(g.crumbs, q)      -- a breadcrumb in the list itself: a full row, first
			else
				table.insert(g.quests, q)
			end
			g.seen[q.id] = true
		else
			table.insert(items, { quest = q })
		end
	end
	-- Breadcrumbs from other zones (B rows), and the counts over every quest of the heading.
	for _, q in ipairs(all) do
		local key = groupKey(q) or crumbGroup[q.id]
		local g = key and groups[key]
		if g then
			if not g.counted[q.id] then
				g.counted[q.id] = true
				g.total = g.total + 1
				if memberDone(q) then g.done = g.done + 1 end
			end
			for _, b in ipairs(q.breadcrumbs or {}) do
				if not g.counted[b.id] then
					g.counted[b.id] = true
					g.total = g.total + 1
					if b.state == Q.DONE then g.done = g.done + 1 end
				end
				if not g.seen[b.id] then
					g.seen[b.id] = true
					table.insert(g.crumbs, { crumb = b })
				end
			end
		end
	end
	-- A group shows when one of its quests passed the filters.
	local out = {}
	for _, item in ipairs(items) do
		if item.quest or #item.quests > 0 then table.insert(out, item) end
	end
	return out
end

local function payText(q)
	local parts = {}
	if q.xp and q.xp > 0 then table.insert(parts, J.Number(q.xp) .. " XP") end
	if q.money and q.money > 0 then table.insert(parts, J.Money(q.money)) end
	return table.concat(parts, "  ")
end

local function giverText(q)
	local text = ""
	if q.giverKind == "I" then
		text = "Starts from " .. (GetItemInfo(q.giverEntry) or q.giver) .. (q.where ~= "" and (", " .. q.where:lower()) or "")
	elseif q.type == 1001 then
		text = "Queue for this random dungeon in the Dungeon Finder and finish it"
	elseif q.type == 1002 then
		text = "Finish another random dungeon on the same day"
	elseif q.type == 1003 then
		text = "Queue for this boss in the Dungeon Finder during its holiday"
	elseif q.giver ~= "" then
		text = q.giver .. (q.where ~= "" and ("  -  " .. q.where) or "")
	end
	if q.note and q.note ~= "" then
		text = text ~= "" and (text .. "  |cff808080(" .. q.note .. ")|r") or ("|cff808080" .. q.note .. "|r")
	end
	return text
end

-- Where the chain a quest is part of starts: the first quest, who gives it and where.
local function chainText(q)
	local s = q.start
	local text = "Chain starts with |cffffd200" .. s.name .. "|r"
	if s.giverKind == "I" then
		text = text .. ", from " .. s.giver
	elseif s.giver ~= "" then
		text = text .. "  -  " .. s.giver .. (s.where ~= "" and (", " .. s.where) or "")
	end
	return text
end

local function flagText(q)
	if (q.steps or 0) > 1 then
		return " |cff9d9d9d(Part " .. ((q.step or 0) + 1) .. " of " .. q.steps .. ")|r"
	elseif q.step and q.step > 0 then
		return " |cff9d9d9d(Part " .. (q.step + 1) .. ")|r"
	end
	return ""
end

local function placeRewards(r, q, width, y, lazy, left)
	left = left or 28
	for _, b in ipairs(r.rewards) do b:Hide() end
	local list = {}
	for _, it in ipairs(q.rewards) do table.insert(list, { id = it.id, n = it.n }) end
	for _, it in ipairs(q.choices) do table.insert(list, { id = it.id, n = it.n, choice = true }) end
	if #list == 0 then return y end
	local x = left
	for i, it in ipairs(list) do
		local b = r.rewards[i]
		if not b then
			b = makeRewardButton(r)
			r.rewards[i] = b
		end
		local _, _, quality = GetItemInfo(it.id)
		if not quality and not lazy then J.QueryItem(it.id) end
		b.entry = it.id
		b.choice = it.choice
		b:SetItem(J.ItemIcon(it.id), quality, it.n)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", r, "TOPLEFT", x, -y)
		b:Show()
		x = x + 28
		if x > width - 28 and list[i + 1] then
			x = left
			y = y + 28
		end
	end
	return y + 28
end

-- The short word at the right of a line of the Quests page (TofuQuestLog.lua): which faction still has it to do, else its kind.
local SHORT = { ["World event"] = "Event", ["Dungeon Finder"] = "Finder" }
local function sideText(q)
	if q.half and q.state == Q.DONE then
		local other = q.half == "A" and "H" or "A"
		local c = TEAM[other].color
		return string.format("|cff%02x%02x%02x%s|r", c[1] * 255, c[2] * 255, c[3] * 255, TEAM[other].name)
	end
	if leaving(q) then return "|cffc299ffLeaves soon|r" end
	local tag = tagsOf(q)[1]
	return tag and tag ~= "Unobtainable" and ("|cffb8a77c" .. (SHORT[tag] or tag) .. "|r") or ""
end

-- The faction, race, and class icons of a quest as one text (no more than three), and its width.
local CREST = { A = "|TInterface\\TargetingFrame\\UI-PVP-Alliance:14:14:0:0:64:64:0:40:0:40|t", H = "|TInterface\\TargetingFrame\\UI-PVP-Horde:14:14:0:0:64:64:0:40:0:40|t" }
local function marksOf(q)
	local out = {}
	if q.team then table.insert(out, CREST[q.team]) end
	for _, id in ipairs(idsOf(q.races, RACES)) do if #out < 3 then table.insert(out, (J.RaceIcon(id, 0, 14))) end end
	for _, id in ipairs(idsOf(q.classes, CLASSES)) do if #out < 3 then table.insert(out, (J.ClassIcon(id, 14))) end end
	return out
end

-- What the Quests page's own list and pane share with this one.
J.QuestLook = {
	statusOf = statusOf, iconOf = iconOf, nameColor = nameColor, tagsOf = tagsOf, whoOf = whoOf, notesOf = notesOf, objectivesOf = objectivesOf,
	sideText = sideText, markText = function (q) return table.concat(marksOf(q)) end, markWidth = function (q) return #marksOf(q) * 14 end,
	doneBefore = doneBefore, memberDone = memberDone, groupOpen = groupOpen, setGroupOpen = setGroupOpen, buildItems = buildItems,
	payText = payText, giverText = giverText, chainText = chainText, placeRewards = placeRewards,
}

-----------------------------------------
-- the list

-- A scrolling list of quests on parent: list.scroll is the scroll frame to anchor,
-- list:Render(quests) shows them (in the order given), list.view (Tofu) is the view they were asked
-- for, for their texts (nil: the character's own), list:Reset() closes the open one and
-- scrolls back to the top, list.highlight marks a quest and list:ScrollTo(id) brings it in view. lazyItems: don't ask the server for reward items the client hasn't
-- seen (a long list would ask for hundreds at once); their tooltips still ask on hover.
function J.CreateQuestList(parent, lazyItems)
	local list = {}
	local scroll = J.CreateScrollArea(parent)
	scroll:SetScript("OnMouseWheel", function (self, delta)
		local max = math.max(0, self.content:GetHeight() - self:GetHeight())
		self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 60)))
	end)
	list.scroll = scroll
	local c = scroll.content
	local rows = J.CreatePool(function () return makeRow(c, list) end)
	local crumbRows = J.CreatePool(function () return makeCrumbRow(c) end)    -- Tofu
	local groupRows = J.CreatePool(function () return makeGroupRow(c, list) end) -- Tofu
	local serial = 0

	function list:Reset()
		self.open = nil
		self.highlight = nil
		scroll:ScrollToTop()
	end

	function list:ScrollTo(id)
		local y = self.rowY and self.rowY[id]
		if not y then return false end
		local max = math.max(0, c:GetHeight() - scroll:GetHeight())
		scroll:SetVerticalScroll(math.max(0, math.min(max, y)))
		return true
	end

	function list:Render(quests, all)
		self.quests = quests or {}
		self.all = all or self.quests
		serial = serial + 1
		local mine = serial
		rows:Reset()
		crumbRows:Reset()
		groupRows:Reset()
		local full = math.max(200, scroll:GetWidth() - 8)
		local y = 0
		self.rowY = {}

		local function placeQuest(q, x, width, inGroup)
			local r = rows:Get()
			r.quest = q
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", c, "TOPLEFT", x, -y)
			r:SetWidth(width)
			self.rowY[q.id] = y
			if q.id == list.highlight then r.band:SetTexture(1, 0.82, 0, 0.18) else r.band:SetTexture(1, 1, 1, 0.04) end
			local icon, grey = iconOf(q)
			r.icon:SetTexture(icon)
			r.icon:SetDesaturated(grey)

			local level = q.level and q.level > 0 and q.level or q.minLevel
			local color = GetQuestDifficultyColor and GetQuestDifficultyColor(level) or { r = 1, g = 0.82, b = 0 }
			r.name:SetText(string.format("|cff%02x%02x%02x[%d]|r %s", color.r * 255, color.g * 255, color.b * 255, level or 0, q.name) .. flagText(q))
			r.name:SetTextColor(nameColor(q))
			r.pay:SetText(payText(q))
			placeMarks(r, q, width - 28 - (r.pay:GetStringWidth() or 0) - 16)
			local status, statusColor = statusOf(q, list.view)
			r.status:SetText(status)
			r.status:SetTextColor(statusColor[1], statusColor[2], statusColor[3])
			r.giver:SetText(giverText(q))
			r.giver:SetWidth(math.max(80, width - 28 - (r.status:GetStringWidth() or 120) - 16))

			local top = 42
			if not inGroup and q.start and (q.step or 0) > 0 then
				r.chain.text:SetText(chainText(q))
				r.chain.pin = q.start.giverKind ~= "I" and q.start.giver ~= "" and J.Has(J.HELLO_MAP_PINS)
				r.chain:ClearAllPoints()
				r.chain:SetPoint("TOPLEFT", r, "TOPLEFT", 28, -38)
				r.chain:SetWidth(width - 40)
				r.chain:Show()
				top = 54
			else
				r.chain:Hide()
			end
			local h = placeRewards(r, q, width, top, lazyItems)
			if list.open == q.id then
				r.detail:ClearAllPoints()
				r.detail:SetPoint("TOPLEFT", r, "TOPLEFT", 28, -h - 2)
				r.detail:SetWidth(width - 40)
				r.detail:SetText("Loading...")
				r.detail:Show()
				local d = r.detail
				local function fill(detail)
					if not detail then d:SetText("The objectives couldn't be loaded.") return end
					local lines = cardLines(q, list.view)
					for _, line in ipairs(objectivesOf(detail)) do table.insert(lines, line) end
					if q.leadsTo then
						table.insert(lines, "|cffffd200Leads to:|r " .. q.leadsTo.name)
					end
					if detail.prev then
						table.insert(lines, (detail.prev.done and "|cff40ff40Done:|r " or "|cffff6060First:|r ") .. detail.prev.name)
					end
					d:SetText(table.concat(lines, "\n"))
				end
				local waiting = true
				J.LoadQuestDetail(q.id, function (detail)
					if mine ~= serial then return end
					fill(detail)
					-- The detail arrived after the layout: lay out again with its height. Not
					-- after a failure, which would only ask again.
					if detail and not waiting then list:Render(list.quests, list.all) end
				end)
				waiting = false
				h = h + 4 + d:GetStringHeight() + 6
				if q.giverKind ~= "I" and J.Has(J.HELLO_MAP_PINS) then
					r.mapButton:ClearAllPoints()
					r.mapButton:SetPoint("TOPLEFT", r, "TOPLEFT", 28, -h)
					r.mapButton:Show()
					h = h + 26
				else
					r.mapButton:Hide()
				end
			else
				r.detail:Hide()
				r.mapButton:Hide()
			end
			r:SetHeight(h + 4)
			return h + 8
				end

		local function placeCrumb(cr, x, width)
			local st = STATE[cr.state] or STATE[Q.LOCKED]
			local b = crumbRows:Get()
			b.crumb = cr
			b.pin = cr.giverKind ~= "I" and cr.giver ~= "" and J.Has(J.HELLO_MAP_PINS)
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", c, "TOPLEFT", x, -y)
			b:SetWidth(width)
			b.icon:SetTexture(st.icon)
			b.icon:SetDesaturated(st.grey and true or false)
			b.name:SetText(cr.name .. " |cff9d9d9d(Breadcrumb, optional)|r")
			b.name:SetWidth(width - 160)
			b.giver:SetText(cr.giverKind == "I" and ("Starts from " .. cr.giver) or (cr.giver ~= "" and (cr.giver .. (cr.where ~= "" and ("  -  " .. cr.where) or "")) or ""))
			b.giver:SetWidth(width - 40)
			b.status:SetText(st.text)
			b.status:SetTextColor(st.color[1], st.color[2], st.color[3])
			self.rowY[cr.id] = self.rowY[cr.id] or y
			return 34
		end

		local function placeGroup(item)
			local first = item.quests[1]
			local members = {}
			for _, m in ipairs(item.crumbs) do table.insert(members, m) end
			for _, m in ipairs(item.quests) do table.insert(members, m) end
			local open = groupOpen(item.group)
			for _, m in ipairs(members) do
				local id = m.crumb and m.crumb.id or m.id
				if id == list.highlight or id == list.open or id == list.focus then open = true end
			end
			-- the next step: the first one you can do now, else the first not done
			local nextState, nextMember, low, high
			for _, m in ipairs(members) do
				local st = m.crumb and m.crumb.state or m.state
				if not nextState and (st == Q.AVAILABLE or st == Q.ACTIVE or st == Q.COMPLETE) then nextState, nextMember = st, m end
				if not m.crumb then
					local level = m.level and m.level > 0 and m.level or m.minLevel or 0
					if level > 0 then
						low = math.min(low or level, level)
						high = math.max(high or level, level)
					end
				end
			end
			if not nextState then
				for _, m in ipairs(members) do
					local st = m.crumb and m.crumb.state or m.state
					if (st ~= Q.DONE or m.half) and not (not m.crumb and doneBefore(m)) then nextState, nextMember = st, m break end
				end
			end
			local g = groupRows:Get()
			g.key, g.open = item.group, open
			g:ClearAllPoints()
			g:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y)
			g:SetWidth(full)
			J.SetCaret(g.toggle, open)
			local st = STATE[nextState or Q.DONE] or STATE[Q.LOCKED]
			if nextMember and not nextMember.crumb then
				local icon, grey = iconOf(nextMember)
				g.icon:SetTexture(icon)
				g.icon:SetDesaturated(grey)
			else
				g.icon:SetTexture(st.icon)
				g.icon:SetDesaturated(st.grey and true or false)
			end
			local levels = low and (low == high and (" [" .. low .. "]") or (" [" .. low .. "-" .. high .. "]")) or ""
			g.name:SetText((first.chainName or first.name) .. "|cff9d9d9d" .. levels .. "|r")
			g.name:SetWidth(full - 170)
			local text = item.done .. "/" .. item.total .. " done"
			g.count:SetText(item.done >= item.total and ("|cff40ff40" .. text .. "|r") or text)
			-- where the chain starts, when its first quest isn't in this group
			local startHere = false
			for _, m in ipairs(item.quests) do
				if first.start and m.id == first.start.id then startHere = true end
			end
			local h = 26
			if first.start and not startHere then
				g.start:SetText(chainText(first))
				g.start:SetWidth(full - 60)
				g.start:Show()
				h = 40
			else
				g.start:Hide()
			end
			g:SetHeight(h)
			y = y + h + 4
			if open then
				for _, m in ipairs(members) do
					if m.crumb then
						y = y + placeCrumb(m.crumb, 16, full - 16)
					else
						y = y + placeQuest(m, 16, full - 16, true)
					end
				end
			end
		end

		for _, item in ipairs(buildItems(self.quests, self.all)) do
			if item.quest then
				y = y + placeQuest(item.quest, 0, full, false)
			else
				placeGroup(item)
			end
		end
		scroll:SetContentHeight(y)
	end

	return list
end

-----------------------------------------
-- the instance page's Quests tab: the instance's quests

local pane = CreateFrame("Frame")

local filterCheck = J.CreateCheck(pane, "Hide quests I've done")
filterCheck:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 2)
filterCheck:SetScript("OnClick", function (self)
	JournalCharDB.hideDoneQuests = self:GetChecked() and true or nil
	pane:Refresh(J.ctx)
end)

local countText = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
countText:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -4, -6)
countText:SetJustifyH("RIGHT")

local list = J.CreateQuestList(pane)
list.scroll:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, -28)
list.scroll:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -22, 0)

local empty = pane:CreateFontString(nil, "OVERLAY", "GameFontDisable")
empty:SetPoint("TOP", pane, "TOP", 0, -80)
empty:SetWidth(380)

local serial = 0

function pane:Refresh(ctx)
	serial = serial + 1
	local mine = serial
	filterCheck:SetChecked(JournalCharDB.hideDoneQuests and true or false)
	if pane.lastInst ~= ctx.inst.id then
		pane.lastInst = ctx.inst.id
		list:Reset()
	end
	J.LoadQuests(ctx.inst, function (quests)
		if mine ~= serial then return end
		quests = J.QuestsForTier(ctx.inst, J.view.tier, quests)
		local shown, done = {}, 0
		for _, q in ipairs(quests or {}) do
			-- Tofu: a repeatable done before counts as done, as in the Quests tab's heading counts.
			if q.state == Q.DONE or doneBefore(q) then done = done + 1 end
			if not (JournalCharDB.hideDoneQuests and q.state == Q.DONE) then table.insert(shown, q) end
		end
		list:Render(shown, quests)
		countText:SetText(quests and (#quests .. " quests, " .. done .. " done") or "")
		if not quests then
			empty:SetText("The quests couldn't be loaded.")
			empty:Show()
		elseif #shown == 0 then
			empty:SetText(#quests == 0 and "No quests for this instance." or "You've done every quest here.")
			empty:Show()
		else
			empty:Hide()
		end
	end)
end

J.On("QUESTS_STALE", function () if pane:IsShown() and J.ctx then pane:Refresh(J.ctx) end end)

J.RegisterPane("quests", pane)
