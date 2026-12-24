-- Tofu Worldview fork: the PvP top tab's World Combat sub-tab (key pvpcombat; Chris, 2026-12-23). Shared code: TofuPvp.lua. Server: PVPG (figures, by P.LoadFigures), PVPA (achievement boxes DUEL, COMBAT, and LEADERS), PVPY combat (Sync).
--
-- Views (the master view), all four: Character this character's own figures, Horde and Alliance the faction's characters added up, Account both factions added up (P.Figure). Achievements count by the view as on Battlegrounds: Character counts the player's own faction, the account view each neutral achievement once per faction.
-- From the top: the Sync row (core's J.CreateSyncBar), then two cards, Duels and General, each with its figures and its achievements. The page lists no other statistic: each is on the page it is about.
-- Honor from duels, and the figures of P.OWN (honorable killing blows, honor earned, and deaths to the opposite faction), are counted from the day the server began to: the game keeps no total of them.

local J = Journal
local P = J.Pvp

J.RegisterViews("pvpcombat", { E = true, H = true, A = true, C = true })

-- The game's statistics shown here.
local DUELS_WON, DUELS_LOST, WORLD_KILLS, DEATHS = 319, 320, 381, 1501

local TILE_GAP, TILE_HEIGHT = 18, 54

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

	-- A card's title. It never says whose figures follow: the "Viewing" button does (Chris, 2026-12-23).
	local function title(text)
		local top = pg.y
		pg:Cell(text, 0, top, 200, GameFontNormalLarge, 1, 0.82, 0)
		pg.y = top - 22
	end

	-- Figures side by side: { label, value, hover(tip), gold }.
	local function tiles(list)
		local top = pg.y - 6
		local w = math.floor((pg.width - 12 - TILE_GAP * (#list - 1)) / #list)
		for i, t in ipairs(list) do
			local x = 6 + (i - 1) * (w + TILE_GAP)
			pg:Cell(t[1], x + 4, top - 1, w - 8, GameFontHighlightSmall, 0.8, 0.75, 0.6)
			local l = pg:Link("", nil, nil, t[3], { x, top, w })
			l:SetWidth(w)
			l:SetHeight(TILE_HEIGHT - 12)
			pg:Cell(t[2], x + 4, top - 16, w - 8, GameFontNormalHuge or GameFontNormalLarge, 1, t[4] and 0.82 or 1, t[4] and 0 or 1)
			pg.y = top - TILE_HEIGHT + 12
			pg:Card(top, x, w)
		end
		pg.y = top - TILE_HEIGHT - 2
	end

	-- A tile of one figure: its label, id, view, and hover text; own: it is the Journal's own count (P.OWN).
	local function tile(label, id, v, text, own)
		local function value(view) return J.Number(P.Figure(figures, id, view)) end
		return { label, value(v), function (tip)
			tip:AddLine(label)
			tip:AddLine(text, 1, 1, 1, true)
			split(tip, v, value)
			if own then tip:AddLine(P.OWN_SINCE, 0.7, 0.7, 0.7, true) end
		end }
	end

	local function duels(v)
		local start = pg.y
		title("Duels")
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
			end, true },
			tile("Duels Won", DUELS_WON, v, "Duels against bots count."),
			{ "Duels Fought", J.Number(fought(v)), function (tip)
				tip:AddLine("Duels Fought")
				tip:AddLine("Duels won and duels lost.", 1, 1, 1, true)
				split(tip, v, function (view) return J.Number(fought(view)) end)
			end },
			tile("Honor Gained from Duels", "duelHonor", v, "Winning a duel pays honor on this server. The game keeps no total of it, so the Journal counts it, only from the day this page was added."),
		})
		pg:AchBox("pvpcombat-DUEL", "Achievements", ach.entries("DUEL"), ach.view, 0, render)
		pg:Box(start)
	end

	-- The world combat achievements, then For The Horde! and For The Alliance!.
	local function combatEntries()
		local out = {}
		for _, key in ipairs({ "COMBAT", "LEADERS" }) do
			for _, e in ipairs(ach.entries(key)) do table.insert(out, e) end
		end
		return out
	end

	local function general(v)
		local start = pg.y
		title("General")
		tiles({
			tile("World Honorable Kills", WORLD_KILLS, v, "Enemy players and bots worth honor killed out in the world by you, or by your group near you. Wintergrasp counts, battlegrounds and arenas don't."),
			tile("World Killing Blows", P.OWN.WORLD_BLOWS, v, "Honorable kills out in the world where you landed the killing blow. Players, bots, and Wintergrasp count. NPCs, pets, and enemies too low to give honor don't.", true),
			tile("Lifetime Honor Earned", P.OWN.HONOR_EARNED, v, "Every point of honor earned, spent or not: kills, battlegrounds, quests, and duels. Other characters' as of their last save.", true),
		})
		tiles({
			tile("Deaths to Other Players", DEATHS, v, "Times another player or bot of either faction killed you, anywhere: the world, battlegrounds, and arenas. Being killed by a pet doesn't count."),
			tile("Deaths to the Opposite Faction", P.OWN.FACTION_DEATHS, v, "Deaths to players of the other faction, bots included, in the world and in battlegrounds, not in arenas.", true),
		})
		pg:AchBox("pvpcombat-COMBAT", "Achievements", combatEntries(), ach.view, 0, render)
		pg:Box(start)
	end

	local function draw()
		local v = view()
		duels(v)
		general(v)
	end

	-- The Sync row.
	local sync = P.TabSyncSpec("combat", "dueling or world combat achievement", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not ach or P.View() ~= P.Own() then return end
			local open = {}
			for _, list in ipairs({ ach.entries("DUEL"), combatEntries() }) do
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
			return "Gives this character the dueling and world combat achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles, mounts, and rewards come with them). Duels, honor, and statistics stay with each character. Nothing is taken away."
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
			pg:Status("Loading World Combat...")
			if loading then return end
			loading = true
			local function failed()
				loading = false
				pg:Status("World Combat couldn't be loaded. Try again in a moment.")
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
