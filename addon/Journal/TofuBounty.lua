-- Tofu Worldview fork: World's Rares and Critters tab (key bounty, once named Bounty; batch dec18-journal, T6). Server prefix BTY (src/JournalTofuBounty.cpp).
--
-- Three checklists: every rare players can reach, every world boss, and every critter, each creature entry its own row. The faction leaders are on PvP's Cities (TofuPvpBosses.lua), which flags them on the map through J.FlagSpot below. Rares and critters are grouped by where they live: open world by continent and zone, dungeons and raids by instance. Each shows whether this character killed it (and, for critters, gave it a /love), counting from install plus what its achievements already prove, and every spawn with its zone map coordinates and a Map button.

local J = Journal
local setShown = J.SetShown
local Unescape = J.Unescape

local STATE_KILLED, STATE_KILLED_ACH, STATE_LOVED, STATE_LOVED_ACH = 0x1, 0x2, 0x4, 0x8
local RANK_ELITE, RANK_RARE_ELITE, RANK_BOSS, RANK_RARE = 1, 2, 3, 4

local ENTRY_ROW = 36
local LIST_WIDTH = 330

local SECTIONS = {
	{ key = "R", name = "Rares", icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
	{ key = "W", name = "World Bosses", icon = "Interface\\Icons\\INV_Misc_Head_Dragon_Black" },
	{ key = "C", name = "Critters", icon = "Interface\\Icons\\Spell_Magic_PolymorphRabbit" },
}

local PLACE_ICONS = { ["Dungeons and raids"] = "Interface\\Icons\\Achievement_Boss_EdwinVancleef", ["Summoned"] = "Interface\\Icons\\INV_Misc_Rune_01" }

local KEY = "bounty"

local function has(flags, b) return bit.band(flags or 0, b) ~= 0 end
local function killed(state) return has(state, STATE_KILLED) or has(state, STATE_KILLED_ACH) end
local function loved(state) return has(state, STATE_LOVED) or has(state, STATE_LOVED_ACH) end

local function lockedEra(era)
	return (era or 0) > 0 and J.Has(J.HELLO_PROGRESSION) and era > (J.state or 18)
end

-- The Filter button's categories (title bar). The love ones only apply to Critters.
local function onCritters()
	local db = JournalCharDB and JournalCharDB.tofuBounty
	return db ~= nil and db.section == "C"
end
J.RegisterFilter(KEY, {
	{ key = "killed", section = "Progress", text = "Killed", test = function (e) return killed(e.state) end },
	{ key = "notKilled", section = "Progress", text = "Not killed", test = function (e) return not killed(e.state) end },
	{ key = "loved", section = "Love", text = "Loved", when = onCritters, test = function (e) return loved(e.state) end },
	{ key = "notLoved", section = "Love", text = "Not loved", when = onCritters, test = function (e) return not loved(e.state) end },
	{ key = "locked", section = "Progression", text = "Locked by a later stage", when = function () return J.Has(J.HELLO_PROGRESSION) end, test = function (e) return lockedEra(e.era) and not killed(e.state) end },
})

local function text(v) return Unescape(tostring(v or "-")) end

local function dateText(t)
	t = tonumber(t) or 0
	if t <= 0 then return nil end
	return date("%Y-%m-%d", t)
end

local function levelText(e)
	if e.minLevel == e.maxLevel then return tostring(e.minLevel) end
	return e.minLevel .. "-" .. e.maxLevel
end

local function rankText(rank)
	if rank == RANK_RARE_ELITE then return "Rare Elite" end
	if rank == RANK_RARE then return "Rare" end
	if rank == RANK_BOSS then return "Boss" end
	if rank == RANK_ELITE then return "Elite" end
	return nil
end

-----------------------------------------
-- talking to the server

local function parseEntry(r)
	return {
		group = tonumber(r[1]) or 0, entry = tonumber(r[2]) or 0, rank = tonumber(r[3]) or 0,
		minLevel = tonumber(r[4]) or 0, maxLevel = tonumber(r[5]) or 0, era = tonumber(r[6]) or 0,
		state = tonumber(r[7]) or 0, kills = tonumber(r[8]) or 0, lastKill = tonumber(r[9]) or 0,
		firstLove = tonumber(r[10]) or 0, spawnsHere = tonumber(r[11]) or 0, spawns = tonumber(r[12]) or 0,
		summoned = tonumber(r[13]) == 1, name = text(r[14]), areas = text(r[15]),
	}
end

local function loadOverview(done)
	J.Request("BTY", nil, function (result)
		if not result then done(nil) return end
		local m = result.meta
		local out = {
			totals = {
				R = { total = tonumber(m[2]) or 0, killed = tonumber(m[3]) or 0 },
				C = { total = tonumber(m[6]) or 0, loved = tonumber(m[7]) or 0, killed = tonumber(m[8]) or 0 },
				W = { total = tonumber(m[9]) or 0, killed = tonumber(m[10]) or 0 },
			},
			groups = {}, byId = {},
		}
		for _, r in ipairs(result.rows) do
			if r[1] == "G" and r[3] ~= "L" then -- L: an older server's faction leaders
				local g = {
					id = tonumber(r[2]) or 0, section = tostring(r[3]), where = tostring(r[4]), instance = tonumber(r[5]) or 0,
					era = tonumber(r[6]) or 0, total = tonumber(r[7]) or 0, killed = tonumber(r[8]) or 0, loved = tonumber(r[9]) or 0,
					label = text(r[10]), parent = text(r[11]),
				}
				table.insert(out.groups, g)
				out.byId[g.id] = g
			end
		end
		done(out)
	end)
end

local function loadGroup(id, done)
	J.Request("BTYG", { tostring(id) }, function (result)
		if not result then done(nil) return end
		local out = {}
		for _, r in ipairs(result.rows) do table.insert(out, parseEntry(r)) end
		done(out)
	end)
end

local function search(textValue, done)
	local cleaned = textValue:gsub("[:;,|%%]", " ")
	J.Request("BTYF", { cleaned }, function (result)
		if not result then done(nil) return end
		local out = {}
		for _, r in ipairs(result.rows) do table.insert(out, parseEntry(r)) end
		done(out)
	end)
end

local function loadWhere(entry, group, done)
	J.Request("BTYW", { tostring(entry), tostring(group or 0) }, function (result)
		if not result then done(nil) return end
		local out = { how = text(result.meta[3]), spots = {} }
		for _, r in ipairs(result.rows) do
			table.insert(out.spots, {
				index = tonumber(r[1]) or 0, map = tonumber(r[2]) or 0, x = tonumber(r[3]) or -1, y = tonumber(r[4]) or -1,
				zone = text(r[5]), area = text(r[6]),
			})
		end
		done(out)
	end)
end

local function pin(entry, group, index, done)
	J.Request("BTYM", { tostring(entry), tostring(group or 0), tostring(index) }, function (result)
		done(result and result.meta[1] == "ok", result and text(result.meta[2]) or "")
	end)
end

-- Flags a creature's spawn on the map and says in chat where it is, or that it is on another map. group 0 is all its spawns, index counts from 0.
function J.FlagSpot(entry, name, group, index)
	pin(entry, group, index, function (ok, where)
		if ok then
			J.Print(name .. ": " .. where .. ". It is flagged on your map.")
		else
			J.Print(name .. ": that spot is on another map. Travel there to see the flag.")
		end
	end)
end

-----------------------------------------
-- the tab

-- The sub-tab's label: rares and world bosses killed, and critters loved.
local function report(t)
	Journal.SetTabProgress("bounty", t.R.killed + t.W.killed + t.C.loved, t.R.total + t.W.total + t.C.total, "Rares and world bosses this character has killed, and critters it has loved.")
end

J.ProvideProgress("bounty", function (fresh)
	if fresh then loadOverview(function (overview) if overview then report(overview.totals) end end) end
end)

local function build(panel)
	local db = JournalCharDB.tofuBounty or {}
	JournalCharDB.tofuBounty = db
	if not db.section or db.section == "L" then db.section = "R" end -- L was the faction leaders
	db.filters = nil -- the choices of the page's old Filter button
	db.collapsed = nil
	db.groups = db.groups or {}

	local state = {
		overview = nil, loading = false, entries = {}, cache = {},
		selectedGroup = db.groups[db.section], selected = nil, where = nil, searchResults = nil,
	}

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	-----------------------------------------
	-- left: the search, and the sections with their groups

	local renderAll, renderGroups, renderList, renderDetail, selectGroup, refresh
	local left = CreateFrame("Frame", nil, body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(J.RAIL_WIDE)

	local searchBox = J.CreateEditBox(left, J.RAIL_WIDE - 16)
	searchBox:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -4)
	searchBox.hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	searchBox.hint:SetPoint("LEFT", searchBox, "LEFT", 2, 0)
	searchBox.hint:SetText("Search name or ID")
	searchBox.hint:SetTextColor(0.6, 0.6, 0.6)

	local rail = J.CreateRail(left, function (id)
		local g = state.overview and state.overview.byId[id]
		if not g then return end
		if searchBox:GetText() ~= "" then searchBox:SetText("") searchBox:ClearFocus() end
		state.searchResults = nil
		db.section = g.section
		J.UpdateFilterButton() -- Loved and Not loved are for Critters only
		selectGroup(g.id)
	end, { top = 30, width = J.RAIL_WIDE, folders = true })

	-----------------------------------------
	-- middle: the creatures

	local middle = J.CreateInset(body)
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
	middle:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 6, 0)
	middle:SetWidth(LIST_WIDTH)

	local listScrollName = J.UniqueName("TofuBountyListScroll")
	local listScroll = CreateFrame("ScrollFrame", listScrollName, middle, "FauxScrollFrameTemplate")
	listScroll:SetPoint("TOPLEFT", middle, "TOPLEFT", 4, -4)
	listScroll:SetPoint("BOTTOMRIGHT", middle, "BOTTOMRIGHT", -26, 4)
	J.SkinScrollBar(listScroll, listScrollName)

	local empty = middle:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("TOP", middle, "TOP", 0, -60)
	empty:SetWidth(280)

	local entryRows = {}
	local function makeEntryRow(i)
		local b = CreateFrame("Button", nil, middle)
		b:SetHeight(ENTRY_ROW)
		b:SetPoint("TOPLEFT", middle, "TOPLEFT", 6, -6 - (i - 1) * ENTRY_ROW)
		b:SetPoint("RIGHT", listScroll, "RIGHT", 0, 0)
		b.killIcon = b:CreateTexture(nil, "ARTWORK")
		b.killIcon:SetSize(14, 14)
		b.killIcon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -3)
		b.loveIcon = b:CreateTexture(nil, "ARTWORK")
		b.loveIcon:SetSize(14, 14)
		b.loveIcon:SetPoint("TOPLEFT", b.killIcon, "BOTTOMLEFT", 0, -2)
		b.loveIcon:SetTexture("Interface\\Icons\\INV_ValentinesCandy")
		b.level = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.level:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, -4)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 22, -3)
		b.name:SetPoint("RIGHT", b.level, "LEFT", -4, 0)
		b.name:SetJustifyH("LEFT")
		b.lock = b:CreateTexture(nil, "OVERLAY")
		b.lock:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
		b.lock:SetTexCoord(0, 0.71875, 0, 0.875)
		b.lock:SetSize(10, 12)
		b.lock:SetPoint("RIGHT", b.level, "LEFT", -2, 0)
		b.desc = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.desc:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
		b.desc:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.desc:SetJustifyH("LEFT")
		b.desc:SetTextColor(0.7, 0.7, 0.7)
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
			state.selected = e
			state.where = nil
			renderList()
			renderDetail()
			loadWhere(e.entry, e.group, function (where)
				if state.selected ~= e then return end
				state.where = where or { how = "", spots = {} }
				renderDetail()
			end)
		end)
		return b
	end

	-----------------------------------------
	-- right: the selected creature

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", middle, "TOPRIGHT", 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	local model = CreateFrame("PlayerModel", nil, right)
	model:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -8)
	model:SetPoint("TOPRIGHT", right, "TOPRIGHT", -8, -8)
	model:SetHeight(170)
	model:SetScript("OnHide", function (self) self.shownEntry = nil end)
	ModelViewLib.Wire(model, 0.5)

	local detail = J.CreateScrollArea(right)
	detail:SetPoint("TOPLEFT", model, "BOTTOMLEFT", 0, -6)
	detail:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -28, 8)
	local dc = detail.content

	local texts = J.CreatePool(function ()
		local fs = dc:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetJustifyH("LEFT")
		return fs
	end)
	local mapButtons = J.CreatePool(function ()
		local b = J.CreateButton(dc, "Map", 44, 18)
		b:SetScript("OnClick", function (self)
			local e = self.entry
			if not e then return end
			J.FlagSpot(e.entry, e.name, e.group, self.index)
		end)
		return b
	end)
	local openInstance = J.CreateButton(dc, "Open dungeon page", 140, 20)

	-----------------------------------------
	-- rendering

	local ORDER = { ["Eastern Kingdoms"] = 1, ["Kalimdor"] = 2, ["Outland"] = 3, ["Northrend"] = 4, ["Dungeons and raids"] = 6, ["Summoned"] = 7 }

	-- The sections, each with its groups under their headers: continents (in game order), then dungeons and raids, then summoned. Critters count the loved ones.
	local function buildTree()
		local tree, t = {}, state.overview.totals
		for _, s in ipairs(SECTIONS) do
			local loves = s.key == "C"
			local top = { id = s.key, name = s.name, icon = s.icon, total = t[s.key].total, done = loves and t.C.loved or t[s.key].killed, children = {},
				tip = loves and ("Loved. Killed: " .. J.Number(t.C.killed) .. " / " .. J.Number(t.C.total)) or "Killed" }
			local byHeader = {}
			for _, g in ipairs(state.overview.groups) do
				if g.section == s.key then
					local head = byHeader[g.parent]
					if not head then
						head = { id = s.key .. ":" .. g.parent, name = g.parent, icon = PLACE_ICONS[g.parent] or J.NameIcon(g.parent), done = 0, total = 0, children = {} }
						byHeader[g.parent] = head
						table.insert(top.children, head)
					end
					local done = loves and g.loved or g.killed
					head.done, head.total = head.done + done, head.total + g.total
					table.insert(head.children, { id = g.id, name = g.label, icon = J.NameIcon(g.label), done = done, total = g.total, locked = lockedEra(g.era), tip = function (tip)
						tip:AddLine(loves and ("Loved. Killed: " .. g.killed .. " / " .. g.total) or "Killed", 1, 1, 1)
						if lockedEra(g.era) then tip:AddLine("Opens at progression stage " .. g.era, 1, 0.33, 0.33) end
					end })
				end
			end
			table.sort(top.children, function (a, b)
				local oa, ob = ORDER[a.name] or 5, ORDER[b.name] or 5
				if oa ~= ob then return oa < ob end
				return a.name < b.name
			end)
			for _, head in ipairs(top.children) do table.sort(head.children, function (a, b) return a.name < b.name end) end
			table.insert(tree, top)
		end
		return tree
	end

	renderGroups = function (reveal)
		if state.overview then rail:Set(buildTree(), not state.searchResults and state.selectedGroup or nil, reveal) end
	end

	-- The first group of the sidebar, for a player who has picked none yet.
	local function firstGroup()
		for _, top in ipairs(buildTree()) do
			local head = top.children[1]
			if head and head.children[1] then return head.children[1].id end
		end
	end

	local function sourceEntries()
		if state.searchResults then return state.searchResults end
		return state.selectedGroup and state.cache[state.selectedGroup] or nil
	end

	renderList = function ()
		local list = sourceEntries()
		state.entries = J.FilterEntries(list or {}, KEY)
		local offset = FauxScrollFrame_GetOffset(listScroll)
		local count = J.FitRows(entryRows, middle, ENTRY_ROW, makeEntryRow, renderList)
		for i = 1, count do
			local b = entryRows[i]
			local e = state.entries[offset + i]
			b.entry = e
			if not e then
				b:Hide()
			else
				b:Show()
				b.killIcon:SetTexture(killed(e.state) and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
				setShown(b.loveIcon, db.section == "C" or state.searchResults ~= nil and loved(e.state))
				b.loveIcon:SetDesaturated(not loved(e.state))
				b.loveIcon:SetAlpha(loved(e.state) and 1 or 0.35)
				b.name:SetText(e.name)
				if e.rank == RANK_RARE_ELITE then b.name:SetTextColor(1, 0.82, 0)
				elseif e.rank == RANK_RARE then b.name:SetTextColor(0.8, 0.8, 0.95)
				elseif e.rank == RANK_BOSS then b.name:SetTextColor(1, 0.4, 0.3)
				else b.name:SetTextColor(0.9, 0.9, 0.9) end
				b.level:SetText("Lv " .. levelText(e))
				setShown(b.lock, lockedEra(e.era))
				local where = e.areas ~= "" and e.areas or ""
				if e.summoned then
					where = where ~= "" and where or "Summoned"
				elseif e.spawnsHere > 0 then
					where = (where ~= "" and (where .. "  ") or "") .. "|cff808080" .. e.spawnsHere .. (e.spawnsHere == 1 and " spawn" or " spawns") .. "|r"
				end
				if state.searchResults and state.overview and state.overview.byId[e.group] then
					where = state.overview.byId[e.group].label .. (where ~= "" and (": " .. where) or "")
				end
				b.desc:SetText(where)
				setShown(b.selectedBg, state.selected == e)
			end
		end
		FauxScrollFrame_Update(listScroll, #state.entries, count, ENTRY_ROW)
		if not list then
			empty:SetText(state.selectedGroup and "Loading..." or "Pick a zone or dungeon on the left.")
			empty:Show()
		elseif #state.entries == 0 then
			empty:SetText(#list > 0 and "Nothing here matches the filter." or "Nothing here.")
			empty:Show()
		else
			empty:Hide()
		end
	end
	listScroll:SetScript("OnVerticalScroll", function (self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ENTRY_ROW, renderList)
	end)

	renderDetail = function ()
		texts:Reset()
		mapButtons:Reset()
		openInstance:Hide()
		local e = state.selected
		if not e then
			J.ShowCreature(model, nil)
			model:Hide()
			detail:SetContentHeight(1)
			return
		end
		model:Show()
		J.ShowCreature(model, e.entry, lockedEra(e.era))

		local width = math.max(200, dc:GetWidth() - 4)
		local y = 0
		local function line(value, r, g, b, font)
			local fs = texts:Get()
			fs:SetFontObject(_G[font or "GameFontHighlightSmall"])
			fs:SetWidth(width)
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", dc, "TOPLEFT", 0, -y)
			fs:SetText(value)
			fs:SetTextColor(r or 1, g or 1, b or 1)
			y = y + fs:GetStringHeight() + 4
			return fs
		end

		line(e.name, 1, 0.82, 0, "GameFontNormalLarge")
		local info = { "Level " .. levelText(e), "ID " .. e.entry }
		local rank = rankText(e.rank)
		if rank then table.insert(info, 2, rank) end
		line(table.concat(info, "   "), 0.75, 0.75, 0.75)
		if lockedEra(e.era) then line("Locked: your progression has not reached this yet.", 1, 0.4, 0.3) end
		y = y + 4

		if has(e.state, STATE_KILLED) then
			local first = dateText(e.lastKill)
			line("|cff66ff66Killed|r " .. e.kills .. (e.kills == 1 and " time" or " times") .. (first and (", last on " .. first) or ""))
		elseif has(e.state, STATE_KILLED_ACH) then
			line("|cff66ff66Killed|r (your achievements show it)")
		else
			line("|cffff6666Not killed yet|r")
		end
		if db.section == "C" or loved(e.state) then
			if has(e.state, STATE_LOVED) then
				line("|cffff99ccLoved|r on " .. (dateText(e.firstLove) or "?"))
			elseif has(e.state, STATE_LOVED_ACH) then
				line("|cffff99ccLoved|r (your squirrel achievements show it)")
			else
				line("Not loved yet: target it and type /love")
			end
		end
		y = y + 6

		local g = state.overview and state.overview.byId[e.group]
		if g and g.where == "I" and g.instance > 0 then
			openInstance:ClearAllPoints()
			openInstance:SetPoint("TOPLEFT", dc, "TOPLEFT", 0, -y)
			openInstance:SetScript("OnClick", function () J.OpenInstance(g.instance) end)
			openInstance:Show()
			y = y + 26
		end

		line("Where", 1, 0.82, 0, "GameFontNormal")
		local where = state.where
		if not where then
			line("Loading...", 0.6, 0.6, 0.6)
		else
			if where.how ~= "" then line(where.how, 0.85, 0.85, 1) end
			if #where.spots == 0 and where.how == "" then line("No fixed spawn.", 0.6, 0.6, 0.6) end
			for _, s in ipairs(where.spots) do
				local place = s.zone ~= "" and s.zone or ("Map " .. s.map)
				if s.area ~= "" then place = place .. ", " .. s.area end
				if s.x >= 0 and s.y >= 0 then place = place .. string.format("  |cffffffff%.1f, %.1f|r", s.x / 10, s.y / 10) end
				local b = mapButtons:Get()
				b.entry = e
				b.index = s.index
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", dc, "TOPLEFT", 0, -y)
				local fs = texts:Get()
				fs:SetFontObject(GameFontHighlightSmall)
				fs:SetWidth(width - 52)
				fs:ClearAllPoints()
				fs:SetPoint("TOPLEFT", dc, "TOPLEFT", 50, -y - 3)
				fs:SetText(place)
				fs:SetTextColor(0.9, 0.9, 0.9)
				y = y + math.max(20, fs:GetStringHeight() + 6)
			end
			if #where.spots >= 60 then
				line("Only the first 60 spawns are listed.", 0.6, 0.6, 0.6)
			end
			if not e.summoned and e.spawns > e.spawnsHere and not state.searchResults then
				line(string.format("It also lives elsewhere (%d spawns in all): search its name to see every zone.", e.spawns), 0.6, 0.6, 0.6)
			end
		end
		detail:SetContentHeight(y + 10)
	end

	-----------------------------------------
	-- loading

	selectGroup = function (id)
		state.selectedGroup = id
		db.groups[db.section] = id
		state.selected = nil
		state.where = nil
		renderGroups()
		renderDetail()
		if state.cache[id] then
			renderList()
			return
		end
		renderList()
		loadGroup(id, function (entries)
			state.cache[id] = entries or {}
			if state.selectedGroup == id then renderList() end
		end)
	end

	renderAll = function ()
		if not J.serverReady then
			body:Hide()
			status:SetText("Waiting for the server...")
			status:Show()
			return
		end
		if not state.overview then
			body:Hide()
			status:SetText("Loading the lists...")
			status:Show()
			refresh()
			return
		end
		status:Hide()
		body:Show()
		report(state.overview.totals)
		if not state.selectedGroup then
			state.selectedGroup = firstGroup()
			local g = state.overview.byId[state.selectedGroup]
			if g then db.section = g.section J.UpdateFilterButton() end
		end
		renderGroups(not state.revealed)
		state.revealed = true
		renderList()
		renderDetail()
		if state.selectedGroup and not state.cache[state.selectedGroup] and not state.searchResults then
			selectGroup(state.selectedGroup)
		end
	end

	refresh = function ()
		if state.loading then return end
		state.loading = true
		loadOverview(function (overview)
			state.loading = false
			if not overview then
				status:SetText("The server did not answer. Open the tab again to retry.")
				status:Show()
				body:Hide()
				return
			end
			state.overview = overview
			state.cache = {}
			if state.selectedGroup and not overview.byId[state.selectedGroup] then state.selectedGroup = nil end
			state.selected = nil
			state.where = nil
			renderAll()
		end)
	end

	searchBox:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function (self) setShown(self.hint, self:GetText() == "") end)
	searchBox:SetScript("OnTextChanged", function (self)
		local value = self:GetText() or ""
		J.Debounce("tofu-bounty-search", 0.4, function ()
			if value ~= (searchBox:GetText() or "") then return end
			if #value < 2 then
				state.searchResults = nil
				renderGroups()
				renderList()
				return
			end
			search(value, function (results)
				if (searchBox:GetText() or "") ~= value then return end
				state.searchResults = results or {}
				state.selected = nil
				state.where = nil
				renderGroups()
				renderList()
				renderDetail()
			end)
		end)
	end)

	panel.Render = function ()
		-- Kills and loves change while the tab is closed: ask again each time it opens.
		if state.overview and not state.loading then
			state.overview = nil
			state.cache = {}
		end
		renderAll()
	end

	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("FILTER_CHANGED", function (scope)
		if scope ~= KEY or not panel:IsVisible() then return end
		FauxScrollFrame_SetOffset(listScroll, 0)
		renderList()
	end)
	J.On("CACHE_RESET", function ()
		state.overview = nil
		state.cache = {}
	end)

	renderAll()
end

Journal.TofuTab("bounty", {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
	build = build,
	onShow = function (p)
		if p.Render then p.Render() end
	end,
})
