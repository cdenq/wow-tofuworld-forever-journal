-- Tofu Worldview fork: the PvP top tab's Bounties sub-tab (key pvpbounty; Chris, 2026-12-23; once named World Bounties, and before that the Bounty List). Shared code: TofuPvp.lua. Server: PVPB, by P.LoadBounty.
--
-- The bots that hunt players, a card per guild: Gankers (map gankers), Assassins, and Elites, each with its killed count and a table of its members. A faction view lists that faction's enemies, the account view both factions' (every target is the enemy of one faction only, so its numbers never mix two). A target is done once killed. Killed rows have a green background; a hunting target's zone is orange.
-- Above the page: Hide Killed. The rest is in the Filter button of the title bar (J.RegisterFilter). Hide Killed is the menu's Killed entry turned around, so the two always agree.
-- There is no Sync: kills stay with the character that made them, and this page has no achievements.

local J = Journal
local P = J.Pvp

local KEY = "pvpbounty"
local TOP_HEIGHT = 28
local ROW_HEIGHT = 20

-- The faction crests (the game's PvP flag icons; the crest fills the top left of the texture), as on Honor Rank.
local CREST, CREST_COORDS = J.FACTION_CREST, J.FACTION_CREST_COORDS

local GROUPS = {
	{ tier = "M", title = "Gankers", icon = "gankers", guild = "Clanker Gankers" },
	{ tier = "A", title = "Assassins", icon = "assassins", guild = "The Dark Brotherhood" },
	{ tier = "E", title = "Elites", icon = "elites", guild = "Method" },
}

-- The Filter button's categories (title bar). Whose enemies are listed is the view's, so none is about faction.
J.RegisterFilter(KEY, {
	{ key = "killed", section = "Progress", text = "Killed", test = function (t) return t.kills > 0 end },
	{ key = "notKilled", section = "Progress", text = "Not killed yet", test = function (t) return t.kills == 0 end },
	{ key = "online", section = "Status", text = "Online", test = function (t) return t.online end },
	{ key = "offline", section = "Status", text = "Offline", test = function (t) return not t.online end },
	{ key = "solo", section = "Team", text = "Solo", test = function (t) return not t.team end },
	{ key = "team", section = "Team", text = "In a team", test = function (t) return t.team ~= nil end },
})

-- The table's columns: heading (or an icon with a hover), share of the width (together 1), and side. The race and class icons have no heading and sit against the name.
local COLUMNS = {
	{ key = "rank", head = "Guild Rank", share = 0.13 },
	{ key = "icons", head = "", share = 0.05 },
	{ key = "name", head = "Character", share = 0.13 },
	{ key = "faction", head = "Faction", share = 0.07, center = true },
	{ key = "level", head = "Level", share = 0.06, center = true },
	{ key = "gear", head = "iLevel", share = 0.06, center = true },
	{ key = "team", head = "Team", share = 0.07 },
	{ key = "deaths", icon = "deaths", tip = "How often this enemy killed you.", share = 0.09, center = true },
	{ key = "kills", icon = "kills", tip = "How often you killed this enemy.", share = 0.07, center = true },
	{ key = "first", head = "First Killed", share = 0.10 },
	{ key = "status", head = "Status", share = 0.17 },
}

local function before(a, b)
	if a.hunting ~= b.hunting then return a.hunting end
	if a.online ~= b.online then return a.online end
	if a.level ~= b.level then return a.level > b.level end
	return a.name < b.name
end

local function build(panel)
	local pg = P.Page(panel)
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - TOP_HEIGHT)
	local lists, loading = {}, false   -- lists[faction]: that faction's enemies (P.LoadBounty)
	local collapsed = {}
	local render

	local hide = J.CreateCheck(panel, "Hide Killed")
	hide:SetScript("OnClick", function (self) J.SetFilterShown(KEY, "killed", not self:GetChecked()) end)
	J.SetTooltip(hide, "Leaves out the targets you have already killed. The killed counts stay the same.")
	hide.label:ClearAllPoints()
	hide.label:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -11)
	hide:SetPoint("RIGHT", hide.label, "LEFT", -2, 0)

	-- Every text of the page goes through cell or line: the page's texts are pooled, so each use sets its side and height again. one = cut to one line.
	local function cell(str, x, top, w, font, r, g, b, side, one)
		local h, fs = pg:Cell(str, x, top, w, font, r, g, b)
		fs:SetJustifyH(side or "LEFT")
		fs:SetHeight(one and 13 or 0)
		return h, fs
	end

	local function line(str, r, g, b)
		local fs = pg:Line(str, GameFontHighlight, 0, r, g, b)
		fs:SetJustifyH("LEFT")
		fs:SetHeight(0)
	end

	local function rowTip(t)
		return function (tip)
			tip:AddLine(t.name)
			if t.kills > 0 then
				local d = P.Date(t.first)
				tip:AddLine((d and ("First killed " .. d) or "Killed") .. (t.firstBy ~= "-" and (" by " .. t.firstBy) or ""), 0.25, 1, 0.25)
			else
				tip:AddLine("Not killed yet.", 0.6, 0.6, 0.6)
			end
			if t.hunting then tip:AddLine("Hunting in " .. t.zone .. " right now.", 1, 0.5, 0.25) end
		end
	end

	local function row(t, at, wide)
		local top = pg.y
		local y = top - 3
		local function put(key, str, r, g, b, center)
			cell(str, at[key], y, wide[key], GameFontHighlightSmall, r, g, b, center and "CENTER" or "LEFT", true)
		end
		if t.kills > 0 then
			local green = pg:Texture("Interface\\Buttons\\WHITE8X8", -2, top, pg.width + 4, ROW_HEIGHT, nil, 0.1, 0.6, 0.1)
			green:SetAlpha(0.25)
			green:SetDrawLayer("BACKGROUND")
		end
		put("rank", t.rank or "-")
		pg:CharacterIcons(t, at.icons, top - 2)
		pg:Link(P.ClassColored(t.name, t.class), nil, nil, rowTip(t), { at.name, y, wide.name })
		pg:Texture(CREST[t.faction], at.faction + math.floor((wide.faction - 18) / 2), top - 1, 18, 18, CREST_COORDS)
		put("level", tostring(t.level), nil, nil, nil, true)
		put("gear", t.itemLevel > 0 and tostring(t.itemLevel) or "-", nil, nil, nil, true)
		put("team", t.team or "Solo")
		put("deaths", J.Number(t.deaths), nil, nil, nil, true)
		put("kills", J.Number(t.kills), nil, nil, nil, true)
		put("first", t.kills > 0 and (P.Date(t.first) or "Killed") or "-")
		if t.hunting then
			put("status", t.zone, 1, 0.5, 0.25)
		elseif t.online then
			put("status", t.zone)
		else
			put("status", "Offline", 0.55, 0.55, 0.55)
		end
		pg.y = top - ROW_HEIGHT
	end

	local function group(g, targets, guild)
		local start, w = pg.y, pg.width
		local all, done = {}, 0
		-- the same split as the sub-tab's label: what Horde characters killed of their enemies, and Alliance ones of theirs
		local by = { H = { 0, 0 }, A = { 0, 0 } }
		for _, t in ipairs(targets) do
			if t.tier == g.tier then
				table.insert(all, t)
				local side = by[t.faction == "H" and "A" or "H"]
				side[2] = side[2] + 1
				if t.kills > 0 then done, side[1] = done + 1, side[1] + 1 end
			end
		end
		local open = not collapsed[g.tier]
		pg:Button(open and "-" or "+", 0, start - 2, 22, function () collapsed[g.tier] = open render() end, open and "Collapse this group." or "Expand this group.")
		local title, titleX = pg:Header(g.title, g.icon, 28, 260)
		title:SetJustifyH("LEFT")
		title:SetHeight(0)
		cell("<" .. (guild or g.guild) .. ">", titleX + title:GetStringWidth() + 8, start - 5, 260, GameFontHighlight, 0.9, 0.84, 0.67)
		local full = #all > 0 and done == #all
		local count = string.format("%d / %d", done, #all)
		if J.ViewFor(KEY) == "E" then
			local function part(f) return string.format("|cff%s%d / %d|r", P.COLOR[f], by[f][1], by[f][2]) end
			count = part("H") .. " | " .. part("A")
		end
		-- the same width as its text, so it ends at the right edge
		local l = pg:Link(P.Icon("kills") .. (full and " |cff40ff40" or " |cffffffff") .. count .. "|r", nil, nil, function (tip)
			tip:AddLine("Killed")
			tip:AddLine("Targets killed at least once, of all in the guild." .. (J.ViewFor(KEY) == "E" and " Red is what your Horde characters killed, blue your Alliance ones." or ""), 1, 1, 1, true)
		end, { w - 260, start - 4, 260 })
		l:ClearAllPoints()
		l:SetPoint("TOPRIGHT", pg.content, "TOPLEFT", w, start - 4)
		if open then
			local rows = J.FilterEntries(all, KEY)
			if #rows == 0 then
				line(#all == 0 and "None yet." or "None match the filter.", 0.7, 0.7, 0.7)
			else
				table.sort(rows, before)
				local at, wide, x = {}, {}, 0
				for _, c in ipairs(COLUMNS) do
					at[c.key], wide[c.key] = math.floor(x * w), math.floor(c.share * w) - 4
					x = x + c.share
					if c.icon then
						pg:Link(P.Icon(c.icon), nil, nil, c.tip, { at[c.key] + math.floor((wide[c.key] - 16) / 2), pg.y + 2, 22 })
					else
						cell(c.head, at[c.key], pg.y, wide[c.key], GameFontNormalSmall, 0.85, 0.77, 0.56, c.center and "CENTER" or "LEFT")
					end
				end
				pg.y = pg.y - 18
				for _, t in ipairs(rows) do row(t, at, wide) end
			end
		end
		pg:Box(start)
	end

	-- The factions whose enemies the view lists: both on the account view.
	local function hunters()
		local view = J.ViewFor(KEY)
		return view == "E" and { "H", "A" } or { view }
	end

	local function draw()
		local targets, guilds, on = {}, {}, true
		for _, f in ipairs(hunters()) do
			local list = lists[f]
			on = on and list.on
			for tier, name in pairs(list.guilds) do guilds[tier] = name end
			for _, t in ipairs(list.targets) do table.insert(targets, t) end
		end
		if not on then line("Gankers are off on this server right now.", 1, 0.5, 0.2) end
		for _, g in ipairs(GROUPS) do group(g, targets, guilds[g.tier]) end
	end

	render = function ()
		if not panel:IsVisible() then return end
		hide:SetChecked(not J.FilterShown(KEY, "killed"))
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		for _, f in ipairs(hunters()) do
			if not lists[f] then
				pg:Status("Loading Bounties...")
				if loading then return end
				loading = true
				P.LoadBounty(f, function (list)
					loading = false
					if not list then pg:Status("Bounties couldn't be loaded. Try again in a moment.") return end
					for _, t in ipairs(list.targets) do t.faction = f == "H" and "A" or "H" end
					lists[f] = list
					render()
				end)
				return
			end
		end
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		lists = {}
		render()
	end
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
	J.On("FILTER_CHANGED", function (scope) if scope == KEY then render() end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.OnShow(KEY)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide(KEY) end,
})
