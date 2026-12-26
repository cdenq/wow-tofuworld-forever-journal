-- The journal window: one tab along the bottom per part of the journal, as retail's Collections
-- window has. Dungeons and Raids are laid out like retail's Adventure Guide: a navigation bar
-- across the top (Home > tier > instance > boss) with a search box, and below it either the
-- instance list (InstanceList.lua) or an instance's page (Instance.lua). Mounts, Pets and Toys
-- are Collections.lua's; other addons can add tabs of their own (Journal.RegisterTab, below).
-- A stock Blizzard dialog frame, skinned by DragonUI when it's loaded. Drag it by the title bar;
-- it remembers where it was put.

local J = Journal

-- Tofu (Shell): 980 x 640, up from upstream's 900 x 580 (Chris, 2026-12-21).
local WIDTH, HEIGHT = 980, 640

-- 3.3.5 has no SetShown.
local function setShown(region, shown) if shown then region:Show() else region:Hide() end end
J.SetShown = setShown

local frame = CreateFrame("Frame", "JournalFrame", UIParent)
frame:SetSize(WIDTH, HEIGHT)
frame:EnableMouse(true)
frame:SetToplevel(true)
frame:SetMovable(true)
frame:SetClampedToScreen(true)
frame:SetFrameStrata("HIGH")
frame:Hide()
table.insert(UISpecialFrames, "JournalFrame")
J.frame = frame

local function placeFrame()
	frame:ClearAllPoints()
	local p = JournalDB and JournalDB.position
	if p then
		frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
	end
end

J.On("RESET_POSITION", function ()
	JournalDB.position = nil
	placeFrame()
end)

-- No portrait: the title and the tabs already say which window this is.
local dragon, contentTop = J.DressWindow(frame, {
	closeName = "JournalFrameCloseButton",
	onMoved = function ()
		local point, _, relativePoint, x, y = frame:GetPoint(1)
		JournalDB.position = { point, relativePoint, x, y }
	end,
})
frame:SetTitleText("Journal")
J.dragon = dragon

-- Tofu (Shell, PvP silo build 1): a slot at the left end of the title bar. The Back button (TofuHistory.lua), the master view's button, and the Filter button sit in it; a tab puts nothing of its own there. Stock and "Open with" sit at the right end (TofuRedirect.lua).
local titleLeft = CreateFrame("Frame", nil, frame.chrome or frame)
titleLeft:SetSize(dragon and 330 or 280, 22)
titleLeft:SetPoint("TOPLEFT", frame, "TOPLEFT", dragon and 8 or 14, dragon and -1 or -8)
titleLeft:SetFrameLevel(frame:GetFrameLevel() + 40)
J.titleLeft = titleLeft

-- Tofu (Shell S1): the sub-tab row sits where the content area used to start, and the content area starts one row lower, for every tab alike, so no tab's layout changes size when it moves between top tabs.
local SUBBAR_H = 28
local subBar = CreateFrame("Frame", nil, frame)
subBar:SetPoint("TOPLEFT", frame, "TOPLEFT", dragon and 10 or 16, contentTop - (dragon and 8 or 0))
subBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", dragon and -10 or -16, contentTop - (dragon and 8 or 0))
subBar:SetHeight(SUBBAR_H)
-- Above the pane, so the sub-tabs sit on its top edge.
subBar:SetFrameLevel(frame:GetFrameLevel() + 3)
J.subBar = subBar

-- Tofu (Shell): a bordered pane under the sub-tabs that holds every tab's content, with the sub-tabs on its top edge (Chris, 2026-12-21). The stock tabs overlap its border by 2 pixels, as the Interface Options tabs do on their box.
local pane = J.CreateInset(frame)
pane:SetPoint("TOPLEFT", frame, "TOPLEFT", dragon and 10 or 16, contentTop - (dragon and 8 or 0) - SUBBAR_H + (dragon and 0 or 2))
pane:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", dragon and -10 or -16, dragon and 10 or 16)
pane:SetFrameLevel(frame:GetFrameLevel() + 1)
J.pane = pane

-- The content area: inside the pane's border, so no tab draws over it.
local PANE_INSET = dragon and 4 or 6
local content = CreateFrame("Frame", nil, frame)
content:SetPoint("TOPLEFT", pane, "TOPLEFT", PANE_INSET, -PANE_INSET)
content:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -PANE_INSET, PANE_INSET)
content:SetFrameLevel(frame:GetFrameLevel() + 2)
J.content = content

-----------------------------------------
-- Tofu (Shell): the master view's button, at the left of the title bar: whose progress every page shows (Account, Horde, Alliance, or Character), one choice per character (J.MasterView in Widgets.lua). A sub-tab lists the views it can show with J.RegisterViews; the others are grayed in the menu, and the page shows its nearest view (J.ViewFor). On a sub-tab with none registered the button is grayed (Chris, 2026-12-21).

local VIEW_COLOR = { E = "ffd200", H = "ff5a4a", A = "6aa8ff", C = "ffffff" }
local VIEW_TEXT = { E = "all your characters", H = "your Horde characters", A = "your Alliance characters", C = "this character only" }

local viewButton = J.CreateDropdown(titleLeft, 150, function ()
	local key = J.view.section
	local views = J.ViewsOf(key) or {}
	local shown = J.ViewFor(key)
	local items = { { text = "Whose progress to show", isTitle = true, notCheckable = true } }
	for _, v in ipairs(J.VIEW_ORDER) do
		local on = views[v] and true or false
		table.insert(items, {
			text = on and ("|cff" .. VIEW_COLOR[v] .. J.VIEW_NAMES[v] .. "|r  |cff9d9d9d" .. VIEW_TEXT[v] .. "|r") or (J.VIEW_NAMES[v] .. "  (not on this page)"),
			checked = shown == v, disabled = not on,
			func = function () J.SetMasterView(v) end,
		})
	end
	return items
end)
viewButton:SetPoint("LEFT", titleLeft, "LEFT", 0, 0)
J.viewButton = viewButton

local function updateViewButton()
	local key = J.view and J.view.section
	if J.ViewsOf(key) then
		local v = J.ViewFor(key)
		viewButton:SetText("Viewing: |cff" .. VIEW_COLOR[v] .. J.VIEW_NAMES[v] .. "|r")
		J.SetEnabled(viewButton, true)
	else
		viewButton:SetText("One view on this page")
		J.SetEnabled(viewButton, false)
	end
end
if viewButton.SetMotionScriptsWhileDisabled then viewButton:SetMotionScriptsWhileDisabled(true) end
viewButton:SetScript("OnEnter", function (self)
	local key = J.view and J.view.section
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
	GameTooltip:AddLine("Whose progress to show")
	if not J.ViewsOf(key) then
		GameTooltip:AddLine("This page shows one view only, so the choice doesn't change it.", 1, 1, 1, true)
	else
		local chosen, shown = J.MasterView(), J.ViewFor(key)
		GameTooltip:AddLine("Every page follows this choice, which is kept for this character.", 1, 1, 1, true)
		if chosen ~= shown then
			GameTooltip:AddLine("You chose " .. J.VIEW_NAMES[chosen] .. ". This page has no " .. J.VIEW_NAMES[chosen] .. " view, so it shows " .. J.VIEW_NAMES[shown] .. ".", 1, 0.82, 0, true)
		end
	end
	GameTooltip:Show()
end)
viewButton:SetScript("OnLeave", function () GameTooltip:Hide() end)
J.On("VIEW", updateViewButton)
J.On("MASTER_VIEW", updateViewButton)
J.On("LOGIN", updateViewButton)
frame:HookScript("OnShow", updateViewButton)

-- Tofu (Shell, K16): the Filter button, right of the view button, in the same spot on every sub-tab (Chris, 2026-12-23). Each sub-tab gives it its own categories (J.RegisterFilter, Widgets.lua); on one with none it is grayed. It reads "Filter (on)" while a choice differs from the page's default.
--   J.UpdateFilterButton()      after a category's when() changes (a page's own sections); it also runs at every sub-tab change and FILTER_CHANGED

local MENU_PAD, MENU_ROW, MENU_HEAD, MENU_TOP, MENU_GAP, MENU_COLUMN = 12, 20, 20, 32, 6, 440

local filterButton = J.CreateDropdown(titleLeft, 90)
filterButton:SetPoint("LEFT", viewButton, "RIGHT", 6, 0)
filterButton:SetText("Filter")
if filterButton.SetMotionScriptsWhileDisabled then filterButton:SetMotionScriptsWhileDisabled(true) end
J.filterButton = filterButton

-- The menu: Show all and Reset to default side by side, then the categories as checks under their gold section titles, in a second column when one gets too tall. It stays open while the player ticks; a click outside it closes it.
local filterMenu = CreateFrame("Frame", "JournalFilterMenu", frame)
filterMenu:SetFrameStrata("DIALOG")
filterMenu:SetFrameLevel(20)
filterMenu:SetPoint("TOPLEFT", filterButton, "BOTTOMLEFT", 0, -2)
filterMenu:SetClampedToScreen(true)
filterMenu:EnableMouse(true)
filterMenu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
filterMenu:SetBackdropColor(0.04, 0.03, 0.02, 1)
filterMenu:SetBackdropBorderColor(0.69, 0.55, 0.31, 1)
filterMenu:Hide()
J.filterMenu = filterMenu

local filterCatcher = CreateFrame("Button", nil, UIParent)
filterCatcher:SetFrameStrata("DIALOG")
filterCatcher:SetFrameLevel(1)
filterCatcher:SetAllPoints(UIParent)
filterCatcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
filterCatcher:SetScript("OnClick", function () filterMenu:Hide() end)
filterCatcher:Hide()

local showAllButton = J.CreateButton(filterMenu, "Show all", 100, 20)
showAllButton:SetScript("OnClick", function () J.ShowAll(filterMenu.key) end)
local resetButton = J.CreateButton(filterMenu, "Reset to default", 100, 20)
resetButton:SetScript("OnClick", function () J.ResetFilters(filterMenu.key) end)

local menuHeads = J.CreatePool(function () return filterMenu:CreateFontString(nil, "OVERLAY", "GameFontNormal") end)
local menuChecks = J.CreatePool(function ()
	local cb = J.CreateCheck(filterMenu, "")
	cb:SetSize(20, 20)
	cb:SetScript("OnClick", function (self)
		if IsShiftKeyDown() then
			J.ShowOnly(filterMenu.key, self.cat.key)
			self:SetChecked(J.FilterShown(filterMenu.key, self.cat.key)) -- already the only one: nothing changed, so nothing draws the check again
		else
			J.SetFilterShown(filterMenu.key, self.cat.key, self:GetChecked() and true or false)
		end
	end)
	cb:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.cat.text)
		if self.cat.tip then GameTooltip:AddLine(self.cat.tip, 1, 1, 1, true) end
		GameTooltip:AddLine("Shift-click: only this one" .. (self.cat.section and (" under " .. self.cat.section) or "") .. ".", 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	cb:SetScript("OnLeave", function () GameTooltip:Hide() end)
	return cb
end)

-- The categories that apply now, grouped: { { title, cats }, ... } in the order given.
local function filterSections(key)
	local out, byTitle = {}, {}
	for _, c in ipairs(J.FilterOf(key) or {}) do
		if not c.when or c.when() then
			local title = c.section or ""
			if not byTitle[title] then
				byTitle[title] = { title = title, cats = {} }
				table.insert(out, byTitle[title])
			end
			table.insert(byTitle[title].cats, c)
		end
	end
	return out
end

local shownChecks = {}

local function layoutFilterMenu()
	menuHeads:Reset()
	menuChecks:Reset()
	shownChecks = {}
	local x, y, columnWidth, height = MENU_PAD, -MENU_TOP - MENU_PAD, 120, 0
	for _, s in ipairs(filterSections(filterMenu.key)) do
		local tall = (s.title ~= "" and MENU_HEAD or 0) + #s.cats * MENU_ROW + MENU_GAP
		if -y + tall > MENU_COLUMN and -y > MENU_TOP + MENU_PAD then
			x, y, columnWidth = x + columnWidth + MENU_PAD, -MENU_TOP - MENU_PAD, 120
		end
		if s.title ~= "" then
			local fs = menuHeads:Get()
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", filterMenu, "TOPLEFT", x, y - 3)
			fs:SetText(s.title)
			columnWidth = math.max(columnWidth, math.ceil(fs:GetStringWidth() or 0))
			y = y - MENU_HEAD
		end
		for _, c in ipairs(s.cats) do
			local cb = menuChecks:Get()
			cb.cat = c
			cb.label:SetText(c.text)
			cb:ClearAllPoints()
			cb:SetPoint("TOPLEFT", filterMenu, "TOPLEFT", x, y)
			local w = math.ceil(cb.label:GetStringWidth() or 0)
			cb:SetHitRectInsets(0, -w - 4, 0, 0)
			cb:SetChecked(J.FilterShown(filterMenu.key, c.key))
			table.insert(shownChecks, cb)
			columnWidth = math.max(columnWidth, w + 26)
			y = y - MENU_ROW
		end
		y = y - MENU_GAP
		height = math.max(height, -y)
	end
	local width = math.max(x + columnWidth + MENU_PAD, 240)
	filterMenu:SetSize(width, height + MENU_PAD - MENU_GAP)
	local half = math.floor((width - 2 * MENU_PAD - 6) / 2)
	showAllButton:SetWidth(half)
	showAllButton:SetPoint("TOPLEFT", filterMenu, "TOPLEFT", MENU_PAD, -MENU_PAD)
	resetButton:SetWidth(half)
	resetButton:SetPoint("TOPRIGHT", filterMenu, "TOPRIGHT", -MENU_PAD, -MENU_PAD)
end

filterMenu:SetScript("OnHide", function (self)
	self:Hide() -- also when the window closed over it, so it isn't open the next time
	filterCatcher:Hide()
end)

filterButton:SetScript("OnClick", function ()
	if filterMenu:IsShown() then filterMenu:Hide() return end
	local key = J.view and J.view.section
	if not J.FilterOf(key) then return end
	CloseDropDownMenus()
	filterMenu.key = key
	layoutFilterMenu()
	filterCatcher:Show()
	filterMenu:Show()
end)

local function updateFilterButton()
	local key = J.view and J.view.section
	local cats = J.FilterOf(key)
	if filterMenu:IsShown() and filterMenu.key ~= key then filterMenu:Hide() end
	J.SetEnabled(filterButton, cats ~= nil)
	filterButton:SetText(cats and #J.FiltersChanged(key) > 0 and "Filter |cff40ff40(on)|r" or "Filter")
end
J.UpdateFilterButton = updateFilterButton

filterButton:SetScript("OnEnter", function (self)
	local key = J.view and J.view.section
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
	GameTooltip:AddLine("Filter")
	if not J.FilterOf(key) then
		GameTooltip:AddLine("This page has no filter.", 1, 1, 1, true)
	else
		GameTooltip:AddLine("Picks which entries this page lists. Kept for this character.", 1, 1, 1, true)
		local hidden, added = {}, {}
		for _, c in ipairs(J.FiltersChanged(key)) do table.insert(c.default == false and added or hidden, c.text) end
		if #hidden > 0 then GameTooltip:AddLine("Hidden now: " .. table.concat(hidden, ", "), 1, 0.82, 0, true) end
		if #added > 0 then GameTooltip:AddLine("Shown too: " .. table.concat(added, ", "), 0.25, 1, 0.25, true) end
	end
	GameTooltip:Show()
end)
filterButton:SetScript("OnLeave", function () GameTooltip:Hide() end)

J.On("FILTER_CHANGED", function (scope)
	if filterMenu:IsShown() and filterMenu.key == scope then
		for _, cb in ipairs(shownChecks) do cb:SetChecked(J.FilterShown(scope, cb.cat.key)) end
	end
	updateFilterButton()
end)
J.On("VIEW", updateFilterButton)
J.On("LOGIN", updateFilterButton)
frame:HookScript("OnShow", updateFilterButton)

-----------------------------------------
-- Tofu (Shell): J.RefreshTitleSync() refreshes the Sync row on screen (J.CreateSyncBar, Widgets.lua), after anything its spec reads changes; it also runs at every sub-tab change and MASTER_VIEW.

function J.RefreshTitleSync()
	for _, bar in ipairs(J.syncBars) do
		if bar:IsVisible() then bar:Refresh() end
	end
end

J.On("VIEW", J.RefreshTitleSync)
J.On("MASTER_VIEW", J.RefreshTitleSync)
J.UpdateViewButton = updateViewButton

-- Dungeons and Raids share this panel: the navigation bar and the pages under it.
local dungeonPanel = CreateFrame("Frame", nil, content)
dungeonPanel:SetAllPoints(content)
dungeonPanel:Hide()
J.dungeonPanel = dungeonPanel

-----------------------------------------
-- view state: which window tab (section), and in Dungeons and Raids which page, tier, instance,
-- boss, tab and difficulty; collection = the last of Mounts and Pets shown

J.view = { section = "dungeons", page = "home", tier = 0, raids = false, instance = nil, boss = nil, variant = nil,
	tab = "overview" }

local function saveView()
	if JournalCharDB then
		local v = J.view
		JournalCharDB.view = { section = v.section, page = v.page, tier = v.tier, raids = v.raids, instance = v.instance,
			boss = v.boss, variant = v.variant, tab = v.tab, collection = v.collection, lastSub = v.lastSub }
	end
end

-- Moves the journal somewhere: J.Show({ page = "instance", instance = 6, boss = 3, tab = "loot" }).
-- Fields left out keep their value, except that a new instance clears the boss and difficulty.
function J.Show(changes)
	local v = J.view
	J.RecordStep(changes) -- Tofu: the Back button's history (TofuHistory.lua)
	if changes.instance and changes.instance ~= v.instance then
		v.boss = nil
		v.variant = nil
		v.lootFilterBoss = nil
	end
	for k, val in pairs(changes) do v[k] = val end
	if changes.boss == false then v.boss = nil end
	-- Raids and dungeons are tabs of their own.
	if changes.raids ~= nil and (v.section == "dungeons" or v.section == "raids") then
		v.section = v.raids and "raids" or "dungeons"
	end
	if v.section == "mounts" or v.section == "pets" then v.collection = v.section end
	saveView()
	J.Fire("VIEW")
end

-----------------------------------------
-- navigation bar

local nav = CreateFrame("Frame", nil, dungeonPanel)
nav:SetPoint("TOPLEFT", dungeonPanel, "TOPLEFT", 0, 0)
nav:SetPoint("TOPRIGHT", dungeonPanel, "TOPRIGHT", 0, 0)
nav:SetHeight(26)
J.nav = nav

local navBg = J.CreateInset(nav)
navBg:SetAllPoints(nav)

local crumbs = {}
local function crumb(i)
	if crumbs[i] then return crumbs[i] end
	local b = CreateFrame("Button", nil, nav)
	b:SetHeight(22)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	b.text:SetPoint("LEFT", b, "LEFT", 6, 0)
	b.arrow = b:CreateTexture(nil, "OVERLAY")
	b.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
	b.arrow:SetSize(10, 12)
	b.arrow:SetPoint("LEFT", b.text, "RIGHT", 6, 0)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	hl:SetBlendMode("ADD")
	hl:SetAllPoints(b)
	b:SetScript("OnClick", function (self) if self.go then self.go() end end)
	crumbs[i] = b
	return b
end

local homeButton = J.CreateButton(nav, "Home", 64, 20)
homeButton:SetPoint("LEFT", nav, "LEFT", 4, 0)
homeButton:SetScript("OnClick", function () J.Show({ page = "home" }) end)

local function setCrumbs(list)
	local anchor = homeButton
	for i, c in ipairs(list) do
		local b = crumb(i)
		b.text:SetText(c.text)
		b.go = c.go
		b:SetWidth(b.text:GetStringWidth() + 26)
		b:ClearAllPoints()
		b:SetPoint("LEFT", anchor, "RIGHT", i == 1 and 6 or 0, 0)
		setShown(b.arrow, i < #list)
		if i == #list then b.text:SetTextColor(1, 1, 1) else b.text:SetTextColor(1, 0.82, 0) end
		b:Show()
		anchor = b
	end
	for i = #list + 1, #crumbs do crumbs[i]:Hide() end
end

function J.UpdateCrumbs()
	local v = J.view
	local list = {}
	if v.page == "home" or v.page == "instance" then
		local tier = v.tier or 0
		table.insert(list, { text = J.EXPANSIONS[tier] or "", go = function () J.Show({ page = "home" }) end })
	end
	if v.page == "instance" then
		local inst = J.Instance(v.instance)
		if inst then
			table.insert(list, { text = inst.name, go = function () J.Show({ boss = false, tab = "overview" }) end })
			if v.boss and J.currentBosses then
				for _, b in ipairs(J.currentBosses) do
					if b.key == v.boss then table.insert(list, { text = b.name }) break end
				end
			end
		end
	end
	setCrumbs(list)
end

-----------------------------------------
-- search: instances, bosses and loot by name, answered by the server

local search = J.CreateEditBox(nav, 190)
search:SetPoint("RIGHT", nav, "RIGHT", -8, 0)
search:SetTextInsets(16, 4, 0, 0)
do
	local glass = search:CreateTexture(nil, "OVERLAY")
	glass:SetTexture("Interface\\Minimap\\Tracking\\None")
	glass:SetSize(14, 14)
	glass:SetPoint("LEFT", search, "LEFT", 0, 0)
	glass:SetVertexColor(0.7, 0.7, 0.7)
	search.hint = search:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	search.hint:SetPoint("LEFT", search, "LEFT", 17, 0)
	search.hint:SetText("Search bosses, dungeons, loot")
	search.hint:SetTextColor(0.6, 0.6, 0.6)
	if dragon then
		local edge = CreateFrame("Frame", nil, search)
		edge:SetPoint("TOPLEFT", search, "TOPLEFT", -6, 3)
		edge:SetPoint("BOTTOMRIGHT", search, "BOTTOMRIGHT", 2, -3)
		edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
		edge:SetBackdropBorderColor(0.75, 0.6, 0.25, 1)
		edge:EnableMouse(false)
	end
end
J.searchBox = search

local results = CreateFrame("Frame", nil, frame)
results:SetPoint("TOPRIGHT", search, "BOTTOMRIGHT", 4, -2)
results:SetWidth(330)
results:SetFrameLevel(frame:GetFrameLevel() + 60)
results:SetBackdrop({
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
if dragon then
	results:SetBackdropColor(0, 0, 0, 0.92)
else
	-- GameTooltip's own colours.
	results:SetBackdropColor(TOOLTIP_DEFAULT_BACKGROUND_COLOR.r, TOOLTIP_DEFAULT_BACKGROUND_COLOR.g,
		TOOLTIP_DEFAULT_BACKGROUND_COLOR.b)
	results:SetBackdropBorderColor(TOOLTIP_DEFAULT_COLOR.r, TOOLTIP_DEFAULT_COLOR.g, TOOLTIP_DEFAULT_COLOR.b)
end
results:EnableMouse(true)
results:Hide()

local MAX_RESULTS = 12
local resultRows = {}
for i = 1, MAX_RESULTS do
	local b = CreateFrame("Button", nil, results)
	b:SetHeight(28)
	b:SetPoint("TOPLEFT", results, "TOPLEFT", 6, -6 - (i - 1) * 28)
	b:SetPoint("RIGHT", results, "RIGHT", -6, 0)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(22, 22)
	b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.text:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, 1)
	b.text:SetPoint("RIGHT", b, "RIGHT", -4, 0)
	b.text:SetJustifyH("LEFT")
	b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	b.sub:SetPoint("TOPLEFT", b.text, "BOTTOMLEFT", 0, -1)
	b.sub:SetPoint("RIGHT", b, "RIGHT", -4, 0)
	b.sub:SetJustifyH("LEFT")
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	hl:SetBlendMode("ADD")
	hl:SetAllPoints(b)
	b:SetScript("OnClick", function (self)
		results:Hide()
		search:ClearFocus()
		if self.go then self.go() end
	end)
	b:SetScript("OnEnter", function (self)
		if self.item then J.ShowItemTooltip(self, self.item) end
	end)
	b:SetScript("OnLeave", function () GameTooltip:Hide() end)
	resultRows[i] = b
end
local noResults = results:CreateFontString(nil, "OVERLAY", "GameFontDisable")
noResults:SetPoint("TOP", results, "TOP", 0, -12)

local function showResults(list, text)
	if not search:HasFocus() and search:GetText() == "" then results:Hide() return end
	list = list or {}
	J.LoadInstances(function (byId)
		local shown = 0
		for _, r in ipairs(list) do
			if shown >= MAX_RESULTS then break end
			local inst = byId and byId[r.instance]
			if inst then
				shown = shown + 1
				local b = resultRows[shown]
				b.item = nil
				if r.kind == "I" then
					b.icon:SetTexture(inst.texture and ("Interface\\LFGFrame\\LFGIcon-" .. inst.texture) or "Interface\\Icons\\INV_Misc_Map_01")
					b.icon:SetTexCoord(0, 1, 0, 1)
					b.text:SetText(inst.name)
					b.text:SetTextColor(1, 0.82, 0)
					b.sub:SetText((inst.raid and "Raid" or "Dungeon") .. ", " .. J.LevelText(inst):lower())
					b.go = function () J.OpenInstance(inst.id) end
				elseif r.kind == "B" then
					b.icon:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
					b.icon:SetTexCoord(0, 1, 0, 1)
					b.text:SetText("Boss")
					b.text:SetTextColor(1, 1, 1)
					b.sub:SetText(inst.name)
					b.go = function () J.OpenInstance(inst.id, { boss = r.boss }) end
					J.LoadBosses(inst, function (bosses)
						for _, boss in ipairs(bosses or {}) do
							if boss.key == r.boss then b.text:SetText(boss.name) end
						end
					end)
				else
					b.item = r.item
					b.icon:SetTexture(J.ItemIcon(r.item))
					b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
					local name = GetItemInfo(r.item)
					local cr, cg, cb = J.QualityColor(r.quality)
					b.text:SetText(name or ("item " .. r.item))
					b.text:SetTextColor(cr, cg, cb)
					b.sub:SetText(J.Chance(r.chance) .. " - " .. inst.name)
					if not name then J.QueryItem(r.item) end
					b.go = function () J.OpenInstance(inst.id, { boss = r.boss, variant = r.variant, tab = "loot" }) end
					J.LoadBosses(inst, function (bosses)
						for _, boss in ipairs(bosses or {}) do
							if boss.key == r.boss then b.sub:SetText(J.Chance(r.chance) .. " - " .. boss.name .. ", " .. inst.name) end
						end
					end)
				end
				b:Show()
			end
		end
		for i = shown + 1, MAX_RESULTS do resultRows[i]:Hide() end
		if shown == 0 then
			noResults:SetText(#text < 3 and "Type at least 3 letters" or "Nothing found")
			noResults:Show()
			results:SetHeight(36)
		else
			noResults:Hide()
			results:SetHeight(12 + shown * 28)
		end
		results:Show()
	end)
end

local lastText = ""
search:SetScript("OnTextChanged", function (self)
	local text = self:GetText() or ""
	setShown(self.hint, text == "" and not self:HasFocus())
	if text == lastText then return end
	lastText = text
	if text == "" then results:Hide() return end
	J.Debounce("search", 0.35, function ()
		if search:GetText() ~= text then return end
		if #text < 3 then showResults({}, text) return end
		J.Search(text, function (list) if search:GetText() == text then showResults(list, text) end end)
	end)
end)
search:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
search:SetScript("OnEditFocusLost", function (self)
	setShown(self.hint, (self:GetText() or "") == "")
	J.After(0.2, function () if not search:HasFocus() then results:Hide() end end)
end)
search:SetScript("OnEscapePressed", function (self)
	self:SetText("")
	self:ClearFocus()
	results:Hide()
end)

J.On("SEARCH", function (text)
	search:SetText(text or "")
	search:SetFocus()
end)

-----------------------------------------
-- pages

local pageArea = CreateFrame("Frame", nil, dungeonPanel)
pageArea:SetPoint("TOPLEFT", nav, "BOTTOMLEFT", 0, -6)
pageArea:SetPoint("BOTTOMRIGHT", dungeonPanel, "BOTTOMRIGHT", 0, 0)
J.pageArea = pageArea

local status = pageArea:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
status:SetPoint("CENTER", pageArea, "CENTER", 0, 20)
status:SetWidth(520)
local statusSub = pageArea:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
statusSub:SetPoint("TOP", status, "BOTTOM", 0, -10)
statusSub:SetWidth(520)

local function showStatus(title, sub)
	status:SetText(title or "")
	statusSub:SetText(sub or "")
	setShown(status, title ~= nil)
	setShown(statusSub, title ~= nil)
end
J.ShowStatus = showStatus

-- What a tab shows while the server hasn't answered, or never will: nil once it has.
function J.ServerStatus()
	if J.serverReady then return nil end
	if J.noServer then
		return "The journal needs the realm's journal module",
			"This realm doesn't answer the Journal yet (mod-forever-journal). Ask the realm's admin, or try again with /journal refresh."
	end
	return "Opening the journal..."
end

local pages = {}
function J.RegisterPage(name, page)
	pages[name] = page
	page:Hide()
end

local function refreshDungeons()
	if not frame:IsShown() or not dungeonPanel:IsShown() then return end
	local title, sub = J.ServerStatus()
	if title then
		for _, p in pairs(pages) do p:Hide() end
		showStatus(title, sub)
		return
	end
	showStatus(nil)
	J.LoadInstances(function (byId)
		if not byId then
			showStatus("The journal couldn't be loaded", "Try again in a moment with /journal refresh.")
			return
		end
		local v = J.view
		if v.page == "instance" and not byId[v.instance] then v.page = "home" end
		for name, p in pairs(pages) do
			if name == v.page then p:Show() ; if p.Refresh then p:Refresh() end else p:Hide() end
		end
		J.UpdateCrumbs()
	end)
end

-----------------------------------------
-- the window's tabs (sections)
--
-- Every part of the journal is a section. Built-in sections come first; other addons add theirs
-- with Journal.RegisterTab:
--
--   Journal.RegisterTab({
--       key = "beasts",            -- unique; Journal.OpenTab("beasts") opens the journal on it
--       name = "Beasts",           -- the tab's text, and the window title while it's shown
--       order = 60,                -- place among the tabs (built-in: 10-50)
--       icon = "Interface\\Icons\\Ability_Hunter_BeastTaming",   -- (unused since the window lost its portrait)
--       build = function (panel) end,    -- once, the first time the tab is shown
--       onShow = function (panel) end,   -- every time it's shown (optional)
--       onHide = function (panel) end,   -- (optional)
--       available = function () end,     -- false hides the tab; asked again when the server answers (optional)
--   })
--
-- Tofu Worldview fork (Shell S1): two levels. The top tabs hang along the bottom of the window (J.TOP_TABS in TofuTabs.lua: Achievements, World, PvE, PvP, Collections, Professions, Info); the shown top tab's sections are a row of sub-tabs under the window title. J.TAB_GROUP places each section key; a key with no row goes under Info, after Info's own, ordered by order. A top tab shows while one of its sections is registered and opens the one last shown under it (per character, J.view.lastSub), else its first. J.view.section stays the section's key, so Journal.OpenTab, J.OpenSection, and every slash command open the right top tab by themselves.
--
-- panel fills the window's content area. Journal.API tells registrants which version of this
-- interface they talk to: 2 adds Journal.OpenQuest (QuestTab.lua), 3 Journal.InstanceLevels and
-- Journal.OnInstanceLevels (Data.lua), 4 Journal.CreatureQuestDrops and Journal.OnCreatureQuestDrops
-- (Data.lua).

Journal.API = 4

local sections = {}
local tops, topByKey = {}, {}
local tabCount = 0
local loggedUnmapped = {}
-- The factions in the order every split count shows them, and their colors for tooltip lines.
local SIDES = { "H", "A" }
local SIDE_RGB = { H = { 1, 0.35, 0.29 }, A = { 0.42, 0.66, 1 } }

local function groupOf(key)
	local g = J.TAB_GROUP and J.TAB_GROUP[key]
	if g then return g.top, g.rank end
	return J.TOP_TAB_DEFAULT or "info", 1000
end
J.TopTabOf = function (key) return (groupOf(key)) end
-- A section's name on its sub-tab, or nil while it has none (not registered, or turned off by the server).
function J.SectionName(key)
	local s = sections[key]
	return s and s.listed and s.name or nil
end

local function sortSubs(list)
	table.sort(list, function (a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		if a.order ~= b.order then return a.order < b.order end
		return a.key < b.key
	end)
end

-- Top tabs along the bottom: only those with a section, in J.TOP_TABS order.
local function layoutTabs()
	local prev
	for _, t in ipairs(tops) do
		t.tab:ClearAllPoints()
		if #t.subs > 0 then
			if prev then
				t.tab:SetPoint("TOPLEFT", prev.tab, "TOPRIGHT", dragon and 1 or -15, 0)
			else
				t.tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 11, dragon and 2 or 4)
			end
			t.tab:Show()
			prev = t
		else
			t.tab:Hide()
		end
	end
end

-- The sub-tab row of the shown top tab. A top tab with one section still shows it, so every tab's content area is the same size.
local SUB_GAP = 4
local function layoutSubs(top)
	for _, t in ipairs(tops) do
		for _, s in ipairs(t.subs) do
			if t ~= top then s.subTab:Hide() end
		end
	end
	if not top then return end
	local prev
	for _, s in ipairs(top.subs) do
		s.subTab:ClearAllPoints()
		if prev then
			s.subTab:SetPoint("LEFT", prev.subTab, "RIGHT", dragon and SUB_GAP or -SUB_GAP * 2, 0)
		else
			s.subTab:SetPoint("BOTTOMLEFT", subBar, "BOTTOMLEFT", 2, dragon and 4 or 0)
		end
		s.subTab:Show()
		prev = s
	end
end

-- Colors a tab's own art green while it is complete: its slices tinted, and the same slices once more on top, added, because the stock art is too dark for a tint alone. Called after the tab was selected or deselected, which decides which slices show.
local TAB_SLICES = { "Left", "Middle", "Right", "LeftDisabled", "MiddleDisabled", "RightDisabled" }
local function paintTab(tab, complete)
	complete = complete and true or false
	if not complete and not tab.greened then return end
	tab.greened = complete
	local r, g, b = 1, 1, 1
	if complete then r, g, b = 0.45, 1, 0.45 end
	local name = tab:GetName()
	if not (name and _G[name .. "Middle"]) then -- DragonUI's sub-tabs are plain buttons
		for _, region in ipairs({ tab:GetRegions() }) do
			if region:GetObjectType() == "Texture" then region:SetVertexColor(r, g, b) end
		end
		return
	end
	tab.glow = tab.glow or {}
	for _, slice in ipairs(TAB_SLICES) do
		local art = _G[name .. slice]
		if art then
			art:SetVertexColor(r, g, b)
			local glow = tab.glow[slice]
			if not glow then
				glow = tab:CreateTexture(nil, "BORDER")
				glow:SetTexture(art:GetTexture())
				glow:SetTexCoord(art:GetTexCoord())
				glow:SetAllPoints(art)
				glow:SetBlendMode("ADD")
				glow:SetVertexColor(0.1, 0.8, 0.1)
				tab.glow[slice] = glow
			end
			setShown(glow, complete and art:IsShown())
		end
	end
end

local labelSub, fitSubs, titleText, askProgress -- defined below, after the sections table is filled
local function updateTabs()
	local current = sections[J.view.section]
	local currentTop = current and topByKey[current.top]
	for _, t in ipairs(tops) do
		if t == currentTop then PanelTemplates_SelectTab(t.tab) else PanelTemplates_DeselectTab(t.tab) end
	end
	if currentTop then fitSubs(currentTop) else layoutSubs(nil) end
	if currentTop then
		for _, s in ipairs(currentTop.subs) do
			s.subTab:SetSelected(s == current)
			paintTab(s.subTab, s.progress and s.progress.complete)
		end
	end
	for _, t in ipairs(tops) do paintTab(t.tab, t.complete) end
end

local function makeTopTab(def)
	tabCount = tabCount + 1
	local tab = CreateFrame("Button", "JournalFrameTab" .. tabCount, frame, "CharacterFrameTabButtonTemplate")
	tab:SetID(tabCount)
	tab:SetText(def.name)
	PanelTemplates_TabResize(tab, 0)
	local _, CP = J.Dragon()
	if CP and CP.ReskinTab then
		pcall(CP.ReskinTab, tab)
		-- Every tab's OnShow runs PanelTemplates_TabResize, which sizes for Blizzard's 20px caps,
		-- not DragonUI's 35px ones: each tab grew by 30px and the strip ran past the window's
		-- edge. DragonUI's resize hook calls this to size and chain a strip that isn't its own.
		tab._duiRelayout = function ()
			for _, o in ipairs(tops) do pcall(CP.ReskinTab, o.tab) end
			layoutTabs()
		end
	end
	local t = { key = def.key, name = def.name, tab = tab, subs = {} }
	tab:SetScript("OnClick", function ()
		PlaySound("igCharacterInfoTab")
		J.OpenTop(t.key, true)
	end)
	tab:Hide()
	table.insert(tops, t)
	topByKey[t.key] = t
	return t
end

for _, def in ipairs(J.TOP_TABS or {}) do makeTopTab(def) end
if not topByKey[J.TOP_TAB_DEFAULT or "info"] then makeTopTab({ key = J.TOP_TAB_DEFAULT or "info", name = "Info" }) end

-- Takes a section whose available() says no out of its top tab's row, and puts it back once it says yes. Its panel and its place stay.
local function applyAvailable()
	local changed = false
	for _, s in pairs(sections) do
		if s.available then
			local wanted = s.available() and true or false
			if wanted ~= s.listed then
				s.listed = wanted
				changed = true
				local subs = topByKey[s.top].subs
				if wanted then
					table.insert(subs, s)
					sortSubs(subs)
				else
					for i, other in ipairs(subs) do if other == s then table.remove(subs, i) break end end
					s.subTab:Hide()
				end
			end
		end
	end
	if not changed then return end
	layoutTabs()
	updateTabs()
end

local function addSection(spec)
	assert(type(spec) == "table" and type(spec.key) == "string" and type(spec.name) == "string",
		"Journal.RegisterTab needs a key and a name")
	if sections[spec.key] then return sections[spec.key].panel end
	local s = {
		key = spec.key, name = spec.name, order = tonumber(spec.order) or 100, icon = spec.icon, build = spec.build,
		onShow = spec.onShow, onHide = spec.onHide, panel = spec.panel,
		available = spec.available, listed = true,
	}
	if not s.panel then
		s.panel = CreateFrame("Frame", nil, content)
		s.panel:SetAllPoints(content)
	end
	s.panel:Hide()
	local topKey, rank = groupOf(s.key)
	if not (J.TAB_GROUP and J.TAB_GROUP[s.key]) and not loggedUnmapped[s.key] then
		loggedUnmapped[s.key] = true
		J.tabLog = J.tabLog or {}
		table.insert(J.tabLog, "tab '" .. s.key .. "' has no top tab in J.TOP_TABS; shown under Info")
	end
	s.top, s.rank = topKey, rank
	s.subTab = J.CreateTab(subBar, s.name, function () J.OpenSection(s.key, true) end)
	s.subTab:Hide()
	s.subTab:HookScript("OnEnter", function (self)
		local p = s.progress
		if not (p and p.total and p.total > 0 and p.tip) then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(s.name .. ": " .. J.Number(p.done) .. " / " .. J.Number(p.total))
		GameTooltip:AddLine(p.tip, 1, 1, 1, true)
		if p.sides and p.sides.H and p.sides.A then
			for _, f in ipairs(SIDES) do
				local c = p.sides[f]
				GameTooltip:AddLine(J.FACTION_NAME[f] .. ": " .. J.Number(c.done) .. " / " .. J.Number(c.total) .. " (" .. math.floor(100 * c.done / c.total) .. "%)", unpack(SIDE_RGB[f]))
			end
		end
		GameTooltip:Show()
	end)
	s.subTab:HookScript("OnLeave", function () GameTooltip:Hide() end)
	sections[s.key] = s
	local top = topByKey[topKey]
	table.insert(top.subs, s)
	sortSubs(top.subs)
	layoutTabs()
	updateTabs()
	applyAvailable()
	return s.panel
end
J.AddSection = addSection

local shownSection

-- Tofu (Shell, PvP silo build 1): the window title is the top tab's name, plus the completion text its silo reports (Journal.SetTopProgress); a sub-tab's label carries its own completion (Journal.SetTabProgress).
function titleText(s)
	local top = s and topByKey[s.top]
	if not top then return s and s.name or "Journal" end
	return top.progress and (top.name .. " (" .. top.progress .. ")") or top.name
end

local function setTabText(tab, text)
	tab:SetText(text)
	if dragon then
		tab:SetWidth(math.max(70, tab:GetFontString():GetStringWidth() + 24))
	elseif PanelTemplates_TabResize then
		PanelTemplates_TabResize(tab, 4)
	end
end

-- A sub-tab's label. Shown: "Name (done/total, pct%)", others: "Name (pct%)". Counts that differ by faction (p.sides) are in the faction's color, on the account view Horde's then Alliance's, "(done/total | done/total)" and "(pct% | pct%)"; every other count is white. The name turns green once complete, and so does the tab (paintTab).
function labelSub(s, selected)
	local p = s.progress
	local text = s.name
	if p and p.total and p.total > 0 and (selected or not s.short) then
		local both = p.sides and p.sides.H and p.sides.A
		local parts = {}
		local function part(color, c)
			local count = math.floor(100 * c.done / c.total) .. "%"
			if selected then
				local raw = J.Number(c.done) .. "/" .. J.Number(c.total)
				count = both and raw or (raw .. ", " .. count) -- a row with both would not fit
			end
			table.insert(parts, "|cff" .. color .. count .. "|r")
		end
		if p.sides then
			for _, f in ipairs(SIDES) do if p.sides[f] then part(J.FACTION_COLOR[f], p.sides[f]) end end
		else
			part("ffffff", p)
		end
		text = (p.complete and ("|cff40ff40" .. s.name .. "|r") or s.name) .. " (" .. table.concat(parts, " | ") .. ")"
	end
	if s.label ~= text then
		s.label = text
		setTabText(s.subTab, text)
	end
	paintTab(s.subTab, p and p.complete)
end

-- Labels and places the sub-tabs of the shown top tab. A row too long for the window drops the completion from the tabs that aren't open; it stays in their hovers.
function fitSubs(top)
	local current, room, used = sections[J.view.section], WIDTH - 2 * (dragon and 10 or 16) - 4, 0
	for i, s in ipairs(top.subs) do
		s.short = nil
		labelSub(s, s == current)
		used = used + s.subTab:GetWidth() + (i > 1 and (dragon and SUB_GAP or -SUB_GAP * 2) or 0)
	end
	if used > room then
		for _, s in ipairs(top.subs) do
			s.short = true
			labelSub(s, s == current)
		end
	end
	layoutSubs(top)
end

-- The Work in Progress notice of a top tab with a notice text (J.TOP_TABS): over the page each time a sub-tab opens, until Okay. NOTICE_CLOSED fires after Okay, for what draws above the window and hides while J.NoticeShown().
local notice
local function showNotice(topKey)
	local text
	for _, def in ipairs(J.TOP_TABS) do if def.key == topKey then text = def.notice end end
	if not text then
		if notice then notice:Hide() end
		return
	end
	if not notice then
		notice = J.CreateWorkNotice(content, text)
		notice.onClose = function () J.Fire("NOTICE_CLOSED") end
	end
	notice:SetNote(text)
	notice:SetFrameLevel(content:GetFrameLevel() + 30)
	notice:Show()
end

function J.NoticeShown()
	return notice ~= nil and notice:IsShown() and true or false
end

local function showSection()
	local s = sections[J.view.section]
	if not s then
		-- A tab whose addon is gone.
		J.view.section = J.view.raids and "raids" or "dungeons"
		s = sections[J.view.section]
	elseif not s.listed then
		-- A tab the server has turned off: the first one beside it.
		local first = topByKey[s.top].subs[1] or sections.dungeons
		J.view.section = first.key
		s = first
	end
	if shownSection and shownSection ~= s then
		shownSection.panel:Hide()
		if shownSection.onHide then pcall(shownSection.onHide, shownSection.panel) end
	end
	-- Before the page is built and shown, so that it already knows it is covered.
	if shownSection ~= s then showNotice(s.top) end
	local top = topByKey[s.top]
	frame:SetTitleText(titleText(s))
	if top then
		J.view.lastSub = J.view.lastSub or {}
		J.view.lastSub[top.key] = s.key
	end
	if s.build then
		local build = s.build
		s.build = nil
		local ok, err = pcall(build, s.panel)
		if not ok then J.Print("the " .. s.name .. " tab failed to load: " .. tostring(err)) end
	end
	local was = shownSection == s and s.panel:IsShown()
	shownSection = s
	s.panel:Show()
	if s.onShow and not was then pcall(s.onShow, s.panel) end
	J.RefreshTitleSync()
	updateTabs()
	askProgress(s.top)
end

local function refresh()
	-- Not while the interface is hidden: the frame's OnShow refreshes when it comes back, and a
	-- section shown now would skip its onShow then.
	if not frame:IsVisible() then return end
	showSection()
	refreshDungeons()
end
J.RefreshPage = refresh

-- Opens the journal on a section. fromTab: the tab itself was clicked, which takes Dungeons and
-- Raids back to their home page.
function J.OpenSection(key, fromTab)
	local s = sections[key]
	if not s or not s.listed then return false end
	-- Clicking the tab that's already shown runs its onShow again (the Appearances tab reopens
	-- the transmog window that way).
	if fromTab and frame:IsShown() and shownSection == s and s.onShow then pcall(s.onShow, s.panel) end
	local changes = { section = key }
	if key == "dungeons" or key == "raids" then
		changes.raids = key == "raids"
		if fromTab or J.view.raids ~= changes.raids then changes.page = "home" end
	end
	if not frame:IsShown() then
		placeFrame()
		frame:Show()
	end
	J.Show(changes)
	return true
end

-- Opens a top tab on the section last shown under it, else its first. fromTab: its tab was clicked (passed on to J.OpenSection, which takes Dungeons and Raids home only when the section changes).
function J.OpenTop(topKey, fromTab)
	local top = topByKey[topKey]
	if not top or #top.subs == 0 then return false end
	local last = J.view.lastSub and J.view.lastSub[topKey]
	local key = top.subs[1].key
	for _, s in ipairs(top.subs) do if s.key == last then key = last break end end
	if fromTab and frame:IsShown() and sections[J.view.section] and sections[J.view.section].top == topKey then
		-- The top tab already shown: stay on its section.
		return true
	end
	return J.OpenSection(key, false)
end

-- The top tabs and their registered sections, for the smoke test and other silos: { { key, name, subs = { key, ... } }, ... }, hidden top tabs included with empty subs.
function J.TopTabs()
	local out = {}
	for _, t in ipairs(tops) do
		local subs = {}
		for _, s in ipairs(t.subs) do table.insert(subs, s.key) end
		table.insert(out, { key = t.key, name = t.name, subs = subs, shown = #subs > 0 })
	end
	return out
end

function Journal.RegisterTab(spec)
	return addSection(spec)
end

function Journal.OpenTab(key)
	return J.OpenSection(key)
end

function Journal.IsTabShown(key)
	return frame:IsShown() and J.view.section == key
end

addSection({ key = "dungeons", name = "Dungeons", order = 10, icon = "Interface\\Icons\\INV_Misc_Book_09", panel = dungeonPanel })
addSection({ key = "raids", name = "Raids", order = 20, icon = "Interface\\Icons\\INV_Misc_Book_09", panel = dungeonPanel })

J.On("VIEW", refresh)
J.On("READY", function ()
	J.noServer = nil
	applyAvailable()
	refresh()
	J.Fire("SECTION_SERVER")
end)
J.On("NO_SERVER", function ()
	J.noServer = true
	refresh()
	J.Fire("SECTION_SERVER")
end)
J.On("CACHE_RESET", refresh)

frame:SetScript("OnShow", function ()
	PlaySound("igCharacterInfoOpen")
	search:ClearFocus()
	refresh()
end)
frame:SetScript("OnHide", function ()
	PlaySound("igCharacterInfoClose")
	results:Hide()
	search:ClearFocus()
	if shownSection and shownSection.onHide then pcall(shownSection.onHide, shownSection.panel) end
	if shownSection then shownSection.panel:Hide() end
	shownSection = nil
end)

-----------------------------------------
-- opening

-- Opens an instance's page; extra = { boss =, variant =, tab = }.
function J.OpenInstance(id, extra)
	J.LoadInstances(function (byId)
		local inst = byId and byId[id]
		if not inst then return end
		local changes = { section = inst.raid and "raids" or "dungeons", raids = inst.raid, page = "instance",
			instance = id, tab = "overview" }
		-- Show it under the tier of the tab asked for, or the one it was listed under.
		if extra and extra.variant then
			local v = J.Variant(inst, extra.variant)
			if v then changes.tier = v.expansion end
		elseif not inst.tiers[J.view.tier or 0] then
			changes.tier = inst.expansion
			for _, v in ipairs(inst.variants) do
				if not J.IsLocked(v) then changes.tier = v.expansion break end
			end
		end
		if extra then for k, val in pairs(extra) do changes[k] = val end end
		if not frame:IsShown() then
			placeFrame()
			frame:Show()
		end
		J.Show(changes)
	end)
end

local openedHere = false
function J.Open()
	if not frame:IsShown() then
		placeFrame()
		frame:Show()
	end
	-- Inside an instance the journal opens on it, like retail's.
	if IsInInstance() and J.serverReady then
		J.Here(function (id, variant)
			if id then
				if J.view.page == "instance" and J.view.instance == id and openedHere then return end
				openedHere = true
				J.OpenInstance(id, { variant = variant })
			end
		end)
	end
end

function J.Toggle()
	if frame:IsShown() then frame:Hide() else J.Open() end
end

-- Opens on a section, or closes the journal when it's already showing it (/mounts twice).
function J.ToggleSection(key)
	if frame:IsShown() and J.view.section == key then frame:Hide() return end
	J.OpenSection(key)
end

-- DragonUI's Pets & Mounts micro button, key binding and slash command call this retail global
-- when it exists instead of opening DragonUI's own window. Retail's tab numbers: 1 mounts, 2 pets.
-- Without one it opens on whichever of the two was shown last.
if not ToggleCollectionsJournal then
	function ToggleCollectionsJournal(tab)
		local key = (tab == 1 and "mounts") or (tab == 2 and "pets") or nil
		if not key then
			if frame:IsShown() and (J.view.section == "mounts" or J.view.section == "pets") then
				frame:Hide()
				return
			end
			key = J.view.collection or "mounts"
		end
		J.ToggleSection(key)
	end
end

J.On("ZONE", function () openedHere = false end)

J.On("LOGIN", function ()
	placeFrame()
	local saved = JournalCharDB and JournalCharDB.view
	if saved then for k, val in pairs(saved) do J.view[k] = val end end
	J.view.section = J.view.section or (J.view.raids and "raids" or "dungeons")
	if J.view.section == "progression" then J.view.section = "challenges" end -- one sub-tab since 2026-12-25
end)

-----------------------------------------
-- completion in the title and on the tabs (Tofu Worldview fork, Shell; PvP silo build 1)

-- Top tabs with a completion in the title: the average of their sub-tabs' percentages, one decimal, or of the sub-tabs named here alone. By faction like the labels: one percentage per faction of the sub-tab reported last, in its color; a sub-tab without a faction split counts the same for each. White without a split.
local AVERAGED = { achievements = { achievements = true }, world = true, pvp = true, collections = true, professions = true }
local function averageTop(top, reported)
	local only = AVERAGED[top.key]
	local function counts(s) return s.progress and s.progress.total > 0 and (only == true or only[s.key]) end
	local lead = counts(reported) and reported or nil
	for _, s in ipairs(top.subs) do if not lead and counts(s) then lead = s end end
	if not lead then Journal.SetTopProgress(top.key, nil) return end
	local parts, complete = {}, true
	local function average(f)
		local sum, count = 0, 0
		for _, s in ipairs(top.subs) do
			local p = counts(s) and s.progress
			local c = p and (not (f and p.sides) and p or p.sides[f])
			if c then sum, count = sum + math.min(100, 100 * c.done / c.total), count + 1 end
			if p and not p.complete then complete = false end
		end
		table.insert(parts, "|cff" .. (f and J.FACTION_COLOR[f] or "ffffff") .. string.format("%.1f%%", math.floor(sum / math.max(1, count) * 10) / 10) .. "|r")
	end
	local sides = lead.progress.sides
	if sides then
		for _, f in ipairs(SIDES) do if sides[f] then average(f) end end
	else
		average(nil)
	end
	Journal.SetTopProgress(top.key, table.concat(parts, " | "), complete)
end

-- J.ProvideProgress(key, fn): fn(fresh) works out a sub-tab's count without its page and passes it to Journal.SetTabProgress, so the labels of a top tab fill in when it opens. fresh is false when only the master view changed since the last time: what was loaded then will do. The page that is shown reports its own count when it draws.
local PROGRESS_FRESH, PROGRESS_GAP = 30, 0.3 -- seconds between two askings of a top tab, and between its sub-tabs' (the server's request budget)
local providers, asked = {}, {}
function J.ProvideProgress(key, fn) providers[key] = fn end

askProgress = function (topKey)
	local top = topByKey[topKey]
	if not top or not J.serverReady or not frame:IsShown() then return end
	local last, view, now = asked[topKey], J.MasterView(), GetTime()
	local fresh = not last or now - last.at >= PROGRESS_FRESH
	if not fresh and last.view == view then return end
	asked[topKey] = { at = fresh and now or last.at, view = view }
	local wait = 0
	for _, s in ipairs(top.subs) do
		local fn = providers[s.key]
		if fn and s ~= shownSection then
			wait = wait + PROGRESS_GAP
			J.After(wait, function () fn(fresh) end)
		end
	end
end
J.On("MASTER_VIEW", function () if shownSection then askProgress(shownSection.top) end end)
J.On("CACHE_RESET", function () asked = {} end)

-- Journal.SetTabProgress(key, done, total, tip, sides): what a sub-tab's label shows (labelSub), with tip in its hover. sides splits it by faction: { H = { done, total }, A = { done, total } } on the account view, one of them on a faction view; the tab is complete once every side is, without sides once done >= total. nil done clears it. A page with a split calls J.ReportProgress instead.
function Journal.SetTabProgress(key, done, total, tip, sides)
	local s = sections[key]
	if not s then return false end
	local p = done and { done = tonumber(done) or 0, total = tonumber(total) or 0, tip = tip } or nil
	if p then
		p.complete = p.total > 0 and p.done >= p.total
		for _, f in ipairs(SIDES) do
			local c = type(sides) == "table" and sides[f]
			if c and (c.total or 0) > 0 then
				if not p.sides then p.sides, p.complete = {}, p.total > 0 end
				p.sides[f] = c
				if c.done < c.total then p.complete = false end
			end
		end
	end
	s.progress = p
	local top = topByKey[s.top]
	if top and frame:IsShown() and sections[J.view.section] and sections[J.view.section].top == s.top then fitSubs(top) else labelSub(s, J.view.section == key) end
	if top and AVERAGED[top.key] then averageTop(top, s) end
	return true
end

-- What J.ReportProgress still has to ask the server, one at a time and with a pause after each, because of the request budget (16, and 4 more a second) the page shown needs too.
local SIDE_GAP, SIDE_FRESH = 0.7, 30 -- seconds between two askings, and how long a faction's count holds while the account's stays the same
local queue, asking = {}, false
local function askNext()
	if asking then return end
	local job = table.remove(queue, 1)
	if not job then return end
	asking = true
	local now = true
	job(function ()
		if now then J.After(0, function () asking = false askNext() end) else J.After(SIDE_GAP, function () asking = false askNext() end) end
	end)
	now = false
end

-- J.ReportProgress(key, view, done, total, tip, sides): a sub-tab's count in a view, for a page whose count differs by faction. On a faction view it is in that faction's color, on the character view white, on the account view split in two: sides is then { H = { done, total }, A = { done, total } }, or fn(faction, got) that calls got(done, total) once it knows, or got(nil). fn is asked when the account's count changed or after SIDE_FRESH; until its first answer the account's own count shows.
local split = {}
function J.ReportProgress(key, view, done, total, tip, sides)
	if view == "H" or view == "A" then return Journal.SetTabProgress(key, done, total, tip, { [view] = { done = done, total = total } }) end
	if view ~= "E" or not sides then return Journal.SetTabProgress(key, done, total, tip) end
	if type(sides) == "table" then return Journal.SetTabProgress(key, done, total, tip, sides) end
	local s = split[key]
	if s and s.done == done and s.total == total and GetTime() - s.at < SIDE_FRESH then
		return Journal.SetTabProgress(key, done, total, tip, s.sides)
	end
	s = { done = done, total = total, at = GetTime(), sides = s and s.sides }
	split[key] = s
	local found = {}
	for _, f in ipairs(SIDES) do
		table.insert(queue, function (finished)
			if split[key] ~= s then finished() return end -- asked again since
			sides(f, function (d, t)
				if d then found[f] = { done = d, total = t } end
				if f == SIDES[#SIDES] and split[key] == s then
					if found.H and found.A then s.sides = found else s.at = GetTime() - SIDE_FRESH + 5 end -- failed: again in 5 seconds
					if found.H and found.A and J.ViewFor(key) == "E" then Journal.SetTabProgress(key, done, total, tip, found) end
				end
				finished()
			end)
		end)
	end
	Journal.SetTabProgress(key, done, total, tip, s.sides)
	askNext()
	return true
end
J.On("CACHE_RESET", function () split = {} end)

-- Journal.SetTopProgress(topKey, text, complete): the window title reads "<top tab> (<text>)" while that top tab is shown; complete turns its bottom tab green, name and tab. nil text clears it.
function Journal.SetTopProgress(topKey, text, complete)
	local top = topByKey[topKey]
	if not top then return false end
	top.progress = text
	top.complete = complete and true or false
	top.tab:SetText(complete and ("|cff40ff40" .. top.name .. "|r") or top.name)
	paintTab(top.tab, complete)
	local s = sections[J.view.section]
	if s and s.top == topKey and frame:IsShown() then frame:SetTitleText(titleText(s)) end
	return true
end
