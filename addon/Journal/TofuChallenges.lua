-- Tofu Worldview fork: the Challenges sub-tab of Accomplishments (claude/cj/achievements.md): mod-challenge-modes' challenges, a set of them for every class. Shared parts: TofuAccomplish.lua. Server prefix CHL (src/JournalTofuChallenges.cpp).
--
-- A challenge done on a paladin counts for the paladin's set only. Names, rules, and rewards are the server's. TofuProgression.lua reads the same answer through A.LoadChallenges.

local J = Journal
local A = J.Accomplish

local KEY = "challenges"
A.PROGRESSION = 10 -- mod-challenge-modes' index of Progression, which has its own sub-tab

local CLASSES = { { 1, "WARRIOR" }, { 2, "PALADIN" }, { 3, "HUNTER" }, { 4, "ROGUE" }, { 5, "PRIEST" }, { 6, "DEATHKNIGHT" }, { 7, "SHAMAN" }, { 8, "MAGE" }, { 9, "WARLOCK" }, { 11, "DRUID" } }
local CLASS_ART = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
A.ALL = "all"

local function has(mask, index) return bit.band(mask or 0, 2 ^ index) ~= 0 end

-----------------------------------------
-- data

function A.LoadChallenges(done)
	J.Request("CHL", nil, function (result)
		if not result then done(nil) return end
		local meta = result.meta
		local out = { on = tonumber(meta[2]) == 1, master = tonumber(meta[3]) or 0, masterGold = tonumber(meta[4]) or 0, sender = J.Unescape(tostring(meta[5] or "-")), canTake = tonumber(meta[6]) == 1,
			list = {}, byIndex = {}, tiers = {}, characters = {} }
		for _, r in ipairs(result.rows) do
			local kind, index = r[1], tonumber(r[2]) or -1
			local c = out.byIndex[index]
			if kind == "C" then
				c = { index = index, endLevel = tonumber(r[3]) or 0, talents = tonumber(r[4]) or 0, gold = tonumber(r[5]) or 0, achievement = tonumber(r[6]) or 0,
					name = J.Unescape(tostring(r[8] or "-")), title = J.Unescape(tostring(r[9] or "-")), rules = "", items = {}, codes = {} }
				out.byIndex[index] = c
				if index ~= A.PROGRESSION then table.insert(out.list, c) end
			elseif kind == "R" and c then
				c.rules = c.rules .. J.Unescape(tostring(r[3] or "-"))
			elseif kind == "I" and c then
				table.insert(c.items, { item = tonumber(r[3]) or 0, count = tonumber(r[4]) or 1 })
			elseif kind == "K" and c then
				table.insert(c.codes, J.Unescape(tostring(r[3] or "-")))
			elseif kind == "T" then
				table.insert(out.tiers, { tier = index, name = J.Unescape(tostring(r[3] or "-")), next = J.Unescape(tostring(r[4] or "-")) })
			elseif kind == "S" then
				table.insert(out.characters, { guid = index, name = J.Unescape(tostring(r[3] or "-")), team = tonumber(r[4]) == 1 and "H" or "A", class = tonumber(r[5]) or 0, level = tonumber(r[6]) or 0,
					active = tonumber(r[7]) or 0, completed = tonumber(r[8]) or 0, dead = tonumber(r[9]) == 1, master = tonumber(r[10]) == 1, tier = tonumber(r[11]) or -1 })
			end
		end
		done(out)
	end)
end

-- The same answer for the labels of Challenges and Progression, which ask one after the other: at most a few seconds old when fresh, else the last one.
local shared, sharedAt, sharedWaiting
function A.SharedChallenges(fresh, done)
	if shared and (not fresh or GetTime() - sharedAt < 5) then done(shared) return end
	if sharedWaiting then table.insert(sharedWaiting, done) return end
	sharedWaiting = { done }
	A.LoadChallenges(function (d)
		if d then shared, sharedAt = d, GetTime() end
		local list = sharedWaiting
		sharedWaiting = nil
		for _, fn in ipairs(list) do fn(shared) end
	end)
end

-- The characters a view counts, of one class (nil: every class). The viewer is the first row.
function A.CharactersOf(data, view, class)
	local out = {}
	for i, c in ipairs(data.characters) do
		if (not class or c.class == class) and (view == "E" or view == "C" and i == 1 or c.team == view) then table.insert(out, c) end
	end
	return out
end

-- One challenge of one class in a view: "done", "active", "dead", or nil, and the characters it is from.
local function stateOf(data, view, class, index)
	local done, active, dead = {}, {}, {}
	for _, c in ipairs(A.CharactersOf(data, view, class)) do
		if has(c.completed, index) then table.insert(done, c)
		elseif has(c.active, index) then table.insert(c.dead and dead or active, c) end
	end
	if #done > 0 then return "done", done end
	if #active > 0 then return "active", active end
	if #dead > 0 then return "dead", dead end
	return nil, {}
end

local STATE_TEXT = { done = "Completed by ", active = "In progress: ", dead = "Died: " }
local function stateText(state, characters)
	if not state then return "Not taken" end
	local names = {}
	for _, c in ipairs(characters) do table.insert(names, state == "done" and c.name or (c.name .. " (level " .. c.level .. ")")) end
	return STATE_TEXT[state] .. table.concat(names, ", ")
end

-----------------------------------------
-- the class list at the left, shared with Progression

function A.ClassName(token)
	return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token] or (token:sub(1, 1) .. token:sub(2):lower())
end

local function classLook(token)
	return CLASS_ART, CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[token] or { 0, 0.25, 0, 0.25 }, RAID_CLASS_COLORS and RAID_CLASS_COLORS[token] or { r = 1, g = 1, b = 1 }
end

-- The classes a view has: every class, or for this character only its own.
function A.Classes(view)
	local _, own = UnitClass("player")
	local out = {}
	for _, c in ipairs(CLASSES) do
		if view ~= "C" or c[2] == own then
			local art, coords, color = classLook(c[2])
			table.insert(out, { id = c[1], token = c[2], name = A.ClassName(c[2]), icon = art, coords = coords, color = color })
		end
	end
	return out
end

-- "All Classes", then each class with count(class id) = done, total. Returns the tree and the selected id, All Classes when the view lacks it.
function A.ClassTree(view, selected, count)
	local all = { id = A.ALL, name = "All Classes", icon = "Interface\\Icons\\INV_Misc_GroupLooking", done = 0, total = 0 }
	local tree, found = { all }, selected == A.ALL
	for _, c in ipairs(A.Classes(view)) do
		c.done, c.total = count(c.id)
		all.done, all.total = all.done + c.done, all.total + c.total
		found = found or c.id == selected
		table.insert(tree, c)
	end
	return tree, found and selected or A.ALL
end

-----------------------------------------
-- a challenge as an open plate: its rules, what it gives, and who did it

function A.ChallengeSpec(data, c, state, characters)
	local gives = {}
	if c.talents > 0 then table.insert(gives, "+" .. c.talents .. " talent point" .. (c.talents == 1 and "" or "s")) end
	if c.title ~= "" then table.insert(gives, "Title: " .. (c.title:gsub("%%s", UnitName("player")))) end
	if c.gold > 0 then table.insert(gives, J.Money(c.gold)) end
	local rows = {}
	if state then table.insert(rows, { text = stateText(state, characters), done = state == "done" }) end
	for _, code in ipairs(c.codes) do table.insert(rows, { text = "Redemption code: " .. code }) end
	local inf = c.achievement > 0 and A.Info(c.achievement) or nil
	return {
		name = c.name, description = c.rules, icon = inf and inf.icon or "Interface\\Icons\\Achievement_Zone_Northrend_01", points = 0, noShield = true,
		done = state == "done", tag = state == "active" and "|cff66ff66In progress|r" or state == "dead" and "|cffff5555Dead|r" or state == "done" and "Completed" or "Not taken",
		reward = table.concat(gives, "   "), rows = rows, items = c.items, expanded = true,
		click = c.achievement > 0 and function () Journal.OpenAchievement(c.achievement) end or nil,
		tip = function (tip)
			tip:AddLine(c.name, 1, 0.82, 0)
			tip:AddLine(stateText(state, characters), 1, 1, 1, true)
			if c.endLevel > 0 then tip:AddLine("Rewards at level " .. c.endLevel .. (data.sender ~= "" and (". Items and codes come in a letter from " .. data.sender .. ".") or "."), 0.7, 0.7, 0.7, true) end
			if c.achievement > 0 then tip:AddLine("Click to open its achievement.", 0.4, 1, 0.4) end
		end,
	}
end

-----------------------------------------
-- taking a challenge: the Shrine of Challenge only points here

StaticPopupDialogs["JOURNAL_TAKE_CHALLENGE"] = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	OnAccept = function (self, data) if data then data() end end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
	showAlert = 1,
}

local function take(c, reload)
	J.Request("CHLT", { c.index }, function (result)
		local answer = result and tostring(result.meta[1] or "")
		if answer ~= "ok" then
			local reason = result and J.Unescape(tostring(result.meta[2] or "-")) or ""
			UIErrorsFrame:AddMessage(reason ~= "" and reason or "The challenge couldn't be taken. Try again in a moment.", 1, 0.1, 0.1)
		end
		reload()
	end)
end

-- The rows that offer challenges to this character, for the top of a page: every one of `offered` that it doesn't hold, with a Take button. Nothing once the character is past the level for it.
function A.AddTakeRows(items, data, offered, reload)
	local me = data.characters[1]
	if not data.canTake or not me then return end
	local first = true
	for _, c in ipairs(offered) do
		if not has(me.active, c.index) then
			if first then table.insert(items, { kind = "header", height = 26, text = "Swear an Oath", gap = 4 }) end
			first = false
			local inf = c.achievement > 0 and A.Info(c.achievement) or nil
			table.insert(items, { kind = "mini", height = 48, gap = 2, spec = {
				name = c.name, description = c.rules, icon = inf and inf.icon or "Interface\\Icons\\Achievement_Zone_Northrend_01", noShield = true, done = false,
				button = { text = "Take", click = function ()
					StaticPopup_Show("JOURNAL_TAKE_CHALLENGE", "|cffffd200" .. c.name .. "|r\n\n" .. c.rules .. "\n\n" .. UnitName("player") .. " takes this for good. It cannot be undone.", nil, function () take(c, reload) end)
				end },
				tip = function (tip)
					tip:AddLine(c.name, 1, 0.82, 0)
					tip:AddLine(c.rules, 1, 1, 1, true)
					tip:AddLine("Its rewards are on its card, under your class.", 0.7, 0.7, 0.7, true)
				end,
			} })
		end
	end
	if not first then items[#items].gap = 10 end
end

-----------------------------------------
-- the status buffs with a list (mod-challenge-modes, ChallengeStatusBuff): under its own text, Oathbound's tooltip gets what that character is on, Oathkeeper's the challenges it finished, on anyone's buff bar or target frame. The client can't fill a buff's text from the server by itself.

local LISTED_BUFFS = { [900080] = true, [900084] = true }
local STATUS_FRESH = 15 -- seconds an answer is used
local statusOf, shownBuff = {}, nil

local function addStatusLines(tip, unit, index, filter)
	local spell = select(11, UnitAura(unit, index, filter))
	if not spell or not LISTED_BUFFS[spell] then return end
	local id = UnitGUID(unit)
	local guid = id and tonumber(id:sub(-8), 16)
	if not guid then return end
	local key = guid .. ":" .. spell
	shownBuff = { tip = tip, owner = tip:GetOwner(), unit = unit, index = index, filter = filter, key = key }
	local known = statusOf[key]
	if known and known.lines then
		for _, line in ipairs(known.lines) do tip:AddLine("> " .. line, 1, 1, 1) end
		tip:Show()
	end
	if known and GetTime() - known.at < STATUS_FRESH then return end
	statusOf[key] = { at = GetTime(), lines = known and known.lines }
	J.Request("CHLB", { guid, spell }, function (result)
		if not result then return end
		local lines = {}
		for _, r in ipairs(result.rows) do table.insert(lines, J.Unescape(tostring(r[2] or "-"))) end
		statusOf[key] = { at = GetTime(), lines = lines }
		local s = shownBuff
		if s and s.key == key and s.tip:IsShown() and s.owner and s.tip:IsOwned(s.owner) then s.tip:SetUnitAura(s.unit, s.index, s.filter) end
	end)
end

if hooksecurefunc then
	hooksecurefunc(GameTooltip, "SetUnitAura", addStatusLines)
	hooksecurefunc(GameTooltip, "SetUnitBuff", function (tip, unit, index, filter) addStatusLines(tip, unit, index, filter and ("HELPFUL|" .. filter) or "HELPFUL") end)
	GameTooltip:HookScript("OnTooltipCleared", function () shownBuff = nil end)
end

-- One class in the All Classes page: icon, name, and a small icon per challenge.
local CLASS_ROW = {
	make = function (parent)
		local p = A.CreateMini(parent)
		p.marks = J.CreatePool(function ()
			local b = CreateFrame("Button", nil, p)
			b:SetSize(28, 28)
			b.icon = b:CreateTexture(nil, "ARTWORK")
			b.icon:SetAllPoints(b)
			b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			b.check = b:CreateTexture(nil, "OVERLAY")
			b.check:SetSize(18, 18)
			b.check:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 5, -5)
			J.SetTooltip(b, function (tip, self)
				tip:AddLine(self.name, 1, 0.82, 0)
				tip:AddLine(self.text, 1, 1, 1, true)
			end)
			b:SetScript("OnClick", function () if p.spec.click then p.spec.click() end end)
			return b
		end)
		return p
	end,
	fill = function (p, item)
		p:Fill(item.spec)
		p.marks:Reset()
		for i, m in ipairs(item.marks) do
			local b = p.marks:Get()
			b:ClearAllPoints()
			b:SetPoint("RIGHT", p, "RIGHT", -12 - (#item.marks - i) * 36, 0)
			b.name, b.text = m.name, m.text
			b.icon:SetTexture(m.icon)
			local v = m.state == "done" and 1 or m.state == "active" and 0.8 or 0.35
			b.icon:SetVertexColor(v, v, v)
			b.check:SetTexture(m.state == "done" and "Interface\\RaidFrame\\ReadyCheck-Ready" or m.state == "active" and "Interface\\RaidFrame\\ReadyCheck-Waiting" or m.state == "dead" and "Interface\\RaidFrame\\ReadyCheck-NotReady" or nil)
			J.SetShown(b.check, m.state ~= nil)
		end
	end,
}

-----------------------------------------

-- Every class with how many of its challenges are done, and the label from it.
local function classTree(data, view, selected)
	local tree, picked = A.ClassTree(view, selected, function (class)
		local done = 0
		for _, c in ipairs(data.list) do if stateOf(data, view, class, c.index) == "done" then done = done + 1 end end
		return done, #data.list
	end)
	Journal.SetTabProgress(KEY, tree[1].done, tree[1].total, "Challenges completed" .. (view == "C" and "." or ", each class with its own set."))
	return tree, picked
end

J.ProvideProgress(KEY, function (fresh)
	A.SharedChallenges(fresh, function (d) if d and d.on and #d.list > 0 then classTree(d, J.ViewFor(KEY), A.ALL) end end)
end)

local function build(panel)
	local db = JournalCharDB.tofuChallenges or {}
	JournalCharDB.tofuChallenges = db
	local page = A.CreatePage(panel)
	local body = page.body
	local data
	local render
	local bar = A.CreateTopBar(body, KEY, function () render() end)
	local rail = A.CreateRail(body, function (id)
		db.class = id
		render()
	end)
	local stage = A.CreateStage(body, rail)
	local list = A.CreateList(stage, { plate = A.PLATE, mini = A.MINI, class = CLASS_ROW, header = A.HEADER, bars = A.BARS, note = A.NOTE })

	-- The master achievement asks for every challenge on one character: the best character of the class.
	local function masterBar(view, class)
		local best, name, done = 0, nil, false
		for _, c in ipairs(A.CharactersOf(data, view, class)) do
			local n = 0
			for _, challenge in ipairs(data.list) do if has(c.completed, challenge.index) then n = n + 1 end end
			if n > best then best, name = n, c.name end
			done = done or c.master
		end
		local inf = A.Info(data.master)
		local tip = "Finish all " .. #data.list .. " on one character." .. (inf.reward ~= "" and ("\n" .. inf.reward) or "")
		if data.masterGold > 0 then tip = tip .. "\n" .. (data.sender ~= "" and ("A letter from " .. data.sender .. ": ") or "") .. J.Money(data.masterGold) end
		return { text = inf.name, done = done and #data.list or best, total = #data.list, right = done and "Completed" or (best .. " / " .. #data.list .. (name and (" (" .. name .. ")") or "")), tip = tip,
			click = function () Journal.OpenAchievement(data.master) end }
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not data then page.Say("Loading challenges...") return end
		if not data.on or #data.list == 0 then page.Say(data.on and "No challenges are offered on this server." or "Challenges are off on this server.") return end
		page.Show()
		bar.Update()
		local view = bar.view()
		local tree, selected = classTree(data, view, db.class or A.ALL)
		local items = {}
		A.AddTakeRows(items, data, data.list, function () panel.Load() end)
		if selected == A.ALL then
			table.insert(items, { kind = "header", height = 26, text = "Challenges by Class", gap = 4 })
			for i = 2, #tree do
				local class = tree[i]
				local marks = {}
				for _, c in ipairs(data.list) do
					local state, characters = stateOf(data, view, class.id, c.index)
					table.insert(marks, { state = state, name = c.name, text = stateText(state, characters), icon = c.achievement > 0 and A.Info(c.achievement).icon or "Interface\\Icons\\INV_Misc_QuestionMark" })
				end
				table.insert(items, { kind = "class", height = 48, gap = 2, marks = marks, spec = {
					name = class.name, description = class.done .. " / " .. class.total .. " completed", icon = class.icon, iconCoords = class.coords, noShield = true, done = class.done == class.total,
					click = function ()
						db.class = class.id
						render()
					end,
				} })
			end
		else
			if data.master > 0 then table.insert(items, { kind = "bars", height = 32, gap = 4, bars = { masterBar(view, selected) } }) end
			for _, c in ipairs(data.list) do
				local spec = A.ChallengeSpec(data, c, stateOf(data, view, selected, c.index))
				table.insert(items, { kind = "plate", spec = spec, height = A.PlateHeight(spec, list.Width()), gap = 2 })
			end
		end
		rail:Set(tree, selected)
		list:Set(items, keepScroll)
	end

	panel.Load = function ()
		if not page.Ready() then return end
		A.ReportTop()
		render(true)
		A.LoadChallenges(function (d)
			if not d then
				if not data then page.Say("The challenges couldn't be loaded. Try again in a moment.") end
				return
			end
			data = d
			if panel:IsVisible() then render(true) end
		end)
	end
	J.On("READY", function () if panel:IsVisible() then panel.Load() end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})
