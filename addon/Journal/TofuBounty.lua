-- Tofu Worldview fork: World's Rares, Critters, and World Bosses tabs (keys rares, critters, and bosses; one tab, bounty, until 2026-12-26). Server prefix BTY (src/JournalTofuBounty.cpp).
--
-- Three checklists on the same page layout: every rare players can reach, every critter, and every world boss, each creature entry its own row. The faction leaders are on PvP's Cities (TofuPvpBosses.lua), which flags them on the map through J.FlagSpot below. Each list is grouped by where the creatures live: open world by continent and zone, dungeons and raids by instance. Each creature shows who of the view killed it (and, for critters, gave it a /love), counting from install plus what the achievements already prove, and every spawn with its zone map coordinates and a Map button.
--
-- Counted: rares and critters once for the account; world bosses once for each faction, so twice on the Account view (Chris, 2026-12-26).

local J = Journal
local setShown = J.SetShown
local Unescape = J.Unescape

local STATE_KILLED, STATE_KILLED_ACH, STATE_LOVED, STATE_LOVED_ACH, STATE_ALLIANCE, STATE_HORDE = 0x1, 0x2, 0x4, 0x8, 0x10, 0x20
local RANK_ELITE, RANK_RARE_ELITE, RANK_BOSS, RANK_RARE = 1, 2, 3, 4

local ENTRY_ROW = 36
local LIST_WIDTH = 330

-- The three pages by the server's section letter.
local SECTIONS = {
	R = { key = "rares", name = "Rares", icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01", tip = "Rares killed, in the view shown. One kill counts for the whole account." },
	C = { key = "critters", name = "Critters", icon = "Interface\\Icons\\Spell_Magic_PolymorphRabbit", tip = "Critters given a /love, in the view shown. One counts for the whole account." },
	W = { key = "bosses", name = "World Bosses", icon = "Interface\\Icons\\INV_Misc_Head_Dragon_Black", tip = "World bosses killed, in the view shown. On the Account view each counts once for Alliance and once for Horde." },
}
local PLACE_ICONS = { ["Dungeons and raids"] = "Interface\\Icons\\Achievement_Boss_EdwinVancleef", ["Summoned"] = "Interface\\Icons\\INV_Misc_Rune_01" }

local function has(flags, b) return bit.band(flags or 0, b) ~= 0 end
local function killed(state) return has(state, STATE_KILLED) or has(state, STATE_KILLED_ACH) end
local function loved(state) return has(state, STATE_LOVED) or has(state, STATE_LOVED_ACH) end

local function lockedEra(era)
	return (era or 0) > 0 and J.Has(J.HELLO_PROGRESSION) and era > (J.state or 18)
end

-- Whether an entry is done in the view: a world boss on the Account view needs a kill by each faction.
local function halfDone(e)
	return e.section == "W" and e.view == "E" and has(e.state, STATE_ALLIANCE) ~= has(e.state, STATE_HORDE)
end
local function killedAll(e) return killed(e.state) and not halfDone(e) end

-- The Filter button's categories (title bar), per page.
for letter, s in pairs(SECTIONS) do
	local cats = {
		{ key = "killed", section = "Progress", text = "Killed", test = killedAll },
		{ key = "notKilled", section = "Progress", text = "Not killed", test = function (e) return not killed(e.state) end },
		{ key = "locked", section = "Progression", text = "Locked by a later stage", when = function () return J.Has(J.HELLO_PROGRESSION) end, test = function (e) return lockedEra(e.era) and not killed(e.state) end },
	}
	if letter == "W" then
		table.insert(cats, 2, { key = "half", section = "Progress", text = "Killed by one faction only", when = function () return J.ViewFor("bosses") == "E" end, test = halfDone })
	elseif letter == "C" then
		table.insert(cats, 3, { key = "loved", section = "Love", text = "Loved", test = function (e) return loved(e.state) end })
		table.insert(cats, 4, { key = "notLoved", section = "Love", text = "Not loved", test = function (e) return not loved(e.state) end })
	end
	J.RegisterFilter(s.key, cats)
	J.RegisterViews(s.key, { E = true, A = true, H = true, C = true })
end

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

local function parseEntry(r, section, view)
	return {
		section = section, view = view,
		group = tonumber(r[1]) or 0, entry = tonumber(r[2]) or 0, rank = tonumber(r[3]) or 0,
		minLevel = tonumber(r[4]) or 0, maxLevel = tonumber(r[5]) or 0, era = tonumber(r[6]) or 0,
		state = tonumber(r[7]) or 0, kills = tonumber(r[8]) or 0, lastKill = tonumber(r[9]) or 0,
		firstLove = tonumber(r[10]) or 0, spawnsHere = tonumber(r[11]) or 0, spawns = tonumber(r[12]) or 0,
		summoned = tonumber(r[13]) == 1, name = text(r[14]), areas = text(r[15]),
		killedBy = J.NonEmpty(text(r[16])), killedAt = tonumber(r[17]) or 0, lovedBy = J.NonEmpty(text(r[18])), lovedAt = tonumber(r[19]) or 0,
	}
end

-- The counts and groups of the three lists in a view, asked once for whoever needs them within a few seconds: { totals = { R, C, W }, groups, byId, view }. An open-world group's zone is its zone ID.
local overviews, waiting = {}, {}
function J.LoadBounty(view, done, force)
	local known = overviews[view]
	if known and not force and GetTime() - known.at < 5 then done(known) return end
	if waiting[view] then table.insert(waiting[view], done) return end
	waiting[view] = { done }
	J.Request("BTY", { view }, function (result)
		local out
		if result then
			local m = result.meta
			out = {
				view = view, at = GetTime(), groups = {}, byId = {},
				totals = {
					R = { total = tonumber(m[2]) or 0, killed = tonumber(m[3]) or 0 },
					C = { total = tonumber(m[6]) or 0, loved = tonumber(m[7]) or 0, killed = tonumber(m[8]) or 0 },
					W = { total = tonumber(m[9]) or 0, killed = tonumber(m[10]) or 0 },
				},
			}
			for _, r in ipairs(result.rows) do
				if r[1] == "G" and SECTIONS[tostring(r[3])] then
					local g = {
						id = tonumber(r[2]) or 0, section = tostring(r[3]), where = tostring(r[4]),
						era = tonumber(r[6]) or 0, total = tonumber(r[7]) or 0, killed = tonumber(r[8]) or 0, loved = tonumber(r[9]) or 0,
						label = text(r[10]), parent = text(r[11]),
					}
					g[g.where == "I" and "instance" or "zone"] = tonumber(r[5]) or 0
					table.insert(out.groups, g)
					out.byId[g.id] = g
				end
			end
			overviews[view] = out
		end
		local list = waiting[view]
		waiting[view] = nil
		for _, fn in ipairs(list) do fn(out) end
	end)
end
J.On("CACHE_RESET", function () overviews = {} end)

local function loadGroup(id, section, view, done)
	J.Request("BTYG", { tostring(id), view }, function (result)
		if not result then done(nil) return end
		local out = {}
		for _, r in ipairs(result.rows) do table.insert(out, parseEntry(r, section, view)) end
		done(out)
	end)
end

local function search(textValue, section, view, done)
	local cleaned = textValue:gsub("[:;,|%%]", " ")
	J.Request("BTYF", { cleaned, view, section }, function (result)
		if not result then done(nil) return end
		local out = {}
		for _, r in ipairs(result.rows) do table.insert(out, parseEntry(r, section, view)) end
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

-- The sub-tabs' labels: rares and world bosses killed, critters loved.
local function report(overview)
	for letter, s in pairs(SECTIONS) do
		local function count(o)
			local t = o.totals[letter]
			return letter == "C" and t.loved or t.killed, t.total
		end
		local done, total = count(overview)
		J.ReportProgress(s.key, overview.view, done, total, s.tip, function (faction, got)
			J.LoadBounty(faction, function (o) if o then got(count(o)) else got(nil) end end)
		end)
	end
end

local function provide()
	local view = J.ViewFor("rares")
	J.LoadBounty(view, function (overview) if overview and view == J.ViewFor("rares") then report(overview) end end)
end
for _, s in pairs(SECTIONS) do J.ProvideProgress(s.key, provide) end

-- Opens a page on a zone's group; without one, as it was.
local wanted = {}
function J.OpenBounty(section, zone)
	wanted[section] = zone
	local key = SECTIONS[section].key
	J.RememberPlace(key)
	local wasShown = Journal.IsTabShown(key)
	J.OpenSection(key)
	if wasShown then J.Fire("BOUNTY_TARGET", section) end
end

local function build(panel, SECTION)
	local PAGE = SECTIONS[SECTION]
	local KEY = PAGE.key
	-- What was open here, per page. The old shared page's choices go.
	JournalCharDB.tofuBounty = nil
	JournalCharDB.tofuCreatures = JournalCharDB.tofuCreatures or {}
	local db = JournalCharDB.tofuCreatures[KEY] or {}
	JournalCharDB.tofuCreatures[KEY] = db

	local state = {
		overview = nil, loading = false, entries = {}, cache = {},
		selectedGroup = db.group, selected = nil, where = nil, searchResults = nil,
	}

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	-----------------------------------------
	-- left: the search, and the places

	local renderAll, renderGroups, renderList, renderDetail, selectGroup, refresh

	local function pickEntry(e)
		state.selected = e
		state.where = nil
		renderList()
		renderDetail()
		loadWhere(e.entry, e.group, function (where)
			if state.selected ~= e then return end
			state.where = where or { how = "", spots = {} }
			renderDetail()
		end)
	end

	-- The entry the Back button asked for, once its place's list is here.
	local function pickBack()
		local back = state.back
		local list = back and back.group == state.selectedGroup and state.cache[back.group]
		if not list then return end
		state.back = nil
		for _, e in ipairs(list) do if e.entry == back.entry then pickEntry(e) return end end
	end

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
		b:SetScript("OnClick", function (self) if self.entry then pickEntry(self.entry) end end)
		return b
	end

	-----------------------------------------
	-- right: the selected creature

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", middle, "TOPRIGHT", 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	local model = J.CreateModelView(right)
	model:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -8)
	model:SetPoint("TOPRIGHT", right, "TOPRIGHT", -8, -8)
	model:SetHeight(170)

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

	-- The places under their headers: continents (in game order), then dungeons and raids, then summoned. Critters count the loved ones.
	local function buildTree()
		local tree, byHeader, loves = {}, {}, SECTION == "C"
		for _, g in ipairs(state.overview.groups) do
			if g.section == SECTION then
				local head = byHeader[g.parent]
				if not head then
					head = { id = SECTION .. ":" .. g.parent, name = g.parent, icon = PLACE_ICONS[g.parent] or J.NameIcon(g.parent), done = 0, total = 0, killed = 0, children = {} }
					head.tip = function (tip) tip:AddLine(loves and ("Loved. Killed: " .. J.Number(head.killed) .. " / " .. J.Number(head.total)) or "Killed", 1, 1, 1) end
					byHeader[g.parent] = head
					table.insert(tree, head)
				end
				local done = loves and g.loved or g.killed
				head.done, head.total, head.killed = head.done + done, head.total + g.total, head.killed + g.killed
				table.insert(head.children, { id = g.id, name = g.label, icon = J.NameIcon(g.label), done = done, total = g.total, locked = lockedEra(g.era), tip = function (tip)
					tip:AddLine(loves and ("Loved. Killed: " .. g.killed .. " / " .. g.total) or "Killed", 1, 1, 1)
					if lockedEra(g.era) then tip:AddLine("Opens at progression stage " .. g.era, 1, 0.33, 0.33) end
				end })
			end
		end
		table.sort(tree, function (a, b)
			local oa, ob = ORDER[a.name] or 5, ORDER[b.name] or 5
			if oa ~= ob then return oa < ob end
			return a.name < b.name
		end)
		for _, head in ipairs(tree) do table.sort(head.children, function (a, b) return a.name < b.name end) end
		return tree
	end

	renderGroups = function (reveal)
		if state.overview then rail:Set(buildTree(), not state.searchResults and state.selectedGroup or nil, reveal) end
	end

	-- The first group of the sidebar, for a player who has picked none yet.
	local function firstGroup()
		local head = buildTree()[1]
		return head and head.children[1] and head.children[1].id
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
				b.killIcon:SetTexture(halfDone(e) and "Interface\\RaidFrame\\ReadyCheck-Waiting" or killed(e.state) and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
				setShown(b.loveIcon, SECTION == "C")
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

		-- Who of the view did it first; the server sends no name for the character's own view.
		local function byWhom(who, at)
			local day = dateText(at)
			return (who and (" by " .. who) or "") .. (day and (" on " .. day) or "")
		end
		if halfDone(e) then
			local did = has(e.state, STATE_ALLIANCE) and "Alliance" or "Horde"
			line("|cffffd200Killed on " .. did .. "|r" .. byWhom(e.killedBy, e.killedAt))
			line("Still to kill on " .. (did == "Alliance" and "Horde" or "Alliance"), 1, 0.4, 0.4)
		elseif killed(e.state) then
			line("|cff66ff66Killed|r" .. (byWhom(e.killedBy, e.killedAt) ~= "" and byWhom(e.killedBy, e.killedAt) or has(e.state, STATE_KILLED) and "" or " (an achievement shows it)"))
		else
			line("|cffff6666Not killed yet|r")
		end
		if e.kills > 0 then
			local last = dateText(e.lastKill)
			line("This character: " .. e.kills .. (e.kills == 1 and " kill" or " kills") .. (last and (", last on " .. last) or ""), 0.75, 0.75, 0.75)
		end
		if SECTION == "C" then
			if loved(e.state) then
				local who = e.lovedBy and byWhom(e.lovedBy, e.lovedAt) or byWhom(nil, e.firstLove)
				line("|cffff99ccLoved|r" .. (who ~= "" and who or has(e.state, STATE_LOVED) and "" or " (a squirrel achievement shows it)"))
			else
				line("Not loved yet: target it and type /love")
			end
		end
		y = y + 6

		local g = state.overview and state.overview.byId[e.group]
		if g and (g.instance or 0) > 0 then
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
		db.group = id
		state.selected = nil
		state.where = nil
		renderGroups()
		renderDetail()
		if state.cache[id] then
			renderList()
			return
		end
		renderList()
		local view = state.overview.view
		loadGroup(id, SECTION, view, function (entries)
			if not state.overview or state.overview.view ~= view then return end
			state.cache[id] = entries or {}
			if state.selectedGroup == id then renderList() pickBack() end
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
		report(state.overview)
		-- the zone asked for (Exploration's rows), else what was open
		local zone, asked = wanted[SECTION], false
		wanted[SECTION] = nil
		for _, g in ipairs(zone and state.overview.groups or {}) do
			if g.section == SECTION and g.zone == zone then state.selectedGroup, db.group, asked = g.id, g.id, true end
		end
		if asked then
			state.searchResults, state.selected, state.where = nil, nil, nil
			searchBox:SetText("")
		end
		if not state.selectedGroup then state.selectedGroup = firstGroup() end
		renderGroups(asked or not state.revealed)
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
		local view = J.ViewFor(KEY)
		J.LoadBounty(view, function (overview)
			state.loading = false
			if view ~= J.ViewFor(KEY) then refresh() return end -- another view was picked meanwhile
			if not overview then
				status:SetText("The server did not answer. Open the tab again to retry.")
				status:Show()
				body:Hide()
				return
			end
			state.overview = overview
			state.cache = {}
			local g = overview.byId[state.selectedGroup]
			if state.selectedGroup and (not g or g.section ~= SECTION) then state.selectedGroup = nil end
			state.selected = nil
			state.where = nil
			renderAll()
		end)
	end

	searchBox:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function (self) setShown(self.hint, self:GetText() == "") end)
	searchBox:SetScript("OnTextChanged", function (self)
		local value = self:GetText() or ""
		J.Debounce("tofu-search-" .. KEY, 0.4, function ()
			if value ~= (searchBox:GetText() or "") then return end
			if #value < 2 then
				state.searchResults = nil
				renderGroups()
				renderList()
				return
			end
			search(value, SECTION, J.ViewFor(KEY), function (results)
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
		if state.searchResults then
			state.searchResults = nil
			searchBox:SetText("")
		end
		renderAll()
	end

	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("MASTER_VIEW", function () if panel:IsVisible() then panel.Render() end end)
	J.On("BOUNTY_TARGET", function (section) if section == SECTION and panel:IsVisible() then panel.Render() end end)
	J.On("FILTER_CHANGED", function (scope)
		if scope ~= KEY or not panel:IsVisible() then return end
		FauxScrollFrame_SetOffset(listScroll, 0)
		renderList()
	end)
	J.On("CACHE_RESET", function ()
		state.overview = nil
		state.cache = {}
	end)

	-- The Back button. Opening the page asks for its lists again and drops what was picked, so the entry waits in state.back.
	J.RegisterPlace(KEY, {
		get = function () return { group = state.selectedGroup, entry = state.selected and state.selected.entry, name = state.selected and state.selected.name or nil } end,
		set = function (p)
			state.back = p.entry and { group = p.group, entry = p.entry } or nil
			if not state.overview then state.selectedGroup, db.group = p.group, p.group return end
			if state.selectedGroup ~= p.group and p.group then selectGroup(p.group) end
			pickBack()
		end,
	})

	renderAll()
end

for letter, s in pairs(SECTIONS) do
	Journal.TofuTab(s.key, {
		enabled = true,
		icon = s.icon,
		build = function (panel) build(panel, letter) end,
		onShow = function (p)
			if p.Render then p.Render() end
		end,
	})
end
