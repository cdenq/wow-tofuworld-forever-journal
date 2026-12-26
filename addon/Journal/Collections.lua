-- The Mounts, Pets, Toys, Consumables, and Tabards and Shirts tabs. Tofu: at the left a search box, the
-- Organize button, and core's sidebar with the page's categories (CollectionTree.lua); in the middle the
-- category's list with its count and order; at the right the selected one's model, a Summon or Use button,
-- and where it comes from. Data from CollectionData.lua.

local J = Journal
local setShown = J.SetShown
local band = bit.band

local RAIL_WIDTH = J.RAIL_WIDE
local LIST_WIDTH = 256
local ROW_HEIGHT = 40
-- With DragonUI: its Mounts window's 46px row plate (the height the art is cut at).
local DUI_ROW_HEIGHT = 46
local DUI_ROW_ICON = 38
local DUI_INFO_ICON = 40

local SOURCE_ICONS = {
	V = "Interface\\GossipFrame\\VendorGossipIcon",
	D = "Interface\\Icons\\INV_Misc_Bag_07",
	G = "Interface\\Icons\\INV_Box_02",
	P = "Interface\\Icons\\INV_Misc_Bag_11",
	F = "Interface\\Icons\\Trade_Fishing",
	R = "Interface\\Icons\\INV_Misc_Map02",
	Q = "Interface\\GossipFrame\\AvailableQuestIcon",
	A = "Interface\\AchievementFrame\\UI-Achievement-TinyShield",
	T = "Interface\\GossipFrame\\TrainerGossipIcon",
	N = "Interface\\GossipFrame\\GossipGossipIcon",
	S = "Interface\\Icons\\INV_Misc_Coin_16",
	B = "Interface\\Icons\\INV_Misc_Coin_02",
	U = "Interface\\GossipFrame\\TabardGossipIcon",
}
local BOSS_ICON = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local MORE_NAMES = { V = "vendors", D = "creatures", G = "chests", P = "pockets", F = "fishing spots", I = "containers",
	Q = "quests", A = "achievements", C = "recipes", T = "trainers", S = "shop offers", B = "Black Market listings",
	U = "guild rewards" }
-- Guild reputation ranks (mod-guild-levels uses the standing ranks, 7 = Exalted).
local RANK_NAMES = { [0] = "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

-- The pet that comes out on its own, kept by the realm's pet loot module (mod-pet-loot) under its
-- own prefix: "G" asks, "S:<spell>" picks (0 = off); it answers "A:<spell>" or "OFF". J.autoSummon
-- stays nil until it answers, so a realm without it never shows the box.
local AUTO_PREFIX = "PETLOOT"

local function sendAutoSummon(msg)
	SendAddonMessage(AUTO_PREFIX, msg, "WHISPER", UnitName("player"))
end

local autoEvents = CreateFrame("Frame")
autoEvents:RegisterEvent("CHAT_MSG_ADDON")
autoEvents:SetScript("OnEvent", function (_, _, prefix, message, _, sender)
	if prefix ~= AUTO_PREFIX or sender ~= UnitName("player") then return end
	local spell = message:match("^A:(%d+)$")
	if spell then
		J.autoSummon = tonumber(spell)
	elseif message == "OFF" then
		J.autoSummon = nil
	else
		return
	end
	J.Fire("AUTO_SUMMON")
end)
J.On("LOGIN", function () J.After(3, function () sendAutoSummon("G") end) end)

-- Tofu: how an item shows as a 3D model. What can be seen when worn is put on the player's character; one that summons or turns you into a creature shows that creature (item:creature, the first one its spells name in the server's Spell.dbc; the ones the client draws nothing for are left out); the rest has only its icon.
local WORN = {}
for loc in ("HEAD SHOULDER BODY CHEST ROBE WAIST LEGS FEET WRIST HAND CLOAK WEAPON 2HWEAPON WEAPONMAINHAND WEAPONOFFHAND HOLDABLE SHIELD RANGED RANGEDRIGHT TABARD"):gmatch("%S+") do WORN["INVTYPE_" .. loc] = true end
local ITEM_CREATURES = {}
for item, creature in ("1187:10656 3456:6867 4388:1211 4396:2678 5332:3619 10576:8615 10719:2675 13382:11199 13508:4277 14022:11637 14023:11636 15778:12257 16022:12473 17712:13636 18297:14362 18606:14465 18607:14466 19045:14752 19046:14751 20410:1554 20411:531 20414:3681 20503:15304 20534:1860 21039:11811 21325:15721 21326:15720 21579:15901 21748:15919 21756:15923 21758:15926 21760:15927 21763:15935 21769:15944 21777:15948 21784:15955 21789:15959 22728:19405 23379:17003 23767:17299 24124:17706 24125:17707 24126:17708 24127:17709 25498:18372 25880:18734 25881:18735 25882:18736 25883:18737 25884:18738 31122:21981 31337:441 31518:22226 31666:19405 32694:23320 32695:23320 32782:23423 32864:23320 34029:24529 34686:25305 35693:26242 35694:26238 35700:26243 35703:26240 37254:1108 37490:27866 37492:27870 37494:27908 37495:27958 37497:27867 37900:27866 37902:27870 37904:27908 37905:27958 37907:27867 37925:27865 38291:27998 38294:28000 40110:29238 40492:29337 40593:29401 40601:29443 42341:34279 42395:30191 42413:30192 42418:30568 43499:29370 44481:32345 44482:32233 44599:32247 44601:32248 44719:32584 44792:14886 44812:32820 44817:16372 44844:32956 45047:33357 45057:33404 46029:34068 46780:34632 48933:35646 49116:36024 49118:36021 49704:17258 52201:39089 52253:39048 54212:40246"):gmatch("(%d+):(%d+)") do ITEM_CREATURES[tonumber(item)] = tonumber(creature) end
-- What would hide it, by inventory slot: the chest and tabard over a shirt, the tabard over a chest piece.
local OVER = { INVTYPE_BODY = { [5] = true, [19] = true }, INVTYPE_CHEST = { [19] = true }, INVTYPE_ROBE = { [19] = true } }

-- "worn" and the item's slot, "creature" and its entry, or nil for an icon alone.
local function itemModel(e)
	local name, _, _, _, _, _, _, _, loc = GetItemInfo(e.id)
	if not name then J.QueryItem(e.id) end -- ITEM_INFO draws the page again
	if WORN[loc or ""] then return "worn", loc end
	if ITEM_CREATURES[e.id] then return "creature", ITEM_CREATURES[e.id] end
end

local function wear(item, loc)
	return function (model)
		local over = OVER[loc]
		if over then
			model:Undress()
			for slot = 1, 19 do
				local link = not over[slot] and GetInventoryItemLink("player", slot)
				if link then model:TryOn(link) end
			end
		end
		model:TryOn("item:" .. item)
	end
end

local function lockText(state)
	return "|cffff5555Progression stage " .. state .. "|r"
end

-- "12 [icon] 2 [icon]" for an extended cost's "id*count/id*count".
local function itemCosts(text)
	if not text or text == "-" or text == "" then return nil end
	local parts = {}
	for idText, count in tostring(text):gmatch("(%d+)%*(%d+)") do
		local id = tonumber(idText)
		local icon = J.ItemIcon(id)
		if not GetItemInfo(id) then J.QueryItem(id) end
		table.insert(parts, count .. " |T" .. icon .. ":14:14:0:0|t")
	end
	return #parts > 0 and table.concat(parts, " ") or nil
end

local function costText(s)
	local parts = {}
	if s.copper and s.copper > 0 then table.insert(parts, J.Money(s.copper)) end
	if s.honor and s.honor > 0 then
		local faction = UnitFactionGroup and UnitFactionGroup("player") or "Alliance"
		table.insert(parts, J.Number(s.honor) .. " |TInterface\\PVPFrame\\PVP-Currency-" .. faction .. ":14:14:0:0|t")
	end
	if s.arena and s.arena > 0 then
		table.insert(parts, J.Number(s.arena) .. " |TInterface\\PVPFrame\\PVP-ArenaPoints-Icon:14:14:0:0|t")
	end
	local items = itemCosts(s.items)
	if items then table.insert(parts, items) end
	return #parts > 0 and table.concat(parts, "  ") or nil
end

local function className(id)
	local token = J.CLASS_TOKENS[id or 0]
	return token and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token] or token
end

-- The title, the line under it and the icon of a source row. live: J.LoadLive's answer, once it
-- is in, for the coin shop and Black Market rows.
local function describe(s, live)
	local title, detail, icon = "", nil, SOURCE_ICONS[s.kind]
	local PER = { D = "kills", G = "chests", P = "pockets", F = "catches", I = "" }
	local chance = s.chance and s.chance > 0 and J.ChanceText(s.chance, PER[s.kind]) or nil
	if s.kind == "V" then
		title = "Vendor: " .. s.name
		local bits = {}
		if s.where ~= "" then table.insert(bits, s.where) end
		local cost = costText(s)
		if cost then table.insert(bits, cost) end
		if s.event ~= "" then table.insert(bits, "|cff66ccffDuring " .. s.event .. "|r") end
		detail = table.concat(bits, " - ")
	elseif s.kind == "D" then
		title = (s.instance and s.instance > 0 and s.boss and s.boss > 0 and "Boss: " or "Drop: ") .. s.name
			.. (s.rare and " |cffc0c0c0(Rare)|r" or "")
		if s.instance and s.instance > 0 then icon = BOSS_ICON end
		detail = (s.where ~= "" and (s.where .. " - ") or "") .. (s.tabs and s.tabs ~= "" and ("|cffffd200" .. s.tabs .. "|r - ") or "")
			.. (chance or "")
	elseif s.kind == "G" then
		title = "Chest: " .. s.name
		detail = (s.where ~= "" and (s.where .. " - ") or "") .. (s.tabs and s.tabs ~= "" and ("|cffffd200" .. s.tabs .. "|r - ") or "")
			.. (chance or "")
	elseif s.kind == "P" then
		title = "Pickpocket: " .. s.name
		detail = (s.where ~= "" and (s.where .. " - ") or "") .. (chance or "")
	elseif s.kind == "F" then
		title = "Fishing: " .. s.name
		detail = chance
	elseif s.kind == "I" then
		local name = GetItemInfo(s.item)
		if not name then J.QueryItem(s.item) end
		title = "Contained in: " .. (name or ("item " .. s.item))
		detail = chance
		icon = J.ItemIcon(s.item)
	elseif s.kind == "R" and (s.oneIn or 0) > 0 then
		title = "World drop (very rare)"
		detail = "Any creature can drop it, about 1 in " .. J.Number(s.oneIn) .. " kills"
	elseif s.kind == "R" then
		title = "World drop"
		detail = "Drops from many creatures around the world"
	elseif s.kind == "Q" then
		title = "Quest: " .. s.name
		local bits = {}
		if s.giver ~= "" then table.insert(bits, "from " .. s.giver) end
		if s.where ~= "" then table.insert(bits, s.where) end
		if s.level and s.level > 0 then table.insert(bits, "level " .. s.level) end
		if s.faction == 1 then table.insert(bits, "|cff4080ffAlliance|r") elseif s.faction == 2 then table.insert(bits, "|cffff4040Horde|r") end
		detail = table.concat(bits, ", ")
	elseif s.kind == "A" then
		local ok, _, name, points, _, _, _, _, description, _, achIcon = pcall(GetAchievementInfo, s.achievement)
		title = "Achievement: " .. (ok and name or ("#" .. s.achievement))
		detail = ok and description or nil
		if ok and points and points > 0 then detail = (detail and (detail .. " ") or "") .. "(" .. points .. " points)" end
		if ok and achIcon then icon = achIcon end
	elseif s.kind == "C" then
		local recipe, _, spellIcon = GetSpellInfo(s.spell)
		title = "Profession: " .. s.name .. (s.rank and s.rank > 0 and (" (" .. s.rank .. ")") or "")
		local bits = { recipe }
		if s.recipe then
			local name = GetItemInfo(s.recipe)
			if not name then J.QueryItem(s.recipe) end
			table.insert(bits, "from " .. (name or "a recipe"))
		elseif recipe then
			table.insert(bits, "from a trainer")
		end
		if s.reqSpell then
			local spec = GetSpellInfo(s.reqSpell)
			if spec then table.insert(bits, "|cffff8020needs " .. spec .. "|r") end
		end
		detail = table.concat(bits, " - ")
		icon = spellIcon or "Interface\\Icons\\Trade_Engineering"
	elseif s.kind == "T" then
		local cls = className(s.class)
		title = "Trainer: " .. (cls and (cls .. " trainers") or s.name)
		local bits = {}
		if s.level and s.level > 0 then table.insert(bits, "level " .. s.level) end
		if s.copper and s.copper > 0 then table.insert(bits, J.Money(s.copper)) end
		if s.name ~= "" then table.insert(bits, s.name .. (s.where ~= "" and (", " .. s.where) or "")) end
		if s.trainers and s.trainers > 1 then table.insert(bits, "and " .. (s.trainers - 1) .. " more") end
		detail = table.concat(bits, " - ")
	elseif s.kind == "S" then
		title = "Coin Shop: " .. J.Number(s.coins) .. " |T" .. J.ItemIcon(J.BOSS_COIN) .. ":14:14:0:0|t coins"
		icon = J.ItemIcon(J.BOSS_COIN)
		local bits = { "In the launcher's Shop tab" }
		if live and live.coins then
			-- The shop spends the wallet only: coins in the bags go in at Pix Xizzix first.
			local text = "you have " .. J.Number(live.coins) .. (live.bags and live.bags > 0 and (" (+" .. J.Number(live.bags) .. " in your bags)") or "")
			table.insert(bits, (live.coins >= s.coins and "|cff66ff66" or "|cffffd200") .. text .. "|r")
			if live.coins < s.coins and live.coins + (live.bags or 0) >= s.coins then
				table.insert(bits, "put your bag coins in your wallet with Pix Xizzix in Booty Bay")
			end
		else
			table.insert(bits, "coins come from dungeon and raid bosses")
		end
		detail = table.concat(bits, " - ")
	elseif s.kind == "B" then
		title = "Black Market: " .. s.name
		local bits = {}
		if s.where ~= "" then table.insert(bits, s.where) end
		if live and live.bid then
			table.insert(bits, "|cff66ff66Up for bid now: " .. J.Money(live.bid) .. (live.bids > 0 and "" or " to start")
				.. ", " .. J.Duration(live.left) .. " left|r")
		else
			table.insert(bits, "bids from " .. J.Money(s.copper) .. " on the days it's up for auction")
		end
		detail = table.concat(bits, " - ")
	elseif s.kind == "U" then
		title = "Guild Vendor: " .. s.name .. (s.vendors and s.vendors > 1 and " |cffc0c0c0(every capital)|r" or "")
		local bits = {}
		if s.where ~= "" then table.insert(bits, s.where) end
		table.insert(bits, "guild level " .. s.guildLevel .. ", " .. (RANK_NAMES[s.rank] or ("rank " .. s.rank)) .. " with your guild")
		if s.copper and s.copper > 0 then table.insert(bits, J.Money(s.copper)) end
		if s.faction == 1 then table.insert(bits, "|cff4080ffAlliance|r") elseif s.faction == 2 then table.insert(bits, "|cffff4040Horde|r") end
		detail = table.concat(bits, " - ")
	elseif s.kind == "N" then
		title = s.text
	elseif s.kind == "+" then
		title = "|cff9d9d9d...and " .. s.more .. " more " .. (MORE_NAMES[s.of] or "sources") .. "|r"
		icon = nil
	end
	if (s.reqState or 0) > 0 and J.Has(J.HELLO_PROGRESSION) and s.reqState > (J.state or 18) then
		-- The shop opens an offer once any character of the account gets there.
		detail = (detail and detail ~= "" and (detail .. " - ") or "") .. lockText(s.reqState)
			.. (s.kind == "S" and "|cffff5555 on any of your characters|r" or "")
	end
	return title, detail, icon
end

J.DescribeSource = describe

-- DragonUI's Mounts and Pets window, when it's there: its art for the rows and the selected one,
-- and its favourites, so a star set here shows there and the other way round.
local function dragonCollections()
	if not J.Dragon() then return nil end
	local CO = _G.DragonUI and _G.DragonUI.Collections
	if CO and CO.TEX and CO.ROW_COORDS and CO.FAV_COORD and CO.MODEL_BG_COORD and CO.IsFavorite and CO.ToggleFavorite then
		return CO
	end
end

-----------------------------------------
-- one tab

-- Tofu: the sub-tab's label. The trophy kinds count for the account, the rest for this character in every view.
local function reportProgress(kind, have, total)
	local info = J.KINDS[kind]
	Journal.SetTabProgress(kind, have, total, (info.have or "Collected") .. (info.trophy and " on the account: in their trophy slots" .. (kind == "curiosities" and ", or used up." or ".") or " by this character."))
end

-- The same without the page: the catalog, then what is owned.
local function provideProgress(kind)
	local info = J.KINDS[kind]
	J.ProvideProgress(kind, function (fresh)
		if not J.Has(J.HELLO_COLLECTIONS) then return end
		J.LoadCatalog(kind, function (catalog)
			if not catalog then return end
			local function count() reportProgress(kind, J.CollectionCount(kind, catalog)) end
			if not fresh then count() return end
			if info.trophy then
				-- Tofu (C15): used-up curiosities come with where the toys are.
				if kind == "curiosities" then J.RefreshToys(function () J.RefreshTrophies(count) end) else J.RefreshTrophies(count) end
			elseif info.item then J.RefreshToys(count)
			else
				if kind == "mounts" then J.Fire("COMPANIONS") end
				count()
			end
		end)
	end)
end

local function buildTab(kind, panel)
	local info = J.KINDS[kind]
	local state = { selected = nil, entries = {}, catalog = nil }
	local CO = dragonCollections()
	-- Favourites are DragonUI's, per companion kind; toys have none.
	local favKind = CO and info.companion
	local rowHeight = CO and DUI_ROW_HEIGHT or ROW_HEIGHT

	-- Keyed by the creature the client lists the companion with, as DragonUI's window does; only
	-- one you own can be a favourite.
	local function favoriteId(e)
		local c = favKind and J.Companion(kind, e)
		return c and c.creature
	end
	local function isFavorite(e)
		local id = favoriteId(e)
		return id ~= nil and CO.IsFavorite(favKind, id)
	end

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)
	local statusSub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	statusSub:SetPoint("TOP", status, "BOTTOM", 0, -10)
	statusSub:SetWidth(520)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	-- left: search, Organize, categories (the Filter button is in the title bar)

	local side = CreateFrame("Frame", nil, body)
	side:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	side:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	side:SetWidth(RAIL_WIDTH)

	local render, pickCategory
	local choice = J.CollectionChoice(kind)

	local search = J.CreateEditBox(side, RAIL_WIDTH - 110)
	search:SetPoint("TOPLEFT", side, "TOPLEFT", 8, -4)
	search.hint = search:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	search.hint:SetPoint("LEFT", search, "LEFT", 2, 0)
	search.hint:SetText("Search " .. info.name:lower())
	search.hint:SetTextColor(0.6, 0.6, 0.6)

	local organize = J.CreateDropdown(side, 96, function ()
		local items = {}
		for _, o in ipairs(J.COLLECTION_ORDERS) do
			if o.key ~= "E" or J.Has(J.HELLO_PROGRESSION) then
				table.insert(items, { text = o.name, checked = J.CollectionOrder(kind) == o.key, tooltipTitle = o.name, tooltipText = o.tip,
					func = function ()
						CloseDropDownMenus()
						if J.CollectionOrder(kind) == o.key then return end
						choice.order = o.key
						pickCategory(choice[o.key] or "all")
					end })
			end
		end
		return items
	end)
	organize:SetPoint("TOPRIGHT", side, "TOPRIGHT", 0, -3)
	organize:SetText("Organize")
	J.SetTooltip(organize, function (tip)
		for _, o in ipairs(J.COLLECTION_ORDERS) do
			if o.key == J.CollectionOrder(kind) then
				tip:SetText("Organize: " .. o.name, 1, 0.82, 0)
				tip:AddLine(o.tip, 1, 1, 1, true)
			end
		end
	end)

	local rail = J.CreateRail(side, function (id) pickCategory(id) end, { top = 30, width = RAIL_WIDTH, folders = true })

	-- middle: count, order, list

	local left = CreateFrame("Frame", nil, body)
	left:SetPoint("TOPLEFT", side, "TOPRIGHT", 6, 0)
	left:SetPoint("BOTTOMLEFT", side, "BOTTOMRIGHT", 6, 0)
	left:SetWidth(LIST_WIDTH)

	local SORTS = { { nil, "Name", "Name" }, { "newest", "Newest first", "Newest" }, { "oldest", "Oldest first", "Oldest" } }
	local sortButton = J.CreateDropdown(left, 90, function ()
		local items = { { text = "Sort by", isTitle = true, notCheckable = true } }
		for _, o in ipairs(SORTS) do
			table.insert(items, { text = o[2], checked = J.CollectionSort(kind) == o[1],
				tooltipTitle = o[1] and o[2] or nil,
				tooltipText = o[1] and ("By when you first had it. The journal starts counting the first time it sees "
					.. "your collection: what you had before then is the oldest, in name order.") or nil,
				func = function () J.SetCollectionSort(kind, o[1]) end })
		end
		return items
	end)
	sortButton:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, -3)
	J.SetTooltip(sortButton, "Sort by", "ANCHOR_BOTTOMRIGHT")

	local count = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	count:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -9)
	count:SetPoint("RIGHT", sortButton, "LEFT", -6, 0)
	count:SetJustifyH("LEFT")

	-- DragonUI's Random Favorite, from its window's top band: the same picker, and dragged it is
	-- the same macro.
	local listTop = 30
	if favKind and CO.SummonRandomFavorite then
		listTop = 52
		local random = CreateFrame("Button", nil, left)
		random:SetSize(20, 20)
		random:SetPoint("TOPRIGHT", left, "TOPRIGHT", -6, -29)
		local icon = random:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints(random)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icon:SetTexture(CO.RandomIcon and CO.RandomIcon[favKind] or "Interface\\Icons\\INV_Misc_Dice_01")
		random:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
		random:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		local caption = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		caption:SetPoint("RIGHT", random, "LEFT", -5, 0)
		caption:SetText("Random favorite")
		random:SetScript("OnClick", function ()
			CO.SummonRandomFavorite(favKind)
			J.Debounce("collection-companions", 0.5, function () J.Fire("COMPANIONS") end)
		end)
		if CO.EnsureRandomMacro then
			random:RegisterForDrag("LeftButton")
			random:SetScript("OnDragStart", function ()
				local index = CO.EnsureRandomMacro(favKind)
				if index then PickupMacro(index) end
			end)
		end
		J.SetTooltip(random, function (tip)
			tip:SetText(kind == "mounts" and "Summon Random Favorite Mount" or "Summon Random Favorite Pet", 1, 1, 1)
			tip:AddLine(kind == "mounts" and "Summons and dismisses a favorite mount that is usable in the current area."
				or "Summons and dismisses a favorite pet.", 1, 0.82, 0, true)
			tip:AddLine("With no favorites it picks from your whole collection.", 1, 0.82, 0, true)
			if CO.EnsureRandomMacro then tip:AddLine("Drag to place it on an action bar.", 0.6, 0.8, 1, true) end
		end, "ANCHOR_LEFT")
	end

	local listInset = J.CreateInset(left)
	listInset:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -listTop)
	listInset:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)

	local scrollName = J.UniqueName("CollectionScroll")
	local scroll = CreateFrame("ScrollFrame", scrollName, listInset, "FauxScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", listInset, "TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", listInset, "BOTTOMRIGHT", -26, 4)
	J.SkinScrollBar(scroll, scrollName)

	local empty = listInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	empty:SetPoint("CENTER", listInset, "CENTER")
	empty:SetWidth(LIST_WIDTH - 30)

	-- Dragged onto an action bar like the stock companion buttons: one you own, by the index
	-- the client lists it at right now; a toy as its item.
	local function pickup(e)
		if not e then return end
		-- A consumable is dragged whenever it's carried, used before or not.
		if info.consumable then
			if J.ItemInBags(kind, e) then PickupItem(e.id) end
			return
		end
		-- Tofu (C8): a toy, tabard or shirt in the bags is picked up from its bag slot, so it can be
		-- dropped on its trophy slot (the server is told where it came from).
		if info.trophy then
			local bag, slot = J.FindInBags(e.id)
			if bag then PickupContainerItem(bag, slot) end
			return
		end
		if not e.mine then return end
		if info.item then
			PickupItem(e.id)
		else
			local c = J.CompanionNow(kind, e)
			if c then PickupCompanion(info.companion, c.index) end
		end
	end

	local rows = {}

	-- One the catalog leaves out but the character has sits in its extras (CollectionData.lua).
	local function entryById(id)
		local c = state.catalog
		return c and (c.byId[id] or (c.extras and c.extras[id])) or nil
	end

	local function select(e)
		state.selected = e
		JournalCharDB.collectionSelected = JournalCharDB.collectionSelected or {}
		JournalCharDB.collectionSelected[kind] = e and e.id or nil
		render()
	end

	local function makeRow(i)
		local b = CreateFrame("Button", nil, listInset)
		b:SetHeight(rowHeight)
		b:SetPoint("TOPLEFT", listInset, "TOPLEFT", 6, -6 - (i - 1) * rowHeight)
		b:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
		if CO then
			-- DragonUI's row: plate, gold selected plate over the icon, its hover, a favourite star on
			-- the icon's corner.
			local function plate(layer, coords, sublevel)
				local t = b:CreateTexture(nil, layer, nil, sublevel)
				t:SetTexture(CO.TEX.rows)
				t:SetTexCoord(unpack(coords))
				t:SetAllPoints(b)
				return t
			end
			plate("BACKGROUND", CO.ROW_COORDS.background)
			b.selectedBg = plate("ARTWORK", CO.ROW_COORDS.selected, 1)
			plate("HIGHLIGHT", CO.ROW_COORDS.highlight)
			b.icon = b:CreateTexture(nil, "BORDER")
			b.icon:SetSize(DUI_ROW_ICON, DUI_ROW_ICON)
			b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
			b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			b.star = b:CreateTexture(nil, "OVERLAY")
			b.star:SetSize(20, 20)
			b.star:SetPoint("TOPLEFT", b.icon, "TOPLEFT", -7, 7)
			b.star:SetTexture(CO.TEX.favorite)
			b.star:SetTexCoord(unpack(CO.FAV_COORD))
			b.star:Hide()
		else
			b.icon = b:CreateTexture(nil, "ARTWORK")
			b.icon:SetSize(32, 32)
			b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
		end
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", CO and 10 or 8, CO and -4 or -2)
		-- What it is limited to, left of the padlock.
		b.marks = J.CreateMarks(b, 16)
		b.marks:SetPoint("RIGHT", b, "RIGHT", CO and -32 or -20, 0)
		b.name:SetPoint("RIGHT", b.marks, "LEFT", -2, 0)
		b.name:SetJustifyH("LEFT")
		b.name:SetHeight(14) -- one line, ending in dots when it does not fit
		b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
		b.sub:SetPoint("RIGHT", b.marks, "LEFT", -2, 0)
		b.sub:SetJustifyH("LEFT")
		b.sub:SetHeight(12)
		b.lock = b:CreateTexture(nil, "OVERLAY")
		b.lock:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
		b.lock:SetSize(16, 16)
		b.lock:SetPoint("RIGHT", b, "RIGHT", CO and -14 or -2, 0)
		if not CO then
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
		b:SetScript("OnClick", function (self)
			local e = self.entry
			if not e then return end
			-- Tofu (C8): an item dropped on a toy's or tabard's row goes in its trophy slot.
			if info.trophy and J.CursorItem() then
				J.TrophyDeposit(kind, e)
				return
			end
			if IsModifiedClick("CHATLINK") then
				local link = info.item and J.ItemLink(e.id, J.EntryName(kind, e), e.quality)
					or (GetSpellLink and GetSpellLink(e.id))
				if link and not ChatEdit_InsertLink(link) then ChatFrame_OpenChat(link) end
				return
			end
			select(e)
		end)
		b:RegisterForDrag("LeftButton")
		b:SetScript("OnDragStart", function (self) pickup(self.entry) end)
		if info.trophy then
			b:SetScript("OnReceiveDrag", function (self) if self.entry then J.TrophyDeposit(kind, self.entry) end end)
		end
		b:SetScript("OnEnter", function (self)
			local e = self.entry
			if not e then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink(info.item and ("item:" .. e.id) or ("spell:" .. e.id))
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end

	local function summary(e)
		local parts = {}
		for _, src in ipairs(J.SOURCE) do
			if band(e.sources, src.bit) ~= 0 then table.insert(parts, src.name) end
		end
		if band(e.flags, J.ENTRY.UNOBTAINABLE) ~= 0 then return "|cff9d9d9dUnobtainable|r" end
		return table.concat(parts, ", ")
	end

	-- Tofu: as many rows as the pane holds, down to its bottom.
	local rowCount = 0
	local renderList
	renderList = function ()
		rowCount = J.FitRows(rows, listInset, rowHeight, makeRow, renderList)
		local offset = FauxScrollFrame_GetOffset(scroll)
		for i = 1, rowCount do
			local b = rows[i]
			local e = state.entries[offset + i]
			b.entry = e
			if e then
				b.icon:SetTexture(J.EntryIcon(kind, e))
				b.icon:SetDesaturated(not e.mine)
				if CO then b.icon:SetAlpha(e.mine and 1 or 0.35) end
				-- A pet's own name (mod-companion-auras); the row's tooltip still names the pet.
				b.name:SetText((kind == "pets" and J.CompanionCustomName(e)) or J.EntryName(kind, e) or ("item " .. e.id))
				if e.mine then
					local r, g, bl = J.QualityColor(e.quality)
					b.name:SetTextColor(r, g, bl)
				else
					b.name:SetTextColor(0.6, 0.6, 0.6)
				end
				local locked = J.EntryLocked(e)
				b.sub:SetText(locked and lockText(e.reqState) or summary(e))
				setShown(b.lock, locked)
				setShown(b.selectedBg, state.selected == e)
				if b.star then setShown(b.star, isFavorite(e)) end
				b.marks:SetEntry(e)
				b:Show()
			else
				b:Hide()
			end
		end
		FauxScrollFrame_Update(scroll, #state.entries, rowCount, rowHeight)
	end

	scroll:SetScript("OnVerticalScroll", function (self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, rowHeight, renderList)
	end)

	-- right: the selected one

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	local bigIcon = right:CreateTexture(nil, "ARTWORK")
	bigIcon:SetSize(40, 40)
	local title = right:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetJustifyH("LEFT")
	local star
	if CO then
		-- DragonUI's pane: the red and gold backdrop behind all of it, the icon in its gold ornament
		-- (where DragonUI pins it: 6px in, the icon hung off the ornament's opening) and the star.
		local backdrop = right:CreateTexture(nil, "BACKGROUND", nil, -4)
		backdrop:SetPoint("TOPLEFT", right, "TOPLEFT", 4, -4)
		backdrop:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -4, 4)
		backdrop:SetTexture(CO.TEX.modelBg)
		backdrop:SetTexCoord(unpack(CO.MODEL_BG_COORD))
		bigIcon:SetPoint("TOPLEFT", right, "TOPLEFT", 24, -21)
		bigIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		local layout = _G.DragonUI.LayoutGoldIconFrame
		if layout and _G.DragonUI.GOLD_ICON_FRAME then
			layout(right:CreateTexture(nil, "OVERLAY"), bigIcon, DUI_INFO_ICON)
		end
		title:SetPoint("LEFT", bigIcon, "RIGHT", 14, 8)
		if favKind then
			star = CreateFrame("Button", nil, right)
			star:SetSize(24, 24)
			star:SetPoint("TOPRIGHT", right, "TOPRIGHT", -14, -14)
			star.tex = star:CreateTexture(nil, "ARTWORK")
			star.tex:SetAllPoints(star)
			star.tex:SetTexture(CO.TEX.favorite)
			star.tex:SetTexCoord(unpack(CO.FAV_COORD))
			local glow = star:CreateTexture(nil, "HIGHLIGHT")
			glow:SetAllPoints(star)
			glow:SetTexture(CO.TEX.favorite)
			glow:SetTexCoord(unpack(CO.FAV_COORD))
			glow:SetBlendMode("ADD")
			glow:SetAlpha(0.4)
			J.SetTooltip(star, function (tip)
				tip:SetText("Favorite", 1, 0.82, 0)
				tip:AddLine("Keeps it at the top of the list, here and in DragonUI's window.", 1, 1, 1, true)
			end, "ANCHOR_LEFT")
			title:SetPoint("RIGHT", star, "LEFT", -8, 0)
			star:SetScript("OnClick", function ()
				local id = state.selected and favoriteId(state.selected)
				if not id then return end
				CO.ToggleFavorite(favKind, id)
				PlaySound("igMainMenuOptionCheckBoxOn")
				render()
			end)
		else
			title:SetPoint("RIGHT", right, "RIGHT", -12, 0)
		end
	else
		bigIcon:SetPoint("TOPLEFT", right, "TOPLEFT", 12, -12)
		title:SetPoint("TOPLEFT", bigIcon, "TOPRIGHT", 10, -2)
		title:SetPoint("RIGHT", right, "RIGHT", -12, 0)
	end
	-- The big icon drags onto an action bar too, as the list's rows do.
	local iconDrag = CreateFrame("Button", nil, right)
	iconDrag:SetAllPoints(bigIcon)
	iconDrag:RegisterForDrag("LeftButton")
	iconDrag:SetScript("OnDragStart", function () pickup(state.selected) end)
	J.SetTooltip(iconDrag, function (tip)
		local e = state.selected
		if not e then return end
		tip:SetHyperlink(info.item and ("item:" .. e.id) or ("spell:" .. e.id))
		if e.mine then tip:AddLine("Drag to place it on an action bar.", 0.6, 0.8, 1, true) end
	end, "ANCHOR_RIGHT")
	local subtitle = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	subtitle:SetPoint("RIGHT", right, "RIGHT", -12, 0)
	subtitle:SetJustifyH("LEFT")

	local SOURCES_HEIGHT = 190
	-- Tofu: Mounts and Pets give that room to the model; "Where to get it" is one line there until it's clicked.
	local FOLDED_HEIGHT = 26
	local foldable = not info.item

	-- Pets (mod-companion-auras): the aura it gives while it's out, one line under the subtitle.
	-- Hover for the spell's tooltip.
	local auraLine
	if kind == "pets" then
		auraLine = CreateFrame("Button", nil, right)
		auraLine:SetHeight(16)
		auraLine:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -4)
		auraLine:SetPoint("RIGHT", right, "RIGHT", -12, 0)
		auraLine.icon = auraLine:CreateTexture(nil, "ARTWORK")
		auraLine.icon:SetSize(14, 14)
		auraLine.icon:SetPoint("LEFT", auraLine, "LEFT", 0, 0)
		auraLine.text = auraLine:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		auraLine.text:SetPoint("LEFT", auraLine.icon, "RIGHT", 4, 0)
		auraLine.text:SetPoint("RIGHT", auraLine, "RIGHT", 0, 0)
		auraLine.text:SetJustifyH("LEFT")
		auraLine:SetScript("OnEnter", function (self)
			if not self.spell then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink("spell:" .. self.spell)
			GameTooltip:AddLine("While this companion is out." .. (self.rare and " A rare companion's is a little stronger." or ""),
				0.6, 0.8, 1, true)
			GameTooltip:Show()
		end)
		auraLine:SetScript("OnLeave", function () GameTooltip:Hide() end)
		auraLine:Hide()
	end

	-- Tofu: the space between the heading and "Where to get it", which the model fills; items leave a strip under theirs for the trophy slot and the buttons, and one above for what using them does.
	local stage = CreateFrame("Frame", nil, right)
	-- Below the gold ornament's flourishes with DragonUI (and below the pets' aura line).
	stage:SetPoint("TOPLEFT", right, "TOPLEFT", 8, CO and -86 or (kind == "pets" and -76 or -60))
	local STRIP = info.trophy and 54 or 36

	-- DragonUI's backdrop already runs behind the whole pane. An item without a model shows its icon on it.
	local model = J.CreateModelView(right, { backdrop = not CO, keepBackdrop = true })
	local function placeModel(top, bottom)
		model:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -top)
		model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, bottom)
	end
	placeModel(0, 0)

	local toyIcon = right:CreateTexture(nil, "ARTWORK")
	toyIcon:SetSize(96, 96)
	toyIcon:SetPoint("CENTER", stage, "CENTER", 0, 30)
	local toyText = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	toyText:SetWidth(380)

	-- Tofu (C8): the trophy slot. Drop the item on it (from the bags, bank, character or guild bank)
	-- to put it in for the whole account; click it to take it out into this character's bags.
	local trophySlot, trophyLabel
	if info.trophy then
		trophySlot = CreateFrame("Button", nil, right)
		trophySlot:SetSize(40, 40)
		trophySlot:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 8, 8)
		trophySlot:RegisterForClicks("LeftButtonUp")
		local bg = trophySlot:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(trophySlot)
		bg:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
		bg:SetTexCoord(0.15, 0.85, 0.15, 0.85)
		trophySlot.icon = trophySlot:CreateTexture(nil, "ARTWORK")
		trophySlot.icon:SetPoint("TOPLEFT", trophySlot, "TOPLEFT", 2, -2)
		trophySlot.icon:SetPoint("BOTTOMRIGHT", trophySlot, "BOTTOMRIGHT", -2, 2)
		local border = trophySlot:CreateTexture(nil, "OVERLAY")
		border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
		border:SetPoint("CENTER", trophySlot, "CENTER")
		border:SetSize(66, 66)
		local hl = trophySlot:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(trophySlot)
		hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
		hl:SetBlendMode("ADD")
		trophyLabel = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		trophyLabel:SetPoint("LEFT", trophySlot, "RIGHT", 8, 0)
		trophyLabel:SetWidth(230)
		trophyLabel:SetJustifyH("LEFT")
		trophySlot:SetScript("OnReceiveDrag", function ()
			if state.selected then J.TrophyDeposit(kind, state.selected) end
		end)
		trophySlot:SetScript("OnClick", function ()
			local e = state.selected
			if not e then return end
			if J.CursorItem() then
				J.TrophyDeposit(kind, e)
			elseif J.Trophy(e) then
				J.TrophyWithdraw(kind, e)
			end
		end)
		J.SetTooltip(trophySlot, function (tip)
			local e = state.selected
			if not e then return end
			local t = J.Trophy(e)
			if t then
				tip:SetHyperlink("item:" .. e.id)
				tip:AddLine(" ")
				tip:AddLine("In its trophy slot: collected for the whole account.", 0.4, 1, 0.4, true)
				tip:AddLine("Put in by " .. (t.by ~= "" and t.by or "a character") .. (t.at > 0 and (" on " .. date("%m/%d/%y", t.at)) or "") .. ".", 1, 1, 1, true)
				if J.trophyChallenges ~= "" then
					tip:AddLine("You're on a challenge (" .. J.trophyChallenges .. "): this character can take it out once it finishes.", 1, 0.3, 0.3, true)
				else
					tip:AddLine("Click to take it out into your bags (it stops counting as collected).", 0.6, 0.8, 1, true)
				end
			else
				tip:SetText("Trophy slot", 1, 0.82, 0)
				tip:AddLine("Drag your " .. (J.EntryName(kind, e) or "item") .. " here from your bags, bank, character or the guild bank to collect it. "
					.. "It leaves your bags and stays here for the whole account; any of your characters that can use it can take it out.", 1, 1, 1, true)
			end
		end, "ANCHOR_RIGHT")
	end

	-- Summon (mounts, pets) or Use (toys, a secure button so the item can be used).
	local action = J.CreateButton(right, "Summon", 110, 24)
	action:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -6, 6)
	-- The model takes the mouse (drag to turn) and in the client it ends up above this button,
	-- a sibling made after it: clicks on Summon turned the model instead. So the button sits a
	-- level above the model, re-pinned on every render in case the window is re-levelled.
	local auto
	local function raiseAction()
		action:SetFrameLevel(model:GetFrameLevel() + 1)
		if auto then auto:SetFrameLevel(model:GetFrameLevel() + 1) end
	end
	raiseAction()
	action:SetScript("OnClick", function ()
		local e = state.selected
		local c = e and J.CompanionNow(kind, e)
		if not c then return end
		if kind == "mounts" and IsMounted and IsMounted() then
			Dismount()
		elseif c.active then
			DismissCompanion(info.companion)
		else
			CallCompanion(info.companion, c.index)
		end
		J.Debounce("collection-companions", 0.5, function () J.Fire("COMPANIONS") end)
	end)

	-- One not collected yet: make it the character's goal, and the tracker (GoalTracker.lua) shows
	-- where to go for it while they play. Where Summon is for one they have.
	local goalButton = J.CreateButton(right, "Set as goal", 110, 24)
	goalButton:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -6, 6)
	goalButton:SetScript("OnClick", function ()
		local e = state.selected
		if not e then return end
		J.SetGoal(kind, not J.GoalIs(kind, e) and e or nil)
	end)
	J.SetTooltip(goalButton, function (tip)
		local e = state.selected
		if e and J.GoalIs(kind, e) then
			tip:SetText("Stop tracking", 1, 1, 1)
			tip:AddLine("Takes it off your screen.", 1, 0.82, 0, true)
		else
			tip:SetText("Set as goal", 1, 1, 1)
			tip:AddLine("Shows it on your screen while you play: where to get it next, and how close you are. "
				.. "Click the tracker to come back here.", 1, 0.82, 0, true)
		end
	end, "ANCHOR_TOP")
	local function syncGoal()
		local e = state.selected
		goalButton:SetFrameLevel(model:GetFrameLevel() + 1)
		-- (Not for consumables: their Use button sits where this one does.)
		local can = e and not info.consumable and not e.mine and band(e.flags, J.ENTRY.UNOBTAINABLE) == 0 and J.Usable(e)
		setShown(goalButton, can)
		if can then goalButton:SetText(J.GoalIs(kind, e) and "Stop tracking" or "Set as goal") end
	end

	-- Pets (mod-companion-auras): name one you have, or give it its normal name back.
	local rename, resetName
	local function syncRename()
		if not rename then return end
		local e = state.selected
		local can = e and e.mine and J.CompanionAura(e) ~= nil
		rename:SetFrameLevel(model:GetFrameLevel() + 1)
		resetName:SetFrameLevel(model:GetFrameLevel() + 1)
		setShown(rename, can)
		setShown(resetName, can and J.CompanionCustomName(e) ~= nil)
	end
	if kind == "pets" then
		rename = J.CreateButton(right, "Rename", 80, 22)
		-- Top left of the model: the bottom holds the turn and zoom buttons, Auto-summon, and Summon.
		rename:SetPoint("TOPLEFT", stage, "TOPLEFT", 6, -6)
		rename:SetScript("OnClick", function ()
			local e = state.selected
			if e then StaticPopup_Show("JOURNAL_RENAME_COMPANION", J.EntryName(kind, e) or "", nil, e) end
		end)
		J.SetTooltip(rename, function (tip)
			tip:SetText("Rename", 1, 1, 1)
			tip:AddLine("Give this companion its own name: one word, letters only, up to 12. "
				.. "Everyone nearby sees it. (.petname does the same for the one you have out.)", 1, 0.82, 0, true)
		end, "ANCHOR_TOP")
		resetName = J.CreateButton(right, "Reset name", 90, 22)
		resetName:SetPoint("LEFT", rename, "RIGHT", 4, 0)
		resetName:SetScript("OnClick", function ()
			if state.selected then J.RenameCompanion(state.selected, nil) end
		end)
		J.SetTooltip(resetName, function (tip)
			tip:SetText("Reset name", 1, 1, 1)
			tip:AddLine("Gives it its normal name back.", 1, 0.82, 0, true)
		end, "ANCHOR_TOP")
		rename:Hide()
		resetName:Hide()
	end

	-- Pets: pick the one that comes out on its own, left of Summon.
	if kind == "pets" then
		auto = J.CreateCheck(right, "Auto-summon")
		auto:SetPoint("RIGHT", action, "LEFT", -(auto.label:GetStringWidth() + 12), 0)
		auto:SetScript("OnClick", function (self)
			local e = state.selected
			if not e then return end
			sendAutoSummon("S:" .. (self:GetChecked() and e.id or 0))
		end)
		J.SetTooltip(auto, function (tip)
			tip:SetText("Auto-summon", 1, 1, 1)
			tip:AddLine("Comes out on its own whenever you have no pet: after logging in, zoning, dying or a flight. "
				.. "Dismiss it and it stays away until you summon a pet again.", 1, 0.82, 0, true)
		end, "ANCHOR_TOP")
		raiseAction()
	end

	-- A secure button makes every frame it sits in protected, and the journal would then be
	-- blocked from closing or switching tabs in combat. So it sits on UIParent, over the
	-- model, and is only moved, shown or hidden out of combat; in combat it isn't there.
	local use
	local function syncUse()
		if not use or InCombatLockdown() then return end
		local e = state.selected
		if e and (e.mine or info.consumable or info.trophy) and J.ItemInBags(kind, e) and panel:IsVisible() and right:IsVisible() and not J.NoticeShown() then
			use:SetAttribute("item", "item:" .. e.id)
			-- A trinket (Orb of Deception) is put on first: using it from the bags equips it.
			local equip = IsEquippableItem and IsEquippableItem(e.id) and not (IsEquippedItem and IsEquippedItem(e.id))
			use:SetText(equip and "Equip" or "Use")
			use:ClearAllPoints()
			use:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -6, 6)
			use:Show()
		else
			use:Hide()
			use:ClearAllPoints()
		end
	end
	if info.item then
		use = CreateFrame("Button", J.UniqueName("ToyUse"), UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
		use:SetSize(110, 24)
		use:SetText("Use")
		use:SetFrameStrata("DIALOG")
		use:SetAttribute("type", "item")
		do local D = J.Dragon() if D then D.SkinRedButton(use) end end
		use:Hide()
		local combat = CreateFrame("Frame")
		combat:RegisterEvent("PLAYER_REGEN_DISABLED")
		combat:RegisterEvent("PLAYER_REGEN_ENABLED")
		combat:SetScript("OnEvent", function (self, event)
			-- REGEN_DISABLED comes just before the lockdown starts: the last chance to hide it,
			-- and to let go of the stage, so the journal never has a protected frame anchored
			-- to it while in combat.
			if event == "PLAYER_REGEN_DISABLED" then
				use:Hide()
				use:ClearAllPoints()
			else
				syncUse()
			end
		end)
		panel:HookScript("OnHide", syncUse)
		J.frame:HookScript("OnHide", syncUse)
		-- It draws above the window, so it waits for the Work in Progress notice to close.
		J.On("NOTICE_CLOSED", syncUse)
	end

	local sourcesTitle = right:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	sourcesTitle:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 4, -8)
	sourcesTitle:SetText("Where to get it")
	local foldMark
	if foldable then
		foldMark = right:CreateTexture(nil, "ARTWORK")
		foldMark:SetSize(14, 14)
		foldMark:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 2, -7)
		sourcesTitle:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 20, -8)
	end
	local mapNote = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	mapNote:SetPoint("LEFT", sourcesTitle, "RIGHT", 12, 0)
	mapNote:SetPoint("RIGHT", right, "RIGHT", -12, 0)
	mapNote:SetJustifyH("LEFT")

	local sourceScroll = J.CreateScrollArea(right)
	sourceScroll:SetPoint("TOPLEFT", sourcesTitle, "BOTTOMLEFT", -4, -6)
	sourceScroll:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -28, 8)
	sourceScroll:SetScript("OnMouseWheel", function (self, delta)
		local max = math.max(0, self.content:GetHeight() - self:GetHeight())
		self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
	end)

	-- The folded line says the first source and how many more there are.
	local summary = ""
	local function layoutSources()
		local folded = foldable and not JournalDB.sourcesOpen
		stage:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -8, folded and FOLDED_HEIGHT + 4 or SOURCES_HEIGHT + 8)
		setShown(sourceScroll, not folded)
		if foldMark then
			foldMark:SetTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
			mapNote:SetText(folded and summary or "")
		end
	end
	layoutSources()
	if foldable then
		mapNote:SetHeight(12)
		local fold = CreateFrame("Button", nil, right)
		right.fold = fold
		fold:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 0, -3)
		fold:SetPoint("TOPRIGHT", stage, "BOTTOMRIGHT", 0, -3)
		fold:SetHeight(22)
		local hl = fold:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(fold)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		hl:SetVertexColor(1, 1, 1, 0.4)
		fold:SetScript("OnClick", function ()
			JournalDB.sourcesOpen = not JournalDB.sourcesOpen or nil
			layoutSources()
			-- A list laid out while it was hidden has its width only now.
			render()
		end)
		J.SetTooltip(fold, function (tip)
			tip:SetText("Where to get it", 1, 1, 1)
			tip:AddLine(JournalDB.sourcesOpen and "Click to fold it away and give the model the room." or "Click to see every way to get it.", 1, 0.82, 0, true)
		end, "ANCHOR_TOP")
	end

	local function makeSourceRow()
		local b = CreateFrame("Button", nil, sourceScroll.content)
		b:SetHeight(34)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(22, 22)
		b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -4)
		b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 30, -3)
		b.title:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.title:SetJustifyH("LEFT")
		b.detail = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.detail:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -2)
		b.detail:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.detail:SetJustifyH("LEFT")
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		hl:SetVertexColor(1, 1, 1, 0.4)
		b:SetScript("OnClick", function (self)
			local s, e = self.source, state.selected
			if not s or not e then return end
			if s.kind == "I" then
				if J.HandleItemClick(s.item) then return end
			elseif (s.kind == "D" or s.kind == "G") and s.instance and s.instance > 0 then
				J.OpenInstance(s.instance, { boss = s.boss and s.boss > 0 and s.boss or nil, tab = "loot", variant = s.variant })
				return
			elseif s.kind == "A" then
				if not AchievementFrame and AchievementFrame_LoadUI then AchievementFrame_LoadUI() end
				if AchievementFrame and AchievementFrame_SelectAchievement then
					ShowUIPanel(AchievementFrame)
					AchievementFrame_SelectAchievement(s.achievement)
				end
				return
			end
			if s.placed then
				J.ShowSourceOnMap(kind, e, s, function (where)
					if state.selected ~= e then return end
					mapNote:SetText(where and ("|cff66ff66Flagged on your map:|r " .. where) or "|cff9d9d9dNot on any map the journal knows|r")
				end)
			end
		end)
		b:SetScript("OnEnter", function (self)
			local s = self.source
			if not s then return end
			if s.kind == "I" then
				J.ShowItemTooltip(self, s.item)
			elseif s.kind == "C" then
				if s.recipe then
					J.ShowItemTooltip(self, s.recipe)
				else
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:SetHyperlink("spell:" .. s.spell)
					GameTooltip:Show()
				end
			elseif s.kind == "S" then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText("Coin Shop", 1, 1, 1)
				GameTooltip:AddLine("Open the Shop tab in the realm's launcher and buy it there with Tarnished Undermine "
					.. "Reals. Bosses of high-level dungeons and raids give them, and you get a couple each day "
					.. "for logging in.", 1, 0.82, 0, true)
				GameTooltip:Show()
			elseif s.placed or (s.instance and s.instance > 0) then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self.title:GetText() or "")
				GameTooltip:AddLine(s.instance and s.instance > 0 and "Click to open it in the dungeon journal."
					or "Click to flag it on your map.", 0.8, 0.8, 0.8)
				GameTooltip:Show()
			end
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end
	local sourceRows = J.CreatePool(makeSourceRow)
	local sourcesEmpty = sourceScroll.content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	sourcesEmpty:SetPoint("TOPLEFT", sourceScroll.content, "TOPLEFT", 4, -4)

	local function renderSources(e)
		sourceRows:Reset()
		summary = ""
		mapNote:SetText("")
		sourcesEmpty:SetText("Loading...")
		sourcesEmpty:Show()
		J.LoadSources(kind, e, function (list)
			if state.selected ~= e then return end
			sourceRows:Reset()
			if not list or #list == 0 then
				sourcesEmpty:SetText(list and "Nothing on this realm gives it" or "Couldn't ask the server")
				sourcesEmpty:Show()
				summary = "|cff9d9d9d" .. sourcesEmpty:GetText() .. "|r"
				layoutSources()
				sourceScroll:SetContentHeight(20)
				return
			end
			sourcesEmpty:Hide()
			local function layout(live)
				sourceRows:Reset()
				local y = 0
				for i, s in ipairs(list) do
					local b = sourceRows:Get()
					b.source = s
					local t, detail, icon = describe(s, live)
					if i == 1 and foldable then
						summary = (t or "") .. (#list > 1 and ("  |cff9d9d9dand " .. #list - 1 .. " more|r") or "")
						if not JournalDB.sourcesOpen then layoutSources() end
					end
					b.title:SetText(t)
					b.detail:SetText(detail or "")
					b.icon:SetTexture(icon)
					setShown(b.icon, icon ~= nil)
					local h = (detail and detail ~= "") and 34 or 22
					b:SetHeight(h)
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", sourceScroll.content, "TOPLEFT", 0, -y)
					b:SetPoint("RIGHT", sourceScroll.content, "RIGHT", 0, 0)
					y = y + h + 2
				end
				sourceScroll:SetContentHeight(y)
			end
			layout(nil)
			-- The coin shop and Black Market rows fill in what you have and what's up for bid.
			for _, s in ipairs(list) do
				if s.kind == "S" or s.kind == "B" then
					J.LoadLive(kind, e, function (live)
						if live and state.selected == e and state.sourcesFor == e then layout(live) end
					end)
					break
				end
			end
		end)
	end

	local function renderDetail()
		local e = state.selected
		setShown(right, e ~= nil)
		if not e then syncUse() return end
		local name = J.EntryName(kind, e) or ("item " .. e.id)
		local custom = kind == "pets" and J.CompanionCustomName(e)
		bigIcon:SetTexture(J.EntryIcon(kind, e))
		title:SetText(custom or name)
		local r, g, b = J.QualityColor(e.quality)
		title:SetTextColor(r, g, b)
		local bits = {}
		if custom then table.insert(bits, name) end
		if kind == "mounts" then
			local flying, scaling = band(e.flags, J.ENTRY.FLYING) ~= 0, band(e.flags, J.ENTRY.SCALING) ~= 0
			table.insert(bits, scaling and "Ground and flying mount" or flying and "Flying mount" or "Mount")
		end
		if band(e.flags, J.ENTRY.ALLIANCE) ~= 0 then table.insert(bits, "|cff4080ffAlliance only|r") end
		if band(e.flags, J.ENTRY.HORDE) ~= 0 then table.insert(bits, "|cffff4040Horde only|r") end
		if band(e.flags, J.ENTRY.CLASS) ~= 0 and e.classMask ~= 0 then
			local names = {}
			for id = 1, 11 do
				if band(e.classMask, 2 ^ (id - 1)) ~= 0 and className(id) then table.insert(names, className(id)) end
			end
			if #names > 0 then table.insert(bits, table.concat(names, ", ") .. " only") end
		end
		if info.trophy and J.UsedUpKind(e) then
			table.insert(bits, e.mine and "|cff66ff66Collected|r (used by one of your characters)" or "|cff9d9d9dNot collected|r (use one to collect it)")
		elseif info.trophy then
			-- Tofu (C8): collected while it sits in its trophy slot; where the account holds one otherwise.
			local t = J.Trophy(e)
			if t then
				table.insert(bits, "|cff66ff66Collected|r (in its trophy slot" .. (t.by ~= "" and (", put in by " .. t.by) or "") .. ")")
			else
				local held, owner
				if info.held and not J.UsedUpKind(e) then held, owner = J.ToyState(e)
				elseif (GetItemCount(e.id) or 0) > 0 then held = 1
				elseif (GetItemCount(e.id, true) or 0) > 0 then held = 0 end
				if held == 1 then
					table.insert(bits, "|cff9d9d9dNot collected|r (in your bags: drag it to its trophy slot)")
				elseif held == 0 then
					table.insert(bits, "|cff9d9d9dNot collected|r (in your bank: drag it to its trophy slot)")
				elseif held == 2 then
					table.insert(bits, "|cff9d9d9dNot collected|r (" .. (owner or "another character") .. " has one)")
				else
					table.insert(bits, "|cff9d9d9dNot collected|r")
				end
			end
		else
			table.insert(bits, e.mine and ("|cff66ff66" .. (info.have or "Collected") .. "|r")
				or ("|cff9d9d9d" .. (info.missing or "Not collected") .. "|r"))
		end
		if kind == "pets" and J.autoSummon == e.id then table.insert(bits, "|cff66ccffAuto-summoned|r") end
		if J.EntryLocked(e) then table.insert(bits, lockText(e.reqState)) end
		subtitle:SetText(table.concat(bits, " - "))
		if auraLine then
			local spell, rare = J.CompanionAura(e)
			local spellName, spellIcon
			if spell then spellName, _, spellIcon = GetSpellInfo(spell) end
			if spellName then
				local desc = J.SpellDescription(spell)
				auraLine.spell, auraLine.rare = spell, rare
				auraLine.icon:SetTexture(spellIcon)
				auraLine.text:SetText("|cffffd200" .. spellName .. "|r" .. (rare and " |cff0070ddRare|r" or "")
					.. (desc and ("  " .. desc) or ""))
				auraLine:Show()
			else
				auraLine.spell = nil
				auraLine:Hide()
			end
		end

		if trophySlot then
			local t = J.Trophy(e)
			setShown(trophySlot, not J.UsedUpKind(e))
			setShown(trophyLabel, not J.UsedUpKind(e))
			trophySlot.icon:SetTexture(J.ItemIcon(e.id))
			trophySlot.icon:SetDesaturated(t == nil)
			trophySlot.icon:SetAlpha(t and 1 or 0.3)
			trophySlot:SetFrameLevel(model:GetFrameLevel() + 2)
			if t then
				trophyLabel:SetText("|cff66ff66In its trophy slot.|r Click to take it out.")
			else
				trophyLabel:SetText("Drag your " .. (J.EntryName(kind, e) or "item") .. " here to collect it.")
			end
		end
		if info.item then
			local how, what = itemModel(e)
			local text = J.ItemUseText and J.ItemUseText(e.id) or ""
			toyText:SetText(text)
			toyText:Show()
			toyText:ClearAllPoints()
			setShown(toyIcon, not how)
			if how then
				-- The icon is beside the name.
				toyText:SetPoint("TOP", stage, "TOP", 0, -2)
				placeModel(text ~= "" and (toyText:GetStringHeight() or 0) + 8 or 0, STRIP)
				model:Show()
			else
				toyIcon:SetTexture(J.ItemIcon(e.id))
				toyText:SetPoint("TOP", toyIcon, "BOTTOM", 0, -14)
				model:Hide()
				placeModel(0, 0)
			end
			if how == "creature" then
				J.ShowCreature(model, what)
			elseif how == "worn" then
				-- Drawn again for every bag change: the character is only loaded for another item, or after it was hidden.
				local key = "item:" .. e.id
				if model.playerKey ~= key or not model.mvEntry then J.ShowPlayer(model, key, wear(e.id, what), what == "INVTYPE_CLOAK" and 0.5 + math.pi or nil) end
			end
			action:Hide()
			syncUse()
		else
			toyIcon:Hide()
			toyText:Hide()
			model:Show()
			-- One you haven't collected still shows, dimmed and with a padlock.
			J.ShowCreature(model, e.creature, not e.mine)
			local c = J.Companion(kind, e)
			raiseAction()
			setShown(action, c ~= nil)
			if auto then
				setShown(auto, c ~= nil and J.autoSummon ~= nil)
				auto:SetChecked(J.autoSummon == e.id)
			end
			if star then
				setShown(star, c ~= nil and c.creature ~= nil)
				local fav = isFavorite(e)
				star.tex:SetDesaturated(not fav)
				star.tex:SetAlpha(fav and 1 or 0.75)
			end
			if c then
				local mounted = kind == "mounts" and IsMounted and IsMounted()
				action:SetText((c.active or mounted) and (kind == "mounts" and "Dismount" or "Dismiss") or "Summon")
			end
		end
		syncGoal()
		syncRename()
		if state.sourcesFor ~= e then
			state.sourcesFor = e
			renderSources(e)
		end
	end

	render = function ()
		local problem, sub = J.ServerStatus()
		if not problem and not J.Has(J.HELLO_COLLECTIONS) then
			problem, sub = "This realm doesn't list " .. info.name:lower() .. " yet",
				"The realm's journal module has its collections turned off (Journal.Collections.Enable)."
		end
		if problem then
			body:Hide()
			status:SetText(problem)
			statusSub:SetText(sub or "")
			status:Show()
			statusSub:Show()
			return
		end
		status:Hide()
		statusSub:Hide()
		if not state.catalog then
			body:Hide()
			status:SetText("Loading " .. info.name:lower() .. "...")
			status:Show()
			return
		end
		body:Show()
		-- Tofu: a search looks through every category, and one with nothing in the view gives way to all of them.
		local order, searching = J.CollectionOrder(kind), (search:GetText() or "") ~= ""
		local tree, byId = J.CollectionTree(kind, order, state.catalog)
		local category = not searching and byId[choice[order] or "all"] or byId.all
		rail:Set(tree, not searching and category.id or nil, state.revealCategory)
		state.revealCategory = nil
		local have, total
		state.entries, have, total = J.FilteredEntries(kind, state.catalog, search:GetText(), category.id)
		if favKind and not J.CollectionSort(kind) then
			-- Favourites first, the rest in the order they came: DragonUI's window sorts the same way.
			-- Not when sorting by Newest / Oldest, which is asked for to see that order.
			local favs, rest = {}, {}
			for _, e in ipairs(state.entries) do table.insert(isFavorite(e) and favs or rest, e) end
			for _, e in ipairs(rest) do table.insert(favs, e) end
			state.entries = favs
		end
		for _, o in ipairs(SORTS) do if o[1] == J.CollectionSort(kind) then sortButton:SetText(o[3]) end end
		-- The trophy kinds count for the account; the rest is this character's in every view, and says so.
		local label = (info.trophy or J.ViewFor(kind) == "C") and (info.have or "Collected") or "This character"
		count:SetText(string.format("%s: |cffffffff%d|r / %d", label, category.done, category.total))
		reportProgress(kind, have, total)
		if not state.selected and JournalCharDB.collectionSelected then
			state.selected = entryById(JournalCharDB.collectionSelected[kind] or -1)
		end
		-- A selection the filters now hide gives way to the first one shown.
		local listed
		for i, e in ipairs(state.entries) do if e == state.selected then listed = i break end end
		if not listed then state.selected = state.entries[1] end
		local revealAt = state.reveal and listed
		state.reveal = nil
		if #state.entries == 0 then
			empty:SetText(total == 0 and ("No " .. info.name:lower() .. " on this realm") or "Nothing matches the filters")
			empty:Show()
		else
			empty:Hide()
		end
		renderList()
		-- Opened on one entry: scroll the list to it when it's out of view. Through the scroll bar,
		-- after renderList has set its range, so the bar and the rows agree.
		if revealAt then
			local offset = FauxScrollFrame_GetOffset(scroll)
			if revealAt <= offset or revealAt > offset + rowCount then
				offset = math.max(0, math.min(revealAt - 1, #state.entries - rowCount))
				FauxScrollFrame_SetOffset(scroll, offset)
				local bar = _G[scrollName .. "ScrollBar"]
				if bar then bar:SetValue(offset * rowHeight) end
				renderList()
			end
		end
		renderDetail()
	end

	local function load()
		if J.ServerStatus() or not J.Has(J.HELLO_COLLECTIONS) then render() return end
		J.Fire("COMPANIONS")
		if info.item then J.RefreshToys() end
		if info.trophy then J.RefreshTrophies() end
		if kind == "pets" and J.autoSummon == nil then sendAutoSummon("G") end
		if kind == "pets" and not J.HasCompanionAuras() then J.SyncCompanions() end
		if state.catalog then render() return end
		render()
		J.LoadCatalog(kind, function (catalog)
			if not catalog then
				status:SetText("The " .. info.name:lower() .. " couldn't be loaded")
				statusSub:SetText("Try again in a moment with /journal refresh.")
				status:Show()
				statusSub:Show()
				return
			end
			state.catalog = catalog
			render()
		end)
	end

	local lastText = ""

	-- Tofu: lists a category; a pick also ends the search.
	pickCategory = function (id)
		choice[J.CollectionOrder(kind)] = id
		if (search:GetText() or "") ~= "" then
			lastText = ""
			search:SetText("")
			search:ClearFocus()
		end
		FauxScrollFrame_SetOffset(scroll, 0)
		local bar = _G[scrollName .. "ScrollBar"]
		if bar then bar:SetValue(0) end
		render()
	end

	-- Tofu: goes to a category that lists the entry, unless the one shown does.
	local function showCategoryOf(e)
		local order = J.CollectionOrder(kind)
		if not e or J.InCategory(kind, choice[order], e) then return end
		choice[order] = J.CategoryHome(kind, order, e)
		state.revealCategory = true
	end

	search:SetScript("OnTextChanged", function (self)
		local text = self:GetText() or ""
		setShown(self.hint, text == "" and not self:HasFocus())
		if text == lastText then return end
		lastText = text
		J.Debounce("collection-search-" .. kind, 0.2, function ()
			FauxScrollFrame_SetOffset(scroll, 0)
			local bar = _G[scrollName .. "ScrollBar"]
			if bar then bar:SetValue(0) end
			render()
		end)
	end)
	search:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	search:SetScript("OnEditFocusLost", function (self) setShown(self.hint, (self:GetText() or "") == "") end)

	local function shown() return panel:IsVisible() end
	local function relist()
		if not shown() then return end
		FauxScrollFrame_SetOffset(scroll, 0)
		render()
	end
	J.On("COLLECTION_SORT", function (k) if k == kind then relist() end end)
	J.On("FILTER_CHANGED", function (scope) if scope == kind then relist() end end)
	J.On("MASTER_VIEW", relist)
	J.On("COLLECTION_OWNED", function (k) if k == kind and shown() then render() end end)
	J.On("ITEM_INFO", function () if shown() then render() end end)
	J.On("SECTION_SERVER", function () if shown() then load() end end)
	J.On("CACHE_RESET", function ()
		state.catalog, state.selected, state.sourcesFor = nil, nil, nil
		if shown() then load() end
	end)
	J.On("LOCKOUTS_CHANGED", function () if shown() then render() end end)
	if kind == "pets" then
		J.On("AUTO_SUMMON", function () if shown() then render() end end)
		J.On("COMPANION_AURAS", function () if shown() then render() end end)
	end
	J.On("GOAL_CHANGED", function () if shown() then syncGoal() end end)
	-- The goal tracker and LearnedAlert's New Mount toast open the tab on one entry: show it,
	-- whatever the search box held, scrolled into view.
	J.On("COLLECTION_SELECT", function (k, id)
		if k ~= kind then return end
		JournalCharDB.collectionSelected = JournalCharDB.collectionSelected or {}
		JournalCharDB.collectionSelected[kind] = id
		state.selected = entryById(id)
		state.reveal = true
		showCategoryOf(state.selected)
		-- Cleared without the search's debounce, which would scroll the list back to the top.
		lastText = ""
		if (search:GetText() or "") ~= "" then search:SetText("") end
		-- A view or a filter that would hide it gives way. Owned read from the client's list now: the toast can beat the COMPANIONS refresh.
		local e, view = state.selected, J.ViewFor(kind)
		local mine
		if info.item then mine = J.Owned(kind, { id = id }) else mine = J.CompanionNow(kind, { id = id }) ~= nil end
		if e and not J.InView(e, view) and not (mine and view == "C") then J.SetMasterView("E") end
		J.SetFilterShown(kind, mine and "collected" or "missing", true)
		if e and not mine and band(e.flags, J.ENTRY.UNOBTAINABLE) ~= 0 then J.SetFilterShown(kind, "unobtainable", true) end
		for _, c in ipairs(J.FilterOf(kind)) do
			if (c.any or c.key == "locked") and not J.FilterShown(kind, c.key) then J.SetFilterShown(kind, c.key, true) end
		end
		-- The redraws those caused may have picked another one.
		state.selected, state.reveal = e, true
		if shown() then render() end
	end)

	-- Tofu: the Back button.
	J.RegisterPlace(kind, {
		get = function () return state.selected and { id = state.selected.id, name = J.EntryName(kind, state.selected) } or nil end,
		set = function (p)
			local e = entryById(p.id)
			if not e or e == state.selected then return end
			state.reveal = true
			showCategoryOf(e)
			select(e)
		end,
	})

	return load
end

-- What an item does when used: the green "Use:" lines of its tooltip.
local scanTip = CreateFrame("GameTooltip", "JournalToyScanTooltip", nil, "GameTooltipTemplate")
function J.ItemUseText(item)
	scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
	scanTip:ClearLines()
	scanTip:SetHyperlink("item:" .. item)
	local parts = {}
	for i = 2, scanTip:NumLines() do
		local line = _G["JournalToyScanTooltipTextLeft" .. i]
		local text = line and line:GetText()
		if text and text ~= "" then
			local r, g, b = line:GetTextColor()
			if g and g > 0.9 and r < 0.2 and b < 0.2 then table.insert(parts, text) end
		end
	end
	return #parts > 0 and table.concat(parts, "\n") or nil
end

-- For other addons (LearnedAlert's New Mount and New Pet toasts): opens the tab on one entry, by
-- spell (mounts, pets) or item (toys). kind: "mounts", "pets", "toys", or the client's "MOUNT" /
-- "CRITTER". False when the realm has no collections to show, so the caller can open its own.
local KIND_ALIASES = { MOUNT = "mounts", CRITTER = "pets" }
function Journal.ShowCollection(kind, id)
	kind = KIND_ALIASES[kind] or kind
	if not J.KINDS[kind] or J.ServerStatus() or not J.Has(J.HELLO_COLLECTIONS) then return false end
	J.RememberPlace(kind)
	if not Journal.OpenTab(kind) then return false end
	if id then J.Fire("COLLECTION_SELECT", kind, id) end
	return true
end

-- Tofu (C15): Curiosities and Trophy Fish in the row of sub-tabs, after Tabards and Shirts, unless TofuTabs.lua has them.
for _, top in ipairs(J.TOP_TABS or {}) do
	if top.key == "collections" and not J.TAB_GROUP.curiosities then
		local at = #top.subs
		for i, key in ipairs(top.subs) do if key == "appearance" then at = i end end
		table.insert(top.subs, at + 1, "curiosities")
		table.insert(top.subs, at + 2, "fish")
		for rank, key in ipairs(top.subs) do J.TAB_GROUP[key] = { top = top.key, rank = rank } end
	end
end

for _, def in ipairs({
	{ key = "mounts", order = 30, icon = "Interface\\Icons\\Ability_Mount_RidingHorse" },
	{ key = "pets", order = 40, icon = "Interface\\Icons\\INV_Box_PetCarrier_01" },
	{ key = "toys", order = 50, icon = "Interface\\Icons\\INV_Misc_Toy_10" },
	-- Tofu: right after Toys.
	{ key = "consumables", order = 55, icon = "Interface\\Icons\\INV_Misc_Food_15" },
	-- Tofu (C8): after Consumables.
	{ key = "appearance", order = 57, icon = "Interface\\Icons\\INV_Shirt_GuildTabard_01" },
	-- Tofu (C15): after Tabards and Shirts.
	{ key = "curiosities", order = 58, icon = "Interface\\Icons\\INV_Misc_Bone_ElfSkull_01" },
	{ key = "fish", order = 59, icon = "Interface\\Icons\\INV_Misc_Fish_35" },
}) do
	local load
	J.AddSection({
		key = def.key, name = J.KINDS[def.key].name, order = def.order, icon = def.icon,
		build = function (panel) load = buildTab(def.key, panel) end,
		onShow = function () if load then load() end end,
	})
	provideProgress(def.key)
end
