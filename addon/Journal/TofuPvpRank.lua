-- Tofu Worldview fork: the PvP top tab's Honor Rank sub-tab (key pvp; PvP silo V6, faction split in build 1). Shared code: TofuPvp.lua. Server: PVPK, PVPS, and PVPX (src/JournalTofuPvp.cpp).
--
-- The viewed faction's account rank: the summed lifetime honorable kills of the account's characters of that faction, against the Journal's rank thresholds (Journal::PvpRank). From the top: a red notice when this character's rank titles are behind its own faction's rank; the rank's achievement icon, title, and bar; two boxes (the account and this character; today and yesterday); the rank ladder; and the faction's characters.
-- Left of the rank: this character's experience, On or Paused, with a Pause XP or Resume XP button that asks first (the level 19 twink bracket; the twink vendors' gossip sends players here).
-- Sync (title bar) gives this character its own faction's rank titles and rank achievements; Auto-sync is on by default.

local J = Journal
local P = J.Pvp

-- The width of the experience column left of the rank.
local XP_WIDTH = 116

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
	local rk, loading = nil, false
	local ladderAll, accountAll = false, false

	local function rankName(r)
		local t = rk and rk.ranks[r]
		return t and t.name ~= "" and t.name ~= "-" and t.name or ("Rank " .. r)
	end

	local render

	local function reload()
		rk = nil
		render()
	end

	local syncSpec = {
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
		auto = {
			get = function () return rk and rk.auto end,
			set = function (on)
				P.SyncRank(false, on, function (_, _, auto)
					if rk and auto ~= nil then rk.auto = auto end
					P.UpdateTitleBar()
				end)
			end,
		},
	}

	local function honorLink(text, x, at)
		return pg:Link(text, x, P.OpenCurrency, "Open the Currency tab (honor and arena points).", at)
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

	-- This character's experience pause, left of the rank (shown on both faction views: it is the character's own).
	local function drawXp(top)
		local xp = rk.xp
		pg:Cell("Experience", 0, top - 2, XP_WIDTH - 10, GameFontNormalSmall, 0.7, 0.7, 0.7)
		if xp.paused then
			pg:Cell("Paused", 0, top - 15, XP_WIDTH - 10, GameFontNormal, 1, 0.35, 0.3)
		else
			pg:Cell("On", 0, top - 15, XP_WIDTH - 10, GameFontNormal, 0.25, 1, 0.25)
		end
		local tip = xp.refused and "Your challenge keeps your experience running. You can pause it once the challenge is done."
			or xp.paused and "Lets this character gain experience and level again."
			or "Stops this character from gaining experience, so it stays at its level (a level 19 twink, for example). Quests, loot, and honor still count, and you can resume at any time."
		pg:Button(xp.paused and "Resume XP" or "Pause XP", 0, top - 32, XP_WIDTH - 16, function ()
			local pause = not xp.paused
			local cost = xp.cost > 0 and (" This costs " .. J.Money(xp.cost) .. ".") or ""
			local ask = pause and "Pause experience? This character stays at level " .. (UnitLevel("player") or "?") .. " until you resume it." or "Resume experience? This character will level again."
			StaticPopup_Show("JOURNAL_XP_PAUSE", ask .. cost, nil, { run = function () setXp(pause) end })
		end, tip, not xp.refused)
	end

	local function draw()
		local view = P.View()
		local own = view == P.Own()
		local w = pg.width

		-- out of sync: this character's titles are behind its own faction's rank
		if own and rk.held < rk.rank then
			pg:Notice("This character's Honor Rank is outdated; sync to gain the appropriate unlocks.")
		end

		-- the experience pause at the left, then the rank: icon, title, and the bar toward the next rank
		local start = pg.y
		local rx = rk.xp and XP_WIDTH or 0
		if rk.xp then drawXp(start) end
		local t = rk.ranks[rk.rank]
		local info = t and P.AchievementInfo(t.achievement)
		pg:Texture("Interface\\Buttons\\UI-EmptySlot-Disabled", rx, pg.y + 6, 76, 76)
		if info and info.icon then pg:Texture(info.icon, rx + 6, pg.y, 52, 52) end
		pg:Cell(rk.rank > 0 and string.format("Rank %d · %s", rk.rank, rankName(rk.rank)) or "No rank yet", rx + 72, pg.y - 2, w - rx - 72, GameFontNormalLarge, 1, 0.82, 0)
		local nextRank = rk.ranks[rk.rank + 1]
		local s
		if nextRank then
			local base = rk.rank > 0 and rk.ranks[rk.rank].need or 0
			s = pg:Bar(rk.kills - base, nextRank.need - base, J.Number(rk.kills) .. " / " .. J.Number(nextRank.need) .. " honorable kills to Rank " .. (rk.rank + 1), rx + 72, 0.6, 0.12, 0.08, math.min(360, w - rx - 72), pg.y - 28)
		else
			s = pg:Bar(1, 1, J.Number(rk.kills) .. " honorable kills", rx + 72, 0.6, 0.12, 0.08, math.min(360, w - rx - 72), pg.y - 28)
		end
		s:EnableMouse(true)
		J.SetTooltip(s, "Your " .. P.NAME[view] .. " rank: the honorable kills of all your " .. P.NAME[view] .. " characters, added up. Every kill counts, bots included.")
		pg.y = pg.y - 58
		pg:Box(start)

		-- two boxes: the account and this character; today and yesterday (this character's own, on its own faction only)
		start = pg.y
		local half = math.floor(w / 2)
		local col = math.floor(half / 2)
		local function tile(x, label, a, b, bIsHonor)
			local h = pg:Cell(label, x, pg.y, col - 8, GameFontNormalSmall, 0.7, 0.7, 0.7)
			h = h + 2 + pg:Cell(a, x, pg.y - h - 2, col - 8, GameFontHighlight)
			if bIsHonor then
				local l = honorLink(b, x, { x, pg.y - h - 2, col - 8 })
				h = h + 2 + l:GetHeight()
			else
				h = h + 2 + pg:Cell(b, x, pg.y - h - 2, col - 8, GameFontHighlightSmall)
			end
			return h
		end
		local tall = tile(0, "Account (" .. P.NAME[view] .. ")", J.Number(rk.kills) .. " honorable kills", J.Number(rk.honor) .. " honor", true)
		if own then
			tall = math.max(tall, tile(col, "Character", J.Number(rk.ownKills) .. " honorable kills", J.Number(rk.ownHonor) .. " / " .. J.Number(rk.honorCap) .. " honor", true))
			tall = math.max(tall, tile(half + 8, "Today", J.Number(rk.todayKills) .. " honorable kills", J.Number(rk.todayHonor) .. " honor"))
			tall = math.max(tall, tile(half + 8 + col, "Yesterday", J.Number(rk.yesterdayKills) .. " honorable kills", J.Number(rk.yesterdayHonor) .. " honor"))
		end
		pg.y = pg.y - tall - 4
		local f = pg:Box(start)
		if own then
			-- the second box: a gap splits the card in two
			f:SetWidth(half - 4)
			local f2 = pg:Box(start)
			f2:ClearAllPoints()
			f2:SetPoint("TOPLEFT", pg.content, "TOPLEFT", half + 2, start + 6)
			f2:SetWidth(w - half + 4)
			f2:SetHeight(f:GetHeight())
			pg.y = pg.y + 14
		end

		-- the ladder: two ranks either side of this one, or all 14
		start = pg.y
		pg:Cell("Rank ladder", 0, pg.y, 200, GameFontNormalLarge, 1, 0.82, 0)
		pg:Link("|cffffd200" .. (ladderAll and "Collapse" or "Expand") .. "|r", nil, function () ladderAll = not ladderAll render() end,
			ladderAll and "Show only the ranks around this one." or "Show all 14 ranks.", { w - 70, pg.y, 70 })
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

		-- the faction's characters: the top 3 by kills, or all
		start = pg.y
		local list = {}
		for _, c in ipairs(rk.characters) do table.insert(list, c) end
		table.sort(list, function (a, b)
			if a.kills ~= b.kills then return a.kills > b.kills end
			return a.name < b.name
		end)
		pg:Cell("Your account (" .. P.NAME[view] .. ")", 0, pg.y, 300, GameFontNormalLarge, 1, 0.82, 0)
		if #list > 3 then
			pg:Link("|cffffd200" .. (accountAll and "Show the top 3" or string.format("Show all (%d)", #list)) .. "|r", nil, function () accountAll = not accountAll render() end,
				"Every " .. P.NAME[view] .. " character on your account and what it adds to the rank.", { w - 110, pg.y, 110 })
		end
		pg.y = pg.y - 24
		local top = pg.y
		pg:Row({ { "Character", 0, 220 }, { "Kills", 230, 80 }, { "Honor held", 320, 90 }, { "Own rank", 420, 70 } }, GameFontNormalSmall, 0.7, 0.7, 0.7)
		pg:Link("|cffffd200(?)|r", nil, nil, "Own rank: the rank this character's own kills would give it alone.", { 478, top, 30 })
		if #list == 0 then pg:Line("No " .. P.NAME[view] .. " characters on this account.", GameFontHighlightSmall, 0, 0.6, 0.6, 0.6) end
		for i, c in ipairs(list) do
			if not accountAll and i > 3 then break end
			pg:Row({
				{ string.format("%s  %d%s", P.ClassColored(c.name, c.class), c.level, c.me and "  (you)" or ""), 0, 220 },
				{ J.Number(c.kills), 230, 80 }, { J.Number(c.honor), 320, 90 }, { c.own > 0 and string.format("%d %s", c.own, rankName(c.own)) or "-", 420, w - 420 },
			}, GameFontHighlightSmall)
		end
		pg:Box(start)
	end

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local view = P.View()
		if not rk or rk.team ~= view then
			pg:Status("Loading your honor rank...")
			if loading then return end
			loading = true
			P.LoadRank(view, function (k)
				loading = false
				if not k then pg:Status("Your honor rank couldn't be loaded. Try again in a moment.") return end
				rk = k
				P.UpdateTitleBar()
				render()
			end)
			return
		end
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		rk = nil
		render()
	end
	panel.syncSpec = syncSpec
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvp", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.ShowTitleBar("pvp", p.syncSpec)
		if p.Render then p.Render() end
	end,
	onHide = function () P.HideTitleBar("pvp") end,
})
