-- Tofu Worldview fork: Inspect for enemy players. The right-click menu of a player's portrait has the game's own Inspect also when the player can be attacked, and it opens the game's own inspect window with its Character, PvP, and Talents tabs. GearScore and the average item level stand in that window too.
--
-- Three things hide it in the original game, and each has its own answer:
--   the menu       UnitPopup.lua leaves Inspect out for whoever you can attack: the line below puts it back
--   the client     CanInspect and NotifyInspect refuse such a player: the launcher changes two jumps in Wow.exe (tofu-patcher, step 6e)
--   the server     answers nothing for one: InspectEnemies in src/JournalTofuStats.cpp answers as it does for a friend

local J = Journal

-- The menu's line is a button of our own on the game's menu. Adding it with UIDropDownMenu_AddButton, or changing UnitPopupShown, would taint the menu, and Set Focus is protected.
local line, placed
local function getLine()
	if line then return line end
	line = CreateFrame("Button", nil, DropDownList1)
	line:SetHeight(UIDROPDOWNMENU_BUTTON_HEIGHT)
	line:SetFrameLevel(DropDownList1:GetFrameLevel() + 2)
	local fs = line:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmallLeft")
	fs:SetPoint("LEFT", line, "LEFT", 0, 0)
	fs:SetText(INSPECT)
	line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	line:SetScript("OnEnter", function (self) UIDropDownMenu_StopCounting(self:GetParent()) CloseDropDownMenus(2) end)
	line:SetScript("OnLeave", function (self) UIDropDownMenu_StartCounting(self:GetParent()) end)
	line:SetScript("OnClick", function (self)
		PlaySound("UChatScrollButton")
		CloseDropDownMenus()
		InspectUnit(self.unit)
	end)
	line:Hide()
	return line
end

-- Whether a menu is a player's that would have Inspect, were the player not an enemy.
local function wants(which, unit)
	if not unit or not UnitIsPlayer(unit) or not UnitCanAttack("player", unit) then return false end
	for _, value in ipairs(UnitPopupMenus[which] or {}) do if value == "INSPECT" then return true end end
	return false
end

if DropDownList1 and UnitPopup_ShowMenu then
	hooksecurefunc("UnitPopup_ShowMenu", function (_, which, unit)
		if UIDROPDOWNMENU_MENU_LEVEL ~= 1 or not wants(which, unit) then return end
		local count = DropDownList1.numButtons or 0
		if count < 2 then return end
		-- After Whisper, where the game has it, else first.
		local at = 2
		for i = 1, count do
			local value = _G["DropDownList1Button" .. i].value
			if value == "WHISPER" or (value == "SET_FOCUS" and at == 2) then at = i + 1 end
		end
		local height = UIDROPDOWNMENU_BUTTON_HEIGHT
		local x = select(4, _G["DropDownList1Button1"]:GetPoint(1)) or 15
		for i = at, count do
			local b = _G["DropDownList1Button" .. i]
			local point, relative, relativePoint, bx, by = b:GetPoint(1)
			b:SetPoint(point, relative, relativePoint, bx, by - height)
		end
		local b = getLine()
		b.unit = unit
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", DropDownList1, "TOPLEFT", x, -(at - 1) * height - UIDROPDOWNMENU_BORDER_HEIGHT)
		b:SetPoint("RIGHT", DropDownList1, "RIGHT", -10, 0)
		b:Show()
		DropDownList1:SetHeight(DropDownList1:GetHeight() + height)
		placed = true
	end)
	-- Any other menu on the same list doesn't have it.
	hooksecurefunc("UIDropDownMenu_Initialize", function ()
		if UIDROPDOWNMENU_MENU_LEVEL ~= 1 then return end
		if line and not placed then line:Hide() end
		placed = nil
	end)
end

-----------------------------------------
-- GearScore in the inspect window, which the game loads at the first Inspect

local corner
local function addCorner()
	if corner or not InspectPaperDollFrame or not InspectModelFrame then return end
	corner = J.CreateGearScoreCorner(InspectPaperDollFrame, InspectModelFrame, 34, function () return InspectFrame.unit end)
	corner:RegisterEvent("UNIT_INVENTORY_CHANGED")
	corner:SetScript("OnEvent", function (self, _, who) if who == InspectFrame.unit then self:Update() end end)
	hooksecurefunc("InspectFrame_UnitChanged", function () corner:Update() end)
end
local watch = CreateFrame("Frame")
watch:RegisterEvent("ADDON_LOADED")
watch:SetScript("OnEvent", function (_, _, name) if name == "Blizzard_InspectUI" then addCorner() end end)
addCorner()
