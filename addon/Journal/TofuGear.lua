-- Tofu Worldview fork: the Gear tab (batch dec18-journal, T4). Server prefix GEAR (src/JournalTofuGear.cpp).
--
-- Every dungeon set, raid tier set, PvP set by season, and legendary, as cards: which pieces this character has collected (has now, or has had since install), where each piece comes from (the shared source lookup, W kind I), the tokens a piece is bought or turned in with, and for a legendary the quest chain that rewards it. A card's pieces can be tried on the model.
--
-- For other tabs: Journal.OpenGear(group, tier) opens the tab on a group ("D", "R", "P", "L") and tier label; J.LoadGearCatalog(done) gives the catalog (the PvP tab's Gear section can list group "P" from it).

local J = Journal
local setShown = J.SetShown
local Unescape = J.Unescape
local band = bit.band

local TIER_WIDTH = 200
local TIER_ROW = 18
local TIER_ROWS = 25
local CARD_ROW = 34
local CARD_ROWS = 13
local CARD_WIDTH = 290
local PIECE_ROW = 22

local GROUPS = {
	{ key = "R", name = "Raid tiers" },
	{ key = "D", name = "Dungeon sets" },
	{ key = "P", name = "PvP" },
	{ key = "L", name = "Legendaries" },
}

-- InventoryType, in the order the pieces are listed (src/JournalTofuGear.cpp folds robes into chest).
local SLOT_ORDER = { [1] = 1, [3] = 2, [16] = 3, [5] = 4, [9] = 5, [10] = 6, [6] = 7, [7] = 8, [8] = 9, [2] = 10, [11] = 11, [12] = 12,
	[13] = 13, [17] = 14, [21] = 15, [22] = 16, [14] = 17, [23] = 18, [15] = 19, [26] = 20, [25] = 21, [28] = 22 }
local SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist",
	[10] = "Hands", [11] = "Finger", [12] = "Trinket", [13] = "One-Hand", [14] = "Shield", [15] = "Ranged", [16] = "Back", [17] = "Two-Hand",
	[21] = "Main Hand", [22] = "Off Hand", [23] = "Held In Off-hand", [25] = "Thrown", [26] = "Ranged", [28] = "Relic" }

local CLASS_BITS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }

local function playerClassMask()
	local _, token = UnitClass("player")
	local id = CLASS_BITS[token or ""]
	return id and 2 ^ (id - 1) or 0
end

local function lockedEra(era)
	return (era or 0) > 0 and J.Has(J.HELLO_PROGRESSION) and era > (J.state or 18)
end

-- The views decide whose sets are listed (claude/cj/core.md, Decisions). What is collected is still this character's in every view, so the count says so (C1 adds the account's).
local KEY = "gear"
J.RegisterViews(KEY, { E = true, H = true, A = true, C = true })

local function complete(c) return c.slots > 0 and c.have >= c.slots end

-- The Filter button's categories (title bar).
J.RegisterFilter(KEY, {
	{ key = "complete", section = "Progress", text = "Complete", test = complete },
	{ key = "started", section = "Progress", text = "Started", test = function (c) return c.have > 0 and not complete(c) end },
	{ key = "notStarted", section = "Progress", text = "Not started", test = function (c) return c.have == 0 end },
	{ key = "locked", section = "Progression", text = "Locked by a later stage", when = function () return J.Has(J.HELLO_PROGRESSION) end, test = function (c) return lockedEra(c.era) and not complete(c) end },
})

local function text(v) return Unescape(tostring(v or "-")) end

local function itemName(id)
	local name, _, quality = GetItemInfo(id)
	if not name then J.QueryItem(id) end
	return name or ("item " .. id), quality
end

local function coloredItem(id)
	local name, quality = itemName(id)
	local _, _, _, hex = J.QualityColor(quality or 1)
	return (hex or "|cffffffff") .. name .. "|r"
end

-----------------------------------------
-- where an item comes from: the W command, kind I (JournalSources.h)

-- The same fields as CollectionData.lua's buildSources, which is local to that file; keep the two in step.
local function parseSources(rows)
	local list = {}
	for _, r in ipairs(rows) do
		local kind = r[1]
		local s = { kind = kind, index = r[2] }
		if kind == "V" then
			s.npc, s.copper, s.honor, s.arena, s.items, s.reqState, s.placed = r[3], r[4], r[5], r[6], r[7], r[8], r[9] == 1
			s.name, s.where, s.event = Unescape(tostring(r[10])), Unescape(tostring(r[11] or "-")), Unescape(tostring(r[12] or "-"))
		elseif kind == "D" then
			s.creature, s.chance, s.instance, s.boss, s.reqState, s.placed, s.rare = r[3], r[4], r[5], r[6], r[7], r[8] == 1, r[9] == 1
			s.name, s.where = Unescape(tostring(r[10])), Unescape(tostring(r[11] or "-"))
			s.variant, s.tabs = r[12] ~= 255 and r[12] or nil, Unescape(tostring(r[13] or "-"))
			s.base = r[14]
		elseif kind == "G" then
			s.object, s.chance, s.instance, s.boss, s.reqState, s.placed = r[3], r[4], r[5], r[6], r[7], r[8] == 1
			s.name, s.where = Unescape(tostring(r[9])), Unescape(tostring(r[10] or "-"))
			s.variant, s.tabs = r[11] ~= 255 and r[11] or nil, Unescape(tostring(r[12] or "-"))
		elseif kind == "P" then
			s.creature, s.chance, s.reqState, s.placed = r[3], r[4], r[5], r[6] == 1
			s.name, s.where, s.base = Unescape(tostring(r[7])), Unescape(tostring(r[8] or "-")), r[9]
		elseif kind == "F" then
			s.area, s.chance, s.reqState, s.name = r[3], r[4], r[5], Unescape(tostring(r[6]))
		elseif kind == "I" then
			s.item, s.chance = r[3], r[4]
		elseif kind == "R" then
			s.oneIn = tonumber(r[3]) or 0
		elseif kind == "Q" then
			s.quest, s.level, s.reqState, s.placed, s.faction = r[3], r[4], r[5], r[6] == 1, r[7]
			s.name, s.giver, s.where = Unescape(tostring(r[8])), Unescape(tostring(r[9] or "-")), Unescape(tostring(r[10] or "-"))
		elseif kind == "A" then
			s.achievement = r[3]
		elseif kind == "C" then
			s.spell, s.skill, s.rank, s.name = r[3], r[4], r[5], Unescape(tostring(r[6]))
			s.recipe, s.reqSpell, s.reqState = r[7] ~= 0 and r[7] or nil, r[8] ~= 0 and r[8] or nil, r[9]
		elseif kind == "T" then
			s.class, s.level, s.copper, s.reqState, s.placed, s.trainers = r[3], r[4], r[5], r[6], r[7] == 1, r[8]
			s.name, s.where = Unescape(tostring(r[9])), Unescape(tostring(r[10] or "-"))
		elseif kind == "S" then
			s.offer, s.coins, s.reqState = r[3], r[4], r[5]
		elseif kind == "B" then
			s.template, s.copper, s.reqState, s.placed = r[3], r[4], r[5], r[6] == 1
			s.name, s.where, s.seller = Unescape(tostring(r[7])), Unescape(tostring(r[8] or "-")), Unescape(tostring(r[9] or "-"))
		elseif kind == "U" then
			s.guildLevel, s.rank, s.copper, s.faction, s.reqState, s.placed, s.vendors = r[3], r[4], r[5], r[6], r[7], r[8] == 1, r[9]
			s.name, s.where = Unescape(tostring(r[10])), Unescape(tostring(r[11] or "-"))
		elseif kind == "N" then
			s.text = Unescape(tostring(r[3]))
		elseif kind == "+" then
			s.of, s.more = r[3], r[4]
		end
		s.reqState = s.reqState or 0
		table.insert(list, s)
	end
	return list
end

local sources = {}

local function loadSources(item, done)
	if sources[item] then done(sources[item]) return end
	J.Request("W", { "I", tostring(item) }, function (result)
		if result then sources[item] = parseSources(result.rows) end
		done(sources[item])
	end)
end

local function flagSource(item, s, done)
	J.Request("M", { "S", "I", tostring(item), tostring(s.index) }, function (result)
		done(result and result[2] and Unescape(result[2]) or nil)
	end)
end

-----------------------------------------
-- talking to the server

local catalog

local function parseCatalog(result)
	local out = { cards = {}, byId = {}, complete = tonumber(result.meta[2]) or 0 }
	for _, r in ipairs(result.rows) do
		if r[1] == "C" then
			local c = {
				id = tonumber(r[2]) or 0, group = tostring(r[3]), sort = tonumber(r[4]) or 0, faction = ({ "A", "H" })[tonumber(r[5]) or 0],
				classMask = tonumber(r[6]) or 0, era = tonumber(r[7]) or 0, slots = tonumber(r[8]) or 0, have = tonumber(r[9]) or 0,
				variants = tonumber(r[10]) or 0, tier = text(r[11]), name = text(r[12]),
			}
			table.insert(out.cards, c)
			out.byId[c.id] = c
		end
	end
	return out
end

-- A card is also a core entry (Widgets.lua, Account-wide display): faction "A", "H", or nil, classMask, and era.
-- Calls done(catalog) with every card and what this character has, asked fresh (collected pieces change all the time).
function J.LoadGearCatalog(done)
	J.Request("GEAR", nil, function (result)
		if result then catalog = parseCatalog(result) end
		done(result and catalog or nil)
	end)
end

-- The sub-tab's label: the view's sets of every group.
local function report()
	local done, total = 0, 0
	for _, c in ipairs(catalog.cards) do
		if J.InView(c, J.ViewFor(KEY)) then
			total = total + 1
			if complete(c) then done = done + 1 end
		end
	end
	Journal.SetTabProgress(KEY, done, total, "Sets and legendaries this character has every piece of, in all four groups.")
end

J.ProvideProgress(KEY, function (fresh)
	if catalog and not fresh then report() return end
	J.LoadGearCatalog(function (result) if result then report() end end)
end)

local function loadCard(id, done)
	J.Request("GEARC", { tostring(id) }, function (result)
		if not result then done(nil) return end
		local out = { variants = {}, chain = {} }
		for _, r in ipairs(result.rows) do
			if r[1] == "V" then
				out.variants[(tonumber(r[2]) or 0) + 1] = { itemLevel = tonumber(r[3]) or 0, quality = tonumber(r[4]) or 0, label = text(r[5]), slots = {} }
			elseif r[1] == "P" then
				local v = out.variants[(tonumber(r[2]) or 0) + 1]
				if v then
					local tokens = {}
					for id in tostring(r[9] or "-"):gmatch("%d+") do table.insert(tokens, tonumber(id)) end
					local p = { slot = tonumber(r[3]) or 0, item = tonumber(r[4]) or 0, have = tonumber(r[5]) == 1, era = tonumber(r[6]) or 0,
						bits = tonumber(r[7]) or 0, classMask = tonumber(r[8]) or 0, tokens = tokens }
					local last = v.slots[#v.slots]
					if not last or last.slot ~= p.slot then
						last = { slot = p.slot, pieces = {} }
						table.insert(v.slots, last)
					end
					table.insert(last.pieces, p)
				end
			elseif r[1] == "Q" then
				local items = {}
				for id, count in tostring(r[5] or "-"):gmatch("(%d+)%*(%d+)") do table.insert(items, { item = tonumber(id), count = tonumber(count) }) end
				table.insert(out.chain, { step = tonumber(r[2]) or 0, quest = tonumber(r[3]) or 0, level = tonumber(r[4]) or 0, items = items, title = text(r[6]) })
			end
		end
		for _, v in ipairs(out.variants) do
			table.sort(v.slots, function (a, b) return (SLOT_ORDER[a.slot] or 99) < (SLOT_ORDER[b.slot] or 99) end)
		end
		done(out)
	end)
end

-- The piece a slot shows: one this character has, else one with a source that fits the class, else the first.
local function shownPiece(slot, classMask)
	local best
	for _, p in ipairs(slot.pieces) do
		local fits = p.classMask == 0 or band(p.classMask, classMask) ~= 0
		if p.have and fits then return p end
		if not best and p.bits ~= 0 and fits then best = p end
	end
	return best or slot.pieces[1]
end

local function slotHave(slot)
	for _, p in ipairs(slot.pieces) do if p.have then return true end end
	return false
end

-----------------------------------------
-- the tab

local function build(panel)
	local db = JournalCharDB.tofuGear or {}
	JournalCharDB.tofuGear = db
	db.group = db.group or "R"
	db.tiers = db.tiers or {}
	db.classes, db.faction, db.show = nil, nil, nil -- the choices of the page's old Filter button

	local classMask = playerClassMask()
	local state = { loading = false, tiers = {}, cards = {}, selected = nil, detail = nil, variant = 1, item = nil, details = {}, search = nil }

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	local renderAll, renderTiers, renderCards, renderDetail, selectCard, refresh

	-----------------------------------------
	-- top: groups, totals, search

	local groupTabs, prevTab = {}, nil
	for _, g in ipairs(GROUPS) do
		local t = J.CreateTab(body, g.name, function ()
			db.group = g.key
			state.selected, state.detail, state.item = nil, nil, nil
			renderAll()
		end)
		if prevTab then t:SetPoint("LEFT", prevTab, "RIGHT", 4, 0) else t:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -2) end
		groupTabs[g.key] = t
		prevTab = t
	end

	local searchBox = J.CreateEditBox(body, 140)
	searchBox:SetPoint("TOPRIGHT", body, "TOPRIGHT", -10, -4)
	searchBox.hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	searchBox.hint:SetPoint("LEFT", searchBox, "LEFT", 2, 0)
	searchBox.hint:SetText("Search set name")
	searchBox.hint:SetTextColor(0.6, 0.6, 0.6)

	local totals = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	totals:SetPoint("RIGHT", searchBox, "LEFT", -14, 0)
	totals:SetJustifyH("RIGHT")

	-----------------------------------------
	-- left: tiers (seasons for PvP, expansions for legendaries)

	local left = J.CreateInset(body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -30)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(TIER_WIDTH)

	local tierScrollName = J.UniqueName("TofuGearTierScroll")
	local tierScroll = CreateFrame("ScrollFrame", tierScrollName, left, "FauxScrollFrameTemplate")
	tierScroll:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -4)
	tierScroll:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -26, 4)
	J.SkinScrollBar(tierScroll, tierScrollName)

	local function highlightRow(b)
		b.selectedBg = b:CreateTexture(nil, "BACKGROUND")
		b.selectedBg:SetAllPoints(b)
		b.selectedBg:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
		b.selectedBg:SetBlendMode("ADD")
		b.selectedBg:SetVertexColor(1, 0.82, 0, 0.5)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
	end

	local function lockIcon(parent)
		local lock = parent:CreateTexture(nil, "OVERLAY")
		lock:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
		lock:SetTexCoord(0, 0.71875, 0, 0.875)
		lock:SetSize(10, 12)
		return lock
	end

	local tierRows = {}
	for i = 1, TIER_ROWS do
		local b = CreateFrame("Button", nil, left)
		b:SetHeight(TIER_ROW)
		b:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -6 - (i - 1) * TIER_ROW)
		b:SetPoint("RIGHT", tierScroll, "RIGHT", 0, 0)
		b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.count:SetPoint("RIGHT", b, "RIGHT", -2, 0)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.name:SetPoint("LEFT", b, "LEFT", 4, 0)
		b.name:SetPoint("RIGHT", b.count, "LEFT", -4, 0)
		b.name:SetJustifyH("LEFT")
		highlightRow(b)
		b:SetScript("OnClick", function (self)
			if not self.tier then return end
			if searchBox:GetText() ~= "" then searchBox:SetText("") searchBox:ClearFocus() end
			state.search = nil
			db.tiers[db.group] = self.tier.label
			state.selected, state.detail, state.item = nil, nil, nil
			renderTiers()
			renderCards()
			renderDetail()
		end)
		tierRows[i] = b
	end

	-----------------------------------------
	-- middle: the cards

	local middle = J.CreateInset(body)
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
	middle:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 6, 0)
	middle:SetWidth(CARD_WIDTH)

	local cardScrollName = J.UniqueName("TofuGearCardScroll")
	local cardScroll = CreateFrame("ScrollFrame", cardScrollName, middle, "FauxScrollFrameTemplate")
	cardScroll:SetPoint("TOPLEFT", middle, "TOPLEFT", 4, -4)
	cardScroll:SetPoint("BOTTOMRIGHT", middle, "BOTTOMRIGHT", -26, 4)
	J.SkinScrollBar(cardScroll, cardScrollName)

	local empty = middle:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("TOP", middle, "TOP", 0, -60)
	empty:SetWidth(250)

	local cardRows = {}
	for i = 1, CARD_ROWS do
		local b = CreateFrame("Button", nil, middle)
		b:SetHeight(CARD_ROW)
		b:SetPoint("TOPLEFT", middle, "TOPLEFT", 6, -6 - (i - 1) * CARD_ROW)
		b:SetPoint("RIGHT", cardScroll, "RIGHT", 0, 0)
		b.check = b:CreateTexture(nil, "ARTWORK")
		b.check:SetSize(14, 14)
		b.check:SetPoint("LEFT", b, "LEFT", 2, 0)
		b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.count:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, -4)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 22, -3)
		b.name:SetPoint("RIGHT", b.count, "LEFT", -4, 0)
		b.name:SetJustifyH("LEFT")
		b.lock = lockIcon(b)
		b.lock:SetPoint("RIGHT", b.count, "LEFT", -2, 0)
		b.desc = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.desc:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
		b.marks = J.CreateMarks(b, 14)
		b.marks:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
		b.desc:SetPoint("RIGHT", b.marks, "LEFT", -4, 0)
		b.desc:SetJustifyH("LEFT")
		b.desc:SetTextColor(0.7, 0.7, 0.7)
		highlightRow(b)
		b:SetScript("OnClick", function (self) if self.card then selectCard(self.card) end end)
		cardRows[i] = b
	end

	-----------------------------------------
	-- right: the selected card

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", middle, "TOPRIGHT", 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	local model = CreateFrame("DressUpModel", nil, right)
	model:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -8)
	model:SetPoint("TOPRIGHT", right, "TOPRIGHT", -8, -8)
	model:SetHeight(180)
	model:EnableMouse(true)
	model.facing = 0
	model:SetScript("OnMouseDown", function (self) self.dragX = GetCursorPosition() end)
	model:SetScript("OnMouseUp", function (self) self.dragX = nil end)
	model:SetScript("OnUpdate", function (self)
		if not self.dragX then return end
		local x = GetCursorPosition()
		self.facing = self.facing + (x - self.dragX) * 0.02
		self.dragX = x
		self:SetFacing(self.facing)
	end)
	local modelHint = right:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	modelHint:SetPoint("BOTTOMRIGHT", model, "BOTTOMRIGHT", -2, 2)
	modelHint:SetText("Drag to turn")

	local detail = J.CreateScrollArea(right)
	detail:SetPoint("TOPLEFT", model, "BOTTOMLEFT", 0, -6)
	detail:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -28, 8)
	local dc = detail.content

	local texts = J.CreatePool(function ()
		local fs = dc:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetJustifyH("LEFT")
		return fs
	end)
	local variantButtons = J.CreatePool(function ()
		local b = J.CreateButton(dc, "", 90, 20)
		b:SetScript("OnClick", function (self)
			state.variant = self.index
			state.item = nil
			renderDetail()
		end)
		return b
	end)
	local pieceRows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, dc)
		b:SetHeight(PIECE_ROW)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(18, 18)
		b.icon:SetPoint("LEFT", b, "LEFT", 18, 0)
		b.check = b:CreateTexture(nil, "ARTWORK")
		b.check:SetSize(14, 14)
		b.check:SetPoint("LEFT", b, "LEFT", 0, 0)
		b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
		b.label:SetPoint("RIGHT", b, "RIGHT", -16, 0)
		b.label:SetJustifyH("LEFT")
		b.lock = lockIcon(b)
		b.lock:SetPoint("RIGHT", b, "RIGHT", -2, 0)
		highlightRow(b)
		b:SetScript("OnClick", function (self)
			if not self.item then return end
			if J.HandleItemClick(self.item) then return end
			state.item = self.item
			renderDetail()
		end)
		b:SetScript("OnEnter", function (self) if self.item then J.ShowItemTooltip(self, self.item) end end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end)
	local sourceRows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, dc)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(16, 16)
		b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -1)
		b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 22, 0)
		b.title:SetPoint("RIGHT", b, "RIGHT", 0, 0)
		b.title:SetJustifyH("LEFT")
		b.detail = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.detail:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -1)
		b.detail:SetPoint("RIGHT", b, "RIGHT", 0, 0)
		b.detail:SetJustifyH("LEFT")
		b.detail:SetTextColor(0.75, 0.75, 0.75)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		hl:SetVertexColor(1, 1, 1, 0.4)
		b:SetScript("OnClick", function (self)
			local s, item = self.source, self.sourceItem
			if not s then return end
			if s.kind == "I" then
				if J.HandleItemClick(s.item) then return end
				state.item = s.item
				renderDetail()
				return
			elseif (s.kind == "D" or s.kind == "G") and s.instance and s.instance > 0 then
				J.OpenInstance(s.instance, { boss = s.boss and s.boss > 0 and s.boss or nil, tab = "loot", variant = s.variant })
				return
			elseif s.kind == "Q" and s.quest and Journal.OpenQuest then
				Journal.OpenQuest(s.quest)
				return
			end
			if s.placed then
				flagSource(item, s, function (where)
					J.Print(where and ("Flagged on your map: " .. where) or "That spot is not on a map the journal knows.")
				end)
			end
		end)
		b:SetScript("OnEnter", function (self)
			local s = self.source
			if not s then return end
			if s.kind == "I" then
				J.ShowItemTooltip(self, s.item)
			elseif s.placed or (s.instance and s.instance > 0) or s.kind == "Q" then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self.title:GetText() or "")
				GameTooltip:AddLine((s.instance and s.instance > 0) and "Click to open it in the dungeon journal."
					or s.kind == "Q" and "Click to open the quest." or "Click to flag it on your map.", 0.8, 0.8, 0.8)
				GameTooltip:Show()
			end
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end)
	local questButtons = J.CreatePool(function ()
		local b = J.CreateButton(dc, "Quest", 50, 18)
		b:SetScript("OnClick", function (self) if self.quest and Journal.OpenQuest then Journal.OpenQuest(self.quest) end end)
		return b
	end)

	-----------------------------------------
	-- filtering

	-- In the group and the view. The counts are over these, whatever the filter hides.
	local function cardListed(c)
		return c.group == db.group and J.InView(c, J.ViewFor(KEY))
	end

	local function sortCards(list)
		table.sort(list, function (a, b)
			if a.sort ~= b.sort then return a.sort < b.sort end
			if a.name ~= b.name then return a.name < b.name end
			return a.id < b.id
		end)
	end

	local function buildTiers()
		state.tiers = {}
		if not catalog then return end
		local byLabel, all, passes = {}, {}, J.FilterTest(KEY)
		for _, c in ipairs(catalog.cards) do
			if cardListed(c) then
				local t = byLabel[c.tier]
				if not t then
					t = { label = c.tier, sort = c.sort, total = 0, complete = 0, era = c.era }
					byLabel[c.tier] = t
					table.insert(all, t)
				end
				t.total = t.total + 1
				if passes(c) then t.shown = true end
				if complete(c) then t.complete = t.complete + 1 end
				if c.era < t.era then t.era = c.era end
			end
		end
		for _, t in ipairs(all) do if t.shown then table.insert(state.tiers, t) end end
		table.sort(state.tiers, function (a, b)
			if a.sort ~= b.sort then return a.sort < b.sort end
			return a.label < b.label
		end)
		local saved = db.tiers[db.group]
		local found = false
		for _, t in ipairs(state.tiers) do if t.label == saved then found = true end end
		if not found then db.tiers[db.group] = state.tiers[1] and state.tiers[1].label or nil end
	end

	renderTiers = function ()
		local offset = FauxScrollFrame_GetOffset(tierScroll)
		for i = 1, TIER_ROWS do
			local b = tierRows[i]
			local t = state.tiers[offset + i]
			b.tier = t
			if not t then
				b:Hide()
			else
				b:Show()
				b.name:SetText(t.label)
				b.name:SetTextColor(lockedEra(t.era) and 0.6 or 0.95, lockedEra(t.era) and 0.6 or 0.95, lockedEra(t.era) and 0.6 or 0.95)
				b.count:SetText("|cff808080" .. t.complete .. "/" .. t.total .. "|r")
				setShown(b.selectedBg, not state.search and db.tiers[db.group] == t.label)
			end
		end
		FauxScrollFrame_Update(tierScroll, #state.tiers, TIER_ROWS, TIER_ROW)
	end
	tierScroll:SetScript("OnVerticalScroll", function (self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, TIER_ROW, renderTiers)
	end)

	renderCards = function ()
		state.cards = {}
		if catalog then
			local passes = J.FilterTest(KEY)
			for _, c in ipairs(catalog.cards) do
				if cardListed(c) and passes(c) and (state.search and c.name:lower():find(state.search, 1, true) or (not state.search and c.tier == db.tiers[db.group])) then
					table.insert(state.cards, c)
				end
			end
		end
		sortCards(state.cards)
		local offset = FauxScrollFrame_GetOffset(cardScroll)
		for i = 1, CARD_ROWS do
			local b = cardRows[i]
			local c = state.cards[offset + i]
			b.card = c
			if not c then
				b:Hide()
			else
				b:Show()
				local full = complete(c)
				b.check:SetTexture(full and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
				b.check:SetAlpha(full and 1 or (c.have > 0 and 0.8 or 0.35))
				b.name:SetText(c.name)
				if full then b.name:SetTextColor(0.4, 1, 0.4) else b.name:SetTextColor(1, 0.82, 0) end
				b.count:SetText(c.have .. "/" .. c.slots)
				setShown(b.lock, lockedEra(c.era))
				local bits = {}
				if state.search then table.insert(bits, c.tier) end
				if c.variants > 1 then table.insert(bits, c.variants .. " versions") end
				b.marks:SetEntry(c)
				b.desc:SetText(table.concat(bits, "  "))
				setShown(b.selectedBg, state.selected == c)
			end
		end
		FauxScrollFrame_Update(cardScroll, #state.cards, CARD_ROWS, CARD_ROW)
		if not catalog then
			empty:SetText("Loading...")
			empty:Show()
		elseif #state.cards == 0 then
			empty:SetText(state.search and "No set matches the search." or "Nothing here matches the filter.")
			empty:Show()
		else
			empty:Hide()
		end
	end
	cardScroll:SetScript("OnVerticalScroll", function (self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, CARD_ROW, renderCards)
	end)

	-----------------------------------------
	-- detail

	local function dressModel()
		model:SetUnit("player")
		model:Undress()
		model:SetFacing(model.facing)
		local d, v = state.detail, state.detail and state.detail.variants[state.variant]
		if not v then return end
		for _, slot in ipairs(v.slots) do
			local p = shownPiece(slot, classMask)
			if p and slot.slot ~= 2 and slot.slot ~= 11 and slot.slot ~= 12 then model:TryOn("item:" .. p.item) end
		end
		if d then model.dressed = state.selected end
	end

	renderDetail = function ()
		texts:Reset()
		variantButtons:Reset()
		pieceRows:Reset()
		sourceRows:Reset()
		questButtons:Reset()
		local c = state.selected
		if not c then
			model:Hide()
			modelHint:Hide()
			detail:SetContentHeight(1)
			return
		end
		model:Show()
		modelHint:Show()

		local width = math.max(200, dc:GetWidth() - 4)
		local y = 0
		local function line(value, r, g, b, font, indent)
			local fs = texts:Get()
			fs:SetFontObject(_G[font or "GameFontHighlightSmall"])
			fs:SetWidth(width - (indent or 0))
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", dc, "TOPLEFT", indent or 0, -y)
			fs:SetText(value)
			fs:SetTextColor(r or 1, g or 1, b or 1)
			y = y + fs:GetStringHeight() + 4
			return fs
		end

		line(c.name, 1, 0.82, 0, "GameFontNormalLarge")
		local info = { c.tier }
		for _, r in ipairs(J.Restrictions(c)) do if r.text ~= info[#info] then table.insert(info, r.text) end end
		line(table.concat(info, "   "), 0.75, 0.75, 0.75)
		if lockedEra(c.era) then line("Locked: your progression has not reached this yet.", 1, 0.4, 0.3) end

		local d = state.detail
		if not d then
			line("Loading...", 0.6, 0.6, 0.6)
			detail:SetContentHeight(y + 10)
			return
		end
		if not d.variants[state.variant] then state.variant = 1 end
		local v = d.variants[state.variant]
		if model.dressed ~= c or model.variant ~= state.variant then
			model.variant = state.variant
			dressModel()
		end

		-- the versions
		if #d.variants > 1 then
			y = y + 2
			local x = 0
			for i, vv in ipairs(d.variants) do
				local b = variantButtons:Get()
				b.index = i
				b:SetText((i == state.variant and "|cffffffff" or "|cffb0b0b0") .. (vv.label ~= "" and vv.label or ("Item level " .. vv.itemLevel)) .. "|r")
				b:SetWidth(math.max(70, b:GetFontString():GetStringWidth() + 20))
				if x + b:GetWidth() > width and x > 0 then x = 0; y = y + 24 end
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", dc, "TOPLEFT", x, -y)
				x = x + b:GetWidth() + 4
			end
			y = y + 26
		end

		-- the pieces
		if v then
			local have = 0
			for _, slot in ipairs(v.slots) do if slotHave(slot) then have = have + 1 end end
			line(string.format("Collected %d of %d%s", have, #v.slots, v.itemLevel > 0 and ("   item level " .. v.itemLevel) or ""), 0.85, 0.85, 0.85, "GameFontNormal")
			for _, slot in ipairs(v.slots) do
				local p = shownPiece(slot, classMask)
				local b = pieceRows:Get()
				b.item = p.item
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", dc, "TOPLEFT", 0, -y)
				b:SetWidth(width)
				local got = slotHave(slot)
				b.check:SetTexture(got and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-NotReady")
				b.check:SetAlpha(got and 1 or 0.5)
				b.icon:SetTexture(J.ItemIcon(p.item))
				local label = coloredItem(p.item) .. "  |cff808080" .. (SLOT_NAMES[slot.slot] or "") .. "|r"
				if p.bits == 0 then label = label .. "  |cff9d9d9d(no source on this realm)|r" end
				if #slot.pieces > 1 then label = label .. "  |cff808080+" .. (#slot.pieces - 1) .. " other " .. (#slot.pieces == 2 and "version" or "versions") .. "|r" end
				b.label:SetText(label)
				setShown(b.lock, lockedEra(p.era))
				setShown(b.selectedBg, state.item == p.item)
				y = y + PIECE_ROW
			end
		end

		-- a legendary's quest chain
		if #d.chain > 0 then
			y = y + 6
			line("Quest chain", 1, 0.82, 0, "GameFontNormal")
			for i, step in ipairs(d.chain) do
				local qb = questButtons:Get()
				qb.quest = step.quest
				qb:ClearAllPoints()
				qb:SetPoint("TOPLEFT", dc, "TOPLEFT", 0, -y)
				setShown(qb, Journal.OpenQuest ~= nil)
				line(string.format("%d. %s%s", i, step.title, step.level > 0 and (" |cff808080(level " .. step.level .. ")|r") or ""), 0.95, 0.95, 0.95, nil, 56)
				for _, it in ipairs(step.items) do
					local b = pieceRows:Get()
					b.item = it.item
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", dc, "TOPLEFT", 56, -y)
					b:SetWidth(width - 56)
					b.check:SetTexture(nil)
					b.icon:SetTexture(J.ItemIcon(it.item))
					b.label:SetText((it.count > 1 and (it.count .. " x ") or "") .. coloredItem(it.item))
					b.lock:Hide()
					setShown(b.selectedBg, state.item == it.item)
					y = y + PIECE_ROW
				end
			end
		end

		-- where the selected item comes from
		local item = state.item
		if not item and v and v.slots[1] then
			local p = shownPiece(v.slots[1], classMask)
			item = p and p.item
		end
		if item then
			y = y + 8
			line("Where " .. coloredItem(item) .. " comes from", 1, 0.82, 0, "GameFontNormal")
			local piece
			if v then
				for _, slot in ipairs(v.slots) do for _, p in ipairs(slot.pieces) do if p.item == item then piece = p end end end
			end
			local list = sources[item]
			if not list then
				line("Loading...", 0.6, 0.6, 0.6)
				loadSources(item, function () if state.selected == c then renderDetail() end end)
			elseif #list == 0 then
				line("Nothing on this realm gives it.", 0.6, 0.6, 0.6)
			else
				for _, s in ipairs(list) do
					local title, sub, icon = J.DescribeSource(s)
					local b = sourceRows:Get()
					b.source, b.sourceItem = s, item
					b.icon:SetTexture(icon)
					b.title:SetText(title)
					b.detail:SetText(sub or "")
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", dc, "TOPLEFT", 0, -y)
					b:SetWidth(width)
					local h = (b.title:GetStringHeight() or 12) + ((sub and sub ~= "") and (b.detail:GetStringHeight() + 2) or 0) + 4
					b:SetHeight(h)
					y = y + h + 2
				end
			end
			if piece and #piece.tokens > 0 then
				y = y + 4
				line("Bought or turned in with (click for where it drops):", 0.85, 0.85, 0.85)
				for _, token in ipairs(piece.tokens) do
					local b = pieceRows:Get()
					b.item = token
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", dc, "TOPLEFT", 0, -y)
					b:SetWidth(width)
					b.check:SetTexture(nil)
					b.icon:SetTexture(J.ItemIcon(token))
					b.label:SetText(coloredItem(token))
					b.lock:Hide()
					setShown(b.selectedBg, false)
					y = y + PIECE_ROW
				end
			end
			if state.item == nil then line("Click a piece to see where it comes from.", 0.6, 0.6, 0.6) end
		end
		detail:SetContentHeight(y + 10)
	end

	selectCard = function (c)
		state.selected = c
		state.detail = state.details[c.id]
		state.variant = 1
		state.item = nil
		model.dressed = nil
		renderCards()
		renderDetail()
		detail:ScrollToTop()
		if state.detail then return end
		loadCard(c.id, function (d)
			state.details[c.id] = d or { variants = {}, chain = {} }
			if state.selected ~= c then return end
			state.detail = state.details[c.id]
			-- Start on the version this character has the most of.
			local best, bestHave = 1, -1
			for i, v in ipairs(state.detail.variants) do
				local have = 0
				for _, slot in ipairs(v.slots) do if slotHave(slot) then have = have + 1 end end
				if have > bestHave then best, bestHave = i, have end
			end
			state.variant = best
			renderDetail()
		end)
	end

	local function renderTotals()
		if not catalog then totals:SetText("") return end
		report()
		local total, done = 0, 0
		for _, c in ipairs(catalog.cards) do
			if cardListed(c) then
				total = total + 1
				if complete(c) then done = done + 1 end
			end
		end
		totals:SetText(string.format("%s %d/%d", J.ViewFor(KEY) == "C" and "Complete" or "This character: complete", done, total))
	end

	renderAll = function ()
		for key, t in pairs(groupTabs) do t:SetSelected(key == db.group) end
		if not J.serverReady then
			body:Hide()
			status:SetText("Waiting for the server...")
			status:Show()
			return
		end
		if not catalog then
			body:Hide()
			status:SetText("Loading the gear lists...")
			status:Show()
			refresh()
			return
		end
		status:Hide()
		body:Show()
		buildTiers()
		renderTotals()
		renderTiers()
		renderCards()
		renderDetail()
	end

	refresh = function ()
		if state.loading then return end
		state.loading = true
		J.LoadGearCatalog(function (result)
			state.loading = false
			if not result then
				status:SetText("The server did not answer. Open the tab again to retry.")
				status:Show()
				body:Hide()
				return
			end
			state.details = {}
			if state.selected then
				state.selected = catalog.byId[state.selected.id]
				state.detail = nil
				if state.selected then
					local c = state.selected
					state.selected = nil
					renderAll()
					selectCard(c)
					return
				end
			end
			renderAll()
		end)
	end

	searchBox:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function (self) setShown(self.hint, self:GetText() == "") end)
	searchBox:SetScript("OnTextChanged", function (self)
		local value = (self:GetText() or ""):lower()
		state.search = #value >= 2 and value or nil
		renderTiers()
		renderCards()
	end)

	panel.Render = function ()
		-- Collected pieces change while the tab is closed: ask again each time it opens.
		if catalog and not state.loading then catalog = nil end
		renderAll()
	end
	panel.Open = function (group, tier)
		if group then db.group = group end
		if tier then db.tiers[db.group] = tier end
		state.selected, state.detail, state.item, state.search = nil, nil, nil, nil
		searchBox:SetText("")
		if panel:IsVisible() then renderAll() end
	end

	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	-- The view or the filter changed: a set it no longer lists is no longer picked.
	local function relist()
		if not panel:IsVisible() or not catalog then return end
		local c = state.selected
		if c and not (cardListed(c) and J.FilterTest(KEY)(c)) then state.selected, state.detail, state.item = nil, nil, nil end
		FauxScrollFrame_SetOffset(tierScroll, 0)
		FauxScrollFrame_SetOffset(cardScroll, 0)
		renderAll()
	end
	J.On("MASTER_VIEW", relist)
	J.On("FILTER_CHANGED", function (scope) if scope == KEY then relist() end end)
	J.On("ITEM_INFO", function () if panel:IsVisible() and catalog then renderCards() renderDetail() end end)
	J.On("CACHE_RESET", function ()
		catalog = nil
		sources = {}
		state.details = {}
	end)

	renderAll()
end

local gearPanel = Journal.TofuTab("gear", {
	enabled = true,
	icon = "Interface\\Icons\\INV_Chest_Plate16",
	build = function (panel)
		build(panel)
	end,
	onShow = function (p)
		if p.Render then p.Render() end
	end,
})

-- Opens the Gear tab on a group ("D", "R", "P", "L") and, optionally, a tier label.
function Journal.OpenGear(group, tier)
	if not gearPanel then return false end
	JournalCharDB.tofuGear = JournalCharDB.tofuGear or {}
	local db = JournalCharDB.tofuGear
	if group then db.group = group end
	if tier then
		db.tiers = db.tiers or {}
		db.tiers[group or db.group or "R"] = tier
	end
	if gearPanel.Open then gearPanel.Open(group, tier) end
	return Journal.OpenTab("gear")
end
