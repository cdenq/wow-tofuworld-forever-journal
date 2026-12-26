-- Tofu Worldview fork: the Professions tab: every recipe on the server, which of the account's characters know it, and the crafting queue (Chris, 2026-12-26; claude/cj/professions.md). Server prefix PROF (src/JournalTofuProfessions.cpp).
--
-- Four subtabs: Primary, Secondary, and Other are one page (buildPage) with the professions of their group in core's sidebar: Primary the nine primary professions with recipes, Secondary Cooking and First Aid, Other Runeforging, Poisons, and the recipes nobody can learn (Unobtainable, never counted, under its own Work in Progress notice). Catalog is only its name yet.
--
-- The master view says whose recipes count: Account every recipe and every character; Horde or Alliance the neutral recipes and that faction's, known by that faction's characters; Character what this character can learn, in its own professions. Nothing is remembered: the page asks the server again each time it opens, so an unlearned profession or a character that left the account is gone from it.
--
-- Middle: the recipes of the profession picked, as one list by skill, or under headings by source or by place, with a search box and the title bar's Filter. A recipe past the character's progression era is never left out: it is grayed out with a padlock. Right: the picked recipe: who knows it, what it needs, and where it comes from (the collections' source lookup).
--
-- The queue (JournalCharDB.tofuProfessions.queue, one list per profession) adds the reagents the character can craft itself first, as their own entries (the sub-crafts). Crafting: 3.3.5a's DoTradeSkill(index, count) runs only from a click (a hardware event), and the client repeats that one recipe count times on its own; so each click of Craft next runs one queue entry, with that profession's window open. A secure button opens the window (CastSpellByName is protected).

local J = Journal
local setShown = J.SetShown
local Unescape = J.Unescape

local RECIPE_KNOWN, RECIPE_LOCKED, RECIPE_AUTO, RECIPE_DISCOVERY, RECIPE_NOT_YOURS = 0x1, 0x2, 0x4, 0x8, 0x10
local SRC_VENDOR, SRC_DROP, SRC_QUEST, SRC_ACHIEVEMENT, SRC_TRAINER, SRC_CONTAINER, SRC_FISHING, SRC_EVENT = 0x1, 0x2, 0x4, 0x8, 0x20, 0x40, 0x80, 0x100

local LIST_WIDTH = 362
local LIST_ROW = 20
local SUB_DEPTH = 6
local QUEUE_BUTTON = 34

local PRIMARY, SECONDARY, OTHER = 1, 2, 3
local POISONS, RUNEFORGING = 40, 776
local GONE = 0 -- the row and the server's skill number of the recipes nobody can learn

local PAGES = {
	{ key = "professions", group = PRIMARY, icon = "Interface\\Icons\\Trade_BlackSmithing" },
	{ key = "profsecondary", group = SECONDARY, icon = "Interface\\Icons\\INV_Misc_Food_15" },
	{ key = "profother", group = OTHER, icon = "Interface\\Icons\\Ability_Rogue_DualWeild" },
}
local CATALOG = "profcatalog"

-- The spell that opens each profession's window (rank 1; the client casts the highest rank known). Mining's window is Smelting.
local OPEN_SPELL = {
	[171] = 2259, [164] = 2018, [333] = 7411, [202] = 4036, [165] = 2108, [197] = 3908, [755] = 25229, [773] = 45357,
	[185] = 2550, [129] = 3273, [186] = 2656, [776] = 53428,
}

local VIEW_COLORS = { H = { 1, 0.42, 0.37 }, A = { 0.49, 0.71, 1 } }
local TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local LOCK = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK"

local function has(flags, bit_) return bit.band(flags or 0, bit_) ~= 0 end

-----------------------------------------
-- what counts in a view

-- Whether the view lists the recipe at all.
local function inView(r, view)
	if view == "C" then return not has(r.flags, RECIPE_NOT_YOURS) end
	return view == "E" or r.faction == "-" or r.faction == view
end

-- The characters of the view that know it, this character first.
local function knownBy(r, view)
	local out = {}
	for _, c in ipairs(r.who) do
		if view == "E" or (view == "C" and c.me) or c.team == view then table.insert(out, c.me and 1 or #out + 1, c) end
	end
	return out
end

local function knownIn(r, view)
	for _, c in ipairs(r.who) do
		if view == "E" or (view == "C" and c.me) or c.team == view then return true end
	end
	return false
end

-- The kinds of source of a recipe, for the filter and the list by source.
local SOURCES = {
	{ key = "trainer", name = "Trainer", color = { 0.35, 0.8, 0.35 }, test = function (r) return has(r.bits, SRC_TRAINER) end },
	{ key = "vendor", name = "Vendor", color = { 1, 0.82, 0 }, test = function (r) return has(r.bits, SRC_VENDOR) or has(r.bits, SRC_EVENT) end },
	{ key = "drop", name = "Drop", color = { 1, 0.5, 0.35 }, test = function (r) return has(r.bits, SRC_DROP) or has(r.bits, SRC_CONTAINER) or has(r.bits, SRC_FISHING) end },
	{ key = "quest", name = "Quest", color = { 1, 1, 0.4 }, test = function (r) return has(r.bits, SRC_QUEST) or has(r.bits, SRC_ACHIEVEMENT) end },
	{ key = "discovery", name = "Discovery", color = { 0.75, 0.55, 1 }, test = function (r) return has(r.flags, RECIPE_DISCOVERY) end },
	{ key = "auto", name = "Learned with the skill", color = { 0.7, 0.85, 1 }, test = function (r) return has(r.flags, RECIPE_AUTO) end },
}
local OTHER_SOURCE = "No source found"

local function filters()
	local out = {
		{ key = "known", section = "Recipes", text = "Known", test = function (r, view) return knownIn(r, view or "E") end },
		{ key = "notKnown", section = "Recipes", text = "Not known", test = function (r, view) return not knownIn(r, view or "E") end },
	}
	for _, s in ipairs(SOURCES) do table.insert(out, { key = s.key, section = "Source", any = true, text = s.name, test = s.test }) end
	return out
end

-- The Filter button's categories (title bar). A recipe past the character's stage is never hidden for that, so there is no locked category (Chris).
for _, page in ipairs(PAGES) do
	J.RegisterFilter(page.key, filters())
	J.RegisterViews(page.key, { E = true, H = true, A = true, C = true })
end

local function eraName(era)
	if era >= 13 then return "Wrath of the Lich King" end
	if era >= 8 then return "The Burning Crusade" end
	return "Classic"
end

local function recipeName(r)
	if r.name then return GetItemInfo(r.item) or r.name end
	local name = GetSpellInfo(r.spell)
	return name or ("Recipe " .. r.spell)
end

local function recipeIcon(r)
	if r.item > 0 then return J.ItemIcon(r.item) end
	local _, _, icon = GetSpellInfo(r.spell)
	return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function recipeTooltip(owner, r)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if r.item > 0 then GameTooltip:SetHyperlink("item:" .. r.item) else GameTooltip:SetHyperlink("spell:" .. r.spell) end
	GameTooltip:Show()
end

local function classColored(name, class)
	local file = J.CLASS_FILE[class]
	local c = file and RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
	return c and string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), name) or name
end

-----------------------------------------
-- data: the professions, and each one's recipes when they are needed, from the server

local P = { skills = nil, gone = 0, lists = {}, bySpell = {}, producers = nil, dirty = true, age = 0, waiters = nil, listWaiters = {} }

local function parseReagents(text)
	local out = {}
	for id, count in tostring(text or "-"):gmatch("(%d+)%*(%d+)") do
		table.insert(out, { item = tonumber(id), count = tonumber(count) })
	end
	return out
end

local function skillById(id)
	for _, s in ipairs(P.skills or {}) do if s.id == id then return s end end
	return nil
end

local COUNTS = { "neutral", "neutralAll", "horde", "hordeAll", "alliance", "allianceAll" }

-- done, total of a profession in a view, or nil when the view leaves it out (one this character doesn't have, on the character view).
local function countOf(s, view)
	local c = s.views[view]
	if not c then return nil end
	return c.neutral + c.horde + c.alliance, c.neutralAll + c.hordeAll + c.allianceAll
end

-- done, total of a page's professions in a view.
local function countPage(page, view)
	local done, total = 0, 0
	for _, s in ipairs(P.skills or {}) do
		if s.group == page.group then
			local d, t = countOf(s, view)
			done, total = done + (d or 0), total + (t or 0)
		end
	end
	return done, total
end

local function report()
	local view = J.MasterView()
	for _, page in ipairs(PAGES) do
		local done, total = countPage(page, view)
		if total > 0 then
			local sides = {}
			for _, f in ipairs({ "H", "A" }) do
				local d, t = countPage(page, f)
				sides[f] = { done = d, total = t }
			end
			J.ReportProgress(page.key, view, done, total, "Recipes the characters of this view know. A recipe counts while a character knows it: unlearning its profession or deleting the character takes it back. The recipes nobody can learn are not counted.", sides)
		else
			Journal.SetTabProgress(page.key, nil)
		end
	end
end

-- done(ok) once the professions and their counts are here; they are asked for again after markDirty.
local function loadSkills(done)
	if P.skills and not P.dirty then done(true) return end
	if P.waiters then table.insert(P.waiters, done) return end
	P.waiters = { done }
	P.dirty = false
	J.Request("PROF", nil, function (result)
		local ok = result ~= nil
		if ok then
			local skills, byId = {}, {}
			for _, r in ipairs(result.rows) do
				local id = tonumber(r[2]) or 0
				if r[1] == "S" then
					byId[id] = { id = id, group = tonumber(r[3]) or OTHER, value = tonumber(r[4]) or 0, max = tonumber(r[5]) or 0, name = Unescape(tostring(r[6] or "-")), views = {} }
					table.insert(skills, byId[id])
				elseif r[1] == "V" and byId[id] then
					local c = {}
					for i, key in ipairs(COUNTS) do c[key] = tonumber(r[3 + i]) or 0 end
					byId[id].views[tostring(r[3])] = c
				elseif r[1] == "U" then
					P.gone = id
				end
			end
			P.skills, P.lists, P.bySpell, P.producers, P.age = skills, {}, {}, nil, GetTime()
			report()
		else
			P.dirty = true
		end
		local waiters = P.waiters
		P.waiters = nil
		for _, fn in ipairs(waiters) do fn(ok) end
	end)
end

local function pick(text, from)
	local out = {}
	for n in tostring(text or "-"):gmatch("%d+") do
		local v = from[tonumber(n)]
		if v then table.insert(out, v) end
	end
	return out
end

-- done(list, asked) with a profession's recipes (GONE: the ones nobody can learn), or nil when the server didn't answer. asked is what it was asked for, since a page may have moved on.
local function loadList(skill, done)
	if P.lists[skill] then done(P.lists[skill], skill) return end
	if P.listWaiters[skill] then table.insert(P.listWaiters[skill], done) return end
	P.listWaiters[skill] = { done }
	J.Request("PROFL", { tostring(skill) }, function (res)
		local list = res and {} or nil
		local chars, places, me = {}, {}, UnitName("player")
		for _, r in ipairs(res and res.rows or {}) do
			local kind, rec = r[1], nil
			if kind == "C" then
				local name = Unescape(tostring(r[3]))
				table.insert(chars, { guid = tonumber(r[2]) or 0, name = name, class = tonumber(r[4]) or 0, team = tostring(r[5]), value = tonumber(r[6]) or 0, max = tonumber(r[7]) or 0, me = name == me })
			elseif kind == "P" then
				table.insert(places, Unescape(tostring(r[2])))
			elseif kind == "R" then
				rec = {
					skill = skill, spell = tonumber(r[2]) or 0, item = tonumber(r[3]) or 0, count = tonumber(r[4]) or 1,
					learnAt = tonumber(r[5]) or 0, yellow = tonumber(r[6]) or 0, gray = tonumber(r[7]) or 0,
					flags = tonumber(r[8]) or 0, era = tonumber(r[9]) or 0, bits = tonumber(r[10]) or 0,
					reagents = parseReagents(r[11]), faction = tostring(r[12] or "-"), who = pick(r[13], chars), places = pick(r[14], places),
				}
				P.bySpell[rec.spell] = rec
			elseif kind == "O" then
				rec = { skill = skill, spell = 0, item = tonumber(r[2]) or 0, count = 1, learnAt = tonumber(r[3]) or 0, yellow = 0, gray = 0, flags = 0, era = tonumber(r[4]) or 0, bits = tonumber(r[5]) or 0,
					reagents = {}, faction = "-", who = pick(r[6], chars), places = {}, name = Unescape(tostring(r[7] or "-")), poison = true }
			elseif kind == "M" then
				rec = { skill = GONE, of = tonumber(r[3]) or 0, spell = tonumber(r[2]) or 0, item = tonumber(r[4]) or 0, count = 1, learnAt = 0, yellow = 0, gray = 0, flags = 0, era = 0, bits = 0,
					why = tonumber(r[5]) or 1, product = tonumber(r[6]) or 1, reagents = {}, faction = "-", who = pick(r[7], chars), places = {} }
			end
			if rec then table.insert(list, rec) end
		end
		P.lists[skill] = list
		P.producers = nil
		local waiters = P.listWaiters[skill]
		P.listWaiters[skill] = nil
		for _, fn in ipairs(waiters) do fn(list, skill) end
	end)
end

-- The professions this character crafts with: their recipes are what the queue works from.
local function craftSkills()
	local out = {}
	for _, s in ipairs(P.skills or {}) do
		if s.value > 0 and s.id ~= RUNEFORGING then table.insert(out, s) end
	end
	return out
end

-- done() once the recipes of every profession of the character are here.
local function loadOwn(done)
	loadSkills(function (ok)
		if not ok then done() return end
		local mine, i = craftSkills(), 0
		local function nextSkill()
			i = i + 1
			if not mine[i] then done() return end
			loadList(mine[i].id, nextSkill)
		end
		nextSkill()
	end)
end

local function ownLoaded()
	if not P.skills then return false end
	for _, s in ipairs(craftSkills()) do if not P.lists[s.id] then return false end end
	return true
end

local function markDirty()
	P.dirty = true
	J.Fire("TOFU_PROFESSIONS_DIRTY")
end

for _, page in ipairs(PAGES) do
	J.ProvideProgress(page.key, function (fresh)
		if fresh and P.skills and GetTime() - P.age > 5 then P.dirty = true end
		loadSkills(function (ok) if ok then report() end end)
	end)
end

-- The recipe the character crafts an item with: known ones only, the most per craft, then the lowest skill.
local function producers()
	if P.producers then return P.producers end
	local out = {}
	for skill, list in pairs(P.lists) do
		for _, r in ipairs(skill ~= GONE and skill ~= POISONS and list or {}) do
			if r.item > 0 and has(r.flags, RECIPE_KNOWN) then
				local cur = out[r.item]
				if not cur or r.count > cur.count or (r.count == cur.count and r.learnAt < cur.learnAt) then out[r.item] = r end
			end
		end
	end
	P.producers = out
	return out
end

-- Orange, yellow, green, gray, as the tradeskill window colors a recipe for the profession's skill; white for a profession this character doesn't have.
local function difficultyColor(r)
	local s = skillById(r.skill)
	local value = s and s.value or 0
	if value == 0 then return 0.95, 0.95, 0.95 end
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

-- kind S: a recipe's spell; I: an item (a poison).
local function loadSources(kind, id, done)
	local key = kind .. id
	if sourceCache[key] then done(sourceCache[key]) return end
	if not J.Has(J.HELLO_COLLECTIONS) then done({}) return end
	J.Request("W", { kind, tostring(id) }, function (result)
		if result then sourceCache[key] = buildSources(result.rows) end
		done(sourceCache[key] or {})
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
	db.show, db.source, db.view, db.selected = nil, nil, nil, nil -- the choices of the page's older versions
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
	if openerHost and openerHost:IsVisible() and openerSpell and not J.NoticeShown() then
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

-- It draws above the window, so it waits for the Work in Progress notice to close.
J.On("NOTICE_CLOSED", placeOpener)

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
		J.Debounce("tofu-prof-skill", 5.0, markDirty) -- every point gained while crafting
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
-- the pages: Primary, Secondary, and Other

local LISTS = { { key = "recipe", name = "Recipe" }, { key = "source", name = "Source" }, { key = "place", name = "Place" } }

local ROW_ICONS = { [RUNEFORGING] = "Interface\\Icons\\Spell_DeathKnight_FrozenRuneWeapon", [POISONS] = "Interface\\Icons\\Ability_Poisons", [GONE] = "Interface\\Icons\\INV_Misc_Note_02" }

-- Why nobody can learn a recipe, and what it would make (src/JournalTofuProfessions.cpp, MISSING).
local WHY = { "No trainer, item, or quest teaches it.", "The item that teaches it exists, but nothing in the game gives it." }
local PRODUCT = { nil, "What it makes is a name and a picture so far: it does nothing.", "It is mixed up: it points at something else than its name says." }

local function build(panel, page)
	initDb()
	makeOpener()
	db.picked = db.picked or {}
	local withQueue = page.group ~= OTHER
	local state = { skill = db.picked[page.key], queue = false, selected = nil, rows = {}, search = "", shut = {} }

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(560)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	local render, renderRail, renderMiddle, renderList, renderDetail, renderQueue
	local listScroll

	local function view() return J.ViewFor(page.key) end

	-----------------------------------------
	-- left: the professions, and the queue under them

	local left = CreateFrame("Frame", nil, body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, withQueue and QUEUE_BUTTON or 0)
	left:SetWidth(J.RAIL_WIDTH)
	local rail = J.CreateRail(left, function (id)
		local goneAgain = id == GONE and state.skill ~= GONE
		state.skill, state.selected, state.queue = id, nil, false
		db.picked[page.key] = id
		FauxScrollFrame_SetOffset(listScroll, 0)
		render()
		if goneAgain and panel.ShowGoneNotice then panel.ShowGoneNotice() end
	end)

	local queueButton
	if withQueue then
		queueButton = J.CreateButton(body, "Crafting queue", J.RAIL_WIDTH - 4, 26)
		queueButton:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 2, 3)
		queueButton:SetScript("OnClick", function ()
			state.queue = not state.queue
			renderDetail()
		end)
		J.SetTooltip(queueButton, "What this character is set to craft, and the materials still missing. Click again to go back to the recipe.")
	end

	-----------------------------------------
	-- middle: the profession's count, search, and list

	local middle = CreateFrame("Frame", nil, body)
	middle:SetPoint("TOPLEFT", body, "TOPLEFT", J.RAIL_WIDTH + 6, 0)
	middle:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", J.RAIL_WIDTH + 6, 0)
	middle:SetWidth(LIST_WIDTH)

	local title = middle:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", middle, "TOPLEFT", 2, -4)
	local totals = middle:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	totals:SetPoint("TOPRIGHT", middle, "TOPRIGHT", -2, -6)
	totals:SetJustifyH("RIGHT")

	-- Neutral, Horde, and Alliance recipes apart, for a profession that has one side's.
	local bars = {}
	for i = 1, 3 do
		local bar = CreateFrame("StatusBar", nil, middle)
		bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		bar:SetHeight(6)
		local back = bar:CreateTexture(nil, "BACKGROUND")
		back:SetAllPoints(bar)
		back:SetTexture(0.22, 0.2, 0.17, 1)
		bar.name = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bar.name:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 2)
		bar.count = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bar.count:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 2)
		bars[i] = bar
	end

	local tools = CreateFrame("Frame", nil, middle)
	tools:SetHeight(24)
	local searchBox = J.CreateEditBox(tools, 196)
	searchBox:SetPoint("LEFT", tools, "LEFT", 6, 0)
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

	local function listBy() return db.listBy or "recipe" end
	local listButton = J.CreateDropdown(tools, 146, function ()
		local items = {}
		for _, l in ipairs(LISTS) do
			table.insert(items, { text = l.name, checked = listBy() == l.key, func = function ()
				db.listBy = l.key
				FauxScrollFrame_SetOffset(listScroll, 0)
				renderMiddle()
			end })
		end
		return items
	end)
	listButton:SetPoint("RIGHT", tools, "RIGHT", 0, 0)

	local legend = CreateFrame("Frame", nil, middle)
	legend:SetSize(LIST_WIDTH, 16)
	legend:SetPoint("BOTTOMLEFT", middle, "BOTTOMLEFT", 4, 3)
	local function legendMark(text, x, other)
		local tick = legend:CreateTexture(nil, "ARTWORK")
		tick:SetSize(14, 14)
		tick:SetPoint("LEFT", legend, "LEFT", x, 0)
		tick:SetTexture(TICK)
		if other then
			tick:SetDesaturated(true)
			tick:SetVertexColor(1, 0.82, 0)
		end
		local fs = legend:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint("LEFT", tick, "RIGHT", 4, 0)
		fs:SetText(text)
	end
	legendMark("this character knows it", 0)
	legendMark("another of yours does", 170, true)

	local listPane = J.CreateInset(middle)
	listPane:SetPoint("TOPLEFT", tools, "BOTTOMLEFT", 0, -4)
	listPane:SetPoint("BOTTOMRIGHT", middle, "BOTTOMRIGHT", 0, 22)

	local listScrollName = J.UniqueName("TofuProfessionsListScroll")
	listScroll = CreateFrame("ScrollFrame", listScrollName, listPane, "FauxScrollFrameTemplate")
	listScroll:SetPoint("TOPLEFT", listPane, "TOPLEFT", 4, -4)
	listScroll:SetPoint("BOTTOMRIGHT", listPane, "BOTTOMRIGHT", -26, 4)
	J.SkinScrollBar(listScroll, listScrollName)

	local empty = listPane:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("TOP", listPane, "TOP", 0, -60)
	empty:SetWidth(280)

	local listRows = {}
	local function makeListRow(i)
		local b = CreateFrame("Button", nil, listPane)
		b:SetHeight(LIST_ROW)
		b:SetPoint("TOPLEFT", listPane, "TOPLEFT", 6, -6 - (i - 1) * LIST_ROW)
		b:SetPoint("RIGHT", listScroll, "RIGHT", 0, 0)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(16, 16)
		b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
		b.caret = b:CreateTexture(nil, "ARTWORK")
		b.caret:SetSize(J.CARET_SIZE, J.CARET_SIZE)
		b.caret:SetPoint("LEFT", b, "LEFT", 4, 0)
		b.mark = b:CreateTexture(nil, "OVERLAY")
		b.mark:SetSize(14, 14)
		b.mark:SetPoint("RIGHT", b, "RIGHT", -2, 0)
		b.level = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.level:SetPoint("RIGHT", b.mark, "LEFT", -4, 0)
		b.side = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.side:SetPoint("RIGHT", b.level, "LEFT", -6, 0)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.name:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
		b.name:SetPoint("RIGHT", b.side, "LEFT", -4, 0)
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
			if self.head then
				state.shut[self.head] = not state.shut[self.head]
				renderList()
				return
			end
			local r = self.recipe
			if not r then return end
			if IsModifiedClick("CHATLINK") then
				local link = r.spell > 0 and GetSpellLink and GetSpellLink(r.spell) or select(2, GetItemInfo(r.item))
				if link and not ChatEdit_InsertLink(link) then ChatFrame_OpenChat(link) end
				return
			end
			state.selected, state.queue = r, false
			renderList()
			renderDetail()
		end)
		b:SetScript("OnEnter", function (self) if self.recipe then recipeTooltip(self, self.recipe) end end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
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
	-- the recipes nobody can learn have a notice of their own over the list and the recipe

	if page.group == OTHER then
		local host = CreateFrame("Frame", nil, body)
		host:SetPoint("TOPLEFT", middle, "TOPLEFT", 0, 0)
		host:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
		host:EnableMouse(false)
		local notice
		function panel.ShowGoneNotice()
			if not notice then
				notice = J.CreateWorkNotice(host, "These recipes are in the game's files, but nobody can learn them yet, and some are unfinished. They are not counted anywhere. Bringing them back is planned.")
			end
			notice:Show()
		end
		function panel.HideGoneNotice() if notice then notice:Hide() end end
	end

	-----------------------------------------
	-- rendering

	local function passes(r)
		if state.search == "" then return true end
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

	local function sideText(faction)
		local c = VIEW_COLORS[faction]
		return c and string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), faction == "H" and "Horde" or "Alliance") or ""
	end

	-- The professions of the page in this view, then the recipes nobody can learn.
	local function shownSkills()
		local out = {}
		for _, s in ipairs(P.skills or {}) do
			if s.group == page.group and s.views[view()] then table.insert(out, s) end
		end
		return out
	end

	renderRail = function ()
		local tree = {}
		for _, s in ipairs(shownSkills()) do
			local done, total = countOf(s, view())
			local c = s.views[view()]
			table.insert(tree, { id = s.id, name = s.name, icon = ROW_ICONS[s.id] or J.NameIcon(s.name), done = done, total = total, tip = function (tip)
				if c.hordeAll + c.allianceAll > 0 then
					tip:AddLine("Neutral: " .. c.neutral .. " / " .. c.neutralAll, 1, 1, 1)
					if c.hordeAll > 0 then tip:AddLine("Horde: " .. c.horde .. " / " .. c.hordeAll, unpack(VIEW_COLORS.H)) end
					if c.allianceAll > 0 then tip:AddLine("Alliance: " .. c.alliance .. " / " .. c.allianceAll, unpack(VIEW_COLORS.A)) end
				end
				if s.value > 0 and s.max > 1 then tip:AddLine("This character's skill: " .. s.value .. " / " .. s.max, 0.8, 0.8, 0.8) end
			end })
		end
		if page.group == OTHER and P.gone > 0 then
			table.insert(tree, { id = GONE, name = "Unobtainable", icon = ROW_ICONS[GONE], tip = P.gone .. " recipes that nobody can learn yet. Not counted in any total." })
		end
		rail:Set(tree, state.skill)
		if queueButton then
			local n = queueSize()
			queueButton:SetText(n == 0 and "Crafting queue: empty" or ("Crafting queue: " .. n .. (n == 1 and " entry" or " entries")))
		end
	end

	-- The rows of the list: the recipes that pass, in one list or under headings that fold.
	local function buildRows(list)
		local v, shown, rows = view(), J.FilterTest(page.key), {}
		local by = state.skill == GONE and "profession" or listBy()
		local groups, order = {}, {}
		local function add(key, rank, r, color)
			local g = groups[key]
			if not g then
				g = { key = key, rank = rank, color = color, done = 0, list = {} }
				groups[key] = g
				table.insert(order, g)
			end
			table.insert(g.list, r)
			if knownIn(r, v) then g.done = g.done + 1 end
		end
		for _, r in ipairs(list) do
			if passes(r) and (by == "profession" or (inView(r, v) and shown(r, v))) then
				if by == "recipe" then
					table.insert(rows, r)
				elseif by == "profession" then
					local s = skillById(r.of)
					add(s and s.name or "Other", 1, r)
				elseif by == "source" then
					local any = false
					for i, src in ipairs(SOURCES) do if src.test(r) then any = true add(src.name, i, r, src.color) end end
					if not any then add(OTHER_SOURCE, 99, r) end
				else
					for _, place in ipairs(r.places) do add(place, place == "Trainers" and 1 or 2, r) end
					if #r.places == 0 then
						if has(r.flags, RECIPE_AUTO) then add("Learned with the skill", 97, r) elseif has(r.flags, RECIPE_DISCOVERY) then add("Discovered by crafting", 98, r) else add("No place known", 99, r) end
					end
				end
			end
		end
		table.sort(order, function (a, b)
			if a.rank ~= b.rank then return a.rank < b.rank end
			return a.key < b.key
		end)
		for _, g in ipairs(order) do
			table.insert(rows, { head = by .. ":" .. g.key, name = g.key, done = g.done, total = #g.list, plain = by == "profession", color = g.color })
			if not state.shut[by .. ":" .. g.key] then for _, r in ipairs(g.list) do table.insert(rows, r) end end
		end
		return rows
	end

	local function drawHead(b, h)
		b.recipe, b.head = nil, h.head
		b.icon:Hide()
		b.mark:Hide()
		b.selectedBg:Hide()
		b.caret:Show()
		J.SetCaret(b.caret, not state.shut[h.head])
		b.name:SetText(h.name)
		b.name:SetTextColor(unpack(h.color or { 1, 0.82, 0 }))
		b.side:SetText("")
		b.level:SetText(h.plain and tostring(h.total) or (h.done .. " / " .. h.total))
	end

	local function drawRecipe(b, r, v)
		b.recipe, b.head = r, nil
		b.caret:Hide()
		b.icon:Show()
		b.icon:SetTexture(recipeIcon(r))
		b.name:SetText(recipeName(r))
		b.side:SetText(v == "E" and sideText(r.faction) or "")
		b.level:SetText(r.learnAt > 0 and tostring(r.learnAt) or "")
		setShown(b.selectedBg, state.selected == r and not state.queue)
		local known, mine = knownIn(r, v), knownIn(r, "C")
		if not known and has(r.flags, RECIPE_LOCKED) then
			b.name:SetTextColor(0.45, 0.45, 0.45)
			b.icon:SetDesaturated(true)
			b.icon:SetAlpha(0.5)
			b.mark:SetTexture(LOCK)
			b.mark:SetTexCoord(0, 0.71875, 0, 0.875)
			b.mark:SetVertexColor(1, 1, 1)
			b.mark:Show()
			return
		end
		b.icon:SetDesaturated(false)
		b.icon:SetAlpha(known and 1 or 0.75)
		local cr, cg, cb = difficultyColor(r)
		local dim = known and 1 or 0.65
		b.name:SetTextColor(cr * dim, cg * dim, cb * dim)
		b.mark:SetTexture(TICK)
		b.mark:SetTexCoord(0, 1, 0, 1)
		b.mark:SetVertexColor(1, 1, 1)
		if not mine then b.mark:SetVertexColor(1, 0.82, 0) end
		b.mark:SetDesaturated(not mine)
		setShown(b.mark, known)
	end

	renderList = function ()
		if not P.skills then return end
		local list = state.skill and P.lists[state.skill]
		state.rows = buildRows(list or {})
		local offset = FauxScrollFrame_GetOffset(listScroll)
		local count = J.FitRows(listRows, listPane, LIST_ROW, makeListRow, renderList)
		offset = math.max(0, math.min(offset, #state.rows - count))
		local v = view()
		for i = 1, count do
			local b, r = listRows[i], state.rows[offset + i]
			setShown(b, r ~= nil)
			if not r then b.recipe, b.head = nil, nil elseif r.head then drawHead(b, r) else drawRecipe(b, r, v) end
		end
		FauxScrollFrame_Update(listScroll, #state.rows, count, LIST_ROW)
		if not state.skill then
			empty:SetText("This character has none of these. Pick another view at the top left to see your other characters.")
		elseif not list then
			empty:SetText(state.failed and "The recipes couldn't be loaded. Try again in a moment." or "Loading...")
		else
			empty:SetText(#list > 0 and "Nothing here matches the search or filters." or "No recipes.")
		end
		setShown(empty, #state.rows == 0)
	end
	listScroll:SetScript("OnVerticalScroll", function (self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, LIST_ROW, renderList)
	end)

	renderMiddle = function ()
		local s, v = skillById(state.skill or -1), view()
		local c = s and s.views[v]
		local shown = {}
		if state.skill == GONE then
			title:SetText("Unobtainable")
			totals:SetText(P.gone .. " recipes, not counted")
		elseif c then
			local done, total = countOf(s, v)
			title:SetText(s.name)
			totals:SetText(done .. " of " .. total .. (s.id == POISONS and " usable" or " known"))
			if c.hordeAll + c.allianceAll > 0 then
				table.insert(shown, { "Neutral", c.neutral, c.neutralAll, { 1, 1, 1 }, { 0.18, 0.66, 0.29 } })
				if c.hordeAll > 0 then table.insert(shown, { "Horde", c.horde, c.hordeAll, VIEW_COLORS.H, { 0.75, 0.22, 0.17 } }) end
				if c.allianceAll > 0 then table.insert(shown, { "Alliance", c.alliance, c.allianceAll, VIEW_COLORS.A, { 0.25, 0.5, 0.84 } }) end
			end
		else
			title:SetText("")
			totals:SetText("")
		end
		for i, bar in ipairs(bars) do
			local d = shown[i]
			setShown(bar, d ~= nil)
			if d then
				local width = (LIST_WIDTH - 4 - 10 * (#shown - 1)) / #shown
				bar:ClearAllPoints()
				bar:SetPoint("TOPLEFT", middle, "TOPLEFT", 2 + (i - 1) * (width + 10), -44)
				bar:SetWidth(width)
				bar:SetMinMaxValues(0, math.max(1, d[3]))
				bar:SetValue(d[2])
				bar:SetStatusBarColor(unpack(d[5]))
				bar.name:SetText(d[1])
				bar.name:SetTextColor(unpack(d[4]))
				bar.count:SetText(d[2] .. " / " .. d[3])
			end
		end
		tools:ClearAllPoints()
		tools:SetPoint("TOPLEFT", middle, "TOPLEFT", 0, #shown > 0 and -56 or -26)
		tools:SetPoint("RIGHT", middle, "RIGHT", 0, 0)
		for _, l in ipairs(LISTS) do if l.key == listBy() then listButton:SetText("List by: " .. l.name) end end
		setShown(listButton, state.skill ~= GONE)
		setShown(legend, state.skill ~= GONE and v ~= "C")
		renderList()
	end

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
		local r = state.selected
		local crafts = r and r.skill ~= GONE and not r.poison and r.item > 0
		setShown(countBox, not state.queue and crafts and true or false)
		setShown(addButton, not state.queue and crafts and true or false)
		setShown(craftButton, state.queue)
		setShown(clearButton, state.queue)
		if state.queue then
			renderQueue()
			return
		end
		local s = skillById(state.skill or -1)
		setOpenFor(s and s.value > 0 and OPEN_SPELL[s.id] and s.id or nil)
		if not r then
			addLine("Pick a recipe to see who knows it, what it needs, and where it comes from.", { font = GameFontDisable })
			area:SetContentHeight(-y)
			return
		end
		local v = view()
		local gone = r.skill == GONE
		local known, mine, locked = knownIn(r, v), knownIn(r, "C"), has(r.flags, RECIPE_LOCKED)
		local cr, cg, cb = difficultyColor(r)
		local head = addLine(recipeName(r), { font = GameFontNormalLarge, icon = recipeIcon(r), gap = 6 })
		if not locked then head.text:SetTextColor(cr, cg, cb) end
		head:SetScript("OnEnter", function (self) recipeTooltip(self, r) end)
		head:SetScript("OnLeave", function () GameTooltip:Hide() end)

		if gone then
			local of = skillById(r.of)
			addLine("|cffb9b2a6Unobtainable|r" .. (of and ("   " .. of.name) or ""), { gap = 6 })
			addLine(WHY[r.why] or WHY[1])
			if PRODUCT[r.product] then addLine(PRODUCT[r.product]) end
			addLine("Not counted in any total. It joins its profession's list once the game has a way to learn it.", { gap = 8, font = GameFontDisableSmall })
		else
			local stateText
			if known then
				stateText = r.poison and "|cff66ff66Usable|r" or "|cff66ff66Known|r"
			elseif locked then
				stateText = "|cffff5555Locked: " .. eraName(r.era) .. ". Your progression has not reached this yet.|r"
			else
				stateText = r.poison and "|cffffd200Not usable yet|r" or "|cffffd200Not known|r"
			end
			addLine(stateText .. (VIEW_COLORS[r.faction] and ("   " .. sideText(r.faction) .. " only") or ""))
			local skillText = r.poison and ("Rogues of level " .. r.learnAt) or r.skill == RUNEFORGING and "Death Knights only" or ("Learn at " .. r.learnAt)
			if r.gray > 0 then
				skillText = skillText .. "   |cffff8040" .. math.min(r.learnAt, r.yellow) .. "|r |cffffff00" .. r.yellow .. "|r |cff40c040" .. math.floor((r.yellow + r.gray) / 2) .. "|r |cff808080" .. r.gray .. "|r"
			end
			addLine(skillText, { gap = 8 })
		end
		local who = knownBy(r, v)
		if not gone or #who > 0 then
			addLine(r.poison and "Usable by" or "Known by", { font = GameFontNormal })
			for _, c in ipairs(who) do
				local note = r.poison and ("level " .. c.value) or (c.value > 0 and s) and (s.name .. " " .. c.value) or ""
				if c.me then note = "this character" .. (note ~= "" and (", " .. note) or "") end
				addLine(classColored(c.name, c.class) .. (note ~= "" and ("  |cffc0c0c0" .. note .. "|r") or ""), { indent = 6 })
			end
			if #who == 0 then addLine("Nobody in this view.", { indent = 6, font = GameFontDisableSmall }) end
			y = y - 6
		end
		if r.poison then
			addLine("Bought ready-made: rogues learn no poison recipes any more.", { gap = 8, font = GameFontDisableSmall })
		elseif r.item > 0 then
			local name = GetItemInfo(r.item)
			if not name then J.QueryItem(r.item) end
			local f = addLine((gone and "Would make: " or "Makes: ") .. (name or ("item " .. r.item)) .. (r.count > 1 and (" x" .. r.count) or ""), { icon = J.ItemIcon(r.item), gap = 8 })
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
		if gone then
			area:SetContentHeight(-y)
			return
		end
		addLine("Where it comes from", { font = GameFontNormal })
		if has(r.flags, RECIPE_AUTO) then addLine("Learned on its own with the profession's skill.", { indent = 6 }) end
		if has(r.flags, RECIPE_DISCOVERY) then addLine("Discovery: a chance to learn it when you craft other recipes of this profession.", { indent = 6 }) end
		local here = y
		local sourceLine = addLine("Loading...", { indent = 6, font = GameFontDisableSmall })
		area:SetContentHeight(-y)

		J.SetEnabled(addButton, mine and r.item > 0)
		addButton:SetScript("OnClick", function ()
			local n = math.max(1, tonumber(countBox:GetText()) or 1)
			loadOwn(function ()
				addToQueue(P.bySpell[r.spell] or r, n)
				queueChanged()
				J.Print("added " .. n .. " x " .. recipeName(r) .. " to the crafting queue.")
			end)
		end)

		local kind, id = r.poison and "I" or "S", r.poison and r.item or r.spell
		loadSources(kind, id, function (list)
			if state.selected ~= r or state.queue then return end
			sourceLine:Hide()
			y = here
			if #list == 0 and not has(r.flags, RECIPE_AUTO) and not has(r.flags, RECIPE_DISCOVERY) then
				addLine("No source found on this server.", { indent = 6, font = GameFontDisableSmall })
			end
			for _, src in ipairs(list) do
				local stitle, sdetail, sicon = J.DescribeSource(src)
				local f = addLine(stitle or "?", { indent = 6, icon = sicon, sub = sdetail })
				if src.kind ~= "+" and src.kind ~= "N" and src.kind ~= "R" then
					f:SetScript("OnClick", function ()
						J.Request("M", { "S", kind, tostring(id), tostring(src.index) }, function (result, err)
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
		if not ownLoaded() then
			addLine("Loading...", { font = GameFontDisable })
			area:SetContentHeight(-y)
			J.SetEnabled(craftButton, false)
			loadOwn(function () if ownLoaded() and state.queue and panel:IsVisible() then renderDetail() end end)
			return
		end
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
							local of = skillById(r.skill)
							if of and of.group ~= page.group then return end
							state.queue, state.skill, state.selected = false, r.skill, r
							db.picked[page.key] = r.skill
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

	-- The recipes of the profession picked, asked for when they are not here.
	local function needList()
		local skill = state.skill
		if not skill or P.lists[skill] then return end
		state.failed = false
		loadList(skill, function (list, asked)
			if asked ~= state.skill or not panel:IsVisible() then return end
			state.failed = not list
			local was = state.selected
			state.selected = nil
			if was and list then
				for _, r in ipairs(list) do
					if r.spell == was.spell and r.item == was.item and r.learnAt == was.learnAt then state.selected = r end
				end
			end
			renderList()
			renderDetail()
		end)
	end

	-- The profession picked before, else the first one this character has, else the first.
	local function choose()
		local list = shownSkills()
		if state.skill == GONE and page.group == OTHER and P.gone > 0 then return end
		local own, first
		for _, s in ipairs(list) do
			if s.id == state.skill then return end
			first = first or s.id
			if s.value > 0 then own = own or s.id end
		end
		state.skill, state.selected = own or first or (page.group == OTHER and P.gone > 0 and GONE) or nil, nil
		if state.skill == GONE then panel.ShowGoneNotice() end
	end

	local function draw()
		status:Hide()
		body:Show()
		report()
		choose()
		renderRail()
		renderMiddle()
		renderDetail()
		needList()
		if panel.HideGoneNotice and state.skill ~= GONE then panel.HideGoneNotice() end
	end

	render = function ()
		if not J.serverReady then
			body:Hide()
			status:SetText(J.noServer and "The journal's server part isn't answering." or "Loading...")
			status:Show()
			return
		end
		if P.skills and not P.dirty then draw() return end
		if P.skills then
			draw()
		else
			body:Hide()
			status:SetText("Loading professions...")
			status:Show()
		end
		loadSkills(function (ok)
			if not panel:IsVisible() then return end
			if ok then draw() elseif not P.skills then status:SetText("The professions couldn't be loaded. Try again in a moment.") end
		end)
	end

	panel.Render = render
	panel.Opened = function ()
		if P.skills and GetTime() - P.age > 5 then P.dirty = true end
		-- The notice of the recipes nobody can learn belongs to a click on their row, not to opening the page.
		if state.skill == GONE and #shownSkills() > 0 then state.skill = nil end
		state.queue = false
		render()
	end

	J.On("READY", function () if panel:IsVisible() then render() end end)
	J.On("MASTER_VIEW", function ()
		if not panel:IsVisible() or not P.skills then return end
		FauxScrollFrame_SetOffset(listScroll, 0)
		state.selected = nil
		draw()
	end)
	J.On("FILTER_CHANGED", function (scope)
		if scope ~= page.key or not panel:IsVisible() or not P.skills then return end
		FauxScrollFrame_SetOffset(listScroll, 0)
		renderList()
	end)
	J.On("TOFU_PROFESSIONS_QUEUE", function () if panel:IsVisible() and P.skills then renderRail() renderDetail() end end)
	J.On("TOFU_PROFESSIONS_DIRTY", function () if panel:IsVisible() then render() end end)
	J.On("BAGS", function () if panel:IsVisible() and P.skills and not P.dirty then renderDetail() end end)
	panel:HookScript("OnHide", function () if not InCombatLockdown() and opener then opener:Hide() end end)
end

-- The sub-tabs of Professions beside the first, which TofuTabs.lua has.
do
	local rank = J.TAB_GROUP.professions.rank
	J.TOFU_TABS.professions.name = "Primary"
	for i, tab in ipairs({ { "profsecondary", "Secondary" }, { "profother", "Other" }, { CATALOG, "Catalog" } }) do
		J.TOFU_TABS[tab[1]] = { name = tab[2], order = 70 + i, prefixes = {}, file = "TofuProfessions.lua" }
		J.TAB_GROUP[tab[1]] = { top = "professions", rank = rank + i }
	end
end

for _, page in ipairs(PAGES) do
	Journal.TofuTab(page.key, {
		enabled = true,
		icon = page.icon,
		build = function (panel) build(panel, page) end,
		onShow = function (p) if p.Opened then p.Opened() end end,
	})
end

Journal.TofuTab(CATALOG, {
	enabled = true,
	icon = "Interface\\Icons\\INV_Crate_04",
	build = function (panel)
		local inset = J.CreateInset(panel)
		inset:SetAllPoints(panel)
		local name = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
		name:SetPoint("CENTER", inset, "CENTER", 0, 30)
		name:SetText("Catalog")
		local text = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		text:SetPoint("TOP", name, "BOTTOM", 0, -10)
		text:SetWidth(460)
		text:SetText("Coming soon: a trophy room for trade goods.")
	end,
})
