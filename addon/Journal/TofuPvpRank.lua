-- Tofu Worldview fork: the PvP top tab's Honor Rank sub-tab (key pvp; PvP silo V6, faction split in build 1, views in the Honor Rank rework). Shared code: TofuPvp.lua. Server: PVPK, PVPS, and PVPX (src/JournalTofuPvp.cpp).
--
-- Views (the master view, P.RankView): Account, Horde, or Alliance; no Character view. The rank is always a faction's: the summed lifetime honorable kills of the account's characters of that faction, against the Journal's rank thresholds (Journal::PvpRank); the account view shows the higher of the two, tagged "(Highest earned: <faction>)".
-- From the top: the Sync row (core's J.CreateSyncBar), its red text shown only while this character's rank titles are behind its own faction's rank; the achievements box (core's box: the view's faction's 14 rank achievements, or all 28 on the account view); the rank (icon, "Rank N: <title>", the bar "n / m kills") at the left and the Pause XP or Resume XP button at the right; four boxes (the view's total, this character, today, and yesterday); the rank ladder; and Contributions, the view's characters.
-- Sync (the row at the top of the page) gives this character its own faction's rank titles and rank achievements in every view but the other faction's; its Auto-sync is on by default.

local J = Journal
local P = J.Pvp

-- The width of the Pause XP / Resume XP button at the right of the rank.
local XP_WIDTH = 100
-- The width of the ladder's and Contributions' buttons, flush with the right edge like the experience button.
local MORE_WIDTH = 110

-- The faction crests in the Contributions list (the game's PvP flag icons; the crest fills the top left of the texture).
local CREST = { H = "Interface\\TargetingFrame\\UI-PVP-Horde", A = "Interface\\TargetingFrame\\UI-PVP-Alliance" }
local CREST_COORDS = { 0, 0.62, 0, 0.62 }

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

	local render

	local function reload()
		rk = nil
		render()
	end

	-- The Sync row. This page sets no panel.syncSpec, so the title bar shows no Sync for it.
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

	local function honorLink(text, x, at)
		return pg:Link(text, x, P.OpenCurrency, "View in Currency tab.", at)
	end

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

	-- This character's experience pause: one button at the right of the rank, its hover saying what it does (Chris, 2026-12-21).
	local function drawXp(top)
		local xp = rk.xp
		local tip = xp.refused and "This feature is not enabled for Challenge Mode characters. See your [Accomplishments > Challenges] tab."
			or xp.paused and "Resume experience gain for this character."
			or "Stop experience gain for this character to, for instance, stay at level 19 for the twinking bracket."
		pg:Button(xp.paused and "Resume XP" or "Pause XP", pg.width - XP_WIDTH, top - 2, XP_WIDTH, function ()
			local pause = not xp.paused
			local cost = xp.cost > 0 and (" This costs " .. J.Money(xp.cost) .. ".") or ""
			local ask = pause and "Pause experience? This character stays at level " .. (UnitLevel("player") or "?") .. " until you resume it." or "Resume experience? This character will level again."
			StaticPopup_Show("JOURNAL_XP_PAUSE", ask .. cost, nil, { run = function () setXp(pause) end })
		end, tip, not xp.refused)
	end

	-- " (Highest earned: <faction>)" on the account view.
	local function highest()
		return rk.view == "E" and (" (Highest earned: " .. P.FactionText(rk.rankTeam) .. ")") or ""
	end

	-- Boxes side by side from the top start: each { x, width }; the page's Box card moved and narrowed to each.
	local function boxes(start, spans)
		for _, span in ipairs(spans) do
			local f = pg:Box(start)
			pg.y = pg.y + 14
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", pg.content, "TOPLEFT", span[1] - 6, start + 6)
			f:SetWidth(span[2] + 12)
		end
		pg.y = pg.y - 14
	end

	local function draw()
		local view = rk.view
		local w = pg.width

		-- the rank achievements (server box RANK): the view's faction's 14, or all 28 on the account view
		local start = pg.y
		if ach then
			pg:AchBox("pvp-RANK", "Achievements", ach.entries("RANK"), view, 0, render)
			if pg.y ~= start then pg:Box(start) end
		end

		-- the rank at the left: icon, "Rank N: <title>", and the bar toward the next rank; the experience button at the right
		start = pg.y
		if rk.xp then drawXp(start) end
		local right = rk.xp and (XP_WIDTH + 16) or 0
		local t = rk.ranks[rk.rank]
		local info = t and P.AchievementInfo(t.achievement)
		pg:Texture("Interface\\Buttons\\UI-EmptySlot-Disabled", 0, pg.y + 12, 76, 76)
		if info and info.icon then pg:Texture(info.icon, 6, pg.y + 6, 52, 52) end
		local textW = w - 72 - right
		pg:Cell((rk.rank > 0 and string.format("Rank %d: %s", rk.rank, rankName(rk.rank)) or "No rank yet") .. highest(), 72, pg.y - 2, textW, GameFontNormalLarge, 1, 0.82, 0)
		local nextRank = rk.ranks[rk.rank + 1]
		local kills = rk.rankKills
		local s
		if nextRank then
			local base = rk.rank > 0 and rk.ranks[rk.rank].need or 0
			s = pg:Bar(kills - base, nextRank.need - base, J.Number(kills) .. " / " .. J.Number(nextRank.need) .. " kills", 72, 0.6, 0.12, 0.08, math.min(360, textW), pg.y - 28)
		else
			s = pg:Bar(1, 1, J.Number(kills) .. " kills", 72, 0.6, 0.12, 0.08, math.min(360, textW), pg.y - 28)
		end
		s:EnableMouse(true)
		local name = P.NAME[rk.rankTeam]
		local nextText = nextRank and string.format(" %s more for Rank %d.", J.Number(math.max(0, nextRank.need - kills)), rk.rank + 1) or ""
		J.SetTooltip(s, "Your " .. name .. " rank: the kills of all your " .. name .. " characters, added up. Every kill counts, bots included." .. nextText)
		pg.y = pg.y - 62
		pg:Box(start)

		-- four boxes: the view's total, this character, today, and yesterday (the view's characters)
		start = pg.y
		local gap = 12
		local col = math.floor((w - 3 * gap) / 4)
		local spans = {}
		local tall = 0
		local function tile(i, label, kills, honor, honorText, link)
			local x = (i - 1) * (col + gap)
			table.insert(spans, { x, col })
			local h = pg:Cell(label, x, pg.y, col, GameFontNormalSmall, 0.7, 0.7, 0.7)
			h = h + 2 + pg:Cell(J.Number(kills) .. " kills", x, pg.y - h - 2, col, GameFontHighlight)
			if link then
				local l = honorLink(honorText, x, { x, pg.y - h - 2, col })
				h = h + 2 + l:GetHeight()
			else
				h = h + 2 + pg:Cell(honorText, x, pg.y - h - 2, col, GameFontHighlightSmall)
			end
			tall = math.max(tall, h)
		end
		tile(1, view == "E" and "Account" or P.NAME[view], rk.kills, rk.honor, J.Number(rk.honor) .. " Honor", true)
		tile(2, "Character", rk.ownKills, rk.ownHonor, J.Number(rk.ownHonor) .. " / " .. J.Number(rk.honorCap) .. " Honor", true)
		tile(3, "Today", rk.todayKills, rk.todayHonor, J.Number(rk.todayHonor) .. " Honor")
		tile(4, "Yesterday", rk.yesterdayKills, rk.yesterdayHonor, J.Number(rk.yesterdayHonor) .. " Honor")
		pg.y = pg.y - tall - 4
		boxes(start, spans)

		-- the ladder: two ranks either side of this one, or all 14
		start = pg.y
		pg:Cell("Rank ladder" .. highest(), 0, pg.y, w - MORE_WIDTH - 10, GameFontNormalLarge, 1, 0.82, 0)
		pg:Button(ladderAll and "Collapse" or "Expand", w - MORE_WIDTH, pg.y + 2, MORE_WIDTH, function () ladderAll = not ladderAll render() end,
			ladderAll and "Show only the ranks around this one." or "Show all 14 ranks.")
		pg.y = pg.y - 24
		local cols = { 0, 46, 74, 250, 340 }
		local headers = { { "Rank", cols[1], 44 }, { "", cols[2], 24 }, { "Title", cols[3], cols[4] - cols[3] - 4 }, { "Kills", cols[4], 86 } }
		if rk.hasUnlocks then table.insert(headers, { "Unlocks", cols[5], w - cols[5] }) end
		pg:Row(headers, GameFontNormalSmall, 0.7, 0.7, 0.7)
		local lo, hi = 1, 14
		if not ladderAll then
			lo = math.max(1, rk.rank - 2)
			hi = math.min(14, math.max(rk.rank, 1) + 2)
		end
		for r = lo, hi do
			local rr = rk.ranks[r]
			if rr then
				local cr, cg, cb = 0.5, 0.5, 0.5
				if r == rk.rank then cr, cg, cb = 1, 0.82, 0 elseif r < rk.rank then cr, cg, cb = 0.95, 0.95, 0.95 end
				local top = pg.y
				local cells = { { tostring(r), cols[1], 44 }, { "", cols[2], 24 }, { rankName(r), cols[3], cols[4] - cols[3] - 4 }, { J.Number(rr.need), cols[4], 86 } }
				if rk.hasUnlocks then table.insert(cells, { rk.unlocks[r] or "Nothing", cols[5], w - cols[5] }) end
				pg:Row(cells, GameFontHighlightSmall, cr, cg, cb)
				local ri = P.AchievementInfo(rr.achievement)
				if ri and ri.icon then
					local tx = pg:Texture(ri.icon, cols[2], top + 2, 16, 16)
					if r > rk.rank then tx:SetVertexColor(0.35, 0.35, 0.35) end
				end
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
		pg:Cell("Contributions", 0, pg.y, 300, GameFontNormalLarge, 1, 0.82, 0)
		local whose = view == "E" and "character on your account" or (P.NAME[view] .. " character on your account")
		if #list > 3 then
			pg:Button(accountAll and "Show top 3" or string.format("Show all (%d)", #list), w - MORE_WIDTH, pg.y + 2, MORE_WIDTH, function () accountAll = not accountAll render() end,
				"Every " .. whose .. " and its share of the kills.")
		end
		pg.y = pg.y - 24
		-- the columns' shares of the full width; c the left edges, cw the widths
		local c, cw, x = {}, {}, 0
		for i, share in ipairs({ 0.04, 0.2, 0.13, 0.07, 0.08, 0.1, 0.12, 0.2, 0.06 }) do
			c[i], cw[i] = math.floor(x * w), math.floor(share * w) - 4
			x = x + share
		end
		local top = pg.y
		pg:Row({ { "#", c[1], cw[1] }, { "Character", c[2], cw[2] }, { "Class", c[3], cw[3] }, { "Level", c[4], cw[4] }, { "Faction", c[5], cw[5] }, { "Kills", c[6], cw[6] }, { "Honor", c[7], cw[7] }, { "%", c[9], cw[9] } }, GameFontNormalSmall, 0.7, 0.7, 0.7)
		pg:Link("|cffb3b3b3Personal Rank|r", nil, nil, "Kill-to-rank equivalency.", { c[8], top, cw[8] })
		if #list == 0 then
			pg:Line(view == "E" and "No characters on this account." or ("No " .. P.NAME[view] .. " characters on this account."), GameFontHighlightSmall, 0, 0.6, 0.6, 0.6)
		end
		for i, ch in ipairs(list) do
			if not accountAll and i > 3 then break end
			local share = rk.kills > 0 and string.format("%d%%", math.floor(100 * ch.kills / rk.kills + 0.5)) or "-"
			local file = P.CLASS_FILE[ch.class]
			local class = file and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file] or file) or "-"
			local rowTop = pg.y
			pg:Row({
				{ tostring(i), c[1], cw[1] },
				{ P.ClassColored(ch.name, ch.class) .. (ch.me and "  (you)" or ""), c[2], cw[2] },
				{ P.ClassColored(class, ch.class), c[3], cw[3] },
				{ tostring(ch.level), c[4], cw[4] },
				{ "", c[5], cw[5] },
				{ J.Number(ch.kills), c[6], cw[6] },
				{ J.Number(ch.honor), c[7], cw[7] },
				{ ch.own > 0 and string.format("%d %s", ch.own, rankName(ch.own, ch.team)) or "-", c[8], cw[8] },
				{ share, c[9], cw[9] },
			}, GameFontHighlightSmall)
			if CREST[ch.team] then pg:Texture(CREST[ch.team], c[5] + 8, rowTop + 2, 18, 18, CREST_COORDS) end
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
		P.OnShow("pvp", p) -- also refreshes the Sync row (J.RefreshTitleSync)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvp") end,
})
