-- Tofu Worldview fork: the Achievements sub-tab of Accomplishments (claude/cj/achievements.md): the stock achievement window's layout, for this character, one faction's characters, or the whole account. Shared parts: TofuAccomplish.lua. Server prefix ACH (src/JournalTofuAchievements.cpp).
--
-- More than the stock window: every achievement the server has (both factions', Feats of Strength not yet earned, every step of a series, retail's and the Tofu challenges'), who on the account earned each one first, and for each criterion what to do and where, from the server.

local J = Journal
local A = J.Accomplish

local KEY = "achievements"
local SUMMARY = "summary"
local SEARCH_LIMIT = 200 -- plates shown for a search

-- What to do for each criterion of an achievement: { [criterion id] = row, ordered = { row } }.
local function loadHowTo(id, done)
	J.Request("ACHW", { tostring(id) }, function (result)
		if not result then done(nil) return end
		local out = { ordered = {} }
		for _, r in ipairs(result.rows) do
			local row = {
				criterion = tonumber(r[1]) or 0, kind = tostring(r[3] or "-"), id = tonumber(r[4]) or 0, pin = tonumber(r[6]) == 1,
				name = J.Unescape(tostring(r[7] or "-")), where = J.Unescape(tostring(r[8] or "-")), conditions = J.Unescape(tostring(r[9] or "-")),
			}
			out[row.criterion] = row
			table.insert(out.ordered, row)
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

local wanted -- an achievement Journal.OpenAchievement asked for before the list was loaded

local function build(panel)
	local db = JournalCharDB.tofuAchievements or {}
	JournalCharDB.tofuAchievements = db
	local state = { howTo = {}, open = nil }

	local page = A.CreatePage(panel)
	local body = page.body
	local render, open, choose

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
	local stage = A.CreateStage(body, rail)
	local list = A.CreateList(stage, { plate = A.PLATE, mini = A.MINI, header = A.HEADER, bars = A.BARS, note = A.NOTE })

	-----------------------------------------
	-- one achievement as a plate

	local function tagOf(e)
		local tags = {}
		if e.faction then table.insert(tags, e.faction == "H" and "|cffff5555Horde|r" or "|cff6699ffAlliance|r") end
		if A.Has(e.flags, A.FLAG_REALM_FIRST) then table.insert(tags, "Realm First") end
		if A.Has(e.flags, A.FLAG_TOFU) then table.insert(tags, "|cff66ccffTofu|r") end
		if A.Has(e.flags, A.FLAG_RETAIL) then table.insert(tags, "Retail") end
		return table.concat(tags, " ")
	end

	local function criterionRow(c, how)
		local text = c and c.description ~= "" and c.description or how and how.name ~= "" and how.name or "Criterion"
		local row = { text = text, done = c and c.completed or false }
		if c and (c.required or 0) > 1 and not c.completed then row.right = c.quantityString or (c.quantity .. " / " .. c.required) end
		if not how then return row end
		local info = {}
		if how.kind ~= "-" and how.name ~= "" and how.name ~= text then table.insert(info, how.name) end
		if how.where ~= "" then table.insert(info, how.where) end
		if how.conditions ~= "" then table.insert(info, how.conditions) end
		if #info > 0 then
			row.tip = table.concat(info, "\n")
			if not row.right then row.right = how.where ~= "" and how.where or how.conditions end
		end
		if how.kind == "I" then row.item = how.id end
		if how.pin then
			row.tip = (row.tip and (row.tip .. "\n") or "") .. "|cff66ff66Click to flag it on your map.|r"
			row.click = function () pin(how.criterion) end
		elseif how.kind == "A" and A.byId[how.id] then
			row.tip = (row.tip and (row.tip .. "\n") or "") .. "|cff66ff66Click to open this achievement.|r"
			row.click = function () open(how.id) end
		elseif how.kind == "Q" and Journal.OpenQuest then
			row.tip = (row.tip and (row.tip .. "\n") or "") .. "|cff66ff66Click to open this quest.|r"
			row.click = function () Journal.OpenQuest(how.id) end
		end
		return row
	end

	local function criteriaRows(e)
		local how = state.howTo[e.id]
		local out, wide = {}, false
		local own = A.Criteria(e.id)
		for _, c in ipairs(own) do
			local row = criterionRow(c, how and c.id and how[c.id])
			if (row.right or "") ~= "" then wide = true end
			table.insert(out, row)
		end
		-- No client data for this achievement: the server's criteria alone.
		if #own == 0 then
			for _, h in ipairs(how and how.ordered or {}) do
				table.insert(out, criterionRow(nil, h))
				wide = true
			end
		end
		if #out == 0 then table.insert(out, { text = how and "Earned by a script, a module, or a GM: no criteria to track." or "Loading..." }) end
		for _, step in ipairs({ { GetPreviousAchievement, "Previous step: " }, { GetNextAchievement, "Next step: " } }) do
			local ok, other = pcall(step[1], e.id)
			if ok and other and A.byId[other] then
				table.insert(out, { text = step[2] .. A.Info(other).name, tip = "|cff66ff66Click to open it.|r", click = function () open(other) end })
				wide = true
			end
		end
		return out, wide and 1 or #out > 1 and 2 or 1
	end

	local function tooltip(e)
		return function (tip)
			local inf = A.Info(e.id)
			tip:AddLine(inf.name, 1, 0.82, 0)
			tip:AddLine(inf.description, 1, 1, 1, true)
			J.AddAccountLines(tip, e)
			if e.first and not e.doneHere then tip:AddLine("This character has not earned it.", 0.7, 0.7, 0.7) end
			if e.by and e.by.A and e.by.H and e.by.A.name and e.by.H.name then
				tip:AddLine("Alliance: " .. e.by.A.name .. ". Horde: " .. e.by.H.name .. ".", 0.7, 0.7, 0.7)
			end
			if J.OtherFaction(e) then tip:AddLine("Only " .. (e.faction == "H" and "Horde" or "Alliance") .. " characters can earn it.", 0.7, 0.7, 0.7) end
		end
	end

	local function spec(e)
		local view = bar.view()
		local inf = A.Info(e.id)
		local done = J.DoneIn(e, view)
		local out = {
			entry = e, name = inf.name, description = inf.description, icon = inf.icon, points = inf.points, reward = inf.reward,
			done = done, date = done and (A.DateIn(e, view)) or "", tag = tagOf(e), locked = J.StageLocked(e.era), expandable = true, tip = tooltip(e),
		}
		if out.locked and not done then out.note = "|cffff5555" .. J.LockLine(e.era) .. "|r" end
		if state.open == e.id then
			out.expanded, out.selected = true, true
			out.rows, out.columns = criteriaRows(e)
			if out.locked and not done then table.insert(out.rows, 1, { text = "|cffff5555" .. J.LockLine(e.era) .. "|r" }) end
		end
		out.click = function ()
			if IsModifiedClick("CHATLINK") then
				local ok, link = pcall(GetAchievementLink, e.id)
				if ok and link then ChatEdit_InsertLink(link) end
				return
			end
			PlaySound("igMainMenuOptionCheckBoxOn")
			state.open = state.open ~= e.id and e.id or nil
			render(true)
		end
		return out
	end

	local function plateItem(e)
		local s = spec(e)
		return { kind = "plate", id = e.id, spec = s, height = A.PlateHeight(s, list.Width()), gap = 2 }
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
		for i = 1, math.min(4, #dated) do
			local e = dated[i].e
			local s = spec(e)
			s.click = function () open(e.id) end
			s.note, s.rows, s.expanded, s.selected = nil, nil, nil, nil
			table.insert(items, { kind = "mini", height = 48, spec = s, gap = 2 })
		end
		if #dated == 0 then table.insert(items, { kind = "note", height = 40, text = "Nothing earned yet." }) end
		table.insert(items, { kind = "header", height = 26, text = "Progress Overview", gap = 4 })
		local done, total = A.Count(A.Counted(), view)
		table.insert(items, { kind = "bars", height = 32, bars = { { text = "Achievements Earned", done = done, total = total, tip = "Counted for " .. A.VIEW_TEXT[view] .. ". Feats of Strength are not part of it." } } })
		local bars = {}
		for _, c in ipairs(top) do
			table.insert(bars, { text = c.name, done = c.done, total = c.total, click = function () choose(c.id) end })
		end
		for _, item in ipairs(A.BarItems(bars)) do table.insert(items, item) end
		return items
	end

	-----------------------------------------

	local function report(view)
		local counted = A.Counted()
		local done, total = A.Count(counted, view)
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
						if hits <= SEARCH_LIMIT then table.insert(items, plateItem(e)) end
					end
				end
			end
			if hits > SEARCH_LIMIT then table.insert(items, { kind = "note", height = 40, text = (hits - SEARCH_LIMIT) .. " more. Type more of the name to narrow it down." }) end
		elseif selected == SUMMARY then
			items = summaryItems(view, top)
		else
			for _, e in ipairs(byId[selected].list) do if shown[e.id] then table.insert(items, plateItem(e)) end end
			-- A category with only sub-categories of its own opens on their bars.
			if #byId[selected].list == 0 then
				local bars = {}
				for _, child in ipairs(byId[selected].children) do
					table.insert(bars, { text = child.name, done = child.done, total = child.total, click = function () choose(child.id) end })
				end
				items = A.BarItems(bars)
			end
		end
		if #items == 0 then table.insert(items, { kind = "note", height = 40, text = text ~= "" and "Nothing matches." or "Nothing here with this filter." }) end

		local tree = { { id = SUMMARY, name = "Summary" } }
		for _, c in ipairs(top) do table.insert(tree, c) end
		rail:Set(tree, text == "" and selected or nil)
		list:Set(items, keepScroll)
		report(view)

		-- What to do for the open one, asked once per zone.
		local id = state.open
		if id and not state.howTo[id] and not (state.asking == id) then
			state.asking = id
			loadHowTo(id, function (how)
				state.asking = nil
				state.howTo[id] = how or { ordered = {} }
				if state.open == id and panel:IsVisible() then render(true) end
			end)
		end
	end

	choose = function (id)
		db.category = id
		state.open = nil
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
		state.open = id
		if search:GetText() ~= "" then search:SetText("") search:ClearFocus() end
		render()
		list:ScrollTo(function (item) return item.id == id end)
	end

	local function load()
		if not J.serverReady then render() return end
		if not A.entries then page.Say("Loading achievements...") end
		A.Load(function (ok)
			if not ok then
				if not A.entries then page.Say("The achievement list couldn't be loaded. Try again in a moment with /journal refresh.") end
				return
			end
			if not panel:IsVisible() then return end
			local id = wanted
			wanted = nil
			if id then open(id) else render(true) end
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
		else
			J.Debounce("tofu-achievements-update", 1.0, function () if panel:IsVisible() and state.open then render(true) end end)
		end
	end)
	J.On("READY", function () if panel:IsVisible() then load() end end)
	J.On("CACHE_RESET", function ()
		state.howTo = {}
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
