-- Tofu Worldview fork: the Achievements (Y), PvP (H), and Dungeon Finder (I) keys and micro buttons open the matching Journal tab instead of the stock window (batch dec18-journal, T7), and so does the menu bar's question mark (Help Request, with the Knowledge Base): it opens Character Services (I5). Not a tab: the Dungeon Finder tab is TofuLfd.lua, the PvP tab TofuPvp.lua, the Achievements tab TofuAchievements.lua. No server side.
--
-- Keys: override bindings (SetOverrideBinding) on whatever keys the player bound to the stock actions, pointed at hidden buttons, so the player's own key set and Bindings.xml are untouched. Micro buttons: their scripts are wrapped. The pop-up of an earned achievement opens it in the Journal too. The stock Toggle functions are never replaced, so the Stock button and every other way into the stock windows (achievement links, the minimap eye, gossip) open them as before.
--
-- Setting: JournalDB.tofuRedirect[key] = false turns one window's redirect off (account-wide; missing means on). The "Open with <key>" check box in the title bar and /jredirect change it, and both exist only while the server reveals them (Journal.StockToggle.Show = 1, sent as J.HELLO_STOCK_TOGGLE). Otherwise every redirect is on whatever was saved, so the Stock button is the way to a stock window (Chris, 2026-12-21).

local J = Journal

local WINDOWS = {
	-- top: the key opens this top tab (J.TOP_TABS) on the sub-tab last shown under it, and closes the journal when that top tab is shown (Shell S2). Without top it opens the section itself: I opens PvE on Dungeon Finder.
	achievements = { binding = "TOGGLEACHIEVEMENT", label = "Achievements", stock = "ToggleAchievementFrame", top = "achievements" },
	pvp = { binding = "TOGGLECHARACTER4", label = "PvP", stock = "TogglePVPFrame", top = "pvp" },
	lfd = { binding = "TOGGLELFGPARENT", label = "Dungeon Finder", stock = "ToggleLFDParentFrame" },
	-- section: the sub-tab it opens, when that is not the window's own key. The 3.3.5a client has no key binding for the Help window, so its key is the journal's own JOURNAL_SERVICES (Bindings.xml), which players bind themselves and which needs no override.
	help = { label = "Help Request", stock = "ToggleHelpFrame", section = "services" },
}
local ORDER = { "achievements", "pvp", "lfd", "help" }

-- Whether the server lets players turn redirects off.
local function toggleShown()
	return J.Has and J.HELLO_STOCK_TOGGLE and J.Has(J.HELLO_STOCK_TOGGLE) or false
end

local function isOn(key)
	if not toggleShown() then return true end
	local s = JournalDB and JournalDB.tofuRedirect
	return not (s and s[key] == false)
end

-- Opens the stock window; looked up at call time, so another addon's hook on it still runs.
local function openStock(key)
	local fn = _G[WINDOWS[key].stock]
	if type(fn) == "function" then fn() end
end

-- What the key and the micro button do: the Journal tab, or the Journal closes when it already shows that tab (as the stock keys toggle). A tab that is not registered falls back to the stock window.
local function openKey(key)
	if not isOn(key) then openStock(key) return end
	local top = WINDOWS[key].top
	if top and J.OpenTop then
		if J.frame:IsShown() and J.TopTabOf(J.view.section) == top then
			J.frame:Hide()
			return
		end
		if not J.OpenTop(top) then openStock(key) end
		return
	end
	local section = WINDOWS[key].section or key
	if J.frame:IsShown() and J.view.section == section then
		J.frame:Hide()
		return
	end
	if not J.OpenSection(section) then openStock(key) end
end
J.TofuRedirectOpen = openKey

-- Journal.TofuStockWindow(key): closes the journal and opens the stock window (the Stock button).
function Journal.TofuStockWindow(key)
	if not WINDOWS[key] then return false end
	J.frame:Hide()
	openStock(key)
	return true
end

-----------------------------------------
-- keys

local owner = CreateFrame("Frame", "JournalTofuRedirectOwner", UIParent)
for _, key in ipairs(ORDER) do
	local b = CreateFrame("Button", "JournalTofuRedirect_" .. key, UIParent)
	b:Hide()
	b:SetScript("OnClick", function () openKey(key) end)
end

local pendingBindings = false
local lastApplied = 0

local function applyBindings()
	if not (ClearOverrideBindings and SetOverrideBinding and GetBindingKey) then return end
	-- Override bindings cannot change in combat; done when it ends.
	if InCombatLockdown() then pendingBindings = true return end
	pendingBindings = false
	lastApplied = GetTime()
	ClearOverrideBindings(owner)
	for _, key in ipairs(ORDER) do
		if isOn(key) and WINDOWS[key].binding then
			for _, k in ipairs({ GetBindingKey(WINDOWS[key].binding) }) do
				SetOverrideBinding(owner, false, k, "CLICK JournalTofuRedirect_" .. key .. ":LeftButton")
			end
		end
	end
end

owner:RegisterEvent("UPDATE_BINDINGS")
owner:RegisterEvent("PLAYER_REGEN_ENABLED")
owner:SetScript("OnEvent", function (self, event)
	if event == "PLAYER_REGEN_ENABLED" then
		if pendingBindings then applyBindings() end
	elseif event == "UPDATE_BINDINGS" then
		-- Our own override changes fire UPDATE_BINDINGS too; only a change the player made afterwards is applied again.
		if GetTime() - lastApplied > 1 then J.Debounce("tofuRedirectBindings", 0.2, applyBindings) end
	end
end)

-----------------------------------------
-- the achievement pop-up

-- A click on an earned achievement's pop-up opens the Journal on it (Chris, 2026-12-25). The stock template's OnClick looks AchievementAlertFrame_OnClick up by name at each click, so replacing the global is enough. The stock window opens as before while the redirect is off, or when the Journal can't show the achievement.
local stockAlertClick = AchievementAlertFrame_OnClick
if type(stockAlertClick) == "function" then
	function AchievementAlertFrame_OnClick(self, ...)
		local id = self and self.id
		if id and isOn("achievements") and Journal.OpenAchievement and Journal.OpenAchievement(id) then return end
		return stockAlertClick(self, ...)
	end
end

-----------------------------------------
-- micro buttons

local function wrapClick(buttonName, key)
	local b = _G[buttonName]
	if not b then return end
	local orig = b:GetScript("OnClick")
	b:SetScript("OnClick", function (self, ...)
		if isOn(key) then openKey(key) elseif orig then orig(self, ...) end
	end)
end

-- The PvP micro button opens its window from OnMouseDown and OnMouseUp, not OnClick.
local function wrapPvp()
	local b = PVPMicroButton
	if not b then return end
	local down, up = b:GetScript("OnMouseDown"), b:GetScript("OnMouseUp")
	b:SetScript("OnMouseDown", function (self, ...)
		if not isOn("pvp") then if down then down(self, ...) end return end
		if self:IsEnabled() ~= 0 and PVPMicroButton_SetPushed then PVPMicroButton_SetPushed() end
	end)
	b:SetScript("OnMouseUp", function (self, ...)
		if not isOn("pvp") then if up then up(self, ...) end return end
		if self:IsEnabled() == 0 then return end
		self.down = nil
		if PVPMicroButton_SetNormal then PVPMicroButton_SetNormal() end
		if self:IsMouseOver() then openKey("pvp") end
	end)
end

-----------------------------------------
-- the title bar: Stock and "Open with <key>"

-- At the right end of the title bar, beside the close button (Chris, 2026-12-20): "Open with <key>" (only while the server reveals it), then Stock (Chris, 2026-12-21).
local bar = CreateFrame("Frame", nil, J.frame.chrome or J.frame)
bar:SetSize(250, 22)
bar:SetPoint("TOPRIGHT", J.frame, "TOPRIGHT", J.dragon and -30 or -36, J.dragon and -1 or -8)
bar:SetFrameLevel(J.frame:GetFrameLevel() + 40)
bar:Hide()

local stockButton = J.CreateButton(bar, "Stock", 70, 20)
stockButton:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
local openWith = J.CreateCheck(bar, "")
openWith:SetPoint("RIGHT", stockButton, "LEFT", -80, 0)

-- The window a section stands for: its own key (lfd), the key whose section it is (services), or the key whose top tab holds it (every sub-tab of Achievements and PvP).
local function windowKeyOf(section)
	if not section then return nil end
	if WINDOWS[section] and not WINDOWS[section].top then return section end
	for _, key in ipairs(ORDER) do
		if WINDOWS[key].section == section then return key end
	end
	local top = J.TopTabOf and J.TopTabOf(section)
	for _, key in ipairs(ORDER) do
		if WINDOWS[key].top and WINDOWS[key].top == top then return key end
	end
	return WINDOWS[section] and section or nil
end

local shownKey

local function keyText(key)
	local k = GetBindingKey and GetBindingKey(WINDOWS[key].binding or "JOURNAL_SERVICES")
	if k and GetBindingText then return GetBindingText(k, "KEY_") end
	return k
end

local function updateBar()
	local key = J.frame:IsShown() and windowKeyOf(J.view.section)
	if not (key and WINDOWS[key]) then
		shownKey = nil
		bar:Hide()
		return
	end
	shownKey = key
	local k = keyText(key)
	openWith.label:SetText(k and ("Open with " .. k) or "Open from the menu bar")
	openWith:ClearAllPoints()
	openWith:SetPoint("RIGHT", stockButton, "LEFT", -(math.ceil(openWith.label:GetStringWidth() or 70) + 8), 0)
	openWith:SetChecked(isOn(key))
	J.SetShown(openWith, toggleShown())
	bar:Show()
end

stockButton:SetScript("OnClick", function ()
	if shownKey then Journal.TofuStockWindow(shownKey) end
end)
stockButton:SetScript("OnEnter", function (self)
	if not shownKey then return end
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
	GameTooltip:AddLine("Stock")
	GameTooltip:AddLine("Opens the game's own " .. WINDOWS[shownKey].label .. " window.", 1, 1, 1, true)
	GameTooltip:Show()
end)
stockButton:SetScript("OnLeave", function () GameTooltip:Hide() end)

local function setOn(key, on)
	JournalDB.tofuRedirect = JournalDB.tofuRedirect or {}
	JournalDB.tofuRedirect[key] = on and true or false
	applyBindings()
	updateBar()
end

openWith:SetScript("OnClick", function (self)
	if shownKey then setOn(shownKey, self:GetChecked() and true or false) end
end)
openWith:SetScript("OnEnter", function (self)
	if not shownKey then return end
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
	GameTooltip:AddLine("Open with the key")
	GameTooltip:AddLine("Checked: the " .. WINDOWS[shownKey].label .. " key and menu bar button open this page. Unchecked: they open the game's own window. For every character on this account.", 1, 1, 1, true)
	GameTooltip:Show()
end)
openWith:SetScript("OnLeave", function () GameTooltip:Hide() end)

J.On("VIEW", updateBar)
-- The server's answer says whether the check box shows and whether saved switch-offs count.
J.On("READY", function ()
	applyBindings()
	updateBar()
end)
J.frame:HookScript("OnShow", updateBar)
J.frame:HookScript("OnHide", updateBar)

-----------------------------------------
-- setup and /jredirect

J.On("LOGIN", function ()
	JournalDB.tofuRedirect = JournalDB.tofuRedirect or {}
	wrapClick("AchievementMicroButton", "achievements")
	wrapClick("LFDMicroButton", "lfd")
	wrapClick("HelpMicroButton", "help")
	wrapPvp()
	applyBindings()
end)

local function status()
	local parts = {}
	for _, key in ipairs(ORDER) do
		table.insert(parts, key .. " " .. (isOn(key) and "on" or "off"))
	end
	J.Print("the keys and menu bar buttons open the journal for: " .. table.concat(parts, ", ") .. ". |cffffd200/jredirect <achievements|pvp|lfd|help|all> <on|off>|r changes it.")
end

SLASH_JOURNALREDIRECT1 = "/jredirect"
SlashCmdList.JOURNALREDIRECT = function (msg)
	if not toggleShown() then
		J.Print("the keys and menu bar buttons always open the journal on this server. Use the Stock button in the journal for the game's own window.")
		return
	end
	local what, onoff = tostring(msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
	if (what == "all" or WINDOWS[what]) and (onoff == "on" or onoff == "off") then
		for _, key in ipairs(ORDER) do
			if what == "all" or what == key then
				JournalDB.tofuRedirect = JournalDB.tofuRedirect or {}
				JournalDB.tofuRedirect[key] = onoff == "on"
			end
		end
		applyBindings()
		updateBar()
	end
	status()
end
