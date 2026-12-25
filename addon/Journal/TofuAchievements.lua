-- Tofu Worldview fork: the Achievements sub-tab of Accomplishments (claude/cj/achievements.md, Decisions): the one home of every achievement. Shared parts: TofuAccomplish.lua. Server prefix ACH (src/JournalTofuAchievements.cpp, src/JournalTofuProgress.cpp).
--
-- Top to bottom: core's Sync row; the points card and the Recently earned card; then the category tree with bars, the list of cards with its Filter, and the detail panel (PROGRESS, CRITERIA, REWARDS, SERIES, WHERE). Whose progress counts is core's master view; every count is over distinct achievements, never a sum over characters.

local J = Journal
local A = J.Accomplish

local KEY = "achievements"
local VIEW_BIT = { C = 1, A = 2, H = 4, E = 8 } -- the done mask of ACHC and ACHL
local SYNC = J.SYNC_BAR_HEIGHT
local SUMMARY = A.SUMMARY
local TOP = SYNC + SUMMARY + 6
local MOUNTS, PETS = 777, 778
local MADE_UP_CREATURE = 16000000 -- creature ids from here on exist only in our own kill-creature criteria, which a module advances
local TITLE_ICON = "Interface\\Icons\\INV_Scroll_11"
local FACTION_TEXT = { H = "|cffff5555Horde|r", A = "|cff6699ffAlliance|r" }

-- Feats of Strength by the server's section letter (SectionOf in src/JournalTofuAchievements.cpp).
local SECTIONS = {
	{ id = "L", name = "Legendary Items", icon = "Interface\\Icons\\INV_Hammer_Unique_Sulfuras" },
	{ id = "M", name = "Rare Mounts", icon = "Interface\\Icons\\Ability_Mount_Drake_Twilight" },
	{ id = "P", name = "Promotions", icon = "Interface\\Icons\\INV_Misc_Coin_17", tip = "Collector's Editions, BlizzCon, recruit-a-friend, and other promotions." },
	{ id = "V", name = "Vintage Gifts", icon = "Interface\\Icons\\INV_Holiday_Christmas_Present_01", tip = "Holiday gifts of a single year." },
	{ id = "H", name = "Honor Ranks", icon = "Interface\\Icons\\INV_BannerPVP_02" },
	{ id = "G", name = "Arena Seasons", icon = "Interface\\Icons\\Achievement_FeatsOfStrength_Gladiator_08" },
	{ id = "F", name = "Realm Firsts", icon = "Interface\\Icons\\INV_Crown_02", groups = A.RealmFirstGroups("feat:") },
	{ id = "O", name = "Relics of the Past", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", tip = "What the world left behind as it moved on." },
	{ id = "D", name = "Dedication", icon = "Interface\\Icons\\Achievement_Reputation_08" },
	{ id = "C", name = "Challenge Runs", icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01" },
	{ id = "X", name = "Other Feats", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
}

local ICONS = "Interface\\Icons\\"
-- General and Player vs. Player by the same letters; no letter is used twice.
local GENERAL_SECTIONS = {
	{ id = "U", name = "Mount Collection", icon = ICONS .. "Ability_Mount_RidingHorse" },
	{ id = "E", name = "Level 80 by Class", icon = ICONS .. "Achievement_Level_80" },
}
local PVP_SECTIONS = {
	{ id = "K", name = "Honorable Kills", icon = ICONS .. "Achievement_PVP_P_01" },
	{ id = "A", name = "All Battlegrounds", icon = ICONS .. "Achievement_BG_masterofallBGs" },
	{ id = "Y", name = "City Raids and Defense", icon = ICONS .. "Achievement_Leader_King_Varian_Wrynn" },
	{ id = "B", name = "Bounties", icon = ICONS .. "Ability_Hunter_BeastCall02" },
	{ id = "N", name = "Level 19 Bracket", icon = ICONS .. "Achievement_BG_3flagcap_nodeaths" },
	{ id = "W", name = "World and Dueling", icon = ICONS .. "INV_BannerPVP_01" },
}

-- The client categories the sidebar splits by section; prefix keeps their subcategories' ids apart. rest: the section of what fits none; without it, that stays in the category's own list.
local SPLITS = {
	[92] = { prefix = "general:", sections = GENERAL_SECTIONS },
	[95] = { prefix = "pvp:", sections = PVP_SECTIONS },
	[81] = { prefix = "feat:", sections = SECTIONS, rest = "X" },
}
for _, split in pairs(SPLITS) do
	split.known = {}
	for _, s in ipairs(split.sections) do
		split.known[split.prefix .. s.id] = true
		for _, g in ipairs(s.groups or {}) do split.known[g.id] = true end
	end
end

-- The id of an achievement's subcategory within a client category, or nil.
local function sectionOf(e, category)
	local split = SPLITS[category or 0]
	if not split then return nil end
	local id = split.prefix .. (e.section or "-")
	return split.known[id] and id or split.rest and (split.prefix .. split.rest) or nil
end

local function idTip(id)
	if id >= 60000 then return "Achievement ID: Tofu Worldview" end
	if id >= 9200 and id <= 9799 then return "Achievement ID: the retail modules" end
	return "Achievement ID"
end

local function loadHowTo(id, done)
	J.Request("ACHW", { tostring(id) }, function (result)
		local out = { ordered = {} }
		local described = {}
		for _, c in ipairs(A.Criteria(id)) do if c.id then described[c.id] = c.description end end
		for _, r in ipairs(result and result.rows or {}) do
			local row = {
				criterion = tonumber(r[1]) or 0, type = tonumber(r[2]) or 0, kind = tostring(r[3] or "-"), id = tonumber(r[4]) or 0, count = tonumber(r[5]) or 0, pin = tonumber(r[6]) == 1,
				name = J.Unescape(tostring(r[7] or "-")), where = J.Unescape(tostring(r[8] or "-")), conditions = J.Unescape(tostring(r[9] or "-")),
			}
			if row.kind == "U" and row.id >= MADE_UP_CREATURE then row.kind, row.id, row.pin, row.name, row.where = "-", 0, false, described[row.criterion] or "", "" end
			out[row.criterion] = row
			table.insert(out.ordered, row)
		end
		done(out)
	end)
end

local function loadCriteria(id, done)
	J.Request("ACHC", { tostring(id) }, function (result)
		local out = {}
		for _, r in ipairs(result and result.rows or {}) do
			out[tonumber(r[1]) or 0] = { mask = tonumber(r[2]) or 0, C = tonumber(r[3]) or 0, A = tonumber(r[4]) or 0, H = tonumber(r[5]) or 0, E = tonumber(r[6]) or 0 }
		end
		done(out)
	end)
end

local function loadEligible(id, done)
	J.Request("ACHL", { tostring(id) }, function (result)
		local out = { total = tonumber(result and result.meta[3]) or 0 }
		for _, r in ipairs(result and result.rows or {}) do
			table.insert(out, { kind = tostring(r[1]), id = tonumber(r[2]) or 0, mask = tonumber(r[3]) or 0, faction = tostring(r[4] or "-"), name = J.Unescape(tostring(r[5] or "-")) })
		end
		done(out)
	end)
end

local function pin(criterion)
	J.Request("ACHM", { tostring(criterion) }, function (result)
		local meta = result and result.meta or {}
		if meta[1] == "ok" then J.Print(J.Unescape(meta[2] or "") .. ". Flagged on your map.") else J.Print("that can't be flagged on the map.") end
	end)
end

-- What ACHL lists for a single criterion: a zone's quests, or a skill line's spells (mounts and pets have their own tabs).
local function listKind(how)
	local first = how and #how.ordered == 1 and how.ordered[1]
	if not first then return nil end
	if first.type == 11 then return "quests" end
	if first.type == 75 or first.type == 112 then return first.id == MOUNTS and "mounts" or first.id == PETS and "pets" or "recipes" end
	return nil
end

-- "Zhaal 11/02/26", or the name alone when no date is kept.
local function whoText(first)
	if not first then return nil end
	local name = first.name or J.Account.Name(first.guid) or "?"
	local when = J.FormatDate(first.date)
	return when and (name .. " " .. when) or name
end

local function amountText(have, need, kind)
	return A.AmountText(have, kind) .. " / " .. A.AmountText(need, kind)
end

-- Done by one faction of two, or some of its number: yellow.
local function started(e, view)
	return not J.DoneIn(e, view) and ((J.CountIn(e, view)) > 0 or (not J.StageLocked(e.era) and (A.AmountIn(e, view) or 0) > 0))
end

-- The Filter in the title bar (core's, Widgets.lua). Which faction's achievements are listed is the master view's choice, not a filter.
J.RegisterFilter(KEY, {
	{ key = "earned", text = "Earned", test = function (e, view) return J.DoneIn(e, view) end },
	{ key = "progress", text = "In progress", test = function (e, view) return started(e, view) end },
	{ key = "notStarted", text = "Not started", test = function (e, view) return not J.DoneIn(e, view) and not J.StageLocked(e.era) and not started(e, view) end },
	{ key = "locked", text = "Locked by a later stage", test = function (e, view) return J.StageLocked(e.era) and not J.DoneIn(e, view) and not started(e, view) end },
})

-- The sub-tab's label and the window title: each achievement once, a PvP one both factions can earn once for each on the account view.
local function report()
	local done, total = A.Count(A.Counted(), J.ViewFor(KEY))
	Journal.SetTabProgress(KEY, done, total, "Achievements earned, each once however many characters have it. On the account view a PvP one counts once for each faction. Feats of Strength are not counted.")
	A.ReportTop()
	return done, total
end

J.ProvideProgress(KEY, function ()
	if A.entries then report() else A.Load(function (ok) if ok and A.entries then report() end end) end
end)

local wanted, wantedFrom -- an achievement Journal.OpenAchievement asked for, and the section it came from

local function build(panel)
	local db = JournalCharDB.tofuAchievements or {}
	JournalCharDB.tofuAchievements = db
	J.RegisterViews(KEY, A.VIEWS)
	local state = { howTo = {}, criteria = {}, eligible = {}, openSeries = {}, selected = nil, open = false, from = nil }
	local function view() return J.ViewFor(KEY) end

	local page = A.CreatePage(panel)
	local body = page.body
	local render, open, choose, drawDetail

	-----------------------------------------
	-- Sync row: every achievement the account earned that this character can earn too, with its title and reward mail (src/JournalTofuSync.h says which)

	local sync, syncState
	local function loadSync()
		J.Sync.State("ach", function (s)
			syncState = s or syncState
			sync:Refresh()
		end)
	end
	sync = J.CreateSyncBar(body, {
		notice = function () if syncState and syncState.missing > 0 and not J.Sync.Running("ach") then return "Your character is out of sync with the journal. Sync?" end end,
		tip = function ()
			local text = "Copies the achievements your account has to this character, with their titles and reward mail: every one it could earn itself, up to its progression stage. PvP achievements come only from characters of its own faction. Realm Firsts, honor ranks, and challenge and progression achievements are never copied."
			if syncState then
				text = text .. "\n\nMissing here: " .. J.Number(syncState.missing) .. "."
				if syncState.held > 0 then text = text .. " Waiting for a later progression stage: " .. J.Number(syncState.held) .. "." end
			end
			return text
		end,
		blocked = function ()
			local v = view()
			if (v == "A" or v == "H") and v ~= J.OwnFaction() then return "This is the other faction's view; Sync copies to the character you are playing." end
			if J.Sync.Running("ach") then return "Sync is running." end
			if not syncState then return "Waiting for the server." end
		end,
		run = function ()
			J.Sync.Run("ach", function (result) J.Sync.Report(result) end)
			sync:Refresh()
		end,
		auto = {
			get = function () return not syncState or syncState.auto end,
			set = function (on)
				J.Sync.SetAuto("ach", on, function (now)
					if syncState and now ~= nil then syncState.auto = now end
					sync:Refresh()
				end)
			end,
			tip = "Runs the same Sync each time you log in with this character.",
		},
	})

	-----------------------------------------
	-- the points card and the Recently earned card

	local points = J.CreateInset(body)
	points:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -SYNC)
	points:SetSize(256, SUMMARY)
	points:EnableMouse(true)
	local shield = points:CreateTexture(nil, "ARTWORK")
	shield:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Shields")
	shield:SetTexCoord(0, 0.5, 0, 1)
	shield:SetSize(98, 74) -- wider than its art, so four digits fit inside the wreath
	shield:SetPoint("LEFT", points, "LEFT", 8, 0)
	local pointsText = points:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	pointsText:SetPoint("CENTER", shield, "CENTER", -1, 4)
	local earnedText = points:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	earnedText:SetPoint("TOPLEFT", shield, "TOPRIGHT", 6, -14)
	earnedText:SetPoint("RIGHT", points, "RIGHT", -10, 0)
	earnedText:SetJustifyH("LEFT")
	local earnedSub = points:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	earnedSub:SetPoint("TOPLEFT", earnedText, "BOTTOMLEFT", 0, -2)
	earnedSub:SetText("achievements earned")
	local earnedBar = CreateFrame("StatusBar", nil, points)
	earnedBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	earnedBar:SetStatusBarColor(0.1, 0.6, 0.1)
	earnedBar:SetHeight(8)
	earnedBar:SetPoint("TOPLEFT", earnedSub, "BOTTOMLEFT", 0, -6)
	earnedBar:SetPoint("RIGHT", points, "RIGHT", -12, 0)
	local track = earnedBar:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints(earnedBar)
	track:SetTexture(0, 0, 0, 0.6)
	J.SetTooltip(points, function (tip)
		tip:AddLine("Achievement points")
		tip:AddLine("Unique achievements: one earned on two characters counts once. Viewing Account, a PvP one counts once for each faction. Feats of Strength have no points and are not in the count.", 1, 1, 1, true)
	end)

	local recent = A.CreateRecent(body)
	recent:SetPoint("TOPLEFT", points, "TOPRIGHT", 6, 0)
	recent:SetPoint("RIGHT", body, "RIGHT", 0, 0)

	-----------------------------------------
	-- tree, list, and detail

	local rail = A.CreateRail(body, function (id) choose(id) end, { top = TOP })
	local detail = A.CreateDetail(body, TOP)
	local stage = A.CreateStage(body, rail, A.DETAIL_WIDTH + 4)
	local header = CreateFrame("Frame", nil, stage)
	header:SetPoint("TOPLEFT", stage, "TOPLEFT", 8, -6)
	header:SetPoint("TOPRIGHT", stage, "TOPRIGHT", -8, -6)
	header:SetHeight(22)
	local headerName = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	headerName:SetPoint("LEFT", header, "LEFT", 2, 0)
	local headerCount = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	headerCount:SetPoint("LEFT", headerName, "RIGHT", 8, 0)
	local listHost = CreateFrame("Frame", nil, stage)
	listHost:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -26)
	listHost:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, 0)
	local list = A.CreateList(listHost, { cell = A.CELL, note = A.NOTE, bars = A.BARS })

	-----------------------------------------
	-- one achievement as a card

	-- done, started, locked, or open, all in the view
	local function stateOf(e, v)
		if J.DoneIn(e, v) then return "done" end
		if started(e, v) then return "started" end
		if J.StageLocked(e.era) then return "locked" end
		return "open"
	end

	local function firstIn(e, v)
		if v == "C" then
			local when = A.DateIn(e, "C")
			return e.doneHere and ((UnitName("player") or "") .. (when and (" " .. when) or "")) or nil
		end
		return whoText((v == "A" or v == "H") and e.by and e.by[v] or v == "E" and e.first or nil)
	end

	-- The furthest character's progress: "Brannoc 37 / 100", or "37 / 100" on the character view.
	local function progressText(e, v)
		local have, need, kind, _, who = A.AmountIn(e, v)
		if not have then return nil end
		local name = who and who > 0 and J.Account.Name(who)
		return (name and (name .. " ") or "") .. amountText(have, need, kind), have, need
	end

	-- How far a view is with an achievement: earned first, then the part of its number the furthest character has.
	local function share(e, v)
		if J.DoneIn(e, v) then return 2 end
		local have, need = A.AmountIn(e, v)
		return have and have / need or 0
	end

	-- Whose progress the account view still waits for, on a PvP achievement counted for each faction: the faction without it, else the one further along, the player's own on a tie. Otherwise the view itself.
	local function focus(e, v)
		if v ~= "E" or e.scope ~= "faction" or J.DoneIn(e, v) then return v end
		local own = J.OwnFaction()
		local other = own == "A" and "H" or "A"
		if J.DoneIn(e, own) then return other end
		if J.DoneIn(e, other) then return own end
		return share(e, other) > share(e, own) and other or own
	end

	-- "Horde: Zhaal 12/20/26", for a faction's version of an achievement.
	local function sideText(e, side)
		local x = A.VersionFor(e, side)
		return x and (firstIn(x, side) or progressText(x, side) or "not started") or nil
	end

	local function sidesLine(e)
		local parts = {}
		for _, side in ipairs({ "H", "A" }) do
			local text = sideText(e, side)
			if text then table.insert(parts, J.VIEW_NAMES[side] .. ": " .. text) end
		end
		return table.concat(parts, " · ")
	end

	local function select_(id)
		PlaySound("igMainMenuOptionCheckBoxOn")
		if state.selected ~= id then state.open = false end
		state.selected = id
		render(true)
		drawDetail()
	end

	local function link(id)
		local ok, text = pcall(GetAchievementLink, id)
		if ok and text then ChatEdit_InsertLink(text) end
	end

	local function cardSpec(e, v)
		local inf = A.Info(e.id)
		local st = stateOf(e, v)
		local line, amount
		local split = v == "E" and e.scope == "faction"
		if st == "done" then
			line = firstIn(e, v)
		elseif st == "locked" then
			line = J.LockLine(e.era)
		else
			local text, have, need = progressText(e, focus(e, v))
			line = split and st == "started" and sidesLine(e) or text
			if have then amount = { have = have, need = need } end
		end
		return {
			name = inf.name, description = inf.description, icon = inf.icon, points = inf.points, state = st, line = line, amount = amount,
			tag = v == "E" and e.faction and FACTION_TEXT[e.faction] or nil, selected = state.selected == e.id,
			click = function () if IsModifiedClick("CHATLINK") then link(e.id) else state.from = nil select_(e.id) end end,
			tip = function (tip)
				tip:AddLine(inf.name)
				tip:AddLine(inf.description, 1, 1, 1, true)
				if split then
					for _, side in ipairs({ "H", "A" }) do tip:AddLine(FACTION_TEXT[side] .. "  " .. sideText(e, side), 1, 1, 1, true) end
					if J.StageLocked(e.era) then tip:AddLine(J.LockLine(e.era), J.LOCK_LINE_COLOR[1], J.LOCK_LINE_COLOR[2], J.LOCK_LINE_COLOR[3], true) end
				else
					J.AddAccountLines(tip, e)
				end
			end,
		}
	end

	local function cardItem(e, v, indent)
		return { kind = "cell", id = e.id, spec = cardSpec(e, v), height = 62, gap = 4, indent = indent }
	end

	-- Both factions' versions of one achievement (e.twin) as one card on the account view: the one further along, the player's own faction's on a tie; done when both versions are.
	local function pairItem(e, v)
		local own = J.OwnFaction()
		local a, b = A.VersionFor(e, own), A.VersionFor(e, own == "A" and "H" or "A")
		local lead, other = a, b
		if share(b, v) > share(a, v) then lead, other = b, a end
		local both = J.DoneIn(lead, v) and J.DoneIn(other, v)
		if both and lead.first and other.first and (other.first.date or 0) > 0 and (other.first.date or 0) < (lead.first.date or 0) then lead, other = other, lead end
		local s = cardSpec(lead, v)
		s.tag = nil
		if s.state == "done" and not both then
			s.state = "started"
			local have, need = A.AmountIn(other, v)
			s.amount = have and { have = have, need = need } or nil
		end
		if s.state == "started" then s.line = sidesLine(lead) end
		s.selected = state.selected == lead.id or state.selected == other.id
		s.tip = function (tip)
			for i, x in ipairs({ lead, other }) do
				local inf = A.Info(x.id)
				if i == 1 or inf.name ~= A.Info(lead.id).name then
					tip:AddLine(inf.name)
					tip:AddLine(inf.description, 1, 1, 1, true)
				end
				tip:AddLine(FACTION_TEXT[x.faction] .. "  " .. (firstIn(x, v) or progressText(x, v) or "Not started"), 1, 1, 1, true)
			end
			if J.StageLocked(lead.era) then tip:AddLine(J.LockLine(lead.era), J.LOCK_LINE_COLOR[1], J.LOCK_LINE_COLOR[2], J.LOCK_LINE_COLOR[3], true) end
		end
		return { kind = "cell", id = lead.id, twin = other.id, spec = s, height = 62, gap = 4 }
	end

	-- A series: the step the view is on (the first not done, else the last), a pip per step, "n of m" before its line.
	local function seriesItem(root, steps, v)
		local current, pips, sum, done, any = nil, {}, 0, 0, false
		for _, e in ipairs(steps) do
			local d = J.DoneIn(e, v)
			local part = not d and (J.CountIn(e, v)) > 0
			any = any or d or part
			table.insert(pips, part and "part" or d)
			if d then sum, done = sum + A.Info(e.id).points, done + 1 end
			if not d and not current then current = e end
		end
		local all = current == nil
		current = current or steps[#steps]
		local s = cardSpec(current, v)
		s.pips = pips
		s.points = sum > 0 and sum or s.points
		s.line = done .. " of " .. #steps .. (s.line and s.line ~= "" and (" · " .. s.line) or "")
		if s.state == "open" and any then s.state = "started" end
		s.series = { open = state.openSeries[root] }
		s.selected = false
		for _, e in ipairs(steps) do if state.selected == e.id and not state.openSeries[root] then s.selected = true end end
		s.click = function ()
			if IsModifiedClick("CHATLINK") then link(current.id) return end
			state.openSeries[root] = not state.openSeries[root] or nil
			state.from = nil
			select_(current.id)
		end
		return { kind = "cell", id = current.id, root = root, spec = s, height = 74, gap = 4 }
	end

	-- A series' runs in the view: its steps in the view; on the account view, a series whose steps branch by faction (2143 to 2536 or 2537) is one run per faction, the shared steps in each, so "n of m" never counts both factions' versions of a step.
	local function runsOf(s, member, v)
		local steps, factions = {}, {}
		for _, step in ipairs(s.list) do
			if member[step.id] and select(2, J.CountIn(step, v)) > 0 then
				table.insert(steps, step)
				if step.faction then factions[step.faction] = true end
			end
		end
		if v ~= "E" or not next(factions) then return { { key = s.root, steps = steps } } end
		local own = J.OwnFaction()
		local runs = {}
		for _, f in ipairs({ own, own == "A" and "H" or "A" }) do
			if factions[f] then
				local run = { key = s.root .. f, steps = {}, faction = f }
				for _, step in ipairs(steps) do if not step.faction or step.faction == f then table.insert(run.steps, step) end end
				table.insert(runs, run)
			end
		end
		return runs
	end

	local function cardItems(entries, shown, v, items)
		local member = {}
		for _, e in ipairs(entries) do member[e.id] = true end
		local seen = {}
		for _, e in ipairs(entries) do
			local s = A.series[e.id]
			local runs = s and runsOf(s, member, v)
			if not s or (#runs == 1 and #runs[1].steps < 2) then
				local twin = v == "E" and e.twin
				if twin and member[twin.id] and not A.series[twin.id] and not s then
					local key = "pair" .. math.min(e.id, twin.id)
					if not seen[key] and (shown[e.id] or shown[twin.id]) then
						seen[key] = true
						table.insert(items, pairItem(e, v))
					end
				elseif shown[e.id] then table.insert(items, cardItem(e, v)) end
			elseif not seen[s.root] then
				seen[s.root] = true
				for _, run in ipairs(runs) do
					local any = false
					for _, step in ipairs(run.steps) do any = any or shown[step.id] end
					if any and #run.steps >= 2 then
						local item = seriesItem(run.key, run.steps, v)
						if run.faction then item.spec.tag = FACTION_TEXT[run.faction] end
						table.insert(items, item)
						if state.openSeries[run.key] then
							for _, step in ipairs(run.steps) do if shown[step.id] then table.insert(items, cardItem(step, v, 18)) end end
						end
					elseif any then
						for _, step in ipairs(run.steps) do if shown[step.id] then table.insert(items, cardItem(step, v)) end end
					end
				end
			end
		end
	end

	-----------------------------------------
	-- the detail panel

	local function maskDone(mask, v) return bit.band(mask or 0, VIEW_BIT[v]) ~= 0 end

	local function progressBlocks(e, v, blocks)
		table.insert(blocks, { kind = "title", text = "PROGRESS" })
		local f = focus(e, v)
		local _, need, kind, _, _, together = A.AmountIn(e, f)
		-- x: the version of the achievement the side can earn; the other faction's version is a click away.
		local function line(x, side, label)
			label = label and (label .. "  ") or ""
			local other = x ~= e
			local sub = other and A.Info(x.id).name ~= A.Info(e.id).name and A.Info(x.id).name or nil
			local click = other and function () select_(x.id) end or nil
			local tip = other and "Click to see what the " .. (side == "H" and "Horde" or "Alliance") .. " version asks for." or nil
			local first = firstIn(x, side)
			if first then return { kind = "row", text = label .. first, done = true, sub = sub, click = click, tip = tip } end
			local text, have = progressText(x, side)
			local row = { kind = "row", text = label .. (text or "Not started"), done = false, sub = sub, click = click, tip = tip }
			local _, wants, unit, _, _, union = A.AmountIn(x, side)
			if have and union and union > have then row.tip = "Your characters together: " .. amountText(math.min(union, wants), wants, unit) .. ". Only one character's own progress can complete it." .. (tip and (" " .. tip) or "") end
			return row
		end
		if v == "E" and (e.faction or e.scope == "faction") then
			for _, side in ipairs({ "H", "A" }) do
				local x = A.VersionFor(e, side)
				if x then table.insert(blocks, line(x, side, FACTION_TEXT[side])) end
			end
		elseif select(2, J.CountIn(e, v)) == 0 then
			table.insert(blocks, { kind = "text", text = "Not in this view.", color = { 0.6, 0.6, 0.6 } })
		else
			table.insert(blocks, line(e, v))
		end
		if need and together and together >= need and not J.DoneIn(e, f) then
			table.insert(blocks, { kind = "text", text = "Your characters have " .. amountText(need, need, kind) .. " together. It completes when one of them gets there.", color = { 1, 0.82, 0 } })
		end
	end

	-- One row per server criterion, by name.
	local function serverRows(e, v, blocks)
		local how, criteria = state.howTo[e.id], state.criteria[e.id] or {}
		local rows = {}
		for _, h in ipairs(how.ordered) do
			local c = criteria[h.criterion]
			table.insert(rows, { kind = "row", text = h.name ~= "" and h.name or "Criterion", done = c and maskDone(c.mask, v) or false, item = h.kind == "I" and h.id or nil })
		end
		table.sort(rows, function (a, b)
			if a.done ~= b.done then return a.done end
			return a.text < b.text
		end)
		for _, r in ipairs(rows) do table.insert(blocks, r) end
	end

	local function eligibleRows(e, v, blocks)
		local found = state.eligible[e.id]
		if not found then table.insert(blocks, { kind = "text", text = "Loading...", color = { 0.6, 0.6, 0.6 } }) return end
		for pass = 1, 2 do
			for _, x in ipairs(found) do
				local done = maskDone(x.mask, v)
				if done == (pass == 1) then
					local quest = x.kind == "Q" and Journal.OpenQuest
					table.insert(blocks, { kind = "row", text = x.name, done = done, sub = x.faction == "H" and "Horde" or x.faction == "A" and "Alliance" or nil,
						tip = quest and "Click to open this quest." or nil, click = quest and function () Journal.OpenQuest(x.id) end or nil })
				end
			end
		end
		if found.total > #found then table.insert(blocks, { kind = "text", text = (found.total - #found) .. " more.", color = { 0.6, 0.6, 0.6 } }) end
	end

	-- The client's criteria with each one's state in the view.
	local function ownRows(e, v, blocks)
		local criteria = state.criteria[e.id]
		for _, c in ipairs(A.Criteria(e.id)) do
			local server = criteria and c.id and criteria[c.id]
			local done = v == "C" and c.completed or server and maskDone(server.mask, v) or false
			local sub
			if not done and (c.required or 0) > 1 then
				sub = v == "C" and (c.quantityString or (c.quantity .. " / " .. c.required)) or server and (J.Number(server[v]) .. " / " .. J.Number(c.required)) or nil
			end
			table.insert(blocks, { kind = "row", text = c.description ~= "" and c.description or "Criterion", done = done, sub = sub })
		end
	end

	-- v: the view, or on the account view of a PvP achievement the faction still at it (focus); side: that faction, for the title.
	local function criteriaBlocks(e, v, blocks, side)
		local how = state.howTo[e.id]
		local have, need, kind, of = A.AmountIn(e, v)
		local own = A.Criteria(e.id)
		local list_ = listKind(how)
		table.insert(blocks, { kind = "title", text = "CRITERIA" .. (side and (" (" .. FACTION_TEXT[side] .. ")") or "") })
		if not have then
			if #own > 0 then ownRows(e, v, blocks)
			elseif not how then table.insert(blocks, { kind = "text", text = "Loading...", color = { 0.6, 0.6, 0.6 } })
			elseif #how.ordered == 0 then table.insert(blocks, { kind = "text", text = "Earned by a script, a module, or a GM: no criteria to track.", color = { 0.7, 0.7, 0.7 } })
			else serverRows(e, v, blocks) end
			return
		end
		local earned = J.DoneIn(e, v)
		if earned then have = need end -- the client may know it a moment before the server's number
		local anyOf = of > need
		local label = #own == 1 and own[1].description ~= "" and own[1].description or anyOf and ("Any " .. need .. " of " .. of) or "Criteria completed"
		table.insert(blocks, { kind = "text", text = label })
		local expandable = list_ ~= nil or #own > 1 or anyOf or (how and #how.ordered > 1)
		table.insert(blocks, { kind = "bar", have = have, need = need, text = amountText(have, need, kind), toggle = expandable and { open = state.open, click = function ()
			state.open = not state.open
			if state.open and (list_ == "quests" or list_ == "recipes") and not state.eligible[e.id] then
				loadEligible(e.id, function (found)
					state.eligible[e.id] = found
					if state.selected == e.id and panel:IsVisible() then drawDetail(true) end
				end)
			end
			drawDetail(true)
		end } or nil })
		if not (expandable and state.open) then return end
		if list_ == "mounts" or list_ == "pets" then
			table.insert(blocks, { kind = "button", text = "Open " .. (list_ == "mounts" and "Mounts" or "Pets"), click = function () J.OpenSection(list_, true) end })
		elseif list_ then
			eligibleRows(e, v, blocks)
		elseif #own > 1 and not anyOf then
			ownRows(e, v, blocks)
		elseif how then
			serverRows(e, v, blocks)
		else
			table.insert(blocks, { kind = "text", text = "Loading...", color = { 0.6, 0.6, 0.6 } })
		end
		-- The core deletes the criteria's progress once the achievement is earned.
		local criteria = state.criteria[e.id]
		if earned and anyOf and not list_ and how and criteria then
			local known = 0
			for _, c in pairs(criteria) do if maskDone(c.mask, v) then known = known + 1 end end
			if known < need then table.insert(blocks, { kind = "text", text = "Earned. The game no longer keeps which ones counted.", color = { 0.7, 0.7, 0.7 } }) end
		end
	end

	-- What it gives, by the server; an older server doesn't say, then the client's own line.
	local function rewardBlocks(e, blocks)
		local reward = A.RewardOf(e.id)
		if reward == nil then
			local text = A.Info(e.id).reward
			if text == "" then return end
			table.insert(blocks, { kind = "title", text = "REWARDS" })
			table.insert(blocks, { kind = "text", text = text })
			return
		end
		if not reward or not (reward.title or reward.item or reward.buff or reward.extras) then return end
		table.insert(blocks, { kind = "title", text = "REWARDS" })
		if reward.title then
			local me = UnitName("player") or ""
			table.insert(blocks, { kind = "row", icon = TITLE_ICON, text = (reward.title:gsub("%%s", function () return me end)), tip = "Title reward." })
		end
		if reward.item then
			local _, _, _, hex = J.QualityColor(reward.quality)
			table.insert(blocks, { kind = "row", icon = J.ItemIcon(reward.item), text = hex .. reward.itemName .. "|r", item = reward.item, note = reward.once and "Sent by mail, once per account" or "Sent by mail",
				click = function () J.HandleItemClick(reward.item, reward.itemName, reward.quality) end })
		end
		for _, x in ipairs(reward.extras or {}) do
			local name, _, quality = GetItemInfo(x.item)
			if not name then J.QueryItem(x.item) end
			local _, _, _, hex = J.QualityColor(quality or 1)
			table.insert(blocks, { kind = "row", icon = J.ItemIcon(x.item), text = hex .. (name or "Loading...") .. "|r" .. (x.count > 1 and (" x " .. x.count) or ""), item = x.item, note = reward.once and "Sent by mail, once per account" or "Sent by mail",
				click = function () J.HandleItemClick(x.item, name or "", quality or 1) end })
		end
		if reward.buff then
			local name, _, icon = GetSpellInfo(reward.buff)
			table.insert(blocks, { kind = "row", icon = icon or TITLE_ICON, text = name or reward.buffName, note = "Permanent buff", tip = "A permanent buff that everyone can see on this character." })
		end
	end

	local function whereBlocks(e, v, blocks)
		if J.DoneIn(e, v) then return end
		local how, criteria = state.howTo[e.id], state.criteria[e.id] or {}
		if not how then return end
		local rows, mapped = {}, nil
		for _, h in ipairs(how.ordered) do
			local where = h.where ~= "" and h.where or nil
			local c = criteria[h.criterion]
			if where and not (c and maskDone(c.mask, v)) and #rows < 4 then
				table.insert(rows, { kind = "row", check = false, text = h.name ~= "" and h.name or where, sub = h.name ~= "" and (where .. (h.conditions ~= "" and (". " .. h.conditions) or "")) or nil,
					tip = h.pin and "Click to flag it on your map." or nil, click = h.pin and function () pin(h.criterion) end or nil })
				if h.pin and not mapped then mapped = h.criterion end
			end
		end
		if #rows == 0 then return end
		table.insert(blocks, { kind = "title", text = "WHERE" })
		for _, r in ipairs(rows) do table.insert(blocks, r) end
		if mapped then table.insert(blocks, { kind = "button", text = "Map", click = function () pin(mapped) end }) end
	end

	local function backName(section)
		local top = J.TopTabOf(section)
		for _, t in ipairs(J.TOP_TABS) do if t.key == top then return t.name end end
		return "the last page"
	end

	drawDetail = function (keepScroll)
		local e = state.selected and A.byId and A.byId[state.selected]
		if not e then
			detail:SetFooter(nil)
			detail:Show({ { kind = "text", text = "Pick an achievement to see what it asks for.", color = { 0.6, 0.6, 0.6 } } })
			return
		end
		local v = view()
		local inf = A.Info(e.id)
		local blocks = { { kind = "head", name = inf.name, icon = inf.icon, done = J.DoneIn(e, v) } }
		if inf.points > 0 then table.insert(blocks, { kind = "text", text = inf.points .. " points", color = { 1, 0.82, 0 } }) end
		table.insert(blocks, { kind = "text", text = inf.description, font = GameFontHighlight })
		if J.StageLocked(e.era) and not J.DoneIn(e, v) then table.insert(blocks, { kind = "text", text = J.LockLine(e.era), color = J.LOCK_LINE_COLOR }) end
		progressBlocks(e, v, blocks)
		local f = focus(e, v)
		criteriaBlocks(e, f, blocks, v == "E" and (f ~= v and f or e.twin and e.faction) or nil)
		rewardBlocks(e, blocks)
		local s = A.series[e.id]
		if s then
			table.insert(blocks, { kind = "title", text = "SERIES" })
			for _, step in ipairs(s.list) do
				if select(2, J.CountIn(step, v)) > 0 then
					table.insert(blocks, { kind = "row", text = (step == e and "|cffffd200" or "") .. A.Info(step.id).name .. (step == e and "|r" or ""), done = J.DoneIn(step, v),
						sub = v == "E" and step.faction and (step.faction == "H" and "Horde" or "Alliance") or nil, click = step ~= e and function () select_(step.id) end or nil })
				end
			end
		end
		whereBlocks(e, f, blocks)
		if state.from then
			local from = state.from
			table.insert(blocks, { kind = "button", text = "Back to " .. backName(from), click = function ()
				state.from = nil
				J.OpenSection(from)
			end })
		end
		detail:SetFooter(tostring(e.id), idTip(e.id))
		detail:Show(blocks, keepScroll)

		local id = e.id
		if not state.howTo[id] and state.asking ~= id then
			state.asking = id
			loadHowTo(id, function (how)
				state.asking = nil
				state.howTo[id] = how
				loadCriteria(id, function (criteria)
					state.criteria[id] = criteria
					if state.selected == id and panel:IsVisible() then drawDetail(true) end
				end)
				if state.selected == id and panel:IsVisible() then drawDetail(true) end
			end)
		end
	end

	-----------------------------------------

	local function section(row, entries, category)
		local c = { id = row.id, name = row.name, icon = row.icon, tip = row.tip, children = {}, list = {} }
		for _, e in ipairs(entries) do if sectionOf(e, category) == c.id then table.insert(c.list, e) end end
		return c
	end

	-- Feats of Strength, General, and Player vs. Player by section, after the client's own subcategories. One with subcategories (listsAll) lists everything under them.
	local function splitCategory(byId, category)
		local parent, split = byId[category], SPLITS[category]
		if not parent then return end
		for _, s in ipairs(split.sections) do
			local c = section({ id = split.prefix .. s.id, name = s.name, icon = s.icon, tip = s.tip }, parent.list, category)
			for _, g in ipairs(s.groups or {}) do
				local child = section(g, parent.list, category)
				if #child.list > 0 then
					table.insert(c.children, child)
					byId[child.id] = child
				end
			end
			c.listsAll = s.groups ~= nil
			if #c.list > 0 or #c.children > 0 then
				table.insert(parent.children, c)
				byId[c.id] = c
			end
		end
		local left = {}
		for _, e in ipairs(parent.list) do if not sectionOf(e, category) then table.insert(left, e) end end
		parent.list = left
	end

	local function drawSummary(v)
		local done, total = report()
		local sum = 0
		for _, e in ipairs(A.Counted()) do sum = sum + (J.CountIn(e, v)) * A.Info(e.id).points end
		pointsText:SetText(J.Number(sum))
		earnedText:SetText(J.Number(done) .. " / " .. J.Number(total))
		earnedBar:SetMinMaxValues(0, math.max(1, total))
		earnedBar:SetValue(done)

		local dated = {}
		for _, e in ipairs(A.entries) do
			if not A.Has(e.flags, A.FLAG_STATISTIC) and (J.CountIn(e, v)) > 0 then
				local _, order = A.DateIn(e, v)
				table.insert(dated, { e = e, order = order or 0 })
			end
		end
		table.sort(dated, function (a, b)
			if a.order ~= b.order then return a.order > b.order end
			return a.e.id > b.e.id
		end)
		local latest = {}
		for i = 1, math.min(5, #dated) do
			local e = dated[i].e
			local inf = A.Info(e.id)
			table.insert(latest, { name = inf.name, icon = inf.icon, who = firstIn(e, v), click = function () open(e.id) end, tip = function (tip)
				tip:AddLine(inf.name)
				tip:AddLine(inf.description, 1, 1, 1, true)
			end })
		end
		recent:Set(latest)
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not A.entries then page.Say("Loading achievements...") return end
		page.Show()
		local v = view()
		local shown = {}
		for _, e in ipairs(J.FilterEntries(A.entries, KEY, nil, v)) do shown[e.id] = true end
		local top, byId = A.Tree(false, function (e) return select(2, J.CountIn(e, v)) > 0 end)
		for category in pairs(SPLITS) do splitCategory(byId, category) end
		local function count(c)
			c.done, c.total = A.Count(A.Everything(c), v)
			for _, child in ipairs(c.children) do count(child) end
		end
		for _, c in ipairs(top) do count(c) end
		local selected = db.category
		if not byId[selected or 0] then selected = top[1] and top[1].id end
		db.category = selected

		local items = {}
		local c = selected and byId[selected]
		if c then
			local entries = c.listsAll and A.Everything(c) or c.list
			cardItems(entries, shown, v, items)
			-- A category with only sub-categories opens on their bars.
			if #entries == 0 then
				local bars = {}
				for _, child in ipairs(c.children) do table.insert(bars, { text = child.name, done = child.done, total = child.total, tip = child.tip, click = function () choose(child.id) end }) end
				items = A.BarItems(bars, true)
			end
			headerName:SetText(c.name)
			headerCount:SetText(J.Number(c.done) .. " / " .. J.Number(c.total))
		end
		if #items == 0 then table.insert(items, { kind = "note", height = 40, text = "Nothing here with this filter." }) end
		rail:Set(top, selected)
		list:Set(items, keepScroll)
		drawSummary(v)
		sync:Refresh()
		if not keepScroll then drawDetail() end
	end

	choose = function (id)
		db.category = id
		state.selected, state.open, state.from = nil, false, nil
		render()
	end

	-- Shows one achievement, whatever the category or filter was; from: the section that asked, for its Back button.
	open = function (id, from)
		local e = A.byId and A.byId[id]
		if not e then return end
		if select(2, J.CountIn(e, view())) == 0 then J.SetMasterView("E", KEY) end
		if #J.FilterEntries({ e }, KEY, nil, view()) == 0 then J.ShowAll(KEY) end
		db.category = A.Info(id).category or "other"
		db.category = sectionOf(e, db.category) or db.category
		if state.selected ~= id then state.open = false end
		state.selected, state.from = id, from
		local series = A.series[id]
		local run = series and (series.root .. (e.faction or J.OwnFaction())) -- the faction run on the account view
		if series then state.openSeries[series.root], state.openSeries[run] = true, true end
		render()
		list:ScrollTo(function (item) if series then return item.root == series.root or item.root == run end return item.id == id or item.twin == id end) -- a series from its card, its steps under it
	end

	local function load()
		if not J.serverReady then render() return end
		if not A.entries then page.Say("Loading achievements...") end
		A.Load(function (ok)
			if not ok then
				if not A.entries then page.Say("The achievement list couldn't be loaded. Try again in a moment with /journal refresh.") end
				return
			end
			state.criteria, state.howTo, state.eligible = {}, {}, {}
			if not panel:IsVisible() then return end
			loadSync()
			A.LoadRewards(function () if state.selected and panel:IsVisible() then drawDetail(true) end end)
			local id, from = wanted, wantedFrom
			wanted, wantedFrom = nil, nil
			if id then open(id, from) else
				render(true)
				drawDetail(true)
			end
		end)
	end

	panel.Load = load
	panel.Open = open
	local events = CreateFrame("Frame", nil, panel)
	events:RegisterEvent("ACHIEVEMENT_EARNED")
	events:RegisterEvent("CRITERIA_UPDATE")
	events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	events:SetScript("OnEvent", function (self, event)
		if event == "ZONE_CHANGED_NEW_AREA" then state.howTo = {} end -- the nearest spawn changes with the zone
		if not panel:IsVisible() then return end
		if event == "ACHIEVEMENT_EARNED" then
			J.Debounce("tofu-achievements-earned", 1.5, function () if panel:IsVisible() then load() end end)
		elseif state.selected then
			J.Debounce("tofu-achievements-update", 1.0, function () if panel:IsVisible() then drawDetail(true) end end)
		end
	end)
	J.On("MASTER_VIEW", function () if panel:IsVisible() then render(true) drawDetail(true) end end)
	J.On("FILTER_CHANGED", function (scope) if scope == KEY and panel:IsVisible() then render() end end)
	J.On("READY", function () if panel:IsVisible() then load() end end)
	J.On("SYNCED", function (what, copied)
		if what ~= "ach" or not panel:IsVisible() then return end
		if copied > 0 then load() else loadSync() end
	end)
	J.On("CACHE_RESET", function ()
		state.howTo, state.criteria, state.eligible = {}, {}, {}
		if panel:IsVisible() then load() end
	end)
end

local panel = Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\Achievement_General",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})

-- Journal.OpenAchievement(id): the journal on that achievement (every other tab links here). Kept until the list is loaded. Opened from another top tab, the detail panel gets a Back button to it.
function Journal.OpenAchievement(id)
	if not panel then return false end
	local section = J.view and J.view.section
	local from = section and J.TopTabOf(section) ~= "achievements" and J.frame and J.frame:IsShown() and section or nil
	wanted, wantedFrom = id, from
	Journal.OpenTab(KEY)
	if A.entries and panel.Open and wanted then
		wanted, wantedFrom = nil, nil
		panel.Open(id, from)
	end
	return true
end
