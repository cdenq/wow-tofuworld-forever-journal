-- The Quests tab: every quest of the realm under the quest log's headings (zones by continent,
-- dungeons, raids, battlegrounds, classes, professions, world events and the rest), with your
-- progress on each. Pick a heading on the left for its quests on the right, chains in the order
-- they're done; the search box finds quests by name. Rows are Quests.lua's. Other addons open it
-- on a quest with Journal.OpenQuest (at the end).
-- Tofu: core's master view (the Viewing button) picks whose quests are listed and whose progress
-- counts: Character only what this character can do, a faction what it can do, Account everything.
-- The Organize button picks how the left side is sorted: by zone (continents and zones, then
-- Miscellaneous) or by source (the world, dungeons, raids, PvP, classes, ...).

local J = Journal
local setShown = J.SetShown
local Q = J.QUEST

local LIST_WIDTH = 270
local ROW_HEIGHT = 20
local ROWS = 19

-- Tofu: the groups of the left side for each order the server sorts by (Z by zone, S by source), and
-- the groups inside a group.
local CONTINENTS = {
	{ key = "E", name = "Eastern Kingdoms" },
	{ key = "K", name = "Kalimdor" },
	{ key = "O", name = "Outland" },
	{ key = "N", name = "Northrend" },
}
local ORDERS = {
	Z = { name = "By zone", tip = "Continents and their zones. A dungeon's or class's quest is in the zone of its entrance or its giver.",
		groups = { CONTINENTS[1], CONTINENTS[2], CONTINENTS[3], CONTINENTS[4], { key = "X", name = "Miscellaneous" } } },
	S = { name = "By source", tip = "Where a quest comes from: the world, a dungeon, a raid, PvP, a class, a profession, or an event.",
		groups = {
			{ key = "World", name = "World", groups = CONTINENTS },
			{ key = "D", name = "Dungeons" },
			{ key = "R", name = "Raids" },
			{ key = "B", name = "PvP" },
			{ key = "C", name = "Classes" },
			{ key = "P", name = "Professions" },
			{ key = "W", name = "World Events" },
			{ key = "X", name = "Miscellaneous" },
		} },
}
local TERRITORY = { A = "Alliance", H = "Horde" }
local SANCTUARY = { [3703] = true, [4395] = true } -- Shattrath City, Dalaran
local function territoryOf(h) return TERRITORY[h.territory] or (SANCTUARY[h.id] and "Sanctuary") or "Contested" end

J.RegisterViews("quests", { E = true, A = true, H = true, C = true })
local function viewNow() return J.ViewFor("quests") end

-- Tofu: the sub-tab's label, every heading's count together.
local function report(headings)
	local done, countable = 0, 0
	for _, h in ipairs(headings.list) do
		done, countable = done + h.done, countable + h.countable
	end
	Journal.SetTabProgress("quests", done, countable, "Quests done, in the view shown. Repeatable quests count once they've been turned in.")
	return done, countable
end

J.ProvideProgress("quests", function ()
	local view, order = viewNow(), JournalCharDB.questTab and ORDERS[JournalCharDB.questTab.order] and JournalCharDB.questTab.order or "Z"
	J.LoadQuestHeadings(function (out) if out and view == viewNow() then report(out) end end, false, view, order)
end)

local function levelText(h)
	if not h.low or h.low == 0 then return "" end
	if h.low == h.high then return tostring(h.low) end
	return h.low .. "-" .. h.high
end

local function locked(h)
	return J.Has(J.HELLO_PROGRESSION) and (h.era or 0) > (J.state or 18)
end

-- Tofu: whether a heading is a zone of the open world, which has a territory.
local function isZone(h)
	return h.group == "E" or h.group == "K" or h.group == "O" or h.group == "N"
end

local function headingColor(h)
	if locked(h) then return 0.6, 0.6, 0.6 end
	local c = h.territory and J.QUEST_TEAM_COLOR[h.territory]
	if c then return c[1], c[2], c[3] end
	return nil
end

-- "The Barrens (10-25, Horde)"
local function headingTitle(h)
	local bits = {}
	if levelText(h) ~= "" then table.insert(bits, levelText(h)) end
	if isZone(h) then table.insert(bits, territoryOf(h)) end
	return h.name .. (#bits > 0 and (" (" .. table.concat(bits, ", ") .. ")") or "")
end

-- Journal.OpenQuest's quest, until the tab has picked its heading: { id, heading, name, done }.
local pendingOpen

local function progressText(done, countable)
	if not countable or countable == 0 then return "" end
	if done >= countable then return "|cff40ff40" .. done .. "/" .. countable .. "|r" end
	return done .. "/" .. countable
end

local function build(panel)
	local db = JournalCharDB.questTab or {}
	JournalCharDB.questTab = db
	db.collapsed = db.collapsed or {}
	if not ORDERS[db.order] then db.order = "Z" end
	-- Tofu: a group open or closed is kept per order.
	local function collapseKey(g) return db.order == "Z" and g.key or (db.order .. g.key) end

	-- keep: the quest Journal.OpenQuest opened, shown whatever the filters; focus: that quest, to
	-- scroll to once its heading's quests are in.
	local state = { headings = nil, selected = nil, entries = {}, keep = nil, focus = nil }
	local lastText = ""

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)
	local statusSub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	statusSub:SetPoint("TOP", status, "BOTTOM", 0, -10)
	statusSub:SetWidth(520)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	-- left: search, filters, count, headings

	local left = CreateFrame("Frame", nil, body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(LIST_WIDTH)

	local search = J.CreateEditBox(left, LIST_WIDTH - 104)
	search:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -4)
	search.hint = search:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	search.hint:SetPoint("LEFT", search, "LEFT", 2, 0)
	search.hint:SetText("Search quests")
	search.hint:SetTextColor(0.6, 0.6, 0.6)

	local renderList, renderRight, load

	local filter = J.CreateDropdown(left, 90, function ()
		local function toggle(key)
			return function ()
				db[key] = not db[key] or nil
				renderList()
				renderRight()
			end
		end
		return {
			{ text = "Hide quests I've done", checked = db.hideDone and true or false, keepShownOnClick = true, func = toggle("hideDone") },
			{ text = "Hide quests I've missed", checked = db.hideMissed and true or false, keepShownOnClick = true, func = toggle("hideMissed") },
			{ text = "Only quests I can do now", checked = db.onlyAvailable and true or false, keepShownOnClick = true,
				func = toggle("onlyAvailable") },
			{ text = "Hide headings I've finished", checked = db.hideFinished and true or false, keepShownOnClick = true,
				func = toggle("hideFinished") },
			-- Tofu: open or close every quest chain group.
			{ text = "Expand all chains", notCheckable = true, func = function () J.SetAllQuestGroups(true) renderRight() end },
			{ text = "Collapse all chains", notCheckable = true, func = function () J.SetAllQuestGroups(false) renderRight() end },
		}
	end)
	filter:SetPoint("LEFT", search, "RIGHT", 6, 0)
	filter:SetText("Filter")

	-- Tofu: how the left side is sorted.
	local organize = J.CreateDropdown(left, LIST_WIDTH - 8, function ()
		local items = {}
		for _, key in ipairs({ "Z", "S" }) do
			table.insert(items, { text = ORDERS[key].name, checked = db.order == key, tooltipTitle = ORDERS[key].name, tooltipText = ORDERS[key].tip,
				func = function ()
					CloseDropDownMenus()
					if db.order == key then return end
					db.order = key
					load()
				end })
		end
		return items
	end)
	organize:SetPoint("TOPLEFT", left, "TOPLEFT", 2, -28)
	J.SetTooltip(organize, function (tip)
		tip:SetText("Organize: " .. ORDERS[db.order].name, 1, 0.82, 0)
		tip:AddLine(ORDERS[db.order].tip, 1, 1, 1, true)
	end)

	local count = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	count:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -54)
	count:SetPoint("RIGHT", left, "RIGHT", -8, 0)
	count:SetJustifyH("LEFT")

	local listInset = J.CreateInset(left)
	listInset:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -70)
	listInset:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)

	local scrollName = J.UniqueName("QuestHeadingScroll")
	local scroll = CreateFrame("ScrollFrame", scrollName, listInset, "FauxScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", listInset, "TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", listInset, "BOTTOMRIGHT", -26, 4)
	J.SkinScrollBar(scroll, scrollName)

	-- right: the heading's quests

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	local title = right:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", right, "TOPLEFT", 12, -10)
	title:SetPoint("RIGHT", right, "RIGHT", -12, 0)
	title:SetJustifyH("LEFT")
	local subtitle = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	subtitle:SetPoint("RIGHT", right, "RIGHT", -12, 0)
	subtitle:SetJustifyH("LEFT")

	local list = J.CreateQuestList(right, true)
	list.scroll:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -44)
	list.scroll:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -30, 8)

	local empty = right:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("TOP", right, "TOP", 0, -90)
	empty:SetWidth(380)

	-----------------------------------------
	-- the headings list

	local function selectHeading(h)
		if state.selected ~= h then list:Reset() end
		state.keep, state.focus = nil, nil
		state.selected = h
		db.heading = h and h.id or nil
		if search:GetText() ~= "" then
			search:SetText("")
			search:ClearFocus()
		end
		renderList()
		renderRight()
	end

	local rows = {}
	for i = 1, ROWS do
		local b = CreateFrame("Button", nil, listInset)
		b:SetHeight(ROW_HEIGHT)
		b:SetPoint("TOPLEFT", listInset, "TOPLEFT", 6, -6 - (i - 1) * ROW_HEIGHT)
		b:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
		b.expand = b:CreateTexture(nil, "ARTWORK")
		b.expand:SetSize(14, 14)
		b.expand:SetPoint("LEFT", b, "LEFT", 2, 0)
		b.lock = b:CreateTexture(nil, "ARTWORK")
		b.lock:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
		b.lock:SetSize(14, 14)
		b.right = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.right:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.right:SetJustifyH("RIGHT")
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.name:SetPoint("RIGHT", b.right, "LEFT", -6, 0)
		b.name:SetJustifyH("LEFT")
		b.selectedBg = b:CreateTexture(nil, "BACKGROUND")
		b.selectedBg:SetAllPoints(b)
		b.selectedBg:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
		b.selectedBg:SetBlendMode("ADD")
		b.selectedBg:SetVertexColor(1, 0.82, 0, 0.5)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b:SetScript("OnClick", function (self)
			local e = self.entry
			if not e then return end
			if e.group then
				db.collapsed[collapseKey(e.group)] = not db.collapsed[collapseKey(e.group)] or nil
				renderList()
			else
				selectHeading(e.heading)
			end
		end)
		b:SetScript("OnEnter", function (self)
			local e = self.entry
			if not e or not e.heading then return end
			local h = e.heading
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(h.name, 1, 0.82, 0)
			if isZone(h) then
				local c = h.territory and J.QUEST_TEAM_COLOR[h.territory] or { 1, 1, 1 }
				GameTooltip:AddLine(territoryOf(h) .. (SANCTUARY[h.id] and "" or " territory"), c[1], c[2], c[3])
			end
			if levelText(h) ~= "" then GameTooltip:AddLine("Level " .. levelText(h), 1, 1, 1) end
			GameTooltip:AddLine(h.total .. " quests" .. (h.countable > 0 and (", " .. h.done .. " of " .. h.countable .. " done") or ""),
				0.8, 0.8, 0.8)
			-- Tofu: repeatables count once turned in, and missed quests count as not done.
			GameTooltip:AddLine("Repeatable quests count once they've been turned in. A quest missed for good still counts as not done.", 0.6, 0.6, 0.6, true)
			if locked(h) then GameTooltip:AddLine("Opens at progression stage " .. h.era, 1, 0.33, 0.33) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		rows[i] = b
	end

	local function finished(h)
		return h.countable > 0 and h.done >= h.countable
	end

	-- Tofu: a tree of any depth: groups hold headings, or groups (By source: World holds the continents).
	local function buildEntries()
		local out, byGroup = {}, {}
		for _, h in ipairs(state.headings.list) do
			byGroup[h.group] = byGroup[h.group] or {}
			table.insert(byGroup[h.group], h)
		end
		local function add(g, depth, open)
			local entry = { group = g, depth = depth, done = 0, countable = 0, any = false }
			local at = #out + 1
			if open then table.insert(out, entry) end
			local inside = open and not db.collapsed[collapseKey(g)]
			for _, sub in ipairs(g.groups or {}) do
				local e = add(sub, depth + 1, inside)
				entry.done, entry.countable, entry.any = entry.done + e.done, entry.countable + e.countable, entry.any or e.any
			end
			for _, h in ipairs(not g.groups and byGroup[g.key] or {}) do
				entry.done, entry.countable, entry.any = entry.done + h.done, entry.countable + h.countable, true
				if inside and (not (db.hideFinished and finished(h)) or h == state.selected) then
					table.insert(out, { heading = h, depth = depth + 1 })
				end
			end
			if open and not entry.any then table.remove(out, at) end
			return entry
		end
		for _, g in ipairs(ORDERS[state.order].groups) do add(g, 0, true) end
		return out
	end

	local function renderRows()
		local offset = FauxScrollFrame_GetOffset(scroll)
		for i = 1, ROWS do
			local b = rows[i]
			local e = state.entries[offset + i]
			b.entry = e
			if not e then
				b:Hide()
			else
				b:Show()
				b.name:ClearAllPoints()
				b.lock:ClearAllPoints()
				if e.group then
					b.expand:ClearAllPoints()
					b.expand:SetPoint("LEFT", b, "LEFT", 2 + e.depth * 14, 0)
					b.expand:SetTexture(db.collapsed[collapseKey(e.group)] and "Interface\\Buttons\\UI-PlusButton-Up"
						or "Interface\\Buttons\\UI-MinusButton-Up")
					b.expand:Show()
					b.lock:Hide()
					b.name:SetPoint("LEFT", b, "LEFT", 20 + e.depth * 14, 0)
					b.name:SetPoint("RIGHT", b.right, "LEFT", -6, 0)
					b.name:SetFontObject(GameFontNormal)
					b.name:SetText(e.group.name)
					b.name:SetTextColor(1, 0.82, 0)
					b.right:SetText(progressText(e.done, e.countable))
					b.selectedBg:Hide()
				else
					local h = e.heading
					b.expand:Hide()
					local isLocked = locked(h)
					setShown(b.lock, isLocked)
					if isLocked then
						b.lock:SetPoint("LEFT", b, "LEFT", 4 + e.depth * 14, 0)
						b.name:SetPoint("LEFT", b.lock, "RIGHT", 2, 0)
					else
						b.name:SetPoint("LEFT", b, "LEFT", 6 + e.depth * 14, 0)
					end
					b.name:SetPoint("RIGHT", b.right, "LEFT", -6, 0)
					b.name:SetFontObject(GameFontHighlightSmall)
					local lv = levelText(h)
					b.name:SetText(h.name .. (lv ~= "" and ("  |cff808080" .. lv .. "|r") or ""))
					local cr, cg, cb = headingColor(h)
					b.name:SetTextColor(cr or 1, cg or 1, cb or 1)
					b.right:SetText(progressText(h.done, h.countable))
					setShown(b.selectedBg, h == state.selected and search:GetText() == "")
				end
			end
		end
		FauxScrollFrame_Update(scroll, #state.entries, ROWS, ROW_HEIGHT)
	end

	scroll:SetScript("OnVerticalScroll", function (self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, renderRows)
	end)

	renderList = function ()
		if not state.headings then return end
		state.entries = buildEntries()
		local done, countable = report(state.headings)
		count:SetText(string.format("Quests done: |cffffffff%s|r / %s", J.Number(done), J.Number(countable)))
		renderRows()
	end

	-- Scrolls the headings list so the selected one shows.
	local function scrollToSelected()
		for i, e in ipairs(state.entries) do
			if e.heading and e.heading == state.selected then
				local offset = FauxScrollFrame_GetOffset(scroll)
				if i <= offset or i > offset + ROWS then
					local target = math.max(0, math.min(i - 3, #state.entries - ROWS))
					local bar = _G[scrollName .. "ScrollBar"]
					if bar then bar:SetValue(target * ROW_HEIGHT) end
					FauxScrollFrame_SetOffset(scroll, target)
					renderRows()
				end
				return
			end
		end
	end

	-----------------------------------------
	-- the quests

	local function filtered(quests)
		local out = {}
		for _, q in ipairs(quests) do
			local keep = true
			if db.hideDone and q.state == Q.DONE then keep = false end
			if db.hideMissed and q.state == Q.MISSED then keep = false end
			if db.onlyAvailable and q.state ~= Q.AVAILABLE and q.state ~= Q.ACTIVE and q.state ~= Q.COMPLETE then keep = false end
			if q.id == state.keep then keep = true end
			if keep then table.insert(out, q) end
		end
		return out
	end

	local serial = 0
	local function show(quests, none)
		if not quests then
			list:Render({})
			empty:SetText("The quests couldn't be loaded. Try again in a moment.")
			empty:Show()
			return
		end
		local shown = filtered(quests)
		list.focus = state.focus and state.focus.id or nil -- Tofu: opens the focused quest's chain group
		list.view = state.view -- Tofu
		list:Render(shown, quests)
		if #shown == 0 then
			empty:SetText(#quests == 0 and none or "No quests here match the filters.")
			empty:Show()
		else
			empty:Hide()
		end
		local f = state.focus
		if f then
			state.focus = nil
			if list:ScrollTo(f.id) then
				f.done(true)
			elseif not f.searched and #f.name >= 3 then
				-- Past the most a heading sends: find it by name instead.
				f.searched = true
				state.focus = f
				lastText = f.name
				search:SetText(f.name)
				search.hint:Hide()
				renderRows()
				renderRight()
			else
				f.done(false)
			end
		end
	end

	renderRight = function ()
		serial = serial + 1
		local mine = serial
		local text = (search:GetText() or ""):match("^%s*(.-)%s*$")
		if #text >= 3 then
			title:SetText("Search: " .. text)
			title:SetTextColor(1, 0.82, 0)
			subtitle:SetText("Quests whose name has \"" .. text .. "\" in it (at most 50)")
			J.SearchQuests(text, function (quests)
				if mine ~= serial then return end
				for _, q in ipairs(quests or {}) do
					local h = state.headings and state.headings.byId[q.heading]
					q.note = h and h.name or nil
				end
				show(quests, "No quest has that in its name.")
			end, state.view, state.order)
			return
		end
		local h = state.selected
		if not h then
			title:SetText("")
			subtitle:SetText("")
			list:Render({})
			empty:SetText("Pick a zone or a heading on the left.")
			empty:Show()
			return
		end
		title:SetText(headingTitle(h))
		local cr, cg, cb = headingColor(h)
		title:SetTextColor(cr or 1, cg or 0.82, cb or 0)
		local bits = {}
		table.insert(bits, h.total .. " quests")
		if h.countable > 0 then table.insert(bits, h.done .. " of " .. h.countable .. " done") end
		if locked(h) then table.insert(bits, "|cffff5555Opens at progression stage " .. h.era .. "|r") end
		subtitle:SetText(table.concat(bits, " - "))
		empty:SetText("Loading...")
		empty:Show()
		J.LoadHeadingQuests(h.id, function (quests)
			if mine ~= serial or state.selected ~= h then return end
			if quests and quests.total and quests.total > #quests then
				subtitle:SetText(subtitle:GetText() .. " - |cffff8020showing the first " .. #quests .. "; search for the rest|r")
			end
			show(quests, "No quests here for you.")
		end, nil, state.view, state.order)
	end

	-----------------------------------------
	-- loading

	local function showProblem(problem, sub)
		body:Hide()
		status:SetText(problem)
		statusSub:SetText(sub or "")
		status:Show()
		statusSub:Show()
	end

	load = function (force)
		organize:SetText("Organize: |cffffd200" .. ORDERS[db.order].name .. "|r")
		local view, order = viewNow(), db.order
		local problem, sub = J.ServerStatus()
		if not problem and not J.Has(J.HELLO_QUESTS) then
			problem, sub = "This realm doesn't list its quests yet",
				"The realm's journal module has its Quests tab turned off (Journal.Quests.Enable), or is older than this addon."
		end
		if problem then showProblem(problem, sub) return end
		if not state.headings then showProblem("Loading quests...") end
		J.LoadQuestHeadings(function (out)
			-- Tofu: another view or order was picked meanwhile; its own answer is on the way.
			if view ~= viewNow() or order ~= db.order then return end
			if not out then
				if not state.headings then showProblem("The quests couldn't be loaded", "Try again in a moment with /journal refresh.") end
				return
			end
			status:Hide()
			statusSub:Hide()
			body:Show()
			local first = not state.headings
			state.headings, state.view, state.order = out, view, order
			-- Where you are, when that changed since you last looked; else what you had open.
			local pick
			if out.here ~= 0 and out.here ~= db.lastHere and out.byId[out.here] then
				pick = out.byId[out.here]
				db.lastHere = out.here
			end
			pick = pick or (state.selected and out.byId[state.selected.id]) or (db.heading and out.byId[db.heading])
				or out.byId[out.here] or out.list[1]
			-- Journal.OpenQuest: the quest's heading, the quest opened and marked.
			local open = pendingOpen
			pendingOpen = nil
			if open and not out.byId[open.heading] then
				open.done(false)
				open = nil
			end
			if open then pick = out.byId[open.heading] end
			if pick and state.selected and pick.id ~= state.selected.id then list:Reset() end
			state.selected = pick
			db.heading = pick and pick.id or nil
			if pick and (first or open or pick.id == out.here) then
				db.collapsed[collapseKey({ key = pick.group })] = nil
				if order == "S" and isZone(pick) then db.collapsed[collapseKey({ key = "World" })] = nil end
			end
			if open then
				list:Reset()
				list.open, list.highlight = open.id, open.id
				state.keep, state.focus = open.id, open
				lastText = ""
				search:SetText("")
				search:ClearFocus()
			end
			renderList()
			if first or open then scrollToSelected() end
			renderRight()
		end, force, view, order)
	end

	search:SetScript("OnTextChanged", function (self)
		local text = self:GetText() or ""
		setShown(self.hint, text == "" and not self:HasFocus())
		if text == lastText then return end
		lastText = text
		J.Debounce("quest-search", 0.4, function ()
			if search:GetText() ~= text then return end
			list:Reset()
			renderRows()
			renderRight()
		end)
	end)
	search:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	search:SetScript("OnEditFocusLost", function (self) setShown(self.hint, (self:GetText() or "") == "") end)
	search:SetScript("OnEscapePressed", function (self)
		self:SetText("")
		self:ClearFocus()
	end)

	local function shown() return panel:IsVisible() end
	-- Quest log changes come often (every kill of a quest's creature): asked again a little later.
	J.On("QUESTS_STALE", function () if shown() then J.Debounce("quest-tab", 5.0, function () if shown() then load() end end) end end)
	J.On("SECTION_SERVER", function () if shown() then load() end end)
	J.On("MASTER_VIEW", function () if shown() then list:Reset() load() end end) -- Tofu

	return load
end

local load
J.AddSection({
	key = "quests", name = "Quests", order = 25, icon = "Interface\\Icons\\INV_Misc_Book_08",
	build = function (panel) load = build(panel) end,
	onShow = function () if load then load() end end,
})

-- Opens the journal's Quests tab on a quest: its heading picked, the quest scrolled to, opened
-- and marked, whatever the filters. Works for any quest the tab lists, one the character can't take
-- yet included. The realm is asked where the quest is first, so the answer comes later:
-- done(true) once it shows, or done(false) when the tab doesn't list it (disabled, unknown, or, in the
-- Viewing choice of the moment, not one it lists), and then nothing is shown. Returns false at once, without calling done,
-- when the realm can't (no Quests tab, or a module older than this), true when it asked.
function Journal.OpenQuest(questId, done)
	local id = tonumber(questId)
	done = done or function () end
	if not id or not J.Has(J.HELLO_QUESTS) or not J.Has(J.HELLO_QUEST_LINKS) then return false end
	J.FindQuest(id, function (q)
		if not q then done(false) return end
		-- q.id: the version of the quest the tab lists (one per faction, say).
		pendingOpen = { id = q.id, heading = q.heading, name = q.name, done = done }
		local wasShown = Journal.IsTabShown("quests")
		J.OpenSection("quests")
		-- Already on the tab, its onShow doesn't run again.
		if wasShown and load then load() end
	end, viewNow(), (JournalCharDB.questTab and ORDERS[JournalCharDB.questTab.order] and JournalCharDB.questTab.order) or "Z")
	return true
end
