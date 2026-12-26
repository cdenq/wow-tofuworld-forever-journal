-- Journal widgets (from RetailProfessions): buttons, inputs, panes, tabs, dropdowns, scroll
-- areas and item buttons. Stock Blizzard frames, dressed in DragonUI's retail art when DragonUI is
-- loaded.

local J = Journal

local nameCounter = 0
local function uniqueName(base)
	nameCounter = nameCounter + 1
	return "Journal" .. base .. nameCounter
end
J.UniqueName = uniqueName

-----------------------------------------
-- DragonUI, if it's there and new enough to carry the helpers we borrow

-- DragonUI's nine-slice helper: DragonUI_NineSlice since DragonUI's 2026 rewrite, NineSliceUtils
-- before it.
local NineSliceUtils = _G.DragonUI_NineSlice or _G.NineSliceUtils

function J.Dragon()
	local D = _G.DragonUI
	if D and D._dir and D.atlasinfo and D.SafeSetAtlas and D.SkinRedButton and NineSliceUtils
			and D.CharacterPanel and D.CharacterPanel.ReskinTab then
		return D, D.CharacterPanel
	end
end

local function solid(host, layer, r, g, b, a, sublevel)
	local tex = host:CreateTexture(nil, layer, nil, sublevel)
	tex:SetTexture(r, g, b, a)
	return tex
end

local function tiled(host, layer, sublevel, file)
	local tex = host:CreateTexture(nil, layer, nil, sublevel)
	tex:SetTexture(file, "REPEAT", "REPEAT")
	tex:SetHorizTile(true)
	tex:SetVertTile(true)
	return tex
end

-----------------------------------------
-- window chrome and panes

-- Without DragonUI every window is a stock Blizzard dialog frame: the dialog-box border and
-- background with the gold header plate for its title.
local DIALOG_BACKDROP = {
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true, tileSize = 32, edgeSize = 32,
	insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

-- Dresses a window and gives it a title (frame.title), a close button (frame.closeButton) and a
-- title bar to drag it by. DragonUI's metal frame on rock when DragonUI is loaded, otherwise the
-- stock dialog frame. opts = { portrait = round portrait top-left (frame.portrait, DragonUI only;
-- set it with J.SetPortrait), closeName = global name for the close button, onMoved = fn }.
-- Returns true with DragonUI, and the y offset content starts at.
-- The stock header plaque (UI-DialogBox-Header, 256 x 64): the outer HEADER_EDGE of its width on each side is clear, the end caps are HEADER_CAP wide, and HEADER_MIN and HEADER_PAD are the plaque's least inner width and the room either side of the title, in UI units.
local HEADER_SCALE, HEADER_EDGE, HEADER_CAP, HEADER_MIN, HEADER_PAD = 1.2, 0.235, 0.3, 190, 26

function J.DressWindow(frame, opts)
	opts = opts or {}
	local D, CP = J.Dragon()
	local close = CreateFrame("Button", opts.closeName, frame, "UIPanelCloseButton")
	frame.closeButton = close

	-- Tofu (Shell, PvP silo build 1): an opaque base under the window's own background, so nothing behind the window shows through (Chris, 2026-12-20).
	local base = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
	base:SetTexture(0.06, 0.05, 0.04, 1)
	frame.opaqueBase = base

	if D then
		base:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -21)
		base:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
		local rock = tiled(frame, "BACKGROUND", -7, D._dir .. "UI\\ui-background-rock")
		rock:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -21)
		rock:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)

		local streaks = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
		if D:SafeSetAtlas(streaks, "_UI-Frame-TopTileStreaks") then
			streaks:SetHorizTile(true)
			streaks:SetHeight(43)
			streaks:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -21)
			streaks:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -21)
		else
			streaks:Hide()
		end

		-- On its own frame above the content, so no child panel draws over the metal.
		local chrome = CreateFrame("Frame", nil, frame)
		chrome:SetAllPoints(frame)
		chrome:SetFrameLevel(frame:GetFrameLevel() + 30)
		chrome:EnableMouse(false)
		local layout = opts.portrait and NineSliceUtils.GetLayout("PortraitFrameTemplate")
			or NineSliceUtils.GetLayout("NoPortraitFrameTemplate") or NineSliceUtils.GetLayout("PortraitFrameTemplate")
		NineSliceUtils.ApplyLayout(chrome, layout)
		frame.chrome = chrome
		if opts.portrait then
			-- Where DragonUI's spellbook puts its portrait, under the frame's ring.
			frame.portrait = chrome:CreateTexture(nil, "ARTWORK")
			frame.portrait:SetSize(58, 58)
			frame.portrait:SetPoint("TOPLEFT", frame, "TOPLEFT", -2, 6)
		end

		frame.title = chrome:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		frame.title:SetPoint("TOP", frame, "TOP", 0, -5)
		close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 2, 2)
		if CP.ModernizeCloseButton then
			CP.ModernizeCloseButton(close, chrome, 1, 0)
			close:SetFrameLevel(chrome:GetFrameLevel() + 5)
		end
	else
		base:SetPoint("TOPLEFT", frame, "TOPLEFT", 11, -12)
		base:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 11)
		frame:SetBackdrop(DIALOG_BACKDROP)
		frame.chrome = frame
		-- Tofu (Shell): the stock header plaque in three slices, its ends at the art's own proportions and its middle stretched, so it grows with the title instead of the title running past it (Chris, 2026-12-21). HEADER_SCALE makes it a little larger than stock.
		local header = CreateFrame("Frame", nil, frame)
		header:SetHeight(64 * HEADER_SCALE)
		header:SetPoint("TOP", frame, "TOP", 0, 14)
		local file = "Interface\\DialogFrame\\UI-DialogBox-Header"
		local capW = 256 * HEADER_CAP * HEADER_SCALE
		local left = header:CreateTexture(nil, "ARTWORK")
		left:SetTexture(file)
		left:SetTexCoord(0, HEADER_CAP, 0, 1)
		left:SetPoint("TOPLEFT") left:SetPoint("BOTTOMLEFT")
		left:SetWidth(capW)
		local right = header:CreateTexture(nil, "ARTWORK")
		right:SetTexture(file)
		right:SetTexCoord(1 - HEADER_CAP, 1, 0, 1)
		right:SetPoint("TOPRIGHT") right:SetPoint("BOTTOMRIGHT")
		right:SetWidth(capW)
		local middle = header:CreateTexture(nil, "ARTWORK")
		middle:SetTexture(file)
		middle:SetTexCoord(HEADER_CAP, 1 - HEADER_CAP, 0, 1)
		middle:SetPoint("TOPLEFT", left, "TOPRIGHT") middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
		frame.header = header
		frame.title = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		frame.title:SetPoint("TOP", header, "TOP", 0, -17)
		close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
	end

	-- frame:SetTitleText(text): the title, with the stock plaque sized to it.
	function frame:SetTitleText(text)
		self.title:SetText(text or "")
		if self.header then
			local inside = math.max(HEADER_MIN, math.ceil(self.title:GetStringWidth() or 0) + 2 * HEADER_PAD)
			self.header:SetWidth(inside + 2 * 256 * HEADER_EDGE * HEADER_SCALE)
		end
	end

	local dragBar = CreateFrame("Frame", nil, frame)
	dragBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, D and 0 or 12)
	dragBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30, 0)
	dragBar:SetHeight(D and 24 or 36)
	dragBar:EnableMouse(true)
	dragBar:RegisterForDrag("LeftButton")
	dragBar:SetScript("OnDragStart", function () frame:StartMoving() end)
	dragBar:SetScript("OnDragStop", function ()
		frame:StopMovingOrSizing()
		if opts.onMoved then opts.onMoved() end
	end)

	return D and true or false, D and -28 or -32
end

-- A round picture of an icon, as portraits and retail's recipe icons are drawn.
function J.SetPortrait(texture, path)
	if not texture then return end
	if path and SetPortraitToTexture then
		texture:SetTexCoord(0, 1, 0, 1)
		SetPortraitToTexture(texture, path)
	else
		texture:SetTexture(path)
	end
end

-- The stock options box (OptionsBoxTemplate: the tooltip border in 0.4 grey, insets 5), filled
-- with the tooltip background in dark grey so a list reads on the dialog.
local OPTIONS_BOX_BACKDROP = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 5, right = 5, top = 5, bottom = 5 },
}

-- A recessed pane: retail's InsetFrameTemplate's gold trim with DragonUI, the stock tooltip border without. Either way it is the outline only, with no fill, so the window shows through: a filled pane (DragonUI's marble, or the stock 0.1 gray) made every page look grayed out (Chris, 2026-12-22).
function J.CreateInset(parent)
	local pane = CreateFrame("Frame", nil, parent)
	local D = J.Dragon()
	if D then
		NineSliceUtils.ApplyLayout(pane, NineSliceUtils.GetLayout("InsetFrameTemplate"))
		J.LevelInset(pane, pane:GetFrameLevel())
	else
		pane:SetBackdrop(OPTIONS_BOX_BACKDROP)
		pane:SetBackdropColor(0, 0, 0, 0)
		pane:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
	end
	return pane
end

-- Sets an inset's frame level and every child frame's (DragonUI's border pieces) to that same level, so its border never draws above frames placed one level higher (a page's text over its cards).
function J.LevelInset(pane, level)
	pane:SetFrameLevel(level)
	for _, child in ipairs({ pane:GetChildren() }) do child:SetFrameLevel(level) end
end

-- The stock category bar (the Currency tab's headers) behind a header row, for the look without
-- DragonUI.
function J.CreateHeaderBand(host)
	local file = "Interface\\TokenFrame\\UI-TokenFrame-CategoryButton"
	local right = host:CreateTexture(nil, "BACKGROUND")
	right:SetTexture(file)
	right:SetTexCoord(0, 0.14453125, 0.296875, 0.578125)
	-- At the art's own 18px height, centred on the row, so the bevel isn't stretched.
	right:SetSize(37, 18)
	right:SetPoint("RIGHT", host, "RIGHT")
	local left = host:CreateTexture(nil, "BACKGROUND")
	left:SetTexture(file)
	left:SetTexCoord(0, 1, 0, 0.28125)
	left:SetHeight(18)
	left:SetPoint("LEFT", host, "LEFT")
	left:SetPoint("RIGHT", right, "LEFT")
	return left, right
end

-- A FauxScrollFrame's bar: DragonUI's thin one, or the stock one.
function J.SkinScrollBar(scroll, scrollName)
	local bar = _G[scrollName .. "ScrollBar"]
	if not bar then return end
	local _, CP = J.Dragon()
	if CP and CP.ReskinScrollBar then
		pcall(CP.ReskinScrollBar, scroll, scroll, -7, 18, -7, true)
		-- DragonUI moves its grip from a hook on the scroll frame's OnVerticalScroll, which our lists
		-- replace with SetScript afterwards; the slider's own value change still reaches it.
		if CP.SyncScrollThumb then
			bar:HookScript("OnValueChanged", function () CP.SyncScrollThumb(scroll) end)
		end
	end
	-- Otherwise the stock scroll bar stays as it is.
end

-----------------------------------------
-- controls

function J.SetEnabled(control, enabled)
	if enabled then control:Enable() else control:Disable() end
end

function J.CreateButton(parent, text, width, height)
	local btn = CreateFrame("Button", uniqueName("Button"), parent, "UIPanelButtonTemplate")
	btn:SetSize(width or 100, height or 22)
	btn:SetText(text or "")
	local D = J.Dragon()
	if D then D.SkinRedButton(btn) end
	return btn
end

-- The "Work in Progress" notice (Chris, 2026-12-25): covers host, a page's view or one card, dims it, and takes its clicks until Okay closes it. Whoever makes one shows it again each time its sub-tab opens. small: the box for a card. Returns the frame; notice:SetNote(text) changes its text, notice.onClose() runs after Okay.
function J.CreateWorkNotice(host, text, small)
	local cover = CreateFrame("Frame", nil, host)
	cover:SetAllPoints(host)
	cover:SetFrameLevel(host:GetFrameLevel() + 30)
	cover:EnableMouse(true)
	if not small then
		cover:EnableMouseWheel(true)
		cover:SetScript("OnMouseWheel", function () end)
	end
	local dim = cover:CreateTexture(nil, "BACKGROUND")
	dim:SetAllPoints(cover)
	dim:SetTexture(0, 0, 0, 0.65)
	local box = CreateFrame("Frame", nil, cover)
	box:SetSize(small and 420 or 380, small and 118 or 150)
	box:SetPoint("CENTER", cover, "CENTER", 0, small and 0 or 20)
	local edge = small and 16 or 32
	box:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = small and "Interface\\Tooltips\\UI-Tooltip-Border" or "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = edge, insets = small and { left = 4, right = 4, top = 4, bottom = 4 } or { left = 11, right = 12, top = 12, bottom = 11 } })
	local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", box, "TOP", 0, small and -12 or -24)
	title:SetText("Work in Progress")
	local note = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	note:SetPoint("TOP", title, "BOTTOM", 0, small and -6 or -10)
	note:SetWidth(small and 390 or 320)
	note:SetText(text)
	local okay = J.CreateButton(box, OKAY or "Okay", 110, small and 22 or 24)
	okay:SetPoint("BOTTOM", box, "BOTTOM", 0, small and 10 or 20)
	okay:SetScript("OnClick", function ()
		cover:Hide()
		if cover.onClose then cover.onClose() end
	end)
	function cover:SetNote(t) note:SetText(t) end
	return cover
end

local function skinInput(eb)
	local D = J.Dragon()
	if not D then return end
	local regions = { eb:GetRegions() }
	for i = 1, #regions do
		local r = regions[i]
		if r:GetObjectType() == "Texture" then
			local path = r:GetTexture()
			if type(path) == "string" and path:lower():find("common%-input%-border") then
				r:SetTexture(0, 0, 0, 0.55)
			end
		end
	end
end

function J.CreateEditBox(parent, width, numeric)
	local eb = CreateFrame("EditBox", uniqueName("EditBox"), parent, "InputBoxTemplate")
	eb:SetSize(width or 120, 20)
	-- InputBoxTemplate's boxes take the keyboard as soon as they exist; ours only when clicked.
	eb:SetAutoFocus(false)
	eb:ClearFocus()
	if numeric then eb:SetNumeric(true) end
	eb:SetScript("OnEscapePressed", function (self) self:ClearFocus() end)
	eb:SetScript("OnEnterPressed", function (self) self:ClearFocus() end)
	skinInput(eb)
	return eb
end

function J.CreateCheck(parent, label)
	local name = uniqueName("Check")
	local cb = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	local text = _G[name .. "Text"]
	text:SetText(label or "")
	text:SetFontObject(GameFontHighlightSmall)
	cb.label = text
	local _, CP = J.Dragon()
	if CP and CP.SkinCheckbox then CP.SkinCheckbox(cb) end
	return cb
end

-----------------------------------------
-- Progression gating (Tofu Worldview fork): one look, in every tab, for anything past the character's progression stage. Locked things always show (padlock, gray text, a lock line); a tab hides them only while the player unticks the locked category in its Filter menu, ticked by default.
--
--   J.TIER_NAMES[stage]              raid tier of each progression stage 0 to 18 (mod-individual-progression's ProgressionState)
--   J.StageLocked(stage)             true when stage is past the character's (only with a server that sends progression)
--   J.EraName(stage)                 "Classic", "The Burning Crusade", or "Wrath of the Lich King"
--   J.LockLine(stage)                "Advance to progression stage 9/18 (Serpentshrine Cavern and Tempest Keep) to unlock."
--   J.AddLockLine(tooltip, stage)    adds that line in red when locked; true when it did
--   J.SetLocked(host, locked, opts)  padlock on host, gray opts.texts (font strings), desaturated opts.icon; opts.size, opts.point
--   J.HideLocked(scope)              true while the tab (scope: the tab's key) hides locked entries, per character (the "locked" filter category below)
--   J.SetHideLocked(scope, on)       sets it and fires HIDE_LOCKED (scope, on)
--   J.HideLockedMenuItem(scope, fn)  a single "Hide locked by progression" entry for a tab's EasyMenu Filter dropdown; fn() after a change
--   J.CreateHideLockedCheck(parent, scope, fn)   the same as a check box
--   J.FilterLocked(list, scope, isLocked)        list without its locked entries while the scope hides them; isLocked(entry) defaults to J.StageLocked(entry.era)
--
-- Account-wide display (claude/cj/core.md, Decisions). A tab maps each row to an entry with these fields:
--   era (stage it opens at), doneHere (this character did it), first ({ guid, date, name } of the account's first character to do it, from J.Account.Who; date 0 = not kept), faction ("A", "H", or nil for both), classMask (bit 2^(class-1); nil or 0 for every class), scope ("account" when nil, "faction", or "character"), by ({ A = ..., H = ... }, the first of each faction, as first). J.Account.Fill sets doneHere, first, and by.
--
--   J.DoneState(entry)               "here", "account" (another character did it), "locked" (past the stage and not done on the account), or nil (open, not done)
--   J.DoneButLocked(entry)           done on the account but past this character's stage: shows done, lock line in its tooltip only
--   J.ApplyDoneLook(host, entry, opts)   J.SetLocked for state "locked" only; returns the state
--   J.AddFirstDoneLine(tooltip, first)   "First done 12/19/26 by <name>", or "Done by <name>" when a date isn't kept and nobody can be called first
--   J.AddAccountLines(tooltip, entry)    the first-done line, then the lock line when locked or done but locked
--   J.OtherFaction(entry), J.OtherClass(entry), J.OtherTag(entry)   whether the entry is another faction's or class's, and its tag ("Horde", "Warlock", or "Horde, Warlock"), else nil
-- Completion views: "C" this character, "E" every character of the account, "A" and "H" its Alliance or Horde characters. The view picks whose records count, the entry's scope how often it counts: "account" once; "faction" once per faction in "E"; "character" for this character only. An entry with a faction is not in the other faction's view, and "C" leaves out other factions' and classes' entries. An entry with same (the other faction's version of the very same thing) counts once with it in "E". Otherwise the same rules as src/JournalAccount.h.
--   J.CountIn(entry, view)           done, total of one entry in a view; total 0 when it is not in it
--   J.DoneIn(entry, view)            whether it is in the view and complete there (a "faction" entry in "E": by both)
--   J.CompletionView(key, default)   the view a sub-tab shows: the master view below, or its nearest view when the sub-tab registered its views and lacks that one; default, else "E", until the player picks one
--   J.SetCompletionView(key, view)   sets the master view (one for every tab) and fires COMPLETION_VIEW (key, view)
-- The master view: one choice per character (JournalCharDB.masterView) that every sub-tab follows, set from the button at the left of the title bar (Frame.lua).
--   J.VIEW_ORDER, J.VIEW_NAMES       "E", "H", "A", "C"; "Account", "Horde", "Alliance", "Character"
--   J.MasterView()                   the player's choice, "E" until one is made
--   J.SetMasterView(view, key)       sets it; fires COMPLETION_VIEW (key, view), then MASTER_VIEW (view)
--   J.RegisterViews(key, views)      the views a sub-tab can show, as a set ({ A = true, H = true }); a sub-tab with none registered has one view, and the button is grayed on it
--   J.ViewsOf(key), J.ViewFor(key)   that set or nil; the view the sub-tab shows: the master view when it has it, else the nearest one (Account and Character fall back to the player's faction, then Account, then Character; Horde and Alliance to Account, then Character, then the player's faction)
--   J.OwnFaction()                   "A" or "H"
--   J.CountDone(list, view)          with a view: { done, total }. Without:
--                                    { account = done, total = all, here = done here, hereTotal = this character's faction and class only }
--   J.TotalsText(counts)             "Account 40/120 - This character 12/90"
--
-- An entry may also carry raceMask (bit 2^(race-1); nil or 0 for every race). Its faction follows from the mask when it has none of its own.
--
-- Restriction marks: the faction crest and the race and class icons of what an entry is limited to, whoever looks (J.OtherTag names only what this character lacks).
--   J.EntryFaction(entry)            "A", "H", or nil: its faction, else its races'
--   J.InView(entry, view)            whether the view lists it: "C" what this character can do, "A" and "H" what that faction can, "E" everything
--   J.Restrictions(entry)            { { kind = "faction" | "race" | "class", id, text = "Orc or Troll only" }, ... }; a race limit always brings its faction, and every race of a faction is the faction alone
--   J.RestrictionColor(entry)        r, g, b for its title: the faction's color, else the class's when one class is the only limit, else nil
--   J.CreateMarks(parent, size)      a row of those icons, each with its hover; marks:SetEntry(entry) returns the width it takes (0: nothing, hidden); the page places it. A click on an icon is a click on parent.
--   J.RaceIcon(race, gender, size), J.ClassIcon(class, size)   as text (|T...|t); J.RACE_NAME, J.ClassName(class), J.FACTION_CREST[letter] with J.FACTION_CREST_COORDS
--
-- Filters: the Filter button in the title bar (Frame.lua) is in the same spot on every sub-tab, and each sub-tab gives it its own categories (Chris, 2026-12-23). An entry is hidden when any category it belongs to is unticked. The view decides whose entries are listed, so no category is about faction, race, or class. A category:
--   { key, text, test = function (entry, view), section = "Progress", default = false, any = true, when = function (), tip = text }
--   section: the gold title it stands under. default = false: it starts unticked. when: false leaves it out of the menu and of the test. tip: more for its hover.
--   any: for what an entry can be several of (sources). An entry in at least one of the section's categories shows while one of those is ticked; an entry in none of them always shows.
-- scope is the sub-tab's key; choices are kept per character (JournalCharDB.filters[scope][key]).
--   J.RegisterFilter(key, cats)      gives sub-tab key its Filter menu, once, when its file loads or its page is built. Without it the button is grayed there
--   J.FilterOf(key)                  those categories, or nil
--   J.FilterCategories(extra, omit)  J.FILTERS (doneHere, doneAccount, notDone, locked) plus the extra categories, without the keys in omit (a set)
--   J.FilterEntries(list, scope, cats, view)   the entries that pass; with a view, only the entries in it, done as that view counts them. cats: the registered ones when nil, else J.FILTERS
--   J.FilterTest(scope, cats)        function (entry, view) -> whether it passes, for a page that walks its own list; make a new one for each draw
--   J.FilterShown(scope, key), J.SetFilterShown(scope, key, on)   one category; setting fires FILTER_CHANGED (scope, key, on)
--   J.ShowAll(scope, cats), J.ResetFilters(scope, cats), J.ShowOnly(scope, key, cats)   every category ticked; each back to its default; only this one of its section. Each fires FILTER_CHANGED (scope) once
--   J.FiltersChanged(scope, cats)    the categories that are not at their default

J.LOCK_TEXTURE = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK"
J.LOCK_COORDS = { 0, 0.71875, 0, 0.875 }
J.LOCKED_TEXT_COLOR = { 0.5, 0.5, 0.5 }
J.LOCK_LINE_COLOR = { 1, 0.33, 0.33 }

J.TIER_NAMES = {
	[0] = "Classic", "Molten Core", "Onyxia", "Blackwing Lair", "Ahn'Qiraj War Effort", "Gates of Ahn'Qiraj", "Ahn'Qiraj", "Naxxramas (level 60)",
	"Karazhan, Gruul, and Magtheridon", "Serpentshrine Cavern and Tempest Keep", "Mount Hyjal and Black Temple", "Zul'Aman", "Sunwell Plateau",
	"Naxxramas, Eye of Eternity, and Obsidian Sanctum", "Ulduar", "Trial of the Crusader", "Icecrown Citadel", "Ruby Sanctum", "Ruby Sanctum",
}

-- Stage numbers as the Tofu tabs already read them (TofuPvp.lua, TofuProfessions.lua): 13 and up Wrath, 8 to 12 Burning Crusade, below that Classic.
function J.EraName(stage)
	stage = tonumber(stage) or 0
	if stage >= 13 then return "Wrath of the Lich King" end
	if stage >= 8 then return "The Burning Crusade" end
	return "Classic"
end

function J.StageLocked(stage)
	stage = tonumber(stage) or 0
	return stage > 0 and J.Has(J.HELLO_PROGRESSION) and stage > (J.state or 18)
end

function J.LockLine(stage)
	stage = tonumber(stage) or 0
	return "Advance to progression stage " .. stage .. "/18 (" .. (J.TIER_NAMES[stage] or J.EraName(stage)) .. ") to unlock."
end

function J.AddLockLine(tooltip, stage)
	if not J.StageLocked(stage) then return false end
	local c = J.LOCK_LINE_COLOR
	tooltip:AddLine(J.LockLine(stage), c[1], c[2], c[3], true)
	return true
end

function J.SetLocked(host, locked, opts)
	opts = opts or {}
	local lock = host.tofuLock
	if locked and not lock then
		lock = host:CreateTexture(nil, "OVERLAY")
		lock:SetTexture(J.LOCK_TEXTURE)
		lock:SetTexCoord(J.LOCK_COORDS[1], J.LOCK_COORDS[2], J.LOCK_COORDS[3], J.LOCK_COORDS[4])
		local size = opts.size or 14
		lock:SetSize(size * 0.82, size)
		local p = opts.point or { "TOPRIGHT", host, "TOPRIGHT", -2, -2 }
		lock:SetPoint(p[1], p[2], p[3], p[4], p[5])
		host.tofuLock = lock
	end
	if lock then if locked then lock:Show() else lock:Hide() end end
	for _, fs in ipairs(opts.texts or {}) do
		if locked then
			if not fs.tofuColor then fs.tofuColor = { fs:GetTextColor() } end
			local c = J.LOCKED_TEXT_COLOR
			fs:SetTextColor(c[1], c[2], c[3])
		elseif fs.tofuColor then
			fs:SetTextColor(fs.tofuColor[1], fs.tofuColor[2], fs.tofuColor[3])
			fs.tofuColor = nil
		end
	end
	if opts.icon and opts.icon.SetDesaturated then opts.icon:SetDesaturated(locked and true or false) end
	host.tofuLocked = locked and true or false
end

local filterDefaults = {} -- [scope][key] = false for the categories that start unticked
local registeredFilters = {}

function J.RegisterFilter(key, cats)
	registeredFilters[key] = cats
	filterDefaults[key] = {}
	for _, c in ipairs(cats) do if c.default == false then filterDefaults[key][c.key] = false end end
	if J.UpdateFilterButton then J.UpdateFilterButton() end
end

function J.FilterOf(key)
	return registeredFilters[key]
end

local function filterDefault(scope, key)
	return not (filterDefaults[scope] and filterDefaults[scope][key] == false)
end

function J.FilterShown(scope, key)
	local f = JournalCharDB and JournalCharDB.filters and JournalCharDB.filters[scope]
	if f and f[key] ~= nil then return f[key] end
	-- the old setting of the locked filter
	if key == "locked" and JournalCharDB and JournalCharDB.hideLocked and JournalCharDB.hideLocked[scope] then return false end
	return filterDefault(scope, key)
end

-- Saves one choice without telling anyone; only a choice that isn't the default is kept.
local function saveFilter(scope, key, on)
	JournalCharDB.filters = JournalCharDB.filters or {}
	JournalCharDB.filters[scope] = JournalCharDB.filters[scope] or {}
	on = on and true or false
	if on == filterDefault(scope, key) then JournalCharDB.filters[scope][key] = nil else JournalCharDB.filters[scope][key] = on end
	if key == "locked" and JournalCharDB.hideLocked then JournalCharDB.hideLocked[scope] = nil end
end

function J.SetFilterShown(scope, key, on)
	if not JournalCharDB then return end
	saveFilter(scope, key, on)
	J.Fire("FILTER_CHANGED", scope, key, on and true or false)
	if key == "locked" then J.Fire("HIDE_LOCKED", scope, not on) end
end

function J.HideLocked(scope)
	return not J.FilterShown(scope, "locked")
end

function J.SetHideLocked(scope, on)
	J.SetFilterShown(scope, "locked", not on)
end

function J.HideLockedMenuItem(scope, onChange)
	return { text = "Hide locked by progression", checked = J.HideLocked(scope), keepShownOnClick = true, isNotRadio = true,
		func = function ()
			J.SetHideLocked(scope, not J.HideLocked(scope))
			if onChange then onChange() end
		end }
end

function J.CreateHideLockedCheck(parent, scope, onChange)
	local cb = J.CreateCheck(parent, "Hide locked")
	cb:SetChecked(J.HideLocked(scope))
	cb:SetScript("OnClick", function (self)
		J.SetHideLocked(scope, self:GetChecked() and true or false)
		if onChange then onChange() end
	end)
	J.SetTooltip(cb, "Hides what your progression has not reached yet. Off: it shows, locked.")
	return cb
end

function J.FilterLocked(list, scope, isLocked)
	if not J.HideLocked(scope) then return list end
	isLocked = isLocked or function (e) return J.StageLocked(e and e.era) end
	local out = {}
	for _, e in ipairs(list) do if not isLocked(e) then table.insert(out, e) end end
	return out
end

-- Account-wide display.
local CLASS_IDS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
local CLASS_TOKENS = {}
for token, id in pairs(CLASS_IDS) do CLASS_TOKENS[id] = token end

local function playerClassId()
	local _, token = UnitClass("player")
	return CLASS_IDS[token or ""] or 0
end

local function playerFaction()
	local f = UnitFactionGroup("player")
	if f == "Horde" then return "H" end
	if f == "Alliance" then return "A" end
	return nil
end

J.CLASS_FILE = CLASS_TOKENS
-- Race icon file names (Interface\\Icons\\Achievement_Character_<name>_<Male|Female>); those of female dwarves, gnomes, and undead are from recall, the others are in the client's SpellIcon.dbc.
J.RACE_ICON = { [1] = "Human", [2] = "Orc", [3] = "Dwarf", [4] = "Nightelf", [5] = "Undead", [6] = "Tauren", [7] = "Gnome", [8] = "Troll", [10] = "Bloodelf", [11] = "Draenei" }
J.RACE_NAME = { [1] = "Human", [2] = "Orc", [3] = "Dwarf", [4] = "Night Elf", [5] = "Undead", [6] = "Tauren", [7] = "Gnome", [8] = "Troll", [10] = "Blood Elf", [11] = "Draenei" }
J.RACE_FACTION = { [1] = "A", [3] = "A", [4] = "A", [7] = "A", [11] = "A", [2] = "H", [5] = "H", [6] = "H", [8] = "H", [10] = "H" }
local RACE_TOKENS = { Human = 1, Orc = 2, Dwarf = 3, NightElf = 4, Scourge = 5, Tauren = 6, Gnome = 7, Troll = 8, BloodElf = 10, Draenei = 11 }
local RACE_MASK = { A = 1101, H = 690 }
local ALL_CLASSES = 1535
-- The game's PvP flag icons; the crest fills the top left of the texture.
J.FACTION_CREST = { H = "Interface\\TargetingFrame\\UI-PVP-Horde", A = "Interface\\TargetingFrame\\UI-PVP-Alliance" }
J.FACTION_CREST_COORDS = { 0, 0.62, 0, 0.62 }
J.FACTION_COLOR = { A = "6aa8ff", H = "ff5a4a" }
J.FACTION_NAME = { A = "Alliance", H = "Horde" }

local function playerRaceId()
	local _, token = UnitRace("player")
	return RACE_TOKENS[token or ""] or 0
end

function J.ClassIcon(class, size)
	local file = CLASS_TOKENS[class]
	local c = file and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[file]
	if not c then return "" end
	size = size or 16
	return string.format("|TInterface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes:%d:%d:0:0:256:256:%d:%d:%d:%d|t", size, size, c[1] * 256, c[2] * 256, c[3] * 256, c[4] * 256)
end

local function raceIconPath(race, gender)
	return "Interface\\Icons\\Achievement_Character_" .. J.RACE_ICON[race] .. (gender == 1 and "_Female" or "_Male")
end

function J.RaceIcon(race, gender, size)
	if not J.RACE_ICON[race] then return "" end
	size = size or 16
	return string.format("|T%s:%d:%d|t", raceIconPath(race, gender), size, size)
end

-- A class's name as the client shows it.
function J.ClassName(class)
	local file = CLASS_TOKENS[class]
	return file and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file] or file) or nil
end

local function className(mask)
	local names = {}
	for id = 1, 11 do
		local token = CLASS_TOKENS[id]
		if token and bit.band(mask, 2 ^ (id - 1)) ~= 0 then
			table.insert(names, (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or (token:sub(1, 1) .. token:sub(2):lower()))
		end
	end
	return table.concat(names, " or ")
end

local function raceMask(entry)
	return tonumber(entry and entry.raceMask) or 0
end

function J.EntryFaction(entry)
	if not entry then return nil end
	if entry.faction then return entry.faction end
	local mask = raceMask(entry)
	if mask == 0 then return nil end
	local a, h = bit.band(mask, RACE_MASK.A) ~= 0, bit.band(mask, RACE_MASK.H) ~= 0
	if a and not h then return "A" end
	if h and not a then return "H" end
	return nil
end

function J.OtherRace(entry)
	local mask = raceMask(entry)
	if mask == 0 then return false end
	local id = playerRaceId()
	return id ~= 0 and bit.band(mask, 2 ^ (id - 1)) == 0
end

function J.OtherFaction(entry)
	local f = J.EntryFaction(entry)
	local mine = playerFaction()
	return f ~= nil and mine ~= nil and f ~= mine
end

function J.OtherClass(entry)
	local mask = tonumber(entry and entry.classMask) or 0
	local id = playerClassId()
	return mask ~= 0 and id ~= 0 and bit.band(mask, 2 ^ (id - 1)) == 0
end

function J.OtherTag(entry)
	local parts = {}
	if J.OtherFaction(entry) then table.insert(parts, J.FACTION_NAME[J.EntryFaction(entry)]) end
	if J.OtherClass(entry) then table.insert(parts, className(tonumber(entry.classMask) or 0)) end
	if #parts == 0 then return nil end
	return table.concat(parts, ", ")
end

local function joinOr(names)
	if #names < 3 then return table.concat(names, " or ") end
	return table.concat(names, ", ", 1, #names - 1) .. ", or " .. names[#names]
end

function J.Restrictions(entry)
	local out = {}
	local f, mask = J.EntryFaction(entry), raceMask(entry)
	if f then table.insert(out, { kind = "faction", id = f, text = J.FACTION_NAME[f] .. " only" }) end
	local wide = f and RACE_MASK[f] or RACE_MASK.A + RACE_MASK.H
	if mask ~= 0 and bit.band(mask, wide) ~= wide then
		local ids, names = {}, {}
		for id = 1, 11 do
			if J.RACE_NAME[id] and bit.band(mask, 2 ^ (id - 1)) ~= 0 then
				table.insert(ids, id)
				table.insert(names, J.RACE_NAME[id])
			end
		end
		for _, id in ipairs(ids) do table.insert(out, { kind = "race", id = id, text = joinOr(names) .. " only" }) end
	end
	local classes = tonumber(entry and entry.classMask) or 0
	if classes ~= 0 and bit.band(classes, ALL_CLASSES) ~= ALL_CLASSES then
		local ids, names = {}, {}
		for id = 1, 11 do
			if CLASS_TOKENS[id] and bit.band(classes, 2 ^ (id - 1)) ~= 0 then
				table.insert(ids, id)
				table.insert(names, J.ClassName(id))
			end
		end
		for _, id in ipairs(ids) do table.insert(out, { kind = "class", id = id, text = joinOr(names) .. " only" }) end
	end
	return out
end

function J.RestrictionColor(entry)
	local f = J.EntryFaction(entry)
	if f == "H" then return 1, 0.35, 0.29 end
	if f == "A" then return 0.42, 0.66, 1 end
	local only
	for _, r in ipairs(J.Restrictions(entry)) do
		if r.kind ~= "class" or only then return nil end
		only = r.id
	end
	local c = only and RAID_CLASS_COLORS and RAID_CLASS_COLORS[CLASS_TOKENS[only]]
	if c then return c.r, c.g, c.b end
	return nil
end

function J.CreateMarks(parent, size)
	size = size or 16
	local marks = CreateFrame("Frame", nil, parent)
	marks:SetSize(1, size)
	marks:Hide()
	local icons = {}
	local function icon(i)
		local b = icons[i]
		if b then return b end
		b = CreateFrame("Button", nil, marks)
		b:SetSize(size, size)
		b:SetPoint("LEFT", marks, "LEFT", (i - 1) * (size + 2), 0)
		b.tex = b:CreateTexture(nil, "ARTWORK")
		b.tex:SetAllPoints(b)
		b:SetScript("OnEnter", function (self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(self.text, 1, 1, 1)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		b:SetScript("OnClick", function (_, button)
			local click = parent:GetScript("OnClick")
			if click then click(parent, button) end
		end)
		icons[i] = b
		return b
	end
	function marks:SetEntry(entry)
		local list = J.Restrictions(entry)
		for i, r in ipairs(list) do
			local b = icon(i)
			b.text = r.text
			if r.kind == "faction" then
				local c = J.FACTION_CREST_COORDS
				b.tex:SetTexture(J.FACTION_CREST[r.id])
				b.tex:SetTexCoord(c[1], c[2], c[3], c[4])
			elseif r.kind == "race" then
				b.tex:SetTexture(raceIconPath(r.id))
				b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			else
				local c = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[CLASS_TOKENS[r.id]] or { 0, 1, 0, 1 }
				b.tex:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
				b.tex:SetTexCoord(c[1], c[2], c[3], c[4])
			end
			b:Show()
		end
		for i = #list + 1, #icons do icons[i]:Hide() end
		local width = #list * (size + 2)
		self:SetWidth(math.max(1, width))
		if #list > 0 then self:Show() else self:Hide() end
		return width
	end
	return marks
end

local function doneOnAccount(entry)
	return entry and (entry.doneHere or entry.first ~= nil)
end

function J.DoneState(entry)
	if not entry then return nil end
	if entry.doneHere then return "here" end
	if entry.first then return "account" end
	if J.StageLocked(entry.era) then return "locked" end
	return nil
end

function J.DoneButLocked(entry)
	return doneOnAccount(entry) and J.StageLocked(entry.era) or false
end

function J.ApplyDoneLook(host, entry, opts)
	local state = J.DoneState(entry)
	J.SetLocked(host, state == "locked", opts)
	return state
end

function J.FormatDate(t)
	t = tonumber(t) or 0
	if t <= 0 then return nil end
	return date("%m/%d/%y", t)
end

function J.AddFirstDoneLine(tooltip, first)
	if not first then return false end
	local name = first.name or (J.Account and J.Account.Name(first.guid)) or "another character"
	local when = J.FormatDate(first.date)
	tooltip:AddLine(when and ("First done " .. when .. " by " .. name) or ("Done by " .. name), 1, 0.82, 0, true)
	return true
end

function J.AddAccountLines(tooltip, entry)
	if not entry then return end
	J.AddFirstDoneLine(tooltip, entry.first)
	if J.StageLocked(entry.era) then
		local c = J.LOCK_LINE_COLOR
		tooltip:AddLine(J.LockLine(entry.era), c[1], c[2], c[3], true)
	end
end

function J.CountIn(entry, view)
	if not entry then return 0, 0 end
	if view == "C" or entry.scope == "character" then
		local side = playerFaction()
		if J.OtherFaction(entry) or J.OtherRace(entry) or J.OtherClass(entry) or ((view == "A" or view == "H") and side ~= view) then return 0, 0 end
		return entry.doneHere and 1 or 0, 1
	end
	if view == "A" or view == "H" then
		local f = J.EntryFaction(entry)
		if f and f ~= view then return 0, 0 end
		return entry.by and entry.by[view] and 1 or 0, 1
	end
	if entry.same then -- the two factions' versions of the very same thing: the account view has one, the player's own faction's, done when either is
		if entry.faction ~= J.OwnFaction() then return 0, 0 end
		return (doneOnAccount(entry) or doneOnAccount(entry.same)) and 1 or 0, 1
	end
	if entry.scope == "faction" then
		local doneA, totalA = J.CountIn(entry, "A")
		local doneH, totalH = J.CountIn(entry, "H")
		return doneA + doneH, totalA + totalH
	end
	return doneOnAccount(entry) and 1 or 0, 1
end

function J.InView(entry, view)
	return select(2, J.CountIn(entry, view)) > 0
end

function J.DoneIn(entry, view)
	local done, total = J.CountIn(entry, view)
	return total > 0 and done == total
end

J.VIEW_ORDER = { "E", "H", "A", "C" }
J.VIEW_NAMES = { E = "Account", H = "Horde", A = "Alliance", C = "Character" }
local VIEWS = { E = true, H = true, A = true, C = true }
local registeredViews = {}

function J.OwnFaction()
	return playerFaction() or "A"
end

function J.MasterView()
	local v = JournalCharDB and JournalCharDB.masterView
	return VIEWS[v] and v or "E"
end

function J.SetMasterView(view, key)
	if not VIEWS[view] or not JournalCharDB then return end
	JournalCharDB.masterView = view
	J.Fire("COMPLETION_VIEW", key, view)
	J.Fire("MASTER_VIEW", view)
end

function J.RegisterViews(key, views)
	registeredViews[key] = views
end

function J.ViewsOf(key)
	return registeredViews[key]
end

function J.ViewFor(key)
	local choice = J.MasterView()
	local views = registeredViews[key]
	if not views or views[choice] then return choice end
	local own = J.OwnFaction()
	local other = own == "A" and "H" or "A"
	local order = (choice == "A" or choice == "H") and { "E", "C", own, other } or { own, "E", "C", other }
	for _, v in ipairs(order) do
		if views[v] then return v end
	end
	return choice
end

function J.CompletionView(key, default)
	if not registeredViews[key] and not (JournalCharDB and JournalCharDB.masterView) then return default or "E" end
	return J.ViewFor(key)
end

function J.SetCompletionView(key, view)
	J.SetMasterView(view, key)
end

function J.CountDone(list, view)
	if view then
		local c = { done = 0, total = 0 }
		for _, e in ipairs(list or {}) do
			local done, total = J.CountIn(e, view)
			c.done, c.total = c.done + done, c.total + total
		end
		return c
	end
	local c = { account = 0, total = 0, here = 0, hereTotal = 0 }
	for _, e in ipairs(list or {}) do
		c.total = c.total + 1
		if doneOnAccount(e) then c.account = c.account + 1 end
		if not J.OtherFaction(e) and not J.OtherRace(e) and not J.OtherClass(e) then
			c.hereTotal = c.hereTotal + 1
			if e.doneHere then c.here = c.here + 1 end
		end
	end
	return c
end

function J.TotalsText(c)
	return "Account " .. c.account .. "/" .. c.total .. " - This character " .. c.here .. "/" .. c.hereTotal
end

-- Done for a filter: in the view, or anywhere on the account without one.
local function doneFor(e, view)
	if view then return J.DoneIn(e, view) end
	return doneOnAccount(e) and true or false
end

J.FILTERS = {
	{ key = "doneHere", text = "Done by this character", test = function (e) return e.doneHere and true or false end },
	{ key = "doneAccount", text = "Done on another character", test = function (e, view) return not e.doneHere and (view and J.DoneIn(e, view) or not view and e.first ~= nil) end },
	{ key = "notDone", text = "Not done", test = function (e, view) return not doneFor(e, view) end },
	{ key = "locked", text = "Locked by progression", test = function (e, view) return J.StageLocked(e.era) and not doneFor(e, view) end },
}

function J.FilterCategories(extra, omit)
	local out = {}
	for _, c in ipairs(J.FILTERS) do if not (omit and omit[c.key]) then table.insert(out, c) end end
	for _, c in ipairs(extra or {}) do table.insert(out, c) end
	return out
end

local function catsOf(scope, cats)
	return cats or registeredFilters[scope] or J.FILTERS
end

local function applies(c)
	return not c.when or c.when() and true or false
end

-- Several choices at once, and one FILTER_CHANGED for all of them. pick(category): on, off, or nil to leave it.
local function setMany(scope, cats, pick)
	if not JournalCharDB then return end
	local changed, locked = false, nil
	for _, c in ipairs(cats) do
		local on = pick(c)
		if on ~= nil and on ~= J.FilterShown(scope, c.key) then
			saveFilter(scope, c.key, on)
			changed = true
			if c.key == "locked" then locked = not on end
		end
	end
	if not changed then return end
	J.Fire("FILTER_CHANGED", scope)
	if locked ~= nil then J.Fire("HIDE_LOCKED", scope, locked) end
end

function J.ShowAll(scope, cats)
	setMany(scope, catsOf(scope, cats), function () return true end)
end

function J.ResetFilters(scope, cats)
	setMany(scope, catsOf(scope, cats), function (c) return c.default ~= false end)
end

function J.ShowOnly(scope, key, cats)
	cats = catsOf(scope, cats)
	local section
	for _, c in ipairs(cats) do if c.key == key then section = c.section or "" end end
	setMany(scope, cats, function (c)
		if (c.section or "") ~= section or not applies(c) then return nil end
		return c.key == key
	end)
end

function J.FiltersChanged(scope, cats)
	local out = {}
	for _, c in ipairs(catsOf(scope, cats)) do
		if applies(c) and J.FilterShown(scope, c.key) ~= (c.default ~= false) then table.insert(out, c) end
	end
	return out
end

function J.FilterTest(scope, cats)
	local hidden, groups, bySection = {}, {}, {}
	for _, c in ipairs(catsOf(scope, cats)) do
		if applies(c) then
			local on = J.FilterShown(scope, c.key)
			if c.any then
				local name = c.section or ""
				if not bySection[name] then
					bySection[name] = { cats = {}, off = false }
					table.insert(groups, bySection[name])
				end
				table.insert(bySection[name].cats, { test = c.test, on = on })
				if not on then bySection[name].off = true end
			elseif not on then
				table.insert(hidden, c)
			end
		end
	end
	return function (e, view)
		for _, c in ipairs(hidden) do if c.test(e, view) then return false end end
		for _, g in ipairs(groups) do
			if g.off then
				local member, shown = false, false
				for _, c in ipairs(g.cats) do
					if c.test(e, view) then
						member = true
						if c.on then shown = true break end
					end
				end
				if member and not shown then return false end
			end
		end
		return true
	end
end

function J.FilterEntries(list, scope, cats, view)
	local passes = J.FilterTest(scope, cats)
	local out = {}
	for _, e in ipairs(list) do
		if (not view or J.InView(e, view)) and passes(e, view) then table.insert(out, e) end
	end
	return out
end

-- A square item button with a quality border.
function J.CreateItemButton(parent, size)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(size or 37, size or 37)
	btn.icon = btn:CreateTexture(nil, "ARTWORK")
	btn.icon:SetAllPoints(btn)
	btn.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	btn.border = btn:CreateTexture(nil, "OVERLAY")
	btn.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	btn.border:SetBlendMode("ADD")
	btn.border:SetPoint("CENTER", btn, "CENTER")
	btn.border:SetSize((size or 37) * 1.8, (size or 37) * 1.8)
	btn.border:Hide()
	btn.count = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	btn.count:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
	local hl = btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(btn)
	hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	hl:SetBlendMode("ADD")

	btn.SetItem = function (self, texture, quality, count)
		self.icon:SetTexture(texture)
		if quality and quality >= 2 then
			local r, g, b = J.QualityColor(quality)
			self.border:SetVertexColor(r, g, b)
			self.border:Show()
		else
			self.border:Hide()
		end
		self.count:SetText(count and count > 1 and count or "")
	end
	return btn
end

-----------------------------------------
-- journal widgets

-- A tab along the top of a pane. The stock top tab (TabButtonTemplate) without DragonUI, a red
-- DragonUI button with a gold edge for the selected one with it.
function J.CreateTab(parent, text, onClick)
	local D = J.Dragon()
	local tab
	if D then
		tab = J.CreateButton(parent, text, 80, 22)
		tab:SetWidth(math.max(70, tab:GetFontString():GetStringWidth() + 24))
		tab.edge = CreateFrame("Frame", nil, tab)
		tab.edge:SetPoint("TOPLEFT", tab, "TOPLEFT", -3, 3)
		tab.edge:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 3, -3)
		tab.edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
		tab.edge:SetBackdropBorderColor(1, 0.82, 0, 1)
		tab.edge:Hide()
		function tab:SetSelected(selected)
			if selected then self.edge:Show() else self.edge:Hide() end
		end
	else
		tab = CreateFrame("Button", uniqueName("Tab"), parent, "TabButtonTemplate")
		tab:SetText(text)
		PanelTemplates_TabResize(tab, 4)
		function tab:SetSelected(selected)
			if selected then PanelTemplates_SelectTab(self) else PanelTemplates_DeselectTab(self) end
		end
	end
	tab:SetScript("OnClick", function (self)
		PlaySound("igCharacterInfoTab")
		onClick(self)
	end)
	return tab
end

-- A button that opens a menu (EasyMenu) under itself: "Classic", "10 Player", "All Classes".
-- items() returns the EasyMenu entries when it opens.
local menuFrame = CreateFrame("Frame", "JournalMenu", UIParent, "UIDropDownMenuTemplate")

function J.CreateDropdown(parent, width, items)
	local btn = J.CreateButton(parent, "", width or 120, 22)
	local arrow = btn:CreateTexture(nil, "OVERLAY")
	arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
	arrow:SetSize(10, 12)
	arrow:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
	local fs = btn:GetFontString()
	if fs then
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", btn, "LEFT", 8, 0)
		fs:SetPoint("RIGHT", arrow, "LEFT", -2, 0)
	end
	btn:SetScript("OnClick", function (self)
		if DropDownList1 and DropDownList1:IsShown() and menuFrame.owner == self then
			CloseDropDownMenus()
			return
		end
		menuFrame.owner = self
		EasyMenu(items(), menuFrame, self, 0, 0, "MENU")
	end)
	return btn
end

-- Tofu (Shell): the Sync row at the top of a sub-tab's page (Chris, 2026-12-21, chosen from mockups over Sync in the title bar): Auto-sync and Sync now at the right, and at the left a red text only while the character is out of sync. The row stays when there is no text. The page's scroll area starts J.SYNC_BAR_HEIGHT lower. spec:
--   notice = fn() -> text or nil     what to say while this character is out of sync
--   tip = fn() -> text               Sync now's hover: what it copies
--   blocked = fn() -> reason or nil  why Sync can't run right now (grays both out, and says why on hover)
--   run = fn()                       Sync now
--   auto = { get = fn() -> true, false, or nil (not known yet: hidden), set = fn(on), tip = text } or nil
-- bar:Refresh() after anything those read changes; J.RefreshTitleSync() refreshes every row on screen too.
J.SYNC_BAR_HEIGHT = 26
J.syncBars = {}

function J.CreateSyncBar(parent, spec)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -4)
	bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, -4)
	bar:SetHeight(J.SYNC_BAR_HEIGHT - 4)
	local button = J.CreateButton(bar, "Sync now", 86, 20)
	button:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
	local auto = J.CreateCheck(bar, "Auto-sync")
	local text = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	text:SetPoint("LEFT", bar, "LEFT", 4, 0)
	text:SetHeight(20)
	text:SetJustifyH("LEFT")
	text:SetTextColor(1, 0.35, 0.3)
	bar.button, bar.auto, bar.text = button, auto, text

	local function hover(control, title, body)
		-- hover still says why a grayed-out control is off (where the client has the call)
		if control.SetMotionScriptsWhileDisabled then control:SetMotionScriptsWhileDisabled(true) end
		control:SetScript("OnEnter", function (self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
			GameTooltip:AddLine(title)
			local why = spec.blocked and spec.blocked()
			if why then GameTooltip:AddLine(why, 1, 0.3, 0.3, true) end
			local line = body()
			if line and line ~= "" then GameTooltip:AddLine(line, 1, 1, 1, true) end
			GameTooltip:Show()
		end)
		control:SetScript("OnLeave", function () GameTooltip:Hide() end)
	end
	hover(button, "Sync now", function () return spec.tip and spec.tip() end)
	hover(auto, "Auto-sync", function () return spec.auto and spec.auto.tip end)
	button:SetScript("OnClick", function ()
		if not (spec.blocked and spec.blocked()) then spec.run() end
	end)
	auto:SetScript("OnClick", function (self)
		if spec.auto then spec.auto.set(self:GetChecked() and true or false) end
	end)

	function bar:Refresh()
		local why = spec.blocked and spec.blocked()
		J.SetEnabled(button, not why)
		local on = spec.auto and spec.auto.get()
		if on == nil then
			auto:Hide()
			text:SetPoint("RIGHT", button, "LEFT", -8, 0)
		else
			auto:ClearAllPoints()
			auto:SetPoint("RIGHT", button, "LEFT", -(math.ceil(auto.label:GetStringWidth() or 50) + 12), 0)
			auto:SetChecked(on and true or false)
			J.SetEnabled(auto, not why)
			auto:Show()
			text:SetPoint("RIGHT", auto, "LEFT", -8, 0)
		end
		text:SetText(spec.notice and spec.notice() or "")
	end
	table.insert(J.syncBars, bar)
	return bar
end

-----------------------------------------
-- Tofu (Shell, K6): the achievement box, one for the whole Journal (Chris, 2026-12-21). A header row (a caret, the label, "done / total", and a bar that fills the rest of the row), and under it, while open, the achievements in two columns, a series as one row (its last step, with the progress toward it; TofuSeries.lua). It counts by the view (J.CountIn, J.DoneIn): a faction view holds the neutral achievements plus that faction's own, the account view all of them, a neutral one (scope "faction") counted once per faction. A neutral achievement is never cloned per faction: the view decides whose characters count.
--
--   J.CreateAchievementBox(parent, opts)   a frame the page places itself (TOPLEFT and a width); opts.onResize(box) runs when its height changes (opened, closed, new data)
--   box:SetData(key, label, entries, view)   key names the box (its open state is kept per character in JournalCharDB.achBoxOpen[key]); entries are core entries (Widgets.lua, Account-wide display) with an id, in the order to list them; view "E", "A", "H", or "C" (nil: "E")
--   box:GetCounts()                   done, total in the view
--   box:IsOpen(), box:SetOpen(on)     the list shown or not
--   box:GetContentHeight()            the height it needs: J.ACH_BOX_HEADER, plus the rows while open; 0 for a box with nothing in the view (it hides)
--   J.AchievementEntriesFromFactions(listA, listH, era)   core entries from two lists of { id, done, date, by } (one per faction, as PvP's PVPA sends): scope "faction", tagged with the faction when only one list has it, by = the first of each faction; era a number or fn(id)
--
-- A row: green done in the view; gold half done (the account view of a neutral achievement only one faction has); gray not done; gray with a padlock when past the character's stage and not done. Its hover: name, description, who earned it first (per faction on the account view), what is missing, the lock line, and "Click to open it in the Achievements tab." A click calls Journal.OpenAchievement(id).

-- The one expand and collapse arrow of the Journal (Chris, 2026-12-24 and 2026-12-26): a small button, its arrow right while closed and down while open. Both are the chat window's scroll down button, cropped to its edge, and turned a quarter for closed. texture is square, J.CARET_SIZE across; a texture used for anything else afterwards needs its SetTexCoord set again.
J.CARET_SIZE = 12
local CARET_LEFT, CARET_RIGHT, CARET_TOP, CARET_BOTTOM = 3 / 32, 28 / 32, 4 / 32, 27 / 32
function J.SetCaret(texture, open)
	texture:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
	if open then
		texture:SetTexCoord(CARET_LEFT, CARET_RIGHT, CARET_TOP, CARET_BOTTOM)
	else -- the corners in the client's order: upper left, lower left, upper right, lower right
		texture:SetTexCoord(CARET_RIGHT, CARET_TOP, CARET_LEFT, CARET_TOP, CARET_RIGHT, CARET_BOTTOM, CARET_LEFT, CARET_BOTTOM)
	end
end

J.ACH_BOX_HEADER = 20
J.ACH_BOX_ROW = 16

local ACH_GREEN, ACH_GOLD, ACH_GRAY = "40ff40", "ffd200", "8a8a8a"
local FACTION_NAME = { A = "Alliance", H = "Horde" }
local FACTION_COLOR = { A = "6aa8ff", H = "ff5a4a" }

local function achInfo(id)
	if not GetAchievementInfo or not id or id == 0 then return nil end
	local ok, aid, name, _, _, _, _, _, description, _, icon = pcall(GetAchievementInfo, id)
	if not ok or not aid then return nil end
	return { name = name, description = description, icon = icon }
end

local function earnedLine(tip, prefix, first)
	if not first then return end
	local name = first.name or (J.Account and first.guid and J.Account.Name(first.guid)) or "another character"
	local when = J.FormatDate(first.date)
	tip:AddLine(prefix .. (when and ("First earned " .. when .. " by " .. name) or ("Earned by " .. name)), 0.25, 1, 0.25, true)
end

-- The state of an entry in a view: "done", "half", "locked", or "open"; nil when it is not in the view.
local function achState(e, view)
	local done, total = J.CountIn(e, view)
	if total == 0 then return nil end
	if done >= total then return "done" end
	if done > 0 then return "half" end
	if J.StageLocked(e.era) then return "locked" end
	return "open"
end
J.AchievementState = achState

-- What a series' steps have in common before a colon ("Gladiator: "), left out of its hover's list.
local function commonPrefix(names)
	local prefix = names[1] and names[1]:match("^[^:]+: ")
	for _, name in ipairs(names) do
		if not prefix or name:sub(1, #prefix) ~= prefix then return "" end
	end
	return prefix or ""
end

-- The hover's lines for a series: the steps earned and the number so far, each step up to the next one, then how many are left.
local function seriesLines(tip, row, view)
	local steps, p, needs = row.steps, J.Series.Progress(row, view), J.Series.Needs(row.steps)
	local line = "Step " .. p.done .. " of " .. p.total .. " earned"
	if p.have then
		line = line .. " · " .. J.Number(p.have) .. " / " .. J.Number(p.need)
		local who = p.who and p.who > 0 and J.Account and J.Account.Name(p.who)
		if who then line = line .. " (" .. who .. ")" end
	end
	tip:AddLine(line, 1, 1, 1, true)
	local names, nextStep = {}, nil
	for i, step in ipairs(steps) do
		local info = achInfo(step.id)
		names[i] = info and info.name or ("Achievement " .. step.id)
	end
	local skip = #commonPrefix(names)
	for i, step in ipairs(steps) do
		local done = J.CountIn(step, p.side) > 0
		if done or not nextStep then
			local name = names[i]:sub(skip + 1)
			local need = needs and J.Number(needs[i])
			if need and not name:find(tostring(needs[i]), 1, true) and not name:find(need, 1, true) then name = need .. " · " .. name end
			if done then tip:AddLine(name, 0.25, 1, 0.25) else
				nextStep = i
				tip:AddLine(name .. " (next)", 1, 0.82, 0)
			end
		end
	end
	local left = #steps - p.done - 1
	if left > 0 then
		local range = needs and nextStep and needs[nextStep + 1] and (J.Number(needs[nextStep + 1]) .. (left > 1 and (" to " .. J.Number(needs[#needs])) or "") .. " · ") or ""
		tip:AddLine(range .. left .. " more step" .. (left == 1 and "" or "s"), 0.6, 0.6, 0.6)
	end
end

local function achTooltip(tip, row, view, info)
	local e = row.entry
	tip:AddLine(info and info.name or ("Achievement " .. e.id))
	if info and info.description and info.description ~= "" then tip:AddLine(info.description, 1, 1, 1, true) end
	if row.steps then seriesLines(tip, row, view) end
	local state = achState(e, view)
	if view == "C" then
		if e.doneHere then tip:AddLine("Earned by this character.", 0.25, 1, 0.25) else tip:AddLine("Not earned by this character yet.", 0.6, 0.6, 0.6) end
	elseif view == "A" or view == "H" then
		local first = e.by and e.by[view]
		if first then earnedLine(tip, "", first) else tip:AddLine("Not earned by any of your " .. FACTION_NAME[view] .. " characters yet.", 0.6, 0.6, 0.6, true) end
	elseif e.scope == "faction" and not e.faction then
		for _, f in ipairs({ "H", "A" }) do
			local first = e.by and e.by[f]
			local tag = "|cff" .. FACTION_COLOR[f] .. FACTION_NAME[f] .. ":|r "
			if first then earnedLine(tip, tag, first) else tip:AddLine(tag .. "not earned yet", 0.6, 0.6, 0.6, true) end
		end
		if state == "half" then
			local missing = e.by and e.by.A and "H" or "A"
			tip:AddLine("Your " .. FACTION_NAME[missing] .. " characters still need it.", 1, 0.82, 0, true)
		end
	else
		local first = e.first or (e.faction and e.by and e.by[e.faction])
		if first then earnedLine(tip, "", first) else tip:AddLine("Not earned by any of your characters yet.", 0.6, 0.6, 0.6, true) end
	end
	J.AddLockLine(tip, e.era)
	tip:AddLine("Click to open it in the Achievements tab.", 0.6, 0.6, 0.6)
end

function J.CreateAchievementBox(parent, opts)
	opts = opts or {}
	local box = CreateFrame("Frame", nil, parent)
	box:SetHeight(1)
	local key, label, entries, view = nil, "", {}, "E"
	local shown = {}  -- { entry, steps, state }: the entries in the view, of a series its last step (J.Series.Rows)
	local doneCount, totalCount = 0, 0
	local lastHeight

	-- the header: the whole row toggles the list
	local header = CreateFrame("Button", nil, box)
	header:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
	header:SetHeight(J.ACH_BOX_HEADER)
	local light = header:CreateTexture(nil, "HIGHLIGHT")
	light:SetAllPoints(header)
	light:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	light:SetBlendMode("ADD")
	local caret = header:CreateTexture(nil, "OVERLAY")
	caret:SetSize(J.CARET_SIZE, J.CARET_SIZE)
	caret:SetPoint("LEFT", header, "LEFT", 0, 0)
	local text = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	text:SetPoint("LEFT", caret, "RIGHT", 4, 0)
	text:SetJustifyH("LEFT")
	local bar = CreateFrame("StatusBar", nil, header)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	-- from the count to the right edge, with a border and a dark track, so an empty bar still shows (Chris, 2026-12-21)
	bar:SetHeight(12)
	bar:SetPoint("LEFT", text, "RIGHT", 8, 0)
	bar:SetPoint("RIGHT", header, "RIGHT", -2, 0)
	bar:SetMinMaxValues(0, 1)
	bar.edge = bar:CreateTexture(nil, "BACKGROUND")
	bar.edge:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 1)
	bar.edge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
	bar.edge:SetTexture(0.5, 0.45, 0.35, 1)
	bar.bg = bar:CreateTexture(nil, "BORDER")
	bar.bg:SetAllPoints(bar)
	bar.bg:SetTexture(0.06, 0.05, 0.04, 1)
	bar:EnableMouse(false)
	box.header, box.caret, box.text, box.bar = header, caret, text, bar

	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, box)
		b:SetHeight(J.ACH_BOX_ROW)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetPoint("LEFT", b, "LEFT", 0, 0)
		b.text:SetPoint("RIGHT", b, "RIGHT", 0, 0)
		b.text:SetJustifyH("LEFT")
		b.lock = b:CreateTexture(nil, "OVERLAY")
		b.lock:SetTexture(J.LOCK_TEXTURE)
		b.lock:SetTexCoord(J.LOCK_COORDS[1], J.LOCK_COORDS[2], J.LOCK_COORDS[3], J.LOCK_COORDS[4])
		b.lock:SetSize(10, 12)
		b.lock:SetPoint("RIGHT", b, "LEFT", -1, 0)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b:SetScript("OnClick", function (self) if self.entry and Journal.OpenAchievement then Journal.OpenAchievement(self.entry.id) end end)
		b:SetScript("OnEnter", function (self)
			if not self.entry then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			achTooltip(GameTooltip, self.row, view, achInfo(self.entry.id))
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end)

	function box:IsOpen()
		local saved = key and JournalCharDB and JournalCharDB.achBoxOpen
		return saved and saved[key] and true or false
	end

	function box:GetCounts()
		return doneCount, totalCount
	end

	function box:GetContentHeight()
		if totalCount == 0 then return 0 end
		if not self:IsOpen() then return J.ACH_BOX_HEADER end
		return J.ACH_BOX_HEADER + math.ceil(#shown / 2) * J.ACH_BOX_ROW + 4
	end

	-- Places the rows for the box's width; tells the page when the height changed.
	function box:Layout()
		rows:Reset()
		local open = self:IsOpen()
		J.SetCaret(caret, open)
		if open then
			local width = math.max(200, self:GetWidth() or 0)
			local colW = math.floor((width - 14) / 2)
			local half = math.ceil(#shown / 2)
			for i, s in ipairs(shown) do
				local col = i <= half and 0 or 1
				local row = col == 0 and i - 1 or i - half - 1
				local b = rows:Get()
				b.entry, b.row = s.entry, s
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", self, "TOPLEFT", 14 + col * colW, -J.ACH_BOX_HEADER - row * J.ACH_BOX_ROW)
				b:SetWidth(colW - 8)
				local info = achInfo(s.entry.id)
				local name = info and info.name or ("Achievement " .. s.entry.id)
				local color = (s.state == "done" and ACH_GREEN) or (s.state == "half" and ACH_GOLD) or ACH_GRAY
				local progress = ""
				if s.steps and s.state ~= "done" then
					local p = J.Series.Progress(s, view)
					progress = "  |cffd8c8a0" .. J.Number(p.have or p.done) .. " / " .. J.Number(p.need or p.total) .. "|r"
				end
				b.text:SetText("|cff" .. color .. name .. "|r" .. progress)
				if s.state == "locked" then b.lock:Show() else b.lock:Hide() end
			end
		end
		local h = self:GetContentHeight()
		if h > 0 then self:Show() else self:Hide() end
		self:SetHeight(math.max(1, h))
		if h ~= lastHeight then
			lastHeight = h
			if opts.onResize then opts.onResize(self) end
		end
	end

	function box:SetOpen(on)
		if not key or not JournalCharDB then return end
		JournalCharDB.achBoxOpen = JournalCharDB.achBoxOpen or {}
		JournalCharDB.achBoxOpen[key] = on and true or nil
		if on then
			for _, row in ipairs(shown) do
				if row.steps then J.Series.WantAmounts() break end
			end
		end
		self:Layout()
	end

	function box:SetData(newKey, newLabel, newEntries, newView)
		key, label, entries, view = newKey, newLabel or "", newEntries or {}, newView or "E"
		shown, doneCount, totalCount = {}, 0, 0
		local series = false
		for _, row in ipairs(J.Series.Rows(entries, view)) do
			local done, total = J.CountIn(row.entry, view)
			doneCount, totalCount = doneCount + done, totalCount + total
			row.state = achState(row.entry, view)
			series = series or row.steps ~= nil
			table.insert(shown, row)
		end
		if series and self:IsOpen() then J.Series.WantAmounts() end
		local full = totalCount > 0 and doneCount >= totalCount
		text:SetText((full and "|cff" .. ACH_GREEN or "|cffd8c8a0") .. label .. " " .. doneCount .. " / " .. totalCount .. "|r")
		bar:SetMinMaxValues(0, math.max(1, totalCount))
		bar:SetValue(doneCount)
		if full then bar:SetStatusBarColor(0.25, 1, 0.25) else bar:SetStatusBarColor(0.9, 0.7, 0.1) end
		self:Layout()
	end

	-- The series or the numbers toward their last steps came in.
	local function refresh()
		if key and box:IsVisible() then box:SetData(key, label, entries, view) end
	end
	J.On("SERIES", refresh)
	J.On("AMOUNTS", refresh)

	header:SetScript("OnClick", function () box:SetOpen(not box:IsOpen()) end)
	header:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(label)
		GameTooltip:AddLine(string.format("%d of %d earned%s.", doneCount, totalCount, view == "E" and " (a neutral achievement counts once for each faction)" or ""), 1, 1, 1, true)
		GameTooltip:AddLine("A series of achievements counts once, when its last one is earned.", 1, 1, 1, true)
		GameTooltip:AddLine(box:IsOpen() and "Click to hide them." or "Click to show them.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	header:SetScript("OnLeave", function () GameTooltip:Hide() end)
	box:SetScript("OnSizeChanged", function (self) if self:IsOpen() then self:Layout() end end)
	return box
end

function J.AchievementEntriesFromFactions(listA, listH, era)
	local out, byId = {}, {}
	local function add(list, f)
		for _, a in ipairs(list or {}) do
			local e = byId[a.id]
			if not e then
				local stage = type(era) == "function" and era(a.id) or era or 0
				e = { id = a.id, scope = "faction", era = stage, by = {}, sides = {} }
				byId[a.id] = e
				table.insert(out, e)
			end
			e.sides[f] = true
			if a.done then e.by[f] = { guid = 0, date = tonumber(a.date) or 0, name = a.by } end
		end
	end
	add(listA, "A")
	add(listH, "H")
	for _, e in ipairs(out) do
		if e.sides.A and not e.sides.H then e.faction = "A" elseif e.sides.H and not e.sides.A then e.faction = "H" end
		e.sides = nil
		local a, h = e.by.A, e.by.H
		if a and h then
			if a.date > 0 and (h.date == 0 or a.date <= h.date) then e.first = a else e.first = h end
		else
			e.first = a or h
		end
	end
	return out
end

-- A scrolling area for content of any height: content is the child to put things on; call
-- area:SetContentHeight(h) after laying it out.
function J.CreateScrollArea(parent)
	local name = uniqueName("Scroll")
	local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(10, 10)
	scroll:SetScrollChild(content)
	scroll.content = content
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnSizeChanged", function (self, w)
		content:SetWidth(math.max(10, (w or self:GetWidth()) - 4))
	end)
	local _, CP = J.Dragon()
	if CP and CP.ReskinScrollBar then pcall(CP.ReskinScrollBar, scroll, scroll, -7, 18, -7, true) end
	-- The scroll child always draws at full brightness and above the scroll bar and any skin art: whatever a skin does to the scroll frame's alpha or levels, the page is never dimmed (Chris's screenshot, 2026-12-21: every page in the scroll area at about a third of its brightness under DragonUI). A fade asked of the scroll frame goes to its scroll bar.
	local bar = _G[name .. "ScrollBar"]
	local setAlpha = scroll.SetAlpha
	setAlpha(scroll, 1)
	content:SetAlpha(1)
	scroll.SetAlpha = function (_, a) if bar then bar:SetAlpha(a) end end
	content.SetAlpha = function () end
	if bar then bar:SetFrameLevel(scroll:GetFrameLevel() + 1) end
	content:SetFrameLevel(scroll:GetFrameLevel() + 3)

	function scroll:SetContentHeight(h)
		content:SetHeight(math.max(1, h))
		self:UpdateScrollChildRect()
		local maxScroll = math.max(0, h - self:GetHeight())
		if self:GetVerticalScroll() > maxScroll then self:SetVerticalScroll(maxScroll) end
		if bar then
			if maxScroll > 0 then bar:Show() else bar:Hide() end
		end
	end

	function scroll:ScrollToTop()
		self:SetVerticalScroll(0)
	end
	return scroll
end

-- A pool of frames made on demand: pool:Get() hands out the next one, pool:Reset() hides them all.
function J.CreatePool(make)
	local pool = { items = {}, used = 0 }
	function pool:Get()
		self.used = self.used + 1
		local item = self.items[self.used]
		if not item then
			item = make()
			self.items[self.used] = item
		end
		item:Show()
		return item
	end
	function pool:Reset()
		for i = 1, #self.items do self.items[i]:Hide() end
		self.used = 0
	end
	return pool
end

-- Creature previews. A 3.3.5 model frame shows a creature only once the client has it cached,
-- and SetCreature never asks the server for one it lacks, so one it hasn't met (a mount or pet
-- you don't own, a boss you never saw) stayed blank. The server sends the creature's record on
-- request (R), and the creature is set again until the frame reports a model file (GetModel).
-- A locked one keeps its colours under a dim light, with a padlock in the corner.
local MODEL_LIGHT = { 1, 0, 0, -0.707, -0.707, 0.7, 1.0, 1.0, 1.0, 0.8, 1.0, 1.0, 0.8 }
local MODEL_DIM = { 1, 0, 0, -0.707, -0.707, 0.3, 1.0, 1.0, 1.0, 0.3, 1.0, 1.0, 0.8 }
local MODEL_RETRY = 0.4
local MODEL_TRIES = 30 -- 12 seconds

local function modelLoaded(model)
	local file = model.GetModel and model:GetModel()
	return type(file) == "string" and file ~= ""
end

-- Creatures whose record was asked for this session: the client keeps it from then on.
local recordAsked = {}

local function askRecord(entry)
	if recordAsked[entry] or not J.Has(J.HELLO_MODELS) then return end
	recordAsked[entry] = true
	J.Request("R", { tostring(entry) })
end

-- The line in the middle of a viewer that has nothing to draw yet; nil clears it. Only viewers of J.CreateModelView have one.
local function setStatus(model, text)
	if model.status then model.status:SetText(text or "") end
end

local function frameCreature(model)
	ModelViewLib.Frame(model, model.shownEntry)
	if model.SetLight then model:SetLight(unpack(model.locked and MODEL_DIM or MODEL_LIGHT)) end
	setStatus(model, nil)
end

local modelLoader = CreateFrame("Frame")
modelLoader:Hide()
modelLoader.pending = {}
modelLoader.wait = 0
modelLoader:SetScript("OnUpdate", function (self, elapsed)
	self.wait = self.wait - elapsed
	if self.wait > 0 then return end
	self.wait = MODEL_RETRY
	for model in pairs(self.pending) do
		if not model:IsVisible() or not model.shownEntry then
			self.pending[model] = nil
		elseif modelLoaded(model) then
			frameCreature(model)
			self.pending[model] = nil
		else
			model.tries = model.tries + 1
			if model.tries > MODEL_TRIES then
				self.pending[model] = nil
				setStatus(model, "No preview available")
			else
				model:SetCreature(model.shownEntry)
			end
		end
	end
	if not next(self.pending) then self:Hide() end
end)

-- The padlock sits on a layer a level above the model (a sibling: the model draws over its own
-- regions' children), re-pinned on every call in case the window is re-levelled.
local function modelLock(model)
	local layer = model.lockLayer
	if not layer then
		layer = CreateFrame("Frame", nil, model:GetParent())
		layer:SetAllPoints(model)
		layer:EnableMouse(false)
		layer.icon = layer:CreateTexture(nil, "OVERLAY")
		layer.icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
		layer.icon:SetTexCoord(0, 0.71875, 0, 0.875)
		layer.icon:SetSize(23, 28)
		layer.icon:SetPoint("TOPRIGHT", layer, "TOPRIGHT", -10, -10)
		model:HookScript("OnHide", function () layer:Hide() end)
		model.lockLayer = layer
	end
	layer:SetFrameLevel(model:GetFrameLevel() + 1)
	return layer
end

-- The one model viewer of the Journal: every page that shows a 3D model makes it here, places it itself, and fills it with J.ShowCreature or J.ShowPlayer. A DressUpModel, because the 3.3.5 client draws a creature built from a player race's body white in a PlayerModel.
-- Drag turns, right-drag moves, the wheel zooms, a middle click resets (ModelView.lua); the same as buttons at the bottom left while the mouse is over it. Every model shown starts whole in its frame, whatever was done to the one before. Never put one inside a scroll frame: the client draws it in the wrong place.
-- opts: wheel = false leaves the wheel to the page; backdrop = false for a page with a background of its own; keepBackdrop = true leaves it up while the model is hidden, for a page that shows something else there; raise = n puts it n levels above parent, with its backdrop, for a model that lies over cards.
local VIEW_FACING = 0.5
local VIEW_TURN = 2.5 -- radians a second, while a turn button is held
local VIEW_BUTTON = 20
local VIEW_BUTTONS = {
	{ tip = "Turn left", up = "Interface\\Buttons\\UI-RotationLeft-Button-Up", down = "Interface\\Buttons\\UI-RotationLeft-Button-Down", turn = -1 },
	{ tip = "Turn right", up = "Interface\\Buttons\\UI-RotationRight-Button-Up", down = "Interface\\Buttons\\UI-RotationRight-Button-Down", turn = 1 },
	{ tip = "Zoom out", up = "Interface\\Buttons\\UI-MinusButton-Up", down = "Interface\\Buttons\\UI-MinusButton-Down", zoom = -1 },
	{ tip = "Zoom in", up = "Interface\\Buttons\\UI-PlusButton-Up", down = "Interface\\Buttons\\UI-PlusButton-Down", zoom = 1 },
	{ tip = "Reset", up = "Interface\\PaperDollInfoFrame\\UI-GearManager-Undo", down = "Interface\\PaperDollInfoFrame\\UI-GearManager-Undo", reset = true },
}

local function viewButtons(model, over)
	local bar = CreateFrame("Frame", nil, over)
	bar:SetSize(#VIEW_BUTTONS * (VIEW_BUTTON + 2), VIEW_BUTTON)
	bar:SetPoint("BOTTOMLEFT", over, "BOTTOMLEFT", 5, 5)
	bar:Hide()
	bar.buttons = {}
	for i, spec in ipairs(VIEW_BUTTONS) do
		local b = CreateFrame("Button", nil, bar)
		b:SetSize(VIEW_BUTTON, VIEW_BUTTON)
		b:SetPoint("LEFT", bar, "LEFT", (i - 1) * (VIEW_BUTTON + 2), 0)
		b:SetNormalTexture(spec.up)
		b:SetPushedTexture(spec.down)
		b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		J.SetTooltip(b, spec.reset and ("Reset\n" .. ModelViewLib.HINT) or spec.tip)
		if spec.turn then
			b:SetScript("OnMouseDown", function () bar.turning = spec.turn end)
			b:SetScript("OnMouseUp", function () bar.turning = nil end)
		else
			b:SetScript("OnClick", function ()
				if spec.reset then ModelViewLib.Reset(model) else ModelViewLib.Zoom(model, spec.zoom) end
			end)
		end
		bar.buttons[i] = b
	end
	-- Asked every frame, because the buttons lie over the model and take its OnLeave.
	bar:SetScript("OnUpdate", function (self, elapsed)
		if self.turning and IsMouseButtonDown("LeftButton") then
			ModelViewLib.Turn(model, self.turning * VIEW_TURN * elapsed)
			return
		end
		self.turning = nil
		if not model:IsMouseOver() then self:Hide() end
	end)
	bar:SetScript("OnHide", function (self) self.turning = nil end)
	return bar
end

function J.CreateModelView(parent, opts)
	opts = opts or {}
	local model = CreateFrame("DressUpModel", nil, parent)
	if opts.raise then model:SetFrameLevel(parent:GetFrameLevel() + opts.raise + 1) end
	model:SetScript("OnHide", function (self)
		self.shownEntry = nil
		self.over:Hide()
		if self.backdrop and not opts.keepBackdrop then self.backdrop:Hide() end
	end)
	ModelViewLib.Wire(model, VIEW_FACING)
	if opts.wheel == false then model:EnableMouseWheel(false) end

	if opts.backdrop ~= false then
		local host = parent
		if opts.raise then
			host = CreateFrame("Frame", nil, parent)
			host:SetAllPoints(model)
			host:SetFrameLevel(parent:GetFrameLevel() + opts.raise)
		end
		local bg = host:CreateTexture(nil, "BACKGROUND", nil, 1)
		bg:SetAllPoints(model)
		bg:SetTexture("Interface\\LFGFrame\\UI-LFG-BACKGROUND-QUESTPAPER")
		bg:SetTexCoord(0, 0.6, 0, 0.55)
		bg:SetVertexColor(0.35, 0.32, 0.3)
		model.backdrop = opts.raise and host or bg
	end

	-- A sibling a level above the model, which draws over its own children.
	local over = CreateFrame("Frame", nil, parent)
	over:SetAllPoints(model)
	over:EnableMouse(false)
	over:SetFrameLevel(model:GetFrameLevel() + 1)
	model.over = over
	model.status = over:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	model.status:SetPoint("CENTER", over, "CENTER", 0, 0)
	model.bar = viewButtons(model, over)

	-- Asked, not told by OnEnter, which a page may use for a tooltip of its own.
	over:SetScript("OnUpdate", function (self)
		if model.bar:IsShown() or not model.mvEntry or GetMouseFocus() ~= model then return end
		self:SetFrameLevel(model:GetFrameLevel() + 1)
		model.bar:Show()
	end)
	model:SetScript("OnShow", function (self)
		self.over:Show()
		if self.backdrop then self.backdrop:Show() end
		if self.playerKey then J.ShowPlayer(self, self.playerKey, self.dress, self.playerFacing) end
	end)
	return model
end

-- Shows the player's own character. key names what it is shown for; dress(model), when given, changes what it wears after each load; facing is another start angle than the usual.
function J.ShowPlayer(model, key, dress, facing)
	model.playerKey, model.dress, model.playerFacing = key, dress, facing
	model.shownEntry = nil
	modelLoader.pending[model] = nil
	setStatus(model, nil)
	if model.lockLayer then model.lockLayer:Hide() end
	-- A hidden one loads when it shows (OnShow).
	if not model:IsVisible() then return end
	ModelViewLib.BeforeLoad(model)
	model:SetUnit("player")
	if dress then dress(model) end
	model:SetLight(unpack(MODEL_LIGHT))
	ModelViewLib.Frame(model, key, facing)
end

-- Shows a creature in a model viewer (J.CreateModelView); locked dims it and adds the padlock. Entry nil or 0 clears it.
function J.ShowCreature(model, entry, locked)
	model.playerKey = nil
	-- Events refresh a page whose window is closed. The frame's OnShow comes back for it.
	if not model:IsVisible() then
		model.shownEntry = nil
		modelLoader.pending[model] = nil
		return
	end
	locked = locked and true or false
	if locked or model.lockLayer then J.SetShown(modelLock(model), locked and entry and entry ~= 0) end
	if not entry or entry == 0 then
		ModelViewLib.BeforeLoad(model)
		model:ClearModel()
		setStatus(model, nil)
		model.shownEntry = nil
		modelLoader.pending[model] = nil
		return
	end
	local relight = model.locked ~= locked
	model.locked = locked
	if model.shownEntry ~= entry then
		model.shownEntry = entry
		model.tries = 0
		ModelViewLib.BeforeLoad(model)
		model:ClearModel()
		model:SetCreature(entry)
	elseif not relight then
		return
	end
	if modelLoaded(model) then
		frameCreature(model)
	else
		askRecord(entry)
		setStatus(model, "Loading...")
		modelLoader.pending[model] = true
		modelLoader:Show()
	end
end

-- Puts a tooltip on a frame: text is a string or fn(tooltip).
function J.SetTooltip(frame, text, anchor)
	frame:SetScript("OnEnter", function (self)
		GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
		if type(text) == "function" then text(GameTooltip, self) else GameTooltip:SetText(text, 1, 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function () GameTooltip:Hide() end)
end

-- Whether Shift-compare is safe for this item. The 3.3.5 client crashes (#132 at 0x00620727)
-- when it compares against worn gear whose item record isn't in its cache yet, which is
-- common right after the cache is wiped. Anything missing is queried; the next hover compares.
function J.CanCompare(entry)
	local ready = GetItemInfo(entry) ~= nil
	if not ready then J.QueryItem(entry) end
	for slot = 1, 19 do
		local worn = GetInventoryItemID("player", slot)
		if worn and not GetItemInfo(worn) then
			J.QueryItem(worn)
			ready = false
		end
	end
	return ready
end

-- An item's tooltip, with the gear you wear beside it while Shift is held.
function J.ShowItemTooltip(owner, entry)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink("item:" .. entry)
	if IsShiftKeyDown() and GameTooltip_ShowCompareItem and J.CanCompare(entry) then GameTooltip_ShowCompareItem(GameTooltip) end
	GameTooltip:Show()
end

-- Clicks on an item: Shift links it in chat, Ctrl tries it on.
function J.HandleItemClick(entry, name, quality)
	local link = J.ItemLink(entry, name, quality)
	if IsModifiedClick("CHATLINK") then
		if not ChatEdit_InsertLink(link) then ChatFrame_OpenChat(link) end
		return true
	elseif IsModifiedClick("DRESSUP") then
		DressUpItemLink(link)
		return true
	end
	return false
end

-----------------------------------------
-- the sidebar

-- Icons by the name a page lists (a continent, zone, city, class, profession, or quest heading). The zones' are those of the "Explore <zone>" achievements; every file is in the client's SpellIcon.dbc.
local NAME_ICONS = {
	["Eastern Kingdoms"] = "Achievement_Zone_EasternKingdoms_01", ["Kalimdor"] = "Achievement_Zone_Kalimdor_01", ["Outland"] = "Achievement_Zone_Outland_01", ["Northrend"] = "Achievement_Zone_Northrend_01",
	["Alterac Mountains"] = "Achievement_Zone_AlteracMountains_01", ["Arathi Highlands"] = "Achievement_Zone_ArathiHighlands_01", ["Badlands"] = "Achievement_Zone_Badlands_01", ["Blasted Lands"] = "Achievement_Zone_BlastedLands_01", ["Burning Steppes"] = "Achievement_Zone_BurningSteppes_01", ["Deadwind Pass"] = "Achievement_Zone_DeadwindPass",
	["Dun Morogh"] = "Achievement_Zone_DunMorogh", ["Duskwood"] = "Achievement_Zone_Duskwood", ["Eastern Plaguelands"] = "Achievement_Zone_EasternPlaguelands", ["Elwynn Forest"] = "Achievement_Zone_ElwynnForest", ["Eversong Woods"] = "Achievement_Zone_EversongWoods", ["Ghostlands"] = "Achievement_Zone_Ghostlands",
	["Hillsbrad Foothills"] = "Achievement_Zone_HillsbradFoothills", ["The Hinterlands"] = "Achievement_Zone_Hinterlands_01", ["Isle of Quel'Danas"] = "Achievement_Zone_IsleOfQuelDanas", ["Loch Modan"] = "Achievement_Zone_LochModan", ["Redridge Mountains"] = "Achievement_Zone_RedridgeMountains", ["Searing Gorge"] = "Achievement_Zone_SearingGorge_01",
	["Silverpine Forest"] = "Achievement_Zone_Silverpine_01", ["Stranglethorn Vale"] = "Achievement_Zone_Stranglethorn_01", ["Swamp of Sorrows"] = "Achievement_Zone_SwampSorrows_01", ["Tirisfal Glades"] = "Achievement_Zone_TirisfalGlades_01", ["Western Plaguelands"] = "Achievement_Zone_WesternPlaguelands_01", ["Westfall"] = "Achievement_Zone_WestFall_01", ["Wetlands"] = "Achievement_Zone_Wetlands_01",
	["Ashenvale"] = "Achievement_Zone_Ashenvale_01", ["Azshara"] = "Achievement_Zone_Azshara_01", ["Azuremyst Isle"] = "Achievement_Zone_AzuremystIsle_01", ["The Barrens"] = "Achievement_Zone_Barrens_01", ["Bloodmyst Isle"] = "Achievement_Zone_BloodmystIsle_01", ["Darkshore"] = "Achievement_Zone_Darkshore_01", ["Desolace"] = "Achievement_Zone_Desolace",
	["Durotar"] = "Achievement_Zone_Durotar", ["Dustwallow Marsh"] = "Achievement_Zone_DustwallowMarsh", ["Felwood"] = "Achievement_Zone_Felwood", ["Feralas"] = "Achievement_Zone_Feralas", ["Moonglade"] = "Spell_Arcane_TeleportMoonglade", ["Mulgore"] = "Achievement_Zone_Mulgore_01", ["Silithus"] = "Achievement_Zone_Silithus_01",
	["Stonetalon Mountains"] = "Achievement_Zone_Stonetalon_01", ["Tanaris"] = "Achievement_Zone_Tanaris_01", ["Teldrassil"] = "Achievement_Zone_Darnassus", ["Thousand Needles"] = "Achievement_Zone_ThousandNeedles_01", ["Un'Goro Crater"] = "Achievement_Zone_UnGoroCrater_01", ["Winterspring"] = "Achievement_Zone_Winterspring",
	["Blade's Edge Mountains"] = "Achievement_Zone_BladesEdgeMtns_01", ["Hellfire Peninsula"] = "Achievement_Zone_HellfirePeninsula_01", ["Nagrand"] = "Achievement_Zone_Nagrand_01", ["Netherstorm"] = "Achievement_Zone_Netherstorm_01", ["Shadowmoon Valley"] = "Achievement_Zone_Shadowmoon", ["Terokkar Forest"] = "Achievement_Zone_Terrokar", ["Zangarmarsh"] = "Achievement_Zone_Zangarmarsh",
	["Borean Tundra"] = "Achievement_Zone_BoreanTundra_01", ["Crystalsong Forest"] = "Achievement_Zone_CrystalSong_01", ["Dragonblight"] = "Achievement_Zone_DragonBlight_01", ["Grizzly Hills"] = "Achievement_Zone_GrizzlyHills_01", ["Howling Fjord"] = "Achievement_Zone_HowlingFjord_01", ["Icecrown"] = "Achievement_Zone_IceCrown_01",
	["Sholazar Basin"] = "Achievement_Zone_Sholazar_01", ["The Storm Peaks"] = "Achievement_Zone_StormPeaks_01", ["Zul'Drak"] = "Achievement_Zone_ZulDrak_03", ["Wintergrasp"] = "Achievement_Win_Wintergrasp",
	["Stormwind City"] = "Spell_Arcane_TeleportStormWind", ["Ironforge"] = "Spell_Arcane_TeleportIronForge", ["Darnassus"] = "Spell_Arcane_TeleportDarnassus", ["The Exodar"] = "Spell_Arcane_TeleportExodar", ["Orgrimmar"] = "Spell_Arcane_TeleportOrgrimmar", ["Undercity"] = "Spell_Arcane_TeleportUnderCity", ["Thunder Bluff"] = "Spell_Arcane_TeleportThunderBluff",
	["Silvermoon City"] = "Spell_Arcane_TeleportSilvermoon", ["Shattrath City"] = "Spell_Arcane_TeleportShattrath", ["Dalaran"] = "Spell_Arcane_TeleportDalaran",
	["Alchemy"] = "Trade_Alchemy", ["Blacksmithing"] = "Trade_BlackSmithing", ["Enchanting"] = "Trade_Engraving", ["Engineering"] = "Trade_Engineering", ["Herbalism"] = "Spell_Nature_NatureTouchGrow", ["Inscription"] = "INV_Inscription_Tradeskill01", ["Jewelcrafting"] = "INV_Misc_Gem_01", ["Leatherworking"] = "INV_Misc_ArmorKit_17",
	["Mining"] = "Trade_Mining", ["Skinning"] = "INV_Misc_Pelt_Wolf_01", ["Tailoring"] = "Trade_Tailoring", ["Cooking"] = "INV_Misc_Food_15", ["First Aid"] = "Spell_Holy_SealOfSacrifice", ["Fishing"] = "Trade_Fishing",
	["Midsummer"] = "INV_SummerFest_Symbol_High", ["Lunar Festival"] = "Achievement_WorldEvent_Lunar", ["Love is in the Air"] = "Achievement_WorldEvent_Valentine", ["Brewfest"] = "INV_Holiday_BrewfestBuff_01", ["Noblegarden"] = "Achievement_Noblegarden_Chocolate_Egg", ["Pilgrim's Bounty"] = "Achievement_WorldEvent_Thanksgiving", ["Argent Tournament"] = "INV_Spear_05",
}
local CLASS_BY_NAME = { Warrior = "WARRIOR", Paladin = "PALADIN", Hunter = "HUNTER", Rogue = "ROGUE", Priest = "PRIEST", ["Death Knight"] = "DEATHKNIGHT", Shaman = "SHAMAN", Mage = "MAGE", Warlock = "WARLOCK", Druid = "DRUID" }

-- J.NameIcon(name) gives the icon, and its coords when it is part of a larger texture; nil for a name it doesn't know. A class may be given by its token too ("MAGE").
function J.NameIcon(name)
	local file = NAME_ICONS[name]
	if file then return "Interface\\Icons\\" .. file end
	local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[CLASS_BY_NAME[name] or name]
	if coords then return "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes", coords end
end

-- How many rows of a list fit in host, less pad for its border. rows grows to that many, make(i) making each, and the ones past it are hidden; the caller hides the ones it has no entry for. Asked at every draw: before the window is first laid out host has no height and 10 is the answer, and redraw() runs when it gets another height.
function J.FitRows(rows, host, rowHeight, make, redraw, pad)
	local height = host:GetHeight() or 0
	local n = height > 1 and math.max(1, math.floor((height - (pad or 12)) / rowHeight)) or 10
	for i = #rows + 1, n do rows[i] = make(i) end
	for i = n + 1, #rows do rows[i]:Hide() end
	rows.fits = height
	if not rows.watched then
		rows.watched = true
		local function resized(self) if math.abs((self:GetHeight() or 0) - rows.fits) > 1 then redraw() end end
		if host:GetScript("OnSizeChanged") then host:HookScript("OnSizeChanged", resized) else host:SetScript("OnSizeChanged", resized) end
	end
	return n
end

-- The one button that opens or closes everything a page can fold: "Expand all" while isOpen() is false, else "Collapse all"; toggle(open) does it. button:Update() after isOpen's answer changed otherwise.
function J.CreateFoldButton(parent, isOpen, toggle)
	local b = J.CreateButton(parent, "", 104, 22)
	b.caret = b:CreateTexture(nil, "OVERLAY")
	b.caret:SetSize(J.CARET_SIZE, J.CARET_SIZE)
	b.caret:SetPoint("LEFT", b, "LEFT", 8, 0)
	function b:Update()
		local open = isOpen() and true or false
		J.SetCaret(self.caret, open)
		self:SetText(open and "   Collapse all" or "   Expand all")
	end
	b:SetScript("OnClick", function (self)
		PlaySound("igMainMenuOptionCheckBoxOn")
		toggle(not isOpen())
		self:Update()
	end)
	b:Update()
	return b
end

-- The one sidebar of every page that lists categories at its left (Chris, 2026-12-24 and 2026-12-25; claude/cj/core/sidebar.md): stock achievement buttons on parchment, an icon on every row, a green bar under each with its count on hover, and core's arrow on every row that opens. One branch is open at a time at each level. The scroll bar shows when the rows don't fit.
--
-- J.CreateRail(parent, onSelect, opts) fills the parent's left side; onSelect(id) runs at a click. opts: top (how far below the parent's top it starts, 0 by default), width (J.RAIL_WIDTH by default; J.RAIL_WIDE for lists of zones), icons (textures by row id, for rows that bring none), folders (true: a row with children only opens and closes; without it such a row is a page of its own, and a second click on it closes it).
-- rail:Set(tree, selected, reveal): tree = { { id, name, icon, coords, color, note, locked, done, total, tip, children = { the same } } }. A row without an icon has its parent's, else a question mark; one without a total has no bar. note is a short gray text at the right; locked draws the padlock and grays the name; tip is a line of the hover, or fn(tooltip). The branch that holds selected opens when selected changes; reveal opens it again and scrolls to it.
J.RAIL_WIDTH, J.RAIL_WIDE = 196, 230
local RAIL_ROW = 30
local RAIL_ART = "Interface\\AchievementFrame\\"
local RAIL_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local RAIL_CROP = { 0.07, 0.93, 0.07, 0.93 }
-- The stock button's plate is 18 high in art of 32, too low for an icon over a bar. So the art is drawn in three slices, its top and bottom edges at their own height and the middle stretched: the plate then reaches from 1 below the row's top to 3 above its bottom, and everything in a row stays inside it.
local RAIL_SLICES = { { 0, 10 }, { 10, 19 }, { 19, 32 } } -- top and bottom of each in the art
local RAIL_OVER = 4 -- how far the art's shadow reaches above the row
local RAIL_ART_HEIGHT = 41

-- The three slices of a stock category texture on a row, as a list.
local function railArt(b, layer, file, blend)
	local parts, y = {}, RAIL_OVER
	for i, s in ipairs(RAIL_SLICES) do
		local t = b:CreateTexture(nil, layer)
		t:SetTexture(RAIL_ART .. file)
		t:SetTexCoord(0, 0.6640625, s[1] / 32, s[2] / 32)
		if blend then t:SetBlendMode(blend) end
		local height = i == 2 and RAIL_ART_HEIGHT - RAIL_SLICES[1][2] - (32 - RAIL_SLICES[3][1]) or s[2] - s[1]
		t:SetPoint("TOPLEFT", b, "TOPLEFT", 0, y)
		t:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, y)
		t:SetHeight(height)
		y = y - height
		parts[i] = t
	end
	return parts
end

function J.CreateRail(parent, onSelect, opts)
	opts = opts or {}
	local rail = J.CreateInset(parent)
	rail:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(opts.top or 0))
	rail:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
	rail:SetWidth(opts.width or J.RAIL_WIDTH)
	local paper = rail:CreateTexture(nil, "BORDER")
	paper:SetTexture(RAIL_ART .. "UI-Achievement-Parchment")
	paper:SetPoint("TOPLEFT", rail, "TOPLEFT", 4, -4)
	paper:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", -4, 4)

	local area = J.CreateScrollArea(rail)
	area:SetPoint("TOPLEFT", rail, "TOPLEFT", 6, -7)
	area:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", -8, 6)
	rail.area = area

	local opened = {} -- [parent row's id, "" at the top] = the id of the row open under it
	local click

	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, area.content)
		b:SetHeight(RAIL_ROW)
		b.progress = CreateFrame("StatusBar", nil, b)
		b.progress:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		b.progress:SetStatusBarColor(0.1, 0.6, 0.1)
		b.progress:SetHeight(3)
		b.progress:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 12, 5)
		b.progress:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 5)
		local track = b.progress:CreateTexture(nil, "BACKGROUND")
		track:SetAllPoints(b.progress)
		track:SetTexture(0.2, 0.165, 0.125, 1) -- light enough to show an empty bar on the dark plate
		b.bg = railArt(b, "BACKGROUND", "UI-Achievement-Category-Background")
		b.caret = b:CreateTexture(nil, "OVERLAY")
		b.caret:SetSize(J.CARET_SIZE, J.CARET_SIZE)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(15, 15)
		b.note = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		b.note:SetJustifyH("RIGHT")
		b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.label:SetHeight(14) -- one line; a name that does not fit ends in dots, and the hover has all of it
		b.label:SetJustifyH("LEFT")
		railArt(b, "HIGHLIGHT", "UI-Achievement-Category-Highlight", "ADD")
		b.chosen = railArt(b, "BORDER", "UI-Achievement-Category-Highlight", "ADD") -- over the plate, under the icon
		b:SetScript("OnClick", function (self)
			PlaySound("igMainMenuOptionCheckBoxOn")
			click(self)
		end)
		J.SetTooltip(b, function (tip, self)
			local c = self.category
			if not c then return end
			tip:AddLine(c.name)
			if (c.total or 0) > 0 then tip:AddLine(J.Number(c.done or 0) .. " / " .. J.Number(c.total), 1, 1, 1) end
			if type(c.tip) == "function" then c.tip(tip) elseif c.tip then tip:AddLine(c.tip, 1, 1, 1, true) end
		end)
		return b
	end)

	local function hasChildren(c) return c.children ~= nil and #c.children > 0 end

	-- Opens every branch on the way to a row, and the row's own.
	local function openTo(list, key, id)
		for _, c in ipairs(list) do
			if c.id == id or openTo(c.children or {}, c.id, id) then
				if hasChildren(c) or not opts.folders then opened[key] = c.id end -- a plain row leaves the open branch of a list of folders open
				return true
			end
		end
		return false
	end

	local function draw(reveal)
		rows:Reset()
		local y, chosenAt = 0, nil
		local function add(list, key, depth, parentRow)
			local gutter = 0
			for _, c in ipairs(list) do if hasChildren(c) then gutter = 16 end end
			for _, c in ipairs(list) do
				local b = rows:Get()
				b.category, b.parentKey = c, key
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", area.content, "TOPLEFT", depth * 14, -y)
				b:SetPoint("RIGHT", area.content, "RIGHT", 0, 0)
				if c.id == rail.selected then chosenAt = y end
				y = y + RAIL_ROW
				local shade = depth > 0 and 0.6 or 1
				for _, t in ipairs(b.bg) do t:SetVertexColor(shade, shade, shade) end
				local counted = (c.total or 0) > 0
				local lift = counted and 2 or 0 -- over the bar, or in the middle of the plate
				local open = hasChildren(c) and opened[key] == c.id
				J.SetShown(b.caret, hasChildren(c))
				if hasChildren(c) then
					J.SetCaret(b.caret, open)
					b.caret:ClearAllPoints()
					b.caret:SetPoint("LEFT", b, "LEFT", 12, lift)
				end
				b.icon:ClearAllPoints()
				b.icon:SetPoint("LEFT", b, "LEFT", 13 + gutter, lift)
				b.note:ClearAllPoints()
				b.note:SetPoint("RIGHT", b, "RIGHT", -12, lift)
				b.note:SetText(c.note or "")
				J.SetLocked(b, c.locked, { size = 12, point = { "CENTER", b.icon, "BOTTOMRIGHT", -2, 5 } })
				b.label:SetFontObject(depth > 0 and GameFontHighlight or GameFontNormal)
				local color = c.locked and { r = 0.6, g = 0.6, b = 0.6 } or c.color or depth > 0 and { r = 1, g = 1, b = 1 } or { r = 1, g = 0.82, b = 0 }
				b.label:SetTextColor(color.r, color.g, color.b)
				b.label:ClearAllPoints()
				b.label:SetPoint("LEFT", b, "LEFT", 33 + gutter, lift)
				if c.note and c.note ~= "" then b.label:SetPoint("RIGHT", b.note, "LEFT", -4, 0) else b.label:SetPoint("RIGHT", b, "RIGHT", -12, lift) end
				b.label:SetText(c.name)
				b.progress:SetMinMaxValues(0, math.max(1, c.total or 0))
				b.progress:SetValue(c.done or 0)
				J.SetShown(b.progress, counted)
				local icon = c.icon or opts.icons and opts.icons[c.id]
				if icon or not parentRow then
					b.shownIcon, b.shownCoords = icon or RAIL_ICON, c.icon and c.coords or RAIL_CROP
				else
					b.shownIcon, b.shownCoords = parentRow.shownIcon, parentRow.shownCoords
				end
				b.icon:SetTexture(b.shownIcon)
				b.icon:SetTexCoord(b.shownCoords[1], b.shownCoords[2], b.shownCoords[3], b.shownCoords[4])
				for _, t in ipairs(b.chosen) do J.SetShown(t, rail.selected ~= nil and c.id == rail.selected) end
				if open then add(c.children, c.id, depth + 1, b) end
			end
		end
		add(rail.tree or {}, "", 0)
		local height, view = y + 8, area:GetHeight() or 0
		rail.drawnAt = view
		area:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", view > 0 and height > view and -28 or -8, 6) -- room for the scroll bar
		area:SetContentHeight(height)
		rail.wantReveal = view <= 1 and (reveal or rail.wantReveal) -- no height yet: when it has one
		if reveal and chosenAt and view > 1 then
			local at = area:GetVerticalScroll() or 0
			if chosenAt < at or chosenAt + RAIL_ROW > at + view then area:SetVerticalScroll(math.max(0, math.min(chosenAt - RAIL_ROW * 2, height - view))) end
		end
	end

	-- The window's first layout gives the sidebar its height.
	area:HookScript("OnSizeChanged", function (self)
		if rail.tree and math.abs((self:GetHeight() or 0) - (rail.drawnAt or 0)) > 1 then draw(rail.wantReveal) end
	end)

	click = function (b)
		local c = b.category
		if hasChildren(c) and (opts.folders or c.id == rail.selected) then
			opened[b.parentKey] = opened[b.parentKey] ~= c.id and c.id or nil
			rail.browsing = true -- the player's own opening and closing stays until another row is picked
			draw()
		else
			onSelect(c.id)
		end
	end

	function rail:Set(tree, selected, reveal)
		self.tree = tree
		if reveal or selected ~= self.selected then self.browsing = false end
		if selected == nil then
			if not opts.folders then opened = {} end
		elseif not self.browsing then
			openTo(tree, "", selected)
		end
		self.selected = selected
		draw(reveal)
	end
	return rail
end
