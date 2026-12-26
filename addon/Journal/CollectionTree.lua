-- Tofu: the sidebar of the Collections pages (Mounts, Pets, Toys, Consumables, Tabards and Shirts, Curiosities, Trophy Fish): the categories of each page, and the three ways its Organize button sorts them (claude/cj/collections.md, Categories). Which type an entry is comes with the catalog (world table mod_forever_journal_tofu_collections_category, written by tools/build_collection_categories.py); its sources and expansion from what the catalog had already. The list at the left is core's sidebar (J.CreateRail).
--
--   J.COLLECTION_ORDERS                       { { key, name, tip } }: T by type, S by source, E by expansion
--   J.CollectionOrder(kind)                   the order the character picked for a page
--   J.CollectionTree(kind, order, catalog)    the sidebar's tree for the view shown, and its rows by id; only what has entries is in it
--   J.InCategory(kind, id, entry)             whether a category (a row's id) lists an entry; "all" lists every one
--   J.CategoryHome(kind, order, entry)        the id of the first category that lists an entry
-- A group of one category gives way to it. The bars count the view, whatever the Filter hides.

local J = Journal
local band = bit.band
local ICONS = "Interface\\Icons\\"

J.COLLECTION_ORDERS = {
	{ key = "T", name = "By type", tip = "What each one is." },
	{ key = "S", name = "By source", tip = "Where each one comes from. One with several sources is listed under each of them." },
	{ key = "E", name = "By expansion", tip = "Which part of the progression opens each one on this server." },
}

-- { key, name, icon, { the same } }. A group has no entries of its own.
local OTHER = { "other", "Miscellaneous", "INV_Misc_Bag_08" }
local TYPES = {
	mounts = {
		{ "horse", "Horses", "Ability_Mount_RidingHorse" },
		{ "g-prowl", "Wolves, Cats, and Bears", "Ability_Mount_WhiteTiger", {
			{ "wolf", "Wolves", "Ability_Mount_BlackDireWolf" }, { "cat", "Big Cats", "Ability_Mount_WhiteTiger" }, { "bear", "Bears", "Ability_Hunter_Pet_Bear" } } },
		{ "g-pack", "Kodos, Rams, and Raptors", "Ability_Mount_Kodo_03", {
			{ "kodo", "Kodos and Bulls", "Ability_Mount_Kodo_03" }, { "ram", "Rams and Goats", "Ability_Mount_MountainRam" }, { "raptor", "Raptors and Lizards", "Ability_Mount_Raptor" },
			{ "boar", "Boars", "Ability_Hunter_Pet_Boar" }, { "camel", "Camels", "INV_Misc_Bag_10" } } },
		{ "g-large", "Elekks and Mammoths", "Ability_Mount_RidingElekk", {
			{ "elekk", "Elekks", "Ability_Mount_RidingElekk" }, { "mammoth", "Mammoths and Rhinos", "Ability_Mount_Mammoth_Black" }, { "talbuk", "Talbuks", "INV_Misc_Foot_Centaur" }, { "deer", "Deer and Moose", "INV_Misc_Pelt_Wolf_01" } } },
		{ "g-bird", "Birds and Bats", "Ability_Mount_CockatriceMount", {
			{ "strider", "Hawkstriders and Cranes", "Ability_Mount_CockatriceMount" }, { "bird", "Birds of Prey", "INV_Misc_SummerFest_BrazierOrange" }, { "bat", "Bats", "Ability_Hunter_Pet_Bat" } } },
		{ "g-gryphon", "Gryphons and Wyverns", "Ability_Mount_Gryphon_01", {
			{ "gryphon", "Gryphons", "Ability_Mount_Gryphon_01" }, { "windrider", "Wind Riders", "Ability_Mount_Wyvern_01" }, { "hippogryph", "Hippogryphs", "Ability_Mount_WarHippogryph" } } },
		{ "g-dragon", "Dragons", "Ability_Mount_Drake_Blue", {
			{ "drake", "Drakes", "Ability_Mount_Drake_Blue" }, { "proto", "Proto-Drakes", "Ability_Mount_Drake_Proto" }, { "nether", "Netherdrakes", "Ability_Mount_NetherdrakePurple" },
			{ "dragonhawk", "Dragonhawks", "Ability_Hunter_Pet_DragonHawk" }, { "serpent", "Serpents and Wyrms", "Spell_Nature_GuardianWard" } } },
		{ "g-machine", "Machines and Magic", "INV_Gizmo_01", {
			{ "robot", "Machines", "Ability_Mount_MechaStrider" }, { "flyer", "Flying Machines", "Ability_Mount_Gyrocoptor" }, { "carpet", "Carpets and Brooms", "Ability_Mount_MagnificentFlyingCarpet" }, { "elemental", "Elementals", "Spell_Fire_Elemental_Totem" } } },
		{ "g-dark", "Undead and Demonic", "Spell_DeathKnight_SummonDeathCharger", {
			{ "undead", "Undead", "Spell_DeathKnight_SummonDeathCharger" }, { "demon", "Demons", "Ability_Mount_Dreadsteed" }, { "void", "Void and Shadow", "Spell_Shadow_Shadesofdarkness" } } },
		{ "g-sea", "Sea, Insects, and Plants", "Ability_Hunter_Pet_Turtle", {
			{ "sea", "Sea Creatures", "INV_Misc_Fish_30" }, { "turtle", "Turtles and Snails", "Ability_Hunter_Pet_Turtle" }, { "ray", "Rays", "Ability_Hunter_Pet_NetherRay" },
			{ "insect", "Insects and Spiders", "INV_Misc_QirajiCrystal_05" }, { "plant", "Plants", "Ability_Hunter_Pet_Sporebat" } } },
		OTHER,
	},
	pets = {
		{ "g-fur", "Cats, Dogs, and Bears", "INV_Box_PetCarrier_01", {
			{ "cat", "Cats", "INV_Box_PetCarrier_01" }, { "dog", "Dogs and Foxes", "Ability_Hunter_Pet_Wolf" }, { "bear", "Bears and Pandas", "Ability_Hunter_Pet_Bear" } } },
		{ "critter", "Small Critters", "INV_Crate_02" },
		{ "bird", "Birds", "Ability_Hunter_Pet_Owl" },
		{ "bat", "Bats", "Ability_Hunter_Pet_Bat" },
		{ "g-scale", "Reptiles and Frogs", "Ability_Hunter_Pet_WindSerpent", {
			{ "reptile", "Snakes and Lizards", "Ability_Hunter_Pet_WindSerpent" }, { "frog", "Frogs and Toads", "Spell_Shaman_Hex" }, { "turtle", "Turtles", "Ability_Hunter_Pet_Turtle" }, { "snail", "Snails and Slugs", "INV_Misc_Shell_01" } } },
		{ "dragon", "Dragons", "INV_Misc_Head_Dragon_Blue" },
		{ "g-sea", "Sea and Murlocs", "INV_Misc_Fish_02", {
			{ "sea", "Sea Creatures", "INV_Misc_Fish_02" }, { "murloc", "Murlocs", "INV_Misc_Head_Murloc_01" } } },
		{ "g-bug", "Insects and Spiders", "Ability_Hunter_Pet_Spider", {
			{ "insect", "Insects", "INV_Misc_AhnQirajTrinket_01" }, { "spider", "Spiders and Scorpions", "Ability_Hunter_Pet_Spider" } } },
		{ "g-machine", "Machines and Objects", "INV_Gizmo_01", {
			{ "mech", "Mechanical", "INV_Gizmo_01" }, { "object", "Living Objects", "INV_Misc_Book_09" } } },
		{ "g-nature", "Elementals and Plants", "Spell_Fire_Elemental_Totem", {
			{ "elemental", "Elementals", "Spell_Fire_Elemental_Totem" }, { "plant", "Plants and Fungi", "Ability_Hunter_Pet_Sporebat" } } },
		{ "g-dark", "Undead and Demonic", "INV_Misc_Bone_HumanSkull_01", {
			{ "undead", "Undead", "INV_Misc_Bone_HumanSkull_01" }, { "demon", "Demons", "Spell_Shadow_SummonImp" }, { "void", "Void and Shadow", "Spell_Shadow_Shadesofdarkness" } } },
		{ "human", "Humanoids", "INV_Misc_Head_Gnome_01" },
		{ "holiday", "Holiday", "INV_Holiday_Christmas_Present_01" },
		OTHER,
	},
	toys = {
		{ "form", "Transformations", "INV_Misc_Orb_02" },
		{ "summon", "Summons", "INV_Misc_Head_Dragon_Bronze" },
		{ "teleport", "Teleports", "INV_Misc_Rune_01" },
		{ "firework", "Fireworks and Throwables", "INV_Misc_MissileSmall_Red" },
		{ "gadget", "Gadgets", "INV_Gizmo_01" },
		{ "banner", "Banners and Outfits", "INV_BannerPVP_01" },
		{ "food", "Food and Party", "INV_Misc_Food_15" },
		{ "holiday", "Holiday", "INV_Holiday_Christmas_Present_01" },
		OTHER,
	},
	consumables = {
		{ "g-meal", "Food and Drink", "INV_Misc_Food_15", {
			{ "food", "Food", "INV_Misc_Food_15" }, { "bufffood", "Buff Food", "INV_Misc_Food_65" }, { "feast", "Health and Mana", "INV_Misc_Food_63" }, { "drink", "Drinks", "INV_Drink_07" }, { "alcohol", "Alcohol", "INV_Drink_05" } } },
		{ "g-potion", "Potions", "INV_Potion_54", {
			{ "healing", "Healing Potions", "INV_Potion_54" }, { "mana", "Mana Potions", "INV_Potion_76" }, { "rejuvenation", "Rejuvenation", "INV_Potion_47" }, { "protection", "Protection", "INV_Potion_24" }, { "potion-other", "Other Potions", "INV_Potion_95" } } },
		{ "g-elixir", "Elixirs and Flasks", "INV_Potion_32", {
			{ "battle", "Battle Elixirs", "INV_Potion_32" }, { "guardian", "Guardian Elixirs", "INV_Potion_43" }, { "elixir-other", "Other Elixirs", "INV_Potion_10" }, { "flask", "Flasks", "INV_Potion_41" } } },
		{ "g-scroll", "Scrolls", "INV_Scroll_07", {
			{ "scroll-agility", "Agility", "INV_Scroll_02" }, { "scroll-intellect", "Intellect", "INV_Scroll_01" }, { "scroll-protection", "Protection", "INV_Scroll_07" }, { "scroll-spirit", "Spirit", "INV_Scroll_01" },
			{ "scroll-stamina", "Stamina", "INV_Scroll_07" }, { "scroll-strength", "Strength", "INV_Scroll_02" }, { "scroll-other", "Other Scrolls", "INV_Scroll_03" } } },
		{ "bandage", "Bandages", "INV_Misc_Bandage_12" },
		{ "pvp", "PvP Supplies", "INV_BannerPVP_02" },
		{ "holiday", "Holiday", "INV_Holiday_Christmas_Present_01" },
		{ "g-tool", "Tools and Oddities", "INV_Misc_Bag_10", {
			{ "boost", "Temporary Boosts", "Spell_Nature_Strength" }, { "conjured", "Soulstones and Mana Gems", "INV_Misc_Gem_Emerald_01" }, { "utility", "Tricks and Bombs", "INV_Misc_Bomb_08" }, { "fun", "Just for Fun", "INV_Misc_Toy_10" }, { "container", "Packages", "INV_Crate_02" } } },
		OTHER,
	},
	appearance = {
		{ "g-tabard", "Tabards", "INV_Shirt_GuildTabard_01", {
			{ "tabard-city", "Cities", "INV_Shirt_GuildTabard_01" }, { "tabard-faction", "Factions", "INV_Misc_TabardPVP_01" }, { "tabard-pvp", "PvP", "INV_BannerPVP_01" }, { "tabard-event", "Special", "INV_Holiday_Christmas_Present_01" } } },
		{ "g-shirt", "Shirts", "INV_Shirt_White_01", {
			{ "shirt-crafted", "Tailored", "INV_Shirt_Blue_01" }, { "shirt-start", "Starting Outfits", "INV_Shirt_05" }, { "shirt-city", "City Doublets", "INV_Shirt_Red_01" }, { "shirt-other", "Other Shirts", "INV_Shirt_White_01" } } },
		OTHER,
	},
	curiosities = {
		{ "g-move", "Movement and Travel", "INV_Boots_02", {
			{ "movement", "Speed and Movement", "INV_Boots_02" }, { "teleport", "Teleports", "INV_Misc_Rune_01" } } },
		{ "g-summon", "Summons and Disguises", "INV_Misc_Head_Dragon_Bronze", {
			{ "summon", "Summons", "INV_Misc_Head_Dragon_Bronze" }, { "disguise", "Disguises", "INV_Misc_Orb_02" } } },
		{ "g-power", "Spells in a Bottle", "INV_Wand_01", {
			{ "control", "Control", "Spell_Nature_Polymorph" }, { "mana", "Mana and Health", "INV_Potion_76" }, { "ward", "Wards and Shields", "INV_Shield_06" }, { "blast", "Blasts", "Spell_Fire_FlameBolt" }, { "gadget", "Gadgets", "INV_Gizmo_01" } } },
		{ "proc", "Proc Weapons", "INV_Sword_27" },
		{ "figurine", "Figurines", "INV_Misc_Gem_Emerald_01" },
		{ "g-look", "Outfits", "INV_Chest_Cloth_17", {
			{ "holiday", "Holiday Outfits", "INV_Holiday_Christmas_Present_01" }, { "mask", "Hallow's End Masks", "INV_Mask_01" }, { "clothes", "Dress Clothes and Hats", "INV_Chest_Cloth_17" }, { "fun", "Just for Fun", "INV_Misc_Toy_10" } } },
		{ "cosmetic", "Cosmetic Consumables", "INV_Potion_10" },
		OTHER,
	},
	fish = {
		{ "g-fish", "Trophy Fish", "INV_Misc_Fish_35", {
			{ "held", "Held Fish", "INV_Misc_Fish_35" }, { "big", "Groupers and Lobsters", "INV_Misc_Fish_14" } } },
		{ "contest", "Contest Fish and Prizes", "INV_Misc_Note_01" },
		{ "gear", "Poles, Hats, and Boots", "INV_Fishingpole_02" },
		{ "treasure", "Fishing Treasures", "INV_Box_02" },
		{ "g-coin", "Dalaran Fountain Coins", "INV_Misc_Coin_01", {
			{ "coin-gold", "Gold Coins", "INV_Misc_Coin_01" }, { "coin-silver", "Silver Coins", "INV_Misc_Coin_03" }, { "coin-copper", "Copper Coins", "INV_Misc_Coin_05" } } },
		OTHER,
	},
}
J.COLLECTION_TYPES = TYPES

local SOURCE_ICONS = {
	[0x001] = "INV_Misc_Coin_01", [0x002] = "INV_Misc_Bone_HumanSkull_01", [0x004] = "INV_Misc_Note_01", [0x008] = "Achievement_General", [0x010] = "Trade_BlackSmithing", [0x020] = "INV_Misc_Book_09", [0x040] = "INV_Box_02",
	[0x080] = "Trade_Fishing", [0x100] = "INV_Holiday_Christmas_Present_01", [0x400] = "INV_Misc_Coin_16", [0x800] = "INV_Misc_Coin_02", [0x1000] = "INV_Shirt_GuildTabard_01", [0x200] = "INV_Misc_Note_02",
}
-- By the first progression stage of each expansion (Journal::Era in JournalSources.h).
local EXPANSIONS = {
	{ "0", "Classic", ICONS .. "INV_Misc_Map_01" },
	{ "8", "The Burning Crusade", ICONS .. "Achievement_Zone_Outland_01" },
	{ "13", "Wrath of the Lich King", ICONS .. "Achievement_Zone_Northrend_01" },
}
local NO_SOURCE = { "none", "No Known Source", ICONS .. "INV_Misc_QuestionMark" }

local known = {} -- [kind] = { [category key] = true }
for kind, groups in pairs(TYPES) do
	known[kind] = {}
	for _, g in ipairs(groups) do
		if g[4] then for _, c in ipairs(g[4]) do known[kind][c[1]] = true end else known[kind][g[1]] = true end
	end
end

local function typeOf(kind, e)
	return known[kind][e.category or ""] and e.category or "other"
end

local function expansionOf(e)
	local era = e.era or 0
	return era >= 13 and "13" or era >= 8 and "8" or "0"
end

-- Runs fn(key) for each category of an order that lists the entry.
local function eachKey(kind, order, e, fn)
	if order == "T" then return fn(typeOf(kind, e)) end
	if (e.sources or 0) == 0 then return fn("none") end
	if order == "E" then return fn(expansionOf(e)) end
	for _, src in ipairs(J.SOURCE) do
		if band(e.sources, src.bit) ~= 0 then fn(tostring(src.bit)) end
	end
end

function J.InCategory(kind, id, e)
	if not id or id == "all" then return true end
	local order, wanted, found = id:sub(1, 1), id:sub(3), false
	eachKey(kind, order, e, function (key) if key == wanted then found = true end end)
	return found
end

function J.CategoryHome(kind, order, e)
	local home
	eachKey(kind, order, e, function (key) home = home or (order .. ":" .. key) end)
	return home or "all"
end

-- What the character picked, kept per page: { order, [order] = the category's id }.
function J.CollectionChoice(kind)
	JournalCharDB.collectionTree = JournalCharDB.collectionTree or {}
	JournalCharDB.collectionTree[kind] = JournalCharDB.collectionTree[kind] or {}
	return JournalCharDB.collectionTree[kind]
end

function J.CollectionOrder(kind)
	local order = J.CollectionChoice(kind).order
	return (order == "S" or order == "E" and J.Has(J.HELLO_PROGRESSION)) and order or "T"
end

local TIPS = {
	S = "One with several sources is in each of them, so these add up to more than All.",
	E = "By the progression stage that opens it here, which can be later or earlier than the item's own expansion.",
}

function J.CollectionTree(kind, order, catalog)
	local counts, all = {}, { done = 0, total = 0 }
	J.EachListed(kind, catalog, function (e, mine)
		all.done, all.total = all.done + (mine and 1 or 0), all.total + 1
		eachKey(kind, order, e, function (key)
			local c = counts[key] or { done = 0, total = 0 }
			counts[key] = c
			c.done, c.total = c.done + (mine and 1 or 0), c.total + 1
		end)
	end)
	local byId = {}
	local function leaf(key, name, icon)
		local c = counts[key]
		if not c then return nil end
		local row = { id = order .. ":" .. key, name = name, icon = icon, done = c.done, total = c.total, tip = TIPS[order] }
		byId[row.id] = row
		return row
	end
	local tree = { { id = "all", name = "All " .. J.KINDS[kind].name, icon = ICONS .. "INV_Misc_Book_11", done = all.done, total = all.total } }
	byId.all = tree[1]
	if order == "T" then
		for _, g in ipairs(TYPES[kind]) do
			if g[4] then
				local row = { id = "T:" .. g[1], name = g[2], icon = ICONS .. g[3], done = 0, total = 0, children = {} }
				for _, c in ipairs(g[4]) do
					local child = leaf(c[1], c[2], ICONS .. c[3])
					if child then
						row.done, row.total = row.done + child.done, row.total + child.total
						table.insert(row.children, child)
					end
				end
				if #row.children == 1 then table.insert(tree, row.children[1]) elseif #row.children > 1 then table.insert(tree, row) end
			else
				table.insert(tree, leaf(g[1], g[2], ICONS .. g[3]))
			end
		end
	else
		if order == "S" then
			for _, src in ipairs(J.SOURCE) do table.insert(tree, leaf(tostring(src.bit), src.name, ICONS .. SOURCE_ICONS[src.bit])) end
		else
			for _, x in ipairs(EXPANSIONS) do table.insert(tree, leaf(x[1], x[2], x[3])) end
		end
		table.insert(tree, leaf(NO_SOURCE[1], NO_SOURCE[2], NO_SOURCE[3]))
	end
	return tree, byId
end
