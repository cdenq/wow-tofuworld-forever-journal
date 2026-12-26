-- Tofu Worldview fork: GearScore and the average item level, in the character window, on the Character Stats page, in the inspect window (TofuInspect.lua), and in the tooltips of players and items. It takes the place of the addon GearScoreLite 3x04 by Mirrikat45 and gives the same scores: the numbers in SLOT and FORMULA are that addon's.
--
-- The score of an item comes from its item level, quality, and slot, a little less when it could be enchanted and isn't. The average item level is of what is worn, without shirt and tabard, and counts an heirloom at its real item level.

local J = Journal

-- What each slot weighs, and whether a missing enchant costs score.
local SLOT = {
	INVTYPE_RELIC = { 0.3164 }, INVTYPE_TRINKET = { 0.5625 }, INVTYPE_2HWEAPON = { 2, true }, INVTYPE_WEAPONMAINHAND = { 1, true }, INVTYPE_WEAPONOFFHAND = { 1, true }, INVTYPE_RANGED = { 0.3164, true }, INVTYPE_THROWN = { 0.3164 }, INVTYPE_RANGEDRIGHT = { 0.3164 }, INVTYPE_SHIELD = { 1, true }, INVTYPE_WEAPON = { 1, true }, INVTYPE_HOLDABLE = { 1 },
	INVTYPE_HEAD = { 1, true }, INVTYPE_NECK = { 0.5625 }, INVTYPE_SHOULDER = { 0.75, true }, INVTYPE_CHEST = { 1, true }, INVTYPE_ROBE = { 1, true }, INVTYPE_WAIST = { 0.75 }, INVTYPE_LEGS = { 1, true }, INVTYPE_FEET = { 0.75, true }, INVTYPE_WRIST = { 0.5625, true }, INVTYPE_HAND = { 0.75, true }, INVTYPE_FINGER = { 0.5625 }, INVTYPE_CLOAK = { 0.5625, true }, INVTYPE_BODY = { 0 },
}
-- By quality (2 uncommon, 3 rare, 4 epic), above item level 120 and up to it: (item level - a) / b.
local FORMULA_HIGH = { [4] = { 91.45, 0.65 }, [3] = { 81.375, 0.8125 }, [2] = { 73, 1 } }
local FORMULA_LOW = { [4] = { 26, 1.2 }, [3] = { 0.75, 1.8 }, [2] = { 8, 2 } }
local SCALE = 1.8618
-- A hunter's ranged weapon counts for more and its melee weapons for less.
local HUNTER_RANGED, HUNTER_MELEE = 5.3224, 0.3164

-- One item's score, or nil for one that has none, then its real item level and its slot. Nothing at all while the client doesn't know the item.
local function itemScore(link)
	local name, full, quality, level, _, _, _, _, where = GetItemInfo(link)
	if not name then return nil end
	local slot = SLOT[where]
	local real, factor = level, 1
	if quality == 5 then
		quality, factor = 4, 1.3
	elseif quality == 0 or quality == 1 then
		quality, factor = 2, 0.005
	elseif quality == 7 then
		quality, level = 3, 187.05
	end
	local f = (level > 120 and FORMULA_HIGH or FORMULA_LOW)[quality]
	if not slot or not f then return nil, real, where end
	local score = math.max(0, math.floor((level - f[1]) / f[2] * slot[1] * SCALE * factor))
	if slot[2] and (full or link):match("item:%d+:(%-?%d+)") == "0" then
		score = math.floor(score * (1 + math.floor(-2 * slot[1] * 100) / 100 / 100))
	end
	return score, real, where
end

-- A unit's GearScore, its average item level, and whether every item it wears is known to the client yet. Another player's gear is only there after NotifyInspect.
function J.GearScore(unit)
	local links = {}
	for slot = 1, 18 do if slot ~= 4 then links[slot] = GetInventoryItemLink(unit, slot) end end
	local _, class = UnitClass(unit)
	local hunter = class == "HUNTER"
	local score, levels, count, known = 0, 0, 0, true
	local grip = 1 -- two-handers in one hand each count half
	for _, slot in ipairs({ 16, 17 }) do
		if links[17] and links[slot] and select(9, GetItemInfo(links[slot])) == "INVTYPE_2HWEAPON" then grip = 0.5 end
	end
	for slot = 1, 18 do
		local link = links[slot]
		local points, level
		if link then points, level = itemScore(link) end
		if level then
			points = points or -1
			if hunter and (slot == 16 or slot == 17) then points = points * HUNTER_MELEE end
			if hunter and slot == 18 then points = points * HUNTER_RANGED end
			if slot == 16 or slot == 17 then points = points * grip end
			score, levels, count = score + points, levels + level, count + 1
		elseif link then
			known = false
			local id = tonumber(link:match("item:(%d+)"))
			if id then J.QueryItem(id) end
		end
	end
	return math.max(0, math.floor(score)), count > 0 and levels / count or 0, known
end

-- A score's color, the addon's: gray, white, green, blue, purple, then orange, blending from one thousand to the next.
local STEPS = {
	{ 0.55, 0.00045, 0.55, 0.00045, 0.55, 0.00045 },
	{ 1, -0.00088, 1, 0, 1, -0.001 },
	{ 0.12, -0.00012, 1, -0.0005, 0, 0.001 },
	{ 0, 0.00069, 0.5, -0.00022, 1, -0.00003 },
	{ 0.69, 0.00025, 0.28, 0.00019, 0.97, -0.00096 },
	{ 0.94, 0.00006, 0.47, -0.00047, 0, 0 },
}
function J.GearScoreColor(score)
	score = math.min(score, 5999)
	if score <= 0 then return 0.55, 0.55, 0.55 end
	local step = math.ceil(score / 1000)
	local s, over = STEPS[step], score - (step - 1) * 1000
	local function part(i) return math.max(0, math.min(1, s[i] + over * s[i + 1])) end
	return part(1), part(3), part(5)
end

local function painted(score)
	local r, g, b = J.GearScoreColor(score)
	return string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), J.Number(score))
end

-- "GearScore 5,612   Item Level 248.3", or on two lines.
function J.GearScoreText(unit, lines)
	local score, level, known = J.GearScore(unit)
	local wait = known and "" or "|cff9d9d9d...|r"
	return "|cffffd200GearScore|r " .. painted(score) .. wait .. (lines and "\n" or "   ") .. "|cffffd200Item Level|r " .. string.format("%.1f", level) .. wait
end

function J.GearScoreTooltip(tooltip)
	tooltip:SetText("GearScore and Item Level", 1, 0.82, 0)
	tooltip:AddLine("GearScore sums up everything worn by item level, quality, and slot. A missing enchant lowers it.", 1, 1, 1, 1)
	tooltip:AddLine("Item Level is the average of everything worn, without shirt and tabard.", 1, 1, 1, 1)
end

-- The two figures at the bottom left of a window's model. unit() names whose they are, or nil.
function J.CreateGearScoreCorner(parent, model, y, unit)
	local corner = CreateFrame("Frame", nil, parent)
	corner:SetFrameLevel(model:GetFrameLevel() + 3)
	corner:SetPoint("BOTTOMLEFT", model, "BOTTOMLEFT", 7, y)
	corner:SetSize(110, 26)
	corner:EnableMouse(true)
	local fs = corner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetJustifyH("LEFT")
	fs:SetPoint("BOTTOMLEFT", corner, "BOTTOMLEFT", 0, 0)
	J.SetTooltip(corner, J.GearScoreTooltip)
	function corner:Update()
		local u = unit()
		if not u or not self:IsVisible() then return end
		fs:SetText(J.GearScoreText(u, true))
		self:SetWidth(math.max(40, fs:GetStringWidth() or 40))
	end
	corner:SetScript("OnShow", corner.Update)
	J.On("ITEM_INFO", function () if corner:IsVisible() then J.Debounce("tofu-gearscore-" .. y, 0.3, function () corner:Update() end) end end)
	return corner
end

if PaperDollFrame and CharacterModelFrame then
	-- Where GearScoreLite has its own.
	local corner = J.CreateGearScoreCorner(PaperDollFrame, CharacterModelFrame, 26, function () return "player" end)
	corner:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
	corner:RegisterEvent("UNIT_INVENTORY_CHANGED")
	corner:SetScript("OnEvent", function (self, event, who) if event == "PLAYER_EQUIPMENT_CHANGED" or who == "player" then self:Update() end end)
end

-----------------------------------------
-- tooltips

local function addScore(tooltip, label, score)
	local r, g, b = J.GearScoreColor(score)
	tooltip:AddLine(label .. ": " .. J.Number(score), r, g, b)
end

GameTooltip:HookScript("OnTooltipSetUnit", function (tooltip)
	local _, unit = tooltip:GetUnit()
	-- Asking for a player's gear while a window inspects another one would empty that window.
	if not unit or not UnitIsPlayer(unit) or InCombatLockdown() or (InspectFrame and InspectFrame:IsShown() and not UnitIsUnit(unit, InspectFrame.unit or "")) then return end
	if not UnitIsUnit(unit, "player") then
		if not CanInspect(unit) then return end
		NotifyInspect(unit)
	end
	local score, level, known = J.GearScore(unit)
	if not known or score <= 0 then return end
	local r, g, b = J.GearScoreColor(score)
	tooltip:AddDoubleLine("GearScore: " .. J.Number(score), "Item Level: " .. string.format("%.1f", level), r, g, b, 1, 1, 1)
end)

local HUNTER_SLOTS = { INVTYPE_RANGEDRIGHT = HUNTER_RANGED, INVTYPE_RANGED = HUNTER_RANGED, INVTYPE_2HWEAPON = HUNTER_MELEE, INVTYPE_WEAPONMAINHAND = HUNTER_MELEE, INVTYPE_WEAPONOFFHAND = HUNTER_MELEE, INVTYPE_WEAPON = HUNTER_MELEE, INVTYPE_HOLDABLE = HUNTER_MELEE }
local function itemTooltip(tooltip)
	local _, link = tooltip:GetItem()
	if not link or not IsEquippableItem(link) then return end
	local score, _, where = itemScore(link)
	if not score then return end
	addScore(tooltip, "GearScore", score)
	local _, class = UnitClass("player")
	if class == "HUNTER" and HUNTER_SLOTS[where] then addScore(tooltip, "HunterScore", math.floor(score * HUNTER_SLOTS[where])) end
end
for _, tooltip in ipairs({ GameTooltip, ShoppingTooltip1 or false, ShoppingTooltip2 or false, ItemRefTooltip or false }) do
	if tooltip then tooltip:HookScript("OnTooltipSetItem", itemTooltip) end
end

-- While GearScoreLite is still installed it stands down, so nothing shows twice; its settings stay as they are.
J.On("LOGIN", function ()
	if not PersonalGearScore or not GearScore_GetScore then return end
	PersonalGearScore:Hide()
	if GearScore2 then GearScore2:Hide() end
	GearScore_GetScore = function () return 0, 0 end
	GearScore_HookItem = function () end
end)
