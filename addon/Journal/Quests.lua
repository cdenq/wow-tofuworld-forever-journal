-- Quest lists: each quest with your status on it (to pick up, in your log, ready to turn in,
-- done, too low, needs an earlier quest, not in your era yet; Tofu: a breadcrumb you went past is
-- Missed, a repeatable done before shows "Done before", and each quest lists the breadcrumbs that
-- lead into its chain), who gives it and where, the XP and
-- money it pays you and its reward items, and for a quest in a chain where the chain starts (click
-- it for a map flag on that giver). Click a quest for its objectives and a map flag on its
-- giver. J.CreateQuestList makes one; the instance page's Quests tab (below) and the journal's
-- Quests window tab (QuestTab.lua) both use it.

local J = Journal
local Q = J.QUEST

local STATE = {
	[Q.AVAILABLE] = { icon = "Interface\\GossipFrame\\AvailableQuestIcon", text = "Available", color = { 1, 0.82, 0 } },
	[Q.ACTIVE] = { icon = "Interface\\GossipFrame\\IncompleteQuestIcon", text = "In your quest log", color = { 0.5, 0.75, 1 } },
	[Q.COMPLETE] = { icon = "Interface\\GossipFrame\\ActiveQuestIcon", text = "Ready to turn in", color = { 0.3, 1, 0.3 } },
	[Q.DONE] = { icon = "Interface\\RaidFrame\\ReadyCheck-Ready", text = "Done", color = { 0.55, 0.55, 0.55 } },
	[Q.LOW_LEVEL] = { icon = "Interface\\GossipFrame\\AvailableQuestIcon", text = "Level too low", color = { 1, 0.35, 0.35 }, grey = true },
	[Q.PREREQ] = { icon = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK", text = "Needs an earlier quest", color = { 0.8, 0.6, 0.4 } },
	[Q.LOCKED] = { icon = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK", text = "Not available to you now", color = { 0.6, 0.6, 0.6 } },
	[Q.ERA] = { icon = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK", text = "Later progression stage", color = { 1, 0.33, 0.33 } },
	-- Tofu: a breadcrumb gone past (the quest it leads to taken or turned in).
	[Q.MISSED] = { icon = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK", text = "Missed", color = { 1, 0.5, 0.25 } },
}

-- Tofu: a repeatable turned in before (flag 128 on its Q row).
local function doneBefore(q)
	return bit.band(q.flags or 0, 128) ~= 0
end

-- Tofu: up to two breadcrumb lines per quest row.
local MAX_CRUMBS = 2
J.QUEST_STATES = STATE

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
	-- Tofu: the breadcrumbs that lead into this quest's chain, one line each.
	r.crumbs = {}
	for i = 1, MAX_CRUMBS do
		local b = CreateFrame("Button", nil, r)
		b:SetHeight(14)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetAllPoints(b)
		b.text:SetJustifyH("LEFT")
		b:SetScript("OnClick", function (self)
			if self.crumb and self.pin then J.ShowOnMap("Q", self.crumb.id) end
		end)
		b:SetScript("OnEnter", function (self)
			local c = self.crumb
			if not c then return end
			local st = STATE[c.state] or STATE[Q.LOCKED]
			GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
			GameTooltip:SetText(c.name, 1, 0.82, 0)
			GameTooltip:AddLine("A breadcrumb: an optional quest that sends you to this chain.", 1, 1, 1, true)
			GameTooltip:AddLine(st.text, st.color[1], st.color[2], st.color[3])
			if c.state == Q.MISSED then
				GameTooltip:AddLine("You took the quest it leads to first, so it can't be taken any more.", 0.8, 0.8, 0.8, true)
			elseif c.state ~= Q.DONE then
				GameTooltip:AddLine("Take it before the quest it leads to, or it is missed.", 0.8, 0.8, 0.8, true)
			end
			if self.pin then GameTooltip:AddLine("Click to flag " .. c.giver .. " on your map.", 0.5, 0.85, 1, true) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		r.crumbs[i] = b
	end
	r.mapButton = J.CreateButton(r, "Show giver on map", 150, 20)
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
		list:Render(list.quests)
	end)
	return r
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
	elseif q.giver ~= "" then
		text = q.giver .. (q.where ~= "" and ("  -  " .. q.where) or "")
	end
	if q.note and q.note ~= "" then
		text = text ~= "" and (text .. "  |cff808080(" .. q.note .. ")|r") or ("|cff808080" .. q.note .. "|r")
	end
	return text
end

-- Tofu: one breadcrumb line: its name, who gives it and where, and its state when not open to take.
local function crumbText(c)
	local st = STATE[c.state] or STATE[Q.LOCKED]
	local text = "Breadcrumb |cffffd200" .. c.name .. "|r"
	if c.giverKind == "I" then
		text = text .. ", from " .. c.giver
	elseif c.giver ~= "" then
		text = text .. "  -  " .. c.giver .. (c.where ~= "" and (", " .. c.where) or "")
	end
	if c.state ~= Q.AVAILABLE then
		local hex = string.format("%02x%02x%02x", math.floor(st.color[1] * 255), math.floor(st.color[2] * 255), math.floor(st.color[3] * 255))
		text = text .. "  |cff" .. hex .. "(" .. st.text .. ")|r"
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
	local parts = {}
	if (q.steps or 0) > 1 then
		table.insert(parts, "Part " .. ((q.step or 0) + 1) .. " of " .. q.steps)
	elseif q.step and q.step > 0 then
		table.insert(parts, "Part " .. (q.step + 1))
	end
	if bit.band(q.flags, 1) ~= 0 then table.insert(parts, "Daily") end
	if bit.band(q.flags, 2) ~= 0 then table.insert(parts, "Weekly") end
	if bit.band(q.flags, 16) ~= 0 then table.insert(parts, "Heroic")
	elseif bit.band(q.flags, 32) ~= 0 then table.insert(parts, "Raid")
	elseif bit.band(q.flags, 8) ~= 0 then table.insert(parts, "Group") end
	if bit.band(q.flags, 64) ~= 0 then table.insert(parts, "Class quest") end
	if q.leadsTo then table.insert(parts, "Breadcrumb") end
	return #parts > 0 and (" |cff9d9d9d(" .. table.concat(parts, ", ") .. ")|r") or ""
end

local function placeRewards(r, q, width, y, lazy)
	for _, b in ipairs(r.rewards) do b:Hide() end
	local list = {}
	for _, it in ipairs(q.rewards) do table.insert(list, { id = it.id, n = it.n }) end
	for _, it in ipairs(q.choices) do table.insert(list, { id = it.id, n = it.n, choice = true }) end
	if #list == 0 then return y end
	local x = 28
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
			x = 28
			y = y + 28
		end
	end
	return y + 28
end

-----------------------------------------
-- the list

-- A scrolling list of quests on parent: list.scroll is the scroll frame to anchor,
-- list:Render(quests) shows them (in the order given), list:Reset() closes the open one and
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

	function list:Render(quests)
		self.quests = quests or {}
		serial = serial + 1
		local mine = serial
		rows:Reset()
		local width = math.max(200, scroll:GetWidth() - 8)
		local y = 0
		self.rowY = {}
		for _, q in ipairs(self.quests) do
			local st = STATE[q.state] or STATE[Q.LOCKED]
			local r = rows:Get()
			r.quest = q
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y)
			r:SetWidth(width)
			self.rowY[q.id] = y
			if q.id == list.highlight then r.band:SetTexture(1, 0.82, 0, 0.18) else r.band:SetTexture(1, 1, 1, 0.04) end
			r.icon:SetTexture(st.icon)
			r.icon:SetDesaturated(st.grey and true or false)

			local level = q.level and q.level > 0 and q.level or q.minLevel
			local color = GetQuestDifficultyColor and GetQuestDifficultyColor(level) or { r = 1, g = 0.82, b = 0 }
			r.name:SetText(string.format("[%d] %s", level or 0, q.name) .. flagText(q))
			r.name:SetTextColor(color.r, color.g, color.b)
			r.name:SetWidth(width - 160)
			r.pay:SetText(payText(q))
			r.giver:SetText(giverText(q))
			r.giver:SetWidth(width - 160)
			local status = st.text
			if q.state == Q.LOW_LEVEL then status = "Needs level " .. (q.minLevel or "?") end
			if q.state == Q.ERA and q.era and q.era > 0 then status = "Progression stage " .. q.era end
			if q.state == Q.AVAILABLE and doneBefore(q) then status = "Done before, can repeat" end
			r.status:SetText(status)
			r.status:SetTextColor(st.color[1], st.color[2], st.color[3])

			local top = 42
			if q.start and (q.step or 0) > 0 then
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
			-- Tofu: breadcrumb lines under the chain line.
			local crumbs = q.breadcrumbs or {}
			for i, b in ipairs(r.crumbs) do
				local crumb = crumbs[i]
				if crumb then
					b.crumb = crumb
					b.pin = crumb.giverKind ~= "I" and crumb.giver ~= "" and J.Has(J.HELLO_MAP_PINS)
					b.text:SetText(crumbText(crumb))
					b.text:SetTextColor(0.75, 0.75, 0.75)
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", r, "TOPLEFT", 28, -(top - 4))
					b:SetWidth(width - 40)
					b:Show()
					top = top + 12
				else
					b.crumb = nil
					b:Hide()
				end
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
					local lines = {}
					if detail.objectives ~= "" then table.insert(lines, detail.objectives) end
					for _, k in ipairs(detail.kills) do
						table.insert(lines, "|cffffd200-|r " .. (k.target < 0 and "Use " or "Slay ") .. k.name
							.. (k.count and k.count > 1 and (" x" .. k.count) or ""))
					end
					for _, it in ipairs(detail.items) do
						table.insert(lines, "|cffffd200-|r " .. (GetItemInfo(it.item) or it.name) .. (it.count > 1 and (" x" .. it.count) or ""))
					end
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
					if detail and not waiting then list:Render(list.quests) end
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
			y = y + h + 8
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
		list:Render(shown)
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
