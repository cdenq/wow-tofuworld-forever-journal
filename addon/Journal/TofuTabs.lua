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
-- The key, order, and name come from J.TOFU_TABS; spec.name overrides the name.

local J = Journal

J.TOFU_TABS = {
	achievements = { name = "Achievements", order = 60, prefixes = { "ACH", "TTL" }, file = "TofuAchievements.lua" }, -- titles and statistics are views inside it
	challenges = { name = "Challenges", order = 63, prefixes = { "CHL" }, file = "TofuChallenges.lua" },
	gear = { name = "Gear", order = 65, prefixes = { "GEAR" }, file = "TofuGear.lua" },
	professions = { name = "Professions", order = 70, prefixes = { "PROF" }, file = "TofuProfessions.lua" },
	bounty = { name = "Bounty", order = 75, prefixes = { "BTY" }, file = "TofuBounty.lua" },
	pvp = { name = "PvP", order = 80, prefixes = { "PVP" }, file = "TofuPvp.lua" },
	lfd = { name = "Dungeon Finder", order = 85, prefixes = { "LFD" }, file = "TofuLfd.lua" },
	server = { name = "Server", order = 90, prefixes = { "SRV" }, file = "TofuServer.lua" },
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
