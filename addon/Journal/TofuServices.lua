-- Tofu Worldview fork: the Character Services page, the first page of the Server tab (item I5 in claude/cj/info.md, 2026-12-23). Every service the Archivist used to sell by talking to her: Unstuck, Leave Combat, Refresh Cooldowns, name, race, faction, and account changes, AoE loot, Realm Firsts, node tracking and glow, the experience rate, the character screen's order and shelf, talent sets, and autonomous alts. Identity's settings share one card, Character Settings (Chris, 2026-12-25). Server side: src/JournalTofuServices.cpp (commands SVCS, SVCC, SVCT, SVCD, SVCA, SVCX), which only carries mod-tofu-character-services' answers; the rules, costs, and cooldowns are that module's.
--
-- Layout: the rail at the left shows on every view (the character on its race's backdrop, then the Character Commands card: three icons and buttons with live countdowns, their text in the hovers); the view buttons at the top right pick Identity, My Characters, Talent Sets, or Autonomous Alts. The Autonomous Alts view is a preview: a notice covers it each time it opens and none of its buttons do anything (Chris, 2026-12-23).
--
-- Every button is sent as SVCX and the server answers with a yellow line, so this file never repeats a rule: it grays out what the last state says is refused, and asks for the state again after each action, after combat, a zone change, or a death, and when Unstuck is hovered.

local J = Journal
local setShown = J.SetShown

local WHITE = "Interface\\Buttons\\WHITE8X8"
local BORDER = "Interface\\Tooltips\\UI-Tooltip-Border"
local ICON = "Interface\\Icons\\"
local SCREEN = "Interface\\Glues\\LoadingScreens\\LoadScreen"
-- The part of a loading screen a card shows: the middle, clear of the logo at the top and the bar at the bottom.
local SCREEN_TOP, SCREEN_BOTTOM = 0.2, 0.78

local RACES = { [1] = "Human", [2] = "Orc", [3] = "Dwarf", [4] = "Night Elf", [5] = "Undead", [6] = "Tauren", [7] = "Gnome", [8] = "Troll", [10] = "Blood Elf", [11] = "Draenei" }

local VIEWS = {
	{ key = "identity", text = "Identity", icon = ICON .. "Ability_Rogue_Disguise" },
	{ key = "characters", text = "My Characters", icon = ICON .. "Achievement_General" },
	{ key = "talents", text = "Talent Sets", icon = ICON .. "INV_Misc_Book_11" },
	{ key = "alts", text = "Autonomous Alts", icon = ICON .. "Spell_Holy_PrayerOfSpirit" },
}

local state = { view = "identity", s = {}, readyAt = {}, roster = nil, sets = nil, setId = nil, details = {}, showDetails = false, swap = nil, realm = nil }
local panel
local renderAll, loadState, loadView, showView

local function num(v) return tonumber(v) or 0 end
local function S(key) return state.s[key] end
local function on(key) return num(S(key)) == 1 end

-- "59m 33s", and "9s" under a minute.
local function clock(seconds)
	seconds = math.max(0, math.ceil(seconds))
	if seconds < 60 then return seconds .. "s" end
	return string.format("%dm %02ds", math.floor(seconds / 60), seconds % 60)
end

local function span(seconds)
	if seconds >= 3600 and seconds % 3600 == 0 then return seconds == 3600 and "1 hour" or (seconds / 3600 .. " hours") end
	return math.ceil(seconds / 60) .. " minutes"
end

local function left(key)
	return math.max(0, (state.readyAt[key] or 0) - GetTime())
end

local function className(class)
	local file = J.Pvp and J.Pvp.CLASS_FILE[num(class)]
	return file and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file] or ""
end

local function colored(name, class)
	return J.Pvp and J.Pvp.ClassColored(name, num(class)) or name
end

-----------------------------------------
-- building blocks

local function card(parent, art, artCoords)
	local f = CreateFrame("Frame", nil, parent)
	f:SetBackdrop({ bgFile = WHITE, edgeFile = BORDER, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	f:SetBackdropColor(0, 0, 0, 0.6)
	f:SetBackdropBorderColor(0.75, 0.62, 0.35, 1)
	if art then
		local t = f:CreateTexture(nil, "BORDER")
		t:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4)
		t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
		t:SetTexture(art)
		if artCoords then t:SetTexCoord(unpack(artCoords)) end
		f.art = t
	end
	return f
end

-- Darkens a card's picture where its text sits: from the left, or from the bottom.
local function shade(f, orientation, strong, weak)
	local t = f:CreateTexture(nil, "ARTWORK")
	t:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4)
	t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
	t:SetTexture(WHITE)
	t:SetGradientAlpha(orientation, 0, 0, 0, strong, 0, 0, 0, weak)
	return t
end

local function icon(parent, path, size)
	local t = parent:CreateTexture(nil, "OVERLAY")
	t:SetSize(size, size)
	t:SetTexture(path)
	t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	return t
end

local function label(parent, font, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
	fs:SetJustifyH(justify or "LEFT")
	fs:SetJustifyV("TOP")
	return fs
end

-- A button whose tooltip shows while it is grayed out too. tip(GameTooltip) adds the lines.
local function button(parent, text, width, height, onClick, tip)
	local b = J.CreateButton(parent, text, width, height or 24)
	if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
	if onClick then b:SetScript("OnClick", onClick) end
	if tip then J.SetTooltip(b, tip) end
	return b
end

local function tipLines(title, ...)
	GameTooltip:SetText(title, 1, 1, 1)
	for i = 1, select("#", ...) do
		local line = select(i, ...)
		if line and line ~= "" then GameTooltip:AddLine(line, 1, 0.82, 0, true) end
	end
end

local function costText(copper)
	copper = num(copper)
	return copper > 0 and J.Money(copper) or ""
end

-----------------------------------------
-- popups

StaticPopupDialogs["JOURNAL_SERVICE_CONFIRM"] = {
	text = "%s",
	button2 = CANCEL,
	OnAccept = function (self, data) if data and data.run then data.run() end end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}
StaticPopupDialogs["JOURNAL_SERVICE_TEXT"] = {
	text = "%s",
	button2 = CANCEL,
	hasEditBox = 1,
	OnShow = function (self, data)
		local box = _G[self:GetName() .. "EditBox"]
		box:SetText(data and data.value or "")
		box:HighlightText()
		box:SetFocus()
	end,
	OnAccept = function (self, data)
		local text = (_G[self:GetName() .. "EditBox"]:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if data and text ~= "" then data.run(text) end
	end,
	EditBoxOnEnterPressed = function (self)
		local parent = self:GetParent()
		StaticPopupDialogs["JOURNAL_SERVICE_TEXT"].OnAccept(parent, parent.data)
		parent:Hide()
	end,
	EditBoxOnEscapePressed = function (self) self:GetParent():Hide() end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

local function confirm(text, accept, run)
	StaticPopupDialogs["JOURNAL_SERVICE_CONFIRM"].button1 = accept
	StaticPopup_Show("JOURNAL_SERVICE_CONFIRM", text, nil, { run = run })
end

local function askText(text, accept, value, maxLetters, run)
	local t = StaticPopupDialogs["JOURNAL_SERVICE_TEXT"]
	t.button1, t.maxLetters = accept, maxLetters
	StaticPopup_Show("JOURNAL_SERVICE_TEXT", text, nil, { run = run, value = value })
end

-----------------------------------------
-- the server

local function act(...)
	local fields = { ... }
	for i = 1, #fields do fields[i] = tostring(fields[i]) end
	J.Request("SVCX", fields, function (result)
		if not (panel and panel:IsVisible()) then return end
		state.details = {}
		loadState()
		loadView()
		-- Some answers settle a moment later (a talent set's cast, a teleport).
		J.Debounce("tofu-services-after", 1.5, function ()
			if panel:IsVisible() then
				loadState()
				loadView()
			end
		end)
	end)
end

-- Text the wire can carry: ':' ends a field, '|' starts a color code.
local function clean(text)
	return (text:gsub("[:;,|%%%c]", ""))
end

loadState = function ()
	if state.loading then return end
	state.loading = true
	J.Request("SVCS", nil, function (result)
		state.loading = false
		if not result then
			state.failed = true
			renderAll()
			return
		end
		state.failed = nil
		state.available = num(result.meta[2]) == 1
		local s = {}
		for _, row in ipairs(result.rows) do s[tostring(row[1])] = J.Unescape(row[2]) end
		state.s = s
		state.at = GetTime()
		state.readyAt = { unstuck = GetTime() + num(s.unstuckLeft), leave = GetTime() + num(s.leaveLeft) }
		renderAll()
	end)
end

local function loadRoster()
	J.Request("SVCC", nil, function (result)
		if not result then return end
		state.roster = {}
		for _, row in ipairs(result.rows) do
			table.insert(state.roster, { guid = num(row[1]), name = tostring(J.Unescape(row[2])), level = num(row[3]), race = num(row[4]), gender = num(row[5]), class = num(row[6]), shelf = num(row[7]) == 1, me = num(row[8]) == 1, auto = num(row[9]) == 1 })
		end
		renderAll()
	end)
end

local function loadRealm()
	J.Request("SVCA", nil, function (result)
		if not result then return end
		state.realm = {}
		for _, row in ipairs(result.rows) do
			table.insert(state.realm, { name = tostring(J.Unescape(row[1])), level = num(row[2]), class = num(row[3]), inWorld = num(row[4]) == 1 })
		end
		renderAll()
	end)
end

local function setById(id)
	for _, set in ipairs(state.sets or {}) do if set.id == id then return set end end
end

local function loadSets()
	J.Request("SVCT", nil, function (result)
		if not result then return end
		state.sets = {}
		for _, row in ipairs(result.rows) do
			table.insert(state.sets, { id = num(row[1]), name = tostring(J.Unescape(row[2])), points = { num(row[3]), num(row[4]), num(row[5]) }, active = num(row[6]) == 1 })
		end
		if not setById(state.setId) then
			state.setId = state.sets[1] and state.sets[1].id or nil
			for _, set in ipairs(state.sets) do if set.active then state.setId = set.id break end end
			state.showDetails = false
		end
		renderAll()
	end)
end

local function loadDetails(id)
	if not id or state.details[id] then return end
	local details = { ranks = {}, glyphs = { [0] = {}, [1] = {} } }
	state.details[id] = details
	J.Request("SVCD", { id }, function (result)
		if not result then
			if state.details[id] == details then state.details[id] = nil end
			return
		end
		for _, row in ipairs(result.rows) do
			if row[1] == "T" then details.ranks[num(row[2])] = num(row[3])
			elseif row[1] == "G" then table.insert(details.glyphs[num(row[2]) == 1 and 1 or 0], num(row[3])) end
		end
		details.ready = true
		renderAll()
	end)
end

loadView = function ()
	if state.view == "characters" then loadRoster()
	elseif state.view == "talents" then loadSets()
	elseif state.view == "alts" then
		loadRoster()
		loadRealm()
	end
end

-----------------------------------------
-- the rail: the character, Unstuck, Leave Combat, Refresh Cooldowns

local RAIL_W = 232
-- Height of the Character Commands card and of the Character Settings card beside it.
local CARD_H = 160

local function unstuckTip()
	GameTooltip:SetText("Unstuck", 1, 1, 1)
	if not on("unstuck") then
		GameTooltip:AddLine("Unstuck is turned off on this server.", 1, 0.33, 0.33, true)
		return
	end
	GameTooltip:AddLine("Bugged or stuck? Reset your position.", 1, 0.82, 0, true)
	if (S("unstuckTo") or "") ~= "" then GameTooltip:AddLine("Takes you to: " .. S("unstuckTo"), 1, 0.82, 0, true) end
	GameTooltip:AddLine("You arrive at " .. num(S("unstuckPct")) .. "% health and mana with Resurrection Sickness.", 1, 1, 1, true)
	GameTooltip:AddLine("10 second cast. Moving or taking a hit stops it.", 0.3, 1, 0.3, true)
	GameTooltip:AddLine("Works in combat and while dead.", 0.3, 1, 0.3, true)
	GameTooltip:AddLine("Once per hour.", 0.3, 1, 0.3, true)
	if (S("unstuckNo") or "") ~= "" then GameTooltip:AddLine(S("unstuckNo"), 1, 0.33, 0.33, true) end
end

local function leaveTip()
	GameTooltip:SetText("Leave Combat", 1, 1, 1)
	GameTooltip:AddLine("Fight over, still in combat? This ends it.", 1, 0.82, 0, true)
	GameTooltip:AddLine("Once every 10 minutes.", 0.3, 1, 0.3, true)
	if not UnitAffectingCombat("player") then GameTooltip:AddLine("You are not in combat.", 1, 0.33, 0.33, true)
	elseif (S("leaveNo") or "") ~= "" then GameTooltip:AddLine(S("leaveNo"), 1, 0.33, 0.33, true) end
end

local function refreshTip()
	GameTooltip:SetText("Refresh Cooldowns", 1, 1, 1)
	GameTooltip:AddLine("Testing builds? This makes every ability of yours ready again. It works on you and your pet only, never on your alts or bots.", 1, 0.82, 0, true)
	GameTooltip:AddLine("Only outside of combat, in a capital city or on GM Island.", 0.3, 1, 0.3, true)
	if costText(S("refreshCost")) ~= "" then GameTooltip:AddLine("Cost: " .. costText(S("refreshCost")), 1, 1, 1, true) end
	if (S("refreshNo") or "") ~= "" then GameTooltip:AddLine(S("refreshNo"), 1, 0.33, 0.33, true) end
end

local function buildRail(p)
	local rail = CreateFrame("Frame", nil, p)
	rail:SetPoint("TOPLEFT", p, "TOPLEFT", 2, -2)
	rail:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 2, 2)
	rail:SetWidth(RAIL_W)

	local commands = card(rail)
	commands:SetHeight(CARD_H)
	commands:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 0, 0)
	commands:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", 0, 0)
	local head = label(commands, "GameFontNormal")
	head:SetPoint("TOPLEFT", commands, "TOPLEFT", 12, -11)
	head:SetText("Character Commands")

	-- The character. The dressing room's backdrop is four pieces of one 318 by 384 picture.
	local who = card(rail)
	who:SetPoint("TOPLEFT", rail, "TOPLEFT", 0, 0)
	who:SetPoint("BOTTOMRIGHT", commands, "TOPRIGHT", 0, 7)
	local pieces = {}
	for i = 1, 4 do pieces[i] = who:CreateTexture(nil, "BORDER") end
	pieces[1]:SetPoint("TOPLEFT", who, "TOPLEFT", 4, -4)
	pieces[2]:SetPoint("TOPLEFT", pieces[1], "TOPRIGHT", 0, 0)
	pieces[3]:SetPoint("TOPLEFT", pieces[1], "BOTTOMLEFT", 0, 0)
	pieces[4]:SetPoint("TOPLEFT", pieces[1], "BOTTOMRIGHT", 0, 0)
	local function layoutBackdrop(_, w, h)
		w, h = math.max(10, (w or who:GetWidth()) - 8), math.max(10, (h or who:GetHeight()) - 8)
		local a, b = w * 256 / 318, h * 256 / 384
		pieces[1]:SetSize(a, b)
		pieces[2]:SetSize(w * 64 / 318, b)
		pieces[3]:SetSize(a, h - b)
		pieces[4]:SetSize(w * 64 / 318, h - b)
		pieces[2]:SetTexCoord(0, 62 / 64, 0, 1)
		pieces[4]:SetTexCoord(0, 62 / 64, 0, 1)
		pieces[2]:SetWidth(w - a)
		pieces[4]:SetWidth(w - a)
	end
	who:SetScript("OnSizeChanged", layoutBackdrop)
	local path = DressUpTexturePath and DressUpTexturePath() or "Interface\\DressUpFrame\\DressUpBackground-Orc"
	for i = 1, 4 do pieces[i]:SetTexture(path .. i) end

	local model = CreateFrame("PlayerModel", nil, who)
	model:SetPoint("TOPLEFT", who, "TOPLEFT", 6, -6)
	model:SetPoint("BOTTOMRIGHT", who, "BOTTOMRIGHT", -6, 62)
	model:EnableMouse(true)
	model.facing = 0.3
	model:SetScript("OnMouseDown", function (self) self.from = GetCursorPosition() end)
	model:SetScript("OnMouseUp", function (self) self.from = nil end)
	model:SetScript("OnUpdate", function (self)
		if not self.from then return end
		local x = GetCursorPosition()
		self.facing = self.facing + (x - self.from) / 80
		self.from = x
		self:SetFacing(self.facing)
	end)
	model:SetScript("OnHide", function (self) self.from = nil end)
	rail.model = model

	local strip = CreateFrame("Frame", nil, who)
	strip:SetPoint("BOTTOMLEFT", who, "BOTTOMLEFT", 4, 4)
	strip:SetPoint("BOTTOMRIGHT", who, "BOTTOMRIGHT", -4, 4)
	strip:SetHeight(60)
	strip:SetFrameLevel(model:GetFrameLevel() + 1)
	local bg = strip:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(strip)
	bg:SetTexture(0, 0, 0, 0.7)
	local classIcon = strip:CreateTexture(nil, "OVERLAY")
	classIcon:SetSize(36, 36)
	classIcon:SetPoint("LEFT", strip, "LEFT", 8, 0)
	local _, classFile = UnitClass("player")
	classIcon:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
	local coords = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
	if coords then classIcon:SetTexCoord(unpack(coords)) end
	local name = label(strip, "GameFontNormalLarge")
	name:SetPoint("TOPLEFT", classIcon, "TOPRIGHT", 8, 5)
	name:SetPoint("RIGHT", strip, "RIGHT", -4, 0)
	local level = label(strip, "GameFontHighlightSmall")
	level:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
	level:SetPoint("RIGHT", strip, "RIGHT", -4, 0)
	local account = label(strip, "GameFontHighlightSmall")
	account:SetPoint("TOPLEFT", level, "BOTTOMLEFT", 0, -2)
	account:SetPoint("RIGHT", strip, "RIGHT", -4, 0)

	-- Row 1 to 3 of the card: an icon and its button.
	local function command(row, path, text, onClick, tip)
		local i = icon(commands, path, 28)
		i:SetPoint("TOPLEFT", commands, "TOPLEFT", 11, -32 - (row - 1) * 40)
		local b = button(commands, text, RAIL_W - 58, 28, onClick, tip)
		b:SetPoint("LEFT", i, "RIGHT", 8, 0)
		return b, i
	end
	local bUnstuck, iUnstuck = command(1, ICON .. "INV_Misc_QuestionMark", "Unstuck", function ()
		confirm("Use Unstuck now?\n\nAfter a 10 second cast you go to |cffffd200" .. (S("unstuckTo") or "a safe place") .. "|r at " .. num(S("unstuckPct")) .. "% health and mana with Resurrection Sickness. You cannot use it again for 1 hour.", "Unstuck", function ()
			act("unstuck")
			-- The cooldown starts when the cast ends.
			J.After(11, function () if p:IsVisible() then loadState() end end)
		end)
	end, unstuckTip)
	-- Where it goes depends on the Hearthstone and on being dead, so a hover asks again when the answer is old.
	bUnstuck:HookScript("OnEnter", function () if GetTime() - (state.at or 0) > 5 then loadState() end end)
	local bLeave, iLeave = command(2, ICON .. "Ability_DualWield", "Leave Combat", function () act("leave") end, leaveTip)
	local bRefresh, iRefresh = command(3, ICON .. "Spell_Holy_BorrowedTime", "Refresh Cooldowns", function ()
		local cost = costText(S("refreshCost"))
		if cost == "" then act("refresh") return end
		confirm("Refresh all of your abilities for " .. cost .. "?", "Refresh", function () act("refresh") end)
	end, refreshTip)

	function rail.Tick()
		local fighting = UnitAffectingCombat("player") and true or false
		local wait = left("unstuck")
		bUnstuck:SetText(wait > 0 and ("Unstuck: " .. clock(wait)) or "Unstuck")
		-- Gray only on cooldown or while the service is off (Chris, 2026-12-23): a refusal is in the hover, and the server answers the click with it.
		local ok = on("unstuck") and wait <= 0
		J.SetEnabled(bUnstuck, ok)
		iUnstuck:SetDesaturated(not ok)
		wait = left("leave")
		bLeave:SetText(wait > 0 and ("Leave Combat: " .. clock(wait)) or "Leave Combat")
		ok = on("leave") and wait <= 0 and fighting
		J.SetEnabled(bLeave, ok)
		iLeave:SetDesaturated(not ok)
		ok = on("refresh") and not fighting and (S("refreshNo") or "") == ""
		J.SetEnabled(bRefresh, ok)
		iRefresh:SetDesaturated(not ok)
	end

	function rail.Render()
		name:SetText(UnitName("player") or "")
		level:SetText("Level " .. (UnitLevel("player") or 0) .. " " .. (UnitRace("player") or "") .. " " .. (UnitClass("player") or ""))
		account:SetText((S("account") or "") ~= "" and ("|cffffd200Account:|r " .. S("account")) or "")
		rail.Tick()
	end

	function rail.ShowModel()
		model:SetUnit("player")
		model:SetFacing(model.facing)
	end
	return rail
end

-----------------------------------------
-- Identity

local function buildIdentity(v)
	local cards = {}
	local function change(key, title, path, art, text, buttonText, service, onClick, tip)
		local c = card(v, SCREEN .. art, { 0, 1, SCREEN_TOP, SCREEN_BOTTOM })
		shade(c, "HORIZONTAL", 0.92, 0.2)
		local i = icon(c, path, 34)
		i:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -12)
		c.title = label(c, "GameFontNormalLarge")
		c.title:SetPoint("LEFT", i, "RIGHT", 9, 0)
		c.title:SetText(title)
		c.text = label(c, "GameFontHighlight")
		c.text:SetPoint("TOPLEFT", i, "BOTTOMLEFT", 0, -9)
		c.text:SetWidth(215)
		c.plain = text
		c.button = button(c, buttonText, 130, 26, function ()
			if S("pending") == service then act("cancel") else onClick() end
		end, tip)
		c.button:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 11, 11)
		c.note = label(c, "GameFontHighlightSmall")
		c.note:SetPoint("LEFT", c.button, "RIGHT", 8, 0)
		c.key, c.service, c.buttonText = key, service, buttonText
		table.insert(cards, c)
		return c
	end

	local alliance = UnitFactionGroup("player") == "Alliance"
	local own, other = alliance and "Alliance" or "Horde", alliance and "Horde" or "Alliance"
	local function buy(service, what, cost)
		local price = costText(S(cost))
		confirm(what .. (price ~= "" and ("\n\nCost: " .. price) or "") .. "\n\nLog out to the character screen to finish.", "Continue", function () act(service) end)
	end
	change("name", "Change Name", ICON .. "INV_Feather_04", "Kalimdor", "Pick a new name at the character screen.", "Change Name", "name", function () buy("name", "Change this character's name?", "nameCost") end)
	change("race", "Change Race", ICON .. "Ability_Rogue_Disguise", "Dungeon", "Pick a new race and look. You stay in the " .. own .. ".", "Change Race", "race", function () buy("race", "Change this character's race?", "raceCost") end)
	change("faction", "Join the " .. other, ICON .. (alliance and "INV_BannerPVP_01" or "INV_BannerPVP_02"), "PVPBattleground", "Your items, spells, titles, and reputations convert. Empty your mail and auctions first.", "Change Faction", "faction", function () buy("faction", "Leave the " .. own .. " and join the " .. other .. "?", "factionCost") end)
	change("migrate", "Move to Another Account", ICON .. "Spell_Arcane_Blink", "Northrend", "|cffff8a70Permanent.|r Only the new account can play this character or move it again.", "Move Character", nil, function ()
		askText("Move " .. UnitName("player") .. " to which account?\n\n|cffff8a70This is permanent.|r You go to the character screen right away.", "Move", "", 32, function (text)
			local account = clean(text)
			if account ~= text or account == "" then
				J.Print("that is not an account name.")
				return
			end
			confirm("Move " .. UnitName("player") .. " to the account |cffffd200" .. account .. "|r for good?", "Move", function () act("migrate", account) end)
		end)
	end)

	-- Character Settings: the switches at the left, the experience rate at the right.
	local XP_W = 236
	local settings = card(v)
	local head = label(settings, "GameFontNormal")
	head:SetPoint("TOPLEFT", settings, "TOPLEFT", 12, -11)
	head:SetText("Character Settings")
	local line = settings:CreateTexture(nil, "ARTWORK")
	line:SetTexture(0.75, 0.62, 0.35, 0.35)
	line:SetWidth(1)
	line:SetPoint("TOPRIGHT", settings, "TOPRIGHT", -XP_W, -12)
	line:SetPoint("BOTTOMRIGHT", settings, "BOTTOMRIGHT", -XP_W, 12)

	-- One setting: its icon, its name with what is on below, and its button. The hover shows over the whole row; tip(GameTooltip) adds the lines.
	local rows = {}
	local function setting(line, column, title, path, onClick, tip)
		local r = CreateFrame("Frame", nil, settings)
		r:SetHeight(30)
		r.line, r.column = line, column
		r:EnableMouse(true)
		J.SetTooltip(r, tip)
		local i = icon(r, path, 28)
		i:SetPoint("LEFT", r, "LEFT", 0, 0)
		r.title = label(r, "GameFontHighlightSmall")
		r.title:SetPoint("TOPLEFT", i, "TOPRIGHT", 7, -1)
		r.title:SetText(title)
		r.value = label(r, "GameFontHighlightSmall")
		r.value:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
		r.button = button(r, "", 74, 26, onClick, tip)
		r.button:SetPoint("RIGHT", r, "RIGHT", 0, 0)
		table.insert(rows, r)
		return r
	end
	local GREEN, RED, GOLD, GRAY = "|cff4cff4c", "|cffff8a70", "|cffffd200", "|cff9d9d9d"

	local function switch(column, key, title, path, text)
		local r = setting(1, column, title, path, function () act(key, on(key) and 0 or 1) end, function ()
			tipLines(title, text)
			if num(S(key) or -1) < 0 then GameTooltip:AddLine("Not offered on this server right now.", 1, 0.33, 0.33, true) end
		end)
		function r.Render()
			local value = num(S(key) or -1)
			r.value:SetText(value == 1 and GREEN .. "On|r" or value == 0 and RED .. "Off|r" or GRAY .. "Not offered|r")
			r.button:SetText(value == 0 and "Turn On" or "Turn Off")
			J.SetEnabled(r.button, value >= 0)
		end
	end
	switch(1, "aoe", "AoE Loot", ICON .. "INV_Misc_Bag_10", "Loot every nearby corpse at once.")
	switch(2, "realm", "Realm Firsts", ICON .. "Achievement_General", "Let this character earn Realm First titles. Turned off, it keeps the ones it has.")

	-- Node Tracking and Node Glow: a check box for each kind, and a button for all of them. Kinds the character gets nothing from are gray, say why in the hover, and are left out of the count.
	local CHECK_W = 62
	local function group(row, action, title, path, text, kinds)
		local r
		local function key(kind) return action .. kind.key end
		local function why(kind)
			local value = S(key(kind))
			if value == nil or num(value) < 0 then return "Not offered on this server right now." end
			return S(key(kind) .. "No") or ""
		end
		local function counts()
			local usable, lit = 0, 0
			for _, kind in ipairs(kinds) do
				if why(kind) == "" then
					usable = usable + 1
					if on(key(kind)) then lit = lit + 1 end
				end
			end
			return usable, lit
		end
		r = setting(row, 0, title, path, function ()
			local usable, lit = counts()
			act(action, "all", lit == usable and 0 or 1)
		end, function () tipLines(title, text) end)
		for i, kind in ipairs(kinds) do
			local cb = J.CreateCheck(r, kind.text)
			cb:SetPoint("LEFT", r, "RIGHT", -(74 + 6 + CHECK_W * 3) + (i - 1) * CHECK_W, 0)
			-- The word beside the box takes the click too.
			cb:SetHitRectInsets(0, -(CHECK_W - 26), 0, 0)
			if cb.SetMotionScriptsWhileDisabled then cb:SetMotionScriptsWhileDisabled(true) end
			J.SetTooltip(cb, function ()
				tipLines(title .. ": " .. kind.text, kind.tip)
				if why(kind) ~= "" then GameTooltip:AddLine(why(kind), 1, 0.33, 0.33, true) end
			end)
			cb:SetScript("OnClick", function (self) act(action, kind.key:lower(), self:GetChecked() and 1 or 0) end)
			kind.check = cb
		end
		function r.Render()
			local usable, lit = counts()
			for _, kind in ipairs(kinds) do
				local free = why(kind) == ""
				kind.check:SetChecked(free and on(key(kind)))
				J.SetEnabled(kind.check, free)
				kind.check.label:SetTextColor(free and 1 or 0.5, free and 1 or 0.5, free and 1 or 0.5)
			end
			if usable == 0 then r.value:SetText(GRAY .. "Not available|r")
			elseif lit == usable then r.value:SetText(GREEN .. (usable > 1 and "All On|r" or "On|r"))
			elseif lit == 0 then r.value:SetText(RED .. (usable > 1 and "All Off|r" or "Off|r"))
			else r.value:SetText(GOLD .. lit .. " of " .. usable .. " On|r") end
			r.button:SetText((usable > 0 and lit == usable) and "All Off" or "All On")
			J.SetEnabled(r.button, usable > 0)
		end
	end
	-- Icons of Find Herbs and Faerie Fire.
	group(2, "track", "Node Tracking", select(3, GetSpellInfo(2383)) or ICON .. "INV_Misc_Map_01", "Pick what your minimap shows, in any mix.", {
		{ key = "Herbs", text = "Herbs", tip = "Show herbs on your minimap. Casting Find Herbs turns this on too." },
		{ key = "Ore", text = "Ore", tip = "Show ore veins on your minimap. Casting Find Minerals turns this on too." },
		{ key = "Fish", text = "Fish", tip = "Show fishing pools on your minimap. Casting Find Fish turns this on too." },
	})
	group(3, "glow", "Node Glow", select(3, GetSpellInfo(770)) or ICON .. "Spell_Holy_SurgeOfLight", "Pick which nodes glow in the world, in any mix.", {
		{ key = "Herbs", text = "Herbs", tip = "Herbs you can gather glow." },
		{ key = "Ore", text = "Ore", tip = "Ore veins you can mine glow." },
		{ key = "Quest", text = "Quest", tip = "Quest plants and minerals that anyone can pick glow while your quest needs them." },
	})

	local xp = CreateFrame("Frame", nil, settings)
	xp:SetPoint("TOPRIGHT", settings, "TOPRIGHT", 0, 0)
	xp:SetPoint("BOTTOMRIGHT", settings, "BOTTOMRIGHT", 0, 0)
	xp:SetWidth(XP_W)
	local xpIcon = icon(xp, ICON .. "Spell_Holy_SurgeOfLight", 28)
	xpIcon:SetPoint("TOPLEFT", xp, "TOPLEFT", 13, -12)
	local xpTitle = label(xp, "GameFontNormal")
	xpTitle:SetPoint("LEFT", xpIcon, "RIGHT", 8, 0)
	xpTitle:SetText("Experience Rate")
	xp.value = label(xp, "GameFontHighlightLarge", "RIGHT")
	xp.value:SetPoint("TOPRIGHT", xp, "TOPRIGHT", -13, -18)
	xp.button = button(xp, "Reset", 100, 26, function () act("xpreset") end)
	xp.button:SetPoint("BOTTOMLEFT", xp, "BOTTOMLEFT", 13, 13)
	xp.button:SetPoint("BOTTOMRIGHT", xp, "BOTTOM", -3, 13)
	xp.pause = button(xp, "Pause", 100, 26, function ()
		local pause = not on("xpPaused")
		local price = costText(S("xpPauseCost"))
		local ask = pause and "Pause experience? This character stays at level " .. (UnitLevel("player") or "?") .. " until you resume it." or "Resume experience? This character will level again."
		confirm(ask .. (price ~= "" and ("\n\nCost: " .. price) or ""), pause and "Pause" or "Resume", function () act("xppause", pause and 1 or 0) end)
	end)
	xp.pause:SetPoint("BOTTOMLEFT", xp, "BOTTOM", 3, 13)
	xp.pause:SetPoint("BOTTOMRIGHT", xp, "BOTTOMRIGHT", -13, 13)
	-- A hover of the card: what the control does, then in red why it is off (the server's reason under key).
	local function xpTip(title, text, key)
		return function (tip)
			tip:SetText(type(title) == "function" and title() or title, 1, 1, 1)
			tip:AddLine(type(text) == "function" and text() or text, 1, 0.82, 0, true)
			local why = S(key)
			if num(S("xp") or -1) < 0 or why == nil then why = "Not offered on this server right now." end
			if why ~= "" then tip:AddLine(why, 1, 0.33, 0.33, true) end
		end
	end
	J.SetTooltip(xp.button, xpTip("Reset", "Back to the realm's own rate.", "xpNo"))
	J.SetTooltip(xp.pause, xpTip(function () return on("xpPaused") and "Resume" or "Pause" end, function ()
		return on("xpPaused") and "Resume experience gain for this character." or "Stop experience gain for this character to, for instance, stay at level 19 for the twinking bracket."
	end, "xpPauseNo"))
	local slider = CreateFrame("Slider", "JournalServicesXpSlider", xp, "OptionsSliderTemplate")
	slider:SetPoint("LEFT", xp, "LEFT", 18, 4)
	slider:SetPoint("RIGHT", xp, "RIGHT", -18, 4)
	slider:SetMinMaxValues(1, 20)
	slider:SetValueStep(0.5)
	_G["JournalServicesXpSliderText"]:SetText("")
	local function rateText(value) return (string.format("%.1f", value):gsub("%.0$", "")) .. "x" end
	slider:SetScript("OnValueChanged", function (self, value)
		if not self.setting then xp.value:SetText(rateText(math.floor(value * 2 + 0.5) / 2)) end
	end)
	slider:SetScript("OnMouseUp", function (self)
		local value = math.floor(self:GetValue() * 2 + 0.5) / 2
		if value ~= num(S("xp")) then act("xp", (string.format("%.1f", value):gsub("%.0$", ""))) end
	end)
	-- The wheel would change the rate without the mouse button that sends it.
	slider:EnableMouseWheel(false)
	local slideTip = xpTip("Experience Rate", "Drag to pick how fast this character gains experience.", "xpNo")
	J.SetTooltip(slider, slideTip)
	-- Lies over the slider while it is off: takes the mouse, and still says why.
	local cover = CreateFrame("Frame", nil, xp)
	cover:SetAllPoints(slider)
	cover:SetFrameLevel(slider:GetFrameLevel() + 5)
	cover:EnableMouse(true)
	J.SetTooltip(cover, slideTip)

	local function layout(_, w, h)
		w, h = w or v:GetWidth(), h or v:GetHeight()
		if w < 50 or h < 50 then return end
		local gap = 7
		local bottom = CARD_H
		local cw, ch = (w - gap) / 2, (h - bottom - 2 * gap) / 2
		for i, c in ipairs(cards) do
			c:ClearAllPoints()
			c:SetSize(cw, ch)
			c:SetPoint("TOPLEFT", v, "TOPLEFT", ((i - 1) % 2) * (cw + gap), -math.floor((i - 1) / 2) * (ch + gap))
		end
		settings:ClearAllPoints()
		settings:SetSize(w, bottom)
		settings:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", 0, 0)
		-- Column 0 is the whole width of the switches; 1 and 2 are its halves.
		local full, between = w - XP_W - 12 - 13, 16
		for _, r in ipairs(rows) do
			r:ClearAllPoints()
			r:SetWidth(r.column == 0 and full or (full - between) / 2)
			r:SetPoint("TOPLEFT", settings, "TOPLEFT", 12 + (r.column == 2 and (full + between) / 2 or 0), -31 - (r.line - 1) * 40)
		end
	end
	v:SetScript("OnSizeChanged", layout)

	function v.Render()
		local pending = S("pending") or ""
		for _, c in ipairs(cards) do
			local mine = c.service and pending == c.service
			local offered = c.key ~= "migrate" or on("migrate")
			if mine then
				c.text:SetText("|cffffd200Waiting.|r Log out, then finish it at the character screen.")
				c.button:SetText("Cancel Change")
			else
				c.text:SetText(c.plain)
				c.button:SetText(c.buttonText)
			end
			J.SetEnabled(c.button, S("account") ~= nil and offered and (mine or pending == ""))
			local note = ""
			if not offered then note = "Not offered now"
			elseif pending ~= "" and not mine then note = "One change at a time"
			elseif not mine and c.service then note = costText(S(c.key .. "Cost")) end
			c.note:SetText(note)
		end
		for _, r in ipairs(rows) do r.Render() end
		local rate, max = num(S("xp") or -1), math.max(1.5, num(S("xpMax")))
		slider.setting = true
		slider:SetMinMaxValues(1, max)
		slider:SetValue(math.max(1, rate))
		slider.setting = false
		_G["JournalServicesXpSliderLow"]:SetText("1x")
		_G["JournalServicesXpSliderHigh"]:SetText(rateText(max))
		local paused = on("xpPaused")
		local free = rate >= 0 and S("xpNo") == ""
		xp.value:SetText(rate < 0 and "" or paused and "|cffff8a70Paused|r" or rateText(rate))
		setShown(slider, rate >= 0)
		slider:SetAlpha(free and 1 or 0.4)
		setShown(cover, rate >= 0 and not free)
		J.SetEnabled(xp.button, free)
		xp.pause:SetText(paused and "Resume" or "Pause")
		J.SetEnabled(xp.pause, rate >= 0 and S("xpPauseNo") == "")
	end
end

-----------------------------------------
-- My Characters

local function characterLine(c)
	return "Level " .. c.level .. " " .. (RACES[c.race] or "") .. " " .. className(c.class)
end

local function portrait(c, size)
	return J.Pvp and (J.Pvp.RaceIcon(c.race, c.gender, size) .. " " .. J.Pvp.ClassIcon(c.class, size)) or ""
end

local LOGOUT = "\n\n|cffff8a70You are playing this character, so you go to the character screen right away.|r"

local function buildCharacters(v)
	local list = card(v)
	list:SetPoint("TOPLEFT", v, "TOPLEFT", 0, 0)
	list:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", 0, 0)
	local shelf = card(v, SCREEN .. "HallOfLegends", { 0.2, 0.75, SCREEN_TOP, SCREEN_BOTTOM })
	shelf:SetPoint("TOPLEFT", list, "TOPRIGHT", 7, 0)
	shelf:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
	shade(shelf, "VERTICAL", 0.9, 0.72)

	local function head(host, text)
		local t = label(host, "GameFontNormalLarge")
		t:SetPoint("TOPLEFT", host, "TOPLEFT", 12, -12)
		t:SetText(text)
		local n = label(host, "GameFontHighlight", "RIGHT")
		n:SetPoint("TOPRIGHT", host, "TOPRIGHT", -12, -14)
		return t, n
	end
	local listHead, listCount = head(list, "Character Screen")
	local _, shelfCount = head(shelf, "Character Shelf")
	local cancel = button(list, "Cancel", 80, 22, function ()
		state.swap = nil
		renderAll()
	end)
	cancel:SetPoint("TOPRIGHT", list, "TOPRIGHT", -10, -9)

	local function foot(host, text)
		local t = label(host, "GameFontHighlightSmall")
		t:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 12, 11)
		t:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -12, 11)
		t:SetText(text)
		return t
	end
	foot(list, "Shift-click an arrow to move to the top or bottom. Changes show the next time you see the character screen.")
	local shelfFoot = foot(shelf, "")

	local function area(host)
		local s = J.CreateScrollArea(host)
		s:SetPoint("TOPLEFT", host, "TOPLEFT", 8, -38)
		s:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -30, 42)
		return s
	end
	local listArea, shelfArea = area(list), area(shelf)

	local function row(host, height)
		local r = CreateFrame("Frame", nil, host)
		r:SetHeight(height)
		r.bg = r:CreateTexture(nil, "BACKGROUND")
		r.bg:SetAllPoints(r)
		r.bg:SetTexture(1, 1, 1, 0.06)
		r.name = label(r, "GameFontNormal")
		r.line = label(r, "GameFontHighlightSmall")
		r.line:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
		r.action = button(r, "", 70, 24)
		r.action:SetPoint("RIGHT", r, "RIGHT", -4, 0)
		return r
	end
	local function arrow(r, dir)
		local b = CreateFrame("Button", nil, r)
		b:SetSize(20, 18)
		local base = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
		b:SetNormalTexture(base .. "Up")
		b:SetPushedTexture(base .. "Down")
		b:SetDisabledTexture(base .. "Disabled")
		b:SetHighlightTexture(base .. "Highlight", "ADD")
		for _, t in ipairs({ b:GetNormalTexture(), b:GetPushedTexture(), b:GetDisabledTexture(), b:GetHighlightTexture() }) do t:SetTexCoord(0.2, 0.8, 0.25, 0.75) end
		b:SetScript("OnClick", function ()
			local up = dir == "Up"
			act("order", r.guid, IsShiftKeyDown() and (up and "top" or "bottom") or (up and "up" or "down"))
		end)
		return b
	end
	local listRows = J.CreatePool(function ()
		local r = row(listArea.content, 42)
		r.index = label(r, "GameFontNormal", "CENTER")
		r.index:SetWidth(20)
		r.index:SetPoint("LEFT", r, "LEFT", 4, 0)
		r.icons = label(r, "GameFontNormal")
		r.icons:SetPoint("LEFT", r, "LEFT", 28, 0)
		r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 80, -7)
		r.down = arrow(r, "Down")
		r.down:SetPoint("RIGHT", r.action, "LEFT", -6, 0)
		r.up = arrow(r, "Up")
		r.up:SetPoint("RIGHT", r.down, "LEFT", -2, 0)
		return r
	end)
	local shelfRows = J.CreatePool(function ()
		local r = row(shelfArea.content, 42)
		r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 8, -7)
		return r
	end)

	v:SetScript("OnSizeChanged", function (_, w)
		if w > 50 then list:SetWidth((w - 7) * 0.63) end
	end)

	local function byGuid(guid)
		for _, c in ipairs(state.roster or {}) do if c.guid == guid then return c end end
	end

	-- Only what touches the character being played ends the session, so only that asks first.
	local function maybe(c, text, accept, run)
		if c.me then confirm(text .. LOGOUT, accept, run) else run() end
	end

	function v.Render()
		listRows:Reset()
		shelfRows:Reset()
		local roster = state.roster or {}
		local swap = state.swap and byGuid(state.swap)
		if swap and not swap.shelf then swap, state.swap = nil, nil end
		local listed, shelved = {}, {}
		for _, c in ipairs(roster) do table.insert(c.shelf and shelved or listed, c) end
		local max = num(S("maxActive"))
		local offered = on("shelf")
		local full = max > 0 and #listed >= max

		listHead:SetText(swap and ("Swap " .. colored(swap.name, swap.class) .. " with:") or "Character Screen")
		listCount:SetText((state.roster and max > 0) and (#listed .. " of " .. max) or "")
		setShown(listCount, not swap)
		setShown(cancel, swap and true or false)
		local width = listArea.content:GetWidth()
		for i, c in ipairs(listed) do
			local r = listRows:Get()
			r.guid = c.guid
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", listArea.content, "TOPLEFT", 0, -(i - 1) * 44)
			r:SetWidth(width)
			r.index:SetText(i)
			r.icons:SetText(portrait(c, 22))
			r.name:SetText(colored(c.name, c.class) .. (c.me and " |cffffffff(you)|r" or ""))
			r.line:SetText(characterLine(c))
			J.SetEnabled(r.up, i > 1)
			J.SetEnabled(r.down, i < #listed)
			setShown(r.up, not swap)
			setShown(r.down, not swap)
			r.action:SetText(swap and "Swap" or "Shelve")
			J.SetEnabled(r.action, offered and #listed > 0 and (swap ~= nil or #listed > 1))
			r.action:SetScript("OnClick", function ()
				if swap then
					maybe(c, "Swap " .. c.name .. " with " .. swap.name .. "?", "Swap", function ()
						state.swap = nil
						act("swap", swap.guid, c.guid)
					end)
				else
					maybe(c, "Put " .. c.name .. " on the shelf?", "Shelve", function () act("shelve", c.guid) end)
				end
			end)
		end
		listArea:SetContentHeight(#listed * 44)

		shelfCount:SetText(state.roster and #shelved or "")
		width = shelfArea.content:GetWidth()
		for i, c in ipairs(shelved) do
			local r = shelfRows:Get()
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", shelfArea.content, "TOPLEFT", 0, -(i - 1) * 44)
			r:SetWidth(width)
			r.name:SetText(colored(c.name, c.class))
			r.line:SetText("Level " .. c.level .. " " .. className(c.class))
			r.action:SetText(full and "Swap" or "Take")
			J.SetEnabled(r.action, offered)
			r.action:SetScript("OnClick", function ()
				if full then
					state.swap = c.guid
					renderAll()
				else
					act("take", c.guid)
				end
			end)
		end
		shelfArea:SetContentHeight(#shelved * 44)
		if not state.roster then shelfFoot:SetText("Loading...")
		elseif not offered then shelfFoot:SetText("The shelf is not offered now.")
		elseif full then shelfFoot:SetText("Shelved characters are stored, not deleted. Your list is full, so pick a character to swap with.")
		else shelfFoot:SetText("Shelved characters are stored, not deleted.") end
	end
end

-----------------------------------------
-- Talent Sets

local function pointsText(set) return table.concat(set.points, "/") end

local function specTip()
	local second = GetActiveTalentGroup and GetActiveTalentGroup() == 2
	tipLines("Active talents: " .. (second and "secondary" or "primary"),
		"Sets are saved from, compared with, and loaded into the talents you are using right now.",
		"To save or load the other talents, activate them first (your Talents window, Activate These Talents).")
end

local function treeArt(host, background)
	-- A talent tree's picture is four pieces; the top left holds most of it.
	local t = host:CreateTexture(nil, "BORDER")
	t:SetPoint("TOPLEFT", host, "TOPLEFT", 4, -4)
	t:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -4, 4)
	if background then t:SetTexture("Interface\\TalentFrame\\" .. background .. "-TopLeft") end
	return t
end

local function buildTalents(v)
	local list = card(v)
	list:SetPoint("TOPLEFT", v, "TOPLEFT", 0, 0)
	list:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", 0, 0)
	list:SetWidth(208)
	local head = label(list, "GameFontNormalLarge")
	head:SetPoint("TOPLEFT", list, "TOPLEFT", 12, -12)
	head:SetText("My Sets")
	local count = label(list, "GameFontHighlight", "RIGHT")
	count:SetPoint("TOPRIGHT", list, "TOPRIGHT", -12, -14)

	local save = button(list, "Save Current as New Set", 186, 28, function ()
		askText("Name the new set:", SAVE or "Save", "", 24, function (text)
			local name = clean(text)
			if name ~= "" then act("setsave", name) end
		end)
	end, function () tipLines("Save Current as New Set", "Saves the talents you are using right now, their glyphs, and your action bars.") end)
	save:SetPoint("BOTTOM", list, "BOTTOM", 0, 10)

	local spec = CreateFrame("Frame", nil, list)
	spec:SetHeight(20)
	spec:SetPoint("BOTTOMLEFT", list, "BOTTOMLEFT", 10, 42)
	spec:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -10, 42)
	spec:EnableMouse(true)
	local specText = label(spec, "GameFontHighlightSmall", "CENTER")
	specText:SetAllPoints(spec)
	specText:SetJustifyV("MIDDLE")
	J.SetTooltip(spec, specTip)

	local area = J.CreateScrollArea(list)
	area:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -38)
	area:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -30, 66)
	local rows = J.CreatePool(function ()
		local r = CreateFrame("Button", nil, area.content)
		r:SetHeight(42)
		r.bg = r:CreateTexture(nil, "BACKGROUND")
		r.bg:SetAllPoints(r)
		r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		r.icon = icon(r, ICON .. "INV_Misc_Book_11", 32)
		r.icon:SetPoint("LEFT", r, "LEFT", 5, 0)
		r.name = label(r, "GameFontNormal")
		r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 7, 0)
		r.name:SetPoint("RIGHT", r, "RIGHT", -2, 0)
		r.name:SetHeight(14)
		r.line = label(r, "GameFontHighlightSmall")
		r.line:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
		r:SetScript("OnClick", function (self)
			state.setId = self.id
			renderAll()
		end)
		return r
	end)

	local right = card(v)
	right:SetPoint("TOPLEFT", list, "TOPRIGHT", 7, 0)
	right:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
	local empty = label(right, "GameFontHighlight", "CENTER")
	empty:SetPoint("LEFT", right, "LEFT", 40, 0)
	empty:SetPoint("RIGHT", right, "RIGHT", -40, 0)
	local page = CreateFrame("Frame", nil, right)
	page:SetAllPoints(right)
	local name = label(page, "GameFontNormalLarge")
	name:SetPoint("TOPLEFT", page, "TOPLEFT", 14, -13)
	local points = label(page, "GameFontHighlight")
	points:SetPoint("LEFT", name, "RIGHT", 10, 0)
	local detailsButton = button(page, "Details", 90, 24, function ()
		state.showDetails = not state.showDetails
		if state.showDetails then loadDetails(state.setId) end
		renderAll()
	end, function () tipLines(state.showDetails and "Summary" or "Details", state.showDetails and "Back to this set's summary." or "Shows every talent and glyph in this set.") end)
	detailsButton:SetPoint("TOPRIGHT", page, "TOPRIGHT", -10, -9)

	-- The three trees: the summary's cards and the details' talents share them.
	local trees = {}
	for i = 1, 3 do
		local c = card(page)
		c.tree = treeArt(c)
		c.dark = shade(c, "VERTICAL", 0.85, 0.1)
		c.icon = icon(c, nil, 42)
		c.icon:SetPoint("CENTER", c, "CENTER", 0, -10)
		c.big = label(c, "GameFontHighlightLarge", "CENTER")
		c.big:SetPoint("TOP", c.icon, "BOTTOM", 0, -6)
		c.name = label(c, "GameFontNormal", "CENTER")
		c.talents = J.CreatePool(function ()
			local t = CreateFrame("Frame", nil, c)
			t:SetSize(24, 24)
			t:EnableMouse(true)
			t.icon = icon(t, nil, 24)
			t.icon:SetAllPoints(t)
			t.rank = label(t, "GameFontNormalSmall", "CENTER")
			t.rank:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 5, -4)
			J.SetTooltip(t, function (tooltip, self)
				tooltip:SetHyperlink("talent:" .. self.id .. ":" .. (math.max(1, self.has) - 1))
				tooltip:AddLine(self.has > 0 and ("In this set: " .. self.has .. " of " .. self.max) or "Not in this set", 0.3, 1, 0.3)
			end)
			return t
		end)
		trees[i] = c
	end

	local glyphs = {}
	for major = 1, 0, -1 do
		local g = label(page, "GameFontHighlightSmall")
		g:SetSpacing(2)
		glyphs[major] = g
	end

	local note = label(page, "GameFontHighlightSmall")
	note:SetTextColor(0.78, 0.78, 0.78)

	local function current() return setById(state.setId) end
	local load = button(page, "Load This Set", 150, 28, function ()
		local set = current()
		if not set then return end
		local cost = costText(S("loadCost"))
		confirm("Load |cffffd200" .. set.name .. "|r?" .. (cost ~= "" and ("\n\nCost: " .. cost) or "") .. "\n\nYour current talents, glyphs, and action bars are replaced by the set's.", "Load", function () act("setload", set.id) end)
	end, specTip)
	local over = button(page, "Overwrite", 95, 28, function ()
		local set = current()
		if set then confirm("Replace |cffffd200" .. set.name .. "|r with the talents you are using right now?", "Overwrite", function () act("setover", set.id) end) end
	end, specTip)
	local rename = button(page, "Rename", 85, 28, function ()
		local set = current()
		if not set then return end
		askText("New name for this set:", ACCEPT, set.name, 24, function (text)
			local newName = clean(text)
			if newName ~= "" then act("setname", set.id, newName) end
		end)
	end)
	local delete = button(page, "Delete", 80, 28, function ()
		local set = current()
		if set then confirm("Delete |cffffd200" .. set.name .. "|r?", "Delete", function () act("setdel", set.id) end) end
	end)
	load:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 11, 11)
	over:SetPoint("LEFT", load, "RIGHT", 6, 0)
	rename:SetPoint("LEFT", over, "RIGHT", 6, 0)
	delete:SetPoint("LEFT", rename, "RIGHT", 6, 0)
	note:SetPoint("BOTTOMLEFT", load, "TOPLEFT", 3, 8)
	note:SetPoint("RIGHT", page, "RIGHT", -12, 0)
	note:SetText("Also saves your action bars. Loading a set empties your rage, energy, or mana and removes your own buffs.")

	-- Talent.dbc id to its place, read from the client's own links once (they carry the id; GetTalentInfo does not).
	local layoutOf
	local function talentLayout()
		if layoutOf and #layoutOf[1] > 0 then return layoutOf end
		layoutOf = { {}, {}, {} }
		for tab = 1, 3 do
			for i = 1, (GetNumTalents(tab) or 0) do
				local link = GetTalentLink(tab, i)
				local id = link and tonumber(link:match("talent:(%d+)"))
				local _, path, tier, column, _, max = GetTalentInfo(tab, i)
				if id then table.insert(layoutOf[tab], { id = id, icon = path, tier = tier, column = column, max = max }) end
			end
		end
		return layoutOf
	end

	local function glyphLines(title, spells)
		local out = { "|cffffd200" .. title .. "|r" }
		for _, spell in ipairs(spells) do
			local spellName = GetSpellInfo(spell)
			table.insert(out, spellName or ("Glyph " .. spell))
		end
		if #spells == 0 then table.insert(out, "|cff9d9d9dNone|r") end
		return table.concat(out, "\n")
	end

	function v.Render()
		local sets, max = state.sets, num(S("maxSets"))
		local offered = on("talents")
		specText:SetText("|cffffd200Active:|r " .. ((GetActiveTalentGroup and GetActiveTalentGroup() == 2) and "secondary" or "primary") .. " talents  |cff6aa8ff(?)|r")
		count:SetText(sets and max > 0 and (#sets .. " of " .. max) or "")
		J.SetEnabled(save, offered and sets ~= nil and #sets < max)
		rows:Reset()
		for i, set in ipairs(sets or {}) do
			local r = rows:Get()
			r.id = set.id
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", area.content, "TOPLEFT", 0, -(i - 1) * 44)
			r:SetWidth(area.content:GetWidth())
			if set.id == state.setId then r.bg:SetTexture(0.47, 0.31, 0.04, 0.75) else r.bg:SetTexture(1, 1, 1, 0.06) end
			local best = 1
			for tab = 2, 3 do if set.points[tab] > set.points[best] then best = tab end end
			local _, path = GetTalentTabInfo(best)
			r.icon:SetTexture(path or (ICON .. "INV_Misc_Book_11"))
			r.name:SetText(set.name)
			r.line:SetText(pointsText(set) .. (set.active and "  |cff4cff4cActive|r" or ""))
		end
		area:SetContentHeight(#(sets or {}) * 44)

		local set = current()
		setShown(page, set ~= nil)
		setShown(empty, set == nil)
		if not set then
			empty:SetText(not sets and "Loading..." or not offered and "Talent sets are not offered now." or "You have no saved sets yet. Save the talents, glyphs, and action bars you are using now as your first one.")
			return
		end
		loadDetails(set.id)
		local details = state.details[set.id]
		local full = state.showDetails
		name:SetText(set.name)
		points:SetText(pointsText(set) .. (set.active and "   |cff4cff4cActive|r" or ""))
		detailsButton:SetText(full and "Summary" or "Details")

		local w, h = right:GetWidth(), right:GetHeight()
		local top, bottom = 42, 64
		local glyphHeight = 60
		local treeHeight = full and (h - top - 46 - glyphHeight - 6) or math.min(210, h - top - bottom - glyphHeight - 14)
		if full then note:Hide() else note:Show() end
		local tw = (w - 20 - 12) / 3
		local places = full and talentLayout()
		for tab = 1, 3 do
			local c = trees[tab]
			local tabName, path, _, background = GetTalentTabInfo(tab)
			c:ClearAllPoints()
			c:SetSize(tw, treeHeight)
			c:SetPoint("TOPLEFT", page, "TOPLEFT", 10 + (tab - 1) * (tw + 6), -top)
			c.tree:SetTexture(background and ("Interface\\TalentFrame\\" .. background .. "-TopLeft") or nil)
			c.icon:SetTexture(path)
			c.big:SetText(set.points[tab])
			setShown(c.icon, not full)
			setShown(c.big, not full)
			c.name:ClearAllPoints()
			if full then
				c.name:SetPoint("TOP", c, "TOP", 0, -8)
				c.name:SetText((tabName or "") .. " |cffffffff" .. set.points[tab] .. "|r")
				c.dark:SetGradientAlpha("VERTICAL", 0, 0, 0, 0.6, 0, 0, 0, 0.6)
			else
				c.name:SetPoint("BOTTOM", c, "BOTTOM", 0, 10)
				c.name:SetText(tabName or "")
				c.dark:SetGradientAlpha("VERTICAL", 0, 0, 0, 0.85, 0, 0, 0, 0.1)
			end
			c.talents:Reset()
			if full then
				-- Eleven rows of four, as the talent window has them.
				local rowStep = (treeHeight - 32) / 11
				local size = math.max(16, math.min(26, rowStep - 4))
				local columnStep = (tw - 16) / 4
				for _, place in ipairs(places[tab]) do
					local t = c.talents:Get()
					t.id, t.max, t.has = place.id, place.max, details and details.ranks[place.id] or 0
					t:ClearAllPoints()
					t:SetSize(size, size)
					t:SetPoint("CENTER", c, "TOPLEFT", 8 + (place.column - 0.5) * columnStep, -(26 + (place.tier - 0.5) * rowStep))
					t.icon:SetTexture(place.icon)
					t.icon:SetDesaturated(t.has == 0)
					t:SetAlpha(t.has == 0 and 0.45 or 1)
					t.rank:SetText(t.has > 0 and ((t.has >= t.max and "|cffffd200" or "|cff4cff4c") .. t.has .. "|r") or "")
				end
			end
		end
		for major = 0, 1 do
			local g = glyphs[major]
			g:ClearAllPoints()
			g:SetPoint("TOPLEFT", page, "TOPLEFT", major == 1 and 14 or (w / 2 + 4), -(top + treeHeight + 8))
			g:SetWidth(w / 2 - 20)
			g:SetText(details and details.ready and glyphLines(major == 1 and "Major Glyphs" or "Minor Glyphs", details.glyphs[major]) or (major == 1 and "Loading..." or ""))
		end
		J.SetEnabled(load, offered)
		J.SetEnabled(over, offered)
		J.SetEnabled(rename, offered)
		J.SetEnabled(delete, offered)
	end
	v:SetScript("OnSizeChanged", function () if state.view == "talents" and panel then v.Render() end end)
end

-----------------------------------------
-- Autonomous Alts: a preview. No button here does anything.

local function buildAlts(v)
	local mine = card(v, SCREEN .. "TempestKeep", { 0, 0.6, SCREEN_TOP, SCREEN_BOTTOM })
	shade(mine, "VERTICAL", 0.9, 0.75)
	mine:SetPoint("TOPLEFT", v, "TOPLEFT", 0, 0)
	local realm = card(v)
	realm:SetPoint("TOPLEFT", mine, "TOPRIGHT", 7, 0)
	realm:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 137)
	mine:SetPoint("BOTTOM", v, "BOTTOM", 0, 137)
	local party = card(v)
	party:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", 0, 0)
	party:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
	party:SetHeight(130)
	v:SetScript("OnSizeChanged", function (_, w) if w > 50 then mine:SetWidth((w - 7) * 0.62) end end)

	local function head(host, text)
		local t = label(host, "GameFontNormalLarge")
		t:SetPoint("TOPLEFT", host, "TOPLEFT", 12, -12)
		t:SetText(text)
		local n = label(host, "GameFontHighlightSmall", "RIGHT")
		n:SetPoint("TOPRIGHT", host, "TOPRIGHT", -12, -15)
		return n
	end
	local mineCount, realmCount = head(mine, "My Alts"), head(realm, "On This Realm")
	head(party, "Alt Parties")
	local mineArea = J.CreateScrollArea(mine)
	mineArea:SetPoint("TOPLEFT", mine, "TOPLEFT", 8, -38)
	mineArea:SetPoint("BOTTOMRIGHT", mine, "BOTTOMRIGHT", -30, 30)
	local line = label(mine, "GameFontHighlightSmall")
	line:SetPoint("BOTTOMLEFT", mine, "BOTTOMLEFT", 12, 11)
	line:SetText("An alt that is on plays by itself while you play someone else.")
	local realmArea = J.CreateScrollArea(realm)
	realmArea:SetPoint("TOPLEFT", realm, "TOPLEFT", 8, -38)
	realmArea:SetPoint("BOTTOMRIGHT", realm, "BOTTOMRIGHT", -30, 10)
	local rows = J.CreatePool(function ()
		local r = CreateFrame("Frame", nil, mineArea.content)
		r:SetHeight(34)
		r.bg = r:CreateTexture(nil, "BACKGROUND")
		r.bg:SetAllPoints(r)
		r.bg:SetTexture(1, 1, 1, 0.06)
		r.name = label(r, "GameFontNormal")
		r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 8, -4)
		r.line = label(r, "GameFontHighlightSmall")
		r.line:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -1)
		r.status = button(r, "Status", 66, 22)
		r.status:SetPoint("RIGHT", r, "RIGHT", -4, 0)
		r.turn = button(r, "", 76, 22)
		r.turn:SetPoint("RIGHT", r.status, "LEFT", -4, 0)
		return r
	end)
	local realmRows = J.CreatePool(function ()
		local r = CreateFrame("Frame", nil, realmArea.content)
		r:SetHeight(20)
		r.name = label(r, "GameFontHighlight")
		r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
		r.line = label(r, "GameFontHighlightSmall", "RIGHT")
		r.line:SetPoint("RIGHT", r, "RIGHT", -6, 0)
		return r
	end)
	local slots = {}
	for i = 1, 5 do
		local s = button(party, "+", 44, 44)
		s:SetPoint("TOPLEFT", party, "TOPLEFT", 14 + (i - 1) * 52, -42)
		slots[i] = s
	end
	local partyLine = label(party, "GameFontHighlightSmall")
	partyLine:SetPoint("BOTTOMLEFT", party, "BOTTOMLEFT", 14, 14)
	partyLine:SetText("Click an empty slot to add an alt.")
	button(party, "Create Party", 110, 24):SetPoint("TOPRIGHT", party, "TOPRIGHT", -12, -10)
	button(party, "Join and Lead", 110, 24):SetPoint("TOPRIGHT", party, "TOPRIGHT", -12, -44)
	button(party, "Disband", 110, 24):SetPoint("TOPRIGHT", party, "TOPRIGHT", -12, -72)

	-- The notice covers the view and takes the clicks until it is closed.
	local cover = CreateFrame("Frame", nil, v)
	cover:SetAllPoints(v)
	cover:SetFrameLevel(v:GetFrameLevel() + 30)
	cover:EnableMouse(true)
	cover:EnableMouseWheel(true)
	cover:SetScript("OnMouseWheel", function () end)
	local dim = cover:CreateTexture(nil, "BACKGROUND")
	dim:SetAllPoints(cover)
	dim:SetTexture(0, 0, 0, 0.65)
	local box = CreateFrame("Frame", nil, cover)
	box:SetSize(380, 150)
	box:SetPoint("CENTER", cover, "CENTER", 0, 20)
	box:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
	local boxTitle = label(box, "GameFontNormalLarge", "CENTER")
	boxTitle:SetPoint("TOP", box, "TOP", 0, -24)
	boxTitle:SetText("Work in Progress")
	local boxText = label(box, "GameFontHighlight", "CENTER")
	boxText:SetPoint("TOP", boxTitle, "BOTTOM", 0, -10)
	boxText:SetWidth(320)
	boxText:SetText("This page is still being built. You can look around, but its buttons do nothing yet.")
	button(box, OKAY or "Okay", 110, 24, function () cover:Hide() end):SetPoint("BOTTOM", box, "BOTTOM", 0, 20)
	v.cover = cover

	function v.Render()
		rows:Reset()
		realmRows:Reset()
		local count, shown = 0, 0
		for _, c in ipairs(state.roster or {}) do
			if not c.me and not c.shelf then
				local r = rows:Get()
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", mineArea.content, "TOPLEFT", 0, -shown * 36)
				r:SetWidth(mineArea.content:GetWidth())
				r.name:SetText(colored(c.name, c.class))
				r.line:SetText("Level " .. c.level .. " " .. className(c.class) .. "   " .. (c.auto and "|cff4cff4cOn|r" or "|cff9d9d9dOff|r"))
				r.turn:SetText(c.auto and "Turn Off" or "Turn On")
				shown = shown + 1
				if c.auto then count = count + 1 end
			end
		end
		mineArea:SetContentHeight(shown * 36)
		mineCount:SetText(state.roster and (count .. " on") or "")
		local inWorld = 0
		for i, c in ipairs(state.realm or {}) do
			local r = realmRows:Get()
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", realmArea.content, "TOPLEFT", 0, -(i - 1) * 20)
			r:SetWidth(realmArea.content:GetWidth())
			r.name:SetText(colored(c.name, c.class))
			r.line:SetText(c.level .. " " .. className(c.class))
			r:SetAlpha(c.inWorld and 1 or 0.5)
			if c.inWorld then inWorld = inWorld + 1 end
		end
		realmArea:SetContentHeight(#(state.realm or {}) * 20)
		realmCount:SetText(state.realm and (#state.realm .. " on, " .. inWorld .. " in the world") or "")
	end
end

-----------------------------------------
-- the page

local BUILD = { identity = buildIdentity, characters = buildCharacters, talents = buildTalents, alts = buildAlts }

local function build(p)
	panel = p
	local body = CreateFrame("Frame", nil, p)
	body:SetAllPoints(p)
	local status = label(p, "GameFontHighlight", "CENTER")
	status:SetPoint("CENTER", p, "CENTER", 0, 0)
	status:SetWidth(420)
	local rail = buildRail(body)

	local tabs, views = {}, {}
	local host = CreateFrame("Frame", nil, body)
	host:SetPoint("TOPLEFT", rail, "TOPRIGHT", 7, -51)
	host:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -2, 2)
	for i, spec in ipairs(VIEWS) do
		local b = CreateFrame("Button", nil, body)
		b:SetHeight(44)
		b:SetBackdrop({ bgFile = WHITE, edgeFile = BORDER, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		b:SetBackdropBorderColor(0.75, 0.62, 0.35, 1)
		local t = icon(b, spec.icon, 28)
		t:SetPoint("LEFT", b, "LEFT", 8, 0)
		b.text = label(b, "GameFontNormal")
		b.text:SetPoint("LEFT", t, "RIGHT", 7, 0)
		b.text:SetText(spec.text)
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		b:SetScript("OnClick", function ()
			PlaySound("igCharacterInfoTab")
			showView(spec.key)
		end)
		tabs[i] = b
	end
	host:SetScript("OnSizeChanged", function (_, w)
		if w < 50 then return end
		local tw = (w - 18) / 4
		for i, b in ipairs(tabs) do
			b:ClearAllPoints()
			b:SetWidth(tw)
			b:SetPoint("BOTTOMLEFT", host, "TOPLEFT", (i - 1) * (tw + 6), 5)
		end
	end)

	renderAll = function ()
		if not p:IsVisible() then return end
		if not J.serverReady or state.failed or state.available ~= true then
			body:Hide()
			if not J.serverReady then status:SetText(J.noServer and "The journal's server part isn't answering." or "Loading...")
			elseif state.failed then status:SetText("Character services couldn't be loaded. Try again in a moment.")
			elseif state.available == false then status:SetText("Character services are closed right now.")
			else status:SetText("Loading...") end
			status:Show()
			return
		end
		status:Hide()
		body:Show()
		rail.Render()
		for i, spec in ipairs(VIEWS) do
			local selected = spec.key == state.view
			if selected then tabs[i]:SetBackdropColor(0.47, 0.31, 0.04, 0.8) else tabs[i]:SetBackdropColor(0, 0, 0, 0.6) end
			tabs[i].text:SetFontObject(selected and GameFontHighlight or GameFontNormal)
		end
		local v = views[state.view]
		if v then v.Render() end
	end

	showView = function (key)
		state.view = key
		state.swap = nil
		if not views[key] then
			local v = CreateFrame("Frame", nil, host)
			v:SetAllPoints(host)
			BUILD[key](v)
			views[key] = v
			local resized = v:GetScript("OnSizeChanged")
			if resized then resized(v, v:GetWidth(), v:GetHeight()) end
		end
		for k, v in pairs(views) do setShown(v, k == key) end
		if key == "alts" then views.alts.cover:Show() end
		renderAll()
		if J.serverReady then loadView() end
	end

	local elapsed = 0
	body:SetScript("OnUpdate", function (_, dt)
		elapsed = elapsed + dt
		if elapsed < 0.25 then return end
		elapsed = 0
		rail.Tick()
	end)

	p.Open = function ()
		if J.serverReady then loadState() end
		rail.ShowModel()
		showView(state.view)
	end

	-- What the state depends on, while the page is open.
	local watch = CreateFrame("Frame", nil, p)
	for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "ZONE_CHANGED_NEW_AREA", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE" }) do watch:RegisterEvent(event) end
	watch:SetScript("OnEvent", function (_, event)
		if not p:IsVisible() or not J.serverReady then return end
		J.Debounce("tofu-services-state", 0.7, function ()
			if not p:IsVisible() then return end
			loadState()
			if state.view == "talents" then loadSets() end
			if event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then rail.ShowModel() end
		end)
	end)

	J.On("READY", function () if p:IsVisible() then p.Open() end end)
	J.On("NO_SERVER", function () if p:IsVisible() then renderAll() end end)
end

Journal.TofuTab("services", {
	enabled = true,
	icon = ICON .. "INV_Misc_Book_09",
	build = build,
	onShow = function (p) if p.Open then p.Open() end end,
	onHide = function () state.swap = nil end,
})
