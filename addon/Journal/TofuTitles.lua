-- Tofu Worldview fork: the Titles sub-tab of Accomplishments (claude/cj/achievements.md): every title the server has, who on the account has it, and where it comes from. Shared parts: TofuAccomplish.lua. Server prefix TTL (src/JournalTofuAchievements.cpp).

local J = Journal
local A = J.Accomplish

local KEY = "titles"
-- By the server's source kind, in the order the list shows them. counted: part of the completion.
local GROUPS = {
	{ id = "A", name = "Achievements", icon = "Interface\\Icons\\Achievement_General", counted = true },
	{ id = "Q", name = "Quests", icon = "Interface\\Icons\\INV_Misc_Book_08", counted = true },
	{ id = "H", name = "Honor Ranks", icon = "Interface\\Icons\\INV_BannerPVP_02", counted = true },
	{ id = "X", name = "Unobtainable", icon = "Interface\\Icons\\INV_Misc_Bone_Skull_02", tip = "Arena season titles are given only when an arena season ends, and this server doesn't end seasons." },
	{ id = "-", name = "No Known Source", icon = "Interface\\Icons\\INV_Misc_QuestionMark", tip = "Nothing in this server's data gives these." },
}

local function loadTitles(done)
	J.Account.Roster(function ()
		J.Request("TTL", nil, function (result)
			if not result then done(nil) return end
			local out = { list = {}, kills = tonumber(result.meta[2]) or 0 }
			for _, r in ipairs(result.rows) do
				local faction = tostring(r[7] or "-")
				local t = {
					id = tonumber(r[1]) or 0, bit = tonumber(r[2]) or 0, kind = tostring(r[4] or "-"), source = tonumber(r[5]) or 0, need = tonumber(r[6]) or 0,
					faction = faction ~= "-" and faction or nil, name = J.Unescape(tostring(r[8] or "-")), sourceName = J.Unescape(tostring(r[9] or "-")), era = tonumber(r[10]) or 0,
				}
				if t.name == "" then t.name = GetTitleName and GetTitleName(t.bit) or ("Title " .. t.id) end
				-- "%s the Diplomat" reads "<name> the Diplomat"; the list sorts by the title itself.
				t.text = t.name:gsub("%%s", UnitName("player"))
				t.sort = t.name:gsub("%%s", ""):gsub("^[%s,]+", ""):lower()
				J.Account.Fill(t, A.Earners(r[11], 0, r[12], 0))
				if tonumber(r[3]) == 1 then
					t.doneHere = true
					t.first = t.first or { date = 0, name = UnitName("player") }
				end
				table.insert(out.list, t)
			end
			table.sort(out.list, function (a, b) return a.sort < b.sort end)
			done(out)
		end)
	end)
end

local data -- the last answer

-- The groups that count, and their label.
local function report()
	local counted, view = {}, J.ViewFor(KEY)
	for _, g in ipairs(GROUPS) do
		if g.counted then for _, t in ipairs(data.list) do if t.kind == g.id then table.insert(counted, t) end end end
	end
	local done, total = A.Count(counted, view)
	Journal.SetTabProgress(KEY, done, total, "Obtainable titles held.")
	return done, total
end

J.ProvideProgress(KEY, function (fresh)
	if data and not fresh then report() return end
	loadTitles(function (d)
		if d then data = d end
		if data then report() end
	end)
end)

local function build(panel)
	local db = JournalCharDB.tofuTitles or {}
	JournalCharDB.tofuTitles = db
	local page = A.CreatePage(panel)
	local body = page.body
	local render, load

	local bar = A.CreateTopBar(body, KEY, function () render() end)
	local cats = J.FilterCategories()
	local filter = J.CreateDropdown(bar, 90, function () return J.FilterMenuItems(KEY, cats, function () render() end) end)
	filter:SetText("Filter")
	filter:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -4, -3)
	local search = A.CreateSearch(bar, function () if panel:IsVisible() then render() end end)
	search:SetPoint("RIGHT", filter, "LEFT", -10, 0)

	local rail = A.CreateRail(body, function (id)
		db.group = id
		render()
	end)
	local stage = A.CreateStage(body, rail)
	local list = A.CreateList(stage, { mini = A.MINI, header = A.HEADER, note = A.NOTE })

	local function sourceText(t)
		if t.kind == "A" then return "Achievement: " .. (t.sourceName ~= "" and t.sourceName or ("#" .. t.source)) end
		if t.kind == "Q" then return "Quest: " .. (t.sourceName ~= "" and t.sourceName or ("#" .. t.source)) end
		if t.kind == "H" then
			if t.doneHere then return J.Number(t.need) .. " lifetime honorable kills" end
			return string.format("%s / %s lifetime honorable kills", J.Number(math.min(data.kills, t.need)), J.Number(t.need))
		end
		if t.kind == "X" then return "Unobtainable" end
		return "No source in this server's data"
	end

	local function item(t, view)
		local current = GetCurrentTitle and GetCurrentTitle() == t.bit
		local done = J.DoneIn(t, view)
		local click
		if t.kind == "A" then click = function () Journal.OpenAchievement(t.source) end
		elseif t.kind == "Q" and Journal.OpenQuest then click = function () Journal.OpenQuest(t.source) end end
		local icon
		for _, g in ipairs(GROUPS) do if g.id == t.kind then icon = g.icon end end
		return { kind = "mini", height = 48, gap = 2, spec = {
			name = t.text, description = sourceText(t), done = done, noShield = true, locked = J.StageLocked(t.era), click = click,
			icon = t.kind == "A" and A.byId and A.byId[t.source] and A.Info(t.source).icon or icon,
			tag = t.faction and (t.faction == "H" and "|cffff5555Horde|r" or "|cff6699ffAlliance|r") or "",
			button = t.doneHere and { text = current and "In use" or "Use", click = function ()
				if SetCurrentTitle then SetCurrentTitle(current and -1 or t.bit) end
				J.After(0.5, function () if panel:IsVisible() then render(true) end end)
			end } or nil,
			tip = function (tip)
				tip:AddLine(t.text, 1, 0.82, 0)
				tip:AddLine(sourceText(t), 1, 1, 1, true)
				J.AddAccountLines(tip, t)
				if t.first and not t.doneHere then tip:AddLine("This character does not have it.", 0.7, 0.7, 0.7) end
				if J.OtherFaction(t) then tip:AddLine("Only " .. (t.faction == "H" and "Horde" or "Alliance") .. " characters can have it.", 0.7, 0.7, 0.7) end
				if t.kind == "H" then tip:AddLine("Every honorable kill counts, bots included. Ranks are kept for life.", 0.7, 0.7, 0.7, true) end
				if click then tip:AddLine("Click to open its source.", 0.4, 1, 0.4) end
			end,
		} }
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not data then page.Say("Loading titles...") return end
		page.Show()
		bar.Update()
		local view = bar.view()
		local text = (search:GetText() or ""):lower()
		local tree, items = { { id = "all", name = "All Titles" } }, {}
		local selected = db.group or "all"
		for _, g in ipairs(GROUPS) do
			local all = {}
			for _, t in ipairs(data.list) do if t.kind == g.id then table.insert(all, t) end end
			local done, total = A.Count(all, view)
			if #all > 0 then table.insert(tree, { id = g.id, name = g.name, icon = g.icon, done = done, total = total, tip = g.tip }) end
			if selected == "all" or selected == g.id then
				local shown = {}
				for _, t in ipairs(J.FilterEntries(all, KEY, cats, view)) do
					if text == "" or t.text:lower():find(text, 1, true) or t.sourceName:lower():find(text, 1, true) then table.insert(shown, item(t, view)) end
				end
				if #shown > 0 then
					table.insert(items, { kind = "header", height = 26, text = g.name, gap = 4 })
					for _, i in ipairs(shown) do table.insert(items, i) end
				end
			end
		end
		if #items == 0 then table.insert(items, { kind = "note", height = 40, text = "No titles match." }) end
		local done, total = report()
		tree[1].done, tree[1].total = done, total
		tree[1].tip = "Without unobtainable titles and titles nothing gives."
		rail:Set(tree, selected)
		list:Set(items, keepScroll)
	end

	load = function ()
		if not page.Ready() then return end
		A.ReportTop()
		render(true)
		loadTitles(function (d)
			if not d then
				if not data then page.Say("The titles couldn't be loaded. Try again in a moment with /journal refresh.") end
				return
			end
			data = d
			if panel:IsVisible() then render(true) end
		end)
	end
	panel.Load = load
	local events = CreateFrame("Frame", nil, panel)
	events:RegisterEvent("KNOWN_TITLES_UPDATE")
	events:SetScript("OnEvent", function () if panel:IsVisible() then J.Debounce("tofu-titles-update", 1.0, function () if panel:IsVisible() then load() end end) end end)
	J.On("READY", function () if panel:IsVisible() then load() end end)
	J.On("CACHE_RESET", function () if panel:IsVisible() then load() end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\INV_Scroll_11",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})
