-- The Quests tab: every quest of the realm under the quest log's headings (zones by continent,
-- dungeons, raids, battlegrounds, classes, professions, world events and the rest), with your
-- progress on each. Pick a heading on the left for its quests on the right, chains in the order
-- they're done; the search box finds quests by name. The list and the pane beside it are TofuQuestLog.lua's. Other addons open it
-- on a quest with Journal.OpenQuest (at the end).
-- Tofu: core's master view (the Viewing button) picks whose quests are listed and whose progress
-- counts: Character only what this character can do, a faction what it can do, Account everything.
-- The Organize button picks how the left side is sorted: by zone (continents and zones, then
-- Miscellaneous) or by source (the world, dungeons, raids, PvP, classes, ...). The left side is core's
-- sidebar, and the Filter button is the title bar's (J.RegisterFilter below).

local J = Journal
local setShown = J.SetShown
local Q = J.QUEST

local LIST_WIDTH = J.RAIL_WIDE
local BANNER = 62        -- Tofu: the band over the list and the pane
local QUESTS_WIDTH = 356 -- Tofu: the list; the pane has the rest
local UNOBTAINABLE = 400000 -- Tofu: the heading of what nobody can do (JournalQuests.cpp)

-- Tofu: the groups of the left side for each order the server sorts by (Z by zone, S by source), and
-- the groups inside a group. A group's icon is its name's (J.NameIcon) or its own.
local ICONS = "Interface\\Icons\\"
local CONTINENTS = {
	{ key = "E", name = "Eastern Kingdoms" },
	{ key = "K", name = "Kalimdor" },
	{ key = "O", name = "Outland" },
	{ key = "N", name = "Northrend" },
}
local ORDERS = {
	Z = { name = "By zone", tip = "Continents and their zones. A dungeon's or class's quest is in the zone of its entrance or its giver.",
		groups = { CONTINENTS[1], CONTINENTS[2], CONTINENTS[3], CONTINENTS[4], { key = "X", name = "Miscellaneous", icon = ICONS .. "INV_Misc_Bag_08" } } },
	S = { name = "By source", tip = "Where a quest comes from: the world, a dungeon, a raid, PvP, a class, a profession, or an event.",
		groups = {
			{ key = "World", name = "World", icon = ICONS .. "INV_Misc_Map02", groups = CONTINENTS },
			{ key = "D", name = "Dungeons", icon = ICONS .. "Achievement_Boss_EdwinVancleef" },
			{ key = "R", name = "Raids", icon = ICONS .. "Achievement_Boss_LichKing" },
			{ key = "B", name = "PvP", icon = ICONS .. "Achievement_BG_winWSG" },
			{ key = "C", name = "Classes", icon = ICONS .. "Ability_DualWield" },
			{ key = "P", name = "Professions", icon = ICONS .. "Trade_BlackSmithing" },
			{ key = "W", name = "World Events", icon = ICONS .. "INV_Holiday_Christmas_Present_01" },
			{ key = "X", name = "Miscellaneous", icon = ICONS .. "INV_Misc_Bag_08" },
		} },
}
local TERRITORY = { A = "Alliance", H = "Horde" }
local SANCTUARY = { [3703] = true, [4395] = true } -- Shattrath City, Dalaran
local function territoryOf(h) return TERRITORY[h.territory] or (SANCTUARY[h.id] and "Sanctuary") or "Contested" end

J.RegisterViews("quests", { E = true, A = true, H = true, C = true })
local function viewNow() return J.ViewFor("quests") end

-- Tofu: the sub-tab's label, every heading's count together.
local function countAll(headings)
	local done, countable = 0, 0
	for _, h in ipairs(headings.list) do
		done, countable = done + h.done, countable + h.countable
	end
	return done, countable
end
local function report(headings, order)
	local done, countable = countAll(headings)
	J.ReportProgress("quests", viewNow(), done, countable, "Quests done, in the view shown. On the Account view a quest both factions can do counts once for each. Repeatable quests count once they've been turned in.", function (faction, got)
		J.LoadQuestHeadings(function (out) if out then got(countAll(out)) else got(nil) end end, false, faction, order)
	end)
	return done, countable
end

J.ProvideProgress("quests", function ()
	local view, order = viewNow(), JournalCharDB.questTab and ORDERS[JournalCharDB.questTab.order] and JournalCharDB.questTab.order or "Z"
	J.LoadQuestHeadings(function (out) if out and view == viewNow() then report(out, order) end end, false, view, order)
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

-- The Filter button's categories (claude/cj/world.md, Decisions). A quest is in one of Progress, in at most one of Progression, and in Type once for how often it is done and once for how many players it takes; it hides when one it is in is unticked.
local band = bit.band
local function progressOf(q)
	if (q.unobtainable or 0) > 0 and q.state == Q.LOCKED then return "unobtainable" end
	if q.state == Q.ACTIVE or q.state == Q.COMPLETE then return "log" end
	if q.state == Q.MISSED or band(q.bits or 0, 2) ~= 0 then return "missed" end
	if band(q.flags or 0, 128) ~= 0 then return "again" end
	if q.state == Q.DONE then return q.half and "half" or "done" end
	if q.state == Q.AVAILABLE then return "now" end
	return "later"
end
local function stageOf(q)
	if q.state == Q.ERA then return "locked" end
	if (q.endStage or 0) == 0 or q.state == Q.DONE then return nil end
	return (J.state or 18) < q.endStage and "leaves" or "passed"
end
local function kindOf(q)
	local flags = q.flags or 0
	if band(flags, 3) ~= 0 then return "daily" end
	if band(flags, 4) ~= 0 then return "repeatable" end
	return "once"
end
local GROUP_TYPES = { [1] = true, [62] = true, [81] = true, [85] = true, [88] = true, [89] = true, [1001] = true, [1002] = true, [1003] = true }
local function byStage() return J.Has(J.HELLO_PROGRESSION) end
local function category(section, of, key, text, when, tip)
	return { key = key, section = section, text = text, when = when, tip = tip, test = function (q) return of(q) == key end }
end
J.RegisterFilter("quests", {
	category("Progress", progressOf, "now", "Can do now"),
	category("Progress", progressOf, "log", "In my quest log"),
	category("Progress", progressOf, "later", "Not ready yet"),
	category("Progress", progressOf, "done", "Done", nil, "Unticked, zones and other headings you've finished leave the sidebar too."),
	category("Progress", progressOf, "half", "Done on one faction only", function () return viewNow() == "E" end, "On the Account view a quest both factions can do counts once for each."),
	category("Progress", progressOf, "again", "Done before, repeatable"),
	category("Progress", progressOf, "missed", "Missed"),
	category("Progress", progressOf, "unobtainable", "Unobtainable", nil, "Quests nobody can do: turned off, broken, or never given out. They stand under Miscellaneous and count in no total."),
	category("Progression", stageOf, "locked", "Locked by a later stage", byStage),
	category("Progression", stageOf, "leaves", "Leaves at a later stage", byStage),
	category("Progression", stageOf, "passed", "Gone since an earlier stage", byStage),
	category("Type", kindOf, "once", "One-time"),
	category("Type", kindOf, "daily", "Daily and weekly"),
	category("Type", kindOf, "repeatable", "Other repeatable"),
	{ key = "group", section = "Type", text = "Group, dungeon, and raid", test = function (q) return GROUP_TYPES[q.type or 0] or band(q.flags or 0, 56) ~= 0 end },
})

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
local pendingBack -- Tofu: what the Back button reopens: { heading, clear = whether a search gives way }

local function build(panel)
	local db = JournalCharDB.questTab or {}
	JournalCharDB.questTab = db
	if not ORDERS[db.order] then db.order = "Z" end
	-- The choices of the page's old Filter button.
	if db.hideDone then J.SetFilterShown("quests", "done", false) end
	if db.hideMissed then J.SetFilterShown("quests", "missed", false) end
	db.hideDone, db.hideMissed, db.onlyAvailable, db.hideFinished, db.collapsed = nil, nil, nil, nil, nil

	-- keep: the quest Journal.OpenQuest opened, shown whatever the filters; focus: that quest, to
	-- scroll to once its heading's quests are in.
	local state = { headings = nil, selected = nil, keep = nil, focus = nil }
	local lastText = ""

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)
	local statusSub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	statusSub:SetPoint("TOP", status, "BOTTOM", 0, -10)
	statusSub:SetWidth(520)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	-- left: search, Organize, headings

	local left = CreateFrame("Frame", nil, body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(LIST_WIDTH)

	local search = J.CreateEditBox(left, LIST_WIDTH - 110)
	search:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -4)
	search.hint = search:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	search.hint:SetPoint("LEFT", search, "LEFT", 2, 0)
	search.hint:SetText("Search quests")
	search.hint:SetTextColor(0.6, 0.6, 0.6)

	local renderList, renderRight, load

	-- Tofu: how the left side is sorted.
	local organize = J.CreateDropdown(left, 96, function ()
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
	organize:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, -3)
	J.SetTooltip(organize, function (tip)
		tip:SetText("Organize: " .. ORDERS[db.order].name, 1, 0.82, 0)
		tip:AddLine(ORDERS[db.order].tip, 1, 1, 1, true)
	end)

	local selectHeading
	local rail = J.CreateRail(left, function (id)
		local h = state.headings and state.headings.byId[id]
		if h then selectHeading(h) end
	end, { top = 30, width = LIST_WIDTH, folders = true })

	-- right: the heading's quests

	-- Tofu: a band with the zone's painted map, its name, and how much of it is done; under it the list and the pane.
	local right = CreateFrame("Frame", nil, body)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	local band = J.CreateInset(right)
	band:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
	band:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, 0)
	band:SetHeight(BANNER)
	local listHost = J.CreateInset(right)
	listHost:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, -4)
	listHost:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 0, 0)
	listHost:SetWidth(QUESTS_WIDTH)
	local paneHost = J.CreateInset(right)
	paneHost:SetPoint("TOPLEFT", listHost, "TOPRIGHT", 4, 0)
	paneHost:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)

	local art -- the painted map behind the band, made at its first use
	local front = CreateFrame("Frame", nil, band)
	front:SetAllPoints(band)
	local shade = front:CreateTexture(nil, "BACKGROUND")
	shade:SetPoint("TOPLEFT", band, "TOPLEFT", 4, -4)
	shade:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT", -4, 4)
	shade:SetTexture(0, 0, 0, 0.55)
	local function showArt(zone)
		local look = zone and J.WORLD_ZONES and J.WORLD_ZONES[zone]
		if look and J.CreateMapCanvas then
			if not art then
				art = J.CreateMapCanvas(band)
				art:SetPoint("TOPLEFT", band, "TOPLEFT", 4, -4)
				art:EnableMouse(false)
			end
			local width = math.floor(right:GetWidth() or 0) - 8
			if width > 100 and (art.zone ~= zone or art.width ~= width) then
				art.zone, art.width, art.height = zone, width, BANNER - 8
				art:Begin({ folder = look.map, tile = look.tile, x = 0, y = 290, w = 1002, overlays = look.overlays, muted = true })
			end
			art:Show()
			front:SetFrameLevel(art.top:GetFrameLevel() + 3)
		elseif art then
			art:Hide()
		end
	end

	local bar = CreateFrame("StatusBar", nil, front)
	bar:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT", 12, 9)
	bar:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT", -12, 9)
	bar:SetHeight(6)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	local track = bar:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints(bar)
	track:SetTexture(0, 0, 0, 0.7)
	local function showBar(done, total)
		setShown(bar, total > 0)
		if total == 0 then return end
		bar:SetMinMaxValues(0, total)
		bar:SetValue(done)
		if done >= total then bar:SetStatusBarColor(0.25, 0.85, 0.25) else bar:SetStatusBarColor(0.44, 0.78, 0.32) end
	end

	local title = front:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", right, "TOPLEFT", 12, -9)
	title:SetPoint("RIGHT", right, "RIGHT", -124, 0)
	title:SetJustifyH("LEFT")
	local subtitle = front:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	subtitle:SetPoint("RIGHT", right, "RIGHT", -12, 0)
	subtitle:SetJustifyH("LEFT")

	local fold = J.CreateFoldButton(front, function () return JournalCharDB.questGroupsOpen end, function (open)
		J.SetAllQuestGroups(open)
		renderRight()
	end)
	fold:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -9)
	J.SetTooltip(fold, "Opens or closes every quest chain on this page.")

	local list = J.CreateQuestLog(listHost, paneHost) -- Tofu

	local empty = listHost:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("TOP", listHost, "TOP", 0, -80)
	empty:SetWidth(300)

	-----------------------------------------
	-- the headings

	selectHeading = function (h)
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

	local function finished(h)
		return h.countable > 0 and h.done >= h.countable
	end

	local function headingRow(h)
		local r, g, b = headingColor(h)
		local icon, coords = J.NameIcon(h.name)
		if h.id == UNOBTAINABLE then
			return { id = h.id, name = h.name, icon = ICONS .. "INV_Misc_QuestionMark", tip = function (tip)
				tip:AddLine(h.total .. " quests nobody can do: turned off in this version, broken, or never given out.", 1, 1, 1, true)
				tip:AddLine("They count in no total. One that gets fixed goes back to its zone.", 0.6, 0.6, 0.6, true)
			end }
		end
		return { id = h.id, name = h.name, icon = icon, coords = coords, done = h.done, total = h.countable, note = levelText(h), locked = locked(h),
			color = r and { r = r, g = g, b = b } or nil, tip = function (tip)
				if isZone(h) then
					local c = h.territory and J.QUEST_TEAM_COLOR[h.territory] or { 1, 1, 1 }
					tip:AddLine(territoryOf(h) .. (SANCTUARY[h.id] and "" or " territory"), c[1], c[2], c[3])
				end
				if levelText(h) ~= "" then tip:AddLine("Level " .. levelText(h), 1, 1, 1) end
				-- Tofu: repeatables count once turned in, and missed quests count as not done.
				tip:AddLine("Repeatable quests count once they've been turned in. A quest missed for good still counts as not done.", 0.6, 0.6, 0.6, true)
				if locked(h) then tip:AddLine("Opens at progression stage " .. h.era, 1, 0.33, 0.33) end
			end }
	end

	-- Tofu: a tree of any depth: groups hold headings, or groups (By source: World holds the continents). A group with nothing in it is left out.
	local function buildTree()
		local byGroup, hideFinished = {}, not J.FilterShown("quests", "done")
		for _, h in ipairs(state.headings.list) do
			if h.id ~= UNOBTAINABLE or J.FilterShown("quests", "unobtainable") then
				byGroup[h.group] = byGroup[h.group] or {}
				table.insert(byGroup[h.group], h)
			end
		end
		local function add(g)
			local icon, coords = g.icon, nil
			if not icon then icon, coords = J.NameIcon(g.name) end
			local row = { id = state.order .. g.key, name = g.name, icon = icon, coords = coords, done = 0, total = 0, children = {} }
			local any = false
			for _, sub in ipairs(g.groups or {}) do
				local child = add(sub)
				if child then
					any = true
					row.done, row.total = row.done + child.done, row.total + child.total
					table.insert(row.children, child)
				end
			end
			for _, h in ipairs(not g.groups and byGroup[g.key] or {}) do
				any = true
				row.done, row.total = row.done + h.done, row.total + h.countable
				if not (hideFinished and finished(h)) or h == state.selected then table.insert(row.children, headingRow(h)) end
			end
			return any and row or nil
		end
		local tree = {}
		for _, g in ipairs(ORDERS[state.order].groups) do
			local row = add(g)
			if row then table.insert(tree, row) end
		end
		return tree
	end

	renderList = function (reveal)
		if not state.headings then return end
		report(state.headings, state.order)
		local searching = #(search:GetText() or "") >= 3
		rail:Set(buildTree(), not searching and state.selected and state.selected.id or nil, reveal)
	end

	-----------------------------------------
	-- the quests

	local function filtered(quests)
		local passes, out = J.FilterTest("quests"), {}
		for _, q in ipairs(quests) do
			if q.id == state.keep or passes(q, state.view) then table.insert(out, q) end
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
			empty:SetText(#quests == 0 and none or "No quests here match the filter.")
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
				renderList()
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
			showArt(nil)
			showBar(0, 0)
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
			showArt(nil)
			showBar(0, 0)
			title:SetText("")
			subtitle:SetText("")
			list:Render({})
			empty:SetText("Pick a zone or a heading on the left.")
			empty:Show()
			return
		end
		showArt(isZone(h) and h.id or nil)
		showBar(h.done, h.countable)
		title:SetText(headingTitle(h))
		local cr, cg, cb = headingColor(h)
		title:SetTextColor(cr or 1, cg or 0.82, cb or 0)
		local bits = {}
		table.insert(bits, h.total .. " quests")
		if h.countable > 0 then table.insert(bits, h.done .. " of " .. h.countable .. " done") end
		if h.id == UNOBTAINABLE then table.insert(bits, "nobody can do these, and they count in no total") end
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
		organize:SetText(ORDERS[db.order].name)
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
			local first, reordered = not state.headings, state.order ~= order
			state.headings, state.view, state.order = out, view, order
			-- Where you are, when that changed since you last looked; else what you had open.
			local pick
			if out.here ~= 0 and out.here ~= db.lastHere and out.byId[out.here] then
				pick = out.byId[out.here]
				db.lastHere = out.here
			end
			-- Tofu: a zone asked for (Exploration's Quests row).
			if J.questHeading then
				pick = out.byId[J.questHeading] or pick
				lastText = ""
				search:SetText("")
				search:ClearFocus()
			end
			J.questHeading = nil
			pick = pick or (state.selected and out.byId[state.selected.id]) or (db.heading and out.byId[db.heading])
				or out.byId[out.here] or out.list[1]
			-- Tofu: the Back button's heading, and the quest that was open there.
			local back = pendingBack
			pendingBack = nil
			if back and out.byId[back.heading or 0] then
				pick = out.byId[back.heading]
				if back.clear and lastText ~= "" then
					lastText = ""
					search:SetText("")
					search:ClearFocus()
				end
			end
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
			if open then
				list:Reset()
				list.open, list.highlight = open.id, open.id
				state.keep, state.focus = open.id, open
				lastText = ""
				search:SetText("")
				search:ClearFocus()
			end
			renderList(first or reordered or open ~= nil)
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
			renderList()
			renderRight()
		end)
	end)
	search:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	search:SetScript("OnEditFocusLost", function (self) setShown(self.hint, (self:GetText() or "") == "") end)
	search:SetScript("OnEscapePressed", function (self)
		self:SetText("")
		self:ClearFocus()
	end)

	-- Tofu: the Back button. A quest is opened again as Journal.OpenQuest does, without its search by name when the filter hides it now.
	J.RegisterPlace("quests", {
		get = function ()
			local h = state.selected
			return h and { heading = h.id, quest = list.open or nil, name = h.name } or nil
		end,
		set = function (p)
			-- Asked for even when it still stands: a list on its way may pick the zone the character is in now.
			local stands = state.selected and state.selected.id == p.heading and (list.open or nil) == p.quest
			pendingBack = { heading = p.heading, clear = not stands }
			if p.quest and not stands then pendingOpen = { id = p.quest, heading = p.heading, name = "", done = function () end } end
			load()
		end,
	})

	local function shown() return panel:IsVisible() end
	-- Quest log changes come often (every kill of a quest's creature): asked again a little later.
	J.On("QUESTS_STALE", function () if shown() then J.Debounce("quest-tab", 5.0, function () if shown() then load() end end) end end)
	J.On("SECTION_SERVER", function () if shown() then load() end end)
	J.On("FILTER_CHANGED", function (scope)
		if scope ~= "quests" or not shown() or not state.headings then return end
		renderList()
		renderRight()
	end)
	J.On("MASTER_VIEW", function () if shown() then list:Reset() load() end end) -- Tofu

	return load
end

local load
J.AddSection({
	key = "quests", name = "Quests", order = 25, icon = "Interface\\Icons\\INV_Misc_Book_08",
	build = function (panel) load = build(panel) end,
	onShow = function () if load then load() end end,
})

-- Tofu: opens the tab on a zone, sorted by zone.
function J.OpenQuestHeading(zone)
	J.RememberPlace("quests")
	J.questHeading = zone
	JournalCharDB.questTab = JournalCharDB.questTab or {}
	JournalCharDB.questTab.order = "Z"
	J.OpenSection("quests")
end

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
		J.RememberPlace("quests")
		local wasShown = Journal.IsTabShown("quests")
		J.OpenSection("quests")
		-- Already on the tab, its onShow doesn't run again.
		if wasShown and load then load() end
	end, viewNow(), (JournalCharDB.questTab and ORDERS[JournalCharDB.questTab.order] and JournalCharDB.questTab.order) or "Z")
	return true
end
