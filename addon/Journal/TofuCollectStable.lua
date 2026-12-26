-- Tofu Worldview fork: the Stable sub-tab of Collections (C16; claude/cj/collections/stable.md). Server prefix STB (src/JournalTofuCollectStable.cpp). Families and talent trees: PetTalentData.lua.
--
-- Two views. My Stable: every pet of this hunter, the five of the stock stable and any number in the Journal stable, each with its model and talents; at a stable master they can be stored, taken out, and swapped. Looks: every look a tameable beast can have, by family, collected while a hunter of the account has a pet with it.
--
-- Nothing here decides anything: the server checks every move again, and after each one the page asks for the list anew.

local J = Journal
local setShown = J.SetShown

local KEY = "stable"
local ROW = 24
local LIST_WIDTH = 290
local FREE_SLOT = 5 -- STBT: the first free stable slot
local TALENT, TALENT_STEP, TALENT_ROW = 26, 46, 31

local function text(v) return J.Unescape(tostring(v or "-")) end
local function num(v) return tonumber(v) or 0 end

local HOMES = {
	{ key = "out", name = "With Me", icon = "Interface\\Icons\\Ability_Hunter_BeastCall", homes = { A = true, D = true } },
	{ key = "slots", name = "Stable Slots", icon = "Interface\\Icons\\Ability_Hunter_BeastTaming", homes = { S = true } },
	{ key = "stored", name = "Journal Stable", icon = "Interface\\Icons\\INV_Misc_Book_09", homes = { J = true } },
}

local function family(id) return J.PET_FAMILIES[id] or { name = "Unknown", icon = "Interface\\Icons\\Ability_Hunter_BeastTaming" } end

-----------------------------------------
-- the server's lists

local mine  -- { hunter, atMaster, slots, exotic, why, pets, byNumber }
local looks -- { list, byId }

local HOME_ORDER = { A = 1, D = 2, S = 3, J = 4 }

local function loadMine(done)
	J.Request("STB", nil, function (result)
		if result then
			local m = { hunter = num(result.meta[2]) == 1, atMaster = num(result.meta[3]) == 1, slots = num(result.meta[4]), exotic = num(result.meta[5]) == 1, why = J.NonEmpty(text(result.meta[6])), pets = {}, byNumber = {} }
			for _, r in ipairs(result.rows) do
				if r[1] == "P" then
					local p = { number = num(r[2]), home = tostring(r[3]), slot = num(r[4]), creature = num(r[5]), look = num(r[6]), family = num(r[7]), level = num(r[8]), exotic = num(r[9]) == 1, stored = num(r[10]), name = text(r[11]), spells = {} }
					table.insert(m.pets, p)
					m.byNumber[p.number] = p
				elseif r[1] == "T" and m.byNumber[num(r[2])] then
					for spell in tostring(r[3]):gmatch("%d+") do m.byNumber[num(r[2])].spells[tonumber(spell)] = true end
				end
			end
			table.sort(m.pets, function (a, b)
				if a.home ~= b.home then return (HOME_ORDER[a.home] or 9) < (HOME_ORDER[b.home] or 9) end
				if a.slot ~= b.slot then return a.slot < b.slot end
				if a.family ~= b.family then return family(a.family).name < family(b.family).name end
				if a.name ~= b.name then return a.name < b.name end
				return a.number < b.number
			end)
			mine = m
		end
		done(result and mine or nil)
	end)
end

-- A look is also a core entry (Widgets.lua): account scope, done while someone of the view has a pet with it. Only hunters can have one, so the Character view of anyone else lists none.
local function loadLooks(done)
	J.Request("STBL", nil, function (result)
		if result then
			local l = { list = {}, byId = {} }
			local me = UnitName("player")
			for _, r in ipairs(result.rows) do
				if r[1] == "L" then
					local e = { id = num(r[2]), family = num(r[3]), era = num(r[4]), exotic = num(r[5]) == 1, listed = num(r[6]) == 1, creature = num(r[7]), name = text(r[8]), classMask = 4, owners = {}, by = {} }
					table.insert(l.list, e)
					l.byId[e.id] = e
				elseif r[1] == "O" and l.byId[num(r[2])] then
					local e = l.byId[num(r[2])]
					local o = { guid = num(r[3]), date = 0, team = tostring(r[4]), name = text(r[5]), pet = text(r[6]) }
					table.insert(e.owners, o)
					e.first = e.first or o
					e.by[o.team] = e.by[o.team] or o
					if o.name == me then e.doneHere = true end
				end
			end
			table.sort(l.list, function (a, b)
				if a.family ~= b.family then return family(a.family).name < family(b.family).name end
				return a.name < b.name
			end)
			looks = l
		end
		done(result and looks or nil)
	end)
end

local function countLooks(view, familyId)
	local done, total = 0, 0
	for _, e in ipairs(looks and looks.list or {}) do
		if not familyId or e.family == familyId then
			local d, t = J.CountIn(e, view)
			done, total = done + d, total + t
		end
	end
	return done, total
end

local function report()
	local view = J.ViewFor(KEY)
	local done, total = countLooks(view)
	local hd, ht = countLooks("H")
	local ad, at = countLooks("A")
	J.ReportProgress(KEY, view, done, total, "Looks of hunter pets collected. One counts while a hunter has a pet with it, stored ones included.", { H = { done = hd, total = ht }, A = { done = ad, total = at } })
end

J.RegisterViews(KEY, { E = true, H = true, A = true, C = true })
J.ProvideProgress(KEY, function (fresh)
	if looks and not fresh then report() return end
	loadLooks(function (l) if l then report() end end)
end)

local function inLooks() return not JournalCharDB.tofuStable or JournalCharDB.tofuStable.view == "looks" end
local function collected(e, view) return J.DoneIn(e, view or J.ViewFor(KEY)) end
J.RegisterFilter(KEY, {
	{ key = "collected", section = "Looks", text = "Collected", when = inLooks, test = function (e, view) return collected(e, view) end },
	{ key = "missing", section = "Looks", text = "Not collected", when = inLooks, test = function (e, view) return not collected(e, view) end },
	{ key = "exotic", section = "Kind", text = "Exotic (Beast Mastery)", when = inLooks, test = function (e) return e.exotic end },
	{ key = "ordinary", section = "Kind", text = "Not exotic", when = inLooks, test = function (e) return not e.exotic end },
	{ key = "locked", section = "Progression", text = "Locked by a later stage", when = function () return inLooks() and J.Has(J.HELLO_PROGRESSION) end, test = function (e, view) return J.StageLocked(e.era) and not collected(e, view) end },
})

-----------------------------------------
-- talents

-- The tree of a pet: its talents with the rank it has, by id, and the points spent. Two talents can share a place in the tree (Dash and Dive); each family has one of them.
local function talentsOf(pet)
	local tree = J.PET_TALENTS[family(pet.family).tree or -1]
	if not tree then return nil end
	local out, spent = {}, 0
	for _, t in ipairs(tree.talents) do
		if not t.families or t.families[pet.family] then
			local rank = 0
			for i, spell in ipairs(t.ranks) do if pet.spells[spell] then rank = i end end
			spent = spent + rank
			table.insert(out, { talent = t, rank = rank })
		end
	end
	return out, spent, tree.name
end
J.PetTalentsOf = talentsOf

-----------------------------------------
-- the tab

local function build(panel)
	local db = JournalCharDB.tofuStable or {}
	JournalCharDB.tofuStable = db
	local _, class = UnitClass("player")
	local hunter = class == "HUNTER"
	if not db.view then db.view = hunter and "mine" or "looks" end

	local state = { group = "all", family = nil, pet = nil, look = nil, where = nil, rows = {}, busy = false, note = nil }

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)
	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	local renderAll, renderRail, renderList, renderDetail, refresh, choose

	-- left: the two views, and the groups

	local left = CreateFrame("Frame", nil, body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(J.RAIL_WIDTH)
	local tabMine, tabLooks

	local function show(view)
		if db.view == view then return end
		J.RememberPlace(KEY)
		db.view = view
		state.note = nil
		J.UpdateFilterButton()
		renderAll()
	end
	tabMine = J.CreateButton(left, "My Stable", J.RAIL_WIDTH / 2 - 2, 22)
	tabMine:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -2)
	tabMine:SetScript("OnClick", function () show("mine") end)
	tabLooks = J.CreateButton(left, "Looks", J.RAIL_WIDTH / 2 - 2, 22)
	tabLooks:SetPoint("LEFT", tabMine, "RIGHT", 4, 0)
	tabLooks:SetScript("OnClick", function () show("looks") end)

	local rail = J.CreateRail(left, function (id)
		if db.view == "mine" then state.group = id else state.family = tonumber(id:match("^f(%d+)$")) end
		renderRail()
		renderList(true)
	end, { top = 30, width = J.RAIL_WIDTH })

	-- middle: the pets, or the looks

	local middle = J.CreateInset(body)
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
	middle:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 6, 0)
	middle:SetWidth(LIST_WIDTH)
	local scrollName = J.UniqueName("TofuStableScroll")
	local scroll = CreateFrame("ScrollFrame", scrollName, middle, "FauxScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", middle, "TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", middle, "BOTTOMRIGHT", -26, 4)
	J.SkinScrollBar(scroll, scrollName)
	local empty = middle:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("TOP", middle, "TOP", 0, -60)
	empty:SetWidth(250)

	local rows = {}
	local function makeRow(i)
		local b = CreateFrame("Button", nil, middle)
		b:SetHeight(ROW)
		b:SetPoint("TOPLEFT", middle, "TOPLEFT", 6, -6 - (i - 1) * ROW)
		b:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(18, 18)
		b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
		b.side = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.side:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.side:SetTextColor(0.7, 0.7, 0.7)
		b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		b.label:SetPoint("LEFT", b, "LEFT", 26, 0)
		b.label:SetPoint("RIGHT", b.side, "LEFT", -4, 0)
		b.label:SetHeight(14)
		b.label:SetJustifyH("LEFT")
		b.selectedBg = b:CreateTexture(nil, "BACKGROUND")
		b.selectedBg:SetAllPoints(b)
		b.selectedBg:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
		b.selectedBg:SetBlendMode("ADD")
		b.selectedBg:SetVertexColor(1, 0.82, 0, 0.5)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b:SetScript("OnClick", function (self) if self.row and not self.row.head then choose(self.row) end end)
		return b
	end

	-- right: the picked one

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", middle, "TOPRIGHT", 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	local title = right:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", right, "TOPLEFT", 12, -10)
	title:SetPoint("RIGHT", right, "RIGHT", -12, 0)
	title:SetHeight(18)
	title:SetJustifyH("LEFT")
	local info = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	info:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
	info:SetPoint("RIGHT", right, "RIGHT", -12, 0)
	info:SetHeight(12)
	info:SetJustifyH("LEFT")
	local model = J.CreateModelView(right)
	model:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -46)
	model:SetPoint("TOPRIGHT", right, "TOPRIGHT", -8, -46)
	model:SetHeight(190)

	-- My Stable, under the model: the moves, a line that says why not, and the talents
	local moves = CreateFrame("Frame", nil, right)
	moves:SetPoint("TOPLEFT", model, "BOTTOMLEFT", 0, -6)
	moves:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -8, 8)
	local store = J.CreateButton(moves, "Put in Journal Stable", 160, 22)
	store:SetPoint("TOPLEFT", moves, "TOPLEFT", 0, 0)
	local take = J.CreateButton(moves, "Take Out", 130, 22)
	take:SetPoint("TOPLEFT", moves, "TOPLEFT", 0, 0)
	local toSlot = J.CreateButton(moves, "To a Stable Slot", 120, 22)
	toSlot:SetPoint("LEFT", take, "RIGHT", 4, 0)
	local note = moves:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	note:SetPoint("TOPLEFT", moves, "TOPLEFT", 4, -26)
	note:SetPoint("RIGHT", moves, "RIGHT", -4, 0)
	note:SetHeight(24)
	note:SetJustifyH("LEFT")

	local function send(command, fields)
		if state.busy then return end
		state.busy, state.note = true, nil
		renderDetail()
		J.Request(command, fields, function (result, err)
			state.busy = false
			local ok = result and tostring(result.meta[2]) == "ok"
			local said = result and J.NonEmpty(text(result.meta[3]))
			state.note = said and { ok = ok, text = said } or not ok and { text = err == "timeout" and "The server didn't answer. The list shows where each pet is." or "That didn't work. The list shows where each pet is." } or nil
			if ok and PetStableFrame and PetStableFrame:IsShown() then ClosePetStables() end -- it still shows the pets from before
			refresh(true)
		end)
	end

	local function outside()
		for _, p in ipairs(mine and mine.pets or {}) do if p.home == "A" or p.home == "D" then return p end end
	end
	local function slotted()
		local list = {}
		for _, p in ipairs(mine and mine.pets or {}) do if p.home == "S" then table.insert(list, p) end end
		return list
	end

	local swap = J.CreateDropdown(moves, 130, function ()
		local list = { { text = "Swap with", isTitle = 1, notCheckable = 1 } }
		local stored = state.pet
		local function add(p, where)
			table.insert(list, { text = p.name .. " |cff808080" .. where .. "|r", notCheckable = 1, func = function () if stored then send("STBX", { tostring(stored.number), tostring(p.number) }) end end })
		end
		local out = outside()
		if out then add(out, "with you") end
		for _, p in ipairs(slotted()) do add(p, "slot " .. p.slot) end
		return list
	end)
	swap:SetText("Swap With...")
	swap:SetPoint("LEFT", toSlot, "RIGHT", 4, 0)

	store:SetScript("OnClick", function () if state.pet then send("STBS", { tostring(state.pet.number) }) end end)
	take:SetScript("OnClick", function ()
		local p, out = state.pet, outside()
		if not p then return end
		if out then send("STBX", { tostring(p.number), tostring(out.number) }) else send("STBT", { tostring(p.number), "0" }) end
	end)
	toSlot:SetScript("OnClick", function () if state.pet then send("STBT", { tostring(state.pet.number), tostring(FREE_SLOT) }) end end)

	local spent = moves:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	spent:SetPoint("TOPLEFT", moves, "TOPLEFT", 4, -54)
	local talents = J.CreatePool(function ()
		local b = J.CreateItemButton(moves, TALENT)
		b.rank = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
		b.rank:SetPoint("BOTTOMLEFT", b, "BOTTOMRIGHT", 2, 0)
		b:SetScript("OnEnter", function (self)
			local t = self.entry
			if not t then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink("spell:" .. t.talent.ranks[math.max(1, t.rank)])
			GameTooltip:AddLine("Rank " .. t.rank .. "/" .. #t.talent.ranks, 1, 1, 1)
			if self.needs then GameTooltip:AddLine("Needs " .. self.needs, 0.7, 0.7, 0.7) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end)

	-- Looks, under the model: who has it, and where to tame it
	local detail = J.CreateScrollArea(right)
	detail:SetPoint("TOPLEFT", model, "BOTTOMLEFT", 4, -6)
	detail:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -28, 8)
	local dc = detail.content
	local texts = J.CreatePool(function ()
		local fs = dc:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetJustifyH("LEFT")
		return fs
	end)
	local maps = J.CreatePool(function ()
		local b = J.CreateButton(dc, "Map", 44, 18)
		b:SetScript("OnClick", function (self)
			J.Request("STBM", { tostring(self.look), tostring(self.index) }, function (result)
				local ok = result and tostring(result.meta[2]) == "ok"
				J.Print(ok and text(result.meta[3]) or "that place isn't on any map the Journal knows.")
			end)
		end)
		return b
	end)

	-----------------------------------------
	-- drawing

	local function groupOf(id)
		for _, h in ipairs(HOMES) do if h.key == id then return function (p) return h.homes[p.home] end end end
		local f = tonumber(id:match("^f(%d+)$"))
		if f then return function (p) return p.family == f end end
		return function () return true end
	end

	renderRail = function (reveal)
		local tree = {}
		if db.view == "mine" then
			local pets = mine and mine.pets or {}
			local function count(test) local n = 0 for _, p in ipairs(pets) do if test(p) then n = n + 1 end end return n end
			table.insert(tree, { id = "all", name = "All Pets", icon = "Interface\\Icons\\Ability_Hunter_BeastSoothe", note = tostring(#pets) })
			for _, h in ipairs(HOMES) do
				local n = count(groupOf(h.key))
				table.insert(tree, { id = h.key, name = h.name, icon = h.icon, note = h.key == "slots" and (n .. "/" .. (mine and mine.slots or 0)) or tostring(n) })
			end
			local seen, families = {}, {}
			for _, p in ipairs(pets) do if not seen[p.family] then seen[p.family] = true table.insert(families, p.family) end end
			table.sort(families, function (a, b) return family(a).name < family(b).name end)
			for _, f in ipairs(families) do table.insert(tree, { id = "f" .. f, name = family(f).name, icon = family(f).icon, note = tostring(count(groupOf("f" .. f))) }) end
			local known = false
			for _, c in ipairs(tree) do if c.id == state.group then known = true end end
			if not known then state.group = "all" end
			rail:Set(tree, state.group, reveal)
			return
		end
		local view = J.ViewFor(KEY)
		local done, total = countLooks(view)
		table.insert(tree, { id = "all", name = "All Looks", icon = "Interface\\Icons\\Ability_Hunter_BeastSoothe", done = done, total = total })
		local last
		for _, e in ipairs(looks and looks.list or {}) do
			if e.family ~= last then
				last = e.family
				local d, t = countLooks(view, last)
				local f = family(last)
				if t > 0 then table.insert(tree, { id = "f" .. last, name = f.name, icon = f.icon, done = d, total = t, tip = f.tree and J.PET_TALENTS[f.tree].name or nil }) end
			end
		end
		rail:Set(tree, state.family and ("f" .. state.family) or "all", reveal)
	end

	local function buildRows()
		local out = {}
		if db.view == "mine" then
			local test, last = groupOf(state.group), nil
			for _, p in ipairs(mine and mine.pets or {}) do
				if test(p) then
					for _, h in ipairs(HOMES) do
						if h.homes[p.home] and last ~= h then
							last = h
							table.insert(out, { head = h.key == "slots" and ("Stable Slots (" .. #slotted() .. "/" .. mine.slots .. ")") or h.name })
						end
					end
					table.insert(out, { pet = p })
				end
			end
			return out
		end
		local list, last = {}, nil
		for _, e in ipairs(looks and looks.list or {}) do if not state.family or e.family == state.family then table.insert(list, e) end end
		for _, e in ipairs(J.FilterEntries(list, KEY, nil, J.ViewFor(KEY))) do
			if e.family ~= last then
				last = e.family
				local d, t = countLooks(J.ViewFor(KEY), last)
				table.insert(out, { head = family(last).name .. " (" .. d .. "/" .. t .. ")" })
			end
			table.insert(out, { look = e })
		end
		return out
	end

	local function drawList()
		local offset = FauxScrollFrame_GetOffset(scroll)
		local count = J.FitRows(rows, middle, ROW, makeRow, function () renderList() end)
		local view = J.ViewFor(KEY)
		for i = 1, count do
			local b = rows[i]
			local r = state.rows[offset + i]
			b.row = r
			setShown(b, r ~= nil)
			if r then
				setShown(b.icon, not r.head)
				b.icon:SetDesaturated(false)
				b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
				b.side:SetText("")
				b.label:SetPoint("LEFT", b, "LEFT", r.head and 4 or 26, 0)
				if r.head then
					b.label:SetText(r.head)
					b.label:SetTextColor(1, 0.82, 0)
				elseif r.pet then
					local p = r.pet
					local cannot = p.exotic and not mine.exotic
					b.icon:SetTexture(family(p.family).icon)
					b.icon:SetDesaturated(cannot)
					b.label:SetText(p.name)
					b.label:SetTextColor(cannot and 0.6 or 1, cannot and 0.6 or 1, cannot and 0.6 or 1)
					b.side:SetText(family(p.family).name .. " " .. p.level)
				else
					local e = r.look
					local got = collected(e, view)
					b.icon:SetTexture(got and "Interface\\RaidFrame\\ReadyCheck-Ready" or family(e.family).icon)
					b.icon:SetTexCoord(got and 0 or 0.07, got and 1 or 0.93, got and 0 or 0.07, got and 1 or 0.93)
					b.icon:SetDesaturated(not got)
					b.label:SetText(e.name)
					if got then b.label:SetTextColor(0.4, 1, 0.4) else b.label:SetTextColor(0.8, 0.8, 0.8) end
				end
				J.SetLocked(b, r.look and J.StageLocked(r.look.era) and not collected(r.look, view) or r.pet and r.pet.exotic and not mine.exotic or false, { size = 12, point = { "CENTER", b.icon, "BOTTOMRIGHT", -2, 4 } })
				setShown(b.selectedBg, r.pet ~= nil and r.pet == state.pet or r.look ~= nil and r.look == state.look)
			end
		end
		FauxScrollFrame_Update(scroll, #state.rows, count, ROW)
		local message
		if db.view == "mine" then
			if not mine then message = "Loading..."
			elseif not mine.hunter then message = "Only hunters have a stable. The looks your account's hunters have collected are under Looks."
			elseif #state.rows == 0 then message = "No pets here." end
		elseif not looks then message = "Loading..."
		elseif #state.rows == 0 then message = #looks.list > 0 and "Nothing here matches the filter or the view." or "The server sent no looks." end
		empty:SetText(message or "")
		setShown(empty, message ~= nil)
	end

	renderList = function (top)
		if top then
			FauxScrollFrame_SetOffset(scroll, 0)
			local bar = _G[scrollName .. "ScrollBar"]
			if bar then bar:SetValue(0) end
		end
		state.rows = buildRows()
		drawList()
	end
	scroll:SetScript("OnVerticalScroll", function (self, offset) FauxScrollFrame_OnVerticalScroll(self, offset, ROW, drawList) end)

	local function drawPet(p)
		local f = family(p.family)
		local list, points, tree = talentsOf(p)
		title:SetText(p.name)
		local parts = { f.name, "level " .. p.level }
		if tree then table.insert(parts, tree) end
		local look = looks and looks.byId[p.look]
		if look then table.insert(parts, look.name) end
		if p.stored > 0 then table.insert(parts, "stored " .. J.FormatDate(p.stored)) end
		info:SetText(table.concat(parts, "  |cff808080-|r  "))
		J.ShowCreature(model, p.creature, false)

		local stored = p.home == "J"
		local why = mine.why
		if state.busy then why = "Moving..." end
		local out, slots = outside(), slotted()
		setShown(store, not stored)
		setShown(take, stored)
		setShown(toSlot, stored)
		setShown(swap, stored)
		local able = why == nil
		local noBeast = p.exotic and not mine.exotic
		J.SetEnabled(store, able)
		J.SetEnabled(take, able and not noBeast)
		take:SetText(out and "Swap With Mine" or "Take Out")
		J.SetEnabled(toSlot, able and #slots < mine.slots)
		J.SetEnabled(swap, able and (out ~= nil or #slots > 0))
		local said = state.note
		if why then note:SetText(why) note:SetTextColor(1, 0.82, 0)
		elseif said then note:SetText(said.text) note:SetTextColor(said.ok and 0.4 or 1, said.ok and 1 or 0.4, 0.3)
		elseif stored and noBeast then note:SetText("Exotic: it needs the Beast Mastery talent to come with you. It can wait in a stable slot.") note:SetTextColor(0.8, 0.8, 0.8)
		else note:SetText("") end

		spent:SetText(tree and (tree .. " Talents: " .. points .. (points == 1 and " point" or " points") .. " spent") or "No talents")
		local byId = {}
		for _, t in ipairs(list or {}) do byId[t.talent.id] = t end
		for _, t in ipairs(list or {}) do
			local b = talents:Get()
			b.entry = t
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", moves, "TOPLEFT", 40 + t.talent.col * (TALENT + TALENT_STEP), -74 - t.talent.row * TALENT_ROW)
			local _, _, icon = GetSpellInfo(t.talent.ranks[math.max(1, t.rank)])
			b.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			b.icon:SetDesaturated(t.rank == 0)
			b.icon:SetAlpha(t.rank == 0 and 0.5 or 1)
			b.rank:SetText(t.rank .. "/" .. #t.talent.ranks)
			if t.rank == 0 then b.rank:SetTextColor(0.5, 0.5, 0.5) elseif t.rank == #t.talent.ranks then b.rank:SetTextColor(1, 0.82, 0) else b.rank:SetTextColor(0.1, 1, 0.1) end
			local needs = t.talent.needs and byId[t.talent.needs]
			b.needs = needs and GetSpellInfo(needs.talent.ranks[1]) or nil
		end
	end

	local function drawLook(e)
		local view = J.ViewFor(KEY)
		title:SetText(e.name)
		info:SetText(family(e.family).name .. (e.exotic and "  |cff808080-|r  exotic, needs Beast Mastery" or ""))
		J.ShowCreature(model, e.creature, J.StageLocked(e.era) and not collected(e, view))
		local width = math.max(200, dc:GetWidth() - 4)
		local y = 0
		local function line(value, r, g, b, font, x)
			local fs = texts:Get()
			fs:SetFontObject(_G[font or "GameFontHighlightSmall"])
			fs:SetWidth(width - (x or 0))
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", dc, "TOPLEFT", x or 0, -y)
			fs:SetText(value)
			fs:SetTextColor(r or 1, g or 1, b or 1)
			return fs:GetStringHeight()
		end
		if #e.owners > 0 then
			y = y + line("Collected", 0.4, 1, 0.4, "GameFontNormal") + 3
			for _, o in ipairs(e.owners) do y = y + line(o.pet .. ", " .. o.name .. "'s") + 2 end
		else
			y = y + line("Not collected yet", 1, 0.4, 0.4, "GameFontNormal") + 3
		end
		if J.StageLocked(e.era) then y = y + line(J.LockLine(e.era), 1, 0.4, 0.3) + 2 end
		y = y + 8
		y = y + line("Where to tame it", 1, 0.82, 0, "GameFontNormal") + 4
		if not state.where then
			y = y + line("Loading...", 0.6, 0.6, 0.6)
		elseif #state.where == 0 then
			y = y + line("No beast with this look stands anywhere in the world.", 0.6, 0.6, 0.6)
		end
		for _, w in ipairs(state.where or {}) do
			local b = maps:Get()
			b.look, b.index = e.id, w.index
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", dc, "TOPLEFT", 0, -y)
			setShown(b, not w.inside)
			local level = w.low == w.high and w.low or (w.low .. "-" .. w.high)
			local rank = (w.rank == 1 or w.rank == 2) and " elite" or ""
			local rare = (w.rank == 2 or w.rank == 4) and " rare" or ""
			local locked = J.StageLocked(w.era)
			y = y - 3
			local h = line(w.name .. "  |cff808080" .. level .. rare .. rank .. "|r  " .. w.place .. (locked and "  |cffff6655(stage " .. w.era .. ")|r" or ""), 0.9, 0.9, 0.9, nil, 50)
			y = y + 3 + math.max(20, h + 6)
		end
		detail:SetContentHeight(y + 10)
	end

	renderDetail = function ()
		talents:Reset()
		texts:Reset()
		maps:Reset()
		local pet = db.view == "mine" and state.pet or nil
		local look = db.view == "looks" and state.look or nil
		setShown(moves, pet ~= nil)
		setShown(detail, look ~= nil)
		setShown(model, pet ~= nil or look ~= nil)
		if pet then drawPet(pet) return end
		if look then drawLook(look) return end
		J.ShowCreature(model, nil)
		title:SetText("")
		info:SetText("")
	end

	choose = function (row)
		if row.pet then
			state.pet, state.note = row.pet, nil
		else
			local e = row.look
			state.look, state.where = e, nil
			J.Request("STBW", { tostring(e.id) }, function (result)
				if state.look ~= e then return end
				state.where = {}
				for _, r in ipairs(result and result.rows or {}) do
					if r[1] == "C" then
						local place = text(r[9])
						table.insert(state.where, { index = num(r[2]), creature = num(r[3]), low = num(r[4]), high = num(r[5]), rank = num(r[6]), era = num(r[7]), name = text(r[8]), place = place, inside = num(r[10]) == 1 })
					end
				end
				renderDetail()
			end)
		end
		drawList()
		renderDetail()
	end

	-- The first pet or look of the list, when none is picked.
	local function pickFirst()
		if db.view == "mine" and state.pet or db.view == "looks" and state.look then return end
		for _, r in ipairs(state.rows) do if not r.head then choose(r) return end end
	end

	renderAll = function ()
		if not J.serverReady then
			body:Hide()
			status:SetText("Waiting for the server...")
			status:Show()
			return
		end
		status:Hide()
		body:Show()
		tabMine:SetText((db.view == "mine" and "|cffffffff" or "|cffb0b0b0") .. "My Stable|r")
		tabLooks:SetText((db.view == "looks" and "|cffffffff" or "|cffb0b0b0") .. "Looks|r")
		if looks then report() end
		renderRail(true)
		renderList(true)
		pickFirst()
		renderDetail()
	end

	-- Asks for both lists again. keep: only the pets moved, the page stays where it is.
	refresh = function (keep)
		loadMine(function (m)
			if not m then return end
			state.pet = state.pet and m.byNumber[state.pet.number] or nil
			if db.view == "mine" and panel:IsVisible() then
				renderRail()
				renderList(not keep)
				pickFirst()
				renderDetail()
			end
		end)
		loadLooks(function (l)
			if not l then return end
			state.look = state.look and l.byId[state.look.id] or nil
			report()
			if db.view == "looks" and panel:IsVisible() then
				renderRail()
				renderList(not keep)
				pickFirst()
			end
			if panel:IsVisible() then renderDetail() end
		end)
	end

	function panel.Render()
		state.note = nil
		renderAll()
		if J.serverReady then refresh(true) end
	end

	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("MASTER_VIEW", function () if panel:IsVisible() then renderAll() end end)
	J.On("FILTER_CHANGED", function (scope) if scope == KEY and panel:IsVisible() then renderList(true) end end)
	J.On("CACHE_RESET", function ()
		mine, looks = nil, nil
		state.pet, state.look, state.where = nil, nil, nil
	end)

	-- A pet called, tamed, or dismissed while the page is open, and the stock stable opened or closed (its moves, and coming to or leaving a stable master).
	local events = CreateFrame("Frame", nil, panel)
	events:RegisterEvent("UNIT_PET")
	events:RegisterEvent("PET_STABLE_SHOW")
	events:RegisterEvent("PET_STABLE_UPDATE")
	events:RegisterEvent("PET_STABLE_CLOSED")
	events:SetScript("OnEvent", function (_, event, unit)
		if event == "UNIT_PET" and unit ~= "player" then return end
		J.Debounce("stable", 1, function () if panel:IsVisible() and J.serverReady and not state.busy then refresh(true) end end)
	end)

	J.RegisterPlace(KEY, {
		get = function ()
			local picked = db.view == "mine" and state.pet or db.view == "looks" and state.look or nil
			return { view = db.view, group = state.group, family = state.family, id = picked and (picked.number or picked.id) or nil, name = picked and picked.name or nil }
		end,
		set = function (p)
			db.view, state.group, state.family = p.view, p.group, p.family
			if p.view == "mine" then state.pet = mine and mine.byNumber[p.id] or nil else state.look = looks and looks.byId[p.id] or nil end
			J.UpdateFilterButton()
			renderAll()
			if p.view == "looks" and state.look then choose({ look = state.look }) end
		end,
	})

	renderAll()
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\Ability_Hunter_BeastTaming",
	build = build,
	onShow = function (p) if p.Render then p.Render() end end,
})

-- The stock stable window keeps working for its own slots, and has a button that opens this page.
local stock = CreateFrame("Frame")
stock:RegisterEvent("PET_STABLE_SHOW")
stock:SetScript("OnEvent", function (self)
	if self.button or not PetStableFrame then return end
	self.button = J.CreateButton(PetStableFrame, "Journal", 70, 20)
	self.button:SetPoint("TOPRIGHT", PetStableFrame, "TOPRIGHT", -46, -46)
	self.button:SetFrameLevel(PetStableFrame:GetFrameLevel() + 5)
	self.button:SetScript("OnClick", function ()
		if J.view.section == KEY and J.frame and J.frame:IsShown() then return end
		if JournalCharDB.tofuStable then JournalCharDB.tofuStable.view = "mine" end
		Journal.OpenTab(KEY)
	end)
	J.SetTooltip(self.button, "Every pet you have, in the Journal: any number of them, their talents, and the looks you collected.")
end)
