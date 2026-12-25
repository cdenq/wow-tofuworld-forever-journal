-- Tofu Worldview fork: the PvP top tab's Cities sub-tab (key pvpbosses; Chris, 2026-12-24; Faction Bosses before). Shared code: TofuPvp.lua. Server: PVPL (the bosses, by P.LoadBosses), PVPA (achievement boxes LEADERS and CITIES), PVPY bosses (Sync), and BTYM (the map flag, J.FlagSpot in TofuBounty.lua). Docs: claude/cj/pvp.md, Cities.
--
-- Views (the master view): Account, Horde, and Alliance. A card per enemy faction, the Horde's targets first on the account view: its five city leaders side by side, each with its race's banner and city, model, name, first kill, by whom, kills, and a Map button, then the achievements for killing them. Last, City Raids and Defense: the achievements for fighting in the cities. A boss counts once a character of the faction killed it; killed ones are green.
-- Kills are never synced; the Sync row copies the achievements.

local J = Journal
local P = J.Pvp

local KEY = "pvpbosses"
local PER_ROW = 5
local GAP = 8
local MODEL_HEIGHT = 96
local TEXT_HEIGHT = 58
-- the banner and the city, above the model
local TOP_LINE = 24

-- The tournament banner of each leader's race, by creature entry.
local BANNER = {
	[29611] = "human", [2784] = "dwarf", [7999] = "nightelf", [17468] = "draenei", [7937] = "gnome",
	[4949] = "orc", [3057] = "tauren", [10181] = "scourge", [16802] = "bloodelf", [10540] = "troll",
}

-- The card of the bosses a faction hunts: its title and icon.
local TARGETS = {
	H = { title = "Alliance Leaders", icon = "leadersA" },
	A = { title = "Horde Leaders", icon = "leadersH" },
}

local function build(panel)
	P.bossesPanel = panel -- for tools/addon_smoke_test.lua
	local pg = P.Page(panel)
	local bosses, ach, loading = {}, nil, false   -- bosses[faction]: what it hunts (P.LoadBosses)
	local render

	local function view() return P.BoxView(KEY) end
	local function factions() return view() == "E" and { "H", "A" } or { view() } end

	-----------------------------------------
	-- The models lie on the panel, not in the scroll area, where the 3.3.5a client draws a model in the wrong place (Overview.lua). Each is pinned to its card and hidden while its card is not wholly in sight. DressUpModel, because a PlayerModel draws a boss built from a race's model white.

	local shown = {}   -- the models of this draw: { model, x, top, w, boss }
	local models = J.CreatePool(function ()
		local m = CreateFrame("DressUpModel", nil, panel)
		m:SetScript("OnHide", function (self) self.shownEntry = nil end)
		ModelViewLib.Wire(m, 0.4)
		-- the wheel scrolls the page, not the model
		m:EnableMouseWheel(false)
		return m
	end)

	local function placeModels()
		local offset, height = pg.area:GetVerticalScroll() or 0, pg.area:GetHeight() or 0
		for _, s in ipairs(shown) do
			-- how far the model's top is below the top of what is in sight; the page's text starts 8 below the scroll child's top
			local below = 8 - s.top - offset
			local inSight = panel:IsVisible() and below >= 0 and below + MODEL_HEIGHT <= height
			J.SetShown(s.model, inSight)
			if inSight then J.ShowCreature(s.model, s.boss.entry, J.StageLocked(s.boss.stage)) end
		end
	end
	pg.area:HookScript("OnVerticalScroll", placeModels)

	local function clearModels()
		models:Reset()
		shown = {}
	end

	-----------------------------------------
	-- the pieces of a card

	local function cell(str, x, top, w, font, r, g, b)
		local _, fs = pg:Cell(str, x, top, w, font, r, g, b)
		-- one line: the page's texts are pooled, so each use sets its height again
		fs:SetJustifyH("LEFT")
		fs:SetHeight(13)
		return fs
	end

	local function times(count) return count .. (count == 1 and " time" or " times") end

	local function bossTip(b)
		return function (tip)
			tip:AddLine(b.name)
			tip:AddLine(b.zone, 0.85, 0.77, 0.56)
			if b.killed then
				local d = P.Date(b.first)
				tip:AddLine((d and "First killed " .. d or "Killed") .. " by " .. b.firstBy .. ".", 0.25, 1, 0.25, true)
				if b.most > 0 then
					tip:AddLine(string.format("%s has killed it %s, the most of these characters. A group shares each kill, so characters are not added up.", b.mostBy, times(b.most)), 1, 1, 1, true)
				else
					tip:AddLine("An achievement shows the kill. The Journal counts kills only from the day it began recording this boss.", 1, 1, 1, true)
				end
			else
				tip:AddLine("Not killed yet. Everyone in the group near the kill gets credit.", 0.7, 0.7, 0.7, true)
			end
			if J.StageLocked(b.stage) then tip:AddLine(J.LockLine(b.stage), 1, 0.4, 0.3, true) end
		end
	end

	local function bossCell(b, x, top, w)
		pg:CellCard(x, top, w, TOP_LINE + MODEL_HEIGHT + TEXT_HEIGHT, { complete = b.killed })
		if BANNER[b.entry] then pg:Texture("Interface\\Icons\\INV_Misc_Tournaments_banner_" .. BANNER[b.entry], x + 8, top - 6, 18, 18, { 0.07, 0.93, 0.07, 0.93 }) end
		cell(b.zone, x + 32, top - 8, w - 38, GameFontHighlightSmall, 0.85, 0.77, 0.56)
		top = top - TOP_LINE
		local m = models:Get()
		m:SetFrameLevel(pg.content:GetFrameLevel() + 3)
		m:ClearAllPoints()
		m:SetPoint("TOPLEFT", pg.content, "TOPLEFT", x + 4, top - 4)
		m:SetSize(w - 8, MODEL_HEIGHT - 4)
		table.insert(shown, { model = m, top = top - 4, boss = b })

		local tx, tw, y = x + 8, w - 14, top - MODEL_HEIGHT - 4
		cell(b.name, tx, y, tw, GameFontNormalSmall, 1, 1, 1)
		if b.killed then
			local d = P.Date(b.first)
			cell(d and "Killed " .. d or "Killed", tx, y - 16, tw - 46, GameFontHighlightSmall, 0.25, 1, 0.25)
			cell("by " .. b.firstBy .. (b.most > 0 and ", " .. times(b.most) or ""), tx, y - 32, tw, GameFontHighlightSmall, 0.8, 0.76, 0.68)
		else
			cell("Not Killed", tx, y - 16, tw - 46, GameFontHighlightSmall, 0.65, 0.62, 0.56)
		end
		local hover = pg:Link("", nil, nil, bossTip(b), { x + 4, top + TOP_LINE - 4, w - 8 })
		hover:SetWidth(w - 8)
		hover:SetHeight(TOP_LINE + MODEL_HEIGHT + TEXT_HEIGHT - 8)
		pg:Button("Map", x + w - 52, y - 12, 44, function () J.FlagSpot(b.entry, b.name, 0, 0) end, "Flags " .. b.name .. " on your map, when you are on the same continent.")
	end

	-- What a faction hunts.
	local function targets(f)
		local start, list = pg.y, bosses[f]
		local title = pg:Header(TARGETS[f].title, TARGETS[f].icon)
		title:SetJustifyH("LEFT")
		title:SetHeight(0) -- a pooled text a cell may have cut to one line
		local done = 0
		for _, b in ipairs(list) do if b.killed then done = done + 1 end end
		local count = pg:Link(P.Icon("kills") .. " |cff" .. P.COLOR[f] .. done .. " / " .. #list .. "|r", nil, nil, function (tip)
			tip:AddLine("Killed")
			tip:AddLine("Leaders killed at least once by your " .. P.NAME[f] .. " characters.", 1, 1, 1, true)
		end, { 0, start - 4, 120 })
		count:ClearAllPoints()
		count:SetPoint("TOPRIGHT", pg.content, "TOPLEFT", pg.width, start - 4)

		local w = math.floor((pg.width - GAP * (PER_ROW - 1)) / PER_ROW)
		for i, b in ipairs(list) do
			local column = (i - 1) % PER_ROW
			if i > 1 and column == 0 then pg.y = pg.y - TOP_LINE - MODEL_HEIGHT - TEXT_HEIGHT - GAP end
			bossCell(b, column * (w + GAP), pg.y, w)
		end
		pg.y = pg.y - TOP_LINE - MODEL_HEIGHT - TEXT_HEIGHT - 6

		-- this faction's achievements; on the account view each card has its own
		local entries = {}
		for _, e in ipairs(ach.entries("LEADERS")) do
			if not e.faction or e.faction == f then table.insert(entries, e) end
		end
		pg:AchBox(KEY .. "-" .. f, "Achievements", entries, f, 0, render)
		pg:Box(start, { complete = #list > 0 and done == #list })
	end

	-- The achievements for fighting in the cities.
	local function raids()
		if #ach.entries("CITIES") == 0 then return end
		local start = pg.y
		local title = pg:Header("City Raids and Defense", "cities")
		title:SetJustifyH("LEFT")
		title:SetHeight(0)
		pg:AchBox(KEY .. "-CITIES", "Achievements", ach.entries("CITIES"), ach.view, 0, render)
		pg:Box(start)
	end

	-- The Sync row.
	local sync = P.TabSyncSpec("bosses", "city achievement", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not ach or P.View() ~= P.Own() then return end
			local open = {}
			for _, key in ipairs({ "LEADERS", "CITIES" }) do
				for _, e in ipairs(ach.entries(key)) do
					if not J.StageLocked(e.era) then table.insert(open, e) end
				end
			end
			local missing = P.MissingHere({ open })
			if missing > 0 then
				return string.format("This character is missing %d achievement%s your %s characters have; sync to get %s.", missing, missing == 1 and "" or "s", P.NAME[P.Own()], missing == 1 and "it" or "them")
			end
		end,
		blocked = function ()
			local own = P.NAME[P.Own()]
			if P.View() ~= P.Own() then
				return string.format("You're on a %s character, so Sync works only on the %s view. Pick %s at the top left to sync.", own, own, own)
			end
		end,
		auto = {
			get = function () return P.auto and P.auto.bosses end,
			set = function (on) P.LoadAutoSync("bosses", on) end,
			tip = "When on, this character gets these achievements from your other " .. P.NAME[P.Own()] .. " characters each time it logs in, up to its progression stage, with their titles and rewards (reward items come by mail). On by default.",
		},
		tip = function ()
			return "Gives this character the city achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles, mounts, and rewards come with them). Kills stay with each character. Nothing is taken away."
		end,
		run = sync.run,
	})
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - J.SYNC_BAR_HEIGHT)

	-----------------------------------------
	-- loading and drawing

	local function status(text)
		clearModels()
		pg:Status(text)
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local function failed()
			loading = false
			status("Cities couldn't be loaded. Try again in a moment.")
		end
		-- another view needs only what it has not shown yet
		for _, f in ipairs(factions()) do
			if not bosses[f] then
				status("Loading Cities...")
				if loading then return end
				loading = true
				P.LoadBosses(f, function (list)
					if not list then failed() return end
					loading = false
					bosses[f] = list
					render()
				end)
				return
			end
		end
		if not ach or ach.view ~= view() then
			status("Loading Cities...")
			if loading then return end
			loading = true
			P.LoadAchievements(view(), function (a)
				if not a then failed() return end
				loading = false
				ach = a
				P.RefreshSyncBar()
				render()
			end)
			return
		end
		clearModels()
		pg:Begin()
		local ok, err = pcall(function () for _, f in ipairs(factions()) do targets(f) end raids() end)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
		placeModels()
	end

	panel.Render = function ()
		bosses, ach = {}, nil
		render()
	end

	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	name = "Cities",
	icon = "Interface\\Icons\\INV_Misc_Head_Human_01",
	build = build,
	onShow = function (p)
		P.OnShow(KEY)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide(KEY) end,
})
