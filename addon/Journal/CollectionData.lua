-- Collections data: the server's catalog of mounts, pets, toys and (Tofu) consumables and tabards
-- and shirts, where each comes from, and which ones this character has. The catalog is kept across
-- sessions until the server's data stamp changes; sources for the session. Mounts and pets the
-- character knows come from the client (GetCompanionInfo); where the account's toys are, and the
-- consumables this character has used, from the server. Tofu (C8): toys and tabards and shirts are
-- collected while their item sits in its trophy slot (the account's, JournalTofuCollectTrophy.cpp).

local J = Journal

local Unescape = J.Unescape

J.KINDS = {
	mounts = { letter = "M", companion = "MOUNT", name = "Mounts", noun = "mount" },
	pets = { letter = "P", companion = "CRITTER", name = "Pets", noun = "pet" },
	-- held (Tofu): the server says where the account holds one (J.ToyState).
	toys = { letter = "T", name = "Toys", noun = "toy", item = true, trophy = true, held = true },
	-- Tofu: food, drink, potions, elixirs, flasks, scrolls and bandages, collected once used.
	consumables = { letter = "K", name = "Consumables", noun = "consumable", item = true, consumable = true,
		have = "Consumed", missing = "Not consumed" },
	-- Tofu (C8): every tabard and shirt some source gives, collected in its trophy slot.
	appearance = { letter = "A", name = "Tabards and Shirts", noun = "tabard or shirt", item = true, trophy = true },
	-- Tofu (C15): gear worn for an odd effect or its look, and the consumables taken for theirs (used up: collected once used). Then what fishing gives besides supper.
	curiosities = { letter = "U", name = "Curiosities", noun = "curiosity", item = true, trophy = true, held = true },
	fish = { letter = "F", name = "Trophy Fish", noun = "fishing trophy", item = true, trophy = true, held = true },
}

-- Catalog row flags (EntryFlags in JournalCollections.cpp).
J.ENTRY = { ALLIANCE = 0x01, HORDE = 0x02, FLYING = 0x04, CLASS = 0x08, UNOBTAINABLE = 0x10, SCALING = 0x20, USED = 0x40 }

-- Source bits (SourceBits), with the names the Filter menu shows.
J.SOURCE = {
	{ bit = 0x001, name = "Vendor" },
	{ bit = 0x002, name = "Drop" },
	{ bit = 0x004, name = "Quest" },
	{ bit = 0x008, name = "Achievement" },
	{ bit = 0x010, name = "Profession" },
	{ bit = 0x020, name = "Trainer" },
	{ bit = 0x040, name = "Container" },
	{ bit = 0x080, name = "Fishing" },
	{ bit = 0x100, name = "World Event" },
	{ bit = 0x400, name = "Coin Shop" },
	{ bit = 0x800, name = "Black Market" },
	{ bit = 0x1000, name = "Guild Vendor" },
	{ bit = 0x200, name = "Other" },
}

-- mod-boss-coins' coin (Tarnished Undermine Real): what the launcher's shop takes.
J.BOSS_COIN = 90410

local band = bit.band

-----------------------------------------
-- the catalog

local catalogs = {}
local inflight = {}

-- An entry is also a core entry (Widgets.lua, Account-wide display): faction, classMask (0 unless the row is limited to classes), and era.
local function buildCatalog(rows)
	local list, byId, sourceBits = {}, {}, {}
	for _, r in ipairs(rows) do
		local e = { id = r[1], creature = r[2], item = r[3], quality = r[4] or 1, flags = r[5] or 0, classMask = r[6] or 0,
			sources = r[7] or 0, reqState = r[8] or 0, category = r[9] }
		local a, h = band(e.flags, J.ENTRY.ALLIANCE) ~= 0, band(e.flags, J.ENTRY.HORDE) ~= 0
		e.faction = a and not h and "A" or h and not a and "H" or nil
		if band(e.flags, J.ENTRY.CLASS) == 0 then e.classMask = 0 end
		e.era = e.reqState
		for _, src in ipairs(J.SOURCE) do if band(e.sources, src.bit) ~= 0 then sourceBits[src.bit] = true end end
		table.insert(list, e)
		byId[e.id] = e
	end
	return { list = list, byId = byId, sourceBits = sourceBits }
end

-- Calls done(catalog) with { list = { entry, ... }, byId = { [id] = entry } }, or nil.
function J.LoadCatalog(kind, done)
	if catalogs[kind] then done(catalogs[kind]) return end
	local cache = J.Cache()
	cache.collections = cache.collections or {}
	if cache.collections[kind] then
		catalogs[kind] = buildCatalog(cache.collections[kind])
		done(catalogs[kind])
		return
	end
	if inflight[kind] then table.insert(inflight[kind], done) return end
	inflight[kind] = { done }
	J.Request("C", { J.KINDS[kind].letter }, function (result)
		local waiting = inflight[kind] or {}
		inflight[kind] = nil
		if result then
			-- Kept as the server's rows: a SavedVariable of plain arrays.
			J.Cache().collections = J.Cache().collections or {}
			J.Cache().collections[kind] = result.rows
			catalogs[kind] = buildCatalog(result.rows)
		end
		for _, fn in ipairs(waiting) do fn(catalogs[kind]) end
	end)
end

J.On("CACHE_RESET", function () catalogs = {} end)

-----------------------------------------
-- names and icons: mounts and pets from their spell, toys from their item

function J.EntryName(kind, e)
	if J.KINDS[kind] and J.KINDS[kind].item then
		local name = GetItemInfo(e.id)
		if not name then J.QueryItem(e.id) end
		return name
	end
	return (GetSpellInfo(e.id))
end

function J.EntryIcon(kind, e)
	if J.KINDS[kind] and J.KINDS[kind].item then return J.ItemIcon(e.id) end
	local _, _, icon = GetSpellInfo(e.id)
	return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-----------------------------------------
-- what this character has

local owned = { mounts = {}, pets = {}, toys = {}, consumables = {} } -- toys: of every held kind
-- Tofu (C15): the used-up curiosities one of the account's characters has used, by item.
local usedUp = {}
-- Tofu (C8): the account's trophy slots, item -> { by = name, byGuid = guid, at = unix time, mine = put in by this character }.
local trophies = {}
-- Tofu: the character holding a toy this one doesn't (state 2 below).
local toyOwners = {}
local ownedToysAt = nil
-- Dates what is owned (below, with the Newest / Oldest sort).
local stampOwned

-- Mounts and pets: spell -> companion index (and creature), read from the client.
local function readCompanions()
	for kind, info in pairs(J.KINDS) do
		if info.companion and GetNumCompanions then
			local have = {}
			for i = 1, GetNumCompanions(info.companion) do
				local creature, _, spell, _, active = GetCompanionInfo(info.companion, i)
				if spell then have[spell] = { index = i, active = active and true or false, creature = creature } end
			end
			owned[kind] = have
		end
	end
end

function J.Owned(kind, e)
	if J.KINDS[kind] and J.KINDS[kind].trophy then return trophies[e.id] ~= nil or usedUp[e.id] == true end
	return owned[kind][e.id] ~= nil
end

-- Tofu (C15): an entry collected by using it up; it has no trophy slot.
function J.UsedUpKind(e)
	return band(e.flags or 0, J.ENTRY.USED) ~= 0
end

function J.Companion(kind, e)
	return owned[kind][e.id]
end

-- The companion as the client lists it right now: its index and whether it's out. The client
-- renumbers the list without warning (a creature name arriving re-sorts it), so a summon
-- takes this, not the index read earlier, and the stored one is refreshed on the way.
function J.CompanionNow(kind, e)
	local info = J.KINDS[kind]
	if not (info and info.companion and GetNumCompanions) then return J.Companion(kind, e) end
	for i = 1, GetNumCompanions(info.companion) do
		local creature, _, spell, _, active = GetCompanionInfo(info.companion, i)
		if spell == e.id then
			local c = { index = i, active = active and true or false, creature = creature }
			owned[kind][e.id] = c
			return c
		end
	end
	owned[kind][e.id] = nil
	return nil
end

-- A toy in the bags (or worn) can be used; one only in the bank, on another character or used up
-- is collected but can't.
function J.ToyInBags(e)
	return owned.toys[e.id] == 1
end

-- Tofu: how a toy is held: 1 in the bags, 0 in the bank, 2 on another of the account's characters
-- (and which), 3 used before and held by none now; nil when not collected.
function J.ToyState(e)
	return owned.toys[e.id], toyOwners[e.id]
end

-- Tofu: an item kind's entry can be used from the bags right now (a toy held here, a consumable
-- carried).
function J.ItemInBags(kind, e)
	if J.KINDS[kind].held and not J.UsedUpKind(e) then return J.ToyInBags(e) end
	return (GetItemCount and GetItemCount(e.id) or 0) > 0
end

-----------------------------------------
-- Tofu (C8): trophy slots

-- The entry's trophy (who put it in, when), or nil while its slot is empty.
function J.Trophy(e)
	return trophies[e.id]
end

-- The active challenges that stop this character taking items out ("" when none), from the last list.
J.trophyChallenges = ""

local trophiesAt = nil
-- Asks the server for the account's slots, at most every few seconds unless forced.
function J.RefreshTrophies(done, force)
	if not J.Has(J.HELLO_COLLECTIONS) then if done then done() end return end
	if not force and trophiesAt and GetTime() - trophiesAt < 3 then if done then done() end return end
	trophiesAt = GetTime()
	J.Request("TRPL", nil, function (result)
		if result then
			local list = {}
			-- "<item>,<depositor guid>,<name>,<time>,<mine>"; meta: rows, challenge active, challenges
			for _, r in ipairs(result.rows) do
				local item = tonumber(r[1])
				if item then
					list[item] = { byGuid = tonumber(r[2]), by = Unescape(tostring(r[3] or "")), at = tonumber(r[4]) or 0, mine = tonumber(r[5]) == 1 }
				end
			end
			trophies = list
			J.trophyChallenges = tonumber(result.meta[2]) == 1 and Unescape(result.meta[3] or "") or ""
			for kind, info in pairs(J.KINDS) do if info.trophy then J.Fire("COLLECTION_OWNED", kind) end end
		end
		if done then done() end
	end)
end

-- Where the item on the cursor was picked up from: { where, bag, slot } for the server
-- (JournalTofuCollectTrophy.cpp, TRPD), or { guild = true, tab, slot } for the guild bank.
local cursorFrom
local function pickedUp(from)
	cursorFrom = from
end
if hooksecurefunc then
	hooksecurefunc("PickupContainerItem", function (bag, slot)
		if bag == -1 then pickedUp({ "K", 0, slot })
		elseif bag and bag >= 5 then pickedUp({ "N", bag, slot })
		elseif bag and bag >= 0 then pickedUp({ "P", bag, slot })
		else pickedUp(nil) end
	end)
	hooksecurefunc("PickupInventoryItem", function (slot)
		-- Inventory slots 1 to 19 are worn; above that the client numbers bags and the bank.
		if slot and slot >= 1 and slot <= 19 then pickedUp({ "E", 0, slot }) else pickedUp(nil) end
	end)
	if PickupGuildBankItem then
		hooksecurefunc("PickupGuildBankItem", function (tab, slot) pickedUp({ guild = true, tab = tab, slot = slot }) end)
	end
end

-- The item on the cursor, if any: its id.
function J.CursorItem()
	local what, id = GetCursorInfo()
	if what == "item" then return tonumber(id) end
	return nil
end

-- A bag slot (client numbering) holding the item, or nil.
function J.FindInBags(item)
	for bag = 0, NUM_BAG_SLOTS do
		for slot = 1, GetContainerNumSlots(bag) do
			local link = GetContainerItemLink(bag, slot)
			if link and tonumber(link:match("item:(%d+)")) == item then return bag, slot end
		end
	end
	return nil
end

local function sendDeposit(item, from, done)
	J.Request("TRPD", { tostring(item), from[1], tostring(from[2]), tostring(from[3]) }, function (result, err)
		local ok = result and result.meta[2] == "ok"
		local message = result and Unescape(result.meta[3] or "") or nil
		if not ok then
			UIErrorsFrame:AddMessage(message and message ~= "" and message or ("Couldn't put it in" .. (err and (" (" .. err .. ")") or "") .. "."), 1, 0.1, 0.1)
		else
			PlaySound("igBackPackCoinSelect")
		end
		J.RefreshTrophies(function () if done then done(ok) end end, true)
		J.Fire("BAGS")
	end)
end

-- Puts the item on the cursor in the entry's slot. A challenge character is asked first.
function J.TrophyDeposit(kind, e, confirmed)
	local item = J.CursorItem()
	if not item then return end
	if item ~= e.id then
		UIErrorsFrame:AddMessage("That slot only takes " .. (J.EntryName(kind, e) or "its own item") .. ".", 1, 0.1, 0.1)
		ClearCursor()
		return
	end
	if J.UsedUpKind(e) then
		UIErrorsFrame:AddMessage("Use it to collect it. It has no trophy slot.", 1, 0.1, 0.1)
		ClearCursor()
		return
	end
	if trophies[e.id] then
		UIErrorsFrame:AddMessage("Its slot already holds one.", 1, 0.1, 0.1)
		ClearCursor()
		return
	end
	local from = cursorFrom
	if not from then
		UIErrorsFrame:AddMessage("Drag it from your bags, bank, character or guild bank.", 1, 0.1, 0.1)
		ClearCursor()
		return
	end
	if J.trophyChallenges ~= "" and not confirmed then
		ClearCursor()
		StaticPopup_Show("JOURNAL_TROPHY_CHALLENGE", J.trophyChallenges, nil, { kind = kind, e = e, from = from })
		return
	end
	ClearCursor()
	J.TrophyDepositFrom(e, from)
end

-- After the challenge question, or straight from the drop: from the place the item was picked up.
function J.TrophyDepositFrom(e, from)
	if not from.guild then
		sendDeposit(e.id, from)
		return
	end
	-- The guild bank: the stock withdrawal into the bags first (rank permissions, daily limits and
	-- the guild bank log apply), then from the bags.
	if not AutoStoreGuildBankItem or not (GuildBankFrame and GuildBankFrame:IsShown()) then
		UIErrorsFrame:AddMessage("Open the guild bank first.", 1, 0.1, 0.1)
		return
	end
	AutoStoreGuildBankItem(from.tab, from.slot)
	local tries = 0
	local function look()
		tries = tries + 1
		local bag, slot = J.FindInBags(e.id)
		if bag then
			sendDeposit(e.id, { "P", bag, slot })
		elseif tries < 10 then
			J.After(0.5, look)
		else
			UIErrorsFrame:AddMessage("It didn't come out of the guild bank (permissions, today's limit, or full bags).", 1, 0.1, 0.1)
		end
	end
	J.After(0.5, look)
end

-- Takes the entry's item out of its slot into this character's bags.
function J.TrophyWithdraw(kind, e)
	if not trophies[e.id] then return end
	J.Request("TRPW", { tostring(e.id) }, function (result, err)
		local ok = result and result.meta[2] == "ok"
		local message = result and Unescape(result.meta[3] or "") or nil
		if not ok then
			UIErrorsFrame:AddMessage(message and message ~= "" and message or ("Couldn't take it out" .. (err and (" (" .. err .. ")") or "") .. "."), 1, 0.1, 0.1)
		else
			PlaySound("igBackPackCoinSelect")
		end
		J.RefreshTrophies(nil, true)
		J.Fire("BAGS")
	end)
end

StaticPopupDialogs["JOURNAL_TROPHY_CHALLENGE"] = {
	text = "You're on a challenge (%s). Items you put in can't be taken out by this character until it finishes the challenge. Put it in anyway?",
	button1 = YES or "Yes",
	button2 = NO or "No",
	OnAccept = function (self, data)
		if data then J.TrophyDepositFrom(data.e, data.from) end
	end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

-- Asks the server which toys the account holds or has used, and which consumables this character
-- has used, at most every few seconds.
function J.RefreshToys(done)
	if not J.Has(J.HELLO_COLLECTIONS) then if done then done() end return end
	if ownedToysAt and GetTime() - ownedToysAt < 3 then if done then done() end return end
	ownedToysAt = GetTime()
	J.Request("O", nil, function (result)
		if result then
			local have, used, owners, gone = {}, {}, {}, {}
			-- "<item>,<state>[,<character>]" (HandleOwnedToys in JournalCollections.cpp); a server
			-- without the second field only counted the bags and bank.
			for _, r in ipairs(result.rows) do
				local state = r[2] == nil and 1 or r[2]
				if state == 4 then
					used[r[1]] = true
				elseif state == 5 then
					gone[r[1]] = true
				else
					have[r[1]] = state
					if state == 2 and r[3] then owners[r[1]] = Unescape(tostring(r[3])) end
				end
			end
			owned.toys, owned.consumables, toyOwners, usedUp = have, used, owners, gone
			stampOwned("toys")
			stampOwned("consumables")
			for kind, info in pairs(J.KINDS) do if info.held or info.consumable then J.Fire("COLLECTION_OWNED", kind) end end
		end
		if done then done() end
	end)
end

-----------------------------------------
-- when each one was first had, for the Newest / Oldest sort

-- Neither the client nor the server keeps a date (accountwide_mounts is account and spell, a toy is
-- an item in the bags), so the journal notes the first time it sees each one: os time, or 0 for
-- one that was there before it kept count. Mounts and pets are the account's (the realm shares
-- them), so per realm in JournalDB; toys sit in one character's bags, so per character.
local function stamps(kind)
	local root
	if J.KINDS[kind] and J.KINDS[kind].item then
		JournalCharDB.acquired = JournalCharDB.acquired or {}
		root = JournalCharDB.acquired
	else
		JournalDB.acquired = JournalDB.acquired or {}
		local realm = GetRealmName() or "?"
		JournalDB.acquired[realm] = JournalDB.acquired[realm] or {}
		root = JournalDB.acquired[realm]
	end
	local s = root[kind]
	if not s then
		s = { at = {}, characters = {} }
		root[kind] = s
	end
	return s
end

-- The first-acquired time of one this character has, or nil when the journal hasn't noted it yet.
-- Tofu (C8): for a trophy kind, when its item was put in its slot.
function J.AcquiredAt(kind, e)
	if J.KINDS[kind] and J.KINDS[kind].trophy then
		local t = trophies[e.id]
		return t and t.at or nil
	end
	return stamps(kind).at[e.id]
end

-- Until a few seconds after login the companion list can still be filling in, and a pass over a
-- short list would date the rest as new.
local stampsReady = false

-- Notes a time for each one owned that has none. A character's first pass dates what it has as 0,
-- as LearnedAlert's first scan does: so an alt with two mounts, the first to log in, can't leave
-- the main's fifty to be dated today. Anything the character turns up later is new, even one it
-- was gifted while logged out.
stampOwned = function (kind, ids)
	local s = stamps(kind)
	local me = UnitName("player") or "?"
	local first = not s.characters[me]
	local now = time()
	for id in pairs(ids or owned[kind]) do
		if s.at[id] == nil then s.at[id] = first and 0 or now end
	end
	s.characters[me] = true
end

-- A toy that lands in the bags is dated on the spot, without asking the server: the bags against
-- the toy catalog (kept across sessions). Only once the server's list has given this character its
-- first pass, or every toy it carries today would be dated now.
local function stampToysInBags()
	local s = stamps("toys")
	if not s.characters[UnitName("player") or "?"] or not GetContainerItemID then return end
	J.LoadCatalog("toys", function (catalog)
		if not catalog then return end
		local found
		for bag = 0, NUM_BAG_SLOTS do
			for slot = 1, GetContainerNumSlots(bag) do
				local item = GetContainerItemID(bag, slot)
				if item and catalog.byId[item] and s.at[item] == nil then
					found = found or {}
					found[item] = true
				end
			end
		end
		if found then stampOwned("toys", found) end
	end)
end

J.On("LOGIN", function ()
	J.After(5, function ()
		stampsReady = true
		readCompanions()
		stampOwned("mounts")
		stampOwned("pets")
	end)
end)

J.On("COMPANIONS", function ()
	readCompanions()
	if stampsReady then
		stampOwned("mounts")
		stampOwned("pets")
	end
	J.Fire("COLLECTION_OWNED", "mounts")
	J.Fire("COLLECTION_OWNED", "pets")
end)

J.On("BAGS", function ()
	ownedToysAt = nil
	if J.frame:IsShown() and J.KINDS[J.view.section] and J.KINDS[J.view.section].item then J.RefreshToys() end
	if J.Has(J.HELLO_COLLECTIONS) then stampToysInBags() end
end)

-----------------------------------------
-- views, filters, and the order, by kind

-- The views decide whose entries are listed (claude/cj/core.md, Decisions). Whether one is collected is still this character's in every view, except on the trophy kinds, which are the account's (C1 adds the account's for the rest).
local function flagged(e, flag) return band(e.flags, flag) ~= 0 end
for kind, info in pairs(J.KINDS) do
	J.RegisterViews(kind, { E = true, H = true, A = true, C = true })
	local function mine(e) return J.Owned(kind, e) and true or false end
	local cats = {
		{ key = "collected", section = "Progress", text = info.have or "Collected", test = mine },
		{ key = "missing", section = "Progress", text = info.missing or "Not collected", test = function (e) return not mine(e) end },
		{ key = "locked", section = "Availability", text = "Locked by a later stage", when = function () return J.Has(J.HELLO_PROGRESSION) end, test = function (e) return J.EntryLocked(e) and not mine(e) end },
		-- Whatever the character has always shows.
		{ key = "unobtainable", section = "Availability", text = "Unobtainable", default = false, tip = "The ones nothing on this realm gives yet.", test = function (e) return flagged(e, J.ENTRY.UNOBTAINABLE) and not mine(e) end },
	}
	if kind == "mounts" then
		-- A mount that runs on the ground and flies where you can fly is both.
		table.insert(cats, { key = "flying", section = "Mount type", any = true, text = "Flying", test = function (e) return flagged(e, J.ENTRY.FLYING) or flagged(e, J.ENTRY.SCALING) end })
		table.insert(cats, { key = "ground", section = "Mount type", any = true, text = "Ground", test = function (e) return not flagged(e, J.ENTRY.FLYING) or flagged(e, J.ENTRY.SCALING) end })
	end
	for _, src in ipairs(J.SOURCE) do
		table.insert(cats, { key = "source" .. src.bit, section = "Source", any = true, text = src.name,
			when = function () return catalogs[kind] ~= nil and catalogs[kind].sourceBits[src.bit] == true end,
			test = function (e) return band(e.sources, src.bit) ~= 0 end })
	end
	J.RegisterFilter(kind, cats)
end

-- The order: nil (by name), "newest" or "oldest" (by when first had). Kept per character.
function J.CollectionSort(kind)
	return JournalCharDB.collectionSort and JournalCharDB.collectionSort[kind]
end

function J.SetCollectionSort(kind, sort)
	JournalCharDB.collectionSort = JournalCharDB.collectionSort or {}
	JournalCharDB.collectionSort[kind] = sort
	J.Fire("COLLECTION_SORT", kind)
end

J.On("LOGIN", function () JournalCharDB.collectionFilters = nil end) -- the choices of the pages' old Filter button

local _, playerClass = UnitClass("player")
local CLASS_BITS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7, MAGE = 8,
	WARLOCK = 9, DRUID = 11 }
local CLASS_TOKENS = {}
for token, id in pairs(CLASS_BITS) do CLASS_TOKENS[id] = token end
J.CLASS_TOKENS = CLASS_TOKENS

local function playerFaction()
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	return faction
end

-- Whether this character could use it: its faction and class.
function J.Usable(e)
	local faction = playerFaction()
	if band(e.flags, J.ENTRY.ALLIANCE) ~= 0 and faction == "Horde" then return false end
	if band(e.flags, J.ENTRY.HORDE) ~= 0 and faction == "Alliance" then return false end
	if band(e.flags, J.ENTRY.CLASS) ~= 0 and e.classMask ~= 0 then
		local _, token = UnitClass("player")
		local id = CLASS_BITS[token or playerClass or ""]
		if not id or band(e.classMask, 2 ^ (id - 1)) == 0 then return false end
	end
	return true
end

function J.EntryLocked(e)
	return J.Has(J.HELLO_PROGRESSION) and (e.reqState or 0) > (J.state or 18)
end

-- Mounts and pets the character has that the catalog leaves out (nothing on the realm gives
-- them: a promotion like Gurky, with Journal.Collections.ShowUnobtainable off) are listed all the
-- same, marked unobtainable: whatever the character owns shows.
local function withOwned(kind, catalog)
	local have = owned[kind]
	if not have or not next(have) then return catalog.list end
	catalog.extras = catalog.extras or {}
	local list
	for spell, c in pairs(have) do
		if not catalog.byId[spell] then
			local e = catalog.extras[spell]
			if not e then
				e = { id = spell, creature = type(c) == "table" and c.creature or 0, item = 0, quality = 1, flags = J.ENTRY.UNOBTAINABLE,
					classMask = 0, sources = 0, reqState = 0, era = 0, extra = true }
				catalog.extras[spell] = e
			end
			if not list then
				list = {}
				for i, x in ipairs(catalog.list) do list[i] = x end
			end
			table.insert(list, e)
		end
	end
	return list or catalog.list
end

-- Whether an entry is on the page, before the filters and the search, and whether it is collected.
local function onPage(kind, e, view, showUnobtainable)
	local mine = J.Owned(kind, e)
	-- Nothing gives it and the character hasn't got it: left out of the list and the count unless asked for, so a new player sees what they can go and get.
	if not mine and not showUnobtainable and band(e.flags, J.ENTRY.UNOBTAINABLE) ~= 0 then return false, mine end
	-- What this character has shows in its own view even when its faction or class can't use it.
	return J.InView(e, view) or (view == "C" and mine), mine
end

-- Tofu: runs fn(entry, mine) for every entry of the view, whatever the filters hide, without asking the client for the item names.
function J.EachListed(kind, catalog, fn)
	local view, showUnobtainable = J.ViewFor(kind), J.FilterShown(kind, "unobtainable")
	for _, e in ipairs(withOwned(kind, catalog)) do
		local listed, mine = onPage(kind, e, view, showUnobtainable)
		if listed and (J.KINDS[kind].item or J.EntryName(kind, e)) then fn(e, mine) end
	end
end

-- Collected and total as J.FilteredEntries counts them.
function J.CollectionCount(kind, catalog)
	local have, total = 0, 0
	J.EachListed(kind, catalog, function (_, mine)
		total = total + 1
		if mine then have = have + 1 end
	end)
	return have, total
end

-- The catalog's entries the view, the filters, and the search text let through, collected ones first,
-- then by name (or by when they were first had, as the page's Sort button asks). Entries the
-- client can't name (spells it doesn't have) are left out. category (Tofu): only that one's (a row of
-- J.CollectionTree); the counts are always of the whole view.
function J.FilteredEntries(kind, catalog, text, category)
	local view, passes = J.ViewFor(kind), J.FilterTest(kind)
	local showUnobtainable = J.FilterShown(kind, "unobtainable")
	local sort = J.CollectionSort(kind)
	local out, total, have = {}, 0, 0
	text = text and text ~= "" and text:lower() or nil
	for _, e in ipairs(withOwned(kind, catalog)) do
		local name = J.EntryName(kind, e)
		local listed, mine = onPage(kind, e, view, showUnobtainable)
		if (name or J.KINDS[kind].item) and listed then
			total = total + 1
			if mine then have = have + 1 end
			local ok = passes(e) and J.InCategory(kind, category, e)
			-- A pet's own name (mod-companion-auras) is searched too, and is what it's listed by.
			local custom = kind == "pets" and J.CompanionCustomName and J.CompanionCustomName(e)
			if ok and text and not (name or ""):lower():find(text, 1, true)
				and not (custom and custom:lower():find(text, 1, true)) then ok = false end
			if ok then
				e.sortName = (custom or name or ("item " .. e.id)):lower()
				e.mine = mine
				table.insert(out, e)
			end
		end
	end
	-- Newest / Oldest: the collected ones by when they were first had, the rest by name after them.
	-- One owned but not dated yet (the first seconds after login) counts as newest; the ones from
	-- before the journal kept count (0) are the oldest, by name among themselves.
	local at = (sort == "newest" or sort == "oldest") and stamps(kind).at
	-- Tofu (C8): a trophy kind sorts by when each was put in its slot.
	if at and J.KINDS[kind].trophy then
		at = {}
		for id, t in pairs(trophies) do at[id] = t.at end
	end
	local newest = sort == "newest"
	table.sort(out, function (a, b)
		if a.mine ~= b.mine then return a.mine end
		if at and a.mine then
			local ta, tb = at[a.id] or math.huge, at[b.id] or math.huge
			if ta ~= tb then
				if newest then return ta > tb end
				return ta < tb
			end
		end
		if a.sortName ~= b.sortName then return a.sortName < b.sortName end
		return a.id < b.id
	end)
	return out, have, total
end

-----------------------------------------
-- where one comes from

local sources = {}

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
			-- mod-companion-auras' world drop: 1 in this many kills of any creature (0: a loot table).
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

-- Calls done(sources) with the entry's sources, in the server's order.
-- One quest with a version per race or faction (Luci's "Welcome!") is one line: the version this
-- character's faction can take (its giver and map flag), with no faction named when both have one.
local function mergeQuestVersions(list)
	local mine = UnitFactionGroup("player") == "Horde" and 2 or 1
	local out, at = {}, {}
	for _, s in ipairs(list) do
		local key = s.kind == "Q" and (tostring(s.name) .. "|" .. tostring(s.level))
		local i = key and at[key]
		if not i then
			if key then
				at[key] = #out + 1
				s.factions = { [s.faction or 0] = true }
			end
			table.insert(out, s)
		else
			local first = out[i]
			first.factions[s.faction or 0] = true
			if s.faction == mine and first.faction ~= mine then
				s.factions = first.factions
				out[i] = s
			end
		end
	end
	for _, s in ipairs(out) do
		local f = s.factions
		if f and (f[0] or (f[1] and f[2])) then s.faction = 0 end
		if s.kind == "Q" then s.factions = nil end
	end
	return out
end

function J.LoadSources(kind, e, done)
	-- One the catalog left out has nothing for the server to tell.
	if e.extra then done({}) return end
	local key = kind .. ":" .. e.id
	if sources[key] then done(sources[key]) return end
	J.Request("W", { J.KINDS[kind].letter, tostring(e.id) }, function (result)
		if result then sources[key] = mergeQuestVersions(buildSources(result.rows)) end
		done(sources[key])
	end)
end

-- The sources of an item a server tab's provider added (kind I), such as one that starts a quest; done(nil) when it fails.
function J.LoadItemSources(item, done)
	local key = "item:" .. item
	if sources[key] then done(sources[key]) return end
	J.Request("W", { "I", tostring(item) }, function (result, err)
		if result then sources[key] = mergeQuestVersions(buildSources(result.rows)) elseif err == "none" then sources[key] = {} end
		done(sources[key])
	end)
end

-- What changes by the minute for an entry sold in the coin shop or at the Black Market: done(live)
-- with { coins = wallet (nil without a shop), bags = coins in the bags, bid = copper, bids,
-- left = seconds } (bid nil when it isn't up for bid), or done(nil). Never cached.
function J.LoadLive(kind, e, done)
	if not J.Has(J.HELLO_LIVE) or e.extra then done(nil) return end
	J.Request("T", { J.KINDS[kind].letter, tostring(e.id) }, function (result)
		if not result then done(nil) return end
		local coins, bid = tonumber(result[1]) or -1, tonumber(result[3]) or 0
		done({
			coins = coins >= 0 and coins or nil,
			bags = tonumber(result[2]) or 0,
			bid = bid > 0 and bid or nil,
			bids = tonumber(result[4]) or 0,
			left = tonumber(result[5]) or 0,
		})
	end)
end

-- A red flag on the map for a source; done(where text) when the server answers.
function J.ShowSourceOnMap(kind, e, s, done)
	J.Request("M", { "S", J.KINDS[kind].letter, tostring(e.id), tostring(s.index) }, function (result, err)
		local where = result and result[2] and Unescape(result[2])
		if done then done(where, err) end
	end)
end

J.On("CACHE_RESET", function () sources = {} end)

-----------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("COMPANION_LEARNED")
events:RegisterEvent("COMPANION_UPDATE")
events:RegisterEvent("BAG_UPDATE")
events:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
events:SetScript("OnEvent", function (self, event)
	if event == "BAG_UPDATE" or event == "PLAYERBANKSLOTS_CHANGED" then
		J.Debounce("collection-bags", 1.0, function () J.Fire("BAGS") end)
	elseif event == "COMPANION_UPDATE" and not (J.frame and J.frame:IsShown()) then
		-- Fires constantly in cities (anyone's pet or mount); the tabs read the companions
		-- again when they're opened, so there's nothing to do while the journal is closed.
		return
	else
		J.Debounce("collection-companions", 0.3, function () J.Fire("COMPANIONS") end)
	end
end)
