-- Tofu Worldview fork: the reserved keys, orders, names, and server command prefixes of the Tofu tabs (batch dec18-journal), and Journal.TofuTab, which each Tofu<Tab>.lua calls. Server side: src/JournalTofu.h.
--
-- A Tofu tab stays hidden until its file passes enabled = true:
--
--   Journal.TofuTab("gear", {
--       enabled = true,
--       build = function (panel) end,    -- once, the first time the tab is shown
--       onShow = function (panel) end,   -- (optional)
--       onHide = function (panel) end,   -- (optional)
--   })
--
-- The key, order, and name come from J.TOFU_TABS; spec.name overrides the name. Which top tab it sits under comes from J.TOP_TABS above, not from order.

local J = Journal

-- The window's two levels (Shell S1): seven top tabs along the bottom, and each top tab's sub-tabs in a row under the window title. Every section (built-in, Tofu, or another addon's) keeps its own key and registers as before; this map alone places it. subs lists the sub-tabs in the order they show; a sub-tab that is not registered (its file disabled or not written yet) is skipped, and a top tab with none is hidden. A key with no row here goes to Server (key info), after Server's own sub-tabs, with a log line.
--
-- This file loads before Frame.lua (Journal.toc), so the map is in place when Frame.lua adds the upstream tabs.
-- notice: the text of the Work in Progress notice that covers the page each time one of the top tab's sub-tabs opens (Chris, 2026-12-25; showNotice in Frame.lua). A finished tab loses it.
J.TOP_TABS = {
	{ key = "achievements", name = "Accomplishments", subs = { "achievements", "titles", "challenges", "progression", "statistics" } },
	{ key = "world", name = "PvE: World", subs = { "explore", "quests", "rares", "critters", "bosses", "library" } },
	{ key = "pve", name = "PvE: Dungeons & Raids", subs = { "dungeons", "raids", "lfd" }, notice = "Dungeons & Raids is still being built. You can look around and use it, but some things may be missing or wrong." },
	{ key = "pvp", name = "PvP", subs = { "pvpcombat", "pvpbg", "pvparena", "pvp", "pvpworld", "pvpbounty", "pvpbosses" } },
	{ key = "collections", name = "Collections", subs = { "mounts", "pets", "stable", "toys", "consumables", "appearance", "curiosities", "fish", "gear" }, notice = "Collections is still being built. You can look around and use it, but some things may be missing or wrong." },
	{ key = "professions", name = "Professions", subs = { "professions" }, notice = "Professions is still being built. You can look around and use it, but some things may be missing or wrong." },
	{ key = "info", name = "Server", subs = { "services", "stats", "server", "patches", "directory" } },
}
J.TOP_TAB_DEFAULT = "info"

-- Section key to { top = top tab key, rank = place in its row }.
J.TAB_GROUP = {}
for _, top in ipairs(J.TOP_TABS) do
	for rank, key in ipairs(top.subs) do J.TAB_GROUP[key] = { top = top.key, rank = rank } end
end

J.TOFU_TABS = {
	achievements = { name = "Achievements", order = 60, prefixes = { "ACH" }, file = "TofuAchievements.lua" }, -- the Accomplishments sub-tabs share TofuAccomplish.lua
	statistics = { name = "Statistics", order = 61, prefixes = { "STAT" }, file = "TofuStatistics.lua" },
	titles = { name = "Titles", order = 62, prefixes = { "TTL" }, file = "TofuTitles.lua" },
	challenges = { name = "Challenges", order = 63, prefixes = { "CHL" }, file = "TofuChallenges.lua" },
	progression = { name = "Progression", order = 64, prefixes = {}, file = "TofuProgression.lua" }, -- shares CHL
	stable = { name = "Stable", order = 45, prefixes = { "STB" }, file = "TofuCollectStable.lua" },
	gear = { name = "Armory", order = 65, prefixes = { "GEAR" }, file = "TofuGear.lua" },
	professions = { name = "Professions", order = 70, prefixes = { "PROF" }, file = "TofuProfessions.lua" },
	explore = { name = "Exploration", order = 72, prefixes = { "EXP" }, file = "TofuExplore.lua" },
	rares = { name = "Rares", order = 75, prefixes = { "BTY" }, file = "TofuBounty.lua" },
	critters = { name = "Critters", order = 76, prefixes = {}, file = "TofuBounty.lua" }, -- shares BTY
	bosses = { name = "World Bosses", order = 77, prefixes = {}, file = "TofuBounty.lua" }, -- shares BTY
	library = { name = "Library", order = 78, prefixes = { "LIB" }, file = "TofuLibrary.lua" },
	pvp = { name = "Honor Rank", order = 80, prefixes = { "PVP" }, file = "TofuPvpRank.lua" }, -- the PvP top tab's sub-tabs share the server prefix PVP; shared code: TofuPvp.lua
	pvpbg = { name = "Battlegrounds", order = 81, prefixes = {}, file = "TofuPvpBattlegrounds.lua" },
	pvparena = { name = "Arena", order = 82, prefixes = {}, file = "TofuPvpArena.lua" },
	pvpworld = { name = "Objectives", order = 83, prefixes = {}, file = "TofuPvpWorld.lua" },
	pvpbounty = { name = "Bounties", order = 84, prefixes = {}, file = "TofuPvpBounty.lua" },
	pvpcombat = { name = "World", order = 84, prefixes = {}, file = "TofuPvpCombat.lua" },
	pvpbosses = { name = "Faction Bosses", order = 84, prefixes = {}, file = "TofuPvpBosses.lua" },
	lfd = { name = "Dungeon Finder", order = 85, prefixes = { "LFD" }, file = "TofuLfd.lua" },
	services = { name = "Character Services", order = 89, prefixes = { "SVC" }, file = "TofuServices.lua" },
	stats = { name = "Character Stats", order = 89, prefixes = { "CST" }, file = "TofuStats.lua" },
	patches = { name = "Patch Notes", order = 89, prefixes = { "PNT" }, file = "TofuPatches.lua" },
	server = { name = "Wiki", order = 90, prefixes = { "SRV" }, file = "TofuServer.lua" },
}

-- Adds a reserved Tofu tab when spec.enabled is true. Returns its panel, or nil while it is hidden.
function Journal.TofuTab(key, spec)
	local reserved = J.TOFU_TABS[key]
	assert(reserved, "Journal.TofuTab: '" .. tostring(key) .. "' is not a reserved Tofu tab")
	spec = spec or {}
	if not spec.enabled then return nil end
	return Journal.RegisterTab({
		key = key, name = spec.name or reserved.name, order = reserved.order, icon = spec.icon,
		build = spec.build, onShow = spec.onShow, onHide = spec.onHide,
	})
end
