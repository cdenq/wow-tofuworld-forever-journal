-- Tofu Worldview fork: the Statistics sub-tab of Accomplishments (claude/cj/achievements.md): the stock statistics page with a column per view: Character, Alliance, Horde, and Account. Shared parts: TofuAccomplish.lua. Server prefix STAT (src/JournalTofuStatistics.cpp).
--
-- This character's value is the client's own (GetStatistic), as the stock window shows it. The others come from the server: counters add up over the characters, records take the best one.

local J = Journal
local A = J.Accomplish

local KEY = "statistics"
local ART = "Interface\\AchievementFrame\\UI-Achievement-Stat-Buttons"
local COLUMN = 96
local LEFT_OUT = { [318] = true } -- Total deaths from opposite faction: wrong in this core (claude/cj/pvp.md, P18)

local function loadStatistics(done)
	J.Request("STAT", nil, function (result)
		if not result then done(nil) return end
		local out = {}
		for _, r in ipairs(result.rows) do
			out[tonumber(r[1]) or 0] = { kind = tostring(r[2] or "N"), A = tonumber(r[3]) or 0, H = tonumber(r[4]) or 0, E = tonumber(r[5]) or 0 }
		end
		done(out)
	end)
end

local function build(panel)
	local db = JournalCharDB.tofuStatistics or {}
	JournalCharDB.tofuStatistics = db
	local page = A.CreatePage(panel)
	local body = page.body
	local COLUMNS = {}
	for i = #J.VIEW_ORDER, 1, -1 do local v = J.VIEW_ORDER[i] table.insert(COLUMNS, { v, J.VIEW_NAMES[v] }) end -- Character, Alliance, Horde, Account: a column per view, so the master view has nothing to pick here
	local values, failed
	local render

	local bar = CreateFrame("Frame", nil, body)
	bar:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
	bar:SetHeight(A.TOP)
	local search = A.CreateSearch(bar, function () if panel:IsVisible() then render() end end)
	search:SetPoint("TOPLEFT", bar, "TOPLEFT", 12, -5)

	local rail = A.CreateRail(body, function (id)
		db.category = id
		if search:GetText() ~= "" then search:SetText("") search:ClearFocus() end
		render()
	end)
	local stage = A.CreateStage(body, rail)

	local list = A.CreateList(stage, {
		header = A.HEADER, note = A.NOTE,
		stat = {
			make = function (parent)
				local f = CreateFrame("Button", nil, parent)
				f.bg = f:CreateTexture(nil, "BACKGROUND")
				f.bg:SetTexture(ART)
				f.bg:SetAllPoints(f)
				local hl = f:CreateTexture(nil, "HIGHLIGHT")
				hl:SetTexture(ART)
				hl:SetTexCoord(0, 1, 0.5546875, 0.7265625)
				hl:SetBlendMode("ADD")
				hl:SetAllPoints(f)
				f.values = {}
				for i = 1, #COLUMNS do
					local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
					fs:SetPoint("RIGHT", f, "RIGHT", -8 - (#COLUMNS - i) * COLUMN, 0)
					fs:SetWidth(COLUMN - 6)
					fs:SetHeight(12)
					fs:SetJustifyH("RIGHT")
					f.values[i] = fs
				end
				f.name = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				f.name:SetPoint("LEFT", f, "LEFT", 6, 0)
				f.name:SetPoint("RIGHT", f, "RIGHT", -10 - #COLUMNS * COLUMN, 0)
				f.name:SetHeight(14)
				f.name:SetJustifyH("LEFT")
				J.SetTooltip(f, function (tip, self)
					if not self.item then return end
					tip:AddLine(self.item.name)
					for i, c in ipairs(COLUMNS) do tip:AddDoubleLine(c[2], self.item.values[i], 0.7, 0.7, 0.7, 1, 1, 1) end
				end)
				return f
			end,
			fill = function (f, item)
				f.item = item
				-- Stock colors every other line.
				if item.odd then
					f.bg:SetTexCoord(0, 1, 0.1875, 0.3671875)
					f.bg:SetBlendMode("BLEND")
					f.bg:SetAlpha(1)
				else
					f.bg:SetTexCoord(0, 1, 0.375, 0.5390625)
					f.bg:SetBlendMode("ADD")
					f.bg:SetAlpha(0.5)
				end
				f.name:SetText(item.name)
				for i, fs in ipairs(f.values) do fs:SetText(item.values[i]) end
			end,
		},
	})

	-- The column heads line up with the rows of the list (its right edge is 34 in from the pane's: scroll bar and row margin).
	for i, c in ipairs(COLUMNS) do
		local fs = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		fs:SetPoint("BOTTOMRIGHT", stage, "TOPRIGHT", -42 - (#COLUMNS - i) * COLUMN, 7)
		fs:SetWidth(COLUMN - 6)
		fs:SetJustifyH("RIGHT")
		fs:SetText(c[2])
	end

	local function criterionName(id, criterion)
		for _, c in ipairs(A.Criteria(id)) do if c.id == criterion then return c.description end end
		return "--"
	end

	local function valueText(id, view)
		if view == "C" then
			local ok, value = pcall(GetStatistic, id)
			return ok and value and tostring(value) or "--"
		end
		if not values then return failed and "?" or "..." end
		local v = values[id]
		if not v or v[view] == 0 then return "--" end
		if v.kind == "G" then return J.Money(v[view]) end
		if v.kind == "M" then return criterionName(id, v[view]) end
		return J.Number(v[view])
	end

	local function statItem(e, odd)
		local item = { kind = "stat", height = 24, name = A.Info(e.id).name, odd = odd, values = {} }
		for i, c in ipairs(COLUMNS) do item.values[i] = valueText(e.id, c[1]) end
		return item
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not A.entries then page.Say("Loading statistics...") return end
		page.Show()
		local top, byId = A.Tree(true, function (e) return not LEFT_OUT[e.id] end)
		local selected = byId[db.category or 0] and db.category or top[1] and top[1].id
		db.category = selected
		local text = (search:GetText() or ""):lower()
		local items, odd = {}, false
		local function add(c, match)
			local head = false
			for _, e in ipairs(c.list) do
				if not match or A.Info(e.id).name:lower():find(match, 1, true) then
					if not head then table.insert(items, { kind = "header", height = 24, text = c.name }) end
					head = true
					odd = not odd
					table.insert(items, statItem(e, odd))
				end
			end
		end
		-- As stock: a category's own statistics, then its sub-categories' under their headings.
		local function walk(c, match)
			add(c, match)
			for _, child in ipairs(c.children) do walk(child, match) end
		end
		if text ~= "" then
			for _, c in ipairs(top) do walk(c, text) end
		elseif selected then
			walk(byId[selected])
		end
		if #items == 0 then table.insert(items, { kind = "note", height = 40, text = text ~= "" and "Nothing matches." or "Nothing here." }) end
		rail:Set(top, text == "" and selected or nil)
		list:Set(items, keepScroll)
	end

	local function load()
		if not page.Ready() then return end
		local function values_()
			loadStatistics(function (v)
				failed = v == nil
				values = v or values
				if panel:IsVisible() then render(true) end
			end)
		end
		if A.entries then
			render(true)
			values_()
			return
		end
		page.Say("Loading statistics...")
		A.Load(function (ok)
			if not ok then page.Say("The statistics couldn't be loaded. Try again in a moment with /journal refresh.") return end
			if panel:IsVisible() then render() end
			values_()
		end)
	end
	panel.Load = load
	J.On("READY", function () if panel:IsVisible() then load() end end)
	J.On("CACHE_RESET", function () if panel:IsVisible() then load() end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Note_01",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})
