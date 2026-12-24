-- Tofu Worldview fork: the PvP top tab's Honor Rank sub-tab (key pvp; PvP silo V6, faction split in build 1, views in the Honor Rank rework). Shared code: TofuPvp.lua. Server: PVPK, PVPS, and PVPX (src/JournalTofuPvp.cpp).
--
-- Views (the master view, P.RankView): Account, Horde, or Alliance; no Character view. The rank is always a faction's: the summed lifetime honorable kills of the account's characters of that faction, against the Journal's rank thresholds (Journal::PvpRank); the account view shows both side by side, Horde first.
-- From the top: the Sync row (core's J.CreateSyncBar), its red text shown only while this character's rank titles are behind its own faction's rank; the achievements box (core's box: the view's faction's 14 rank achievements, or all 28 on the account view) with the Pause XP or Resume XP button at its right; the rank of the view's faction, or both (icon, "Rank N: <title>", the bar "<faction>: n / m kills"); four cards (the view's total, this character, today, and yesterday); the Rank Ladder (both factions' icons and titles on the account view); and Contributions, the view's characters.
-- Sync (the row at the top of the page) gives this character its own faction's rank titles and rank achievements in every view but the other faction's; its Auto-sync is on by default.

local J = Journal
local P = J.Pvp

-- The width of the Pause XP / Resume XP button at the right of the achievements.
local XP_WIDTH = 100
-- The width of the ladder's and Contributions' buttons, flush with the right edge like the experience button.
local MORE_WIDTH = 110

-- The rank bars' colors.
local BAR = { H = { 0.6, 0.12, 0.08 }, A = { 0.12, 0.3, 0.62 } }

-- The faction crests in the Contributions list (the game's PvP flag icons; the crest fills the top left of the texture).
local CREST, CREST_COORDS = J.FACTION_CREST, J.FACTION_CREST_COORDS

-- The framed icon of a faction's total.
local CREST_ICON = { H = "Interface\\Icons\\Achievement_PVP_H_H", A = "Interface\\Icons\\Achievement_PVP_A_A" }
-- The picture behind each faction's rank: the loading screen of its officers' hall.
local HALL = { H = "Interface\\Glues\\LoadingScreens\\LoadScreenHallofLegends", A = "Interface\\Glues\\LoadingScreens\\LoadScreenChampionsHall" }

StaticPopupDialogs["JOURNAL_XP_PAUSE"] = {
	text = "%s",
	button1 = YES,
	button2 = NO,
	OnAccept = function (self, data)
		data = data or (self and self.data)
		if data then data.run() end
	end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

local function build(panel)
	local pg = P.Page(panel)
	local rk, ach, loading = nil, nil, false
	local ladderAll, accountAll = false, false

	-- A rank's title for a faction: the ranked faction's from the R rows, the other's from their last field.
	local function rankName(r, team)
		local t = rk and rk.ranks[r]
		local name = t and ((team and team ~= rk.rankTeam) and t.otherName or t.name)
		return name and name ~= "" and name ~= "-" and name or ("Rank " .. r)
	end

	-- The icon of a rank's achievement for a faction, or nil.
	local function rankIcon(r, team)
		local t = rk and rk.ranks[r]
		local info = t and P.AchievementInfo(team == rk.rankTeam and t.achievement or t.otherAchievement)
		return info and info.icon
	end

	local render

	local function reload()
		rk = nil
		render()
	end

	-- The Sync row.
	J.CreateSyncBar(panel, {
		-- this character's titles are behind its own faction's rank (not on the other faction's view, where Sync is off)
		notice = function ()
			local own = P.Own()
			local ownRank = rk and rk.factions[own] and rk.factions[own].rank
			if ownRank and (rk.view == "E" or rk.view == own) and rk.held < ownRank then
				return "This character's Honor Rank is outdated; sync to gain the appropriate unlocks."
			end
		end,
		blocked = function ()
			local own = P.NAME[P.Own()]
			if P.View() ~= P.Own() then
				return string.format("You're on a %s character, so Sync works only on the %s view. Pick %s at the top left to sync.", own, own, own)
			end
		end,
		auto = {
			get = function () return P.auto and P.auto.rank end,
			set = function (on) P.LoadAutoSync("rank", on) end,
			tip = "When on, this character gets your account's rank titles at login and after each honorable kill. On by default.",
		},
		tip = function ()
			return "Gives this character the honor rank your " .. P.NAME[P.Own()] .. " characters have reached together: each rank's title and its rank achievement, up to that rank. Nothing is taken away, and honor and honorable kills stay with each character."
		end,
		run = function ()
			P.SyncRank(true, nil, function (granted)
				if granted == nil then
					J.Print("Sync didn't answer. Try again in a moment.")
				elseif granted > 0 then
					J.Print(string.format("Sync: %d rank title%s added to this character.", granted, granted == 1 and "" or "s"))
				else
					J.Print("Sync: this character already has every rank title your " .. P.NAME[P.Own()] .. " characters have earned.")
				end
				P.RefreshCompletion()
				reload()
			end)
		end,
	})
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - J.SYNC_BAR_HEIGHT)

	local function setXp(paused)
		P.SetXpPaused(paused, function (result, now)
			if result == nil then
				J.Print("The server didn't answer. Try again in a moment.")
			elseif result == 1 then
				J.Print("Your challenge keeps your experience running. You can pause it once the challenge is done.")
			elseif result == 2 then
				J.Print("You don't have enough money for that.")
			else
				J.Print(now and "Experience paused. This character stays at its level until you resume it here." or "Experience resumed. This character levels again.")
			end
			if now ~= nil and rk and rk.xp then rk.xp.paused = now end
			render()
		end)
	end

	-- This character's experience pause: one button at the right of the achievements, its hover saying what it does (Chris, 2026-12-21).
	local function drawXp(top)
		local xp = rk.xp
		local tip = xp.refused and "This feature is not enabled for Challenge Mode characters. See your [Accomplishments > Challenges] tab."
			or xp.paused and "Resume experience gain for this character."
			or "Stop experience gain for this character to, for instance, stay at level 19 for the twinking bracket."
		pg:Button(xp.paused and "Resume XP" or "Pause XP", pg.width - XP_WIDTH, top, XP_WIDTH, function ()
			local pause = not xp.paused
			local cost = xp.cost > 0 and (" This costs " .. J.Money(xp.cost) .. ".") or ""
			local ask = pause and "Pause experience? This character stays at level " .. (UnitLevel("player") or "?") .. " until you resume it." or "Resume experience? This character will level again."
			StaticPopup_Show("JOURNAL_XP_PAUSE", ask .. cost, nil, { run = function () setXp(pause) end })
		end, tip, not xp.refused)
	end

	-- One faction's rank in a card at x, w wide: the framed icon, the crest with "Rank N: <title>", and the bar toward the next rank, all centered between the card's top and bottom edges (Chris, 2026-12-23).
	local function drawRank(team, start, x, w)
		local f = rk.factions[team] or { rank = 0, kills = 0 }
		-- the card reaches from start + 6 to start - 62
		local middle = start - 28
		pg:FramedIcon(rankIcon(f.rank, team) or CREST[team], x + 16, middle + 20, 40)
		local left = x + 76
		local textW = w - 88
		local h, title = pg:Cell(P.Crest(team, 18) .. " " .. (f.rank > 0 and string.format("Rank %d: %s", f.rank, rankName(f.rank, team)) or "No Rank Yet"), left, middle, textW, GameFontNormalLarge, 1, 0.82, 0)
		-- title, 6 px, and the bar's 14 px
		local top = middle + math.floor((h + 20) / 2)
		title:ClearAllPoints()
		title:SetPoint("TOPLEFT", pg.content, "TOPLEFT", left, top)
		local nextRank = rk.ranks[f.rank + 1]
		local base = f.rank > 0 and rk.ranks[f.rank] and rk.ranks[f.rank].need or 0
		local text = P.Icon("kills", 12) .. " " .. J.Number(f.kills) .. (nextRank and (" / " .. J.Number(nextRank.need)) or "")
		local color = BAR[team]
		local s = pg:Bar(nextRank and f.kills - base or 1, nextRank and nextRank.need - base or 1, text, left, color[1], color[2], color[3], textW, top - h - 6)
		s:EnableMouse(true)
		local name = P.NAME[team]
		local nextText = nextRank and string.format(" %s more for Rank %d.", J.Number(math.max(0, nextRank.need - f.kills)), f.rank + 1) or ""
		J.SetTooltip(s, "Your " .. name .. " rank: the honorable kills of all your " .. name .. " characters, added up. Every kill counts, bots included." .. nextText)
	end

	local function draw()
		local view = rk.view
		local w = pg.width

		-- the factions shown: the view's, or both on the account view, Horde first
		local teams = view == "E" and { "H", "A" } or { view }
		local gap = 12

		-- the rank achievements (server box RANK): the view's faction's 14, or all 28 on the account view; the experience button at their right
		local start = pg.y
		if ach then
			pg:AchBox("pvp-RANK", "Achievements", ach.entries("RANK"), view, 0, render, rk.xp and (w - XP_WIDTH - 10) or w)
		end
		if rk.xp then
			drawXp(start)
			pg.y = math.min(pg.y, start - 22)
		end
		if pg.y ~= start then pg:Box(start) end

		-- the rank of each faction shown
		start = pg.y
		local rankW = math.floor((w - (#teams - 1) * gap) / #teams)
		pg.y = start - 62
		for i, team in ipairs(teams) do
			local x = (i - 1) * (rankW + gap)
			drawRank(team, start, x, rankW)
			pg:Screens(pg:Card(start, x, rankW), { HALL[team] }, rankW + 12, 68)
		end
		pg.y = pg.y - 14

		-- four cards: the view's total, this character, today, and yesterday (the view's characters), each its kills and its honor
		start = pg.y
		local col = math.floor((w - 3 * gap) / 4)
		local function card(i, label, icon, kills, honor, cap)
			local x = (i - 1) * (col + gap)
			pg:FramedIcon(icon, x + 8, start - 7, 32)
			pg:Cell(label, x + 54, start - 1, col - 54, GameFontNormal, 1, 0.82, 0)
			pg.y = start - 19
			pg:Stats({ { "kills", J.Number(kills), function (tip)
				tip:AddLine("Honorable Kills")
				tip:AddLine(label .. ".", 1, 1, 1)
			end } }, x + 54, col - 54, 14)
			pg.y = start - 35
			pg:Stats({ { "honor", J.Number(honor) .. (cap and " / " .. J.Number(cap) or ""), function (tip)
				tip:AddLine(i > 2 and "Honor Gained" or "Honor")
				if i > 2 then tip:AddLine(label .. ".", 1, 1, 1) else tip:AddLine("View in Currency tab.", 1, 1, 1) end
			end, i <= 2 and P.OpenCurrency or nil } }, x + 54, col - 54, 14)
			pg.y = start - 54
			pg:Card(start, x, col)
		end
		card(1, view == "E" and "Account" or P.NAME[view], view == "E" and "account" or CREST_ICON[view], rk.kills, rk.honor)
		card(2, "Character", "Interface\\Icons\\" .. (P.Own() == "H" and "INV_BannerPVP_01" or "INV_BannerPVP_02"), rk.ownKills, rk.ownHonor, rk.honorCap)
		card(3, "Today", "today", rk.todayKills, rk.todayHonor)
		card(4, "Yesterday", "yesterday", rk.yesterdayKills, rk.yesterdayHonor)
		pg.y = start - 68

		-- the ladder: from two ranks below the lowest rank shown to two above the highest, or all 14
		start = pg.y
		pg:Header("Rank Ladder", rankIcon(14, teams[1]) or "wins", 0, w - MORE_WIDTH - 10)
		pg:Button(ladderAll and "Collapse" or "Expand", w - MORE_WIDTH, start - 2, MORE_WIDTH, function () ladderAll = not ladderAll render() end,
			ladderAll and "Show only the ranks around the current one." or "Show all 14 ranks.")
		local both = #teams > 1
		-- each faction's icon and title from TITLE_X on, then Kills and Unlocks
		local TITLE_X, ICON_W, TITLE_W = 46, 24, both and 150 or 176
		local killsX = TITLE_X + #teams * (ICON_W + TITLE_W) + 4
		local unlocksX = killsX + (both and 66 or 90)
		local headers = { { "Rank", 0, 44 } }
		local lowest, highest = 14, 0
		for i, team in ipairs(teams) do
			table.insert(headers, { both and P.Crest(team, 14) .. " " .. P.FactionText(team) or "Title", TITLE_X + (i - 1) * (ICON_W + TITLE_W) + ICON_W, TITLE_W - 4 })
			local r = rk.factions[team] and rk.factions[team].rank or 0
			lowest, highest = math.min(lowest, r), math.max(highest, r)
		end
		if rk.hasUnlocks then table.insert(headers, { "Unlocks", unlocksX, w - unlocksX }) end
		local headTop = pg:Row(headers, GameFontNormalSmall, 0.7, 0.7, 0.7)
		pg:Link(P.Icon("kills", 14), nil, nil, "Honorable kills the rank needs.", { killsX, headTop + 2, 30 })
		local lo, hi = 1, 14
		if not ladderAll then
			lo = math.max(1, lowest - 2)
			hi = math.min(14, math.max(highest, 1) + 2)
		end
		-- gold the current rank, white a reached one, gray the rest
		local function shade(r, current)
			if r == current then return 1, 0.82, 0 elseif r < current then return 0.95, 0.95, 0.95 end
			return 0.5, 0.5, 0.5
		end
		for r = lo, hi do
			local rr = rk.ranks[r]
			if rr then
				local top = pg.y
				-- the shared columns: gold only on a page of one faction
				local cr, cg, cb = shade(r, both and highest + 0.5 or highest)
				local cells = { { tostring(r), 0, 44, cr, cg, cb } }
				for i, team in ipairs(teams) do
					local current = rk.factions[team] and rk.factions[team].rank or 0
					local x = TITLE_X + (i - 1) * (ICON_W + TITLE_W)
					local tr, tg, tb = shade(r, current)
					table.insert(cells, { rankName(r, team), x + ICON_W, TITLE_W - 4, tr, tg, tb })
					local icon = rankIcon(r, team)
					if icon then
						local dim = r > current and 0.35 or 1
						pg:Texture(icon, x, top + 2, 16, 16, nil, dim, dim, dim)
					end
				end
				table.insert(cells, { J.Number(rr.need), killsX, unlocksX - killsX - 4, cr, cg, cb })
				if rk.hasUnlocks then table.insert(cells, { rk.unlocks[r] or "Nothing", unlocksX, w - unlocksX, cr, cg, cb }) end
				pg:Row(cells, GameFontHighlightSmall)
			end
		end
		pg:Box(start)

		-- Contributions: the view's characters by kills, the top 3 or all
		start = pg.y
		local list = {}
		for _, c in ipairs(rk.characters) do table.insert(list, c) end
		table.sort(list, function (a, b)
			if a.kills ~= b.kills then return a.kills > b.kills end
			return a.name < b.name
		end)
		pg:Header("Contributions", "account", 0, 300)
		local whose = view == "E" and "character on your account" or (P.NAME[view] .. " character on your account")
		if #list > 3 then
			pg:Button(accountAll and "Show Top 3" or string.format("Show All (%d)", #list), w - MORE_WIDTH, start - 2, MORE_WIDTH, function () accountAll = not accountAll render() end,
				"Every " .. whose .. " and its share of the kills.")
		end
		-- the columns' shares of the full width; c the left edges, cw the widths
		local c, cw, x = {}, {}, 0
		for i, share in ipairs({ 0.04, 0.07, 0.23, 0.09, 0.12, 0.13, 0.25, 0.07 }) do
			c[i], cw[i] = math.floor(x * w), math.floor(share * w) - 4
			x = x + share
		end
		local top = pg.y
		pg:Row({ { "#", c[1], cw[1] }, { "Character", c[3], cw[3] }, { "Faction", c[4], cw[4] }, { "%", c[8], cw[8] } }, GameFontNormalSmall, 0.7, 0.7, 0.7)
		pg:Link(P.Icon("kills", 14), nil, nil, "Honorable kills.", { c[5], top + 2, cw[5] })
		pg:Link(P.Icon("honor", 14), nil, nil, "Honor held.", { c[6], top + 2, cw[6] })
		pg:Link("|cffb3b3b3Personal Rank|r", nil, nil, "Kill-to-rank equivalency.", { c[7], top, cw[7] })
		if #list == 0 then
			pg:Line(view == "E" and "No characters on this account." or ("No " .. P.NAME[view] .. " characters on this account."), GameFontHighlightSmall, 0, 0.6, 0.6, 0.6)
		end
		for i, ch in ipairs(list) do
			if not accountAll and i > 3 then break end
			local share = rk.kills > 0 and string.format("%d%%", math.floor(100 * ch.kills / rk.kills + 0.5)) or "-"
			local rowTop = pg.y
			pg:Row({
				{ tostring(i), c[1], cw[1] },
				{ P.ClassColored(ch.name, ch.class) .. (ch.me and "  (you)" or ""), c[3], cw[3] },
				{ J.Number(ch.kills), c[5], cw[5] },
				{ J.Number(ch.honor), c[6], cw[6] },
				{ ch.own > 0 and string.format("%d %s", ch.own, rankName(ch.own, ch.team)) or "-", c[7], cw[7] },
				{ share, c[8], cw[8] },
			}, GameFontHighlightSmall)
			pg:CharacterIcons(ch, c[2], rowTop + 2)
			pg.y = math.min(pg.y, rowTop - 19)
			if CREST[ch.team] then pg:Texture(CREST[ch.team], c[4] + 8, rowTop + 2, 18, 18, CREST_COORDS) end
		end
		pg:Box(start)
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local view = P.RankView()
		if not rk or rk.view ~= view then
			pg:Status("Loading your honor rank...")
			if loading then return end
			loading = true
			P.LoadRank(view, function (k)
				if not k then loading = false pg:Status("Your honor rank couldn't be loaded. Try again in a moment.") return end
				P.LoadAchievements(view, function (a)
					loading = false
					rk, ach = k, a
					P.RefreshSyncBar()
					render()
				end)
			end)
			return
		end
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		rk, ach = nil, nil
		render()
	end
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvp", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.OnShow("pvp") -- also refreshes the Sync row (J.RefreshTitleSync)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvp") end,
})
