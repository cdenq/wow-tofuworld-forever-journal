-- Tofu Worldview fork: the PvP top tab's Honor Rank sub-tab (key pvp; PvP silo V6, faction split in build 1, views in the Honor Rank rework). Shared code: TofuPvp.lua. Server: PVPK and PVPS (src/JournalTofuPvp.cpp).
--
-- Views (the master view, P.RankView): Account, Horde, or Alliance; no Character view. The rank is always a faction's: the summed lifetime honorable kills of the account's characters of that faction, against the Journal's rank thresholds (Journal::PvpRank); the account view shows both side by side, Horde first.
-- From the top: the Sync row (core's J.CreateSyncBar), its red text shown only while this character's rank titles are behind its own faction's rank or it lacks one of its faction's honorable kill achievements; the achievements box (core's box: the view's faction's 14 rank achievements, or all 28 on the account view); the rank of the view's faction, or both (icon, "Rank N: <title>", the bar "<faction>: n / m kills"); four cards (the view's total, this character, today, and yesterday); the Rank Ladder (both factions' icons and titles on the account view; each rank's kills, twink unlocks, and what its achievement mails); and Contributions, the view's characters. The arrow before the last two opens and closes them.
-- Sync (the row at the top of the page) gives this character its own faction's rank titles and rank achievements in every view but the other faction's; its Auto-sync is on by default.

local J = Journal
local P = J.Pvp

-- The rank bars' colors.
local BAR = { H = { 0.6, 0.12, 0.08 }, A = { 0.12, 0.3, 0.62 } }

-- The faction crests in the Contributions list (the game's PvP flag icons; the crest fills the top left of the texture).
local CREST, CREST_COORDS = J.FACTION_CREST, J.FACTION_CREST_COORDS

-- The framed icon of a faction's total.
local CREST_ICON = { H = "Interface\\Icons\\Achievement_PVP_H_H", A = "Interface\\Icons\\Achievement_PVP_A_A" }
-- The picture behind each faction's rank: the loading screen of its officers' hall.
local HALL = { H = "Interface\\Glues\\LoadingScreens\\LoadScreenHallofLegends", A = "Interface\\Glues\\LoadingScreens\\LoadScreenChampionsHall" }

local function build(panel)
	local pg = P.Page(panel)
	local rk, ach, loading = nil, nil, false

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

	-- What a rank's achievement mails a faction: { item, quality, name }, or nil.
	local function rankReward(r, team)
		local t = rk and rk.ranks[r]
		return t and (team == rk.rankTeam and t.reward or team ~= rk.rankTeam and t.otherReward) or nil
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
			if not ach or P.View() ~= own then return end
			local open = {}
			for _, e in ipairs(ach.entries("HONOR")) do
				if not J.StageLocked(e.era) then table.insert(open, e) end
			end
			local missing = P.MissingHere({ open })
			if missing > 0 then
				return string.format("This character is missing %d honorable kill achievement%s your %s characters have; sync to get %s.", missing, missing == 1 and "" or "s", P.NAME[own], missing == 1 and "it" or "them")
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
			tip = "When on, this character gets your account's rank titles at login and after each honorable kill, and its honorable kill achievements at login. On by default.",
		},
		tip = function ()
			return "Gives this character the honor rank your " .. P.NAME[P.Own()] .. " characters have reached together: each rank's title and its rank achievement, up to that rank. It also gives the honorable kill achievements they have earned. Nothing is taken away, and honor and honorable kills stay with each character."
		end,
		run = function ()
			P.SyncRank(true, nil, function (granted, _, _, achievements, held, gm)
				if achievements and achievements > 0 then P.Forget() end
				if granted == nil then
					J.Print("Sync didn't answer. Try again in a moment.")
				elseif gm then
					J.Print("Sync gives no achievements in GM mode. Type .gm off, then Sync again.")
				elseif achievements > 0 then
					J.Print(string.format("Sync: %d rank title%s and %d honorable kill achievement%s added to this character.", granted, granted == 1 and "" or "s", achievements, achievements == 1 and "" or "s"))
				elseif granted > 0 then
					J.Print(string.format("Sync: %d rank title%s added to this character.", granted, granted == 1 and "" or "s"))
				elseif held and held > 0 then
					J.Print(string.format("Sync: nothing to add right now. %d honorable kill achievement%s past this character's progression stage, so Sync again after advancing.", held, held == 1 and " is" or "s are"))
				else
					J.Print("Sync: this character already has every rank title and honorable kill achievement your " .. P.NAME[P.Own()] .. " characters have earned.")
				end
				P.RefreshCompletion()
				reload()
			end)
		end,
	})
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - J.SYNC_BAR_HEIGHT)

	-- The hover of the ladder's Unlocks heading (Chris, 2026-12-24).
	local function unlocksTip(tip)
		tip:AddLine("Level 19 Twink Unlocks")
		tip:AddLine("Each rank lets this character buy more from the three twink vendors on GM Island: Perrin Gravecamp (buffs), Victor Flagg (consumables), and Pyria Dawnduel (enchant scrolls).", 1, 1, 1, true)
		tip:AddLine("These goods cost gold or honor and only work at level 19 or lower.", 0.7, 0.7, 0.7, true)
	end

	local function rewardsTip(tip)
		tip:AddLine("Reward by Mail")
		tip:AddLine("Comes in the mail to each character that reaches the rank, with the rank's achievement.", 1, 1, 1, true)
	end

	-- A reward at x: its icon, and with a width its name; the hover is the item's, Shift links it, and Ctrl tries it on.
	local function drawReward(item, x, top, w)
		local _, _, _, hex = J.QualityColor(item.quality)
		J.QueryItem(item.item)
		local b = pg:Link(P.Icon(J.ItemIcon(item.item), 16) .. (w and " " .. hex .. item.name .. "|r" or ""), nil, function () J.HandleItemClick(item.item, item.name, item.quality) end, nil, { x, top + 2, w or 22 })
		b:SetScript("OnEnter", function (self) J.ShowItemTooltip(self, item.item) end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
	end

	-- One faction's rank in a card at x, w wide: the framed icon, the crest with "Rank N: <title>", and the bar toward the next rank, all centered between the card's top and bottom edges (Chris, 2026-12-23).
	local function drawRank(team, start, x, w)
		local f = rk.factions[team] or { rank = 0, kills = 0 }
		-- the card reaches from start + 10 to start - 66
		local middle = start - 28
		pg:FramedIcon(rankIcon(f.rank, team) or CREST[team], x + 10, middle + 20, 40)
		local left = x + 70
		local textW = w - 76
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
		local gap = pg.CARD_GAP

		-- the rank achievements (server box RANK: the view's faction's 14, or all 28 on the account view) and those about honorable kills (HONOR)
		local start = pg.y
		if ach then
			local entries = {}
			for _, key in ipairs({ "RANK", "HONOR" }) do
				for _, e in ipairs(ach.entries(key)) do table.insert(entries, e) end
			end
			pg:AchBox("pvp-RANK", "Achievements", entries, view, 0, render, w)
		end
		if pg.y ~= start then pg:Box(start) end

		-- the rank of each faction shown
		start = pg.y
		local rankW = math.floor((w - (#teams - 1) * gap) / #teams)
		pg.y = start - 56
		for i, team in ipairs(teams) do
			local x = (i - 1) * (rankW + gap)
			drawRank(team, start, x, rankW)
			pg:Screens(pg:Card(start, x, rankW), { HALL[team] })
		end
		pg.y = pg.y - pg.CARD_NEXT

		-- four cards: the view's total, this character, today, and yesterday (the view's characters), each its kills and its honor
		start = pg.y
		local col = math.floor((w - 3 * gap) / 4)
		local function card(i, label, icon, kills, honor, cap)
			local x = (i - 1) * (col + gap)
			pg:FramedIcon(icon, x + 2, start - 10, 32)
			pg:Cell(label, x + 48, start - 1, col - 48, GameFontNormal, 1, 0.82, 0)
			pg.y = start - 19
			pg:Stats({ { "kills", J.Number(kills), function (tip)
				tip:AddLine("Honorable Kills")
				tip:AddLine(label .. ".", 1, 1, 1)
				if i > 2 then tip:AddLine(P.DAY_LINE, 0.7, 0.7, 0.7, true) end
			end } }, x + 48, col - 48, 14)
			pg.y = start - 35
			pg:Stats({ { "honor", J.Number(honor) .. (cap and " / " .. J.Number(cap) or ""), function (tip)
				tip:AddLine(i > 2 and "Honor Gained" or "Honor")
				if i > 2 then tip:AddLine(label .. ".", 1, 1, 1) tip:AddLine(P.DAY_LINE, 0.7, 0.7, 0.7, true) else tip:AddLine("View in Currency tab.", 1, 1, 1) end
			end, i <= 2 and P.OpenCurrency or nil } }, x + 48, col - 48, 14)
			pg.y = start - 52
			pg:Card(start, x, col)
		end
		card(1, view == "E" and "Account" or P.NAME[view], view == "E" and "account" or CREST_ICON[view], rk.kills, rk.honor)
		card(2, "Character", "Interface\\Icons\\" .. (P.Own() == "H" and "INV_BannerPVP_01" or "INV_BannerPVP_02"), rk.ownKills, rk.ownHonor, rk.honorCap)
		card(3, "Today", "today", rk.todayKills, rk.todayHonor)
		card(4, "Yesterday", "yesterday", rk.yesterdayKills, rk.yesterdayHonor)
		pg.y = pg.y - pg.CARD_NEXT

		-- the ladder: all 14 ranks
		start = pg.y
		local _, _, ladderOpen = pg:FoldHeader("ladder", "Rank Ladder", rankIcon(14, teams[1]) or "wins", render, "The 14 ranks and what each one brings.")
		if ladderOpen then
			local both = #teams > 1
			-- each faction's icon and title from TITLE_X on, then Kills and Unlocks
			local TITLE_X, ICON_W, TITLE_W = 46, 24, both and 150 or 176
			local killsX = TITLE_X + #teams * (ICON_W + TITLE_W) + 4
			local unlocksX = killsX + (both and 66 or 90)
			-- the reward's name, or both factions' icons
			local rewardW = both and 96 or 190
			local rewardX = w - rewardW
			local headers = { { "Rank", 0, 44 } }
			local highest = 0
			for i, team in ipairs(teams) do
				table.insert(headers, { both and P.Crest(team, 14) .. " " .. P.FactionText(team) or "Title", TITLE_X + (i - 1) * (ICON_W + TITLE_W) + ICON_W, TITLE_W - 4 })
				local r = rk.factions[team] and rk.factions[team].rank or 0
				highest = math.max(highest, r)
			end
			local headTop = pg:Row(headers, GameFontNormalSmall, 0.7, 0.7, 0.7)
			pg:Link(P.Icon("kills", 14), nil, nil, "Honorable kills the rank needs.", { killsX, headTop + 2, 30 })
			if rk.hasUnlocks then pg:Link("|cffb3b3b3Unlocks|r", nil, nil, unlocksTip, { unlocksX, headTop, 100 }) end
			pg:Link("|cffb3b3b3Reward by Mail|r", nil, nil, rewardsTip, { rewardX, headTop, rewardW })
			-- gold the current rank, white a reached one, gray the rest
			local function shade(r, current)
				if r == current then return 1, 0.82, 0 elseif r < current then return 0.95, 0.95, 0.95 end
				return 0.5, 0.5, 0.5
			end
			for r = 1, 14 do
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
					if rk.hasUnlocks then table.insert(cells, { rk.unlocks[r] or "Nothing", unlocksX, rewardX - unlocksX - 12, cr, cg, cb }) end
					pg:Row(cells, GameFontHighlightSmall)
					pg.y = math.min(pg.y, top - 18)
					for i, team in ipairs(teams) do
						local reward = rankReward(r, team)
						if reward then drawReward(reward, rewardX + (i - 1) * 26, top, not both and rewardW or nil) end
					end
				end
			end
		end
		pg:Box(start)

		-- Contributions: the view's characters by kills
		start = pg.y
		local list = {}
		for _, c in ipairs(rk.characters) do table.insert(list, c) end
		local whose = view == "E" and "character on your account" or (P.NAME[view] .. " character on your account")
		local _, _, listOpen = pg:FoldHeader("contributions", "Contributions", "account", render, "Every " .. whose .. " and its share of the kills.")
		if listOpen then
			-- the columns' shares of the full width; c the left edges, cw the widths
			local c, cw, x = {}, {}, 0
			for i, share in ipairs({ 0.04, 0.07, 0.23, 0.09, 0.12, 0.13, 0.25, 0.07 }) do
				c[i], cw[i] = math.floor(x * w), math.floor(share * w) - 4
				x = x + share
			end
			local function before(a, b)
				if a.kills ~= b.kills then return a.kills > b.kills end
				return a.name < b.name
			end
			-- # is the place by kills, whatever the order shown
			table.sort(list, before)
			for i, ch in ipairs(list) do ch.place = i end
			local columns = {
				{ key = "place", head = "#", name = "Place", tip = "By honorable kills.", x = c[1], w = cw[1], value = function (ch) return ch.place end },
				{ key = "class", head = "Class", x = c[2], w = cw[2], value = function (ch) return (P.ClassName(ch.class) or "") .. " " .. (P.RACE_NAME[ch.race] or "") end },
				{ key = "name", head = "Character", x = c[3], w = cw[3], value = function (ch) return ch.name end },
				{ key = "faction", head = "Faction", x = c[4], w = cw[4], value = function (ch) return P.NAME[ch.team] end },
				{ key = "kills", icon = "kills", name = "Honorable Kills", x = c[5], w = cw[5], value = function (ch) return ch.kills end },
				{ key = "honor", icon = "honor", name = "Honor Held", x = c[6], w = cw[6], value = function (ch) return ch.honor end },
				{ key = "rank", head = "Personal Rank", tip = "Kill-to-rank equivalency.", x = c[7], w = cw[7], value = function (ch) return ch.own end },
				{ key = "share", head = "%", name = "Share of the Kills", x = c[8], w = cw[8], value = function (ch) return ch.kills end },
			}
			pg:SortRows("contributions", list, columns, before)
			pg:SortHeads("contributions", columns, render)
			if #list == 0 then
				pg:Line(view == "E" and "No characters on this account." or ("No " .. P.NAME[view] .. " characters on this account."), GameFontHighlightSmall, 0, 0.6, 0.6, 0.6)
			end
			for _, ch in ipairs(list) do
				local share = rk.kills > 0 and string.format("%d%%", math.floor(100 * ch.kills / rk.kills + 0.5)) or "-"
				local rowTop = pg.y
				pg:Row({
					{ tostring(ch.place), c[1], cw[1] },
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
	-- the rewards' icons came in
	J.On("ITEM_INFO", function () if panel:IsVisible() and rk then render() end end)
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
