-- Tofu Worldview fork: the PvP top tab's first sub-tab, World (key pvpcombat; once named World Combat, then Combat; Chris, 2026-12-25). Shared code: TofuPvp.lua. Server: PVPG (figures, by P.LoadFigures), PVPV (honor vendors), PVPA (achievement boxes COMBAT and DUEL), PVPY combat (Sync).
--
-- Views (the master view), all four: Character this character's own figures, Horde and Alliance the faction's characters added up, Account both factions added up (P.Figure). Achievements count by the view as on Battlegrounds: Character counts the player's own faction, the account view each neutral achievement once per faction.
-- From the top: the Sync row (core's J.CreateSyncBar); this character's honor points with Honor Vendors (pg:PointsCard); Combat, with enemy faction kills and honor gained (Account or faction, Character, Today, Yesterday), kills of and deaths to Players and NPCs, and the enemy faction kill achievements; then Duels. Figures of one battleground or arena are on their own pages.
-- Enemy faction kills (PvP kills until 2026-12-26) are every kill of the enemy faction, NPCs too; honorable kills, which the ranks count, are on Honor Rank. A bot counts as a player: it plays a character.
-- Honor from duels, and the figures of P.OWN, are counted from the day the server began to: the game keeps no total of them.

local J = Journal
local P = J.Pvp

J.RegisterViews("pvpcombat", { E = true, H = true, A = true, C = true })

-- The game's statistics shown here.
local DUELS_WON, DUELS_LOST, DEATHS = 319, 320, 1501

local TILE_GAP = 10

local function build(panel)
	local pg = P.Page(panel)
	local figures, ach, loading = nil, nil, false
	local render

	local function view() return J.ViewFor("pvpcombat") end

	-- "Horde n" and "Alliance n" under a hover on the account view; text(view) gives each.
	local function split(tip, v, text)
		if v ~= "E" then return end
		for _, f in ipairs({ "H", "A" }) do tip:AddLine(P.FactionText(f) .. "  " .. text(f), 1, 1, 1) end
	end

	-- Figures side by side: { label, value, hover(tip), icon }.
	local function tiles(list)
		local top = pg.y
		local w = math.floor((pg.width - TILE_GAP * (#list - 1)) / #list)
		for i, t in ipairs(list) do pg:Tile(t[4], t[2], t[1], t[3], (i - 1) * (w + TILE_GAP), top, w) end
		pg.y = top - pg.TILE_HEIGHT - 8
	end

	-- A tile of one figure: its label, icon, id, view, and hover text; own: it is the Journal's own count (P.OWN); plus: another figure's id added to it.
	local function tile(label, icon, id, v, text, own, plus)
		local function value(view) return J.Number(P.Figure(figures, id, view) + (plus and P.Figure(figures, plus, view) or 0)) end
		return { label, value(v), function (tip)
			tip:AddLine(label)
			tip:AddLine(text, 1, 1, 1, true)
			split(tip, v, value)
			if own then tip:AddLine(P.OWN_SINCE, 0.7, 0.7, 0.7, true) end
		end, icon }
	end

	local function duels(v)
		local start = pg.y
		-- a title never says whose figures follow: the "Viewing" button does (Chris, 2026-12-23)
		local _, _, open = pg:FoldHeader("duels", "Duels", "duels", render, "Duels won and fought, and their achievements.")
		if not open then
			pg:Box(start)
			return
		end
		local function fought(view) return P.Figure(figures, DUELS_WON, view) + P.Figure(figures, DUELS_LOST, view) end
		local function percent(view)
			local all = fought(view)
			return all > 0 and math.floor(100 * P.Figure(figures, DUELS_WON, view) / all) .. "%" or "--"
		end
		tiles({
			{ "Duels Won, Percent", percent(v), function (tip)
				tip:AddLine("Duels Won, Percent")
				tip:AddLine("Duels won of duels fought. A duel that ends because someone fled counts for neither side, as in the game's own statistics.", 1, 1, 1, true)
				split(tip, v, percent)
			end, "wins" },
			tile("Duels Won", "duelsWon", DUELS_WON, v, "Duels against bots count."),
			{ "Duels Fought", J.Number(fought(v)), function (tip)
				tip:AddLine("Duels Fought")
				tip:AddLine("Duels won and duels lost.", 1, 1, 1, true)
				split(tip, v, function (view) return J.Number(fought(view)) end)
			end, "kills" },
			tile("Honor Gained from Duels", "honor", "duelHonor", v, "Winning a duel pays honor on this server. The game keeps no total of it, so the Journal counts it, only from the day this page was added."),
		})
		pg:AchBox("pvpcombat-DUEL", "Achievements", ach.entries("DUEL"), ach.view, 0, render)
		pg:Box(start)
	end

	-- A cell of figures: a framed icon, a title, and lines of { icon, text, hover }.
	local CELL_HEIGHT = 66
	local function cell(x, top, w, icon, title, lines)
		pg:CellCard(x, top, w, CELL_HEIGHT)
		pg:FramedIcon(icon, x + 13, top - 17, 32)
		pg:Cell(title, x + 58, top - 9, w - 64, GameFontNormal, 1, 0.82, 0)
		for i, l in ipairs(lines) do
			pg.y = top - 10 - i * 17
			pg:Stats({ l }, x + 58, w - 64, 14)
		end
	end

	-- A figure and its hover: title, what it counts, each faction's part on the account view, and more(tip).
	local function figure(icon, title, what, v, value, more)
		return { icon, J.Number(value(v)), function (tip)
			tip:AddLine(title)
			tip:AddLine(what, 1, 1, 1, true)
			split(tip, v, function (f) return J.Number(value(f)) end)
			if more then more(tip) end
		end }
	end

	local function of(...)
		local ids = { ... }
		return function (view)
			local sum = 0
			for _, id in ipairs(ids) do sum = sum + P.Figure(figures, id, view) end
			return sum
		end
	end

	local PVP_KILL = "Enemy players of any level and the enemy faction's NPCs, killed by you or by your group near you. Honorable kills are counted in."
	local function since(tip) tip:AddLine(P.OWN_SINCE, 0.7, 0.7, 0.7, true) end

	local function combat(v)
		local start = pg.y
		local _, _, open = pg:FoldHeader("combat", "Combat", "kills", render, "Enemy faction kills, deaths, and honor gained, and their achievements.")
		if not open then
			pg:Box(start)
			return
		end
		-- the view's total (a character's own faction on Character), this character, today, and yesterday: enemy faction kills and the honor gained
		local faction = v == "C" and P.Own() or v
		local top, w = pg.y, math.floor((pg.width - TILE_GAP * 3) / 4)
		local function day(tip) tip:AddLine(P.DAY_LINE, 0.7, 0.7, 0.7, true) end
		local function card(i, icon, title, view, kills, honor, own)
			cell((i - 1) * (w + TILE_GAP), top, w, icon, title, {
				figure("kills", "Enemy Faction Kills", PVP_KILL, view, of(kills), not own and day or nil),
				figure("honor", "Honor Gained", "Every point of honor gained, spent or not: kills, battlegrounds, quests, and duels.", view, of(honor), own and since or day),
			})
		end
		card(1, faction == "E" and "account" or faction == "H" and "leadersH" or "leadersA", faction == "E" and "Account" or P.NAME[faction], faction, P.PVP.ALL, P.OWN.HONOR_EARNED, true)
		card(2, P.Own() == "H" and "leadersH" or "leadersA", "Character", "C", P.PVP.ALL, P.OWN.HONOR_EARNED, true)
		card(3, "today", "Today", v, P.PVP.TODAY, P.PVP.HONOR_TODAY)
		card(4, "yesterday", "Yesterday", v, P.PVP.YESTERDAY, P.PVP.HONOR_YESTERDAY)
		-- what was killed, and what killed: bots are players, as they play characters
		top, w = top - CELL_HEIGHT - 8, math.floor((pg.width - TILE_GAP) / 2)
		cell(0, top, w, "blows", "Players", {
			figure("kills", "Players Killed", "Enemy players of any level, in the world, battlegrounds, and arenas. Every honorable kill is one.", v, of(P.PVP.PLAYERS)),
			figure("deaths", "Deaths to Players", "Times another player killed you, anywhere, by hand or through a pet.", v, of(DEATHS, P.OWN.PET_DEATHS)),
		})
		cell(w + TILE_GAP, top, w, "cities", "NPCs", {
			figure("kills", "NPCs Killed", "The enemy faction's guards, townsfolk, soldiers, and leaders, of any level. Wild creatures and monsters don't count.", v, of(P.OWN.NPC_KILLS), since),
			figure("deaths", "Deaths to NPCs", "Times one of the enemy faction's NPCs killed you.", v, of(P.OWN.NPC_DEATHS), since),
		})
		pg.y = top - CELL_HEIGHT - 8
		pg:AchBox("pvpcombat-COMBAT", "Achievements", ach.entries("COMBAT"), ach.view, 0, render)
		pg:Box(start)
	end

	local function draw()
		local v = view()
		-- this character's honor, in every view (Chris, 2026-12-25), then Combat above Duels
		pg:PointsCard({ kind = "H", icon = "honor", label = "Honor Points", value = figures.honor, cap = figures.honorCap, vendors = "Honor Vendors", screens = { P.WINTERGRASP_SCREEN }, redraw = render })
		combat(v)
		duels(v)
	end

	-- The Sync row.
	local sync = P.TabSyncSpec("combat", "enemy faction kill, dueling, or world combat achievement", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not ach or P.View() ~= P.Own() then return end
			local open = {}
			for _, list in ipairs({ ach.entries("DUEL"), ach.entries("COMBAT") }) do
				for _, e in ipairs(list) do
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
			get = function () return P.auto and P.auto.combat end,
			set = function (on) P.LoadAutoSync("combat", on) end,
			tip = "When on, this character gets these achievements from your other " .. P.NAME[P.Own()] .. " characters each time it logs in, up to its progression stage, with their titles and rewards (reward items come by mail). On by default.",
		},
		tip = function ()
			return "Gives this character the enemy faction kill, dueling, and world combat achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles, mounts, and rewards come with them). Kills, honor, and statistics stay with each character. Nothing is taken away."
		end,
		run = sync.run,
	})
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - J.SYNC_BAR_HEIGHT)

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local boxView = P.BoxView("pvpcombat")
		if not figures or not ach or ach.view ~= boxView then
			pg:Status("Loading World...")
			if loading then return end
			loading = true
			local function failed()
				loading = false
				pg:Status("This page couldn't be loaded. Try again in a moment.")
			end
			local function boxes()
				P.LoadAchievements(boxView, function (a)
					if not a then failed() return end
					loading = false
					ach = a
					P.RefreshSyncBar()
					render()
				end)
			end
			-- another view needs only its achievements
			if figures then boxes() return end
			P.LoadFigures(function (f)
				if not f then failed() return end
				figures = f
				boxes()
			end)
			return
		end
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		figures, ach = nil, nil
		render()
	end

	-- A duel ends while the page may be open; the honor and the statistics follow within the second.
	local events = CreateFrame("Frame")
	events:RegisterEvent("DUEL_FINISHED")
	events:SetScript("OnEvent", function ()
		if panel:IsVisible() and figures then J.Debounce("pvpcombat", 2, function () if panel:IsVisible() then panel.Render() end end) end
	end)
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvpcombat", {
	enabled = true,
	icon = "Interface\\Icons\\Ability_DualWield",
	build = build,
	onShow = function (p)
		P.OnShow("pvpcombat") -- also refreshes the Sync row (J.RefreshTitleSync)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvpcombat") end,
})
