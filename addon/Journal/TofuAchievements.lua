-- Tofu Worldview fork: the Achievements sub-tab of Accomplishments (claude/cj/achievements.md): the stock achievement window's categories and plates, for the account, this character's faction on it, or this character, with a detail panel at the right. Shared parts: TofuAccomplish.lua. Server prefix ACH (src/JournalTofuAchievements.cpp, src/JournalTofuProgress.cpp).
--
-- More than the stock window: every achievement the server has (both factions', Feats of Strength not yet earned, every step of a series, retail's and the Tofu challenges'), who on the account earned each one first, how far the account is, what counts toward it and where, and where it was made. A series is one plate that opens to its steps. Feats of Strength have subsections.

local J = Journal
local A = J.Accomplish

local KEY = "achievements"
local SUMMARY = "summary"
local FEATS = 81
local SEARCH_LIMIT = 200 -- plates shown for a search
local VIEW_BIT = { C = 1, A = 2, H = 4, E = 8 } -- the done mask of ACHC and ACHL

-- Feats of Strength by the server's section letter (SectionOf in src/JournalTofuAchievements.cpp).
local SECTIONS = {
	{ id = "L", name = "Legendary Items" },
	{ id = "M", name = "Rare Mounts" },
	{ id = "P", name = "Promotions", tip = "Collector's Editions, BlizzCon, recruit-a-friend, and other promotions." },
	{ id = "V", name = "Vintage Gifts", tip = "Holiday gifts of a single year." },
	{ id = "H", name = "Honor Ranks" },
	{ id = "G", name = "Arena Seasons" },
	{ id = "F", name = "Realm Firsts", parts = { { "1", "Level 80" }, { "2", "Level 80 by Class" }, { "3", "Level 80 by Race" }, { "4", "Professions" }, { "5", "Raids and Reputation" } } },
	{ id = "O", name = "Relics of the Past", tip = "What the world left behind as it moved on." },
	{ id = "D", name = "Dedication" },
	{ id = "C", name = "Challenge Runs" },
	{ id = "X", name = "Other Feats" },
}

local function sectionOf(e)
	if tonumber(e.section) then return "feat:F" end
	return "feat:" .. ((e.section or "-") == "-" and "X" or e.section)
end

local function originOf(e)
	if e.id >= 60000 then return "Tofu Worldview's challenges" end
	if e.id >= 9300 and e.id <= 9799 then return "mod-retail-achievements (from later versions of the game)" end
	if e.id >= 9200 and e.id < 9300 then return "mod-retail-pets (from later versions of the game)" end
	return "Stock, Wrath of the Lich King 3.3.5a"
end

-- What to do for each criterion of an achievement: { [criterion id] = row, ordered = { row } }.
local function loadHowTo(id, done)
	J.Request("ACHW", { tostring(id) }, function (result)
		local out = { ordered = {} }
		for _, r in ipairs(result and result.rows or {}) do
			local row = {
				criterion = tonumber(r[1]) or 0, type = tonumber(r[2]) or 0, kind = tostring(r[3] or "-"), id = tonumber(r[4]) or 0, count = tonumber(r[5]) or 0, pin = tonumber(r[6]) == 1,
				name = J.Unescape(tostring(r[7] or "-")), where = J.Unescape(tostring(r[8] or "-")), conditions = J.Unescape(tostring(r[9] or "-")),
			}
			out[row.criterion] = row
			table.insert(out.ordered, row)
		end
		done(out)
	end)
end

-- Each criterion by view: { [criterion id] = { mask, C, A, H, E } }.
local function loadCriteria(id, done)
	J.Request("ACHC", { tostring(id) }, function (result)
		local out = {}
		for _, r in ipairs(result and result.rows or {}) do
			out[tonumber(r[1]) or 0] = { mask = tonumber(r[2]) or 0, C = tonumber(r[3]) or 0, A = tonumber(r[4]) or 0, H = tonumber(r[5]) or 0, E = tonumber(r[6]) or 0 }
		end
		done(out)
	end)
end

-- What counts toward a criterion that only gives a number: { total, { kind, id, mask, faction, name } }.
local function loadEligible(id, done)
	J.Request("ACHL", { tostring(id) }, function (result)
		local out = { total = tonumber(result and result.meta[3]) or 0 }
		for _, r in ipairs(result and result.rows or {}) do
			table.insert(out, { kind = tostring(r[1]), id = tonumber(r[2]) or 0, mask = tonumber(r[3]) or 0, faction = tostring(r[4] or "-"), name = J.Unescape(tostring(r[5] or "-")) })
		end
		done(out)
	end)
end

local function pin(criterion)
	J.Request("ACHM", { tostring(criterion) }, function (result)
		local meta = result and result.meta or {}
		if meta[1] == "ok" then
			J.Print(J.Unescape(meta[2] or "") .. ". Flagged on your map.")
		else
			J.Print("that can't be flagged on the map.")
		end
	end)
end

-- The kinds of criterion ACHL lists: a zone's quests (11), and the spells of a skill line (75, 112) other than mounts and pets, which have their own tabs.
local MOUNTS, PETS = 777, 778
local function listKind(how)
	local first = how and #how.ordered == 1 and how.ordered[1]
	if not first then return nil end
	if first.type == 11 then return "quests" end
	if first.type == 75 or first.type == 112 then return first.id == MOUNTS and "mounts" or first.id == PETS and "pets" or "recipes" end
	return nil
end

local wanted -- an achievement Journal.OpenAchievement asked for before the list was loaded

local function build(panel)
	local db = JournalCharDB.tofuAchievements or {}
	JournalCharDB.tofuAchievements = db
	local state = { howTo = {}, criteria = {}, eligible = {}, openSeries = {}, selected = nil, all = false }

	local page = A.CreatePage(panel)
	local body = page.body
	local render, open, choose, drawDetail

	local bar = A.CreateTopBar(body, KEY, function () render() end)
	local cats = J.FilterCategories()
	local filter = J.CreateDropdown(bar, 90, function () return J.FilterMenuItems(KEY, cats, function () render() end) end)
	filter:SetText("Filter")
	filter:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -4, -3)
	local search = A.CreateSearch(bar, function () if panel:IsVisible() then render() end end)
	search:SetPoint("RIGHT", filter, "LEFT", -10, 0)

	local shield = bar:CreateTexture(nil, "ARTWORK")
	shield:SetTexture("Interface\\AchievementFrame\\UI-Achievement-TinyShield")
	shield:SetTexCoord(0, 0.625, 0, 0.625)
	shield:SetSize(20, 20)
	shield:SetPoint("RIGHT", search, "LEFT", -14, -1)
	local points = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	points:SetPoint("RIGHT", shield, "LEFT", -3, 1)
	local pointsHover = CreateFrame("Frame", nil, bar)
	pointsHover:SetPoint("TOPLEFT", points, "TOPLEFT", -4, 4)
	pointsHover:SetPoint("BOTTOMRIGHT", shield, "BOTTOMRIGHT", 0, 0)
	pointsHover:EnableMouse(true)
	J.SetTooltip(pointsHover, function (tip)
		tip:AddLine("Achievement points")
		tip:AddLine("Each achievement counts once, however many of your characters have it.", 1, 1, 1, true)
		tip:AddLine("This character: " .. J.Number(state.ownPoints or 0), 0.7, 0.7, 0.7)
	end)

	local rail = A.CreateRail(body, function (id) choose(id) end)
	local detail = A.CreateDetail(body)
	local stage = A.CreateStage(body, rail, A.DETAIL_WIDTH + 4)
	local list = A.CreateList(stage, { cell = A.CELL, header = A.HEADER, bars = A.BARS, note = A.NOTE })

	-----------------------------------------
	-- one achievement as a plate

	local function tagOf(e)
		if e.faction then return e.faction == "H" and "|cffff5555Horde|r" or "|cff6699ffAlliance|r" end
		return ""
	end

	local function completedText(e, view)
		local when = A.DateIn(e, view)
		local first = view ~= "C" and ((view == "E" and e.first) or (e.by and e.by[view])) or nil
		return "Completed" .. (when and (" " .. when) or "") .. (first and first.name and (" by " .. first.name) or "")
	end

	local function amountOf(e, view)
		local have, need, kind = A.AmountIn(e, view)
		if not have then return nil end
		return { have = have, need = need, text = A.AmountText(have, kind) .. " / " .. A.AmountText(need, kind) }
	end

	local function select_(id)
		PlaySound("igMainMenuOptionCheckBoxOn")
		state.selected, state.all = id, false
		render(true)
		drawDetail()
	end

	local function link(id)
		local ok, text = pcall(GetAchievementLink, id)
		if ok and text then ChatEdit_InsertLink(text) end
	end

	local function spec(e, view)
		local inf = A.Info(e.id)
		local done = J.DoneIn(e, view)
		local locked = J.StageLocked(e.era)
		return {
			name = inf.name, description = inf.description, icon = inf.icon, points = inf.points, done = done, tag = tagOf(e), locked = locked,
			completed = done and completedText(e, view), amount = amountOf(e, view), note = locked and ("|cffff5555Opens at progression stage " .. e.era .. "|r") or nil,
			selected = state.selected == e.id,
			click = function () if IsModifiedClick("CHATLINK") then link(e.id) else select_(e.id) end end,
		}
	end

	local function cellItem(e, view, indent)
		return { kind = "cell", id = e.id, spec = spec(e, view), height = 64, gap = 2, indent = indent }
	end

	-- A series: the step the view is on (the first not done, else the last), a pip per step, and the points so far.
	local function seriesItem(root, steps, view)
		local current, pips, sum, done = nil, {}, 0, 0
		for _, e in ipairs(steps) do
			local d = J.DoneIn(e, view)
			table.insert(pips, d)
			if d then sum, done = sum + A.Info(e.id).points, done + 1 end
			if not d and not current then current = e end
		end
		current = current or steps[#steps]
		local s = spec(current, view)
		s.pips, s.points = pips, sum > 0 and sum or s.points
		s.tag = done .. " of " .. #steps
		s.series = { open = state.openSeries[root] }
		s.selected = false
		for _, e in ipairs(steps) do if state.selected == e.id and not state.openSeries[root] then s.selected = true end end
		s.click = function ()
			if IsModifiedClick("CHATLINK") then link(current.id) return end
			state.openSeries[root] = not state.openSeries[root] or nil
			select_(current.id)
		end
		return { kind = "cell", id = current.id, root = root, spec = s, height = 78, gap = 2 }
	end

	-- The plates of a category: series in one place, everything else on its own.
	local function cellItems(entries, shown, view, items)
		local steps, seen = {}, {}
		for _, e in ipairs(entries) do
			local s = A.series[e.id]
			if s then steps[s.root] = {} end
		end
		for root, out in pairs(steps) do
			local member = {}
			for _, e in ipairs(entries) do member[e.id] = true end
			for _, e in ipairs(A.series[root].list) do if member[e.id] then table.insert(out, e) end end
		end
		for _, e in ipairs(entries) do
			local s = A.series[e.id]
			if not s or #steps[s.root] < 2 then
				if shown[e.id] then table.insert(items, cellItem(e, view)) end
			elseif not seen[s.root] then
				seen[s.root] = true
				local any = false
				for _, step in ipairs(steps[s.root]) do any = any or shown[step.id] end
				if any then
					table.insert(items, seriesItem(s.root, steps[s.root], view))
					if state.openSeries[s.root] then for _, step in ipairs(steps[s.root]) do table.insert(items, cellItem(step, view, 18)) end end
				end
			end
		end
	end

	-----------------------------------------
	-- the detail panel

	local function whereOf(h)
		local parts = {}
		if h.where ~= "" then table.insert(parts, h.where) end
		if h.conditions ~= "" then table.insert(parts, h.conditions) end
		return table.concat(parts, ". ")
	end

	-- A criterion's row; how: with where to do it and what a click does.
	local function criterionBlock(text, done, sub, h, how)
		local b = { kind = "row", text = text, done = done, sub = sub }
		if not how or not h then return b end
		local where = whereOf(h)
		if where ~= "" then b.sub = (sub and (sub .. "\n") or "") .. where end
		if h.kind == "I" then b.item = h.id end
		if h.pin then
			b.tip = "Click to flag it on your map."
			b.click = function () pin(h.criterion) end
		elseif h.kind == "A" and A.byId[h.id] then
			b.tip = "Click to open this achievement."
			b.click = function () open(h.id) end
		elseif h.kind == "Q" and Journal.OpenQuest then
			b.tip = "Click to open this quest."
			b.click = function () Journal.OpenQuest(h.id) end
		end
		return b
	end

	-- One row per server criterion, by name, for "any of these count" lists and for achievements the client has no criteria of.
	local function serverRows(e, view, blocks)
		local how, criteria = state.howTo[e.id], state.criteria[e.id] or {}
		local rows = {}
		for _, h in ipairs(how.ordered) do
			local c = criteria[h.criterion]
			local done = c and bit.band(c.mask, VIEW_BIT[view]) ~= 0 or false
			table.insert(rows, criterionBlock(h.name ~= "" and h.name or "Criterion", done, nil, h, true))
		end
		table.sort(rows, function (a, b)
			if a.done ~= b.done then return a.done end
			return a.text < b.text
		end)
		for _, r in ipairs(rows) do table.insert(blocks, r) end
	end

	local function eligibleRows(e, view, blocks)
		local found = state.eligible[e.id]
		if not found then table.insert(blocks, { kind = "text", text = "Loading...", color = { 0.6, 0.6, 0.6 } }) return end
		local bit_ = VIEW_BIT[view]
		for pass = 1, 2 do
			for _, x in ipairs(found) do
				local done = bit.band(x.mask, bit_) ~= 0
				if done == (pass == 1) then
					local quest = x.kind == "Q" and Journal.OpenQuest
					table.insert(blocks, { kind = "row", text = x.name, done = done, sub = x.faction == "H" and "Horde" or x.faction == "A" and "Alliance" or nil,
						tip = quest and "Click to open this quest." or nil, click = quest and function () Journal.OpenQuest(x.id) end or nil })
				end
			end
		end
		if found.total > #found then table.insert(blocks, { kind = "text", text = (found.total - #found) .. " more.", color = { 0.6, 0.6, 0.6 } }) end
	end

	local function criteriaBlocks(e, view, blocks)
		local how, criteria = state.howTo[e.id], state.criteria[e.id]
		local have, need, kind, of = A.AmountIn(e, view)
		local own = A.Criteria(e.id)
		local anyOf = have and of > need -- "Equip 10 unique tabards": more things count than it asks for
		table.insert(blocks, { kind = "title", text = "Criteria" })
		if have then
			-- The one bar of the stock window.
			local label = #own == 1 and own[1].description or anyOf and ("Any " .. need .. " of " .. of) or nil
			if label and label ~= "" then table.insert(blocks, { kind = "text", text = label }) end
			table.insert(blocks, { kind = "bar", have = have, need = need, text = A.AmountText(have, kind) .. " / " .. A.AmountText(need, kind) })
		end
		local lines = not anyOf and not (have and #own <= 1) and #own > 0
		if lines then
			for _, c in ipairs(own) do
				local server = criteria and c.id and criteria[c.id]
				local done = view == "C" and c.completed or server and bit.band(server.mask, VIEW_BIT[view]) ~= 0 or false
				local sub
				if not done and (c.required or 0) > 1 then
					sub = view == "C" and (c.quantityString or (c.quantity .. " / " .. c.required)) or server and (J.Number(server[view]) .. " / " .. J.Number(c.required)) or nil
				end
				table.insert(blocks, criterionBlock(c.description ~= "" and c.description or "Criterion", done, sub, how and c.id and how[c.id], state.all))
			end
		elseif not have and not anyOf then
			if not how then
				table.insert(blocks, { kind = "text", text = "Loading...", color = { 0.6, 0.6, 0.6 } })
			elseif #how.ordered == 0 then
				table.insert(blocks, { kind = "text", text = "Earned by a script, a module, or a GM: no criteria to track.", color = { 0.7, 0.7, 0.7 } })
			elseif #own == 0 then
				serverRows(e, view, blocks)
			end
		end
		if not how or #how.ordered == 0 then return end

		-- What the stock window leaves out: every thing that counts, or how and where to do each one.
		local list_ = listKind(how)
		if list_ == "mounts" or list_ == "pets" then
			table.insert(blocks, { kind = "button", text = "Open " .. (list_ == "mounts" and "Mounts" or "Pets"), click = function () J.OpenSection(list_, true) end })
			return
		end
		local helps = false
		for _, h in ipairs(how.ordered) do helps = helps or whereOf(h) ~= "" or h.pin or h.kind == "A" or h.kind == "Q" or h.kind == "I" end
		if not list_ and (not (anyOf or helps) or #own == 0 and not have) then return end
		local label = list_ == "quests" and "Show every quest that counts" or list_ == "recipes" and "Show every recipe that counts" or anyOf and ("Show all " .. of .. " that count") or "Show how and where"
		table.insert(blocks, { kind = "button", text = state.all and "Show less" or label, click = function ()
			state.all = not state.all
			if state.all and list_ and not state.eligible[e.id] then
				loadEligible(e.id, function (found)
					state.eligible[e.id] = found
					if state.selected == e.id and panel:IsVisible() then drawDetail(true) end
				end)
			end
			drawDetail(true)
		end })
		if not state.all then return end
		if list_ then eligibleRows(e, view, blocks)
		elseif anyOf or not lines then serverRows(e, view, blocks) end
	end

	drawDetail = function (keepScroll)
		local e = state.selected and A.byId and A.byId[state.selected]
		if not e then
			detail:Show({ { kind = "text", text = "Pick an achievement to see what it asks for.", color = { 0.6, 0.6, 0.6 } } })
			return
		end
		local view = bar.view()
		local inf = A.Info(e.id)
		local done = J.DoneIn(e, view)
		local blocks = { { kind = "head", name = inf.name, icon = inf.icon, done = done }, { kind = "text", text = inf.description, font = GameFontHighlight } }
		if done then
			table.insert(blocks, { kind = "text", text = completedText(e, view), color = { 0.4, 1, 0.4 } })
		else
			table.insert(blocks, { kind = "text", text = "Not completed", color = { 0.7, 0.7, 0.7 } })
		end
		if view == "E" and e.by and e.by.A and e.by.H then
			table.insert(blocks, { kind = "text", text = "Alliance: " .. (e.by.A.name or "yes") .. ". Horde: " .. (e.by.H.name or "yes") .. ".", color = { 0.7, 0.7, 0.7 } })
		end
		if J.StageLocked(e.era) then table.insert(blocks, { kind = "text", text = J.LockLine(e.era), color = J.LOCK_LINE_COLOR }) end
		local facts = {}
		if inf.points > 0 then table.insert(facts, inf.points .. " points") end
		if e.faction then table.insert(facts, (e.faction == "H" and "Horde" or "Alliance") .. " only") end
		if A.Has(e.flags, A.FLAG_REALM_FIRST) then table.insert(facts, "Realm First") end
		if #facts > 0 then table.insert(blocks, { kind = "text", text = table.concat(facts, ", "), color = { 0.8, 0.8, 0.8 } }) end
		if inf.reward ~= "" then table.insert(blocks, { kind = "text", text = inf.reward, color = { 1, 0.82, 0 } }) end

		-- This character behind the account. A challenge run and a Realm First belong to the character that did them.
		local amount = A.amounts[e.id]
		if view ~= "C" and not J.OtherFaction(e) and e.id < 60000 and not A.Has(e.flags, A.FLAG_REALM_FIRST) then
			if e.first and not e.doneHere then
				table.insert(blocks, { kind = "text", text = "Out of sync: your account has this, this character does not.", color = { 1, 0.6, 0.2 } })
			elseif amount and not e.doneHere and amount.E > amount.C then
				table.insert(blocks, { kind = "text", text = "Out of sync: your account is at " .. A.AmountText(amount.E, amount.kind) .. ", this character at " .. A.AmountText(amount.C, amount.kind) .. ".", color = { 1, 0.6, 0.2 } })
			end
			if amount and not e.first and amount.E >= amount.need then
				table.insert(blocks, { kind = "text", text = "Together your characters have enough. It completes when one of them reaches it.", color = { 1, 0.82, 0 } })
			end
		end

		criteriaBlocks(e, view, blocks)

		local s = A.series[e.id]
		if s then
			table.insert(blocks, { kind = "title", text = "Series" })
			for _, step in ipairs(s.list) do
				if select(2, J.CountIn(step, view)) > 0 then
					table.insert(blocks, { kind = "row", text = (step == e and "|cffffd200" or "") .. A.Info(step.id).name .. (step == e and "|r" or ""), done = J.DoneIn(step, view), sub = step.faction and (step.faction == "H" and "Horde" or "Alliance") or nil,
						click = step ~= e and function () select_(step.id) end or nil })
				end
			end
		end
		table.insert(blocks, { kind = "title", text = "Origin" })
		table.insert(blocks, { kind = "text", text = originOf(e), color = { 0.7, 0.7, 0.7 } })
		detail:Show(blocks, keepScroll)

		-- Both are asked once; how-to again after a zone change.
		local id = e.id
		if not state.howTo[id] and state.asking ~= id then
			state.asking = id
			loadHowTo(id, function (how)
				state.asking = nil
				state.howTo[id] = how
				loadCriteria(id, function (criteria)
					state.criteria[id] = criteria
					if state.selected == id and panel:IsVisible() then drawDetail(true) end
				end)
				if state.selected == id and panel:IsVisible() then drawDetail(true) end
			end)
		end
	end

	-----------------------------------------
	-- the summary page: the latest earned, then a bar per category

	local function summaryItems(view, top)
		local items = {}
		local dated = {}
		for _, e in ipairs(A.entries) do
			if not A.Has(e.flags, A.FLAG_STATISTIC) and J.DoneIn(e, view) then
				local _, order = A.DateIn(e, view)
				table.insert(dated, { e = e, order = order })
			end
		end
		table.sort(dated, function (a, b)
			if a.order ~= b.order then return a.order > b.order end
			return a.e.id > b.e.id
		end)
		table.insert(items, { kind = "header", height = 26, text = "Recent Achievements", gap = 4 })
		for i = 1, math.min(4, #dated) do table.insert(items, cellItem(dated[i].e, view)) end
		if #dated == 0 then table.insert(items, { kind = "note", height = 40, text = "Nothing earned yet." }) end
		table.insert(items, { kind = "header", height = 26, text = "Progress Overview", gap = 4 })
		local done, total = A.Count(A.Counted(), view)
		local bars = { { text = "Achievements Earned", done = done, total = total, tip = "Counted for " .. A.VIEW_TEXT[view] .. ". Feats of Strength are not part of it." } }
		for _, c in ipairs(top) do table.insert(bars, { text = c.name, done = c.done, total = c.total, click = function () choose(c.id) end }) end
		for _, item in ipairs(A.BarItems(bars, true)) do table.insert(items, item) end
		return items
	end

	-- Feats of Strength go into their subsections, as categories of their own.
	local function splitFeats(byId)
		local feats = byId[FEATS]
		if not feats then return end
		for _, s in ipairs(SECTIONS) do
			local c = { id = "feat:" .. s.id, name = s.name, tip = s.tip, parts = s.parts, children = {}, list = {} }
			for _, e in ipairs(feats.list) do if sectionOf(e) == c.id then table.insert(c.list, e) end end
			if #c.list > 0 then
				table.insert(feats.children, c)
				byId[c.id] = c
			end
		end
		feats.list = {}
	end

	-----------------------------------------

	local function report(view)
		local done, total = A.Count(A.Counted(), view)
		Journal.SetTabProgress(KEY, done, total, "Achievements earned by " .. A.VIEW_TEXT[view] .. ", without Feats of Strength.")
		A.ReportTop()
		local sum, mine = 0, 0
		for _, e in ipairs(A.entries) do
			if J.DoneIn(e, view) then sum = sum + A.Info(e.id).points end
			if e.doneHere then mine = mine + A.Info(e.id).points end
		end
		points:SetText(J.Number(sum))
		state.ownPoints = mine
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not A.entries then page.Say("Loading achievements...") return end
		page.Show()
		bar.Update()
		local view = bar.view()
		local shown = {}
		for _, e in ipairs(J.FilterEntries(A.entries, KEY, cats, view)) do shown[e.id] = true end
		local top, byId = A.Tree(false, function (e) return select(2, J.CountIn(e, view)) > 0 end)
		splitFeats(byId)
		local function count(c)
			c.done, c.total = A.Count(A.Everything(c), view)
			for _, child in ipairs(c.children) do count(child) end
		end
		for _, c in ipairs(top) do count(c) end
		local selected = db.category
		if selected ~= SUMMARY and not byId[selected or 0] then selected = SUMMARY end
		db.category = selected

		local text = (search:GetText() or ""):lower()
		local items = {}
		if text ~= "" then
			local hits = 0
			for _, c in ipairs(top) do
				for _, e in ipairs(A.Everything(c)) do
					local inf = A.Info(e.id)
					if shown[e.id] and (inf.name:lower():find(text, 1, true) or inf.description:lower():find(text, 1, true)) then
						hits = hits + 1
						if hits <= SEARCH_LIMIT then table.insert(items, cellItem(e, view)) end
					end
				end
			end
			if hits > SEARCH_LIMIT then table.insert(items, { kind = "note", height = 40, text = (hits - SEARCH_LIMIT) .. " more. Type more of the name to narrow it down." }) end
		elseif selected == SUMMARY then
			items = summaryItems(view, top)
		else
			local c = byId[selected]
			if c.parts then
				for _, part in ipairs(c.parts) do
					local entries, found = {}, {}
					for _, e in ipairs(c.list) do if e.section == part[1] then table.insert(entries, e) end end
					cellItems(entries, shown, view, found)
					if #found > 0 then table.insert(items, { kind = "header", height = 26, text = part[2], gap = 4 }) end
					for _, item in ipairs(found) do table.insert(items, item) end
				end
			else
				cellItems(c.list, shown, view, items)
			end
			-- A category with only sub-categories of its own opens on their bars.
			if #c.list == 0 then
				local bars = {}
				for _, child in ipairs(c.children) do
					table.insert(bars, { text = child.name, done = child.done, total = child.total, tip = child.tip, click = function () choose(child.id) end })
				end
				items = A.BarItems(bars, true)
			end
		end
		if #items == 0 then table.insert(items, { kind = "note", height = 40, text = text ~= "" and "Nothing matches." or "Nothing here with this filter." }) end

		local tree = { { id = SUMMARY, name = "Summary" } }
		for _, c in ipairs(top) do table.insert(tree, c) end
		rail:Set(tree, text == "" and selected or nil)
		list:Set(items, keepScroll)
		report(view)
		if not keepScroll then drawDetail() end
	end

	choose = function (id)
		db.category = id
		state.selected, state.all = nil, false
		if search:GetText() ~= "" then search:SetText("") search:ClearFocus() end
		render()
	end

	-- Shows one achievement, whatever the view, category, search, or filter was.
	open = function (id)
		local e = A.byId and A.byId[id]
		if not e then return end
		if select(2, J.CountIn(e, bar.view())) == 0 then J.SetCompletionView(KEY, "E") end
		if #J.FilterEntries({ e }, KEY, cats, bar.view()) == 0 then J.ShowAll(KEY, cats) end
		db.category = A.Info(id).category or "other"
		if db.category == FEATS then db.category = sectionOf(e) end
		state.selected, state.all = id, false
		if A.series[id] then state.openSeries[A.series[id].root] = true end
		if search:GetText() ~= "" then search:SetText("") search:ClearFocus() end
		render()
		local series = A.series[id]
		list:ScrollTo(function (item) return item.id == id or series and item.root == series.root end) -- a series from its first plate
	end

	local function load()
		if not J.serverReady then render() return end
		if not A.entries then page.Say("Loading achievements...") end
		A.Load(function (ok)
			if not ok then
				if not A.entries then page.Say("The achievement list couldn't be loaded. Try again in a moment with /journal refresh.") end
				return
			end
			state.criteria, state.howTo, state.eligible = {}, {}, {}
			if not panel:IsVisible() then return end
			local id = wanted
			wanted = nil
			if id then
				open(id)
			else
				render(true)
				drawDetail(true)
			end
		end)
	end

	panel.Load = load
	panel.Open = open
	local events = CreateFrame("Frame", nil, panel)
	events:RegisterEvent("ACHIEVEMENT_EARNED")
	events:RegisterEvent("CRITERIA_UPDATE")
	events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	events:SetScript("OnEvent", function (self, event)
		if event == "ZONE_CHANGED_NEW_AREA" then state.howTo = {} end -- the nearest spawn changes with the zone
		if not panel:IsVisible() then return end
		if event == "ACHIEVEMENT_EARNED" then
			J.Debounce("tofu-achievements-earned", 1.5, function () if panel:IsVisible() then load() end end)
		elseif state.selected then
			J.Debounce("tofu-achievements-update", 1.0, function () if panel:IsVisible() then drawDetail(true) end end)
		end
	end)
	J.On("READY", function () if panel:IsVisible() then load() end end)
	J.On("CACHE_RESET", function ()
		state.howTo, state.criteria, state.eligible = {}, {}, {}
		if panel:IsVisible() then load() end
	end)
end

local panel = Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\Achievement_General",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})

-- Journal.OpenAchievement(id): the journal on that achievement (other tabs link here). Kept until the list is loaded.
function Journal.OpenAchievement(id)
	if not panel then return false end
	wanted = id
	Journal.OpenTab(KEY)
	if A.entries and panel.Open and wanted then
		wanted = nil
		panel.Open(id)
	end
	return true
end
