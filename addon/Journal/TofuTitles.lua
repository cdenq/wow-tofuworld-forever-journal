-- Tofu Worldview fork: the Titles sub-tab of Accomplishments (claude/cj/achievements.md): every title the server has, who on the account has it, and where it comes from. Shared parts: TofuAccomplish.lua. Server prefix TTL (src/JournalTofuAchievements.cpp).
--
-- Top: the title in use with the count, and the Recently earned card. Below: core's sidebar with the categories, and the list with its search and Filter. A click on a title this character has puts it on, another takes it off; a click on any other opens where it comes from, as the Source button does on every card.

local J = Journal
local A = J.Accomplish

local KEY = "titles"
local ICONS = "Interface\\Icons\\"
local TOP = A.SUMMARY + 6
local FACTION_TEXT = { H = "|cffff5555Horde|r", A = "|cff6699ffAlliance|r" }

-- The categories in the sidebar's order. A leaf's id is the server's group (GroupOf in src/JournalTofuAchievements.cpp).
local GROUPS = {
	{ id = "D", name = "Dungeons & Raids", icon = ICONS .. "Achievement_Boss_LichKing" },
	{ id = "P", name = "Player vs. Player", icon = ICONS .. "Achievement_BG_winWSG", children = {
		{ id = "PH", name = "Honor Ranks", icon = ICONS .. "INV_BannerPVP_02", tip = "From lifetime honorable kills." },
		{ id = "PB", name = "Battlegrounds and Combat", icon = ICONS .. "Achievement_BG_winAB" },
	} },
	{ id = "F", name = "Realm Firsts", icon = ICONS .. "INV_Crown_02", tip = "Every character that meets one earns it, not only the realm's first.", children = {
		{ id = "F1", name = "Level 80", icon = ICONS .. "Achievement_Level_80" },
		{ id = "F2", name = "Classes", icon = ICONS .. "INV_Chest_Plate16", tip = "Level 80 with each class." },
		{ id = "F3", name = "Races", icon = ICONS .. "Achievement_Character_Human_Male", tip = "Level 80 with each race." },
		{ id = "F4", name = "Professions", icon = ICONS .. "Trade_BlackSmithing" },
		{ id = "F5", name = "Raids and Reputation", icon = ICONS .. "INV_Trinket_Naxxramas04" },
	} },
	{ id = "W", name = "World Events", icon = ICONS .. "Achievement_WorldEvent_Lunar", children = {
		{ id = "WH", name = "Holidays", icon = ICONS .. "INV_Holiday_Christmas_Present_01" },
		{ id = "WA", name = "Argent Tournament", icon = ICONS .. "INV_Spear_05" },
	} },
	{ id = "R", name = "Reputation", icon = ICONS .. "Achievement_Reputation_01" },
	{ id = "Q", name = "Quests and Exploration", icon = ICONS .. "INV_Misc_Map02" },
	{ id = "T", name = "Professions", icon = ICONS .. "Trade_Fishing" },
	{ id = "C", name = "Challenge Runs", icon = ICONS .. "INV_Misc_Bone_HumanSkull_01" },
	{ id = "X", name = "Unobtainable", icon = ICONS .. "INV_Misc_Bone_Skull_02", tip = "Arena season titles are given only when an arena season ends, and this server doesn't end seasons. Nothing in the game gives the others." },
}
local LEAVES = {}
for _, g in ipairs(GROUPS) do
	for _, leaf in ipairs(g.children or { g }) do LEAVES[leaf.id] = leaf end
end
-- For a server older than this addon, which sends no group.
local GROUP_OF_KIND = { H = "PH", A = "Q", Q = "Q" }

local function mask(v)
	v = tonumber(v) or 0
	return v > 0 and v or nil
end

local function loadTitles(done)
	J.Account.Roster(function ()
		J.Request("TTL", nil, function (result)
			if not result then done(nil) return end
			local out = { list = {}, kills = tonumber(result.meta[2]) or 0 }
			for _, r in ipairs(result.rows) do
				local faction, kind = tostring(r[7] or "-"), tostring(r[4] or "-")
				local t = {
					id = tonumber(r[1]) or 0, bit = tonumber(r[2]) or 0, kind = kind, source = tonumber(r[5]) or 0, need = tonumber(r[6]) or 0,
					faction = faction ~= "-" and faction or nil, name = J.Unescape(tostring(r[8] or "-")), sourceName = J.Unescape(tostring(r[9] or "-")), era = tonumber(r[10]) or 0,
					group = LEAVES[tostring(r[13])] and tostring(r[13]) or GROUP_OF_KIND[kind] or "X", classMask = mask(r[14]), raceMask = mask(r[15]),
				}
				if t.name == "" then t.name = GetTitleName and GetTitleName(t.bit) or ("Title " .. t.id) end
				-- "%s the Diplomat" reads "<name> the Diplomat"; the list sorts by the title itself.
				t.text = t.name:gsub("%%s", UnitName("player"))
				t.short = t.name:gsub("%%s", ""):gsub("^[%s,]+", ""):gsub("[%s,]+$", "")
				t.sort = t.short:lower()
				J.Account.Fill(t, A.Earners(r[11], r[16], r[12], r[17]))
				if tonumber(r[3]) == 1 then
					t.doneHere = true
					t.mine = { date = tonumber(r[18]) or 0, name = UnitName("player") }
					t.first = t.first or t.mine
				end
				table.insert(out.list, t)
			end
			table.sort(out.list, function (a, b) return a.sort < b.sort end)
			done(out)
		end)
	end)
end

local data -- the last answer

-- The obtainable ones, and their label.
local function report()
	local counted, view = {}, J.ViewFor(KEY)
	for _, t in ipairs(data.list) do if t.group ~= "X" then table.insert(counted, t) end end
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

-- Who of a view had it first.
local function firstIn(t, view)
	if view == "C" then return t.doneHere and t.mine or nil end
	if view == "A" or view == "H" then return t.by and t.by[view] or nil end
	return t.first
end

local function firstText(t, view)
	local first = firstIn(t, view)
	if not first then return nil end
	local when = J.FormatDate(first.date)
	return (first.name or "?") .. (when and (" " .. when) or "")
end

-----------------------------------------
-- a title's card: the Achievements card with its state and a Source button where the points are

local WORN = { 1, 0.82, 0 }
local function createCard(parent)
	local p = A.CreateCell(parent)
	p.shield:Hide()
	p.points:Hide()
	p.shieldFrame:SetSize(112, 48)
	p.state = p.shieldFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	p.state:SetPoint("TOPRIGHT", p.shieldFrame, "TOPRIGHT", -4, -3)
	p.state:SetHeight(12)
	p.state:SetJustifyH("RIGHT")
	p.source = J.CreateButton(p.shieldFrame, "Source", 70, 20)
	p.source:SetPoint("BOTTOMRIGHT", p.shieldFrame, "BOTTOMRIGHT", -2, 2)
	p.source:SetScript("OnClick", function () if p.spec and p.spec.source then p.spec.source() end end)
	local color, fill = p.Color, p.Fill
	function p:Color()
		if self.spec and self.spec.worn then self:SetBackdropBorderColor(WORN[1], WORN[2], WORN[3]) else color(self) end
	end
	function p:Fill(spec)
		fill(self, spec)
		self.state:SetText(spec.status or "")
		J.SetShown(self.source, spec.source ~= nil)
	end
	return p
end

-----------------------------------------

local function build(panel)
	local db = JournalCharDB.tofuTitles or {}
	JournalCharDB.tofuTitles = db
	local page = A.CreatePage(panel)
	local body = page.body
	local render, load
	local function view() return J.ViewFor(KEY) end

	-- The title in use. The client learns of a change from the server a moment after the click, so the click's own choice shows until then.
	local asked, askedUntil
	local function worn()
		local current = GetCurrentTitle and GetCurrentTitle() or -1
		if asked and (current == asked or GetTime() > askedUntil) then asked = nil end
		return asked or current
	end
	local function wear(bit_)
		if not SetCurrentTitle then return end
		PlaySound("igMainMenuOptionCheckBoxOn")
		SetCurrentTitle(bit_)
		asked, askedUntil = bit_, GetTime() + 3
		render(true)
		J.After(3.2, function () if panel:IsVisible() then render(true) end end)
	end

	-----------------------------------------
	-- the title in use, and the Recently earned card

	local use = J.CreateInset(body)
	use:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	use:SetSize(256, A.SUMMARY)
	local useHead = use:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	useHead:SetPoint("TOPLEFT", use, "TOPLEFT", 10, -7)
	useHead:SetText("Current title")
	local useText = use:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	useText:SetPoint("TOPLEFT", useHead, "BOTTOMLEFT", 0, -4)
	useText:SetPoint("RIGHT", use, "RIGHT", -10, 0)
	useText:SetHeight(14)
	useText:SetJustifyH("LEFT")
	local remove = J.CreateButton(use, "Remove", 66, 18)
	remove:SetPoint("TOPRIGHT", use, "TOPRIGHT", -8, -5)
	remove:SetScript("OnClick", function () wear(-1) end)
	local countText = use:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	countText:SetPoint("BOTTOMLEFT", use, "BOTTOMLEFT", 10, 23)
	local countBar = CreateFrame("StatusBar", nil, use)
	countBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	countBar:SetStatusBarColor(0.1, 0.6, 0.1)
	countBar:SetHeight(8)
	countBar:SetPoint("BOTTOMLEFT", use, "BOTTOMLEFT", 10, 10)
	countBar:SetPoint("RIGHT", use, "RIGHT", -12, 0)
	local track = countBar:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints(countBar)
	track:SetTexture(0, 0, 0, 0.6)

	local recent = A.CreateRecent(body)
	recent:SetPoint("TOPLEFT", use, "TOPRIGHT", 6, 0)
	recent:SetPoint("RIGHT", body, "RIGHT", 0, 0)

	-----------------------------------------
	-- the sidebar and the list

	local search
	local function choose(id)
		db.group = id
		if search:GetText() ~= "" then search:SetText("") search:ClearFocus() end
		render()
	end
	local rail = A.CreateRail(body, choose, { top = TOP })
	local stage = A.CreateStage(body, rail)
	local header = CreateFrame("Frame", nil, stage)
	header:SetPoint("TOPLEFT", stage, "TOPLEFT", 8, -6)
	header:SetPoint("TOPRIGHT", stage, "TOPRIGHT", -8, -6)
	header:SetHeight(22)
	local headerName = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	headerName:SetPoint("LEFT", header, "LEFT", 2, 0)
	local headerCount = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	headerCount:SetPoint("LEFT", headerName, "RIGHT", 8, 0)
	local cats = J.FilterCategories()
	local filter = J.CreateDropdown(header, 90, function () return J.FilterMenuItems(KEY, cats, function () render() end) end)
	filter:SetText("Filter")
	filter:SetPoint("RIGHT", header, "RIGHT", 0, 0)
	search = A.CreateSearch(header, function () if panel:IsVisible() then render() end end)
	search:SetPoint("RIGHT", filter, "LEFT", -10, 0)
	local listHost = CreateFrame("Frame", nil, stage)
	listHost:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -26)
	listHost:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, 0)
	local list = A.CreateList(listHost, { title = { make = createCard, fill = function (f, i) f:Fill(i.spec) end }, header = A.HEADER, note = A.NOTE })

	local function sourceText(t)
		if t.kind == "A" then
			local inf = A.Info(t.source)
			local name = t.sourceName ~= "" and t.sourceName or inf.name
			return name .. (inf.description ~= "" and (": " .. inf.description) or "")
		end
		if t.kind == "Q" then return "Quest: " .. (t.sourceName ~= "" and t.sourceName or ("#" .. t.source)) end
		if t.kind == "H" then return J.Number(t.need) .. " lifetime honorable kills" end
		if t.kind == "X" then return "Given at the end of an arena season" end
		return "Nothing in the game gives it"
	end

	local function iconOf(t)
		if t.kind == "A" then
			local inf = A.Info(t.source)
			if not inf.missing then return inf.icon end
		end
		return LEAVES[t.group].icon
	end

	local function opener(t)
		if t.kind == "A" then return function () Journal.OpenAchievement(t.source) end end
		if t.kind == "Q" and Journal.OpenQuest then return function () Journal.OpenQuest(t.source) end end
	end

	local function tooltip(t, tip)
		tip:AddLine(t.text, 1, 0.82, 0)
		tip:AddLine(sourceText(t), 1, 1, 1, true)
		J.AddAccountLines(tip, t)
		if t.first and not t.doneHere then tip:AddLine("This character does not have it.", 0.7, 0.7, 0.7) end
		if J.OtherFaction(t) then tip:AddLine("Only " .. (t.faction == "H" and "Horde" or "Alliance") .. " characters can have it.", 0.7, 0.7, 0.7) end
		if t.kind == "H" then tip:AddLine("Every honorable kill counts, bots included. Ranks are kept for life.", 0.7, 0.7, 0.7, true) end
	end

	local function item(t, v)
		local current = worn() == t.bit
		local source = opener(t)
		local state, line, amount = "open", nil, nil
		if J.DoneIn(t, v) then
			state, line = "done", firstText(t, v)
		elseif J.StageLocked(t.era) then
			state, line = "locked", J.LockLine(t.era)
		elseif t.kind == "H" and t.faction == J.OwnFaction() and data.kills > 0 then
			local have = math.min(data.kills, t.need)
			state, line, amount = "started", J.Number(have) .. " / " .. J.Number(t.need), { have = have, need = t.need }
		end
		local click
		if t.doneHere then click = function () wear(worn() == t.bit and -1 or t.bit) end else click = source end
		return { kind = "title", height = 62, gap = 4, id = t.id, spec = {
			name = t.text, description = sourceText(t), icon = iconOf(t), state = state, line = line, amount = amount, tag = v == "E" and t.faction and FACTION_TEXT[t.faction] or nil,
			worn = current, status = current and "|cffffd100Equipped|r" or t.doneHere and "|cff40ff40Click to equip|r" or t.first and "On another character" or "",
			click = click, source = source,
			tip = function (tip)
				tooltip(t, tip)
				if t.doneHere then tip:AddLine(current and "Click to take it off." or "Click to put it on.", 0.4, 1, 0.4) elseif source then tip:AddLine("Click to open its source.", 0.4, 1, 0.4) end
			end,
		} }
	end

	local function drawTop(v)
		local current, text = worn(), nil
		for _, t in ipairs(data.list) do if t.bit == current then text = t.text end end
		useText:SetText(text or "None")
		J.SetShown(remove, text ~= nil)
		local done, total = report()
		countText:SetText(J.Number(done) .. " / " .. J.Number(total) .. " titles earned")
		countBar:SetMinMaxValues(0, math.max(1, total))
		countBar:SetValue(done)

		-- Newest first; the ones without a date (quest rewards) after the dated ones.
		local held = {}
		for _, t in ipairs(data.list) do if (J.CountIn(t, v)) > 0 then table.insert(held, t) end end
		local function when(t) local first = firstIn(t, v) return first and first.date or 0 end
		table.sort(held, function (a, b)
			local x, y = when(a), when(b)
			if x ~= y then return x > y end
			return a.id > b.id
		end)
		local latest = {}
		for i = 1, math.min(5, #held) do
			local t = held[i]
			table.insert(latest, { name = t.short, icon = iconOf(t), who = firstText(t, v), tip = function (tip) tooltip(t, tip) end, click = function ()
				choose(t.group)
				list:ScrollTo(function (i_) return i_.id == t.id end)
			end })
		end
		recent:Set(latest)
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not data then page.Say("Loading titles...") return end
		page.Show()
		local v = view()
		local text = (search:GetText() or ""):lower()
		local byGroup = {}
		for id in pairs(LEAVES) do byGroup[id] = {} end
		for _, t in ipairs(data.list) do table.insert(byGroup[t.group], t) end

		-- The categories with a title in the view.
		local tree, byId = {}, {}
		for _, g in ipairs(GROUPS) do
			local node = { id = g.id, name = g.name, icon = g.icon, tip = g.tip, done = 0, total = 0, leaves = {} }
			for _, leaf in ipairs(g.children or { g }) do
				local done, total = A.Count(byGroup[leaf.id], v)
				if total > 0 then
					node.done, node.total = node.done + done, node.total + total
					table.insert(node.leaves, leaf)
					if g.children then
						node.children = node.children or {}
						local child = { id = leaf.id, name = leaf.name, icon = leaf.icon, tip = leaf.tip, done = done, total = total, leaves = { leaf } }
						table.insert(node.children, child)
						byId[leaf.id] = child
					end
				end
			end
			if node.total > 0 then
				table.insert(tree, node)
				byId[g.id] = node
			end
		end
		local selected = byId[db.group or ""] or tree[1]

		local items = {}
		local function add(leaf, heading)
			local shown = {}
			for _, t in ipairs(J.FilterEntries(byGroup[leaf.id], KEY, cats, v)) do
				if text == "" or t.text:lower():find(text, 1, true) or t.sourceName:lower():find(text, 1, true) then table.insert(shown, item(t, v)) end
			end
			if #shown == 0 then return end
			if heading then table.insert(items, { kind = "header", height = 26, text = heading, gap = 4 }) end
			for _, i in ipairs(shown) do table.insert(items, i) end
		end
		if text ~= "" then
			-- The search covers every category.
			for _, node in ipairs(tree) do
				for _, leaf in ipairs(node.leaves) do add(leaf, node.name .. (node.children and (": " .. leaf.name) or "")) end
			end
			headerName:SetText("Search")
			headerCount:SetText("")
		elseif selected then
			for _, leaf in ipairs(selected.leaves) do add(leaf, selected.children and leaf.name or nil) end
			headerName:SetText(selected.name)
			headerCount:SetText(J.Number(selected.done) .. " / " .. J.Number(selected.total))
		end
		if #items == 0 then table.insert(items, { kind = "note", height = 40, text = "No titles match." }) end
		rail:Set(tree, text == "" and selected and selected.id or nil)
		list:Set(items, keepScroll)
		drawTop(v)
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
	events:RegisterEvent("UNIT_NAME_UPDATE") -- a title put on or taken off, here or in the character window
	events:SetScript("OnEvent", function (self, event, unit)
		if not panel:IsVisible() then return end
		if event == "KNOWN_TITLES_UPDATE" then
			J.Debounce("tofu-titles-update", 1.0, function () if panel:IsVisible() then load() end end)
		elseif unit == "player" then
			render(true)
		end
	end)
	J.On("MASTER_VIEW", function () if panel:IsVisible() then render() end end)
	J.On("READY", function () if panel:IsVisible() then load() end end)
	J.On("CACHE_RESET", function () if panel:IsVisible() then load() end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\INV_Scroll_11",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})
