-- Tofu Worldview fork: the Professions tab: recipes and the crafting queue (batch dec18-journal, T5). Server prefix PROF (src/JournalTofuProfessions.cpp).
--
-- Left: the character's professions and the crafting queue. Middle: every recipe of the profession, known, not known, or locked by the character's progression era (a locked one is never left out: it is grayed out with its era, and shows as usual once the character reaches that era), with a search box and Show and Source filters. Right: the picked recipe: what it makes, its reagents, where it comes from (the collections' source lookup, W kind S), and Add to queue.
--
-- The queue (JournalCharDB.tofuProfessions.queue, one list per profession) adds the reagents the character can craft itself first, as their own entries (the sub-crafts). Crafting: 3.3.5a's DoTradeSkill(index, count) runs only from a click (a hardware event), and the client repeats that one recipe count times on its own; so each click of Craft next runs one queue entry, with that profession's window open. A secure button opens the profession's window (CastSpellByName is protected); it is hidden in combat. A small queue panel sits beside the stock tradeskill window too.

local J = Journal
local setShown = J.SetShown
local Unescape = J.Unescape

local RECIPE_KNOWN, RECIPE_LOCKED, RECIPE_AUTO, RECIPE_DISCOVERY = 0x1, 0x2, 0x4, 0x8
local SRC_VENDOR, SRC_DROP, SRC_QUEST, SRC_TRAINER = 0x1, 0x2, 0x4, 0x20

local SKILL_WIDTH = 190
local SKILL_ROW = 30
local LIST_WIDTH = 330
local LIST_ROW = 20
local LIST_ROWS = 24
local SUB_DEPTH = 6

-- The spell that opens each profession's window (rank 1; the client casts the highest rank known). Mining's window is Smelting.
local OPEN_SPELL = {
	[171] = 2259, [164] = 2018, [333] = 7411, [202] = 4036, [165] = 2108, [197] = 3908, [755] = 25229, [773] = 45357,
	[185] = 2550, [129] = 3273, [186] = 2656, [40] = 2842, [776] = 53428,
}

local SHOW_FILTERS = { { "all", "All recipes" }, { "known", "Known" }, { "missing", "Not known" } }
local SOURCE_FILTERS = {
	{ "any", "Any source" }, { "trainer", "Trainer" }, { "vendor", "Vendor" }, { "drop", "Drop" }, { "quest", "Quest" },
	{ "discovery", "Discovery" }, { "auto", "Learned with the skill" },
}

local function has(flags, bit_) return bit.band(flags or 0, bit_) ~= 0 end

local function eraName(era)
	if era >= 13 then return "Wrath of the Lich King" end
	if era >= 8 then return "The Burning Crusade" end
	return "Classic"
end

local function recipeName(r)
	local name = GetSpellInfo(r.spell)
	return name or ("Recipe " .. r.spell)
end

local function recipeIcon(r)
	if r.item > 0 then return J.ItemIcon(r.item) end
	local _, _, icon = GetSpellInfo(r.spell)
	return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-----------------------------------------
-- data: the professions and their recipes, from the server

local P = { skills = nil, recipes = {}, bySpell = {}, producers = nil, loading = false, waiters = {}, dirty = true, state = 18 }

local function parseReagents(text)
	local out = {}
	for id, count in tostring(text or "-"):gmatch("(%d+)%*(%d+)") do
		table.insert(out, { item = tonumber(id), count = tonumber(count) })
	end
	return out
end

local function finishLoad(ok)
	P.loading = false
	local waiters = P.waiters
	P.waiters = {}
	for _, fn in ipairs(waiters) do fn(ok) end
end

-- done(ok) once every profession of the character and its recipes are loaded.
local function loadAll(done)
	if P.skills and not P.dirty then done(true) return end
	table.insert(P.waiters, done)
	if P.loading then return end
	P.loading = true
	J.Request("PROF", nil, function (result)
		if not result then finishLoad(false) return end
		local state = tonumber(result.meta[2]) or 18
		local skills = {}
		for _, r in ipairs(result.rows) do
			if r[1] == "S" then
				table.insert(skills, { id = tonumber(r[2]) or 0, value = tonumber(r[3]) or 0, max = tonumber(r[4]) or 0,
					total = tonumber(r[5]) or 0, known = tonumber(r[6]) or 0, name = Unescape(tostring(r[7] or "-")) })
			end
		end
		table.sort(skills, function (a, b) return a.name < b.name end)
		local recipes, bySpell, i = {}, {}, 0
		local function nextSkill()
			i = i + 1
			local s = skills[i]
			if not s then
				P.skills, P.recipes, P.bySpell, P.producers, P.state, P.dirty = skills, recipes, bySpell, nil, state, false
				finishLoad(true)
				return
			end
			J.Request("PROFL", { tostring(s.id) }, function (res)
				local list = {}
				for _, r in ipairs(res and res.rows or {}) do
					if r[1] == "R" then
						local rec = {
							skill = s.id, spell = tonumber(r[2]) or 0, item = tonumber(r[3]) or 0, count = tonumber(r[4]) or 1,
							learnAt = tonumber(r[5]) or 0, yellow = tonumber(r[6]) or 0, gray = tonumber(r[7]) or 0,
							flags = tonumber(r[8]) or 0, era = tonumber(r[9]) or 0, bits = tonumber(r[10]) or 0,
							reagents = parseReagents(r[11]),
						}
						table.insert(list, rec)
						bySpell[rec.spell] = rec
					end
				end
				recipes[s.id] = list
				nextSkill()
			end)
		end
		nextSkill()
	end)
end

local function markDirty()
	P.dirty = true
	J.Fire("TOFU_PROFESSIONS_DIRTY")
end

local function skillById(id)
	for _, s in ipairs(P.skills or {}) do if s.id == id then return s end end
	return nil
end

-- The recipe the character crafts an item with: known ones only, the most per craft, then the lowest skill.
local function producers()
	if P.producers then return P.producers end
	local out = {}
	for _, list in pairs(P.recipes) do
		for _, r in ipairs(list) do
			if r.item > 0 and has(r.flags, RECIPE_KNOWN) then
				local cur = out[r.item]
				if not cur or r.count > cur.count or (r.count == cur.count and r.learnAt < cur.learnAt) then out[r.item] = r end
			end
		end
	end
	P.producers = out
	return out
end

-- Orange, yellow, green, gray, as the tradeskill window colors a recipe for the profession's skill.
local function difficultyColor(r)
	local s = skillById(r.skill)
	local value = s and s.value or 0
	if r.gray == 0 and r.yellow == 0 then return 0.5, 0.5, 0.5 end
	local green = math.floor((r.yellow + r.gray) / 2)
	if value < r.yellow then return 1, 0.5, 0.25 end
	if value < green then return 1, 1, 0 end
	if value < r.gray then return 0.25, 0.75, 0.25 end
	return 0.5, 0.5, 0.5
end

-----------------------------------------
-- a recipe's sources (the upstream W command, kind S; rows as CollectionData.lua's buildSources reads them)

local sourceCache = {}

local function buildSources(rows)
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

local function loadSources(spell, done)
	if sourceCache[spell] then done(sourceCache[spell]) return end
	if not J.Has(J.HELLO_COLLECTIONS) then done({}) return end
	J.Request("W", { "S", tostring(spell) }, function (result)
		if result then sourceCache[spell] = buildSources(result.rows) end
		done(sourceCache[spell] or {})
	end)
end

J.On("CACHE_RESET", function () sourceCache = {} end)

-----------------------------------------
-- the queue

local db

local function initDb()
	if db then return db end
	JournalCharDB.tofuProfessions = JournalCharDB.tofuProfessions or {}
	db = JournalCharDB.tofuProfessions
	db.queue = db.queue or {}
	db.show = db.show or "all"
	db.source = db.source or "any"
	return db
end

local function queueOf(skill)
	local q = db.queue[skill]
	if not q then
		q = {}
		db.queue[skill] = q
	end
	return q
end

local function queueSize()
	local n = 0
	for _, q in pairs(db.queue) do n = n + #q end
	return n
end

-- What the whole queue makes and uses of an item.
local function queueTotals(item)
	local produced, needed = 0, 0
	for _, q in pairs(db.queue) do
		for _, e in ipairs(q) do
			local r = P.bySpell[e.spell]
			if r then
				if r.item == item then produced = produced + r.count * e.count end
				for _, g in ipairs(r.reagents) do
					if g.item == item then needed = needed + g.count * e.count end
				end
			end
		end
	end
	return produced, needed
end

local function have(item)
	return GetItemCount(item, true) or 0
end

-- Adds n crafts of a recipe, after first adding what the character must craft itself of its reagents (sub-crafts, each in its own profession's queue).
local function addToQueue(r, n, depth, chain)
	if n <= 0 then return end
	depth = depth or 0
	chain = chain or {}
	if r.item > 0 then chain[r.item] = true end
	if depth < SUB_DEPTH then
		local prods = producers()
		for _, g in ipairs(r.reagents) do
			local p = prods[g.item]
			if p and p.spell ~= r.spell and not chain[g.item] then
				local produced, needed = queueTotals(g.item)
				local spare = math.max(0, have(g.item) + produced - needed)
				local short = g.count * n - spare
				if short > 0 then addToQueue(p, math.ceil(short / p.count), depth + 1, chain) end
			end
		end
	end
	if r.item > 0 then chain[r.item] = nil end
	local q = queueOf(r.skill)
	for _, e in ipairs(q) do
		if e.spell == r.spell then
			e.count = e.count + n
			return
		end
	end
	table.insert(q, { spell = r.spell, count = n })
end

-- Every item the queue still lacks: what it needs, less what is in bags and bank, less what it crafts itself.
local function missingMaterials()
	local seen, out = {}, {}
	for _, q in pairs(db.queue) do
		for _, e in ipairs(q) do
			local r = P.bySpell[e.spell]
			for _, g in ipairs(r and r.reagents or {}) do
				if not seen[g.item] then
					seen[g.item] = true
					local produced, needed = queueTotals(g.item)
					local short = needed - produced - have(g.item)
					if short > 0 then
						table.insert(out, { item = g.item, short = short, bags = GetItemCount(g.item) or 0, bank = have(g.item) - (GetItemCount(g.item) or 0) })
					end
				end
			end
		end
	end
	table.sort(out, function (a, b) return a.item < b.item end)
	return out
end

local function queueChanged()
	J.Fire("TOFU_PROFESSIONS_QUEUE")
end

-----------------------------------------
-- crafting: one queue entry per click, in the open profession window

local pending

local function clearTradeSkillFilters()
	if SetTradeSkillItemNameFilter then pcall(SetTradeSkillItemNameFilter, "") end
	if SetTradeSkillItemLevelFilter then pcall(SetTradeSkillItemLevelFilter, 0, 0) end
	if TradeSkillOnlyShowMakeable then pcall(TradeSkillOnlyShowMakeable, false) end
	if SetTradeSkillSubClassFilter then pcall(SetTradeSkillSubClassFilter, 0, 1, 1) end
	if SetTradeSkillInvSlotFilter then pcall(SetTradeSkillInvSlotFilter, 0, 1, 1) end
	if ExpandTradeSkillSubClass then pcall(ExpandTradeSkillSubClass, 0) end
end

-- The open tradeskill window: which queue it serves (the profession whose queue has its recipes) and where each recipe is (by spell), or nil.
-- clear: show every recipe first (the window's search and filters hide some, and DoTradeSkill takes the index in the list as shown).
local function scanOpenWindow(clear)
	if not (TradeSkillFrame and TradeSkillFrame:IsShown()) then return nil end
	if IsTradeSkillLinked and IsTradeSkillLinked() then return nil end
	if clear then clearTradeSkillFilters() end
	local at = {}
	for i = 1, GetNumTradeSkills() do
		local _, kind, available = GetTradeSkillInfo(i)
		if kind ~= "header" then
			local link = GetTradeSkillRecipeLink(i)
			local spell = link and tonumber(link:match("enchant:(%d+)"))
			if spell then at[spell] = { index = i, available = available or 0 } end
		end
	end
	if clear and TradeSkillFrame_Update then pcall(TradeSkillFrame_Update) end
	for skill, q in pairs(db.queue) do
		for _, e in ipairs(q) do
			if at[e.spell] then return skill, at end
		end
	end
	for spell in pairs(at) do
		local r = P.bySpell[spell]
		if r then return r.skill, at end
	end
	return nil, at
end

local function craftNext()
	initDb()
	local skill, at = scanOpenWindow(true)
	if not at then
		J.Print("open the profession's window first (Open, in the Journal's queue).")
		return
	end
	local q = skill and db.queue[skill]
	if not q or #q == 0 then
		J.Print("the queue for this profession is empty.")
		return
	end
	for _, e in ipairs(q) do
		local here = at[e.spell]
		if here and here.available > 0 then
			local n = math.min(e.count, here.available)
			pending = { skill = skill, spell = e.spell, name = GetSpellInfo(e.spell) }
			DoTradeSkill(here.index, n)
			return
		end
	end
	J.Print("nothing in this profession's queue can be made with what is in your bags. The Journal's queue lists what is missing.")
end

local function onCrafted(name)
	if not pending or name ~= pending.name then return end
	local q = db.queue[pending.skill]
	if not q then return end
	for i, e in ipairs(q) do
		if e.spell == pending.spell then
			e.count = e.count - 1
			if e.count <= 0 then
				table.remove(q, i)
				pending = nil
			end
			queueChanged()
			return
		end
	end
	pending = nil
end

-----------------------------------------
-- the secure Open button (CastSpellByName is protected): one, on UIParent, laid over a placeholder; hidden in combat

local opener, openerHost, openerSpell

local function placeOpener()
	if not opener or InCombatLockdown() then return end
	if openerHost and openerHost:IsVisible() and openerSpell then
		opener:SetAttribute("type", "spell")
		opener:SetAttribute("spell", openerSpell)
		opener:SetText("Open " .. openerSpell)
		opener:ClearAllPoints()
		opener:SetAllPoints(openerHost)
		opener:SetFrameStrata("FULLSCREEN_DIALOG")
		opener:Show()
	else
		opener:Hide()
	end
end

local function makeOpener()
	if opener then return end
	opener = CreateFrame("Button", "JournalTofuProfessionsOpen", UIParent, "SecureActionButtonTemplate")
	opener:RegisterForClicks("LeftButtonUp")
	-- The stock red panel button's look (UIPanelButtonTemplate is not combined with the secure template).
	opener:SetNormalTexture("Interface\\Buttons\\UI-Panel-Button-Up")
	opener:SetPushedTexture("Interface\\Buttons\\UI-Panel-Button-Down")
	opener:SetHighlightTexture("Interface\\Buttons\\UI-Panel-Button-Highlight")
	for _, t in ipairs({ opener:GetNormalTexture(), opener:GetPushedTexture(), opener:GetHighlightTexture() }) do t:SetTexCoord(0, 0.625, 0, 0.6875) end
	opener:SetNormalFontObject(GameFontNormalSmall)
	opener:SetHighlightFontObject(GameFontHighlightSmall)
	opener:Hide()
end

-- Shows the Open button over host for a profession (nil hides it).
local function setOpener(host, skill)
	openerHost = host
	local id = skill and OPEN_SPELL[skill]
	openerSpell = id and GetSpellInfo(id) or nil
	placeOpener()
end

-----------------------------------------
-- the queue panel beside the stock tradeskill window

local side

local function renderSide()
	if not side or not (TradeSkillFrame and TradeSkillFrame:IsShown()) then return end
	initDb()
	local skill = scanOpenWindow()
	local q = skill and db.queue[skill]
	if not q or #q == 0 then side:Hide() return end
	local lines = {}
	for i, e in ipairs(q) do
		if i > 12 then
			table.insert(lines, "|cff808080...and " .. (#q - 12) .. " more|r")
			break
		end
		table.insert(lines, (GetSpellInfo(e.spell) or ("Recipe " .. e.spell)) .. " |cffffffffx" .. e.count .. "|r")
	end
	side.text:SetText(table.concat(lines, "\n"))
	side:SetHeight(math.max(90, side.text:GetStringHeight() + 74))
	side:Show()
end

local function makeSide()
	if side or not TradeSkillFrame then return end
	side = J.CreateInset(TradeSkillFrame)
	side:SetWidth(210)
	side:SetPoint("TOPLEFT", TradeSkillFrame, "TOPRIGHT", -34, -14)
	side.title = side:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	side.title:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -8)
	side.title:SetText("Crafting queue")
	side.text = side:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	side.text:SetPoint("TOPLEFT", side.title, "BOTTOMLEFT", 0, -6)
	side.text:SetWidth(190)
	side.text:SetJustifyH("LEFT")
	side.craft = J.CreateButton(side, "Craft next", 120, 22)
	side.craft:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 8, 8)
	side.craft:SetScript("OnClick", craftNext)
	J.SetTooltip(side.craft, "Crafts the next queue entry you have the materials for, all of its count. Click again for the next one.")
	local journal = J.CreateButton(side, "Journal", 70, 22)
	journal:SetPoint("LEFT", side.craft, "RIGHT", 4, 0)
	journal:SetScript("OnClick", function () if Journal.OpenTab then Journal.OpenTab("professions") end end)
	side:Hide()
end

-----------------------------------------
-- events

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
events:RegisterEvent("TRADE_SKILL_SHOW")
events:RegisterEvent("TRADE_SKILL_CLOSE")
events:RegisterEvent("TRADE_SKILL_UPDATE")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("CHAT_MSG_SYSTEM")
events:SetScript("OnEvent", function (self, event, a1, a2)
	if event == "PLAYER_LOGIN" then
		initDb()
		makeOpener()
	elseif event == "PLAYER_REGEN_DISABLED" then
		if opener then opener:Hide() end
	elseif event == "PLAYER_REGEN_ENABLED" then
		placeOpener()
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		if a1 == "player" then onCrafted(a2) end
	elseif event == "TRADE_SKILL_SHOW" then
		makeSide()
		J.Debounce("tofu-prof-side", 0.2, renderSide)
	elseif event == "TRADE_SKILL_UPDATE" then
		J.Debounce("tofu-prof-side", 0.5, renderSide)
	elseif event == "TRADE_SKILL_CLOSE" then
		if side then side:Hide() end
	elseif event == "SKILL_LINES_CHANGED" then
		J.Debounce("tofu-prof-dirty", 1.0, markDirty)
	elseif event == "CHAT_MSG_SYSTEM" then
		-- "You have learned how to create a new item: ..." and "You have learned a new spell: ...".
		local text = tostring(a1 or "")
		local recipe = ERR_LEARN_RECIPE_S and ERR_LEARN_RECIPE_S:gsub("%%s", ".+")
		local spell = ERR_LEARN_SPELL_S and ERR_LEARN_SPELL_S:gsub("%%s", ".+")
		if (recipe and text:find(recipe)) or (spell and text:find(spell)) then J.Debounce("tofu-prof-dirty", 1.0, markDirty) end
	end
end)

J.On("TOFU_PROFESSIONS_QUEUE", function () renderSide() end)

-----------------------------------------
-- the tab

local function build(panel)
	initDb()
	makeOpener()
	local state = { skill = db.selected, view = db.view or "recipes", selected = nil, rows = {}, search = "" }

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(560)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	local render, renderSkills, renderList, renderDetail, renderQueue
	local listScroll

	-----------------------------------------
	-- top: search and filters

	local searchBox = J.CreateEditBox(body, 160)
	searchBox:SetPoint("TOPLEFT", body, "TOPLEFT", SKILL_WIDTH + 14, -4)
	searchBox.hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	searchBox.hint:SetPoint("LEFT", searchBox, "LEFT", 2, 0)
	searchBox.hint:SetText("Search recipe or reagent")
	searchBox.hint:SetTextColor(0.6, 0.6, 0.6)
	searchBox:SetScript("OnTextChanged", function (self)
		state.search = (self:GetText() or ""):lower()
		setShown(self.hint, state.search == "" and not self:HasFocus())
		FauxScrollFrame_SetOffset(listScroll, 0)
		renderList()
	end)
	searchBox:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function (self) setShown(self.hint, (self:GetText() or "") == "") end)

	local function filterName(list, key)
		for _, f in ipairs(list) do if f[1] == key then return f[2] end end
		return list[1][2]
	end

	local showFilter, sourceFilter
	showFilter = J.CreateDropdown(body, 110, function ()
		local items = {}
		for _, f in ipairs(SHOW_FILTERS) do
			table.insert(items, { text = f[2], checked = db.show == f[1], func = function ()
				db.show = f[1]; showFilter:SetText(f[2]); CloseDropDownMenus(); renderList()
			end })
		end
		return items
	end)
	showFilter:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
	showFilter:SetText(filterName(SHOW_FILTERS, db.show))

	sourceFilter = J.CreateDropdown(body, 130, function ()
		local items = {}
		for _, f in ipairs(SOURCE_FILTERS) do
			table.insert(items, { text = f[2], checked = db.source == f[1], func = function ()
				db.source = f[1]; sourceFilter:SetText(f[2]); CloseDropDownMenus(); renderList()
			end })
		end
		return items
	end)
	sourceFilter:SetPoint("LEFT", showFilter, "RIGHT", 6, 0)
	sourceFilter:SetText(filterName(SOURCE_FILTERS, db.source))

	local totals = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	totals:SetPoint("TOPRIGHT", body, "TOPRIGHT", -10, -9)
	totals:SetJustifyH("RIGHT")

	-----------------------------------------
	-- left: the professions and the queue

	local left = J.CreateInset(body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -30)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(SKILL_WIDTH)

	local skillButtons = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, left)
		b:SetHeight(SKILL_ROW)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(24, 24)
		b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, 1)
		b.name:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.name:SetJustifyH("LEFT")
		b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.sub:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, -1)
		b.sub:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.sub:SetJustifyH("LEFT")
		b.selectedBg = b:CreateTexture(nil, "BACKGROUND")
		b.selectedBg:SetAllPoints(b)
		b.selectedBg:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
		b.selectedBg:SetBlendMode("ADD")
		b.selectedBg:SetVertexColor(1, 0.82, 0, 0.5)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b:SetScript("OnClick", function (self)
			if self.skill then
				state.view, state.skill, state.selected = "recipes", self.skill, nil
				db.view, db.selected = "recipes", self.skill
				FauxScrollFrame_SetOffset(listScroll, 0)
			else
				state.view = "queue"
				db.view = "queue"
			end
			render()
		end)
		return b
	end)

	-----------------------------------------
	-- middle: the recipe list

	local middle = J.CreateInset(body)
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
	middle:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 6, 0)
	middle:SetWidth(LIST_WIDTH)

	local listScrollName = J.UniqueName("TofuProfessionsListScroll")
	listScroll = CreateFrame("ScrollFrame", listScrollName, middle, "FauxScrollFrameTemplate")
	listScroll:SetPoint("TOPLEFT", middle, "TOPLEFT", 4, -4)
	listScroll:SetPoint("BOTTOMRIGHT", middle, "BOTTOMRIGHT", -26, 4)
	J.SkinScrollBar(listScroll, listScrollName)

	local empty = middle:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("TOP", middle, "TOP", 0, -60)
	empty:SetWidth(280)

	local listRows = {}
	for i = 1, LIST_ROWS do
		local b = CreateFrame("Button", nil, middle)
		b:SetHeight(LIST_ROW)
		b:SetPoint("TOPLEFT", middle, "TOPLEFT", 6, -6 - (i - 1) * LIST_ROW)
		b:SetPoint("RIGHT", listScroll, "RIGHT", 0, 0)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(16, 16)
		b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
		b.mark = b:CreateTexture(nil, "OVERLAY")
		b.mark:SetSize(14, 14)
		b.mark:SetPoint("RIGHT", b, "RIGHT", -2, 0)
		b.level = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.level:SetPoint("RIGHT", b.mark, "LEFT", -4, 0)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.name:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
		b.name:SetPoint("RIGHT", b.level, "LEFT", -4, 0)
		b.name:SetJustifyH("LEFT")
		b.selectedBg = b:CreateTexture(nil, "BACKGROUND")
		b.selectedBg:SetAllPoints(b)
		b.selectedBg:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
		b.selectedBg:SetBlendMode("ADD")
		b.selectedBg:SetVertexColor(1, 0.82, 0, 0.5)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b:SetScript("OnClick", function (self)
			if not self.recipe then return end
			if IsModifiedClick("CHATLINK") then
				local link = GetSpellLink and GetSpellLink(self.recipe.spell)
				if link and not ChatEdit_InsertLink(link) then ChatFrame_OpenChat(link) end
				return
			end
			state.selected = self.recipe
			renderList()
			renderDetail()
		end)
		b:SetScript("OnEnter", function (self)
			if not self.recipe then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if self.recipe.item > 0 then GameTooltip:SetHyperlink("item:" .. self.recipe.item) else GameTooltip:SetHyperlink("spell:" .. self.recipe.spell) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		listRows[i] = b
	end

	-----------------------------------------
	-- right: the recipe, or the queue's materials and buttons

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", middle, "TOPRIGHT", 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	local area = J.CreateScrollArea(right)
	area:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -8)
	area:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -28, 44)
	local content = area.content

	local lines = J.CreatePool(function ()
		local f = CreateFrame("Button", nil, content)
		f.icon = f:CreateTexture(nil, "ARTWORK")
		f.icon:SetSize(18, 18)
		f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -1)
		f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.text:SetJustifyH("LEFT")
		f.text:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -2)
		f.text:SetPoint("RIGHT", f, "RIGHT", 0, 0)
		f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		f.sub:SetJustifyH("LEFT")
		f.sub:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -1)
		f.sub:SetPoint("RIGHT", f, "RIGHT", 0, 0)
		f.up = J.CreateButton(f, "^", 20, 18)
		f.up:SetPoint("RIGHT", f, "RIGHT", -46, 0)
		f.down = J.CreateButton(f, "v", 20, 18)
		f.down:SetPoint("LEFT", f.up, "RIGHT", 2, 0)
		f.remove = J.CreateButton(f, "x", 20, 18)
		f.remove:SetPoint("LEFT", f.down, "RIGHT", 2, 0)
		return f
	end)

	local function resetLine(f)
		f:SetScript("OnClick", nil)
		f:SetScript("OnEnter", nil)
		f:SetScript("OnLeave", nil)
		f.icon:SetTexture(nil)
		f.icon:Hide()
		f.text:SetFontObject(GameFontHighlightSmall)
		f.text:SetText("")
		f.sub:SetText("")
		f.up:Hide()
		f.down:Hide()
		f.remove:Hide()
		f.text:SetPoint("RIGHT", f, "RIGHT", 0, 0)
	end

	local y
	local function addLine(text, opts)
		opts = opts or {}
		local f = lines:Get()
		resetLine(f)
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", content, "TOPLEFT", opts.indent or 0, y)
		f:SetPoint("RIGHT", content, "RIGHT", 0, 0)
		if opts.font then f.text:SetFontObject(opts.font) end
		local pad = 0
		if opts.icon then
			f.icon:SetTexture(opts.icon)
			f.icon:Show()
			f.text:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -2)
		else
			f.text:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -2)
		end
		if opts.buttons then
			f.text:SetPoint("RIGHT", f, "RIGHT", -70, 0)
			pad = 2
		end
		f.text:SetText(text or "")
		f.sub:SetText(opts.sub or "")
		local h = f.text:GetStringHeight() + 4 + pad
		if opts.sub and opts.sub ~= "" then h = h + f.sub:GetStringHeight() + 1 end
		if opts.icon then h = math.max(h, 22) end
		f:SetHeight(h)
		y = y - h - (opts.gap or 2)
		return f
	end

	local countBox = J.CreateEditBox(right, 40, true)
	countBox:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 12, 12)
	countBox:SetText("1")
	local addButton = J.CreateButton(right, "Add to queue", 110, 22)
	addButton:SetPoint("LEFT", countBox, "RIGHT", 6, 0)
	J.SetTooltip(addButton, "Adds this many crafts to the profession's queue. Reagents you can craft yourself and don't have are added first, as their own entries.")

	local craftButton = J.CreateButton(right, "Craft next", 100, 22)
	craftButton:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 10, 12)
	craftButton:SetScript("OnClick", function () craftNext() end)
	J.SetTooltip(craftButton, "With the profession's window open: crafts the next queue entry you have the materials for, all of its count. Click again for the next one.")
	local clearButton = J.CreateButton(right, "Clear", 70, 22)
	clearButton:SetPoint("LEFT", craftButton, "RIGHT", 4, 0)
	clearButton:SetScript("OnClick", function ()
		if IsShiftKeyDown() then
			db.queue = {}
			queueChanged()
		else
			J.Print("Shift-click Clear to empty the whole queue.")
		end
	end)
	local openHost = CreateFrame("Frame", nil, right)
	openHost:SetSize(150, 22)
	openHost:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -10, 12)
	openHost:SetScript("OnHide", function () if not InCombatLockdown() and opener then opener:Hide() end end)
	local openNote = right:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	openNote:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -12, 16)

	local function setOpenFor(skill)
		if InCombatLockdown() then
			openNote:SetText(skill and "Open it from your spellbook (in combat)" or "")
			openNote:Show()
			openHost:Hide()
			return
		end
		openNote:Hide()
		if skill and OPEN_SPELL[skill] then
			openHost:Show()
			setOpener(openHost, skill)
		else
			openHost:Hide()
			setOpener(nil, nil)
		end
	end

	-----------------------------------------
	-- rendering

	local function passes(r)
		local known = has(r.flags, RECIPE_KNOWN)
		if db.show == "known" and not known then return false end
		if db.show == "missing" and known then return false end
		local src = db.source
		if src == "trainer" and not has(r.bits, SRC_TRAINER) then return false end
		if src == "vendor" and not has(r.bits, SRC_VENDOR) then return false end
		if src == "drop" and not has(r.bits, SRC_DROP) then return false end
		if src == "quest" and not has(r.bits, SRC_QUEST) then return false end
		if src == "discovery" and not has(r.flags, RECIPE_DISCOVERY) then return false end
		if src == "auto" and not has(r.flags, RECIPE_AUTO) then return false end
		if state.search ~= "" then
			if recipeName(r):lower():find(state.search, 1, true) then return true end
			if r.item > 0 then
				local itemName = GetItemInfo(r.item)
				if itemName and itemName:lower():find(state.search, 1, true) then return true end
			end
			for _, g in ipairs(r.reagents) do
				local name = GetItemInfo(g.item)
				if name and name:lower():find(state.search, 1, true) then return true end
			end
			return tostring(r.spell) == state.search
		end
		return true
	end

	renderSkills = function ()
		skillButtons:Reset()
		local yy = -6
		for _, s in ipairs(P.skills or {}) do
			local b = skillButtons:Get()
			b.skill = s.id
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", left, "TOPLEFT", 6, yy)
			b:SetPoint("RIGHT", left, "RIGHT", -6, 0)
			local _, _, icon = GetSpellInfo(OPEN_SPELL[s.id] or 0)
			b.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_Book_09")
			b.name:SetText(s.name)
			b.sub:SetText(s.value .. " / " .. s.max .. "   |cffc0c0c0" .. s.known .. " of " .. s.total .. " known|r")
			setShown(b.selectedBg, state.view == "recipes" and state.skill == s.id)
			yy = yy - SKILL_ROW - 2
		end
		local b = skillButtons:Get()
		b.skill = nil
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", left, "TOPLEFT", 6, yy - 8)
		b:SetPoint("RIGHT", left, "RIGHT", -6, 0)
		b.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
		b.name:SetText("Crafting queue")
		local n = queueSize()
		b.sub:SetText(n == 0 and "|cffc0c0c0empty|r" or (n .. (n == 1 and " entry" or " entries")))
		setShown(b.selectedBg, state.view == "queue")
	end

	renderList = function ()
		state.rows = {}
		local list = state.view == "recipes" and state.skill and P.recipes[state.skill]
		for _, r in ipairs(list or {}) do
			if passes(r) then table.insert(state.rows, r) end
		end
		local offset = FauxScrollFrame_GetOffset(listScroll)
		for i = 1, LIST_ROWS do
			local b = listRows[i]
			local r = state.rows[offset + i]
			b.recipe = r
			if not r then
				b:Hide()
			else
				b:Show()
				b.icon:SetTexture(recipeIcon(r))
				local known = has(r.flags, RECIPE_KNOWN)
				local locked = has(r.flags, RECIPE_LOCKED)
				b.name:SetText(recipeName(r))
				if locked then
					b.name:SetTextColor(0.45, 0.45, 0.45)
					b.icon:SetDesaturated(true)
					b.icon:SetAlpha(0.5)
					b.mark:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
					b.mark:SetTexCoord(0, 0.71875, 0, 0.875)
					b.mark:Show()
				else
					b.icon:SetDesaturated(false)
					b.icon:SetAlpha(known and 1 or 0.75)
					local cr, cg, cb = difficultyColor(r)
					if known then b.name:SetTextColor(cr, cg, cb) else b.name:SetTextColor(cr * 0.7, cg * 0.7, cb * 0.7) end
					b.mark:SetTexCoord(0, 1, 0, 1)
					if known then
						b.mark:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
						b.mark:Show()
					else
						b.mark:Hide()
					end
				end
				b.level:SetText(r.learnAt > 0 and tostring(r.learnAt) or "")
				setShown(b.selectedBg, state.selected == r)
			end
		end
		FauxScrollFrame_Update(listScroll, #state.rows, LIST_ROWS, LIST_ROW)
		if state.view ~= "recipes" then
			empty:Hide()
		elseif not state.skill then
			empty:SetText((P.skills and #P.skills > 0) and "Pick a profession on the left." or "This character has no profession with recipes.")
			empty:Show()
		elseif #state.rows == 0 then
			empty:SetText((list and #list > 0) and "Nothing here matches the search or filters." or "No recipes.")
			empty:Show()
		else
			empty:Hide()
		end
		local s = state.skill and skillById(state.skill)
		if state.view == "recipes" and s then
			totals:SetText(s.name .. ": " .. s.known .. " of " .. s.total .. " recipes known")
		else
			totals:SetText("")
		end
	end
	listScroll:SetScript("OnVerticalScroll", function (self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, LIST_ROW, renderList)
	end)

	local function reagentLine(g, times)
		local name, _, quality = GetItemInfo(g.item)
		if not name then J.QueryItem(g.item) end
		local need = g.count * (times or 1)
		local got = have(g.item)
		local color = got >= need and "|cff66ff66" or "|cffff6666"
		local hex = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1] and ITEM_QUALITY_COLORS[quality or 1].hex or "|cffffffff"
		local text = (name and (hex .. name .. "|r") or ("item " .. g.item)) .. "  " .. color .. got .. " / " .. need .. "|r"
		local f = addLine(text, { icon = J.ItemIcon(g.item), indent = 6 })
		f:SetScript("OnEnter", function (self) J.ShowItemTooltip(self, g.item) end)
		f:SetScript("OnLeave", function () GameTooltip:Hide() end)
		f:SetScript("OnClick", function () J.HandleItemClick(g.item) end)
	end

	renderDetail = function ()
		lines:Reset()
		y = 0
		setShown(countBox, state.view == "recipes")
		setShown(addButton, state.view == "recipes")
		setShown(craftButton, state.view == "queue")
		setShown(clearButton, state.view == "queue")
		if state.view == "queue" then
			renderQueue()
			return
		end
		setOpenFor(state.skill)
		local r = state.selected
		if not r then
			addLine("Pick a recipe to see what it needs and where it comes from.", { font = GameFontDisable })
			J.SetEnabled(addButton, false)
			area:SetContentHeight(-y)
			return
		end
		local known, locked = has(r.flags, RECIPE_KNOWN), has(r.flags, RECIPE_LOCKED)
		local cr, cg, cb = difficultyColor(r)
		local title = addLine(recipeName(r), { font = GameFontNormalLarge, icon = recipeIcon(r), gap = 6 })
		if not locked then title.text:SetTextColor(cr, cg, cb) end
		title:SetScript("OnEnter", function (self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if r.item > 0 then GameTooltip:SetHyperlink("item:" .. r.item) else GameTooltip:SetHyperlink("spell:" .. r.spell) end
			GameTooltip:Show()
		end)
		title:SetScript("OnLeave", function () GameTooltip:Hide() end)

		local stateText
		if known then
			stateText = "|cff66ff66Known|r"
		elseif locked then
			stateText = "|cffff5555Locked: " .. eraName(r.era) .. ". Your progression has not reached this yet.|r"
		else
			stateText = "|cffffd200Not known|r"
		end
		addLine(stateText)
		local skillText = "Learn at " .. r.learnAt
		if r.gray > 0 then
			skillText = skillText .. "   |cffff8040" .. math.min(r.learnAt, r.yellow) .. "|r |cffffff00" .. r.yellow .. "|r |cff40c040" .. math.floor((r.yellow + r.gray) / 2) .. "|r |cff808080" .. r.gray .. "|r"
		end
		addLine(skillText, { gap = 8 })
		if r.item > 0 then
			local name = GetItemInfo(r.item)
			if not name then J.QueryItem(r.item) end
			local f = addLine("Makes: " .. (name or ("item " .. r.item)) .. (r.count > 1 and (" x" .. r.count) or ""), { icon = J.ItemIcon(r.item), gap = 8 })
			f:SetScript("OnEnter", function (self) J.ShowItemTooltip(self, r.item) end)
			f:SetScript("OnLeave", function () GameTooltip:Hide() end)
			f:SetScript("OnClick", function () J.HandleItemClick(r.item) end)
		else
			addLine("Makes no item: cast on an item or a target (not queued).", { gap = 8 })
		end
		if #r.reagents > 0 then
			addLine("Reagents", { font = GameFontNormal })
			for _, g in ipairs(r.reagents) do reagentLine(g) end
			y = y - 6
		end
		addLine("Where it comes from", { font = GameFontNormal })
		if has(r.flags, RECIPE_AUTO) then addLine("Learned on its own with the profession's skill.", { indent = 6 }) end
		if has(r.flags, RECIPE_DISCOVERY) then addLine("Discovery: a chance to learn it when you craft other recipes of this profession.", { indent = 6 }) end
		local here = y
		local sourceLine = addLine("Loading...", { indent = 6, font = GameFontDisableSmall })
		area:SetContentHeight(-y)

		J.SetEnabled(addButton, known and r.item > 0)
		addButton:SetScript("OnClick", function ()
			local n = tonumber(countBox:GetText()) or 1
			if n < 1 then n = 1 end
			addToQueue(r, n)
			queueChanged()
			J.Print("added " .. n .. " x " .. recipeName(r) .. " to the crafting queue.")
		end)

		loadSources(r.spell, function (list)
			if state.selected ~= r or state.view ~= "recipes" then return end
			sourceLine:Hide()
			y = here
			if #list == 0 and not has(r.flags, RECIPE_AUTO) and not has(r.flags, RECIPE_DISCOVERY) then
				addLine("No source found on this server.", { indent = 6, font = GameFontDisableSmall })
			end
			for _, s in ipairs(list) do
				local stitle, sdetail, sicon = J.DescribeSource(s)
				local f = addLine(stitle or "?", { indent = 6, icon = sicon, sub = sdetail })
				if s.kind ~= "+" and s.kind ~= "N" and s.kind ~= "R" then
					f:SetScript("OnClick", function ()
						J.Request("M", { "S", "S", tostring(r.spell), tostring(s.index) }, function (result, err)
							local where = result and result[2] and Unescape(result[2])
							if where and where ~= "" then J.Print("flagged on your map: " .. where) elseif err then J.Print("no map flag for that one.") end
						end)
					end)
					J.SetTooltip(f, "Click to flag it on your map.")
				end
			end
			area:SetContentHeight(-y)
		end)
	end

	renderQueue = function ()
		setOpenFor(nil)
		addLine("Crafting queue", { font = GameFontNormalLarge, gap = 4 })
		addLine("Open the profession's window, then click Craft next: each click crafts the next entry you have the materials for, all of its count. Sub-crafts come first in their own profession's queue.", { gap = 8, font = GameFontDisableSmall })
		local any = false
		for _, s in ipairs(P.skills or {}) do
			local q = db.queue[s.id]
			if q and #q > 0 then
				any = true
				local head = addLine(s.name, { font = GameFontNormal, gap = 2 })
				local id = OPEN_SPELL[s.id]
				local _, _, icon = GetSpellInfo(id or 0)
				head.icon:SetTexture(icon)
				head.icon:Show()
				head.text:SetPoint("TOPLEFT", head, "TOPLEFT", 22, -2)
				for i, e in ipairs(q) do
					local r = P.bySpell[e.spell]
					local f = addLine((GetSpellInfo(e.spell) or ("Recipe " .. e.spell)) .. "  |cffffffffx" .. e.count .. "|r", { indent = 8, icon = r and recipeIcon(r), buttons = true })
					f.up:Show()
					f.down:Show()
					f.remove:Show()
					J.SetEnabled(f.up, i > 1)
					J.SetEnabled(f.down, i < #q)
					f.up:SetScript("OnClick", function () q[i], q[i - 1] = q[i - 1], q[i]; queueChanged() end)
					f.down:SetScript("OnClick", function () q[i], q[i + 1] = q[i + 1], q[i]; queueChanged() end)
					f.remove:SetScript("OnClick", function () table.remove(q, i); queueChanged() end)
					if r then
						f:SetScript("OnClick", function ()
							state.view, state.skill, state.selected = "recipes", r.skill, r
							db.view, db.selected = "recipes", r.skill
							render()
						end)
					end
				end
				y = y - 6
			end
		end
		if not any then
			addLine("The queue is empty. Pick a known recipe and click Add to queue.", { font = GameFontDisable })
		else
			local miss = missingMaterials()
			addLine("Missing materials", { font = GameFontNormal })
			if #miss == 0 then
				addLine("Nothing: you have everything the queue needs.", { indent = 6 })
			end
			for _, m in ipairs(miss) do
				local name = GetItemInfo(m.item)
				if not name then J.QueryItem(m.item) end
				local f = addLine((name or ("item " .. m.item)) .. "  |cffff6666" .. m.short .. " more|r", { indent = 6, icon = J.ItemIcon(m.item),
					sub = (m.bank > 0) and ("you have " .. m.bags .. " in your bags and " .. m.bank .. " in the bank") or nil })
				f:SetScript("OnEnter", function (self) J.ShowItemTooltip(self, m.item) end)
				f:SetScript("OnLeave", function () GameTooltip:Hide() end)
				f:SetScript("OnClick", function () J.HandleItemClick(m.item) end)
			end
			y = y - 8
			addLine("Open a profession's window:", { font = GameFontNormal })
			addLine("use the Open button on that profession's recipe page, or the profession in your spellbook.", { font = GameFontDisableSmall })
		end
		area:SetContentHeight(-y)
		J.SetEnabled(craftButton, any)
	end

	render = function ()
		if not J.serverReady then
			body:Hide()
			status:SetText(J.noServer and "The journal's server part isn't answering." or "Loading...")
			status:Show()
			return
		end
		if not P.skills or P.dirty then
			body:Hide()
			status:SetText("Loading professions...")
			status:Show()
			loadAll(function (ok)
				if not ok then
					status:SetText("The professions couldn't be loaded. Try again in a moment.")
					return
				end
				if state.skill and not skillById(state.skill) then state.skill = nil end
				if state.selected then state.selected = P.bySpell[state.selected.spell] end
				if not state.skill and P.skills[1] and state.view == "recipes" then state.skill = P.skills[1].id end
				if panel:IsVisible() then render() end
			end)
			return
		end
		status:Hide()
		body:Show()
		renderSkills()
		renderList()
		renderDetail()
	end

	panel.Render = render

	J.On("READY", function () if panel:IsVisible() then render() end end)
	J.On("TOFU_PROFESSIONS_QUEUE", function () if panel:IsVisible() then renderSkills(); renderDetail() end end)
	J.On("TOFU_PROFESSIONS_DIRTY", function () if panel:IsVisible() then render() end end)
	J.On("BAGS", function () if panel:IsVisible() and P.skills and not P.dirty then renderDetail() end end)
	panel:HookScript("OnHide", function () if not InCombatLockdown() and opener then opener:Hide() end end)
end

Journal.TofuTab("professions", {
	enabled = true,
	icon = "Interface\\Icons\\Trade_BlackSmithing",
	build = build,
	onShow = function (p) if p.Render then p.Render() end end,
})
