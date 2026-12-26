-- Smoke test for the Journal addon outside the game: stubs just enough of the 3.3.5a API,
-- loads the addon in .toc order and answers its requests with a fake mod-forever-journal server,
-- then walks every page and tab.
-- Usage (any Lua 5.3+): lua tools/addon_smoke_test.lua addon/Journal
-- DRAGON=1 runs it again with a DragonUI stand-in, for the skinned branches.

local dir = arg[1] or "addon/Journal"
unpack = table.unpack
bit = {
	band = function (a, b) return math.floor(a) & math.floor(b) end,
	bor = function (a, b) return math.floor(a) | math.floor(b) end,
}
function wipe(t) for k in pairs(t) do t[k] = nil end return t end

local now = 0
function GetTime() return now end

local errors = 0
local function report(where, err)
	errors = errors + 1
	print("ERROR in " .. where .. ": " .. tostring(err))
end

-----------------------------------------
-- frames: tables with scripts; unknown methods are no-ops returning nil

local frameMeta = {}
local allFrames = {}
local function newObject(kind, name, parent)
	local o = { __kind = kind, __name = name, __scripts = {}, __shown = true, __text = "", __width = 100, __height = 500,
		__parent = parent, __enabled = true }
	setmetatable(o, frameMeta)
	if name then _G[name] = o end
	table.insert(allFrames, o)
	return o
end

local methods = {}
function methods:SetScript(event, fn) self.__scripts[event] = fn end
function methods:GetScript(event) return self.__scripts[event] end
function methods:HookScript(event, fn)
	local old = self.__scripts[event]
	self.__scripts[event] = function (...) if old then old(...) end fn(...) end
end
function methods:Show() local was = self.__shown; self.__shown = true; if not was and self.__scripts.OnShow then self.__scripts.OnShow(self) end end
function methods:Hide() local was = self.__shown; self.__shown = false; if was and self.__scripts.OnHide then self.__scripts.OnHide(self) end end
function methods:IsShown() return self.__shown end
function methods:IsVisible()
	local f = self
	while f do
		if not rawget(f, "__shown") then return false end
		f = rawget(f, "__parent")
	end
	return true
end
function methods:SetText(t)
	local old = self.__text
	self.__text = t == nil and "" or tostring(t)
	-- Like the client: an edit box's OnTextChanged runs at once, also for text set from code.
	if self.__kind == "EditBox" and old ~= self.__text and self.__scripts.OnTextChanged then
		self.__scripts.OnTextChanged(self)
	end
end
function methods:SetPoint() self.__points = (rawget(self, "__points") or 0) + 1 end
function methods:ClearAllPoints() self.__points = 0 end
function methods:GetNumPoints() return rawget(self, "__points") or 0 end
function methods:GetText() return self.__text end
function methods:SetChecked(c) self.__checked = c and 1 or nil end
function methods:GetChecked() return rawget(self, "__checked") end
function methods:GetWidth() return self.__width end
function methods:GetHeight() return self.__height end
function methods:SetWidth(w) self.__width = w end
function methods:SetHeight(h) self.__height = h end
function methods:SetSize(w, h) self.__width, self.__height = w, h end
function methods:GetName() return self.__name end
function methods:GetFrameLevel()
	local own = rawget(self, "__level")
	if own then return own end
	local p = rawget(self, "__parent")
	return p and p.GetFrameLevel and p:GetFrameLevel() + 1 or 1
end
function methods:SetFrameLevel(l) self.__level = l end
function methods:GetObjectType() return self.__kind end
function methods:GetRegions() return end
function methods:CreateTexture() return newObject("Texture", nil, self) end
function methods:CreateFontString() return newObject("FontString", nil, self) end
function methods:Enable() self.__enabled = true end
function methods:Disable() self.__enabled = false end
function methods:IsEnabled() return self.__enabled and 1 or nil end
function methods:GetParent() return rawget(self, "__parent") end
function methods:SetParent(p) self.__parent = p end
function methods:GetEffectiveScale() return 1 end
function methods:GetPoint()
	if rawget(self, "__point") then return table.unpack(self.__point) end
	return "TOPLEFT", UIParent, "TOPLEFT", 10, -10
end
function methods:SetPoint(...) self.__point = { ... } end
function methods:GetStringHeight() return 14 * math.max(1, math.ceil(#(self.__text or "") / 60)) end
function methods:GetStringWidth() return 6 * #(self.__text or "") end
function methods:GetVerticalScroll() return self.__vscroll or 0 end
function methods:SetVerticalScroll(v) self.__vscroll = v end
-- A slider runs OnValueChanged on every SetValue, from code or the mouse.
function methods:SetValue(v) self.__value = v; if self.__scripts.OnValueChanged then self.__scripts.OnValueChanged(self, v) end end
function methods:GetValue() return rawget(self, "__value") or 0 end
function methods:SetBackdrop(b) self.__backdrop = b end
-- A texture path "loads" unless it names something the test says is missing.
function methods:SetTexture(path) self.__texture = path; return not (type(path) == "string" and path:find("MISSING")) and 1 or nil end
function methods:GetTexture() return self.__texture end
function methods:GetFontString()
	if not rawget(self, "__fs") then self.__fs = newObject("FontString", nil, self) end
	return self.__fs
end
function methods:SetTextColor(r, g, b) self.__color = { r, g, b } end
function methods:GetTextColor() local c = rawget(self, "__color") or { 1, 1, 1 } return c[1], c[2], c[3] end
function methods:GetCenter() return 500, 400 end
function methods:HasFocus() return rawget(self, "__focus") end
function methods:SetFocus() self.__focus = true end
function methods:ClearFocus() self.__focus = nil end
-- Model frames: a creature shows (GetModel names a file) only once the client has it cached.
local cachedCreatures = { [308] = true, [7385] = true, [639] = true }
local creatureRecordsSent = {}
function methods:SetModelScale(scale) self.__scale = scale end
function methods:SetPosition(depth, x, y) self.__x, self.__y = x, y end
function methods:SetFacing(facing) self.__facing = facing end
function methods:SetCreature(entry) self.__scaleAtLoad = self.__scale; self.__creature = entry end
function methods:ClearModel() self.__creature = nil end
function methods:GetModel()
	local c = rawget(self, "__creature")
	return c and cachedCreatures[c] and ("Creature\\C" .. c .. ".m2") or ""
end
function methods:SetLight(on, omni, x, y, z, ambient) self.__ambient = ambient end
frameMeta.__index = function (t, k)
	if methods[k] then return methods[k] end
	if type(k) == "string" and k:match("^%u") then return function () end end
	return nil
end

function CreateFrame(kind, name, parent, template)
	local f = newObject(kind, name, parent)
	if name and template then
		if template:find("Check") then _G[name .. "Text"] = newObject("FontString", nil, f) end
		if template:find("OptionsSlider") then for _, part in ipairs({ "Text", "Low", "High" }) do _G[name .. part] = newObject("FontString", nil, f) end end
		if template:find("ScrollFrame") then _G[name .. "ScrollBar"] = newObject("Slider", nil, f) end
	end
	return f
end

function InCombatLockdown() return false end
function UnitAffectingCombat() return nil end
local played
function PlaySound(name) played = name end
function GetMoney() return 300000 end
local modified = {}
function IsModifiedClick(what) return modified[what] or false end
function IsShiftKeyDown() return modified.SHIFT or false end
local inserted
function ChatEdit_InsertLink(link) inserted = link return true end
function ChatFrame_OpenChat() end
local dressedUp
function DressUpItemLink(link) dressedUp = link end
local lastMenu
function EasyMenu(items) lastMenu = items end
function CloseDropDownMenus() end
function UnitName() return "Tester" end
function GetRealmName() return "Evermore" end
function UnitRace() return "Human", "Human" end
function UnitLevel() return 22 end
function UnitClass() return "Warrior", "WARRIOR" end
function UnitSex() return 2 end
function GetLocale() return "enUS" end
local inInstance = false
function IsInInstance() return inInstance end
function GetItemIcon() return "Interface\\Icons\\X" end
local cursorX, buttonsDown = 0, {}
function GetCursorPosition() return cursorX, 0 end
function IsMouseButtonDown(button) return buttonsDown[button] end
local mouseFocus
function GetMouseFocus() return mouseFocus end
function time() return math.floor(now or 0) end
function GetQuestDifficultyColor() return { r = 1, g = 1, b = 0 } end
function PanelTemplates_TabResize() end
function PanelTemplates_SelectTab(t) t.__selected = true end
function PanelTemplates_DeselectTab(t) t.__selected = false end
function SetPortraitToTexture(tex, path) tex.__portrait = path end
function GameTooltip_ShowCompareItem() end
-- FrameXML's GameTooltip colours (the stock look reads them).
TOOLTIP_DEFAULT_COLOR = { r = 1, g = 1, b = 1 }
TOOLTIP_DEFAULT_BACKGROUND_COLOR = { r = 0.09, g = 0.09, b = 0.19 }
-- As 3.3.5's: the client hands the Dungeon Finder's info out as one table per LFG id, and
-- FrameXML's LFGGetDungeonInfoByID only reads LFGDungeonInfo, which stays nil until the Dungeon
-- Finder list has been opened.
function GetLFDChoiceInfo(into)
	into = into or {}
	local tex = { [6] = "DEADMINES", [18] = "SCARLETMONASTERY", [159] = "NAXXRAMAS" }
	for id = 1, 300 do into[id] = { "x", 1, 1, 1, 1, 1, 1, 0, 1, tex[id] or "MISSING", 0, 5 } end
	return into
end
function LFGGetDungeonInfoByID(id) return LFGDungeonInfo[id] end
local bindings = {}
function GetBindingAction(key) return bindings[key] or "" end
function SetBinding(key, action) bindings[key] = action end
function SaveBindings() end
function GetCurrentBindingSet() return 1 end
function GetBindingKey(action) for k, a in pairs(bindings) do if a == action then return k end end end
function select(n, ...) if n == "#" then return #{ ... } end return table.unpack({ ... }, n) end
function UnitFactionGroup() return "Alliance" end
function FauxScrollFrame_GetOffset(f) return rawget(f, "__offset") or 0 end
function FauxScrollFrame_SetOffset(f, o) f.__offset = o end
function FauxScrollFrame_Update(f, total, shown) f.__total = total end
function FauxScrollFrame_OnVerticalScroll(f, value, h, fn) f.__offset = math.floor(value / h + 0.5) fn() end
-- The character's mounts and pets: (creature, name, spell, icon, active)
local companions = { MOUNT = { { 308, "Black Stallion", 470, "Interface\\Icons\\M", false } },
	CRITTER = { { 7385, "Bombay Cat", 10673, "Interface\\Icons\\P", false } } }
function GetNumCompanions(kind) return #companions[kind] end
function GetCompanionInfo(kind, i) return table.unpack(companions[kind][i]) end
local called
function CallCompanion(kind, i) called = kind .. ":" .. i; companions[kind][i][5] = true end
function DismissCompanion(kind) called = "dismiss:" .. kind end
local picked
function PickupCompanion(kind, i) picked = kind .. ":" .. i end
function PickupItem(id) picked = "item:" .. id end
-- Tofu (C8): the bags hold Orb of Deception (1973) in backpack slot 1; the cursor and hooks for trophy slots.
local cursorItem
NUM_BAG_SLOTS = 4
function GetContainerNumSlots(bag) return bag == 0 and 16 or 0 end
function GetContainerItemLink(bag, slot) if bag == 0 and slot == 1 then return "|cff0070dd|Hitem:1973:0:0:0:0:0:0:0:80|h[Orb of Deception]|h|r" end end
function PickupContainerItem(bag, slot) picked = "bag:" .. bag .. ":" .. slot; cursorItem = (bag == 0 and slot == 1) and 1973 or nil end
function GetCursorInfo() if cursorItem then return "item", cursorItem, "item:" .. cursorItem end end
function ClearCursor() cursorItem = nil end
function GetItemCount(id) return id == 1973 and 1 or 0 end
function hooksecurefunc(owner, name, fn)
	if type(owner) ~= "table" then owner, name, fn = _G, owner, name end
	local orig = owner[name] or function () end
	owner[name] = function (...) local r = { orig(...) } fn(...) return table.unpack(r) end
end
function IsMounted() return false end
-- Orb of Deception (1973) is a trinket, not worn.
function IsEquippableItem(id) return id == 1973 end
function IsEquippedItem() return false end
function Dismount() end
function GetAchievementInfo(id) return id, "Leeroy!", 10, false, nil, nil, nil, "Defeat 50 whelps.", 0, "Interface\\Icons\\A" end
function GetAddOnInfo(name) if name == "DungeonJournal" then return "DungeonJournal", "Dungeon Journal", "", 1 end end
local disabledAddon
function DisableAddOn(name) disabledAddon = name end
function IsAddOnLoaded() return true end

ITEM_QUALITY_COLORS = {}
for i = 0, 7 do ITEM_QUALITY_COLORS[i] = { r = 1, g = 1, b = 1, hex = "|cffffffff" } end
INVTYPE_CHEST, INVTYPE_HEAD, INVTYPE_WEAPON = "Chest", "Head", "One-Hand"
LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", MAGE = "Mage" }
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.41, g = 0.8, b = 0.94 } }
UIParent = newObject("Frame", "UIParent")
WorldFrame = newObject("Frame", "WorldFrame")
Minimap = newObject("Frame", "Minimap")
GameTooltip = newObject("GameTooltip", "GameTooltip")
local tipLines = {}
function GameTooltip:SetOwner(owner) tipLines = {} self.__owner = owner end
function GameTooltip:IsOwned(f) return self.__owner == f end
function GameTooltip:AddLine(text) table.insert(tipLines, tostring(text)) end
function GameTooltip:AddDoubleLine(a, b) table.insert(tipLines, tostring(a) .. " | " .. tostring(b)) end
local chatLines = {}
DEFAULT_CHAT_FRAME = { AddMessage = function (_, m) print("  [chat] " .. m); table.insert(chatLines, m) end }
local function chatShown(pattern)
	for _, m in ipairs(chatLines) do if m:find(pattern) then return true end end
	return false
end
GameFontHighlightSmall, GameFontNormal, GameFontHighlight = {}, {}, {}
function GameFontNormal:GetFont() return "Fonts\\FRIZQT__.TTF", 12 end
SlashCmdList, UISpecialFrames = {}, {}

-- The scan tooltip: spell descriptions come back as gold lines, like the real one.
local spellText = {
	[5145] = { "Arcane Explosion", "Sends a wave of arcane energy." },
	[6432] = { "Smite Stomp", "Knocks down nearby enemies." },
	[9999] = { "Hidden Trigger" }, -- no description: left out
}
local origCreate = CreateFrame
function CreateFrame(kind, name, parent, template)
	local f = origCreate(kind, name, parent, template)
	if kind == "GameTooltip" and name then
		local lines = {}
		for i = 1, 4 do lines[i] = newObject("FontString", name .. "TextLeft" .. i, f) end
		function f:SetHyperlink(link)
			for i = 1, 4 do lines[i]:SetText(""); lines[i].__color = { 1, 1, 1 } end
			self.__n = 0
			local spell = tonumber(link:match("spell:(%d+)"))
			local s = spell and spellText[spell]
			if s then
				lines[1]:SetText(s[1])
				lines[2]:SetText("Instant")
				self.__n = 2
				if s[2] then
					lines[3]:SetText(s[2])
					lines[3].__color = { 1, 0.82, 0 }
					self.__n = 3
				end
			end
		end
		function f:NumLines() return self.__n or 0 end
	end
	return f
end

-- With DRAGON=1, a DragonUI stand-in, so the skinned branches run too.
if os.getenv("DRAGON") == "1" then
	DragonUI_NineSlice = { GetLayout = function () return {} end, ApplyLayout = function () end }
	DragonUI = {
		_dir = "Interface\\AddOns\\DragonUI\\Textures\\", atlasinfo = {}, Fonts = { PRIMARY = "Fonts\\FRIZQT__.TTF" },
		SafeSetAtlas = function () return true end, SkinRedButton = function () end,
		-- ReskinTab sizes the tab to its label, as DragonUI's does; its PanelTemplates_TabResize
		-- hook then calls the tab's _duiRelayout.
		CharacterPanel = { ReskinTab = function (t)
				t.__reskinned = (rawget(t, "__reskinned") or 0) + 1
				t:SetWidth(math.max(62, 6 * #(t.__text or "") + 30))
			end, ModernizeCloseButton = function () end,
			SkinCheckbox = function () end, ReskinScrollBar = function () end,
			SyncScrollThumb = function (scroll) scroll.__thumbSynced = (rawget(scroll, "__thumbSynced") or 0) + 1 end },
		-- Its Mounts and Pets window: the art, and favourites per kind keyed by creature.
		GOLD_ICON_FRAME = { texture = "DUI\\IconFrameGold", open = 0.4922, cx = 0.4727, cy = 0.4336 },
		LayoutGoldIconFrame = function (tex, icon) tex:SetTexture("DUI\\IconFrameGold") end,
		Collections = {
			TEX = { rows = "DUI\\ListButtons", favorite = "DUI\\FavoritesIcon", modelBg = "DUI\\MountJournal-BG",
				faction = "DUI\\MountJournalIcons" },
			ROW_COORDS = { background = { 0, 1, 0, 0.2 }, highlight = { 0, 1, 0.2, 0.4 }, selected = { 0, 1, 0.4, 0.6 } },
			FAV_COORD = { 0, 1, 0, 1 }, MODEL_BG_COORD = { 0, 0.8, 0, 1 },
			FACTION_COORDS = { [0] = { 0.4, 0.8, 0, 0.75 }, [1] = { 0, 0.4, 0, 0.75 } },
			RandomIcon = { MOUNT = "Interface\\Icons\\RandomMount", CRITTER = "Interface\\Icons\\RandomPet" },
			favorites = { MOUNT = {}, CRITTER = {} },
			IsFavorite = function (kind, id) return DragonUI.Collections.favorites[kind][id] == true end,
			ToggleFavorite = function (kind, id)
				local t = DragonUI.Collections.favorites[kind]
				t[id] = (not t[id]) or nil
				return t[id] == true
			end,
			SummonRandomFavorite = function (kind) DragonUI.Collections.randomCalled = kind end,
		},
	}
end

-----------------------------------------
-- the game's items and spells

local items = { [5191] = { "Cruel Barb", 3 }, [5193] = { "Cape of the Brotherhood", 3 }, [2874] = { "Unsent Letter", 1 },
	[1973] = { "Orb of Deception", 3 }, [13379] = { "Piccolo of the Flaming Fire", 3 }, [2411] = { "Black Stallion Bridle", 1 } }
function GetItemInfo(item)
	local id = type(item) == "number" and item or tonumber(tostring(item):match("item:(%d+)"))
	local d = id and items[id]
	if not d then return nil end
	return d[1], "|cff0070dd|Hitem:" .. id .. ":0:0:0:0:0:0:0:0|h[" .. d[1] .. "]|h|r", d[2], 20, 15, "Weapon", "Swords", 1, "", "Interface\\Icons\\X", 100
end
local worn = {}
function GetInventoryItemID(_, slot) return worn[slot] end
-- 7777 and 8888 have no description in the client: the server writes one.
local spellNames = { [5145] = "Arcane Explosion", [6432] = "Smite Stomp", [9999] = "Hidden Trigger", [6603] = "Attack",
	[7777] = "Berserk", [8888] = "Shadow Prison", [7778] = "Hard Enrage", [7779] = "Blank Mechanic",
	[470] = "Black Stallion", [458] = "Brown Horse", [32244] = "Blue Wind Rider", [10673] = "Bombay Cat", [10674] = "Cornish Rex Cat",
	[27241] = "Gurky", [90615] = "Twilight Witch's Sweeper" }
function GetSpellInfo(id) return spellNames[id], nil, "Interface\\Icons\\S" end
StaticPopupDialogs = {}
local popup
function StaticPopup_Show(which, a1, a2, data) popup = { which = which, data = data } end
ACCEPT, CANCEL = "Accept", "Cancel"
UIErrorsFrame = { messages = {} }
function UIErrorsFrame:AddMessage(text) table.insert(self.messages, text) end
function GetSpellLink(id) return "|Hspell:" .. id .. "|h[" .. tostring(spellNames[id]) .. "]|h" end

-----------------------------------------
-- events and the fake server

local outbox = {}
-- mod-pet-loot's auto-summon pick: the Pets tab asks it under its own prefix.
local petLoot = { outbox = {}, sent = {}, pick = 0, online = true }
-- mod-companion-auras: what the journal asked (the test answers by hand).
local compAuras = { sent = {} }
function SendAddonMessage(prefix, msg, channel)
	assert(channel == "WHISPER", "bad addon message")
	assert(#prefix + 1 + #msg <= 254, "addon message too long")
	if prefix == "PETLOOT" then
		table.insert(petLoot.outbox, msg)
		return
	end
	if prefix == "CompAuras" then
		table.insert(compAuras.sent, msg)
		return
	end
	assert(prefix == "JNL", "bad addon message prefix: " .. tostring(prefix))
	table.insert(outbox, msg)
end

local eventFrames = {}
function methods:RegisterEvent(e) eventFrames[e] = eventFrames[e] or {}; table.insert(eventFrames[e], self) end
function methods:UnregisterEvent() end
local function fire(event, ...)
	for _, f in ipairs(eventFrames[event] or {}) do
		local ok, err = pcall(f.__scripts.OnEvent, f, event, ...)
		if not ok then report(event, err) end
	end
end

local function reply(msg)
	assert(#msg <= 250, "server message too long: " .. #msg)
	fire("CHAT_MSG_ADDON", "JNL", msg, "WHISPER", "Tester")
end

-- Like the server's SendRows: as many rows per message as fit, never splitting one.
local function list(code, req, meta, rows)
	reply(code .. "R:" .. req .. (meta and (":" .. meta) or ""))
	local header = code .. "D:" .. req .. ":"
	local line = ""
	for _, row in ipairs(rows or {}) do
		if line ~= "" and #header + #line + 1 + #row > 240 then
			reply(header .. line)
			line = ""
		end
		line = line == "" and row or (line .. ";" .. row)
	end
	if line ~= "" then reply(header .. line) end
	reply(code .. "E:" .. req)
end

local counts = {}
-- The Wiki: page texts as sent, escaped (none has a %XX at a cut).
local wikiGeneration = 1
local wikiTexts = {
	[1] = "All of it.",
	[3] = "A tavern tale about boxes.%0A%0APlain words with `/journal` and [[Leveling > Challenge Rewards]].%0A%0A**Chances**%0A%7C Mount %7C Chance %7C%0A%7C Riding Turtle %7C 3.5%25 %7C%0A%0A- One%0A  - Deeper [[pet box]]%0A%0ALast [[No Such Page]].",
}
local trophyOrb = false -- Tofu (C8): the fake server's trophy slot for Orb of Deception
local sent = {}
-- Sync's fake server state (TofuSync.lua), and the game's pop-up frame it mutes
local syncAuto, syncMissing = true, 0
local takenChallenge -- the fake server gave Tester the challenge Exiled
local overhaul -- the rows a step answers in place of the fake server's own, by command
AlertFrame = { events = { ACHIEVEMENT_EARNED = true }, RegisterEvent = function (f, e) f.events[e] = true end, UnregisterEvent = function (f, e) f.events[e] = nil end }
local echoOnly = false -- a realm without the module: the whisper to yourself just comes back
local servicesState -- the SVCS rows
local patchGeneration = 1
local patchRows = { "P,1,3.3.5 - 1.2.1,12/25/26,Bags", "P,2,3.3.5 - 1.2.0,12/24/26,Patch Notes", "P,3,3.3.5 - 1.1.x,Before patch notes,Old" } -- the PNTL rows
local patchNews = {} -- the PNTN rows
local emptyLibrary = false -- the J answer: no books read yet
local function serve(msg)
	if echoOnly then
		fire("CHAT_MSG_ADDON", "JNL", msg, "WHISPER", "Tester")
		return
	end
	local args = {}
	for part in (msg .. ":"):gmatch("([^:]*):") do table.insert(args, part) end
	local cmd, req = args[1], args[2]
	counts[cmd] = (counts[cmd] or 0) + 1
	table.insert(sent, msg)
	print("  -> " .. msg)
	if cmd == "HELLO" then
		assert(args[4] == "1", "HELLO without the addon's features: " .. msg)
		reply("HELLO:" .. req .. ":2:7679:4242:3")
	elseif cmd == "SVCS" then
		-- Character Services: what the Unstuck step sets (nothing by default: the page is closed)
		list("SVCS", req, servicesState and (#servicesState .. ":1") or "0:0", servicesState or {})
	elseif cmd == "SVCX" then
		list("SVCX", req, "0:1", {})
	elseif cmd == "SRVT" then
		list("SRVT", req, "0:1:" .. wikiGeneration .. ":0", tonumber(args[3]) ~= wikiGeneration and {
			"N,1,0,Collections,INV_Misc_Bag_10", "N,2,1,Codes,-", "N,3,2,Landro's Gift Box,-", "N,4,2,Pet Box,-", "N,5,0,Leveling,-", "N,6,5,Challenge Rewards,INV_Misc_Gift_02" } or {})
	elseif cmd == "SRVP" then
		local text = wikiTexts[tonumber(args[3])]
		list("SRVP", req, "1:" .. wikiGeneration .. ":" .. args[3], text and { "1," .. text:sub(1, 40), "2," .. text:sub(41, 200), "3," .. text:sub(201) } or {})
	elseif cmd == "SRVS" then
		list("SRVS", req, "2:" .. wikiGeneration, args[3] == "box" and { "4", "3", "1" } or {})
	elseif cmd == "PNTL" then
		list("PNTL", req, #patchRows .. ":" .. patchGeneration, patchRows)
	elseif cmd == "PNTP" then
		list("PNTP", req, "2:" .. patchGeneration, { "B," .. args[3] .. ",Added%3A bags%2C bigger", "B," .. args[3] .. ",Removed%3A rats" })
	elseif cmd == "PNTN" then
		list("PNTN", req, #patchNews .. ":" .. patchGeneration, patchNews)
	elseif cmd == "PNTS" then
		list("PNTS", req, "0:0", {})
	elseif cmd == "D" then
		list("D", req, "3", {
			"I,6,36,0,0,15,25,19,6,Deadmines,Westfall",
			"V,6,0,0,0,5,15,0,Normal",
			"I,18,189,0,0,27,45,31,18,Scarlet Monastery,Tirisfal Glades",
			"W,18,0,18,27,37,Graveyard", "W,18,1,165,30,40,Library",
			"V,18,0,0,0,5,27,0,Normal",
			"I,159,533,1,2,80,83,80,159,Naxxramas,Dragonblight",
			"V,159,0,0,2,10,80,13,10 Player", "V,159,1,1,2,25,80,13,25 Player", "V,159,101,2,0,40,60,6,40 Player",
		})
	elseif cmd == "B" then
		if args[3] == "6" then
			list("B", req, "6:3", { "3,0,646,0,1,Mr. Smite", "6,0,639,0,1,Edwin VanCleef", "100,255,596,1,1,Miner Johnson" })
		elseif args[3] == "18" then
			list("B", req, "18:3", { "0,0,3983,0,1,Interrogator Vishas", "1,0,4543,0,1,Bloodmage Thalnos", "2,1,3974,0,1,Houndmaster Loksey" })
		else
			list("B", req, args[3] .. ":2", { "0,0,15956,0,7,Anub'Rekhan", "8,0,16063,2,7,The Four Horsemen" })
		end
	elseif cmd == "S" then
		list("S", req, args[3] .. ":3", { "V,0,0,0,1,7200,64", "R,0,L,10,1,-",
			"R,0,I,2874,0,Unsent Letter,0,D,639,Edwin VanCleef,The Deadmines,6,64,-,-",
			"R,0,Q,7761,0,Blackhand's Command,1,S,7761,Blackhand's Command,Blackrock Spire,6,64,Edwin VanCleef,the Orb of Command takes you in",
			"V,1,1,13,0,0,0", "V,101,1,6,0,0,0" })
	elseif cmd == "A" then
		list("A", req, args[3] .. ":" .. args[4] .. ":" .. args[5], {
			"U,639,20,3,3500,0,Edwin VanCleef", "E,639,7777,600", "S,639,5145,97,1500", "S,639,9999,0,0",
			"S,639,7777,16,0,Increases attack speed by 150%25. Lasts 5 min.",
			"S,639,8888,73728,0,Affects enemies within 28 yards.", "N,639,8888,Spread out%2C or else.",
			"S,639,7779,0,0,-", "R,-",
			"U,646,19,1,2000,1,Defias Companion", "E,646,7778,300", "S,646,6432,1024,0",
			"R,Gives a Defias Coin to everyone in the group.",
		})
	elseif cmd == "L" then
		list("L", req, args[3] .. ":" .. args[4] .. ":" .. args[5] .. ":3", {
			"5191,1650,16,1,1,3,2,7,13,24,19,6,Cruel Barb,0",
			"5193,2500,16,1,1,3,4,1,16,24,19,6,Cape of the Brotherhood,0",
			"2874,10000,1,1,1,1,12,0,0,1,0,6,Unsent Letter,0",
			"7230,800,0,1,1,3,4,4,5,24,19,6,Smite's Plate,0",
			-- a token for warriors, priests and druids; a sword only mages may use
			"29767,1500,80,1,1,4,15,0,0,70,0,6,Leggings of the Fallen Defender,1041",
			"50001,500,16,1,1,4,2,7,13,70,0,6,Mage Blade,128",
		})
	elseif cmd == "K" then
		list("K", req, args[3] .. ":3", { "30116,1,Q,4,120,Warbringer Legguards", "30117,16,Q,4,120,Legwraps of the Avatar",
			"30118,1024,V,4,120,Nordrassil Wrath-Kilt" })
	elseif cmd == "Q" then
		list("Q", req, args[3] .. ":3", {
			"Q,166,0,22,14,8,2650,1800,C,234,The Defias Brotherhood,Gryan Stoutmantle,Westfall",
			"R,166,-,5193*1/2874*1",
			"Q,373,4,22,22,0,1200,0,I,2874,The Unsent Letter,Unsent Letter,Drops in the dungeon",
			"R,373,-,-",
			"Q,214,3,20,15,0,0,0,C,235,Red Silk Bandanas,Scout Riell,Westfall",
			"R,214,5191*1,-",
		})
	elseif cmd == "QD" then
		list("T", req, args[3], { "O,Kill Edwin VanCleef and bring his head to $N.", "K,639,1,Edwin VanCleef",
			"I,3637,1,Head of VanCleef", "P,155,1,The Defias Brotherhood" })
	elseif cmd == "H" then
		reply("H:" .. req .. ":159:101")
	elseif cmd == "R" then
		-- The server pushes the creature records; the client caches them as if it had asked.
		local n = 0
		for entry in args[3]:gmatch("%d+") do
			creatureRecordsSent[tonumber(entry)] = (creatureRecordsSent[tonumber(entry)] or 0) + 1
			cachedCreatures[tonumber(entry)] = true
			n = n + 1
		end
		reply("R:" .. req .. ":" .. n)
	elseif cmd == "OPENED" then
		-- the addon's answer to OPEN; nothing comes back
	elseif cmd == "N" then
		if args[3] == "R" then
			list("N", req, "1:1", { "197,225" })
		elseif args[3] == "S" then
			list("N", req, "1:1", { "3,C,4974,Aldwin Laughlin,Guard,Stormwind City,Trade District,-1,-1,-,-1,8,0" })
		elseif args[3] == "P" then
			list("N", req, "1:1", { "7,C,1346,Georgio Bolero,Tailoring Trainer,Stormwind City,-,436,640,-,312,2,4" })
		else
			list("N", req, "2:75", {
				"1,C,914,Ander Germaine,Warrior Trainer,Stormwind City,Old Town,790,710,-,140,1,0",
				"2,C,3169,Tarshaw Jaggedscar,Warrior Trainer,Orgrimmar,-,800,320,Kalimdor,-1,8,0",
			})
		end
	elseif cmd == "M" and args[3] == "N" then
		reply("M:" .. req .. ":ok:Ander Germaine <Warrior Trainer> - Stormwind City%2C Old Town (79%2C 71)%2C 140 yards north-east")
	elseif cmd == "M" then
		reply("M:" .. req .. ":ok:Westfall (42%2C 72)%2C 120 yards away")
	elseif cmd == "F" then
		list("F", req, "3", { "I,6", "B,6,6", "L,6,6,0,5191,1650,3" })
	elseif cmd == "C" then
		local rows = {
			M = { "458,284,5656,1,1,0,1,0,horse", "470,308,2411,1,1,0,1,0,wolf", "32244,22720,25475,3,6,0,1,8,windrider",
				"99999,1,1,1,0,0,1,0", -- 99999: a spell the client doesn't have
				"90615,1,90615,4,20,0,0,0" }, -- nothing gives it (unobtainable): hidden unless asked for
			P = { "10673,7385,8485,1,0,0,1,0", "10674,7384,8486,1,0,0,3,0" },
			T = { "1973,0,1973,3,0,0,2,0", "13379,0,13379,3,0,0,2,0" },
			A = { "5976,0,5976,1,0,0,1,0", "45,0,45,1,0,0,1,0" },
			K = { "159,0,159,1,0,0,1,0", "33447,0,33447,1,0,0,2,13" },
			U = { "4984,0,4984,3,0,0,2,0,movement", "38233,0,38233,1,64,0,64,13,cosmetic", "46779,0,46779,1,64,0,64,13,cosmetic" },
			F = { "6292,0,6292,1,0,0,128,0,held", "43627,0,43627,1,0,0,128,13,coin-gold" },
		}
		local got = rows[args[3]] or {} -- a kind without rows here is an empty list
		list("C", req, args[3] .. ":" .. #got, got)
	elseif cmd == "W" then
		list("W", req, args[3] .. ":" .. args[4] .. ":3", {
			"V,0,384,1000000,0,0,-,0,1,Katie Hunter,Elwynn Forest,-",
			"D,1,30639,150,6,6,0,1,0,Edwin VanCleef,The Deadmines,0,-,639",
			"D,8,15954,100,159,3,0,1,0,Noth the Plaguebringer,Naxxramas,101,40 Player",
			"Q,2,166,22,9,1,1,The Defias Brotherhood,Gryan Stoutmantle,Westfall",
			"Q,2,9166,22,9,1,2,The Defias Brotherhood,Horde Giver,Orgrimmar", -- the Horde's version: one line
			"A,3,1234", "C,4,9999,202,250,Engineering,0,0,0", "T,5,2,20,0,0,1,12,Lord Grayson,Stormwind City",
			"N,6,Ask a GM%2C nicely.", "S,7,222,180,0", "B,8,5,60000000,0,1,Mister Chu,Booty Bay,Landro Longshot",
			"U,9,20,7,10000000,1,0,1,4,Mirabel Ashford,Stormwind City", "+,10,V,3",
		})
	elseif cmd == "QSTI" then
		-- Tofu: where a quest comes from
		if args[3] == "167" then
			reply("QSTIR:" .. req .. ":167:3")
			reply("QSTID:" .. req .. ":G,0,C,234,0,40,108,563,475,1,Gryan Stoutmantle,Sentinel Hill,The tower;G,1,G,55,1,17,380,520,300,0,Wanted Poster,Crossroads,-;Y,0,Finish The Defias Brotherhood first")
			reply("QSTIE:" .. req)
		elseif args[3] == "865" then
			reply("QSTIR:" .. req .. ":865:2")
			reply("QSTID:" .. req .. ":I,5099;P,1,0,40,421,720,1")
			reply("QSTIE:" .. req)
		elseif args[3] == "13381" then
			reply("QSTIR:" .. req .. ":13381:2")
			reply("QSTID:" .. req .. ":G,0,C,32444,571,210,4522,-1,-1,0,Kibli Killohertz,-,-;U,1,It is turned off in this version of the game")
			reply("QSTIE:" .. req)
		elseif args[3] == "24890" then
			reply("QSTIR:" .. req .. ":24890:1")
			reply("QSTID:" .. req .. ":D,Finish another random dungeon on the same day")
			reply("QSTIE:" .. req)
		else
			reply("QSTIR:" .. req .. ":" .. args[3] .. ":1")
			reply("QSTID:" .. req .. ":G,0,C,1,0,40,108,500,500,1,Somebody,Sentinel Hill,-")
			reply("QSTIE:" .. req)
		end
	elseif cmd == "QSTM" then
		reply("QSTMR:" .. req .. (args[4] == "1" and ":far:The Barrens (52%2C 30)" or ":ok:Westfall (56%2C 47)%2C 120 yards away"))
		reply("QSTME:" .. req)
	elseif cmd == "T" then
		-- 34 coins in the wallet, 5 in the bags; up for bid at 6,500g after 2 bids, 5h left.
		reply("T:" .. req .. ":34:5:65000000:2:18000")
	elseif cmd == "G" then
		-- Westfall is where the tester stands; Hellfire Peninsula is past their era (3). By zone (Z) the
		-- dungeon's and the class's quests are in zones, and the Dungeon Finder's under Miscellaneous.
		local rows = {
			"G,E,12,30,28,28,0,1,10,Elwynn Forest,A", "G,E,40,45,44,3,0,10,20,Westfall,A",
			"G,K,17,97,97,2,0,10,25,The Barrens,H", "G,K,331,92,92,0,0,18,30,Ashenvale,-",
			"G,O,3483,80,80,0,8,58,63,Hellfire Peninsula,-",
		}
		if args[4] == "Z" then
			table.insert(rows, "G,X,300000,26,26,1,0,15,70,Dungeon Finder,-")
			table.insert(rows, "G,X,400000,2,0,0,0,0,0,Unobtainable,-")
		else
			table.insert(rows, "G,D,300000,26,26,1,0,15,70,Dungeon Finder,-")
			table.insert(rows, "G,D,1581,6,6,1,0,16,22,The Deadmines,-")
			table.insert(rows, "G,C,100081,12,12,2,0,10,60,Warrior,-")
		end
		list("G", req, #rows .. ":40", rows)
	elseif cmd == "Z" then
		if args[3] == "300000" then
			list("Z", req, "300000:3:3", {
				"Q,24881,8,15,5,132,100,100,-,0,Random Classic Dungeon (15-15): first of the day,-,-,0,0", "R,24881,-,-", "V,24881,-,0,0,0,15,1001,0,-,0",
				"Q,24890,0,25,16,4,100,100,-,0,Random Classic Dungeon (16-25): another run,-,-,0,0", "R,24890,-,-", "V,24890,-,0,0,0,25,1002,0,-,0",
				"Q,24887,7,64,61,4,100,100,-,0,Random Burning Crusade Dungeon (58-64): first of the day,-,-,0,8", "R,24887,-,-", "V,24887,-,0,0,0,64,1001,0,-,0",
			})
			return
		elseif args[3] == "400000" then
			list("Z", req, "400000:2:2", {
				"Q,13381,6,80,77,0,100,0,C,32444,Watts My Target,Kibli Killohertz,-,0,0", "R,13381,-,-", "V,13381,-,0,0,0,0,0,0,-,0,0,1",
				"Q,8817,6,60,1,0,100,0,C,1,Battlefield Commendation,Somebody,-,0,0", "R,8817,-,-", "V,8817,-,0,0,0,0,0,0,-,0,0,6",
			})
			return
		elseif args[3] == "17" then
			-- What the server sends for view E to an Alliance warrior.
			list("Z", req, "17:7:7", {
				"Q,6361,6,10,10,0,100,0,C,1,A Bundle of Hides,Jahan Hawkwing,-,0,0", "R,6361,-,-", "V,6361,H,32,0,0,0,0,1,-,0",
				"Q,6365,6,10,10,0,100,0,C,1,Meats to Orgrimmar,Zargh,-,0,0", "R,6365,-,-", "V,6365,H,130,0,0,0,0,1,-,0",
				"Q,844,3,12,10,0,100,0,C,1,Plainstrider Menace,Sergra Darkthorn,-,0,0", "R,844,-,-", "V,844,H,0,0,0,0,0,1,Grimtusk,2",
				"Q,4021,6,20,11,8,100,0,C,1,Counterattack!,Regthar Deathgate,-,0,0", "R,4021,-,-", "V,4021,H,0,0,0,0,1,1,-,0",
				"Q,865,0,18,13,0,100,0,C,1,Raptor Horns,Mebok Mizzyrix,-,0,0", "R,865,-,-", "V,865,-,0,0,4,0,0,0,-,0",
				"Q,1718,2,30,30,64,100,0,C,1,The Islander,Torm Ragetotem,-,0,0", "R,1718,-,-", "V,1718,-,0,1,0,0,0,0,-,0",
				"Q,1505,6,10,10,64,100,0,C,1,Veteran Uzzek,Sorek,-,0,0", "R,1505,-,-", "V,1505,H,0,1,0,0,0,1,-,0",
				"Q,850,6,16,11,0,100,0,C,1,Kolkar Leaders,Regthar Deathgate,-,0,0", "R,850,-,-", "V,850,-,0,0,3,0,0,2,-,0",
				"Q,5892,6,60,51,4,0,0,C,1,Irondeep Supplies,Stormpike Quartermaster,-,0,0", "R,5892,-,-", "V,5892,A,0,0,0,0,41,8,-,0",
			})
			return
		end
		list("Z", req, args[3] .. ":3", {
			"Q,166,0,22,14,8,2650,1800,C,234,The Defias Brotherhood,Gryan Stoutmantle,-,0,0",
			"R,166,-,5193*1/2874*1", "V,166,A,0,0,0,0,81,0,-,0,108,0", "H,108,Sentinel Hill", "S,166,166,2,C,The Defias Brotherhood,Gryan Stoutmantle,Westfall,166",
			"N,166,The Defias Brotherhood",
			"Q,167,5,22,14,8,2650,1800,C,234,The Defias Brotherhood,Gryan Stoutmantle,-,1,0",
			"R,167,-,-", "V,167,A,0,0,0,0,81,0,-,0", "S,167,166,2,C,The Defias Brotherhood,Gryan Stoutmantle,Westfall,166",
			"B,167,7777,8,C,Go to Westfall,Guard Thomas,Elwynn Forest,166",
			"Q,7778,0,10,10,133,0,0,C,261,Daily Thing,Guard Thomas,Elwynn Forest,0,0", "R,7778,-,-", "V,7778,-,0,0,0,0,0,0,-,0,108,0",
			"Q,9999,7,60,58,0,0,0,C,16820,Arrival in Outland,Thrallmar Scout,Hellfire Peninsula,0,8",
			"R,9999,-,-", "V,9999,-,0,0,0,0,0,0,-,0",
			"Q,7779,8,12,10,0,0,0,C,261,Gone Thing,Guard Thomas,Elwynn Forest,0,0", "R,7779,-,-", "V,7779,A,1,0,2,0,0,0,-,0",
		})
	elseif cmd == "X" then
		list("X", req, "1", {
			"C,166,40", "Q,166,0,22,14,8,2650,1800,C,234,The Defias Brotherhood,Gryan Stoutmantle,-,0,0", "R,166,-,-", "V,166,A,0,0,0,0,81,0,-,0",
		})
	elseif cmd == "I" then
		if args[3] == "167" then
			list("I", req, "1", {
				"C,167,40", "Q,167,5,22,14,8,2650,1800,C,234,The Defias Brotherhood,Gryan Stoutmantle,-,1,0", "R,167,-,-",
				"S,167,166,2,C,The Defias Brotherhood,Gryan Stoutmantle,Westfall",
			})
		else
			list("I", req, "0", {})
		end
	elseif cmd == "Y" then
		-- Elwynn Forest is where the tester stands; Hellfire Peninsula is past their era (3).
		list("Y", req, "3:9:12", {
			"Z,12,E,3,6,0,Elwynn Forest", "Z,14,K,0,2,0,Durotar", "Z,3483,O,0,1,8,Hellfire Peninsula",
		})
	elseif cmd == "U" then
		if args[3] == "12" then
			list("U", req, "12:3:6", {
				"E,12000,0,1,0,Elwynn Forest,-,-", "E,12001,1,2,0,Goldshire,-,a87", "E,12002,1,0,0,Fargodeep Mine,Explore Fargodeep Mine,a57.62",
				"E,12010,2,2,0,Marshal Dughan,-,-", "E,12011,2,0,0,Hogger,Defeat Hogger,-", "E,12020,3,1,0,The Defias Brotherhood,-,-",
			})
		else
			list("U", req, args[3] .. ":0:1", { "E,14000,0,0,0,Durotar,Explore Durotar" })
		end
	elseif cmd == "V" then
		if args[3] == "12001" then
			-- The text in three pieces (rows), with an escaped comma and line breaks, and a piece that reads as a number.
			reply("VR:" .. req .. ":12001:12:1:Goldshire")
			reply("VD:" .. req .. ":The town at the crossroads%2C with an inn.%0A%0ALion's Pride;1066; 1066.")
			reply("VE:" .. req)
		else
			list("V", req, args[3] .. ":12:0:Elwynn Forest", { "Green hills%2C old forest." })
		end
	elseif cmd == "LIB" then
		-- Tofu: the shelves: a book in two zones, a letter no place gives, a gravestone, one only the Horde's quests give, one in a dungeon.
		list("LIB", req, "8", { "Z,1519,E,Stormwind City", "Z,12,E,Elwynn Forest", "Z,200036,D,The Deadmines", "B,1001,O,0,2,0,0,The Kaldorei and the Well of Eternity,p1519.12", "B,2002,I,777,1,0,0,A Letter,-",
			"B,3003,O,0,1,0,0,Old Gravestone,p12", "B,4004,I,778,1,2,0,Horde Orders,p12", "B,5005,O,0,3,0,0,Mine Ledger,p200036" })
	elseif cmd == "LIBS" then
		list("LIBS", req, "2", emptyLibrary and {} or { "1001,1700000000,Tester", "2002,1700000100,Altchar" })
	elseif cmd == "LIBM" then
		reply("LIBMR:" .. req .. ":ok:Elwynn Forest (40%2C 55)")
		reply("LIBME:" .. req)
	elseif cmd == "EXP" then
		-- Tofu: Elwynn half done by one character and all of it between two, Durotar done, the rest untouched; zones 1 to 4742 are J.WORLD_ZONES'.
		local rows = {}
		for id in pairs(Journal.WORLD_ZONES) do
			table.insert(rows, id == 12 and "12,3,2,3,2,1,776,1,0,Tester" or id == 14 and "14,2,2,2,2,2,728,2,0,Altchar" or id .. ",4,0,0,4,0,0,0," .. (id == 3483 and 8 or 0) .. ",-")
		end
		list("EXP", req, #rows .. ":1:12", rows)
	elseif cmd == "EXPZ" then
		if args[3] == "12" then
			list("EXPZ", req, "12:6", { "P,57,0,0,1,Fargodeep Mine", "P,87,1,1,1,Goldshire", "P,60,1,0,0,Forest's Edge", "N,Q,240,421,659,2,3,Marshal Dughan", "N,Q,241,300,600,0,1,Remy", "N,I,295,437,658,0,0,Innkeeper Farley" })
		else
			list("EXPZ", req, args[3] .. ":1", { "P," .. args[3] .. ",0,0,0,Somewhere" })
		end
	elseif cmd == "P" then
		-- Two pages; the second's text comes in two pieces, one of them looking like a number.
		reply("PR:" .. req .. ":" .. args[3] .. ":2:The Kaldorei and the Well of Eternity")
		reply("PD:" .. req .. ":1.Long ago%2C the night elves.$B$BHello $N.;2.It fell in;2. 10000.")
		reply("PE:" .. req)
	elseif cmd == "O" then
		-- Orb of Deception in the bags, Piccolo of the Flaming Fire only in the bank.
		list("O", req, "5", { "1973,1", "13379,0", "4984,2,Hordechar", "38233,5", "6292,1" })
	elseif cmd == "TRPL" then
		-- Tofu (C8): Piccolo of the Flaming Fire is in its trophy slot; the Orb too once put in.
		local rows = { "13379,22,Altchar,1700000000,0" }
		if trophyOrb then table.insert(rows, "1973,11,Tester,1700000100,1") end
		list("TRPL", req, #rows .. ":0:", rows)
	elseif cmd == "TRPD" then
		trophyOrb = args[3] == "1973" and args[4] == "P" and args[5] == "0" and args[6] == "1"
		list("TRPD", req, "0:" .. (trophyOrb and "ok:" or "err:wrong place"), {})
	elseif cmd == "TRPW" then
		trophyOrb = false
		list("TRPW", req, "0:ok:", {})
	elseif cmd == "PVP" then
		-- Tofu (PvP silo build 1): the record, two battlegrounds, a zone, marks, Wintergrasp, the Gurubashi chest, and a Call to Arms weekend.
		list("PVP", req, "13:H", {
			"S,1200,75000,40,10000,612,14,31,8", "W,1,H," .. (fakePvp and fakePvp.war or "0,4320") .. ",0,13,75,1,0," .. (fakePvp and fakePvp.queued or "0"),
			"B,2,489,10,80,0,0,0,0,Warsong Gulch", "B,9,607,71,80,0,0,0,13,Strand of the Ancients",
			"A,0,8", "Z,EP,139,1,0,0,Eastern Plaguelands", "C,20558,20,2,Warsong Gulch Mark of Honor", "C,43589,0,WG,Wintergrasp Mark of Honor",
			"T,0,2,1512,10,6,72,40,41,Tofu Tactics", "M,0,4,1530,72,40,6,1,Zhaal", "M,0,2,1498,70,39,6,0,Velyra", "G,1,0,6000,0,0,0", fakePvp and fakePvp.cta or "V,20,1,90000,Call to Arms: Arathi Basin!,345600",
		})
	elseif cmd == "PVPK" then
		local team = args[3] == "A" and "A" or "H"
		list("PVPK", req, "4:" .. team, {
			"K,1,6,2890,41250,612,8400,75000,14,410,31,980,4,1,0",
			"R,5,1600,19,First Sergeant,452", "R,6,2500,20,Stone Guard,451", "R,7,3500,21,Blood Guard,449,Knight-Lieutenant,472,412479,3,Bucketshell,412478,3,Sir Snips",
			"P,1,19,4,612,8400,3,1,Zhaal", "P,2,19,6,1402,18900,4,0,Grimtusk",
		})
	elseif cmd == "PVPS" then
		reply("PVPSR:" .. req .. ":2:6:" .. (args[4] == "0" and "0" or "1"))
		reply("PVPSE:" .. req)
	elseif cmd == "PVPA" then
		list("PVPA", req, "15:" .. (args[3] or "H") .. ":1", { "X,WS,166,1,1700000000,Zhaal", "X,WS,201,0,0,-", "X,COMBAT,398,1,0,Grimtusk", "X,ANYBG,714,0,0,-", "X,NINETEEN,60018,1,0,Zhaal", "X,HONOR,245,0,0,-", "X,RANK,452,1,0,Zhaal", "X,LEADERS,614,0,0,-", "X,CITIES,388,1,0,Grimtusk", "X,BOUNTIES,60028,0,0,-", "X,GANKERS,60024,1,0,Zhaal", "X,ASSASSINS,60026,0,0,-", "X,ELITES,60027,0,0,-",
			"O,EP,182097,1,1766200000,Zhaal,Eastwall Tower Banner", "O,EP,181899,0,0,-,Northpass Tower Banner" })
	elseif cmd == "PVPM" then
		list("PVPM", req, "2:" .. (args[3] or "H"), { "M,20558,20,64", "M,43589,0,3" })
	elseif cmd == "PVPB" then
		list("PVPB", req, "6:1:" .. (args[3] or "H"), {
			"N,M,Clanker Gankers", "N,A,The Dark Brotherhood",
			"H,M,501,21,1,1,0,1,1,4,2,1700000000,31,Ashenvale,Zhaal,Brannoc",
			"H,M,503,23,1,1,0,1,0,0,0,0,29,-,-,Zorvane",
			"H,A,502,19,4,4,1,0,0,0,1,0,27,-,-,Sylvaris",
			"L,2784,1,1699000000,Zhaal,Ironforge,Magni Bronzebeard",
		})
	elseif cmd == "PVPC" then
		list("PVPC", req, "5", { "P,rank,0,14,6,14", "P,bg,0,50,1,50", "P,arena,0,20,0,20", "P,world,0,30,1,30", "P,bounty,0,10,2,10", "P,bosses,1,5,2,5" })
	elseif cmd == "PVPU" then
		reply("PVPUR:" .. req .. ":1:1:1:1:1:1:" .. (args[3] == "bosses" and args[4] or "1"))
		reply("PVPUE:" .. req)
	elseif cmd == "PVPL" then -- field order as src/JournalTofuPvpBosses.cpp sends it
		list("PVPL", req, "5:" .. args[3], args[3] == "H" and { "L,29611,0,0,-,0,-,0,Stormwind City,King Varian Wrynn", "M,29611,83,5578000,16420,22618,2000", "L,2784,1,1700000000,Grimtusk,3,Morga,0,Ironforge,King Magni Bronzebeard", "M,2784,83,5578000,16420,22618,2000", "S,2784,19135", "S,2784,20686", "S,2784,20685", "L,7999,1,1690000000,Grimtusk,0,-,0,Darnassus,Tyrande Whisperwind", "L,17468,0,0,-,0,-,8,The Exodar,Prophet Velen", "L,7937,0,0,-,0,-,0,Ironforge,High Tinker Mekkatorque" }
			or { "L,4949,0,0,-,0,-,0,Orgrimmar,Thrall", "L,3057,1,1700000000,Zhaal,1,Zhaal,0,Thunder Bluff,Cairne Bloodhoof", "L,10181,0,0,-,0,-,0,Undercity,Lady Sylvanas Windrunner", "L,16802,0,0,-,0,-,8,Silvermoon City,Lor'themar Theron", "L,10540,0,0,-,0,-,0,Orgrimmar,Vol'jin" })
	elseif cmd == "BTYM" then
		reply("BTYMR:" .. req .. ":ok:Ironforge (40%2C 55)")
		reply("BTYME:" .. req)
	elseif cmd == "PVPT" then
		list("PVPT", req, "10", { "D,559,Nagrand Arena", "D,562,Blade's Edge Arena", "D,572,Ruins of Lordaeron", "D,617,Dalaran Sewers", "D,618,The Ring of Valor",
			"C,1,H,4,1,Zhaal", "K,1,2,1604,1550", "B,1,2,22,1766200000", "G,1,559,2,20,12,1766200000,0,0,0,0", "G,1,572,3,5,2,1766200000,0,0,0,0" })
	-- Accomplishments (field order as src/JournalTofuAchievements.cpp, JournalTofuStatistics.cpp, and JournalTofuChallenges.cpp send it).
	elseif cmd == "ACCT" then
		list("ACCT", req, "3", { "C,1,Tester,1,1,0,34,0,3,1", "C,2,Zhaal,2,2,0,80,1,18,0", "C,3,Brannoc,3,2,0,20,0,0,0" })
	elseif cmd == "ACCTW" then
		list("ACCTW", req, "1", { "W,2,1766016000" })
	elseif cmd == "ACHI" and not (overhaul and overhaul.ACHI) then -- an older server: no answer
	elseif overhaul and overhaul[cmd] then
		list(cmd, req, (cmd == "ACHW" or cmd == "ACHC") and (args[3] .. ":1") or tostring(#overhaul[cmd]), overhaul[cmd])
	elseif cmd == "ACH" then
		list("ACH", req, "10", { "60000-60005,12,-,0", "6-7,0,-,0", "610,0,A,0", "611,0,H,0", "700,4,-,0", "701,6,-,0", "900,0,-,9", "1020,0,-,0", "60,1,-,0", "328,1,-,0", "1125,1,-,0", "908,0,A,0", "909,0,H,0", "166,0,-,0", "1786,0,-,0" })
	elseif cmd == "ACHG" then -- the category tree; the test's own: folding is by CategoryPage.lua's rule
		list("ACHG", req, "9", { "C,92,0,1,Achievement_General,General,-", "C,95,0,1,Achievement_BG_winWSG,Player vs. Player,-", "C,81,0,0,Achievement_Level_80,Feats of Strength,-", "C,15246,81,0,Ability_Mount_Drake_Twilight,Rare Mounts,-", "C,15249,81,0,INV_Crown_02,Realm Firsts,Everyone%2C not one.", "C,15253,15249,0,Trade_BlackSmithing,Professions,-", "P,15246,700,700", "P,15246,60000,60003", "P,15253,701,701", "P,15253,60004,60005" })
	elseif cmd == "ACHT" then
		list("ACHT", req, "2", { "610,611", "908,909" })
	elseif cmd == "ACHP" then
		list("ACHP", req, "4", { "7,N,20,1,12,12,1,80,2,80,2,12,80,80", "1020,N,2,3,1,1,1,1,2,1,1,1,1,2", "611,N,50,1,0,0,0,50,2,50,2,0,50,50", "900,N,80,1,3,3,1,5,2,5,2,3,5,5", "908,N,4,4,0,0,0,0,0,0,0,0,0,0", "909,N,4,4,0,0,0,2,2,2,2,0,2,2", "166,N,5,1,3,3,1,5,2,5,2,3,5,5" })
	elseif cmd == "ACHC" then
		if args[3] == "1020" then list("ACHC", req, "1020:3", { "81,15,1,1,0,1", "82,12,0,0,1,1", "83,0,0,0,0,0" })
		elseif args[3] == "909" then list("ACHC", req, "909:2", { "1906,12,0,0,1,1", "1907,0,0,0,0,0" })
		else list("ACHC", req, args[3] .. ":1", { "71,12,12,12,80,80" }) end
	elseif cmd == "ACHL" then
		list("ACHL", req, args[3] .. ":2:2", { "Q,501,9,A,Grateful", "Q,502,0,-,Lost Boots" })
	elseif cmd == "ACHN" then
		list("ACHN", req, "2", { "6,7", "166,201" })
	elseif cmd == "ACHA" then
		list("ACHA", req, "5", { "6,1,1766102400,2,1766016000,1", "611,0,0,2,1766016000,0", "900,0,0,2,1766016000,0", "700,0,0,2,1766016000,0", "60001,3,1766016000,0,0,1", "166,0,0,2,1766016000,0" })
	elseif cmd == "SYNCS" then
		list("SYNCS", req, (syncAuto and "1" or "0") .. ":" .. syncMissing .. ":3", {})
	elseif cmd == "SYNCU" then
		syncAuto = args[4] == "1"
		list("SYNCU", req, args[4], {})
	elseif cmd == "SYNCY" then
		assert(args[3] == "ach" and (args[4] == "now" or args[4] == "auto"), "Sync's request: " .. msg)
		assert(not AlertFrame.events.ACHIEVEMENT_EARNED, "the pop-ups aren't muted while the copies arrive")
		local copied = (args[4] == "now" or syncAuto) and syncMissing or 0
		syncMissing = syncMissing - copied
		list("SYNCY", req, copied .. ":3:0", {})
	elseif cmd == "ACHF" then
		list("ACHF", req, "2", { "610,95,10,For the Alliance", "611,95,10,For the Horde%2C Brothers" })
	elseif cmd == "ACHW" and args[3] == "1020" then
		list("ACHW", req, "1020:3", { "81,57,I,20132,0,0,Arathor Battle Tabard,Vendor,-", "82,57,I,31776,0,0,Consortium Tabard,Vendor,-", "83,57,I,19160,0,0,Contest Winner's Tabard,No source,-" })
	elseif cmd == "ACHW" and args[3] == "909" then
		list("ACHW", req, "909:2", { "1906,27,Q,11339,0,0,Call to Arms: Arathi Basin,-,-", "1907,27,Q,11340,0,0,Call to Arms: Alterac Valley,-,-" })
	elseif cmd == "ACHW" and args[3] == "900" then
		list("ACHW", req, "900:1", { "91,11,Z,3483,80,0,Hellfire Peninsula,-,-" })
	elseif cmd == "ACHW" then
		list("ACHW", req, args[3] .. ":2", { "71,0,U,639,1,1,Edwin,Westfall (30%2C 70),-", "72,8,A,6,0,0,Level 10,-,-" })
	elseif cmd == "TTL" then
		list("TTL", req, "5:120", {
			"1,1,1,H,6,50,A,Private %25s,Level 10,0,1,0,PH,0,0,1766016000,0,1766016000", "15,15,0,H,0,50,H,Scout %25s,-,0,0,2,PH,0,0,0,1766102400,0", "125,90,0,A,6,0,-,Loremaster %25s,Level 10,9,0,2,Q,0,0,0,1766188800,0",
			"42,28,0,X,0,0,-,Gladiator %25s,-,0,0,0,X,0,0,0,0,0", "87,62,0,A,701,0,-,%25s the Dreamwalker,Realm First! Miner,0,0,0,F2,1024,0,0,0,0",
		})
	elseif cmd == "STAT" then
		list("STAT", req, "3", { "60,N,1200,300,1500", "328,G,20000,10000,30000", "1125,M,0,501,501" })
	elseif cmd == "CHL" then
		list("CHL", req, "15:1:60005:0:Rhonin:" .. (takenChallenge and "0" or "1"), {
			"C,0,80,7,0,60000,-1,Hardcore,%25s the Unfallen", "R,0,If you die%2C this character is ", "R,0,dead for good.", "I,0,54218,5", "K,0,Lil Phylactery",
			"C,2,80,5,0,60001,-1,Self-Made,-", "C,14,80,1,0,60006,-1,Exiled,%25s the Unwelcome", "R,14,You are banished from GM Island. No portal will take you there.", "C,10,0,0,50000000,0,-1,Progression,-", "R,10,The world opens up raid tier by raid tier.",
			"T,0,Classic start,Molten Core", "T,1,Molten Core cleared,Onyxia", "T,2,Onyxia cleared,Blackwing Lair",
			"S,1,Tester,0,1,34," .. (takenChallenge and 1 + 2 ^ 14 or 1) .. ",0,0,0,-1", "S,2,Zhaal,1,2,80,1024,1,0,0,1", "S,3,Brannoc,0,2,20,4,0,0,0,-1",
		})
	elseif cmd == "CHLT" then
		if args[3] == "14" then takenChallenge = true end
		reply("CHLTR:" .. req .. ":" .. (args[3] == "14" and "ok:-" or "no:Characters past level 1 can't take a challenge."))
		reply("CHLTE:" .. req)
	elseif cmd == "CHLB" then
		list("CHLB", req, "2", { "L,Hardcore", "L,Progression: Molten Core (stage 0)" })
	elseif cmd == "PVPQ" then
		reply("PVPQR:" .. req .. ":" .. (args[4] == "R" and "team" or "ok"))
		reply("PVPQE:" .. req)
	elseif cmd == "PVPW" then
		reply("PVPWR:" .. req .. ":" .. (fakePvp and fakePvp.join or "early"))
		reply("PVPWE:" .. req)
	elseif cmd == "PVPG" then -- field order as src/JournalTofuPvpFigures.cpp sends it
		list("PVPG", req, "13", { "S,319,3,30,4", "S,320,1,10,2", "S,1501,5,50,6", "D,6,60,8", "J,2,700,7000,900", "J,6,1,2,3", "J,8,40,400,50", "J,9,7,70,9", "P,all,650,3340,120", "P,players,610,2940,70", "P,today,14,21,2", "P,yesterday,31,44,0", "P,honor-today,410,555,60", "P,honor-yesterday,980,1300,0", "H,8400,750000" })
	elseif cmd == "PVPV" and args[4] then
		reply("PVPVR:" .. req .. ":" .. (args[4] == "12784" and "ok:Orgrimmar (40%2C 68)" or "none:-"))
		reply("PVPVE:" .. req)
	elseif cmd == "PVPV" then -- field order as src/JournalTofuPvpSpend.cpp sends it
		list("PVPV", req, "3", args[3] == "H" and { "V,900044,20,0,0,GM Island,Perrin Gravecamp,Twink Buffs", "V,12784,5,0,0,Orgrimmar,Raider Bork,War Mount Quartermaster", "V,34043,51,1,13,Orgrimmar,Doris Volanthius,Veteran Armor Quartermaster" } or { "V,33915,129,0,0,Dalaran,Nargle Lashcord,Veteran Arena Vendor" })
	elseif cmd == "PVPF" then
		reply("PVPFR:" .. req .. ":1:Bip Nigstrom%2C 40 yards away")
		reply("PVPFE:" .. req)
	elseif cmd == "PVPY" then
		reply("PVPYR:" .. req .. ":1:2")
		reply("PVPYE:" .. req)
	-- Gear, Bounty, and Professions (field order as src/JournalTofuGear.cpp, JournalTofuBounty.cpp, and JournalTofuProfessions.cpp send it).
	elseif cmd == "GEAR" then
		list("GEAR", req, "5:1", { "C,1,R,1,0,1,0,8,8,1,Tier 1,Battlegear of Might", "C,2,R,1,2,64,0,8,3,1,Tier 1,The Earthfury", "C,3,R,1,1,2,0,8,0,1,Tier 1,Lawbringer Armor", "C,4,R,2,0,1,3,8,2,1,Tier 2,Battlegear of Wrath", "C,5,R,3,0,128,9,8,0,1,Tier 5,Tirisfal Regalia" })
	elseif cmd == "GEARC" then
		list("GEARC", req, args[3] .. ":1", { "V,0,66,4,-", "P,0,1,16866,1,0,2,1,-" })
	-- The Stable (field order as src/JournalTofuCollectStable.cpp sends it); its own test is tools/stable_test.lua.
	elseif cmd == "STB" then
		list("STB", req, "0:0:0:0:0:-", {})
	elseif cmd == "STBL" then
		list("STBL", req, nil, { "L,2000001,2,0,0,1,308,Tiger%3A white", "L,1000002,1,8,0,1,639,Wolf%3A black", "O,2000001,9,H,Zhaal,Noodle" })
	elseif cmd == "STBW" then
		list("STBW", req, args[3], { "C,0,308,20,21,0,0,Test Tiger,Westfall,0" })
	elseif cmd == "BTY" then
		list("BTY", req, "3:2:1:0:0:2:1:1:4:1", { "G,1,R,O,40,0,2,1,0,Westfall,Eastern Kingdoms", "G,2,C,O,12,0,2,1,1,Elwynn Forest,Eastern Kingdoms", "G,3,W,O,16,0,4,1,0,Azshara,Kalimdor" })
	elseif cmd == "BTYG" then
		list("BTYG", req, args[3], args[3] == "1" and { "1,519,4,15,15,0,1,3,1766200000,0,1,1,0,Slark,-,Altchar,1766100000,-,0", "1,1424,4,15,15,9,0,0,0,0,1,1,0,Master Digger,-,-,0,-,0" }
			or args[3] == "3" and { "3,6109,3,60,60,0,33,0,0,0,1,1,0,Azuregos,-,Hordechar,1766100000,-,0", "3,6110,3,60,60,0,49,0,0,0,1,1,0,Twice Slain,-,Hordechar,1766100000,-,0" } or { "2,721,0,1,1,0,5,1,1766200000,1766200000,9,9,0,Rabbit,-", "2,883,0,1,1,0,0,0,0,0,9,9,0,Deer,-" })
	elseif cmd == "PROF" then
		list("PROF", req, "1:3", { "S,171,120,150,3,1,Alchemy" })
	elseif cmd == "PROFL" then
		list("PROFL", req, args[3], { "R,2330,118,1,1,55,95,5,0,0,2447*1", "R,2337,858,1,55,85,125,0,0,34,118*1", "R,28590,22861,1,335,350,370,2,8,2,22786*3" })
	else
		print("  !! unknown command " .. cmd)
	end
end

local function tick(seconds)
	for _ = 1, math.ceil(seconds / 0.05) do
		now = now + 0.05
		for _, f in ipairs(allFrames) do
			if f.__shown and f.__scripts.OnUpdate then
				local ok, err = pcall(f.__scripts.OnUpdate, f, 0.05)
				if not ok then report("OnUpdate", err) end
			end
		end
		while #outbox > 0 do serve(table.remove(outbox, 1)) end
		while #petLoot.outbox > 0 do
			local msg = table.remove(petLoot.outbox, 1)
			table.insert(petLoot.sent, msg)
			if petLoot.online then
				local spell = msg:match("^S:(%d+)$")
				if spell then petLoot.pick = tonumber(spell) end
				fire("CHAT_MSG_ADDON", "PETLOOT", "A:" .. petLoot.pick, "WHISPER", "Tester")
			end
		end
	end
end

local function step(name, fn)
	print("== " .. name)
	local ok, err = xpcall(fn, debug.traceback)
	if not ok then errors = errors + 1; print("ERROR: " .. err) end
	tick(0.5)
end

-- The labels of the sub-tabs beside the one shown ask the server on their own (J.ProvideProgress), which would mix with the requests most steps check: on only in the steps that test them.
local backgroundProgress = false

function AchievementAlertFrame_OnClick() error("the stock achievement window opened") end   -- FrameXML has it before any addon loads
for line in io.lines(dir .. "/Journal.toc") do
	if line:match("%.lua$") then
		local chunk, err = loadfile(dir .. "/" .. line)
		if not chunk then report("load " .. line, err) else
			local ok, e = pcall(chunk, "Journal", {})
			if not ok then report("run " .. line, e) end
		end
		if line == "Frame.lua" then
			local provide = Journal.ProvideProgress
			Journal.ProvideProgress = function (key, fn) provide(key, function (fresh) if backgroundProgress then fn(fresh) end end) end
			local reportProgress = Journal.ReportProgress
			Journal.ReportProgress = function (key, view, done, total, tip, sides)
				if type(sides) == "function" and not backgroundProgress then sides = nil end
				return reportProgress(key, view, done, total, tip, sides)
			end
		end
	end
end

local J = Journal
local function find(pred)
	for _, f in ipairs(allFrames) do if pred(f) then return f end end
end
-- The text of a sub-tab on screen, its color codes left out: "Mounts (1/3, 33%)".
local function subLabel(name)
	local f = find(function (x) return x.__kind == "Button" and x.__parent == Journal.subBar and x:IsVisible() and (x.__text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):find("^" .. name) end)
	return f and f.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or "not shown"
end

local function findAll(pred)
	local out = {}
	for _, f in ipairs(allFrames) do if pred(f) then table.insert(out, f) end end
	return out
end
local function textShown(pattern)
	return find(function (f) return f.__kind == "FontString" and f.__text:find(pattern) and f:IsVisible() end)
end
local function buttonShown(text)
	return find(function (f) return f.__kind == "Button" and f.__text == text and f:IsVisible() end)
		or find(function (f) return f.__kind == "Button" and rawget(f, "__fs") and f.__fs.__text == text and f:IsVisible() end)
end

-- A row of a page's sidebar, by its id.
local function railRow(id)
	return find(function (f) return f.__kind == "Button" and type(rawget(f, "category")) == "table" and f.category.id == id and f:IsVisible() end)
end
local function clickRail(id)
	local b = assert(railRow(id), "no sidebar row " .. tostring(id))
	b.__scripts.OnClick(b)
	tick(0.5)
	return b
end

step("login, hello, key binding", function ()
	fire("ADDON_LOADED", "Journal")
	fire("PLAYER_LOGIN")
	tick(4)
	assert(J.serverReady, "no HELLO answer")
	assert(J.state == 3, "era state not read")
	assert(J.Has(J.HELLO_PROGRESSION), "progression flag not read")
	assert(bindings["SHIFT-J"] == "JOURNAL_TOGGLE", "Shift-J was not bound")
	assert(disabledAddon == "DungeonJournal", "the old DungeonJournal addon was not turned off")
end)

step("open the journal: classic dungeons", function ()
	J.Toggle()
	tick(1)
	assert(JournalFrame:IsShown(), "window not shown")
	assert(counts.D == 1, "instance list not asked once")
	assert(textShown("^Deadmines$") and textShown("^Scarlet Monastery$"), "classic dungeon tiles missing")
	assert(not textShown("^Naxxramas$"), "a raid shows among the dungeons")
	assert(find(function (f) return f.__kind == "Texture" and f.__portrait == "Interface\\LFGFrame\\LFGIcon-DEADMINES"
		and f:IsVisible() end), "Deadmines tile has no Dungeon Finder icon")
	assert(find(function (f) return f.__kind == "Texture" and f.__texture == "Interface\\LFGFrame\\UI-LFG-BACKGROUND-DEADMINES"
		and f:IsVisible() end), "Deadmines tile has no Dungeon Finder art")
	if DragonUI then
		-- DragonUI's resize hook hands a strip that isn't the character panel's to _duiRelayout,
		-- which has to resize every tab and keep the strip inside the window.
		local tab = JournalFrameTab1
		assert(type(tab._duiRelayout) == "function", "journal tabs have no DragonUI relayout")
		local before1, before2 = JournalFrameTab1.__reskinned, JournalFrameTab2.__reskinned
		tab._duiRelayout()
		assert(JournalFrameTab1.__reskinned > before1 and JournalFrameTab2.__reskinned > before2,
			"relayout didn't resize every tab")
	end
end)

step("raids tab: 40 player Naxxramas under classic, locked by era", function ()
	J.Show({ raids = true })
	tick(0.5)
	assert(textShown("^Naxxramas$"), "Naxxramas missing from classic raids")
	assert(textShown("Progression stage 6"), "era lock not shown")
	J.Show({ tier = 2 })
	tick(0.5)
	assert(textShown("^Naxxramas$"), "Naxxramas missing from Wrath raids")
	assert(textShown("Progression stage 13"), "Wrath era lock not shown")
end)

step("open Deadmines: bosses, rares, overview, lockout and requirements", function ()
	J.OpenInstance(6)
	tick(1)
	assert(J.view.page == "instance" and J.view.tier == 0, "didn't move to the instance under its tier")
	assert(textShown("^Edwin VanCleef$") and textShown("^Mr. Smite$"), "boss rows missing")
	assert(textShown("^Rares$") and textShown("^Miner Johnson$"), "rares section missing")
	assert(textShown("Difficulty"), "instance overview missing")
	assert(textShown("saved, 1/2 defeated"), "lockout not shown: bit 6 is VanCleef")
	assert(textShown("Carry Unsent Letter"), "requirement missing")
	assert(textShown("Drops from Edwin VanCleef"), "requirement's source missing")
	assert(textShown("Optional shortcut: complete the quest Blackhand's Command"), "optional shortcut missing")
	assert(textShown("Starts from the item Blackhand's Command, which drops from Edwin VanCleef"), "shortcut quest's item missing")
	assert(textShown("1 to pick up"), "quest summary missing")
end)

step("entrance on the map, requirement pointers", function ()
	local asked = {}
	for _, b in ipairs(findAll(function (f)
		return f.__kind == "Button" and f:IsVisible() and (f.__text == "Show on map" or (rawget(f, "__fs") and f.__fs.__text == "Show on map"))
	end)) do
		b.__scripts.OnClick(b)
		tick(0.5)
		asked[sent[#sent]:gsub("^M:%d+:", "")] = true
	end
	assert(asked["E:6"], "entrance flag not asked")
	local boss = buttonShown("Show boss")
	assert(boss, "the requirement's boss can't be opened")
end)

step("boss: overview, abilities", function ()
	J.Show({ boss = 6, tab = "overview" })
	tick(1)
	assert(textShown("3,500 health"), "boss health missing")
	assert(textShown("Defeated this lockout"), "kill not shown")
	-- The 3.3.5 client draws a model inside a scroll frame in the wrong place.
	local model = find(function (f) return f.__kind == "DressUpModel" and f:IsVisible() end)
	assert(model, "boss model not shown")
	local p = model:GetParent()
	while p do
		assert(p.__kind ~= "ScrollFrame", "boss model sits inside a scroll frame")
		p = p:GetParent()
	end
	J.Show({ tab = "abilities" })
	tick(0.5)
	assert(textShown("^Arcane Explosion$"), "ability missing")
	assert(textShown("Interruptible") and textShown("Magic"), "ability tags missing")
	assert(not textShown("^Hidden Trigger$"), "a spell without description was listed")
	assert(textShown("^Add: Defias Companion$") and textShown("Knockback"), "add missing")
	assert(textShown("1.5 sec"), "cast time missing")
	assert(textShown("^Berserk$") and textShown("Increases attack speed by 150%%"), "server description not shown")
	assert(textShown("Enrage timer: 10 min"), "enrage timer not on its ability")
	assert(textShown("^Hard Enrage$") and textShown("Cast 5 min into the fight"), "enrage row for an unlisted spell missing")
	assert(textShown("^Shadow Prison$") and textShown("Spread out, or else."), "note missing")
	assert(textShown("Important") and textShown("Tank"), "role flags missing")
	assert(not textShown("^Blank Mechanic$"), "a spell with an empty server text was listed")
	local row = find(function (f) return f.__kind == "Button" and rawget(f, "spell") == 7777 and f:IsVisible() end)
	row.__scripts.OnEnter(row)
	local found = false
	for _, l in ipairs(tipLines) do if l:find("attack speed") then found = true end end
	assert(found, "server description not in the tooltip")
	J.Show({ tab = "overview" })
	tick(0.5)
	assert(textShown("Berserk|r after 10 min"), "enrage timer not on the overview")
	assert(textShown("Also rewards:|r Gives a Defias Coin"), "boss reward missing")
	assert(buttonShown("Abilities (4)"), "ability count should include server-described ones")
end)

step("loot: warrior filter, slots, links", function ()
	J.Show({ tab = "loot" })
	tick(0.5)
	assert(textShown("^Cruel Barb$"), "weapon missing")
	assert(textShown("^Smite's Plate$") == nil, "plate below level 40 shown to a warrior (wants mail)")
	assert(textShown("^Cape of the Brotherhood$"), "cloak missing")
	assert(textShown("^17%%$") and textShown("^100%%$"), "drop chance missing")
	assert(textShown("4 of 6 items"), "filtered count missing")
	assert(textShown("^Leggings of the Fallen Defender$") and textShown("^Token$"), "warrior token missing")
	assert(not textShown("^Mage Blade$"), "a mage-only sword shown to a warrior")
	local token = find(function (f) return f.__kind == "Button" and rawget(f, "data") and f.data.item == 29767 and f:IsVisible() end)
	token.__scripts.OnEnter(token)
	tick(0.5)
	local lines = table.concat(tipLines, "\n")
	assert(counts.K == 1, "token results not asked")
	assert(lines:find("Turns into:") and lines:find("Warbringer Legguards"), "token results missing: " .. lines)
	assert(not lines:find("Legwraps of the Avatar"), "another class's token result shown")
	JournalCharDB.lootClass = false
	J.ctx.inst = J.Instance(6)
	J.RefreshPage()
	tick(0.5)
	assert(textShown("^Smite's Plate$") and textShown("^Mage Blade$"), "All classes didn't show everything")
	local row = find(function (f) return f.__kind == "Button" and rawget(f, "data") and f.data.item == 5191 and f:IsVisible() end)
	modified.CHATLINK = true
	row.__scripts.OnClick(row)
	modified.CHATLINK = nil
	assert(inserted and inserted:find("Cruel Barb"), "Shift-click didn't link")
	row.__scripts.OnEnter(row)
	-- Shift-compare waits until the worn gear is cached: the 3.3.5 client crashes otherwise.
	local compares = 0
	GameTooltip_ShowCompareItem = function () compares = compares + 1 end
	worn[16] = 12345
	modified.SHIFT = true
	tick(0.2)
	assert(compares == 0, "compared against worn gear the client hasn't cached")
	items[12345] = { "Worn Blade", 2 }
	tick(0.2)
	assert(compares == 1, "no compare once the worn gear was cached")
	modified.SHIFT = nil
	worn[16] = nil
	GameTooltip_ShowCompareItem = function () end
	JournalCharDB.lootSlot = "back"
	J.RefreshPage()
	tick(0.5)
	assert(textShown("^Cape of the Brotherhood$") and not textShown("^Cruel Barb$"), "slot filter")
	JournalCharDB.lootSlot = nil
end)

step("every boss's loot", function ()
	local from = #sent
	J.Show({ boss = false, tab = "loot" })
	tick(0.5)
	local asked = false
	for i = from + 1, #sent do if sent[i]:match("^L:%d+:6:all:0$") then asked = true end end
	assert(asked, "every-boss loot not asked")
	assert(textShown("Edwin VanCleef|r"), "boss name missing from every-boss rows")
end)

step("quests: status, rewards, objectives, map flag", function ()
	J.Show({ tab = "quests" })
	tick(0.5)
	assert(textShown("The Defias Brotherhood"), "quest missing")
	assert(textShown("Needs level 22"), "low-level state missing")
	assert(textShown("Starts from Unsent Letter"), "item starter missing")
	assert(textShown("2,650 XP"), "XP missing")
	local row = find(function (f) return f.__kind == "Button" and rawget(f, "quest") and f.quest.id == 166 and f:IsVisible() end)
	row.__scripts.OnClick(row)
	tick(0.5)
	assert(textShown("bring his head to Tester"), "objectives missing or $N not filled")
	assert(textShown("Slay Edwin VanCleef"), "kill objective missing")
	local map = buttonShown("Show source on map")
	assert(map, "no giver map button")
	map.__scripts.OnClick(map)
	tick(0.5)
	assert(sent[#sent]:match("^M:%d+:Q:166$"), "giver flag not asked")
	JournalCharDB.hideDoneQuests = true
	J.RefreshPage()
	tick(0.5)
	assert(not textShown("Red Silk Bandanas"), "done quest not hidden")
end)

step("search: instances, bosses, loot", function ()
	J.searchBox:SetFocus()
	J.searchBox:SetText("vanc")
	J.searchBox.__scripts.OnTextChanged(J.searchBox)
	tick(1)
	assert(sent[#sent]:match("^F:%d+:vanc$"), "search not sent: " .. sent[#sent])
	local item = find(function (f) return f.__kind == "Button" and rawget(f, "item") == 5191 and f:IsVisible() end)
	assert(item, "loot result missing")
	item.__scripts.OnClick(item)
	tick(0.5)
	assert(J.view.tab == "loot" and J.view.boss == 6, "result didn't open the boss's loot")
end)

step("Naxxramas: 40 player tab under classic", function ()
	J.OpenInstance(159, { variant = 101 })
	tick(0.5)
	assert(J.view.tier == 0 and J.view.variant == 101, "40 player tab not picked")
	assert(textShown("locked: progression stage 6"), "40 player lock missing")
	local menu = buttonShown("40 Player")
	assert(menu, "difficulty menu doesn't show the 40 player tab")
	menu.__scripts.OnClick(menu)
	assert(lastMenu and #lastMenu == 1 and lastMenu[1].text:find("40 Player"), "classic tier offers non-classic tabs")
end)

step("open inside an instance jumps to it", function ()
	JournalFrame:Hide()
	J.Show({ page = "home" })
	inInstance = true
	J.Toggle()
	tick(1)
	assert(J.view.page == "instance" and J.view.instance == 159 and J.view.variant == 101, "didn't open on the current instance")
	inInstance = false
end)

step("cache: no second instance list with the same stamp", function ()
	local before = counts.D
	JournalFrame:Hide()
	fire("PLAYER_LOGIN")
	tick(4)
	J.Toggle()
	tick(1)
	assert(counts.D == before, "instance list asked again with an unchanged stamp")
end)

step("realm without the module: the echo isn't an answer", function ()
	local noServer = false
	J.On("NO_SERVER", function () noServer = true end)
	J.serverReady = false
	echoOnly = true
	J.SayHello()
	tick(7)
	assert(not J.serverReady, "the echoed HELLO passed for the server's answer")
	assert(noServer, "NO_SERVER didn't fire")
	echoOnly = false
	J.SayHello()
	tick(1)
	assert(J.serverReady, "HELLO after the module came back")
end)

step("mounts tab: catalog, collected first, owned count", function ()
	JournalFrame:Hide()
	SlashCmdList.JOURNALMOUNTS()
	tick(1)
	assert(J.view.section == "mounts", "/mounts didn't open the Mounts tab")
	assert(counts.C == 1 and sent[#sent - 0]:match("^[COWT]"), "catalog not asked")
	assert(textShown("This character: |cffffffff1|r / 3"), "collected count wrong (the unknown spell must not count)")
	assert(textShown("^Black Stallion$") and textShown("^Brown Horse$") and textShown("^Blue Wind Rider$"), "mount rows missing")
	assert(textShown("Progression stage 8"), "era lock on the wind rider missing")
	assert(textShown("Vendor: Katie Hunter"), "sources of the first (collected) mount not shown")
	if DragonUI then
		-- DragonUI's grip follows the slider, not the OnVerticalScroll the list sets after skinning it.
		local bar = find(function (f) return f.__kind == "Slider" and f:IsVisible()
			and (rawget(f, "__parent").__name or ""):find("CollectionScroll") end)
		assert(bar, "no collection scroll bar")
		local before = rawget(bar.__parent, "__thumbSynced") or 0
		bar:SetValue(40)
		assert((rawget(bar.__parent, "__thumbSynced") or 0) > before, "DragonUI scroll grip not moved by scrolling")
	end
end)

step("mount sources: cost, boss link, quest, achievement, trainer, note, more", function ()
	assert(textShown("and %d+ more") and not textShown("40 Player"), "Where to get it isn't folded to its first source")
	local pane = find(function (f) return rawget(f, "fold") and f:IsVisible() end)
	pane.fold.__scripts.OnClick(pane.fold)
	assert(JournalDB.sourcesOpen, "a click didn't unfold it")
	assert(textShown("Boss: Edwin VanCleef"), "boss source missing")
	assert(textShown("40 Player"), "the difficulty a boss drops it on is missing")
	assert(textShown("from a trainer"), "where a crafted one's recipe comes from is missing")
	assert(textShown("Quest: The Defias Brotherhood"), "quest source missing")
	local questLines = findAll(function (f) return f.__kind == "FontString" and f.__text == "Quest: The Defias Brotherhood" and f:IsVisible() end)
	assert(#questLines == 1, "a quest's versions are listed apart: " .. #questLines)
	assert(textShown("from Gryan Stoutmantle") and not textShown("Horde Giver"), "not the character's faction's version")
	assert(textShown("^from Gryan Stoutmantle, Westfall, level 22 %- "), "a quest both factions have is marked with one")
	assert(textShown("Achievement: Leeroy!"), "achievement source missing")
	assert(textShown("Trainer: Paladin trainers") or textShown("Trainer: "), "trainer source missing")
	assert(textShown("Ask a GM, nicely."), "note missing")
	assert(textShown("and 3 more vendors"), "more row missing")
	assert(textShown("Coin Shop: 180"), "coin shop source missing")
	assert(textShown("you have 34 %(%+5 in your bags%)"), "coins in hand not filled in from T: " .. tostring(sent[#sent]))
	assert(textShown("Black Market: Mister Chu") and textShown("Up for bid now: 6500"), "Black Market source or its auction missing")
	assert(textShown("Guild Vendor: Mirabel Ashford") and textShown("guild level 20, Exalted with your guild"),
		"guild vendor source missing")
	assert(textShown("%(about 1 in 67 kills%)"), "drop chance not put in plain words")
	assert(counts.T and counts.T >= 1, "live coin shop / auction info not asked")
	local vendor = find(function (f) return f.__kind == "Button" and rawget(f, "source") and f.source.kind == "V" and f:IsVisible() end)
	vendor.__scripts.OnClick(vendor)
	tick(0.5)
	assert(sent[#sent]:match("^M:%d+:S:M:470:0$"), "vendor map flag not asked: " .. sent[#sent])
	assert(textShown("Flagged on your map"), "map flag answer not shown")
	local boss = find(function (f) return f.__kind == "Button" and rawget(f, "source") and f.source.kind == "D" and f:IsVisible() end)
	boss.__scripts.OnClick(boss)
	tick(1)
	assert(J.view.section == "dungeons" and J.view.instance == 6 and J.view.boss == 6 and J.view.tab == "loot"
		and J.view.variant == 0, "boss source didn't open the dungeon journal on its loot and difficulty")
end)

step("mounts: summon, filters, search", function ()
	J.OpenSection("mounts")
	tick(0.5)
	local summon = buttonShown("Summon")
	assert(summon, "no Summon button for a collected mount")
	-- Above the model (a sibling at the pane's level + 1), or the model's drag handler gets the click.
	assert(summon:GetFrameLevel() > summon:GetParent():GetFrameLevel() + 1, "Summon button not above the model")
	summon.__scripts.OnClick(summon)
	assert(called == "MOUNT:1", "CallCompanion not called")
	local model = find(function (f) return f.__kind == "DressUpModel" and f:IsVisible() and f.__creature == 308 end)
	assert(model and model:GetModel() ~= "", "collected mount has no model")
	assert(not (model.lockLayer and model.lockLayer:IsVisible()), "a collected mount shows the padlock")
	-- One you haven't collected: still previewed, dimmed and locked, once the client has the creature.
	local horse = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == 458 and f:IsVisible() end)
	horse.__scripts.OnClick(horse)
	tick(0.2)
	assert(model.__creature == 284 and model:IsVisible(), "an uncollected mount isn't previewed")
	assert(model.lockLayer and model.lockLayer:IsVisible(), "no padlock on an uncollected mount")
	assert(model.lockLayer:GetFrameLevel() > model:GetFrameLevel(), "padlock under the model")
	assert(not buttonShown("Summon"), "Summon offered for an uncollected mount")
	picked = nil
	horse.__scripts.OnDragStart(horse)
	assert(picked == nil, "dragging an uncollected mount picked something up")
	-- SetCreature never queries a creature the client lacks: the addon asks the server for it.
	tick(1)
	assert(creatureRecordsSent[284] == 1, "the uncached creature's record wasn't asked for")
	assert(not creatureRecordsSent[308], "asked for a creature the client already had")
	assert(model:GetModel() ~= "" and model.__ambient == 0.3, "the uncollected mount didn't load dimmed")
	local stallion = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == 470 and f:IsVisible() end)
	stallion.__scripts.OnClick(stallion)
	tick(0.2)
	assert(model.__creature == 308 and not model.lockLayer:IsVisible() and model.__ambient == 0.7, "back on a collected one: still locked")
	-- The view: every mount starts from its fit, whatever was done to the one before.
	assert(JournalDB.modelViews == nil, "views are saved again")
	local fit = model.__scale
	model.__scripts.OnMouseWheel(model, -1)
	assert(model.__scale < fit, "the wheel didn't zoom out")
	horse.__scripts.OnClick(horse)
	tick(0.2)
	assert(model.__creature == 284 and model.__scaleAtLoad == 1 and model.__scale == fit, "the next mount didn't load from neutral")
	stallion.__scripts.OnClick(stallion)
	tick(0.2)
	assert(model.__creature == 308 and model.__scaleAtLoad == 1 and model.__scale == fit, "it kept the last zoom")
	model.__scripts.OnMouseWheel(model, -1)
	model.__scripts.OnMouseDown(model, "MiddleButton")
	assert(model.__scale == fit, "a middle click didn't reset it")
	-- Closed window, an event refreshes the page: nothing loads, and the next show does.
	model.__scripts.OnHide(model)
	model.__shown = false
	model.__creature = nil
	J.ShowCreature(model, 308)
	assert(model.__creature == nil and not model.shownEntry, "a hidden model loaded")
	model.__shown = true
	J.ShowCreature(model, 308)
	assert(model.__creature == 308 and model.__scaleAtLoad == 1 and model.__scale == fit, "showing it again lost the fit")
	-- Dragged to an action bar: the companion, as the stock Mounts tab hands it over.
	stallion.__scripts.OnDragStart(stallion)
	assert(picked == "MOUNT:1", "dragging a collected mount didn't pick it up: " .. tostring(picked))
	-- The selected one's big icon in the detail pane drags the same way.
	local iconDrag = find(function (f)
		return f.__kind == "Button" and f:GetParent() == model:GetParent() and f.__scripts.OnDragStart and f:IsVisible()
	end)
	assert(iconDrag, "the detail pane's icon can't be dragged")
	picked = nil
	iconDrag.__scripts.OnDragStart(iconDrag)
	assert(picked == "MOUNT:1", "dragging the detail icon didn't pick the mount up: " .. tostring(picked))
	J.SetFilterShown("mounts", "collected", false)
	assert(not textShown("^Black Stallion$") and textShown("^Brown Horse$"), "collected filter")
	J.SetFilterShown("mounts", "collected", true)
	J.SetFilterShown("mounts", "ground", false)
	assert(textShown("^Blue Wind Rider$") and not textShown("^Brown Horse$"), "flying filter")
	J.SetFilterShown("mounts", "ground", true)
	-- What nothing gives is left out (and out of the count) until asked for.
	assert(not textShown("^Twilight Witch's Sweeper$") and textShown("This character: |cffffffff1|r / 3"),
		"an unobtainable mount listed by default")
	J.SetFilterShown("mounts", "unobtainable", true)
	assert(textShown("^Twilight Witch's Sweeper$") and textShown("This character: |cffffffff1|r / 4"), "Show unobtainable")
	J.SetFilterShown("mounts", "unobtainable", false)
	assert(next(JournalCharDB.filters.mounts) == nil, "a choice back at its default is still saved")
end)

step("goal tracker: set, where to go, kills, collected", function ()
	J.OpenSection("mounts")
	tick(0.5)
	local horse = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == 458 and f:IsVisible() end)
	horse.__scripts.OnClick(horse)
	tick(0.2)
	local set = buttonShown("Set as goal")
	assert(set, "no Set as goal button on an uncollected mount")
	assert(set:GetFrameLevel() > set:GetParent():GetFrameLevel() + 1, "Set as goal under the model")
	set.__scripts.OnClick(set)
	tick(1)
	assert(JournalCharDB.goal and JournalCharDB.goal.id == 458, "goal not saved")
	assert(buttonShown("Stop tracking"), "button doesn't offer to stop tracking")
	assert(JournalGoalTracker and JournalGoalTracker:IsVisible(), "tracker not shown")
	assert(textShown("^Goal: mount$") and textShown("Vendor: Katie Hunter"), "tracker doesn't say where to go")
	assert(textShown("Gold: 30"), "tracker has no gold progress for a vendor")
	-- Kills of a creature that drops it count (a party kill of Edwin VanCleef, 639 = 0x00027F).
	fire("COMBAT_LOG_EVENT_UNFILTERED", 0, "PARTY_KILL", "0x0000000000000001", "Tester", 0x511, "0xF13000027F000042", "Edwin VanCleef", 0xa48)
	fire("COMBAT_LOG_EVENT_UNFILTERED", 0, "PARTY_KILL", "0x0000000000000009", "Stranger", 0x548, "0xF13000027F000043", "Edwin VanCleef", 0xa48)
	assert(JournalCharDB.goal.kills == 1, "kill count wrong: " .. tostring(JournalCharDB.goal.kills))
	-- Clicking the tracker opens the journal on it, whatever the search box holds.
	JournalFrame:Hide()
	JournalGoalTracker.__scripts.OnClick(JournalGoalTracker, "LeftButton")
	tick(0.5)
	assert(JournalFrame:IsShown() and J.view.section == "mounts", "tracker click didn't open the Mounts tab")
	-- Learning it ends the goal.
	table.insert(companions.MOUNT, { 284, "Brown Horse", 458, "Interface\\Icons\\M", false })
	fire("COMPANION_LEARNED")
	tick(1)
	assert(JournalCharDB.goal == nil, "goal not cleared once collected")
	assert(not JournalGoalTracker:IsVisible(), "tracker still up")
	assert(played == "LEVELUPSOUND", "no cheer")
	table.remove(companions.MOUNT)
	fire("COMPANION_LEARNED")
	tick(1)
end)

step("mounts: sort by newest and oldest, open on a new one", function ()
	-- The Black Stallion was there at login (dated 0); the Brown Horse is learned now.
	local at = JournalDB.acquired and JournalDB.acquired.Evermore and JournalDB.acquired.Evermore.mounts
	assert(at and at.at[470] == 0, "a mount had at login isn't dated as before the count")
	tick(5)
	table.insert(companions.MOUNT, { 284, "Brown Horse", 458, "Interface\\Icons\\M", false })
	fire("COMPANION_LEARNED")
	tick(1)
	assert((at.at[458] or 0) > 0, "a mount learned while playing isn't dated")
	local catalog
	J.LoadCatalog("mounts", function (c) catalog = c end)
	local function first() return (J.FilteredEntries("mounts", catalog, ""))[1].id end
	assert(first() == 470, "by name: Black Stallion first")
	J.SetCollectionSort("mounts", "newest")
	assert(first() == 458, "newest first: the Brown Horse should lead")
	J.SetCollectionSort("mounts", "oldest")
	assert(first() == 470, "oldest first: the Black Stallion should lead")
	local list = J.FilteredEntries("mounts", catalog, "")
	assert(not list[#list].mine, "an uncollected one sorted above a collected one")
	J.SetCollectionSort("mounts", nil)
	-- The order has a button of its own beside the search box.
	local sort = buttonShown("Name")
	sort.__scripts.OnClick(sort)
	local offered = {}
	for _, item in ipairs(lastMenu or {}) do offered[item.text] = item end
	assert(offered["Sort by"] and offered["Newest first"] and offered["Oldest first"], "no Sort by button")
	offered["Newest first"].func()
	assert(J.CollectionSort("mounts") == "newest" and buttonShown("Newest"), "picking Newest first didn't set the sort")
	J.SetCollectionSort("mounts", nil)
	-- LearnedAlert's toast: the journal opens on it, scrolled to it, past a filter that hid it.
	JournalFrame:Hide()
	J.SetFilterShown("mounts", "collected", false)
	local scroll = find(function (x) return x.__kind == "ScrollFrame" and (x.__name or ""):find("CollectionScroll") end)
	scroll.__offset = 3
	assert(Journal.ShowCollection("MOUNT", 458), "ShowCollection refused")
	tick(0.5)
	assert(JournalFrame:IsShown() and J.view.section == "mounts", "the toast didn't open the Mounts tab")
	assert(J.FilterShown("mounts", "collected"), "the collected filter still hides the new mount")
	assert(JournalCharDB.collectionSelected.mounts == 458, "the new mount isn't selected")
	assert(textShown("^Brown Horse$") and FauxScrollFrame_GetOffset(scroll) == 0, "the list wasn't scrolled to it")
	assert(not Journal.ShowCollection("nothing", 1), "an unknown kind was accepted")
	table.remove(companions.MOUNT)
	fire("COMPANION_LEARNED")
	tick(1)
end)

if DragonUI then
	step("mounts with DragonUI: its row plates, backdrop, favourites, random favourite", function ()
		local CO = DragonUI.Collections
		-- A second mount owned for this step, so favourites have something to jump ahead of.
		companions.MOUNT[2] = { 284, "Brown Horse", 458, "Interface\\Icons\\H", false }
		J.Fire("COMPANIONS")
		J.OpenSection("mounts")
		tick(0.5)
		local function row(id)
			return find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == id and f:IsVisible() end)
		end
		local function firstRow()
			return findAll(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f:IsVisible()
				and rawget(f, "star") ~= nil end)[1]
		end
		assert(find(function (f) return f.__kind == "Texture" and f.__texture == CO.TEX.rows and f:IsVisible() end),
			"list rows don't wear DragonUI's plates")
		assert(find(function (f) return f.__kind == "Texture" and f.__texture == CO.TEX.modelBg and f:IsVisible() end),
			"no DragonUI backdrop behind the selected mount")
		assert(not find(function (f) return f.__kind == "Texture" and f.__texture == "Interface\\LFGFrame\\UI-LFG-BACKGROUND-QUESTPAPER"
			and f:IsVisible() end), "the stock model backdrop still shows")
		assert(firstRow().entry.id == 470, "Black Stallion should lead before any favourite")
		local horse = row(458)
		horse.__scripts.OnClick(horse)
		tick(0.2)
		local star = find(function (f) return f.__kind == "Button" and type(rawget(f, "tex")) == "table"
			and f.tex.__texture == CO.TEX.favorite and f:IsVisible() end)
		assert(star, "no favourite star for a collected mount")
		assert(not horse.star:IsVisible(), "row starred before it was a favourite")
		star.__scripts.OnClick(star)
		tick(0.2)
		assert(CO.favorites.MOUNT[284], "the star didn't set DragonUI's favourite (keyed by the companion's creature)")
		assert(firstRow().entry.id == 458 and firstRow().star:IsVisible(), "the favourite isn't first with a star")
		local rider = row(32244)
		rider.__scripts.OnClick(rider)
		tick(0.2)
		assert(not star:IsVisible(), "an uncollected mount offers the favourite star")
		local caption = find(function (f) return f.__kind == "FontString" and f.__text == "Random favorite" and f:IsVisible() end)
		assert(caption, "no Random favorite button")
		local random = caption.__point[2]
		random.__scripts.OnClick(random)
		assert(CO.randomCalled == "MOUNT", "Random favorite didn't call DragonUI's picker")
		J.OpenSection("pets")
		tick(0.5)
		random = find(function (f) return f.__kind == "FontString" and f.__text == "Random favorite" and f:IsVisible() end).__point[2]
		random.__scripts.OnClick(random)
		assert(CO.randomCalled == "CRITTER", "pets' Random favorite didn't summon a pet")
		J.OpenSection("toys")
		tick(0.5)
		assert(not textShown("^Random favorite$"), "toys offer a random favourite")
		-- Back to how the next steps expect it.
		CO.favorites.MOUNT[284] = nil
		companions.MOUNT[2] = nil
		J.Fire("COMPANIONS")
	end)
end

step("pets and toys tabs", function ()
	J.OpenSection("pets")
	tick(1)
	assert(textShown("^Bombay Cat$") and textShown("^Cornish Rex Cat$"), "pet rows missing")
	assert(textShown("This character: |cffffffff1|r / 2"), "pet count wrong")
	-- Auto-summon: the box shows once mod-pet-loot answers, and ticking it picks the pet.
	local function autoBox()
		return find(function (f) return f.__kind == "CheckButton" and rawget(f, "label") and f.label.__text == "Auto-summon" and f:IsVisible() end)
	end
	local box = autoBox()
	assert(box, "no Auto-summon box for a collected pet")
	assert(not box:GetChecked(), "Auto-summon ticked before anything was picked")
	box:SetChecked(true)
	box.__scripts.OnClick(box)
	tick(0.2)
	assert(petLoot.sent[#petLoot.sent] == "S:10673", "ticking Auto-summon didn't pick the pet: " .. tostring(petLoot.sent[#petLoot.sent]))
	assert(autoBox():GetChecked() and textShown("Auto%-summoned"), "the picked pet isn't shown as auto-summoned")
	box:SetChecked(false)
	box.__scripts.OnClick(box)
	tick(0.2)
	assert(petLoot.sent[#petLoot.sent] == "S:0", "unticking Auto-summon didn't turn it off")
	assert(not autoBox():GetChecked() and not textShown("Auto%-summoned"), "Auto-summon still on after unticking")
	-- A realm without mod-pet-loot (or with auto-summon off) never answers: no box.
	J.autoSummon = nil
	J.Fire("AUTO_SUMMON")
	tick(0.2)
	assert(not autoBox(), "Auto-summon box shown with no answer from the realm")
	fire("CHAT_MSG_ADDON", "PETLOOT", "A:0", "WHISPER", "Tester")
	tick(0.2)
	-- The client renumbered the list since it was read: the summon finds the pet's index afresh.
	table.insert(companions.CRITTER, 1, { 7380, "Cornish Rex Cat", 10674, "Interface\\Icons\\P", false })
	called = nil
	local petSummon = buttonShown("Summon")
	assert(petSummon, "no Summon button for a collected pet")
	petSummon.__scripts.OnClick(petSummon)
	assert(called == "CRITTER:2", "CallCompanion not called with the pet's current index: " .. tostring(called))
	local cat = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == 10673 and f:IsVisible() end)
	picked = nil
	cat.__scripts.OnDragStart(cat)
	assert(picked == "CRITTER:2", "dragging a pet didn't pick it up by its current index: " .. tostring(picked))
	table.remove(companions.CRITTER, 1)
	tick(1)
	-- A pet the character has that the catalog leaves out (nothing on the realm gives it) is
	-- listed all the same, unobtainable, with no question to the server about its sources.
	table.insert(companions.CRITTER, { 16069, "Gurky", 27241, "Interface\\Icons\\P", false })
	J.Fire("COMPANIONS")
	tick(1)
	assert(textShown("^Gurky$"), "an owned pet the catalog lacks isn't listed")
	assert(textShown("This character: |cffffffff2|r / 3"), "pet count wrong with an owned pet the catalog lacks")
	local gurky = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == 27241 and f:IsVisible() end)
	local before = counts.W or 0
	gurky.__scripts.OnClick(gurky)
	tick(0.5)
	assert((counts.W or 0) == before, "sources asked for a pet the catalog lacks")
	assert(textShown("Nothing on this realm gives it"), "no 'nothing gives it' for a pet the catalog lacks")
	assert(buttonShown("Summon"), "no Summon button for an owned pet the catalog lacks")
	table.remove(companions.CRITTER)
	J.Fire("COMPANIONS")
	tick(1)
	assert(not textShown("^Gurky$"), "a pet the character no longer has is still listed")

	-- mod-companion-auras: the Pets tab asked for the list; the realm answers with auras and names.
	local asked = false
	for _, m in ipairs(compAuras.sent) do if m == "SYNC" then asked = true end end
	assert(asked, "the Pets tab didn't ask mod-companion-auras for its list")
	local autoBefore = J.autoSummon
	spellNames[90001] = "Companion: Feline"
	fire("CHAT_MSG_ADDON", "CompAuras", "SYNC", "WHISPER", "Tester")   -- our own request echoed: ignored
	fire("CHAT_MSG_ADDON", "CompAuras", "A|7385,90001,1;7384,90001,0", "WHISPER", "Tester")
	fire("CHAT_MSG_ADDON", "CompAuras", "N|7385|Whiskers", "WHISPER", "Tester")
	fire("CHAT_MSG_ADDON", "CompAuras", "E|", "WHISPER", "Tester")
	tick(0.5)
	local named = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == 10673 and f:IsVisible() end)
	named.__scripts.OnClick(named)
	tick(0.5)
	assert(textShown("^Whiskers$"), "the pet's own name isn't shown")
	assert(textShown("Bombay Cat"), "the pet's normal name isn't shown with its own name")
	assert(textShown("Companion: Feline") and textShown("Rare"), "the pet's aura isn't shown")
	assert(buttonShown("Rename") and buttonShown("Reset name"), "no Rename / Reset name for a collected pet")
	local renameButton = buttonShown("Rename")
	renameButton.__scripts.OnClick(renameButton)
	assert(popup and popup.which == "JOURNAL_RENAME_COMPANION" and popup.data.id == 10673, "Rename didn't open the name box")
	local resetButton = buttonShown("Reset name")
	resetButton.__scripts.OnClick(resetButton)
	assert(compAuras.sent[#compAuras.sent] == "NAME|7385", "Reset name didn't ask for the normal name back")
	fire("CHAT_MSG_ADDON", "CompAuras", "R|7385", "WHISPER", "Tester")
	tick(0.5)
	assert(not textShown("^Whiskers$") and not buttonShown("Reset name"), "the name wasn't reset")
	fire("CHAT_MSG_ADDON", "CompAuras", "F|7385", "WHISPER", "Tester")
	assert(UIErrorsFrame.messages[#UIErrorsFrame.messages] == "That name isn't allowed.", "a refused name wasn't said")
	assert(J.autoSummon == autoBefore, "mod-companion-auras' answers changed the Auto-summon box")
	J.OpenSection("toys")
	tick(1)
	assert(counts.O and counts.O >= 1, "owned toys not asked")
	assert(textShown("^Orb of Deception$") and textShown("^Piccolo of the Flaming Fire$"), "toy rows missing")
	-- Tofu (C8): a toy counts only in its trophy slot: Piccolo is there, the Orb only in the bags.
	assert(counts.TRPL and counts.TRPL >= 1, "trophy slots not asked")
	assert(textShown("Collected: |cffffffff1|r / 2"), "toy count wrong (only a toy in its trophy slot is collected)")
	local orb = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == 1973 and f:IsVisible() end)
	orb.__scripts.OnClick(orb)
	tick(0.2)
	assert(textShown("in your bags: drag it to its trophy slot"), "a toy in the bags isn't said to need its slot")
	orb.__scripts.OnDragStart(orb)
	assert(picked == "bag:0:1", "dragging a toy didn't pick it up from its bag slot")
	local trophySlot = find(function (f) return f.__kind == "Button" and f.__scripts.OnReceiveDrag and rawget(f, "entry") == nil and f:IsVisible() end)
	assert(trophySlot, "no trophy slot on the toy's page")
	trophySlot.__scripts.OnReceiveDrag(trophySlot)
	tick(0.5)
	local dropped = false
	for _, m in ipairs(sent) do if m:match("^TRPD:%d+:1973:P:0:1$") then dropped = true end end
	assert(counts.TRPD == 1 and dropped, "the drop didn't put the Orb in from backpack slot 1")
	assert(trophyOrb, "the fake server didn't get the Orb from backpack slot 1")
	tick(1)
	assert(textShown("Collected: |cffffffff2|r / 2"), "the toy count didn't go up once the Orb was in its slot")
	assert(textShown("In its trophy slot"), "the slot doesn't say the Orb is in it")
	trophySlot.__scripts.OnClick(trophySlot)
	tick(1)
	assert(counts.TRPW == 1 and not trophyOrb, "clicking the full slot didn't take the Orb out")
	assert(textShown("Collected: |cffffffff1|r / 2"), "the toy count didn't go down once the Orb was taken out")
	-- The Use button draws above the window, so it waits for Okay on the Work in Progress notice.
	assert(J.NoticeShown() and not buttonShown("Equip"), "the Use button shows over the Work in Progress notice")
	local okay = buttonShown(OKAY or "Okay")
	okay.__scripts.OnClick(okay)
	assert(not J.NoticeShown() and buttonShown("Equip"), "no Equip button for a trinket toy in the bags")
	local use = buttonShown("Equip")
	assert(use:GetParent() == UIParent, "the secure Use button must not sit inside the journal")
	fire("PLAYER_REGEN_DISABLED")
	assert(not buttonShown("Equip"), "Use button not hidden going into combat")
	assert(use:GetNumPoints() == 0, "the hidden Use button still anchored to the journal in combat")
	fire("PLAYER_REGEN_ENABLED")
	assert(buttonShown("Equip"), "Use button not back after combat")
	local piccolo = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == 13379 and f:IsVisible() end)
	piccolo.__scripts.OnClick(piccolo)
	tick(0.2)
	assert(not buttonShown("Use") and not buttonShown("Equip"), "a Use button for a toy in the bank")
	assert(textShown("in its trophy slot, put in by Altchar"), "a toy in its trophy slot doesn't name who put it in")
	-- Tofu (C8): Tabards and Shirts, a sub-tab of Collections with the same slots.
	J.OpenSection("appearance")
	tick(1)
	assert(J.view.section == "appearance", "the Tabards and Shirts tab didn't open")
	assert(textShown("Collected: |cffffffff0|r / 2"), "tabards and shirts count wrong")
	-- Worn on the player's own character, with its icon beside the name.
	do
		local info, wore = GetItemInfo, {}
		function GetInventoryItemLink() end
		function GetItemInfo(item)
			return "A Shirt", "item:" .. item, 1, 1, 1, "Armor", "Miscellaneous", 1, "INVTYPE_BODY", "Interface\\Icons\\X", 100
		end
		methods.SetUnit = function (self) self.__creature = nil end
		methods.Undress = function () table.insert(wore, "undressed") end
		methods.TryOn = function (_, link) table.insert(wore, link) end
		J.Fire("ITEM_INFO")
		tick(0.5)
		local model = find(function (f) return f.__kind == "DressUpModel" and f:IsVisible() and f.playerKey end)
		assert(model and wore[1] == "undressed" and wore[#wore] == model.playerKey, "a shirt isn't put on the player's character")
		local n = #wore
		J.Fire("ITEM_INFO")
		tick(0.5)
		assert(#wore == n, "the character is dressed again for the same shirt")
		GetItemInfo, methods.SetUnit, methods.Undress, methods.TryOn = info, nil, nil, nil
	end
end)

step("Curiosities and Trophy Fish: a used-up one counts once used and has no slot, the rest by trophy slot", function ()
	J.OpenSection("curiosities", true)
	tick(4)
	assert(J.view.section == "curiosities", "the Curiosities tab didn't open")
	assert(textShown("Collected: |cffffffff1|r / 3"), "curiosities count wrong")
	local function pick(id)
		local b = find(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and f.entry.id == id and f:IsVisible() end)
		assert(b, "no row for " .. id)
		b.__scripts.OnClick(b)
		tick(0.3)
	end
	pick(38233)
	assert(textShown("used by one of your characters") and not textShown("here to collect it"), "a used-up curiosity isn't shown as collected, or has a slot")
	pick(46779)
	assert(textShown("use one to collect it"), "an unused one doesn't say how to collect it")
	pick(4984)
	assert(textShown("Hordechar has one") and textShown("here to collect it"), "a worn one doesn't say who holds it, or has no slot")
	assert(railRow("T:cosmetic").category.total == 2, "Cosmetic Consumables' count")
	J.OpenSection("fish", true)
	tick(4)
	assert(textShown("Collected: |cffffffff0|r / 2"), "trophy fish count wrong")
	pick(6292)
	assert(textShown("in your bags: drag it to its trophy slot"), "a fish in the bags doesn't say so")
	-- A row of sub-tabs too long for the window: only the open one keeps its completion.
	local width, perLetter = methods.GetWidth, 5
	methods.GetWidth = function (self)
		if self.__kind == "Button" and rawget(self, "__parent") == J.subBar then return perLetter * #(self:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") + 24 end
		return width(self)
	end
	Journal.SetTabProgress("mounts", 1, 9, "")
	assert(subLabel("Mounts") == "Mounts (11%)", "a row that fits lost its percentages: " .. subLabel("Mounts"))
	perLetter = 9
	Journal.SetTabProgress("mounts", 1, 9, "")
	assert(subLabel("Mounts") == "Mounts" and subLabel("Trophy Fish"):find("^Trophy Fish %(0/2"), "a row too long kept them: " .. subLabel("Mounts") .. ", " .. subLabel("Trophy Fish"))
	methods.GetWidth = width
end)

step("the Stable tab: a character that is no hunter sees the account's looks", function ()
	J.OpenSection("stable", true)
	tick(2)
	assert(textShown("^Cat %(1/1%)$") and textShown("^Tiger: white$") and textShown("^Noodle, Zhaal's$") and textShown("Test Tiger"), "the looks and who has one")
	local function view(name) find(function (f) return f.__kind == "Button" and f.__text and f.__text:find("^|c%x+" .. name .. "|r$") and f:IsVisible() end).__scripts.OnClick() end
	view("My Stable")
	tick(1)
	assert(textShown("Only hunters have a stable"), "My Stable without a hunter")
	view("Looks")
	tick(1)
end)

step("the Collections sidebar: a category's list and count, a link into another, Back, and by source", function ()
	J.OpenSection("mounts", true)
	tick(1)
	local function listed()
		return #findAll(function (f) return f.__kind == "Button" and type(rawget(f, "entry")) == "table" and rawget(f, "marks") and f:IsVisible() end)
	end
	local all = listed()
	assert(railRow("all") and railRow("all").category.total == all, "All doesn't count what the list holds")
	local horses = railRow("T:horse")
	horses.__scripts.OnClick(horses)
	tick(0.5)
	assert(listed() == 1 and textShown("^Brown Horse$") and not textShown("^Blue Wind Rider$"), "Horses lists " .. listed())
	assert(textShown("This character: |cffffffff0|r / 1"), "the category's count")
	local tree = JournalCharDB.collectionTree.mounts
	Journal.ShowCollection("mounts", 32244)
	tick(0.5)
	assert(textShown("^Blue Wind Rider$") and tree.T == "T:windrider", "a link didn't open its mount's category: " .. tostring(tree.T))
	Journal.Back()
	tick(0.5)
	assert(textShown("^Brown Horse$") and tree.T == "T:horse", "Back didn't return to Horses: " .. tostring(tree.T))
	tree.order = "S"
	J.Fire("COLLECTION_OWNED", "mounts")
	tick(0.2)
	assert(railRow("S:1") and not railRow("T:horse") and listed() == all, "by source")
	tree.order, tree.T = nil, nil
	J.Fire("COLLECTION_OWNED", "mounts")
	tick(0.2)
	assert(listed() == all, "back to all")
end)

-- Tofu: a quest's line and a chain's header on the Quests page, and the last request that isn't the pane's own.
local function questLine(id)
	return find(function (f) return f.__kind == "Button" and type(rawget(f, "quest")) == "table" and f.quest.id == id and f:IsVisible() end)
end
local function questHeader(key)
	return find(function (f) return f.__kind == "Button" and rawget(f, "key") == key and rawget(f, "pips") and f:IsVisible() end)
end
local function asked()
	for i = #sent, 1, -1 do
		if not sent[i]:match("^QD:") and not sent[i]:match("^QST") and not sent[i]:match("^W:") then return sent[i] end
	end
end
local function wasSent(pattern)
	for i = #sent, 1, -1 do if sent[i]:match(pattern) then return true end end
	return false
end

step("quests tab: headings, where you are, chains, era, search, filters", function ()
	SlashCmdList.JOURNALQUESTS()
	tick(1)
	assert(J.view.section == "quests", "/quests didn't open the Quests tab")
	assert(counts.G == 1, "headings not asked")
	assert(asked():match("^Z:%d+:40:E:Z$"), "the heading you're in (Westfall) not opened: " .. asked())
	assert(textShown("^Eastern Kingdoms$") and textShown("^Outland$") and textShown("^Miscellaneous$") and not textShown("^Classes$"), "group rows missing")
	assert(textShown("^Westfall"), "zone row missing")
	assert(subLabel("Quests"):find("34/367", 1, true), "overall count wrong: " .. subLabel("Quests"))
	assert(railRow("ZE").category.done == 31 and railRow("ZE").category.total == 72 and railRow(40).note:GetText() == "10-20" and railRow(3483) == nil, "the sidebar's continent, levels, or closed branches")
	-- Tofu: a chain is one group under a header, closed until clicked; its breadcrumb (from
	-- another zone) counts in it and shows first; a repeatable done before is tagged.
	assert(textShown("^The Defias Brotherhood") and questHeader(166).done == 0 and questHeader(166).total == 3, "chain group header missing")
	assert(not questLine(167), "a closed chain group shows its steps")
	assert(questLine(7778).check:IsShown() and textShown("Daily|r"), "repeatable done before not checked")
	assert(textShown("^Sentinel Hill$"), "loose quests not under their subzone")
	assert(find(function (f) return f.__kind == "Button" and rawget(f, "pips") and f:IsVisible() and f.pips[3] and f.pips[3]:IsShown() end), "a chain has no square per quest")
	local header = questHeader(166)
	header.__scripts.OnClick(header)
	assert(questLine(167), "chain step missing")
	assert(questLine(7777).crumb and textShown("Breadcrumb") and questLine(7777).icon:GetTexture():match("NotReady"), "breadcrumb missing from its chain group")
	assert(JournalCharDB.questGroups[166] == true, "open group not remembered")
	assert(questLine(9999).icon:GetTexture():match("LOCK"), "era-locked quest not marked: " .. tostring(questLine(9999).icon:GetTexture()))
	local row = questLine(167)
	row.__scripts.OnClick(row)
	tick(0.5)
	assert(textShown("Needs an earlier quest") and textShown("Finish The Defias Brotherhood first"), "the pane doesn't say why")
	assert(wasSent("^QD:%d+:167$") and wasSent("^QSTI:%d+:167$"), "the quest's detail or sources not asked")
	-- the pane: both givers, the one on a map picked, a flag, and one on another continent
	assert(textShown("^Sources$") and textShown("^Gryan Stoutmantle$") and textShown("^Sentinel Hill, The tower$") and textShown("^Wanted Poster$"), "sources missing")
	local way = buttonShown("Set waypoint")
	way.__scripts.OnClick(way)
	tick(0.5)
	assert(wasSent("^QSTM:%d+:167:0$") and textShown("Flag set:|r Westfall"), "waypoint not set")
	local other = find(function (f) return f.__kind == "Button" and rawget(f, "title") and rawget(f, "click") and f.title:GetText() == "Wanted Poster" and f:IsVisible() end)
	other.__scripts.OnClick(other)
	way.__scripts.OnClick(way)
	tick(0.5)
	assert(wasSent("^QSTM:%d+:167:1$") and textShown("only flag places on the continent") and not textShown("Flag set"), "a flag claimed on another continent")
	-- Exploration opens on the spot, and Back returns
	local there = buttonShown("Open in Exploration")
	there.__scripts.OnClick(there)
	tick(0.5)
	assert(J.view.section == "explore" and JournalCharDB.tofuExplore.page == 17 and textShown("^Wanted Poster$"), "the source isn't marked on Exploration")
	clickRail("world")
	SlashCmdList.JOURNALQUESTS()
	tick(0.5)
	-- a heading in the tree
	clickRail(12)
	assert(asked():match("^Z:%d+:12:E:Z$"), "clicking Elwynn didn't ask for its quests")
	assert(JournalCharDB.questTab.heading == 12, "selection not remembered")
	-- collapse a group
	clickRail("ZE")
	assert(not railRow(40) and railRow("ZE"), "collapsed group still lists its zones")
	J.Fire("SECTION_SERVER")
	tick(0.5)
	assert(not railRow(40), "a refresh opened the group the player closed")
	clickRail("ZE")
	clickRail("ZO")
	assert(railRow(3483) and railRow(3483).tofuLocked and not railRow(40), "one continent at a time, a later stage's zone with a padlock")
	clickRail("ZE")
	-- Expand all and Collapse all
	local fold = find(function (f) return f.__kind == "Button" and rawget(f, "caret") and f.Update and f:IsVisible() and (f.__text or ""):find("Expand all") end)
	fold.__scripts.OnClick(fold)
	assert(fold:GetText():find("Collapse all") and questLine(167), "Expand all")
	fold.__scripts.OnClick(fold)
	assert(fold:GetText():find("Expand all") and not questLine(167), "Collapse all")
	-- the title bar's Filter
	J.SetFilterShown("quests", "later", false)
	assert(questHeader(166) == nil or not questLine(167), "Not ready yet") assert(questLine(7778), "Not ready yet hides too much")
	J.ResetFilters("quests")
	J.SetFilterShown("quests", "daily", false)
	assert(not questLine(7778) and textShown("^The Defias Brotherhood"), "Daily and weekly")
	J.ResetFilters("quests")
	J.SetFilterShown("quests", "locked", false)
	assert(not questLine(9999), "Locked by a later stage")
	J.ResetFilters("quests")
	-- search
	local box = find(function (f) return f.__kind == "EditBox" and rawget(f, "hint") and f.hint:GetText() == "Search quests" end)
	box:SetText("defias")
	box.__scripts.OnTextChanged(box)
	tick(1)
	assert(asked():match("^X:%d+:defias:E:Z$"), "quest search not asked: " .. asked())
	assert(textShown("^Search: defias$") and textShown("Westfall"), "search result without its heading")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("quests tab: views, Organize, restrictions, tags, and marks", function ()
	local function rowOf(id)
		return find(function (f) return f.__kind == "Button" and type(rawget(f, "quest")) == "table" and f.quest.id == id and f:IsVisible() end)
	end
	local function pick(id)
		if not railRow(id) then clickRail(id == 17 and "ZK" or id >= 300000 and "ZX" or "ZE") end
		clickRail(id)
	end
	local function marks(row) return select(2, (row.marks:GetText() or ""):gsub("|T", "")) end
	local function status(id) return (J.QuestLook.statusOf(rowOf(id).quest, "E")) end
	local function tags(row) return table.concat(J.QuestLook.tagsOf(row.quest), "|") end
	local function who(id) return J.QuestLook.whoOf(rowOf(id).quest) end
	SlashCmdList.JOURNALQUESTS()
	tick(6)
	pick(40)
	assert(textShown("^Westfall %(10%-20, Alliance%)$"), "the title has no levels and territory")
	pick(17)
	assert(asked():match("^Z:%d+:17:E:Z$"), "the Barrens not asked for the account: " .. asked())
	assert(textShown("^The Barrens %(10%-25, Horde%)$"), "the Barrens' title")
	assert(marks(rowOf(6361)) == 2 and who(6361) == "Tauren", "race icons: " .. marks(rowOf(6361)))
	assert(marks(rowOf(6365)) == 3 and who(6365) == "Orc or Troll", "two races")
	assert(status(6365) == "Needs an Orc or Troll", "who a quest needs: " .. status(6365))
	assert(status(844) == "Done", "done by another character")
	assert(status(4021) == "Needs a Horde character" and tags(rowOf(4021)) == "Group", "group quest of the other faction")
	assert(status(865) == "Leaves at stage 4" and rowOf(865).icon:GetTexture():match("QuestTimedAvailable"), "a quest that leaves isn't marked")
	assert(rowOf(1718).icon:GetTexture():match("ActiveQuestIcon"), "ready to turn in")
	assert(who(1718) == "Warrior", "class icon")
	assert(who(1505) == "Horde, Warrior" and marks(rowOf(1505)) >= 1, "faction and class icons")
	assert(status(850) == "Missed here", "missed by this character only")
	assert(status(5892) == "Not offered today" and tags(rowOf(5892)) == "PvP|Repeatable", "rotation or PvP tag: " .. tags(rowOf(5892)))
	local open = rowOf(844)
	open.__scripts.OnClick(open)
	tick(0.5)
	assert(textShown("Done by:|r Grimtusk and 1 more") and textShown("Horde only"), "the card doesn't say who it is for and who did it")
	-- a quest an item starts: the item and what drops it, a flag on that
	local letter = rowOf(865)
	letter.__scripts.OnClick(letter)
	tick(0.5)
	assert(wasSent("^W:%d+:I:5099$") and textShown("The item that starts it") and textShown("Edwin VanCleef"), "what drops the item isn't listed")
	-- what nobody can do: under Miscellaneous, by reason, in no total
	pick(400000)
	assert(textShown("^Turned off in this version$") and textShown("^Its event is over$") and status(13381) == "Unobtainable", "the unobtainable quests")
	assert(textShown("count in no total"), "they don't say they aren't counted")
	local watts = rowOf(13381)
	watts.__scripts.OnClick(watts)
	tick(0.5)
	assert(textShown("It is turned off in this version of the game"), "why it is unobtainable")
	J.SetFilterShown("quests", "unobtainable", false)
	assert(not railRow(400000), "the filter keeps the heading")
	J.ResetFilters("quests")
	-- the Dungeon Finder's
	pick(300000)
	assert(status(24881) == "Missed" and rowOf(24881).icon:GetTexture():match("NotReady"), "an outgrown range isn't missed")
	assert(tags(rowOf(24890)) == "Dungeon Finder|Repeatable", "Dungeon Finder tags: " .. tags(rowOf(24890)))
	local again = rowOf(24890)
	again.__scripts.OnClick(again)
	tick(0.5)
	assert(textShown("^Finish another random dungeon on the same day$"), "how to get a Dungeon Finder quest")
	-- the character's own view asks again, and the other tabs' choice is the same
	J.SetMasterView("C", "quests")
	tick(0.5)
	assert(asked():match("^Z:%d+:300000:C:Z$"), "the character's view not asked: " .. asked())
	J.SetMasterView("H", "quests")
	tick(0.5)
	assert(asked():match(":H:Z$"), "the Horde's view not asked")
	J.SetMasterView("E", "quests")
	tick(0.5)
	-- by source
	JournalCharDB.questTab.order = "S"
	J.Fire("SECTION_SERVER")
	tick(0.5)
	assert(textShown("^World$") and textShown("^Dungeons$") and textShown("^Classes$") and railRow(1581) and not railRow(17), "by source: groups missing")
	assert(asked():match("^Z:%d+:300000:E:S$"), "by source not asked: " .. asked())
	assert(not textShown("^Kalimdor$"), "a closed world lists its continents")
	clickRail("SWorld")
	assert(textShown("^Kalimdor$") and not railRow(1581), "an opened world lists no continents, or two branches are open")
	clickRail("SWorld")
	assert(not textShown("^Kalimdor$") and textShown("^Dungeons$"), "a closed world still lists its continents")
	JournalCharDB.questTab.order = "Z"
	JournalCharDB.questTab.heading = 40
	J.Fire("SECTION_SERVER")
	tick(0.5)
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("Journal.InstanceLevels for other addons", function ()
	assert(Journal.API == 4, "Journal.API not bumped")
	local called = 0
	Journal.OnInstanceLevels(function () called = called + 1 end)
	J.Fire("INSTANCES_LOADED")
	assert(called == 1, "OnInstanceLevels not called")
	local found
	J.LoadInstances(function (byId, list)
		for _, inst in ipairs(list or {}) do
			if (inst.lfgId or 0) > 0 then found = inst break end
		end
	end)
	assert(found, "no instance with a Dungeon Finder id")
	local versions = Journal.InstanceLevels(found.lfgId)
	assert(versions and versions[1] and versions[1].minLevel == J.TierLevels(found), "levels not given")
	assert(Journal.InstanceLevels(424242) == nil, "an unknown id gave levels")
end)

step("quests: Journal.OpenQuest, chain starts", function ()
	local results = {}
	assert(Journal.OpenQuest(424242, function (ok) table.insert(results, ok) end) == true, "OpenQuest didn't ask the realm")
	tick(0.5)
	assert(asked():match("^I:%d+:424242:E:Z$"), "quest lookup not asked: " .. asked())
	assert(results[1] == false, "an unlisted quest didn't answer false")
	assert(J.view.section == "dungeons", "an unlisted quest opened the Quests tab")
	-- picked on Elwynn, with a filter that hides the quest: it still opens on it
	JournalCharDB.questTab.heading = 12
	J.SetFilterShown("quests", "later", false)
	assert(Journal.OpenQuest(167, function (ok) table.insert(results, ok) end), "OpenQuest refused a listed quest")
	tick(1)
	assert(J.view.section == "quests", "OpenQuest didn't open the Quests tab")
	assert(JournalCharDB.questTab.heading == 40, "the quest's heading not picked")
	assert(results[2] == true, "OpenQuest didn't report the quest shown")
	assert(textShown("Needs an earlier quest"), "the quest hidden by the filter")
	assert(textShown("Part 2 of"), "step of the chain missing")
	-- Tofu: the quest's chain group was opened for it; its first quest is in the group, so the
	-- header names the chain and no "Chain starts with" line is needed.
	assert(textShown("^The Defias Brotherhood"), "chain group header missing")
	assert(wasSent("^QD:%d+:167$"), "the quest wasn't opened")
	J.ResetFilters("quests")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("directory tab: class trainer, professions, search, map flag, Town Guide", function ()
	SlashCmdList.JOURNALDIRECTORY()
	tick(1)
	assert(J.view.section == "directory", "/directory didn't open the Directory tab")
	assert(sent[#sent]:match("^N:%d+:C:1$"), "your class trainer not asked first: " .. sent[#sent])
	assert(sent[#sent - 1]:match("^N:%d+:R$"), "your profession skills not asked: " .. sent[#sent - 1])
	assert(textShown("^Warrior trainer$"), "class trainer entry missing")
	assert(textShown("^Ander Germaine"), "nearest trainer not listed")
	assert(textShown("140 yd north%-east"), "distance and direction missing")
	assert(textShown("^Kalimdor$"), "a trainer on another continent without its continent")
	assert(textShown("showing 2 of 75"), "a cut list doesn't say so")
	assert(not textShown("^Pet trainer$"), "hunter-only entry shown to a warrior")
	local row = find(function (f) return f.__kind == "Button" and type(rawget(f, "place")) == "table" and f.place.place == 1 and f:IsVisible() end)
	row.__scripts.OnClick(row)
	tick(0.5)
	assert(sent[#sent]:match("^M:%d+:N:1:914$"), "map flag not asked: " .. sent[#sent])
	assert(chatShown("Flagged on your map"), "map flag answer not printed")
	-- professions are under a group, with your rank
	assert(not textShown("^Tailoring$"), "Profession trainers not collapsed at first")
	clickRail("professions")
	assert(railRow("p197"), "profession entries not shown")
	assert(textShown("Expert"), "your own profession rank missing")
	clickRail("p197")
	tick(0.5)
	assert(sent[#sent]:match("^N:%d+:P:197$"), "profession not asked: " .. sent[#sent])
	assert(textShown("up to Artisan"), "trainer rank missing")
	assert(JournalCharDB.directory.selected == "p197", "selection not remembered")
	-- the More group starts collapsed
	assert(not textShown("^Barber$"), "More group not collapsed")
	clickRail("more")
	assert(textShown("^Barber$"), "More group didn't open")
	-- search
	local box = find(function (f) return f.__kind == "EditBox" and rawget(f, "hint") and f.hint:GetText() == "Search name, title or zone" end)
	box:SetText("aldwin")
	tick(1)
	assert(sent[#sent]:match("^N:%d+:S:aldwin$"), "search not asked: " .. sent[#sent])
	assert(textShown("^Search: aldwin$") and textShown("^Aldwin Laughlin"), "search result missing")
	-- picking a category while searching clears the box and asks once
	local before = counts.N
	clickRail("c7")
	tick(1)
	assert(box:GetText() == "", "picking a category didn't clear the search")
	assert(counts.N == before + 1, "a category picked while searching was asked " .. (counts.N - before) .. " times")
	assert(sent[#sent]:match("^N:%d+:C:7$"), "bank not asked: " .. sent[#sent])
	-- a long search with a non-ASCII letter on the cut is cut before that letter
	box:SetText(string.rep("a", 63) .. "\195\164")
	tick(1)
	assert(sent[#sent]:match("^N:%d+:S:" .. string.rep("a", 63) .. "$"), "search cut inside a character: " .. sent[#sent])
	box:SetText("")
	tick(1)
	-- the Town Guide spell: the server says OPEN, which toggles the tab
	reply("OPEN:7:directory")
	tick(0.2)
	assert(sent[#sent] == "OPENED:7", "OPEN not answered: " .. sent[#sent])
	assert(not JournalFrame:IsShown(), "OPEN didn't close the tab that was shown")
	reply("OPEN:8:directory")
	tick(0.5)
	assert(JournalFrame:IsShown() and J.view.section == "directory", "OPEN didn't open the tab")
	-- .find <words>
	J.OpenSection("dungeons", true)
	tick(0.5)
	before = counts.N
	reply("OPEN:9:directory:aldwin laughlin")
	tick(1)
	assert(J.view.section == "directory", ".find didn't open the tab")
	assert(sent[#sent]:match("^N:%d+:S:aldwin laughlin$"), ".find words not searched: " .. sent[#sent])
	assert(box:GetText() == "aldwin laughlin", ".find words not in the search box")
	-- the skills and the search; not the remembered category first
	assert(counts.N == before + 2, ".find opening the tab asked " .. (counts.N - before) .. " times")
	box:SetText("")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("directory turned off by the server: tab hidden, no way in, back when it is on", function ()
	local function listed()
		for _, top in ipairs(J.TopTabs()) do
			if top.key == "info" then for _, key in ipairs(top.subs) do if key == "directory" then return true end end end
		end
		return false
	end
	assert(listed(), "Directory missing while it is on")
	J.OpenSection("directory")
	tick(0.5)
	local flags = J.flags
	J.flags = flags - J.HELLO_DIRECTORY
	J.Fire("READY")
	tick(0.5)
	assert(not listed(), "Directory still listed while it is off")
	assert(J.view.section == "services", "the hidden Directory didn't give way to the tab beside it: " .. tostring(J.view.section))
	assert(not textShown("^Directory$"), "Directory tab still drawn")
	assert(J.OpenSection("directory") == false, "the hidden Directory opened")
	SlashCmdList.JOURNALDIRECTORY()
	tick(0.5)
	assert(J.view.section == "services", "/directory opened the hidden Directory")
	J.flags = flags
	J.Fire("READY")
	tick(0.5)
	local top = J.TopTabs()
	assert(listed() and top[#top].subs[#top[#top].subs] == "directory", "Directory not back in its place")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("character services: Unstuck is gray only on cooldown or while it is off", function ()
	local function unstuck() return find(function (f) return f.__kind == "Button" and f:IsVisible() and tostring(f:GetText()):match("^Unstuck") end) end
	local function open(rows)
		servicesState = rows
		J.OpenSection("dungeons", true)
		tick(0.5)
		J.OpenSection("services")
		tick(1.5)
		assert(unstuck(), "no Unstuck button")
	end
	open({ "account,TEST", "unstuck,1", "unstuckLeft,0", "unstuckPct,10", "unstuckTo,Goldshire", "unstuckNo,-" })
	assert(unstuck():IsEnabled(), "Unstuck gray while ready")
	open({ "account,TEST", "unstuck,1", "unstuckLeft,0", "unstuckPct,10", "unstuckTo,Goldshire", "unstuckNo,You cannot use Unstuck on a flight path." })
	assert(unstuck():IsEnabled(), "Unstuck gray while refused")
	open({ "account,TEST", "unstuck,1", "unstuckLeft,3000", "unstuckPct,10", "unstuckTo,Goldshire", "unstuckNo,-" })
	assert(not unstuck():IsEnabled(), "Unstuck lit on cooldown")
	assert(unstuck():GetText():match("^Unstuck: %d+m"), "no countdown: " .. unstuck():GetText())
	open({ "account,TEST", "unstuck,0" })
	assert(not unstuck():IsEnabled(), "Unstuck lit while it is off")
	-- the experience rate card: Reset and Pause, and why each is off
	local function xpCard(rate, no, paused, pauseNo)
		open({ "account,TEST", "unstuck,1", "unstuckLeft,0", "unstuckNo,-", "xp," .. rate, "xpMax,20", "xpNo," .. no, "xpPaused," .. paused, "xpPauseNo," .. pauseNo, "xpPauseCost,0" })
		local reset, pause = buttonShown("Reset"), buttonShown(paused == 1 and "Resume" or "Pause")
		assert(reset and pause, "Reset or Pause missing")
		return reset, pause
	end
	local function hover(b) tipLines = {} GameTooltip.__text = "" b.__scripts.OnEnter(b) return table.concat(tipLines, " / ") end
	local reset, pause = xpCard(5, "-", 0, "-")
	assert(reset:IsEnabled() and pause:IsEnabled(), "the rate card is gray on a free character")
	pause.__scripts.OnClick(pause)
	assert(popup and popup.which == "JOURNAL_SERVICE_CONFIRM", "Pause doesn't ask first")
	popup.data.run()
	tick(0.5)
	assert(find(function (f) return f == pause end) and (function () for _, m in ipairs(sent) do if m:find("^SVCX:%d+:xppause:1") then return true end end end)(), "Pause not sent")
	reset, pause = xpCard(5, "Your experience is paused.", 1, "-")
	assert(not reset:IsEnabled() and pause:IsEnabled(), "a paused character can't resume, or can reset")
	assert(hover(reset):find("paused"), "Reset doesn't say why it is off")
	reset, pause = xpCard(5, "-", 0, "Challenge characters cannot pause experience.")
	assert(reset:IsEnabled() and not pause:IsEnabled(), "Wayfarer and the like must lock Pause only")
	assert(hover(pause):find("cannot pause"), "Pause doesn't say why it is off")
	reset, pause = xpCard(1, "Turned off by The Long Road challenge.", 0, "Challenge characters cannot pause experience.")
	assert(not reset:IsEnabled() and not pause:IsEnabled(), "The Long Road must lock both")
	open({ "account,TEST", "unstuck,1", "unstuckNo,-", "xp,-1", "xpMax,20" })
	assert(hover(buttonShown("Pause")):find("Not offered"), "Pause doesn't say it is not offered")
	servicesState = nil
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("character services: the settings card", function ()
	local function open(rows) servicesState = rows J.OpenSection("dungeons", true) tick(0.5) J.OpenSection("services") tick(1.5) end
	local function lastSent(p) for i = #sent, 1, -1 do if sent[i]:find(p) then return true end end end
	local function boxes(text) local out = {} for _, f in ipairs(allFrames) do if f.__kind == "CheckButton" and f:IsVisible() and type(rawget(f, "label")) == "table" and f.label.__text == text then table.insert(out, f) end end return out end
	local function hover(b) tipLines = {} GameTooltip.__text = "" b.__scripts.OnEnter(b) return table.concat(tipLines, " / ") end
	open({ "account,T", "unstuck,1", "unstuckLeft,0", "unstuckNo,-", "aoe,1", "realm,0", "xp,5", "xpMax,20", "xpNo,-", "xpPaused,0", "xpPauseNo,-", "xpPauseCost,0",
		"trackHerbs,1", "trackHerbsNo,-", "trackOre,1", "trackOreNo,You need Mining.", "trackFish,0", "trackFishNo,-", "glowHerbs,1", "glowHerbsNo,-", "glowOre,1", "glowOreNo,-", "glowQuest,1", "glowQuestNo,-" })
	assert(textShown("Character Commands") and textShown("Character Settings"), "titles")
	assert(textShown("1 of 2 On"), "count") assert(textShown("All On"), "all on")
	assert(buttonShown("Turn Off") and buttonShown("Turn On") and buttonShown("All On") and buttonShown("All Off"), "buttons")
	local h, o, f, q = boxes("Herbs"), boxes("Ore"), boxes("Fish"), boxes("Quest")
	assert(#h == 2 and #o == 2 and #f == 1 and #q == 1, "boxes " .. #h .. #o .. #f .. #q)
	assert(h[1]:GetChecked() and not o[1]:GetChecked() and not o[1]:IsEnabled() and o[2]:GetChecked() and not f[1]:GetChecked() and f[1]:IsEnabled(), "states")
	assert(hover(o[1]):find("You need Mining"), "why")
	f[1]:SetChecked(true) f[1].__scripts.OnClick(f[1]) tick(0.5) assert(lastSent("^SVCX:%d+:track:fish:1"), "fish")
	q[1]:SetChecked(false) q[1].__scripts.OnClick(q[1]) tick(0.5) assert(lastSent("^SVCX:%d+:glow:quest:0"), "quest")
	local b = buttonShown("All On") b.__scripts.OnClick(b) tick(0.5) assert(lastSent("^SVCX:%d+:track:all:1"), "all")
	b = buttonShown("All Off") b.__scripts.OnClick(b) tick(0.5) assert(lastSent("^SVCX:%d+:glow:all:0"), "all off")
	open({ "account,T", "unstuck,1", "unstuckNo,-", "xp,5", "xpMax,20" })
	assert(not boxes("Herbs")[1]:IsEnabled() and textShown("Not available"), "old server")
	servicesState = nil J.OpenSection("dungeons", true) tick(0.5)
end)

step("wiki: categories, a page's markup, links, search, and a reload", function ()
	local function button(text) return find(function (f) return f.__kind == "Button" and f:IsVisible() and (type(rawget(f, "label")) == "table" and f.label.__text == text or type(rawget(f, "text")) == "table" and f.text.__text == text) end) end
	local function click(text) local b = assert(button(text), "no button " .. text) b.__scripts.OnClick(b) tick(1) end
	J.OpenSection("server", true)
	tick(1)
	assert(button("Collections") and button("Leveling") and textShown("All of it.", true), "the first category isn't shown")
	assert(button("Codes") and not button("Challenge Rewards"), "only the picked category is open")
	click("Codes")
	click("Landro's Gift Box")
	assert(textShown("A tavern tale about boxes.", true) and textShown("Collections  >  Codes", true), "the page and its place")
	assert(textShown("Plain words with |cff69ccf0/journal|r and |cffffd200Challenge Rewards|r.", true), "inline markup")
	assert(textShown("^Chances$") and textShown("^Riding Turtle$") and textShown("^3.5%%$"), "the heading and the table")
	assert(textShown("Deeper |cffffd200pet box|r", true), "the deeper bullet")
	assert(button("|cffffd200>|r  Pet Box") and not button("|cffffd200>|r  No Such Page"), "See Also")
	click("|cffffd200>|r  Challenge Rewards")
	assert(textShown("^Leveling$"), "a link to another category")
	local box = find(function (f) return f.__kind == "EditBox" and type(rawget(f, "hint")) == "table" and f.hint.__text == "Search the Wiki" end)
	box:SetText("box")
	tick(1)
	assert(button("Pet Box") and button("Landro's Gift Box") and not button("Leveling"), "the search results")
	click("Pet Box")
	box:SetText("zzz")
	tick(1)
	assert(textShown("Nothing found.", true), "an empty search")
	box:SetText("")
	tick(1)
	assert(button("Leveling"), "the categories after a search")
	-- Opened again: the same generation keeps the tree and the texts; a new one asks again and stays on the page.
	local pages = counts.SRVP
	J.OpenSection("patches", true)
	J.OpenSection("server", true)
	tick(1)
	assert(button("Pet Box") and counts.SRVP == pages, "the tree wasn't kept")
	wikiGeneration = 2
	J.OpenSection("patches", true)
	J.OpenSection("server", true)
	tick(1)
	assert(button("Pet Box") and counts.SRVP == pages + 1, "a reload wasn't noticed")
end)

step("patch notes: the tab, and the pop-up once per client", function ()
	assert(sent[1]:match("^HELLO") and counts.PNTN == 1, "the pop-up wasn't asked for once at login: " .. tostring(counts.PNTN))
	assert(not JournalPatchNotesFrame, "a pop-up with nothing new")
	J.OpenSection("patches", true)
	tick(1)
	assert(textShown("^Bags$") and textShown("^3.3.5 %- 1.1.x  %-  Before patch notes$"), "the patch list")
	assert(textShown("|cff40ff40Added:|r bags, bigger", true) and textShown("|cffff6060Removed:|r rats", true), "the newest patch's notes")
	local asks = counts.PNTP
	local row = find(function (f) return f.__kind == "Button" and rawget(f, "version") and f.version.__text == "3.3.5 - 1.2.0  -  12/24/26" and f:IsVisible() end)
	row.__scripts.OnClick(row)
	tick(1)
	assert(counts.PNTP == asks + 1 and sent[#sent]:match("^PNTP:%d+:2$"), "the picked patch wasn't asked for")
	-- The file was reloaded in between: the list is asked for again.
	local lists = counts.PNTL
	patchGeneration = 2
	row = find(function (f) return f.__kind == "Button" and rawget(f, "version") and f.version.__text:match("1.1.x") and f:IsVisible() end)
	row.__scripts.OnClick(row)
	tick(1)
	assert(counts.PNTL == lists + 1, "a reload wasn't noticed")
	-- The pop-up: a fresh copy of the file, as at the next login, with a launcher id and in combat.
	TOFU_CLIENT_ID = "0123456789abcdef0123"
	patchNews = { "P,1,3.3.5 - 1.2.1,12/25/26,Bags", "B,1,Added%3A bags", "P,2,3.3.5 - 1.2.0,12/24/26,Patch Notes", "B,2,Added%3A this window" }
	local fighting, was = true, InCombatLockdown
	function InCombatLockdown() return fighting end
	local register = Journal.TofuTab
	Journal.TofuTab = function () end
	assert(loadfile(dir .. "/TofuPatches.lua"))("Journal", {})
	Journal.TofuTab = register
	J.Fire("READY")
	tick(3)
	assert(sent[#sent]:match("^PNTN:%d+:0123456789abcdef0123$"), "the launcher's id wasn't sent: " .. sent[#sent])
	assert(not JournalPatchNotesFrame, "the pop-up opened in combat")
	fighting = false
	fire("PLAYER_REGEN_ENABLED")
	tick(1)
	assert(JournalPatchNotesFrame and JournalPatchNotesFrame:IsShown() and textShown("|cff40ff40Added:|r this window", true), "the pop-up with both patches")
	assert(sent[#sent]:match("^PNTS:%d+:1:0123456789abcdef0123$"), "the client's newest patch wasn't kept: " .. sent[#sent])
	local all = find(function (f) return f.__kind == "Button" and f.__text == "All Patch Notes" end)
	all.__scripts.OnClick(all)
	tick(1)
	assert(not JournalPatchNotesFrame:IsShown() and J.view.section == "patches", "All Patch Notes")
	InCombatLockdown, TOFU_CLIENT_ID, patchNews = was, nil, {}
end)

-- Tofu: World's Exploration map: the cells, the hover card, a zone's page with its lore, and the banner that opens it.
local function explore() return JournalFrame and J.content and find(function (f) return rawget(f, "Explore") end).Explore end
step("exploration: the world, a zone, lore, the discovery banner", function ()
	JournalCharDB.tofuExplore = nil
	SlashCmdList.JOURNALLORE()
	tick(2)
	assert(J.view.section == "explore", "/lore didn't open Exploration")
	local x = explore()
	assert(railRow("world").category.total > 100 and railRow("ek") and railRow("kal"), "the sidebar")
	-- the lookup finds each zone at the spot its name goes to, and nothing at sea
	for id, z in pairs(J.WORLD_ZONES) do
		if z.cell then
			local c = x.maps[z.continent].continent
			assert(J.WorldCell(c.look, z.at[1], z.at[2]) == id, z.name .. " isn't where its name is")
		end
		for place, q in pairs(z.places) do assert(q[1] > -400 and q[2] > -400 and q[3] > 0 and q[6] <= 1 and q[8] <= 1, z.name .. "'s place " .. place) end
	end
	assert(J.WorldCell(x.maps.ek.continent.look, 5, 5) == nil, "land at sea")
	-- hover: the card tells the state and the tabs' numbers; a closed land says so; a click opens the zone
	local at = J.WORLD_ZONES[12].at
	x.maps.ek.over(at[1], at[2])
	assert(x.card():IsShown() and textShown("^In progress$") and textShown("^Level 1%-10, Alliance$") and textShown("^2 / 3$") and textShown("^Critters loved$") and textShown("find them all"), "Elwynn's card")
	assert(x.maps.ek.glow:IsShown(), "the cell under the mouse isn't lit")
	local gil
	for _, n in ipairs(x.maps.ek.continent.closed) do if n.name == "Gilneas" then gil = n end end
	x.maps.ek.over(gil.at[1], gil.at[2])
	assert(textShown("^Gilneas$") and textShown("^Inaccessible$"), "Gilneas' card")
	x.maps.ek.over(nil)
	assert(not x.card():IsShown(), "the card stayed")
	J.SetFilterShown("explore", "closed", false)
	x.maps.ek.over(gil.at[1], gil.at[2])
	assert(not x.card():IsShown(), "Inaccessible unticked still shows Gilneas")
	J.ResetFilters("explore")
	clickRail("ek")
	assert(x.maps.ek:IsVisible() and not x.maps.kal:IsVisible() and buttonShown("Back to Azeroth"), "a continent alone")
	x.maps.ek.click(at[1], at[2])
	tick(1)
	assert(x.state.page == 12 and textShown("^Goldshire$") and textShown("^Places$") and textShown("^People$"), "Elwynn's page")
	assert(textShown("^Green hills, old forest%.$"), "the zone's overview isn't shown")
	assert(textShown("^2 / 3$"), "the places found")
	local shownPins = #findAll(function (f) return rawget(f, "pin") and f:IsVisible() end)
	assert(shownPins == 3, shownPins .. " pins")
	J.SetFilterShown("explore", "inns", false)
	assert(#findAll(function (f) return rawget(f, "pin") and f:IsVisible() end) == 2, "Inns unticked")
	J.ResetFilters("explore")
	-- the buttons on the map are the Filter menu's choices
	local quests = find(function (f) return rawget(f, "pinKind") == "Q" and f:IsVisible() end)
	quests.__scripts.OnClick(quests)
	assert(not J.FilterShown("explore", "givers") and #findAll(function (f) return type(rawget(f, "pin")) == "table" and f.pin.kind == "Q" and f:IsVisible() end) == 0, "the quest button didn't hide the quest givers")
	quests.__scripts.OnClick(quests)
	assert(J.FilterShown("explore", "givers") and #findAll(function (f) return rawget(f, "pin") and f:IsVisible() end) == 3, "the quest button didn't bring them back")
	-- an unfound place says how it is found and never asks for its text
	local function pickPlace(area) local b = find(function (f) return rawget(f, "area") == area and rawget(f, "click") and f:IsVisible() end) b.__scripts.OnClick(b) tick(0.5) end
	local before = counts.V or 0
	pickPlace(57)
	assert((counts.V or 0) == before and textShown("Explore Fargodeep Mine to read about it"), "an unfound place's hint")
	pickPlace(87)
	assert(textShown("^The town at the crossroads, with an inn%.\n\nLion's Pride1066 1066%.$"), "pieces not joined and unescaped, or read as numbers")
	assert(JournalCharDB.loreRead[12001], "reading it didn't mark it read")
	pickPlace(60)
	assert(textShown("^Nothing is written about this place%.$"), "a place without an entry")
	-- the rows open the other tabs on the zone
	local function row(text) return find(function (f) return f.__kind == "Button" and rawget(f, "click") and rawget(f, "name") and f.name.__text == text and f:IsVisible() end) end
	row("Critters loved").__scripts.OnClick(row("Critters loved"))
	tick(1)
	assert(J.view.section == "critters" and textShown("^Rabbit$"), "Critters didn't open on Elwynn")
	J.OpenSection("explore", true)
	tick(1)
	row("Books read").__scripts.OnClick(row("Books read"))
	tick(1)
	assert(J.view.section == "library" and textShown("^Elwynn Forest$"), "the Library didn't open on Elwynn's shelf")
	-- a discovery while playing: the banner, which opens the entry
	J.OpenSection("dungeons", true)
	tick(0.5)
	reply("LN:0:12010:12:2:Marshal Dughan")
	tick(0.2)
	assert(JournalLoreBanner:IsShown() and textShown("^Marshal Dughan$"), "discovery banner not shown")
	-- with DragonUI, its level-up card (no backdrop, the icon ringed) instead of the dialog box
	if DragonUI then
		assert(not rawget(JournalLoreBanner, "__backdrop") and JournalLoreBanner.iconBack, "banner not in DragonUI's look")
	else
		assert(rawget(JournalLoreBanner, "__backdrop"), "banner lost the stock dialog box")
	end
	JournalLoreBanner.__scripts.OnClick(JournalLoreBanner, "LeftButton")
	tick(1)
	assert(J.view.section == "explore" and x.state.page == 12 and x.title.__text == "Marshal Dughan", "the banner didn't open its entry")
	assert((counts.V or 0) > before, "the banner's entry wasn't asked for")
	-- banners queue, and go away by themselves
	reply("LN:0:12011:12:2:Hogger")
	reply("LN:0:14000:14:0:Durotar")
	tick(0.2)
	assert(textShown("^Hogger$"), "first queued banner not shown")
	tick(6)
	assert(JournalLoreBanner.title.__text == "Durotar" and JournalLoreBanner:IsShown(), "second queued banner not shown")
	tick(6)
	assert(not JournalLoreBanner:IsShown(), "banner didn't go away")
	SlashCmdList.JOURNALLORE("banner")
	reply("LN:0:12002:12:1:Fargodeep Mine")
	tick(0.2)
	assert(not JournalLoreBanner:IsShown(), "/lore banner didn't turn it off")
	SlashCmdList.JOURNALLORE("banner")
	-- every zone's page draws
	for id in pairs(J.WORLD_ZONES) do x.open(id) end
	tick(3)
	x.open("world")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("library: the shelves, reading, the banner", function ()
	JournalCharDB.tofuLibrary = nil
	SlashCmdList.JOURNALLORE("library")
	tick(1)
	assert(J.view.section == "library", "/lore library didn't open the Library")
	clickRail("all")
	assert(railRow("all").category.done == 2 and railRow("all").category.total == 5 and railRow("carried").category.total == 1, "a book in two zones counts once")
	local function spine(id) return find(function (f) local b = rawget(f, "book") return type(b) == "table" and b.id == id and f:IsVisible() end) end
	assert(spine(1001) and spine(1001).title:IsShown() and spine(3003) and not spine(3003).title:IsShown(), "a read book has its title, an unread one is a gap")
	spine(3003).__scripts.OnEnter(spine(3003))
	-- an unread one flags its place and never opens
	local pages = counts.P or 0
	spine(3003).__scripts.OnClick(spine(3003))
	tick(0.5)
	assert((counts.P or 0) == pages and sent[#sent]:match("^LIBM:%d+:3003$"), "an unread book: " .. sent[#sent])
	spine(1001).__scripts.OnClick(spine(1001))
	tick(0.5)
	assert(textShown("^|cffffd200Page 1|r\n\nLong ago, the night elves%.\n\nHello Tester%.\n\n|cffffd200Page 2|r\n\nIt fell in 10000%.$"), "pages not joined in order, placeholders not filled in, or read as numbers")
	assert(JournalCharDB.loreRead.b1001, "reading a book didn't mark it read")
	buttonShown("Back to the shelf").__scripts.OnClick()
	assert(spine(1001), "back to the shelf")
	-- the filter, the search, and a faction's own books
	J.SetFilterShown("library", "read", false)
	assert(not spine(1001) and spine(3003), "Read unticked")
	J.ResetFilters("library")
	J.SetMasterView("A")
	tick(1)
	assert(not spine(4004) and railRow("all").category.total == 4, "the Horde's own book on Alliance")
	J.SetMasterView("E")
	tick(1)
	assert(spine(4004), "the Horde's own book on Account")
	local box = find(function (f) return f.__kind == "EditBox" and rawget(f, "hint") and f.hint.__text == "Search titles" end)
	box:SetText("ledger")
	tick(0.5)
	assert(spine(5005) and not spine(1001), "the search")
	box:SetText("")
	tick(0.5)
	-- a book read while playing: its banner opens it
	J.OpenSection("dungeons", true)
	tick(0.5)
	reply("BN:0:2002:A Letter")
	tick(0.2)
	assert(textShown("^Added to your library$") and textShown("^A Letter$"), "book banner not shown")
	JournalLoreBanner.__scripts.OnClick(JournalLoreBanner, "LeftButton")
	tick(1)
	assert(J.view.section == "library" and buttonShown("Back to the shelf"), "the banner's book not opened")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("another addon's tab", function ()
	local built, shownCount = 0, 0
	Journal.RegisterTab({ key = "beasts", name = "Beasts", order = 60,
		build = function (panel) built = built + 1; panel.label = panel:CreateFontString(); panel.label:SetText("Field Guide here") end,
		onShow = function () shownCount = shownCount + 1 end })
	assert(Journal.OpenTab("beasts"), "OpenTab failed")
	tick(0.5)
	assert(built == 1 and shownCount == 1, "build/onShow not called once")
	J.OpenSection("beasts", true)
	assert(shownCount == 2, "clicking the shown tab again didn't run its onShow")
	assert(textShown("Field Guide here"), "registered panel not shown")
	assert(JournalFrame.title:GetText() == "Server", "window title not the top tab's") -- Tofu: the title is the top tab's name (an unmapped tab sits under Server)
	assert(Journal.SetTopProgress("info", "Horde 50% · Alliance 0%", false), "SetTopProgress refused")
	assert(JournalFrame.title:GetText() == "Server (Horde 50% · Alliance 0%)", "top progress not in the title")
	Journal.SetTopProgress("info", nil, false)
	assert(Journal.SetTabProgress("beasts", 3, 4, "Counts beasts."), "SetTabProgress refused")
	assert(subLabel("Beasts") == "Beasts (3/4, 75%)", "the shown sub-tab doesn't show done/total and the percentage")
	-- counts by faction, and the green of a finished tab: its name, and its own art with a glow over the slices that show
	local tab = find(function (x) return x.__kind == "Button" and x.__parent == Journal.subBar and x:IsVisible() and (x.__text or ""):find("^Beasts") end)
	local tints, name = {}, tab:GetName()
	for _, slice in ipairs({ "Left", "Middle", "Right", "LeftDisabled", "MiddleDisabled", "RightDisabled" }) do
		local art = tab:CreateTexture()
		art.SetVertexColor = function (_, red) tints[slice] = red end
		_G[name .. slice] = art
		J.SetShown(art, slice:find("Disabled") ~= nil) -- the shown sub-tab's
	end
	local function glows(slice) return tab.glow and tab.glow[slice] and tab.glow[slice]:IsShown() and true or false end
	local sides = { H = { done = 4, total = 4 }, A = { done = 1, total = 4 } }
	Journal.ReportProgress("beasts", "E", 4, 4, "Counts beasts.", sides)
	assert(tab.__text == "Beasts (|cffff5a4a4/4|r | |cff6aa8ff1/4|r)" and not tints.Left and not glows("MiddleDisabled"), "one faction done isn't green: " .. tab.__text)
	Journal.ReportProgress("beasts", "H", 4, 4, "Counts beasts.")
	assert(tab.__text == "|cff40ff40Beasts|r (|cffff5a4a4/4, 100%|r)", "a finished faction view: " .. tab.__text)
	sides.A.done = 4
	Journal.ReportProgress("beasts", "E", 4, 4, "Counts beasts.", sides)
	assert(tab.__text:find("^|cff40ff40Beasts|r") and tints.Left < 1 and tints.MiddleDisabled < 1 and glows("MiddleDisabled") and not glows("Middle"), "both factions done is green")
	Journal.ReportProgress("beasts", "C", 1, 4, "Counts beasts.", sides)
	assert(tab.__text == "Beasts (|cffffffff1/4, 25%|r)" and tints.Left == 1 and not glows("MiddleDisabled"), "the character view is white: " .. tab.__text)
	for slice in pairs(tints) do _G[name .. slice] = nil end
	Journal.SetTabProgress("beasts", nil)
	J.OpenSection("dungeons", true)
	tick(0.5)
	assert(not textShown("Field Guide here"), "registered panel still shown")
	assert(J.view.page == "home", "Dungeons tab didn't go home")
end)

step("PvP top tab: sub-tabs, faction toggle, completion, and Sync", function ()
	-- Tofu (PvP silo build 1)
	date = date or os.date -- the game has date(); this stand-in doesn't
	assert(J.Pvp, "J.Pvp missing")
	J.Pvp.view = nil
	assert(J.OpenTop("pvp"), "PvP top tab didn't open")
	tick(1)
	J.OpenSection("pvp", true)
	tick(1)
	assert(textShown("Honor Rank is outdated"), "out-of-sync notice not shown")
	assert(textShown("Stone Guard"), "rank title not shown")
	assert(JournalFrame.title:GetText():find("^PvP"), "title isn't the top tab's")
	J.Pvp.RefreshCompletion()
	tick(1)
	assert(JournalFrame.title:GetText():find("Horde"), "completion not in the title")
	-- The test player is Alliance: its sub-tabs show the Alliance counts.
	assert(J.Pvp.Own() == "A", "the test player isn't Alliance")
	assert(buttonShown("Honor Rank (0/14)"), "Honor Rank sub-tab doesn't show the Alliance 0/14")
	assert(buttonShown("Battlegrounds (0%)"), "Battlegrounds sub-tab doesn't show its percentage")
	assert(buttonShown("Sync now"), "Sync now not in the title bar")
	J.Pvp.SetView("H")
	tick(1)
	assert(buttonShown("Honor Rank (6/14)"), "Honor Rank sub-tab doesn't follow the faction view")
	assert(not textShown("Honor Rank is outdated"), "the notice shows on the other faction's view")
	J.Pvp.SetView("A")
	tick(1)
	for _, key in ipairs({ "pvpbg", "pvparena", "pvpworld", "pvpbounty" }) do
		J.OpenSection(key, true)
		tick(1)
		local bad = find(function (f) return f.__kind == "FontString" and f.__text:find("couldn't be drawn") and f:IsVisible() end)
		assert(not bad, key .. ": " .. (bad and bad.__text or ""))
		assert(not textShown("Loading"), key .. " still loading")
	end
	J.OpenSection("pvpbg", true)
	tick(1)
	assert(textShown("Warsong Gulch"), "battleground card missing")
	-- World Combat finds Duels won and Duels lost wherever the client files them (here a subcategory of Social).
	local cats = { [130] = { "Social", -1 }, [131] = { "Dueling", 130 }, [21] = { "Player vs. Player", -1 } }
	local stats = { [131] = { { 319, "Duels won", "5" }, { 320, "Duels lost", "3" } }, [21] = { { 588, "Honorable kills", "40" } } }
	local saved = { GetStatisticsCategoryList, GetCategoryInfo, GetCategoryNumAchievements, GetAchievementInfo, GetStatistic }
	GetStatisticsCategoryList = function () return { 130, 131, 21 } end
	GetCategoryInfo = function (id) local c = cats[id] if c then return c[1], c[2], 0 end end
	GetCategoryNumAchievements = function (id) return stats[id] and #stats[id] or 0 end
	GetAchievementInfo = function (id, i) local x = stats[id] and stats[id][i] if x then return x[1], x[2] end end
	GetStatistic = function (sid) for _, l in pairs(stats) do for _, x in ipairs(l) do if x[1] == sid then return x[3] end end end return "--" end
	J.OpenSection("pvpworld", true)
	tick(1)
	assert(textShown("Objectives captured by your %a+ characters: 1 / 2"), "objective count missing on the Eastern Plaguelands card")
	assert(textShown("Crown Guard Tower.*first .* by Zhaal"), "captured objective line missing")
	assert(textShown("Northpass Tower: not captured yet"), "objective not captured line missing")
	local combatButton = find(function (f) return f.__kind == "Button" and f:IsVisible() and tostring(rawget(f, "__fs") and f.__fs.__text or f.__text or ""):find("World Combat") end)
	assert(combatButton, "World Combat button missing")
	combatButton.__scripts.OnClick(combatButton)
	tick(1)
	assert(textShown("5 won / 8 fought"), "duels won of fought not found")
	GetStatisticsCategoryList, GetCategoryInfo, GetCategoryNumAchievements, GetAchievementInfo, GetStatistic = saved[1], saved[2], saved[3], saved[4], saved[5]
	J.OpenSection("pvpbounty", true)
	tick(1)
	assert(textShown("Brannoc"), "ganker row missing")
	local synced
	J.Pvp.SyncTab("bg", function (granted, held) synced = granted == 1 and held == 2 end)
	tick(1)
	assert(synced, "PVPY answer not read")
	-- Rank Sync, and the Auto-sync setting both ways.
	for _, want in ipairs({ { true, nil, true }, { false, false, false }, { false, true, true } }) do
		local auto
		J.Pvp.SyncRank(want[1], want[2], function (granted, held, on) auto = on end)
		tick(1)
		assert(auto == want[3], "PVPS answer not read")
	end
	-- Arena: the team with its peaks, the results, queueing, and the organizer.
	local savedStat, savedTeam = GetStatistic, GetArenaTeam
	GetStatistic = function (id) return ({ [374] = "1604", [370] = "1550" })[id] or "--" end
	GetArenaTeam = function (i) if i == 1 then return "Tofu Tactics", 2, 1512, 10, 6, 72, 40, 6, 72, 41, 1530, 0.2, 0.3, 0.5, 12, 1, 0.8, 0, 3, 0.8, 0.6, 0.1 end end
	J.OpenSection("pvparena", true)
	tick(1)
	assert(not textShown("couldn't be drawn"), "Arena: " .. tostring((find(function (f) return f.__kind == "FontString" and f.__text:find("couldn't be drawn") end) or {}).__text))
	assert(textShown("Tofu Tactics"), "arena team missing")
	assert(textShown("Rating 1,?512 %(Peak: 1,?604%) · Rank 41 %(Peak: 22%)"), "ratings and peaks missing")
	assert(textShown("This week 6 / 10 won %(60%%%) · Season 40 / 72 won %(55%%%)"), "team record missing")
	assert(textShown("Velyra") and textShown("Offline"), "team members missing")
	assert(textShown("60%% %(12 / 20%)") and textShown("The Ring of Valor"), "results by arena missing")
	assert(textShown("No 3v3 team"), "bracket without a team missing")
	J.Pvp.FindOrganizer(function (found, where) synced = found and where end)
	tick(1)
	assert(synced == "Bip Nigstrom, 40 yards away", "PVPF answer not read")
	local three = buttonShown("|cff9d9d9d3v3|r")
	assert(three, "3v3 queue button missing")
	three.__scripts.OnClick(three)
	local skirmish = buttonShown("Skirmish")
	assert(skirmish, "Skirmish button missing")
	skirmish.__scripts.OnClick(skirmish)
	tick(1)
	assert(sent[#sent]:find("^PVPQ:%d+:3:S$"), "Skirmish didn't queue for 3v3: " .. sent[#sent])
	J.Pvp.JoinArena(2, "R", function (result) synced = result end)
	tick(1)
	assert(synced == "team", "PVPQ refusal not read")
	J.Pvp.SetView("H")
	tick(1)
	assert(not textShown("Tofu Tactics") and textShown("Teams belong to a character"), "the team shows on the other faction's view")
	J.Pvp.SetView("A")
	tick(1)
	GetStatistic, GetArenaTeam = savedStat, savedTeam
	-- A faction switched while Arena is loading ends on the faction shown.
	J.OpenSection("pvparena", true)
	J.Pvp.SetView("H")
	tick(2)
	assert(sent[#sent]:find("^PVPA:%d+:H$"), "Arena kept the achievements of the faction it was loading: " .. sent[#sent])
	J.Pvp.SetView("A")
	tick(1)
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("PvP Battlegrounds: the Call to Arms card, the next one, and joining Wintergrasp", function ()
	date = date or os.date
	local function open()
		J.OpenSection("dungeons", true)
		tick(0.5)
		J.OpenSection("pvpbg", true)
		tick(2)
		assert(not textShown("couldn't be drawn"), tostring((find(function (f) return f.__kind == "FontString" and f.__text:find("couldn't be drawn") end) or {}).__text))
	end
	-- the buttons of Wintergrasp's card are the last pair on the page
	local function last(text)
		local out
		find(function (f)
			if f.__kind == "Button" and f:IsVisible() and tostring(rawget(f, "__fs") and f.__fs.__text or f.__text or "") == text then out = f end
		end)
		return out
	end
	local savedParty, savedLeader = GetNumPartyMembers, IsPartyLeader
	J.SetMasterView("E")
	-- a Call to Arms runs: its card, and no slim one
	fakePvp = { cta = "V,20,1,90000,Call to Arms: Warsong Gulch!,345600" }
	open()
	assert(textShown("^Warsong Gulch$") and not textShown("Next Call to Arms"), "the running Call to Arms has no card")
	do
		-- from the top: Call to Arms, the name, and the levels, which are under the name on every card
		local function top(pattern) return select(5, textShown(pattern):GetPoint()) end
		assert(top("^Call to Arms$") > top("^Warsong Gulch$"), "Call to Arms is not over the name")
		local levels = findAll(function (f) return f.__kind == "FontString" and f:IsVisible() and tostring(f.__text or ""):find("^%(%d+%-%d+%)$") end)
		assert(#levels > 0, "no levels")
		for _, l in ipairs(levels) do
			local _, _, _, x, y = l:GetPoint()
			assert(find(function (f)
				if f.__kind ~= "FontString" or not f:IsVisible() then return end
				local _, _, _, fx, fy = f:GetPoint()
				return fx == x and fy == y + 18
			end), l.__text .. " is not under a name")
		end
	end
	-- none runs: the slim card with its start and length, and the battleground's own card under its plain name; no battle for over 15 minutes
	fakePvp = { cta = "V,20,0,9840,Call to Arms: Warsong Gulch!,345600", war = "0,6720" }
	open()
	assert(textShown("^Next Call to Arms: Warsong Gulch$") and textShown("^Starts in 2h %d+m, lasts 4 days$"), "the next Call to Arms is not named with its start and length")
	assert(not textShown("^Call to Arms: "), "a battleground without a running Call to Arms is titled as one")
	assert(textShown("^%(75%-80%)$"), "Wintergrasp's levels are missing")
	-- the queue opens while the page is open
	fakePvp.war = "0,905"
	open()
	local before = #sent
	tick(7)
	fakePvp.join = "queued"
	local join = last("Join")
	assert(join, "no Join button")
	join.__scripts.OnClick(join)
	tick(1)
	local asked
	for i = before + 1, #sent do asked = asked or sent[i]:find("^PVPW:%d+:S$") end
	assert(asked, "Join didn't ask to join Wintergrasp alone")
	-- a battle: with a party the leader brings the group
	fakePvp.war, fakePvp.join = "1,1200", "ok"
	GetNumPartyMembers, IsPartyLeader = function () return 3 end, function () return 1 end
	open()
	assert(textShown("The battle is on"), "the battle isn't shown")
	before = #sent
	local group = last("Group Join")
	group.__scripts.OnClick(group)
	tick(1)
	asked = nil
	for i = before + 1, #sent do asked = asked or sent[i]:find("^PVPW:%d+:G$") end
	assert(asked, "Group Join didn't ask to join Wintergrasp with the group")
	GetNumPartyMembers, IsPartyLeader = savedParty, savedLeader
	fakePvp = nil
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("PvP cards that open and close, the bounty achievements, and the ladder's mailed rewards", function ()
	date = date or os.date
	J.SetMasterView("H")
	J.OpenSection("pvpbounty", true)
	tick(1)
	assert(not textShown("couldn't be"), "Bounties wasn't drawn: " .. tostring((textShown("couldn't be") or {}).__text))
	assert(textShown("Brannoc"), "ganker row missing")
	assert(not textShown("^All Bounties$") and textShown("^Gankers$"), "the guilds' cards")
	assert(#findAll(function (f) return f.__kind == "FontString" and f:IsVisible() and f.__text:find("Achievements %d / %d") end) == 1, "one achievement card for all bounties")
	assert(not textShown("^Still to Come$") and not textShown("^Work in Progress$"), "a to-do card on Bounties")
	J.SetMasterView("E")
	tick(1)
	-- sorting: A to Z, Z to A, and the same order on the page
	local function head(key) return find(function (f) return f.__kind == "Button" and rawget(f, "sort") == key and f:IsVisible() end) end
	local function names()
		local rows = findAll(function (f) return f.__kind == "Button" and f:IsVisible() and f.text and rawget(f, "sort") == nil and tostring(f.text.__text):find("^|cff%x+%a+|r$") end)
		local at = {}
		for _, f in ipairs(rows) do local _, _, _, _, y = f:GetPoint() table.insert(at, { y, (f.text.__text:gsub("|cff%x%x%x%x%x%x", ""):gsub("|r", "")) }) end
		table.sort(at, function (a, b) return a[1] > b[1] end)
		local out = {}
		for _, x in ipairs(at) do table.insert(out, x[2]) end
		return out
	end
	assert(head("bounty-M:name") and head("bounty-M:kills") and head("bounty-M:icons"), "headings that sort")
	head("bounty-M:name").__scripts.OnClick(head("bounty-M:name"))
	tick(1)
	local up = names()
	head("bounty-M:name").__scripts.OnClick(head("bounty-M:name"))
	tick(1)
	local down = names()
	assert(#up > 1 and #up == #down, "rows to sort: " .. #up)
	assert(table.concat(up, " ") ~= table.concat(down, " "), "the second click doesn't turn the order around: " .. table.concat(up, " "))
	for _, key in ipairs({ "rank", "icons", "faction", "level", "gear", "team", "deaths", "kills", "first", "status" }) do
		for _ = 1, 2 do
			head("bounty-M:" .. key).__scripts.OnClick(head("bounty-M:" .. key))
			tick(1)
			assert(not textShown("couldn't be"), "sorting by " .. key .. ": " .. tostring((textShown("couldn't be") or {}).__text))
		end
	end
	J.SetMasterView("H")
	for _, key in ipairs({ "pvpbg", "pvparena", "pvpworld" }) do
		J.OpenSection(key, true)
		tick(2)
		assert(not textShown("couldn't be"), key .. " wasn't drawn: " .. tostring((textShown("couldn't be") or {}).__text))
		assert(textShown("^Work in Progress$"), key .. "'s notice doesn't show when it opens")
	end
	-- the pop-up of an earned achievement
	AchievementAlertFrame_OnClick({ id = 60024 })
	tick(1)
	assert(J.view.section == "achievements", "the pop-up doesn't open the Journal's achievements")
	J.OpenSection("pvpbounty", true)
	tick(1)
	local function fold(key) return find(function (f) return f.__kind == "Button" and rawget(f, "fold") == key and f:IsVisible() end) end
	fold("bounty-M").__scripts.OnClick(fold("bounty-M"))
	tick(1)
	assert(not textShown("Brannoc") and textShown("^Gankers$") and JournalCharDB.pvpClosed["bounty-M"], "a closed guild still lists its members")
	fold("bounty-M").__scripts.OnClick(fold("bounty-M"))
	tick(1)
	assert(textShown("Brannoc") and not JournalCharDB.pvpClosed["bounty-M"], "an opened guild lists nobody")
	J.OpenSection("pvp", true)
	tick(1)
	assert(not textShown("couldn't be"), "Honor Rank wasn't drawn: " .. tostring((textShown("couldn't be") or {}).__text))
	assert(textShown("Reward by Mail") and textShown("Bucketshell") and textShown("Blood Guard"), "the ladder's mailed rewards")
	fold("ladder").__scripts.OnClick(fold("ladder"))
	fold("contributions").__scripts.OnClick(fold("contributions"))
	tick(1)
	fold("contributions").__scripts.OnClick(fold("contributions"))
	tick(1)
	for _, key in ipairs({ "place", "class", "name", "faction", "kills", "honor", "rank", "share" }) do
		head("contributions:" .. key).__scripts.OnClick(head("contributions:" .. key))
		tick(1)
		assert(not textShown("couldn't be"), "sorting Contributions by " .. key .. ": " .. tostring((textShown("couldn't be") or {}).__text))
	end
	fold("contributions").__scripts.OnClick(fold("contributions"))
	tick(1)
	assert(not textShown("Reward by Mail") and not textShown("Personal Rank") and textShown("^Rank Ladder$") and textShown("^Contributions$"), "the closed cards")
	fold("ladder").__scripts.OnClick(fold("ladder"))
	fold("contributions").__scripts.OnClick(fold("contributions"))
	J.SetMasterView("E")
	tick(1)
	assert(not textShown("couldn't be") and textShown("Reward by Mail") and not textShown("Bucketshell"), "the account view shows the rewards as icons")
	assert(J.Pvp.auto.bounty == true, "Bounties has no Auto-sync")
end)

step("PvP World: honor points and where to spend them, Combat above Duels, and the folded parts of Battlegrounds and Arena", function ()
	date = date or os.date
	local function button(text) return find(function (f) return f.__kind == "Button" and f:IsVisible() and tostring(rawget(f, "__fs") and f.__fs.__text or f.__text or "") == text end) end
	local function press(b) b.__scripts.OnClick(b) tick(1) end
	local function fold(key) return find(function (f) return f.__kind == "Button" and rawget(f, "fold") == key and f:IsVisible() end) end
	local function drawn(page) assert(not textShown("couldn't be"), page .. " wasn't drawn: " .. tostring((textShown("couldn't be") or {}).__text)) end
	local function topOf(pattern) local _, _, _, _, y = textShown(pattern):GetPoint() return y end
	assert(J.TOP_TABS[4].subs[1] == "pvpcombat" and J.TOFU_TABS.pvpcombat.name == "World", "World is not PvP's first page")
	J.SetMasterView("E")
	J.OpenSection("pvpcombat", true)
	tick(1)
	drawn("World")
	assert(topOf("^Honor Points$") > topOf("^Combat$") and topOf("^Combat$") > topOf("^Duels$"), "the order of the cards")
	assert(textShown("^8,400$") and textShown("^/ 750,000$"), "the honor held and its cap")
	for _, title in ipairs({ "Account", "Character", "Today", "Yesterday", "Players", "NPCs" }) do assert(textShown("^" .. title .. "$"), title .. "'s cell") end
	-- account: all PvP kills, honor gained, today's, players killed and deaths to them (their pets too), NPCs killed and deaths to them
	for _, value in ipairs({ "3,460", "7,900", "23", "615", "3,010", "61", "450", "79" }) do assert(find(function (f) return f:IsVisible() and tostring(f.__text or ""):find("|cffffffff" .. value .. "|r", 1, true) end), "the account's " .. value) end
	assert(not textShown("Faction Leaders") and not textShown("Honorable Kills"), "old labels on World")
	-- the vendors: asked for when the list opens, one zone once, a locked one says so, and Map flags the one pressed
	press(button("Where to Spend"))
	assert(textShown("^Raider Bork$") and textShown("^War Mount Quartermaster$") and textShown("^Perrin Gravecamp$") and #findAll(function (f) return f.__kind == "FontString" and f:IsVisible() and f.__text == "Orgrimmar" end) == 1, "the honor vendors")
	local maps = findAll(function (f) return f.__kind == "Button" and f.__text == "Map" and f:IsVisible() end)
	assert(#maps == 3, #maps .. " Map buttons")
	local before, asked = #sent, false
	press(maps[2])
	for i = before + 1, #sent do asked = asked or sent[i]:find("^PVPV:%d+:H:12784$") end
	assert(asked, "Map didn't ask for the vendor")
	press(button("Hide Vendors"))
	assert(not textShown("^Raider Bork$") and button("Where to Spend"), "the list didn't close")
	J.SetMasterView("C")
	tick(1)
	drawn("World on Character")
	J.OpenSection("pvparena", true)
	tick(2)
	drawn("Arena")
	assert(button("Nearest Arena Organizer"), "the organizer's button is gone")
	press(button("Where to Spend"))
	assert(textShown("^Nargle Lashcord$"), "the arena point vendors")
	press(button("Hide Vendors"))
	J.SetMasterView("H")
	J.OpenSection("pvpbg", true)
	tick(2)
	drawn("Battlegrounds")
	assert(textShown("Achievements %(Level 19 Bracket%) 1 / 1"), "the level 19 bracket's own list")
	assert(not textShown("hosts a constant battle") and fold("lore-2"), "Lore is not closed at first")
	do
		-- the arrow and the whole line are the button, as wide as the card's achievement bar would be
		local _, _, _, x = fold("lore-2"):GetPoint()
		local _, _, _, left = fold("bg-2"):GetPoint()
		assert(x == left and fold("lore-2"):GetWidth() > fold("bg-2"):GetWidth(), "only a part of the Lore line is a button")
	end
	press(fold("lore-2"))
	assert(textShown("hosts a constant battle") and textShown("Silverwing Sentinels") and JournalCharDB.pvpOpen["lore-2"], "Lore doesn't open")
	press(fold("lore-2"))
	assert(not textShown("hosts a constant battle") and not JournalCharDB.pvpOpen["lore-2"], "Lore doesn't close")
	J.OpenSection("pvp", true)
	tick(1)
	drawn("Honor Rank")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("PvP cards minimize on every page and stay so", function ()
	date = date or os.date
	J.SetMasterView("H")
	local function fold(key) return find(function (f) return f.__kind == "Button" and rawget(f, "fold") == key and f:IsVisible() end) end
	local function click(key)
		local b = assert(fold(key), "no arrow for " .. key)
		b.__scripts.OnClick(b)
		tick(1)
		assert(not textShown("couldn't be"), key .. ": " .. tostring((textShown("couldn't be") or {}).__text))
	end
	local savedCount, savedInfo = GetNumBattlegroundTypes, GetBattlegroundInfo
	GetNumBattlegroundTypes = function () return 2 end
	GetBattlegroundInfo = function (i)
		if i == 1 then return "Random Battleground", true, false, true, 32 end
		return "Warsong Gulch", true, true, false, 2
	end
	-- page, card, a text that goes when it closes, a text that stays; Warsong Gulch is the Call to Arms here
	for _, c in ipairs({
		{ "pvpbg", "bg-2", nil, "^Warsong Gulch$" }, { "pvpbg", "bg-random", nil, "^Random" }, { "pvpbg", "bg-wg", "Vault of Archavon:", "^Wintergrasp$" }, { "pvpbg", "bg-results", nil, "^Results by Battleground$" },
		{ "pvparena", "arena-2", nil, "2v2" }, { "pvparena", "arena-3", nil, "3v3" }, { "pvparena", "arena-5", nil, "5v5" }, { "pvparena", "arena-results", "^Dalaran Sewers$", "^Results by Arena$" },
		{ "pvpworld", "world-EP", "Eastwall Tower", "^Eastern Plaguelands$" }, { "pvpworld", "world-GURU", nil, "^Gurubashi Arena$" },
		{ "pvpcombat", "combat", "^NPCs$", "^Combat$" }, { "pvpcombat", "duels", nil, "^Duels$" },
		{ "pvpbosses", "bosses-H", "^King Varian Wrynn$", "^Alliance Leaders$" }, { "pvpbosses", "bosses-cities", nil, "^City Raids and Defense$" },
	}) do
		local page, key, goes, stays = c[1], c[2], c[3], c[4]
		J.OpenSection(page, true)
		tick(1)
		assert(not textShown("couldn't be"), page .. ": " .. tostring((textShown("couldn't be") or {}).__text))
		if goes then assert(textShown(goes), key .. " open: " .. goes) end
		click(key)
		assert(JournalCharDB.pvpClosed[key], key .. " wasn't saved as closed")
		assert(textShown(stays), key .. " closed: its title is gone")
		if goes then assert(not textShown(goes), key .. " closed: still shows " .. goes) end
		-- left and opened again
		J.OpenSection("dungeons", true)
		J.OpenSection(page, true)
		tick(1)
		assert(textShown(stays) and not (goes and textShown(goes)), key .. " didn't stay closed")
		click(key)
		assert(not JournalCharDB.pvpClosed[key], key .. " didn't open again")
		if goes then assert(textShown(goes), key .. " opened again: " .. goes) end
	end
	GetNumBattlegroundTypes, GetBattlegroundInfo = savedCount, savedInfo
	-- a pair in one row: a closed card keeps its own height, two closed ones share one
	local pg = J.Pvp.bossesPanel.pg
	local one, two = { low = -50, open = false }, { low = -200, open = true }
	assert(pg:RowEnds({ one, two }) == -200 and one.bottom == -50 and two.bottom == -200, "a closed card beside an open one")
	two = { low = -60, open = false }
	assert(pg:RowEnds({ one, two }) == -60 and one.bottom == -60 and two.bottom == -60, "two closed cards")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("PvP Cities: both factions' targets, models, Map, and the sub-tab names", function ()
	date = date or os.date
	J.SetMasterView("E")
	J.Pvp.RefreshCompletion()
	J.OpenSection("pvpbosses", true)
	tick(1)
	assert(subLabel("Cities") == "Cities (2/5 | 1/5)", "the shown label on Account: " .. subLabel("Cities"))
	assert(subLabel("Bounties") == "Bounties (20% | 0%)" and subLabel("Objectives"):find("^Objectives %(") and subLabel("World") ~= "not shown", "the other sub-tabs' names")
	assert(not textShown("couldn't be"), "the page wasn't drawn: " .. tostring((textShown("couldn't be") or {}).__text))
	for _, name in ipairs({ "Alliance Leaders", "Horde Leaders", "King Magni Bronzebeard", "High Tinker Mekkatorque", "Cairne Bloodhoof", "Vol'jin" }) do assert(textShown("^" .. name .. "$"), name .. " not shown") end
	for _, gone in ipairs({ "^Thunder Bluff$", "^by ", "^Not Killed$", "^Killed" }) do assert(not textShown(gone), gone .. " is still on a card") end
	-- Info opens one leader's icons under its card: Auto Attack first, then what it casts; again closes it.
	local function buttonsNamed(name) return findAll(function (f) return f.__kind == "Button" and f.__text == name and f:IsVisible() end) end
	local function swords() return #findAll(function (f) return f.__kind == "Texture" and f:IsVisible() and tostring(f:GetTexture()):find("INV_Sword_04", 1, true) end) end
	local none = swords()
	assert(#buttonsNamed("Info") == 10, #buttonsNamed("Info") .. " Info buttons")
	buttonsNamed("Info")[1].__scripts.OnClick(buttonsNamed("Info")[1])
	assert(swords() == none + 1, "Info didn't show the auto attack")
	buttonsNamed("Info")[2].__scripts.OnClick(buttonsNamed("Info")[2])
	assert(swords() == none + 2, "a second leader's Info closed the first")
	J.OpenSection("dungeons", true)
	J.OpenSection("pvpbosses", true)
	tick(1)
	assert(swords() == none + 2, "Info didn't stay open")
	for i = 1, 2 do buttonsNamed("Info")[i].__scripts.OnClick(buttonsNamed("Info")[i]) end
	assert(swords() == none, "Info didn't close")
	-- A model shows only while its card is wholly in the scroll area, and lies outside it.
	local area = find(function (f) return f.__kind == "ScrollFrame" and f:IsVisible() and f.__parent == J.Pvp.bossesPanel end)
	local function modelsShown() return findAll(function (f) return f.__kind == "DressUpModel" and f.__parent == J.Pvp.bossesPanel and f:IsVisible() end) end
	area:SetHeight(520)
	J.SetMasterView("H")
	tick(1)
	assert(#modelsShown() == 5 and textShown("^Alliance Leaders$") and not textShown("^Horde Leaders$"), "the Horde view: " .. #modelsShown() .. " models")
	assert(subLabel("Cities") == "Cities (2/5, 40%)", "the shown label on a faction view: " .. subLabel("Cities"))
	area:SetVerticalScroll(120)
	area.__scripts.OnVerticalScroll(area, 120)
	assert(#modelsShown() == 0, "models over a scrolled page")
	area:SetVerticalScroll(0)
	area.__scripts.OnVerticalScroll(area, 0)
	assert(#modelsShown() == 5, "models didn't come back")
	J.SetMasterView("E")
	tick(1)
	assert(#modelsShown() == 10, "the account view: " .. #modelsShown() .. " models")
	assert(textShown("^City Raids and Defense$"), "the city achievements' card")
	assert(find(function (f) return f.__kind == "Texture" and f:IsVisible() and tostring(f:GetTexture()):find("symbol_gnome") end), "Mekkatorque's symbol")
	-- Map flags the boss's own spawn.
	local maps = findAll(function (f) return f.__kind == "Button" and f.__text == "Map" and f:IsVisible() end)
	assert(#maps == 10, #maps .. " Map buttons")
	local before, asked = #sent, false
	maps[1].__scripts.OnClick(maps[1])
	tick(1)
	for i = before + 1, #sent do asked = asked or sent[i]:find("^BTYM:%d+:29611:0:0$") end
	assert(asked, "Map didn't ask for the first boss's spawn")
	J.Pvp.LoadAutoSync("bosses", false)
	tick(1)
	assert(J.Pvp.auto.bosses == false and J.Pvp.auto.combat == true, "Auto-sync's seventh switch")
	J.OpenSection("pvpcombat", true)
	tick(1)
	assert(#modelsShown() == 0, "models left over another page")
end)

step("Accomplishments: achievements, statistics, titles, and the challenges board, each by character, faction, and account", function ()
	date = date or os.date
	local names = { "GetAchievementInfo", "GetAchievementCategory", "GetCategoryList", "GetStatisticsCategoryList", "GetCategoryInfo", "GetCategoryNumAchievements", "GetAchievementNumCriteria", "GetAchievementCriteriaInfo", "GetStatistic", "GetCurrentTitle", "SetCurrentTitle" }
	local saved = {}
	for _, n in ipairs(names) do saved[n] = _G[n] or false end
	local client = {
		[6] = { "Level 10", 10, true, 12, 19, 25, "Reach level 10.", 92 }, [7] = { "Level 20", 10, false, nil, nil, nil, "Reach level 20.", 92 }, [610] = { "For the Alliance", 20, false, nil, nil, nil, "Kill them.", 95 },
		[700] = { "Old Feat", 0, false, nil, nil, nil, "Gone.", 81 }, [900] = { "Outland Hero", 10, false, nil, nil, nil, "Do Outland.", 92 }, [701] = { "Realm First! Miner", 0, false, nil, nil, nil, "Mine.", 81 }, [1020] = { "Ten Tabards", 10, false, nil, nil, nil, "Equip 10 tabards.", 92 },
		[908] = { "Call to Arms!", 10, false, nil, nil, nil, "Do the dailies.", 95 }, [909] = { "Call to Arms!", 10, false, nil, nil, nil, "Do the dailies.", 95 },
		[166] = { "Flag Hero", 10, false, nil, nil, nil, "Carry flags.", 95 }, [1786] = { "School of Hard Knocks", 10, false, nil, nil, nil, "Take your orphan.", 92 },
		[60] = { "Total deaths", 0, false, nil, nil, nil, "", 122 }, [328] = { "Total gold", 0, false, nil, nil, nil, "", 122 }, [1125] = { "Bandage used most", 0, false, nil, nil, nil, "", 122 },
		[60000] = { "Unfallen", 0, false, nil, nil, nil, "", 81 }, [60001] = { "Self-Founded", 0, false, nil, nil, nil, "", 81 }, [60005] = { "Master of Challenges", 0, false, nil, nil, nil, "", 81 },
	}
	-- 611, the other faction's, is one the client doesn't give.
	GetAchievementInfo = function (id, i)
		if i then id = ({ [92] = { 7, 6 } })[id] and ({ 7, 6 })[i] end
		local a = client[id]
		if a then return id, a[1], a[2], a[3], a[4], a[5], a[6], a[7], 0, "Interface\\Icons\\A", "" end
	end
	GetAchievementCategory = function (id) return client[id] and client[id][8] end
	GetCategoryList = function () return { 92, 95, 81 } end
	GetStatisticsCategoryList = function () return { 1, 122 } end
	GetCategoryInfo = function (id) return ({ [92] = "General", [95] = "Player vs. Player", [81] = "Feats of Strength", [1] = "Character", [122] = "Deaths" })[id], id == 122 and 1 or -1, 0 end
	GetCategoryNumAchievements = function (id) return id == 92 and 2 or 0 end
	GetAchievementNumCriteria = function (id) return (id == 7 or id == 1125) and 1 or 0 end
	GetAchievementCriteriaInfo = function (id) if id == 1125 then return "Heavy Runecloth", 0, false, 0, 1, "", 0, 0, "", 501 end return "Reach level 20", 0, false, 12, 20, "", 0, 0, "12 / 20", 71 end
	GetStatistic = function (id) return id == 60 and "7" or "--" end
	local title = -1
	GetCurrentTitle = function () return title end
	SetCurrentTitle = function (bit_) title = bit_ end
	local A = J.Accomplish
	J.Account.Refresh()
	backgroundProgress = true
	syncMissing = 7
	J.Fire("CACHE_RESET")
	tick(1)

	-- asked for before the list is loaded: opens once it is (A8)
	Journal.OpenAchievement(7)
	tick(2)
	assert(J.view.section == "achievements" and textShown("^Level 20$") and textShown("Reach level 20%.$"), "OpenAchievement before the list loaded didn't open it")
	local function cell(name) return find(function (f) return f.__kind == "Button" and rawget(f, "spec") and f.spec.name == name and f:IsVisible() end) end
	local function block(test) return find(function (f) return rawget(f, "block") and f:IsVisible() and test(f.block) end) end
	-- the series is one card: n of m, then the furthest character's progress; its steps under it while open
	assert(textShown("^1 of 2 · Zhaal 20 / 20$") and cell("Level 10"), "the series' card or its open steps")
	-- the detail: one PROGRESS line for one both factions can earn outside PvP, the furthest character, the union only as a note
	assert(textShown("^PROGRESS$") and textShown("^CRITERIA$") and textShown("^SERIES$"), "detail sections")
	assert(block(function (b) return b.text == "Zhaal 20 / 20" end) and not textShown("Horde|r  Zhaal 20 / 20$"), "one progress line outside PvP")
	assert(textShown("It completes when one of them gets there%.$"), "the together note")
	assert(textShown("^7$") and not textShown("Origin"), "the ID at the bottom, no origin line")
	assert(A.byId[6].doneHere and A.byId[6].first.name == "Zhaal" and A.byId[6].by.A.name == "Tester", "who earned it")
	-- the viewer has a server-only achievement another Alliance character earned first: done here all the same
	assert(A.byId[60001].doneHere and A.byId[60001].by.A.name == "Brannoc" and J.DoneIn(A.byId[60001], "C"), "the viewer's own, not first of its faction")
	assert(textShown("^Accomplishments %("), "top tab's title")
	-- the Sync row, by the server's count
	assert(textShown("^Your character is out of sync with the journal%. Sync%?$") and buttonShown("Sync now"), "Sync row")
	-- the points card and Recently earned follow the view, over distinct achievements
	assert(textShown("^4 / 12$") and textShown("^achievements earned$") and textShown("^Recently earned$") and textShown("^Zhaal %d%d/%d%d/%d%d$"), "summary row")
	-- Sync now copies, says so once, and leaves the row without its notice
	local syncButton = find(function (f) return f.__kind == "Button" and f:IsVisible() and f.GetText and f:GetText() == "Sync now" end)
	syncButton.__scripts.OnClick(syncButton)
	tick(2)
	assert(chatShown("Sync copied 7 achievements from your account to this character%. 3 achievements wait for a later progression stage%."), "Sync's summary line")
	assert(AlertFrame.events.ACHIEVEMENT_EARNED and syncMissing == 0 and not textShown("out of sync with the journal"), "after Sync now")
	J.Sync.SetAuto("ach", false)
	tick(1)
	assert(not syncAuto, "Auto-sync off")
	-- the login run says nothing when it copies nothing
	local lines = #chatLines
	J.Sync.Run("ach", function (result) J.Sync.Report(result, true) end, true)
	tick(1)
	assert(#chatLines == lines, "an empty login run printed something")
	local series = find(function (f) return f.__kind == "Button" and rawget(f, "spec") and f.spec.series and f:IsVisible() end)
	series.__scripts.OnClick(series)
	tick(1)
	assert(not cell("Level 10"), "a closed series still shows its steps")

	-- counts: distinct achievements, both factions' exclusives on the account, Feats of Strength left out
	local function count(view) local d, n = A.Count(A.Counted(), view) return d .. "/" .. n end
	assert(count("E") == "4/12" and count("C") == "1/8" and count("A") == "1/8" and count("H") == "4/8", "counts: " .. count("E") .. " " .. count("C") .. " " .. count("A") .. " " .. count("H"))
	assert(J.ViewsOf("achievements") and J.ViewsOf("titles") and not J.ViewsOf("statistics"), "views registered with the master view")
	local function rail(name) return find(function (f) return f.__kind == "Button" and rawget(f, "category") and f.category.name == name and f:IsVisible() end) end
	rail("Player vs. Player").__scripts.OnClick(rail("Player vs. Player"))
	tick(1)
	-- each faction's version of one achievement is one card on the account view: started while only one faction has it
	assert(cell("For the Horde, Brothers").spec.state == "started" and cell("For the Horde, Brothers").spec.line:find("^Horde: Zhaal .* · Alliance: not started$") and not cell("For the Alliance"), "a pair's card, earned by one faction")
	local function cards(name) local n = 0 find(function (f) if f.__kind == "Button" and rawget(f, "spec") and f.spec.name == name and f:IsVisible() then n = n + 1 end end) return n end
	assert(cards("Call to Arms!") == 1 and cell("Call to Arms!").spec.line == "Horde: Zhaal 2 / 4 · Alliance: 0 / 4", "a pair's card, by the faction further along")
	-- its detail: both factions' progress, the criteria of the version shown, the other a click away
	cell("Call to Arms!").__scripts.OnClick(cell("Call to Arms!"))
	tick(1)
	assert(textShown("Horde|r  Zhaal 2 / 4$") and textShown("Alliance|r  0 / 4$") and textShown("^CRITERIA %(|cffff5555Horde|r%)$") and textShown("^2 / 4$") and textShown("^909$"), "a pair's progress lines")
	local otherLine = block(function (b) return b.text and b.text:find("Alliance|r  0 / 4$") end)
	otherLine.__scripts.OnClick(otherLine)
	tick(1)
	assert(textShown("^908$") and textShown("^CRITERIA %(|cff6699ffAlliance|r%)$") and textShown("^0 / 4$") and textShown("Horde|r  Zhaal 2 / 4$"), "the pair's other version")
	assert(cell("Call to Arms!").spec.selected, "the pair's card stays selected")
	Journal.OpenAchievement(610)
	tick(1)
	assert(textShown("^For the Horde, Brothers$") and textShown("Horde|r  Zhaal %d%d/%d%d/%d%d$"), "the other version's own name")
	J.SetMasterView("C")
	tick(1)
	assert(not textShown("For the Horde") and textShown("^For the Alliance$") and textShown("^1 / 8$"), "the character view")
	J.SetMasterView("H")
	tick(1)
	assert(textShown("^For the Horde, Brothers$") and textShown("^4 / 8$"), "the Horde view")
	J.SetMasterView("E")
	tick(1)
	rail("General").__scripts.OnClick(rail("General"))
	tick(1)
	assert(cell("Outland Hero").spec.state == "done" and cell("Outland Hero").fill:IsShown() and cell("Level 10") == nil, "card states: one character is enough outside PvP")
	cell("Outland Hero").__scripts.OnClick(cell("Outland Hero"))
	tick(1)
	assert(textShown("^PROGRESS$"), "the details of the card clicked")

	-- a PvP one both factions can earn: each faction's progress, and done on the account view only with both
	assert(A.byId[166].scope == "faction" and A.byId[1786].scope == "faction" and not A.byId[900].scope and not A.byId[610].scope, "which ones are counted for each faction")
	rail("Player vs. Player").__scripts.OnClick(rail("Player vs. Player"))
	tick(1)
	assert(cell("Flag Hero").spec.state == "started" and not cell("Flag Hero").fill:IsShown() and cell("Flag Hero").spec.line:find("^Horde: Zhaal .* · Alliance: Tester 3 / 5$") and cell("Flag Hero").spec.amount.have == 3, "a PvP card one faction has: " .. tostring(cell("Flag Hero").spec.line))
	cell("Flag Hero").__scripts.OnClick(cell("Flag Hero"))
	tick(1)
	assert(textShown("Horde|r  Zhaal %d%d/%d%d/%d%d$") and textShown("Alliance|r  Tester 3 / 5$") and textShown("^CRITERIA %(|cff6699ffAlliance|r%)$") and textShown("^3 / 5$"), "a PvP one's detail, the faction still at it")
	J.SetMasterView("H")
	tick(1)
	assert(cell("Flag Hero").spec.state == "done" and cell("Flag Hero").fill:IsShown(), "done on the Horde view")
	J.SetMasterView("A")
	tick(1)
	assert(cell("Flag Hero").spec.state == "started" and cell("Flag Hero").spec.line == "Tester 3 / 5", "in progress on the Alliance view")
	J.SetMasterView("E")
	tick(1)
	-- the labels of the sub-tabs beside it fill in without opening them
	assert(subLabel("Achievements") == "Achievements (4/8 | 1/8)" and subLabel("Titles"):find("^Titles %(%d+%% | %d+%%%)$") and subLabel("Challenges") == "Challenges and Progression" and subLabel("Statistics") == "Statistics", "the sub-tabs' labels: " .. table.concat({ subLabel("Achievements"), subLabel("Titles"), subLabel("Challenges") }, "; "))

	-- any of these count: the stock line and bar, the list behind the caret
	Journal.OpenAchievement(1020)
	tick(1)
	assert(textShown("^Any 2 of 3$") and textShown("^1 / 2$") and not textShown("Consortium Tabard"), "the stock criteria")
	local caret = block(function (b) return b.toggle end)
	assert(caret and caret.__kind == "Button", "the caret beside the bar")
	caret.__scripts.OnClick(caret)
	tick(1)
	local tabard = block(function (b) return b.text == "Consortium Tabard" end)
	assert(tabard and tabard.block.done and tabard.block.item == 31776 and textShown("Contest Winner's Tabard"), "the expanded list or what the account has of it")
	assert(textShown("^WHERE$") and buttonShown("Map") == nil, "where, without a map flag for a vendor")
	-- earned: a full bar, no WHERE, and no guess at which ones counted
	local by = A.byId[1020].by
	A.byId[1020].by, A.byId[1020].first = { A = { guid = 3, date = 1766016000, name = "Brannoc" } }, { guid = 3, date = 1766016000, name = "Brannoc" }
	J.SetMasterView("A")
	Journal.OpenAchievement(1020)
	tick(1)
	assert(textShown("^2 / 2$") and textShown("no longer keeps which ones counted%.$") and not textShown("^WHERE$"), "an earned achievement whose progress the core deleted")
	A.byId[1020].by, A.byId[1020].first = by, nil
	J.SetMasterView("E")
	-- a zone's quests
	Journal.OpenAchievement(900)
	tick(1)
	caret = block(function (b) return b.toggle end)
	caret.__scripts.OnClick(caret)
	tick(1)
	assert(textShown("^Lost Boots$") and textShown("^Grateful$"), "the zone's quests")
	-- Feats of Strength in subsections
	Journal.OpenAchievement(701)
	tick(1)
	assert(rail("Realm Firsts") and rail("Rare Mounts") and rail("Professions") and textShown("^Realm First! Miner$"), "Feats of Strength subsections")
	-- a Realm First opens its subcategory, and its hover says that everyone earns it; Realm Firsts itself has nothing of its own and shows a bar per subcategory, never what is in them
	assert(JournalCharDB.tofuAchievements.category == 15253, "a Realm First didn't open its subcategory: " .. tostring(JournalCharDB.tofuAchievements.category))
	wipe(tipLines)
	cell("Realm First! Miner").__scripts.OnEnter(cell("Realm First! Miner"))
	assert(table.concat(tipLines, " "):find("early players have no advantage", 1, true), "a Realm First's hover: " .. table.concat(tipLines, " / "))
	local firsts = rail("Realm Firsts")
	firsts.__scripts.OnClick(firsts)
	tick(1)
	assert(JournalCharDB.tofuAchievements.category == 15249 and not cell("Realm First! Miner") and textShown("^%d / 3$"), "Realm Firsts lists what is in its subcategories, or has no bars")
	-- the Filter, and OpenAchievement through it
	J.SetFilterShown("achievements", "earned", false)
	Journal.OpenAchievement(900)
	tick(1)
	assert(cell("Outland Hero") and J.FilterShown("achievements", "earned"), "OpenAchievement didn't open a filtered one")
	-- Back returns to the tab that opened it
	J.OpenSection("pvp", true)
	tick(1)
	Journal.OpenAchievement(7)
	tick(1)
	assert(not block(function (b) return b.text and b.text:find("^Back to") end), "the detail panel has a Back button of its own")
	J.backButton.__scripts.OnClick(J.backButton)
	tick(1)
	assert(J.view.section == "pvp", "Back didn't go back")

	J.OpenSection("statistics", true)
	tick(2)
	assert(textShown("^Total deaths$") and textShown("^7$") and textShown("^1,200$") and textShown("^1,500$"), "statistics columns")
	assert(textShown("^Heavy Runecloth$"), "the leading criterion's name")

	J.OpenSection("titles", true)
	tick(2)
	-- the title in use, the count, and the latest ones first (Loremaster 12/20, Scout 12/19, Private 12/18)
	assert(textShown("^Current title$") and textShown("^None$") and textShown("^3 / 4 titles earned$"), "the title in use and the count")
	local tiles = {}
	find(function (f) if f.__kind == "Button" and rawget(f, "recent") and f:IsVisible() then table.insert(tiles, f.recent.name) end end)
	assert(#tiles == 3, "recent titles: " .. table.concat(tiles, ", "))
	-- the sidebar: an icon and a count on every row, no All Titles, a class's title left out of the character view
	assert(not rail("All Titles") and not rail("No Known Source") and rail("Realm Firsts").progress:IsShown() and rail("Realm Firsts").shownIcon, "the sidebar's rows")
	rail("Realm Firsts").__scripts.OnClick(rail("Realm Firsts"))
	tick(1)
	assert(not rail("Classes") and cell("Tester the Dreamwalker") and cell("Tester the Dreamwalker").spec.description:find("^Realm First! Miner"), "a Realm First's title and its source")
	J.SetMasterView("C")
	tick(1)
	assert(not rail("Realm Firsts"), "a druid's title in the character view")
	J.SetMasterView("E")
	rail("Unobtainable").__scripts.OnClick(rail("Unobtainable"))
	tick(1)
	assert(cell("Gladiator Tester") and not cell("Loremaster Tester"), "title groups")
	rail("Player vs. Player").__scripts.OnClick(rail("Player vs. Player"))
	tick(1)
	assert(not cell("Scout Tester"), "a category lists its subcategory's titles")
	rail("Honor Ranks").__scripts.OnClick(rail("Honor Ranks"))
	tick(1)
	assert(cell("Scout Tester").spec.status == "On another character", "a title another character has")
	assert(not cell("Scout Tester").equip:IsShown() and not cell("Scout Tester").source:IsShown(), "Equip on a title this character lacks, or Source without an achievement")
	-- Equip puts a title on, and the page shows the choice at once; Remove takes it off; a click on the card does nothing
	cell("Private Tester").__scripts.OnClick(cell("Private Tester"))
	tick(1)
	assert(title ~= 1 and cell("Private Tester").equip:IsShown() and cell("Private Tester").equip:IsEnabled() and cell("Private Tester").equip:GetText() == "Equip", "the Equip button, or a click on the card put the title on")
	cell("Private Tester").equip.__scripts.OnClick(cell("Private Tester").equip)
	tick(1)
	assert(not cell("Private Tester").equip:IsEnabled() and cell("Private Tester").equip:GetText() == "Equipped" and cell("Private Tester").source:IsShown(), "the title in use")
	assert(title == 1 and textShown("^Private Tester$") and buttonShown("Remove"), "putting a title on")
	local remove = find(function (f) return f.__kind == "Button" and f.__text == "Remove" and f:IsVisible() end)
	remove.__scripts.OnClick(remove)
	tick(4)
	assert(title == -1 and textShown("^None$") and cell("Private Tester").equip:IsEnabled(), "taking a title off")
	-- the source: an honor rank's is the achievement for holding it
	cell("Private Tester").source.__scripts.OnClick(cell("Private Tester").source)
	tick(1)
	assert(J.view.section == "achievements" and textShown("^Reach level 10%.$"), "an honor rank's source")
	J.OpenSection("titles", true)
	tick(1)
	rail("Quests and Exploration").__scripts.OnClick(rail("Quests and Exploration"))
	tick(1)
	assert(buttonShown("Source"), "the Source button")
	cell("Loremaster Tester").source.__scripts.OnClick(cell("Loremaster Tester").source)
	tick(1)
	assert(J.view.section == "achievements" and textShown("^Reach level 10%.$"), "a title's source")

	-- one Filter, in the title bar, on both pages with a list
	for _, key in ipairs({ "achievements", "titles" }) do
		J.OpenSection(key, true)
		tick(1)
		assert(J.filterButton:IsVisible() and J.filterButton:IsEnabled() and #findAll(function (f) return f.__kind == "Button" and f:IsVisible() and f.__text == "Filter" end) == 1, "the Filter of " .. key)
	end

	-- the challenges and progression board: a table with a cell per class and achievement, and this character's choices
	JournalCharDB.view.section = "progression" -- a choice saved before the two were joined
	J.OpenSection("challenges", true)
	tick(2)
	local function press(f) f.__scripts.OnClick(f) end
	local function cellOf(class, name) return find(function (f) return f.__kind == "Button" and rawget(f, "standings") and f.col.name == name and f.__parent.class == class and f:IsVisible() end) end
	local function mark(class, name)
		local m = cellOf(class, name)
		local text = tostring(m.text:GetText())
		assert(m.back:IsShown() == (m.check:IsShown() or text ~= "-" and text ~= "X" and text ~= ""), "a cell done or in progress is shaded, and no other: " .. text)
		return m.check:IsShown() and "check" or tostring(m.text:GetText())
	end
	local function pick(name) return find(function (f) return f.__kind == "Button" and rawget(f, "pick") and f.pick.name == name and f:IsVisible() end) end
	-- A hover's lines as one text.
	local function hover(f)
		local lines, line, double = {}, GameTooltip.AddLine, GameTooltip.AddDoubleLine
		GameTooltip.AddLine = function (_, text) table.insert(lines, tostring(text)) end
		GameTooltip.AddDoubleLine = function (_, a, b) table.insert(lines, a .. " = " .. b) end
		f.__scripts.OnEnter(f)
		GameTooltip.AddLine, GameTooltip.AddDoubleLine = line, double
		return table.concat(lines, "\n")
	end
	assert(not J.filterButton:IsEnabled() and J.ViewsOf("challenges").E and not J.ViewsOf("challenges").C, "the board's Filter and views")
	assert(mark(1, "Hardcore") == "34" and mark(1, "Classic") == "-" and mark(2, "Hardcore") == "check" and mark(2, "Self-Made") == "20" and mark(2, "Classic") == "T1" and mark(2, "Outland") == "-" and mark(2, "Lord of Azeroth") == "1/3" and mark(6, "Classic") == "", "the marks")
	local tip = hover(cellOf(2, "Hardcore"))
	assert(tip:find("dead for good.", 1, true) and tip:find("Rewards at level 80\n+7 talent points\nTitle: Tester the Unfallen", 1, true) and tip:find("Redemption code: Lil Phylactery", 1, true) and tip:find("Zhaal|r = Completed " .. J.FormatDate(1766016000), 1, true), "a cell's hover: " .. tip)
	assert(hover(cellOf(2, "Classic")):find("1. Molten Core cleared", 1, true) and hover(cellOf(6, "Classic")):find("nothing to earn", 1, true), "an expansion's hover")
	-- the choices: a box on each goal this character doesn't hold, one question for all ticked, and a refusal is said
	assert(pick("Hardcore").status:GetText() == "Level 34" and not pick("Hardcore").box:IsVisible() and pick("Self-Made").box:IsVisible() and pick("Exiled").box:IsVisible() and pick("Progression").box:IsVisible(), "the boxes")
	assert(pick("Hardcore").text:GetText() == "If you die, this character is dead for good." and pick("Hardcore").rewards:GetText():find("^%+7 talents, the Unfallen, .*Lil Phylactery$"), "a row's lines: " .. tostring(pick("Hardcore").rewards:GetText()))
	tip = hover(pick("Exiled"))
	assert(tip:find("No portal will take you there.", 1, true) and tip:find("+1 talent point\nTitle: Tester the Unwelcome", 1, true) and tip:find("Click to tick or untick it.\nClick the icon", 1, true), "a choice's hover: " .. tip)
	assert(pick("Hardcore").back:IsShown() and not pick("Exiled").back:IsShown() and pick("Exiled").rewards:GetText():find("^%+1 talent,"), "a taken challenge is shaded, one not taken isn't")
	local function tickBox(name)
		local box = pick(name).box
		box:SetChecked(true)
		box.__scripts.OnClick(box)
	end
	local take = find(function (f) return f.__kind == "Button" and f.__text == "Take" and f:IsVisible() end)
	assert(not take:IsEnabled(), "Take without a tick")
	tickBox("Exiled")
	press(pick("Progression")) -- the card ticks its box, and unticks it
	assert(pick("Progression").box:GetChecked() and pick("Progression").back:IsShown() and J.view.section == "challenges", "a click on a card ticks it")
	press(pick("Progression"))
	assert(not pick("Progression").box:GetChecked() and not pick("Progression").back:IsShown() and take.__text == "Take 1", "a second click unticks it")
	press(pick("Progression"))
	assert(take.__text == "Take 2" and take:IsEnabled(), "Take counts the ticks")
	local ask = function () return find(function (f) return rawget(f, "accept") and rawget(f, "cancel") and f:IsVisible() end) end
	take.__scripts.OnClick(take)
	assert(ask() and ask().text:GetText():find("You are banished from GM Island. No portal will take you there.", 1, true) and ask().text:GetText():find("The world opens up", 1, true) and not ask().text:GetText():find("Self-Made", 1, true), "the question names what is ticked, with its full rules")
	ask().cancel.__scripts.OnClick(ask().cancel)
	assert(not ask() and pick("Exiled").status:GetText() == "", "Cancel takes nothing")
	take.__scripts.OnClick(take)
	ask().accept.__scripts.OnClick(ask().accept)
	tick(1)
	assert(UIErrorsFrame.messages[#UIErrorsFrame.messages] == "Progression: Characters past level 1 can't take a challenge.", "the refusal: " .. tostring(UIErrorsFrame.messages[#UIErrorsFrame.messages]))
	assert(pick("Exiled").status:GetText() == "Level 34" and mark(1, "Exiled") == "34" and not pick("Exiled").box:IsVisible() and pick("Exiled").back:IsShown() and not pick("Self-Made").back:IsShown() and pick("Self-Made").status:GetText() == "Not taken" and not pick("Self-Made").box:IsVisible() and not take:IsVisible(), "the board after taking one")
	for _, name in ipairs({ "Hardcore", "Self-Made", "Progression" }) do hover(pick(name)) end
	J.SetMasterView("A")
	tick(1)
	assert(mark(2, "Hardcore") == "-" and mark(2, "Self-Made") == "20", "the Alliance view")
	J.SetMasterView("C")
	tick(1)
	assert(J.ViewFor("challenges") == J.OwnFaction(), "Character shows the character's own faction")
	J.SetMasterView("E")
	tick(1)
	press(cellOf(2, "Hardcore"))
	tick(1)
	assert(J.view.section == "achievements", "a cell doesn't open its achievement")
	J.OpenSection("challenges", true)
	tick(1)
	press(pick("Hardcore").open)
	tick(1)
	assert(J.view.section == "achievements", "a choice's icon doesn't open its achievement")
	J.OpenSection("challenges", true)
	tick(1)
	press(pick("Hardcore"))
	tick(1)
	assert(J.view.section == "achievements", "a choice doesn't open its achievement")
	J.OpenSection("challenges", true)
	tick(1)
	for _, n in ipairs(names) do _G[n] = saved[n] or nil end
	backgroundProgress = false
end)

step("Accomplishments: REWARDS, the category tree, and Challenges and Progression", function ()
	local names = { "GetAchievementInfo", "GetAchievementCategory", "GetCategoryList", "GetStatisticsCategoryList", "GetCategoryInfo", "GetCategoryNumAchievements", "GetAchievementNumCriteria", "GetAchievementCriteriaInfo" }
	local saved = {}
	for _, n in ipairs(names) do saved[n] = _G[n] or false end
	local client = {
		[6] = { "Level 10", 10, "Reach level 10.", 92, "" }, [2143] = { "Leading the Cavalry", 10, "Obtain 50 mounts.", 92, "Reward: Albino Drake" }, [60007] = { "Warrior at 80", 10, "Reach level 80 as a warrior.", 92, "" },
		[60035] = { "First Stripes", 10, "Be a Sergeant.", 95, "" }, [60036] = { "First Stripes", 10, "Be a Sergeant.", 95, "" }, [60023] = { "The Full Flagg", 10, "Use any 2 of the 3 lists.", 95, "" }, [399] = { "Unsorted PvP", 10, "Fight.", 95, "" }, [60019] = { "Nineteen Flags", 10, "Capture 19 flags.", 14804, "" },
		[60166] = { "Azeroth Reclaimed: Warrior", 10, "Clear Azeroth.", 15207, "" }, [60266] = { "Azeroth Reclaimed: Warrior", 10, "Clear Azeroth.", 15207, "" }, [60176] = { "Azeroth Reclaimed", 50, "Every class.", 15207, "" }, [60276] = { "Azeroth Reclaimed", 50, "Every class.", 15207, "" },
		[60100] = { "The Unfallen: Warrior", 10, "Hardcore.", 15201, "" }, [60299] = { "Making the Impossible Possible", 100, "Everything at once.", 15200, "" },
	}
	local categories = { [92] = { "General", -1 }, [95] = { "Player vs. Player", -1 }, [14804] = { "Warsong Gulch", 95 }, [15200] = { "Challenges and Progression", -1 }, [15201] = { "Hardcore", 15200 }, [15207] = { "Progression", 15200 } }
	local listed = { [15207] = { 60176, 60166 } }
	GetAchievementInfo = function (id, i)
		if i then id = listed[id] and listed[id][i] end
		local a = client[id]
		if a then return id, a[1], a[2], false, nil, nil, nil, a[3], 0, "Interface\\Icons\\A", a[5] end
	end
	GetAchievementCategory = function (id) return client[id] and client[id][4] end
	GetCategoryList = function () return { 92, 95, 14804, 15200, 15201, 15207 } end
	GetStatisticsCategoryList = function () return {} end
	GetCategoryInfo = function (id) return categories[id][1], categories[id][2], 0 end
	GetCategoryNumAchievements = function (id) return listed[id] and #listed[id] or 0 end
	GetAchievementNumCriteria = function (id) return id == 60023 and 3 or 0 end
	GetAchievementCriteriaInfo = function (id, i) return ({ "Scrolls", "Potions", "Runes" })[i], 0, false, 0, 1, "", 0, 0, "", 60022 + i end
	local A = J.Accomplish
	overhaul = {
		ACH = { "6,0,-,0", "2143,0,-,0", "60007,0,-,0", "60035,0,A,0", "60036,0,H,0", "60023,0,-,0", "399,0,-,0", "60019,0,A,0", "60100,8,A,0", "60166,8,A,0", "60266,8,H,0", "60176,8,A,0", "60276,8,H,0", "60299,8,-,0" },
		ACHG = { "C,92,0,1,Achievement_General,General,-", "C,15216,92,1,Ability_Mount_RidingHorse,Mount Collection,-", "C,15219,92,1,INV_Misc_Toy_10,Toys,-", "C,95,0,1,Achievement_BG_winWSG,Player vs. Player,-", "C,14804,95,1,Achievement_BG_winWSG,Warsong Gulch,-", "C,15225,95,1,INV_Crown_02,City Raids and Defense,-", "C,15227,95,1,Achievement_Level_80,Level 19 Bracket,-", "C,15200,0,1,Achievement_Boss_Kiljaedan,Challenges and Progression,-", "C,15201,15200,1,INV_Misc_Bone_HumanSkull_01,Hardcore,-", "C,15207,15200,1,Achievement_Boss_LichKing,Progression,-", "P,15216,2143,2143", "P,15216,60007,60007", "P,15225,60035,60036", "P,15227,399,399", "P,15227,60023,60023" },
		ACHT = { "60035,60036", "60166,60266", "60176,60276" }, ACHN = {}, ACHP = { "60023,N,2,3,1,1,1,0,0,1,1,1,0,1" }, ACHA = { "60266,0,0,2,1766016000,0", "60276,0,0,2,1766016000,0" },
		ACHW = { "60023,0,U,16060023,1,1,Some Creature,No fixed spawn: summoned or scripted,-", "60024,0,U,16060024,1,0,-,No fixed spawn: summoned or scripted,-", "60025,0,U,639,1,1,Edwin,Westfall,-" }, ACHC = { "60023,1,0,0,0,0" },
	}
	J.SetMasterView("E")
	J.ShowAll("achievements", {})
	J.Fire("CACHE_RESET")
	JournalDB.cache.accomplishments = nil
	Journal.OpenAchievement(2143)
	tick(2)
	local function rail(name) return find(function (f) return f.__kind == "Button" and rawget(f, "category") and f.category.name == name and f:IsVisible() end) end
	local function cells(name) local n, last = 0, nil find(function (f) if f.__kind == "Button" and rawget(f, "spec") and f.spec.name == name and f:IsVisible() then n, last = n + 1, f end end) return n, last end
	local function row(test) return find(function (f) return rawget(f, "block") and f.block.kind == "row" and f:IsVisible() and test(f.block) end) end
	local function press(f) f.__scripts.OnClick(f) tick(1) end

	-- an older server doesn't know the command: the client's own text, in the same section
	assert(A.RewardOf(2143) == nil and textShown("^REWARDS$") and textShown("^Reward: Albino Drake$"), "the client's reward text")
	Journal.OpenAchievement(6)
	tick(1)
	assert(not textShown("^REWARDS$"), "REWARDS without a reward")

	-- the server's: a title and an item, each a row
	tick(33) -- the unanswered request is dropped
	overhaul.ACHI = { "2143,44178,4,0,Reins of the Albino Drake,-", "60299,402569,5,187,Crown%2C Ruined,%25s%2C Emperor of the Great Beyond,0,-,701001x1+54218x10", "60100,0,0,0,-,-,900084,Oathkeeper,-" }
	J.Fire("CACHE_RESET")
	Journal.OpenAchievement(60299)
	tick(2)
	assert(textShown("^REWARDS$") and textShown("^Tester, Emperor of the Great Beyond$"), "the title's row")
	local item = row(function (b) return b.item == 402569 end)
	assert(item and item.block.icon and item.check:GetTexture() == item.block.icon and item.text:GetText():find("Crown, Ruined", 1, true), "the item's row")
	local boxes = row(function (b) return b.item == 54218 end)
	assert(boxes and boxes.text:GetText():find(" x 10", 1, true) and row(function (b) return b.item == 701001 end) and not row(function (b) return b.note == "Permanent buff" end), "the letter's other items")
	item.__scripts.OnEnter(item)
	assert(tipLines[#tipLines] == "Sent by mail", "the mail line: " .. tostring(tipLines[#tipLines]))
	inserted = nil
	modified.CHATLINK = true
	item.__scripts.OnClick(item)
	modified.CHATLINK = nil
	assert(inserted and inserted:find("item:402569"), "a click didn't link the item")
	Journal.OpenAchievement(2143)
	tick(1)
	item = row(function (b) return b.item == 44178 end)
	item.__scripts.OnEnter(item)
	assert(tipLines[#tipLines] == "Sent by mail" and not textShown("^Reward: Albino Drake$") and not row(function (b) return b.tip == "Title reward." end), "an item alone")

	-- General lists only its own; a mount count opens its subcategory, and an empty one (Toys) is left out
	assert(JournalCharDB.tofuAchievements.category == 15216 and rail("Mount Collection").shownIcon and rail("Mount Collection").progress:IsShown() and not rail("Toys"), "General's subcategories")
	press(rail("General"))
	assert(cells("Level 10") == 1 and cells("Leading the Cavalry") == 0 and rail("General").category.total == 3 and textShown("^0 / 1$"), "General's own list and its count")
	-- a subcategory with one achievement, both factions' versions of one included, folds into its parent
	press(rail("Player vs. Player"))
	assert(rail("Level 19 Bracket") and not rail("Warsong Gulch") and not rail("City Raids and Defense"), "PvP's subcategories")
	assert(cells("First Stripes") == 1 and cells("Nineteen Flags") == 1 and cells("Unsorted PvP") == 0, "PvP's own list")
	-- a faction pair counts once each, one both can earn once for each faction
	assert(rail("Level 19 Bracket").category.total == 4 and rail("Player vs. Player").category.total == 7 and textShown("^0 / 3$"), "PvP's totals: " .. rail("Player vs. Player").category.total)
	Journal.OpenAchievement(60019)
	tick(1)
	assert(cells("Nineteen Flags") == 1 and JournalCharDB.tofuAchievements.category == 95, "one whose subcategory folded opens in its parent")

	-- Challenges and Progression
	press(rail("Challenges and Progression"))
	assert(cells("Making the Impossible Possible") == 1 and cells("The Unfallen: Warrior") == 1 and not rail("Hardcore") and rail("Progression").shownIcon ~= rail("Challenges and Progression").shownIcon, "the category and its icons")
	assert(rail("Challenges and Progression").category.total == 6 and rail("Challenges and Progression").category.done == 2, "its totals")
	press(rail("Progression"))
	local n, card = cells("Azeroth Reclaimed: Warrior")
	local m, meta = cells("Azeroth Reclaimed")
	assert(n == 1 and m == 1 and card.spec.state == "started" and meta.spec.points == 50 and not A.byId[60166].scope, "a class goal and the goal's own, each one card for both factions")
	assert(textShown("^60$"), "points: the Horde's 10 and 50")
	Journal.OpenAchievement(60166)
	tick(1)
	local footer = find(function (f) return rawget(f, "tip") == "Achievement ID: Tofu Worldview" end)
	assert(footer and textShown("^60166$"), "the ID's hover")

	-- the board counts them, and a goal opens the class's own achievement
	J.OpenSection("challenges", true)
	tick(1)
	assert(subLabel("Challenges and Progression") == "Challenges and Progression (2/3 | 0/4)", "the board's label: " .. subLabel("Challenges"))
	local function boardCell(class, name) return find(function (f) return f.__kind == "Button" and rawget(f, "standings") and f.col.name == name and f.__parent.class == class and f:IsVisible() end) end
	local metas = findAll(function (f) return f.__kind == "Button" and rawget(f, "count") and rawget(f, "frame") and f.col.name == "Classic" and f:IsVisible() end)
	assert(#metas == 2 and metas[1].count:GetText() == "0/9", "a total for each faction, without death knights")
	for _, f in ipairs(findAll(function (f) return f.__kind == "Button" and rawget(f, "tip") and rawget(f, "click") and f:IsVisible() end)) do if type(f.tip) == "function" then f.__scripts.OnEnter(f) end end
	press(boardCell(1, "Hardcore"))
	tick(1)
	assert(textShown("^60100$") and row(function (b) return b.note == "Permanent buff" end), "the warrior's Hardcore achievement and its buff")

	-- the list under a status buff, from the server
	local aura = UnitAura
	UnitAura = function () return "Oathbound", nil, "icon", 0, nil, 0, 0, "player", nil, nil, 900080 end
	local guidOf = UnitGUID
	UnitGUID = function () return "0x0000000000000001" end
	wipe(tipLines)
	GameTooltip:SetUnitAura("player", 1, "HELPFUL")
	tick(1)
	wipe(tipLines)
	GameTooltip:SetUnitAura("player", 1, "HELPFUL")
	assert(tipLines[1] == " " and tipLines[2] == "Hardcore" and tipLines[3] == "Progression: Molten Core (stage 0)", "Oathbound's list: " .. tostring(tipLines[2]))
	UnitAura, UnitGUID = aura, guidOf

	overhaul = nil
	J.Fire("CACHE_RESET")
	JournalDB.cache.accomplishments = nil
	for _, name in ipairs(names) do _G[name] = saved[name] or nil end
	JournalCharDB.tofuAchievements.category = nil
end)

step("sub-tab labels and averaged titles fill in when a top tab opens", function ()
	backgroundProgress = true
	J.Fire("CACHE_RESET")
	J.OpenSection("dungeons", true)
	tick(1)
	J.OpenSection("explore", true)
	tick(12) -- each faction's counts are asked one at a time
	assert(subLabel("Exploration"):find("^Exploration %(4/%d+ | 4/%d+%)$"), "Exploration's own label: " .. subLabel("Exploration"))
	assert(subLabel("Quests"):find("^Quests %(%d+%% | %d+%%%)$") and subLabel("Rares"):find("^Rares %(50%% | 50%%%)$") and subLabel("Critters"):find("^Critters %(50%% | 50%%%)$") and subLabel("World Bosses"):find("^World Bosses %(25%% | 25%%%)$") and subLabel("Library"):find("^Library %(40%% | 50%%%)$"),
		"World's other labels: " .. table.concat({ subLabel("Quests"), subLabel("Rares"), subLabel("Critters"), subLabel("World Bosses"), subLabel("Library") }, "; "))
	assert(JournalFrame.title:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find("^PvE: World %(%d+%.%d%% | %d+%.%d%%%)$"), "World's title: " .. tostring(JournalFrame.title:GetText()))
	J.OpenSection("mounts", true)
	tick(4)
	assert(subLabel("Mounts"):find("^Mounts %(1/3, 33%%%)$") and subLabel("Pets"):find("^Pets %(%d+%%%)$") and subLabel("Toys"):find("^Toys %(%d+%%%)$") and subLabel("Consumables"):find("^Consumables %(%d+%%%)$") and subLabel("Armory"):find("^Armory %(%d+%%%)$"), "Collections' labels: " .. table.concat({ subLabel("Mounts"), subLabel("Pets"), subLabel("Toys"), subLabel("Consumables"), subLabel("Armory") }, "; "))
	assert(JournalFrame.title:GetText():find("^Collections %(|cffffffff%d+%.%d%%|r%)$"), "Collections' title: " .. tostring(JournalFrame.title:GetText()))
	J.OpenSection("professions", true)
	tick(2)
	assert(subLabel("Professions"):find("^Professions %(%d+/%d+, %d+%%%)$"), "Professions' label: " .. subLabel("Professions"))
	-- the page's own count and the one worked out without it agree
	for _, kind in ipairs({ "mounts", "pets", "toys", "consumables", "appearance", "curiosities", "fish" }) do
		J.LoadCatalog(kind, function (catalog)
			local have, total = J.CollectionCount(kind, catalog)
			local _, have2, total2 = J.FilteredEntries(kind, catalog, "")
			assert(have == have2 and total == total2, kind .. ": " .. have .. "/" .. total .. " against " .. have2 .. "/" .. total2)
		end)
		tick(0.5)
	end
	J.OpenSection("dungeons", true)
	tick(0.5)
	assert(JournalFrame.title:GetText() == "PvE: Dungeons & Raids", "PvE has no percentage")
	backgroundProgress = false
end)

step("DragonUI's Pets & Mounts button opens the journal", function ()
	assert(type(ToggleCollectionsJournal) == "function", "ToggleCollectionsJournal not defined")
	JournalFrame:Hide()
	ToggleCollectionsJournal()
	tick(1)
	assert(JournalFrame:IsShown() and (J.view.section == "mounts" or J.view.section == "pets"),
		"the button didn't open Mounts or Pets: " .. tostring(J.view.section))
	ToggleCollectionsJournal()
	assert(not JournalFrame:IsShown(), "a second click didn't close the journal")
	ToggleCollectionsJournal(2)
	tick(1)
	assert(JournalFrame:IsShown() and J.view.section == "pets", "tab 2 didn't open Pets")
	J.OpenSection("dungeons")
	ToggleCollectionsJournal()
	tick(1)
	assert(J.view.section == "pets", "from Dungeons the button didn't go back to Pets")
	JournalFrame:Hide()
end)

-- Tofu (Shell S1, S5): seven top tabs along the bottom, each top tab's sections as sub-tabs under the title, the last sub-tab remembered per top tab; and the shared lock helpers.
step("two-level tabs", function ()
	local tops = {}
	for _, t in ipairs(J.TopTabs()) do tops[t.key] = t end
	assert(tops.pve and tops.pve.shown and tops.pve.subs[1] == "dungeons" and tops.pve.subs[2] == "raids", "PvE doesn't hold Dungeons then Raids")
	assert(tops.achievements and tops.achievements.name == "Accomplishments" and table.concat(tops.achievements.subs, ",") == "achievements,titles,challenges,statistics", "Accomplishments' sub-tabs")
	assert(tops.world and table.concat(tops.world.subs, ",") == "explore,quests,rares,critters,bosses,library", "World's sub-tabs")
	assert(tops.collections and tops.collections.subs[1] == "mounts" and tops.collections.subs[3] == "stable" and tops.collections.subs[4] == "toys", "Collections doesn't hold Mounts, Pets, Stable, Toys")
	local infoSubs = table.concat(tops.info and tops.info.subs or {}, ",")
	assert(infoSubs:match("directory,beasts$"), "an unmapped tab didn't land last under Info: " .. infoSubs)
	assert(J.tabLog and J.tabLog[1]:match("beasts"), "no log line for the unmapped tab")
	J.OpenSection("mounts", true)
	tick(0.5)
	local function subShown(text)
		return find(function (f) return f.__kind == "Button" and f.__parent == J.subBar and f.__text and f.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub(" %(.*$", "") == text and f:IsVisible() end)
	end
	assert(subShown("Mounts") and subShown("Pets") and subShown("Stable") and subShown("Toys"), "Collections' sub-tabs not shown")
	assert(not subShown("Dungeons"), "PvE's sub-tabs shown under Collections")
	J.OpenSection("raids", true)
	tick(0.5)
	assert(subShown("Dungeons") and subShown("Raids") and not subShown("Mounts"), "PvE's sub-tabs not shown")
	J.OpenSection("pets", true)
	tick(0.5)
	assert(J.OpenTop("pve") and J.view.section == "raids" and J.view.raids, "PvE didn't reopen on Raids")
	tick(0.5)
	assert(J.OpenTop("collections") and J.view.section == "pets", "Collections didn't reopen on Pets")
	assert(JournalCharDB.view.lastSub.pve == "raids", "last sub-tab not saved per character")
	assert(J.TopTabOf("lfd") == "pve" and J.TopTabOf("achievements") == "achievements" and J.TopTabOf("nope") == "info", "TopTabOf")
	-- lock helpers: the test server's stage is 3
	assert(not J.StageLocked(3) and J.StageLocked(8) and not J.StageLocked(0), "StageLocked")
	assert(J.LockLine(9) == "Advance to progression stage 9/18 (Serpentshrine Cavern and Tempest Keep) to unlock." and J.EraName(13) == "Wrath of the Lich King", "LockLine")
	local host = CreateFrame("Button", nil, UIParent)
	local fs = host:CreateFontString()
	J.SetLocked(host, true, { texts = { fs } })
	assert(host.tofuLock and host.tofuLock:IsShown() and host.tofuLocked, "padlock not shown")
	J.SetLocked(host, false, { texts = { fs } })
	assert(not host.tofuLock:IsShown() and not host.tofuLocked, "padlock not hidden")
	local list = { { era = 3 }, { era = 9 }, {} }
	assert(#J.FilterLocked(list, "smoke") == 3, "Hide locked on by default")
	J.SetHideLocked("smoke", true)
	assert(J.HideLocked("smoke") and #J.FilterLocked(list, "smoke") == 2, "Hide locked didn't hide the stage 9 entry")
	J.HideLockedMenuItem("smoke").func()
	assert(not J.HideLocked("smoke"), "the menu entry didn't turn it off")
	J.OpenSection("dungeons", true)
	tick(0.5)
end)

step("account-wide display", function ()
	date = date or os.date
	-- the test server's stage is 3; the player is an Alliance warrior
	local here = { era = 1, doneHere = true, first = { guid = 1, date = 1766102400, name = "Smokey" } }
	local acct = { era = 2, first = { guid = 2, date = 0, name = "Alty" } }
	local open = { era = 3 }
	local locked = { era = 9 }
	local doneLocked = { era = 12, first = { guid = 2, date = 1766102400, name = "Alty" } }
	local horde = { era = 1, faction = "H" }
	local mage = { era = 1, classMask = 128 }
	assert(J.DoneState(here) == "here" and J.DoneState(acct) == "account" and J.DoneState(open) == nil and J.DoneState(locked) == "locked" and J.DoneState(doneLocked) == "account", "DoneState")
	assert(J.DoneButLocked(doneLocked) and not J.DoneButLocked(here) and not J.DoneButLocked(locked), "DoneButLocked")
	local host = CreateFrame("Button", nil, UIParent)
	assert(J.ApplyDoneLook(host, locked) == "locked" and host.tofuLocked, "locked entry not grayed")
	assert(J.ApplyDoneLook(host, doneLocked) == "account" and not host.tofuLocked, "done-but-locked entry grayed")
	assert(J.OtherTag(horde) == "Horde" and J.OtherTag(mage) == "Mage" and J.OtherTag(here) == nil and J.OtherTag({ faction = "H", classMask = 128 }) == "Horde, Mage", "OtherTag")
	assert(J.OtherTag({ classMask = 1 }) == nil, "own class tagged")
	assert(J.TIER_NAMES[13] == "Naxxramas, Eye of Eternity, and Obsidian Sanctum" and J.TIER_NAMES[18] == "Ruby Sanctum" and J.TIER_NAMES[0] == "Classic", "TIER_NAMES")
	GameTooltip:ClearLines()
	local before = #tipLines
	J.AddAccountLines(GameTooltip, doneLocked)
	J.AddAccountLines(GameTooltip, acct)
	local got = table.concat(tipLines, "|", before + 1)
	assert(got:find("First done %d%d/%d%d/%d%d by Alty") and got:find("Advance to progression stage 12/18 %(Sunwell Plateau%) to unlock.") and got:find("Done by Alty", 1, true) and not got:find("First done by", 1, true), "tooltip lines: " .. got)
	local all = { here, acct, open, locked, doneLocked, horde, mage }
	local c = J.CountDone(all)
	assert(c.account == 3 and c.total == 7 and c.here == 1 and c.hereTotal == 5, "CountDone")
	assert(J.TotalsText(c) == "Account 3/7 - This character 1/5", "TotalsText")
	local scope = "smokeacct"
	local missed = { era = 1, missed = true }
	local cats = J.FilterCategories({ { key = "missed", text = "No longer available", test = function (e) return e.missed end } })
	table.insert(all, missed)
	assert(#J.FilterEntries(all, scope, cats) == 8, "Show all by default")
	J.SetFilterShown(scope, "missed", false)
	J.SetFilterShown(scope, "doneHere", false)
	assert(#J.FilterEntries(all, scope, cats) == 6, "filters didn't hide")
	assert(not J.HideLocked(scope), "locked hidden")
	J.SetHideLocked(scope, true)
	assert(not J.FilterShown(scope, "locked") and #J.FilterEntries(all, scope, cats) == 5, "Hide locked not the locked category")
	J.ShowAll(scope, cats)
	assert(#J.FilterEntries(all, scope, cats) == 8 and not J.HideLocked(scope), "Show all didn't show all")
	JournalCharDB.hideLocked = { old = true }
	assert(J.HideLocked("old") and not J.FilterShown("old", "locked"), "old Hide locked setting lost")
	J.SetHideLocked("old", false)
	assert(not J.HideLocked("old") and JournalCharDB.hideLocked.old == nil, "old setting not cleared")
end)

step("the Filter button: one spot, each page's own menu, views, and restriction marks", function ()
	local fb = J.filterButton
	local function check(text)
		return find(function (f) return f.__kind == "CheckButton" and f.__parent == J.filterMenu and f.label and f.label.__text == text and f:IsVisible() end)
	end
	local function click(cb) cb:SetChecked(not cb:GetChecked()) cb.__scripts.OnClick(cb) end
	-- A page with none is grayed, one that still draws its own has only that one.
	J.OpenSection("dungeons", true)
	tick(0.5)
	assert(fb:IsVisible() and not fb:IsEnabled(), "Filter not grayed on a page without one")
	fb.__scripts.OnClick(fb)
	assert(not J.filterMenu:IsShown(), "a grayed Filter opened")
	J.OpenSection("quests", true)
	tick(0.5)
	for _, key in ipairs({ "quests", "mounts", "pets", "toys", "consumables", "appearance", "gear", "professions", "explore", "rares", "critters", "bosses", "library", "pvpbounty" }) do
		J.OpenSection(key, true)
		tick(0.5)
		assert(fb:IsVisible() and fb:IsEnabled() and fb:GetText() == "Filter", "no Filter on " .. key)
		assert(#findAll(function (f) return f.__kind == "Button" and f:IsVisible() and f.__text == "Filter" end) == 1, "a second Filter on " .. key)
		fb.__scripts.OnClick(fb)
		assert(J.filterMenu:IsShown() and #findAll(function (f) return f.__kind == "CheckButton" and f.__parent == J.filterMenu and f:IsVisible() end) >= 3, "the menu of " .. key)
		for _, word in ipairs({ "Horde", "Alliance", "My class", "Other faction" }) do assert(not check(word), key .. " filters by " .. word) end
		J.OpenSection("dungeons", true)
		assert(not J.filterMenu:IsShown(), "the menu stayed open on another page")
	end
	-- Ticks, the label, Show all, Reset to default, Shift-click.
	J.OpenSection("mounts", true)
	tick(0.5)
	fb.__scripts.OnClick(fb)
	assert(not check("Unobtainable"):GetChecked() and check("Collected"):GetChecked() and check("Flying"), "the mounts menu's defaults")
	assert(check("Vendor") and not check("Guild Vendor"), "sources no mount has are offered, or one it has is not")
	click(check("Collected"))
	assert(fb:GetText():find("on") and not textShown("^Black Stallion$"), "Collected didn't untick")
	buttonShown("Show all").__scripts.OnClick()
	assert(check("Unobtainable"):GetChecked() and check("Collected"):GetChecked() and fb:GetText():find("on"), "Show all")
	buttonShown("Reset to default").__scripts.OnClick()
	assert(not check("Unobtainable"):GetChecked() and fb:GetText() == "Filter" and next(JournalCharDB.filters.mounts) == nil, "Reset to default")
	modified.SHIFT = true
	click(check("Flying"))
	assert(check("Flying"):GetChecked() and not check("Ground"):GetChecked() and check("Collected"):GetChecked(), "Shift-click: only this one of its section")
	click(check("Flying"))
	assert(check("Flying"):GetChecked(), "Shift-click on the only one unticked it")
	modified.SHIFT = nil
	buttonShown("Reset to default").__scripts.OnClick()
	J.frame:Hide()
	J.filterMenu.__scripts.OnHide(J.filterMenu) -- the client runs it when the window hides
	J.frame:Show()
	assert(not J.filterMenu:IsShown(), "the menu came back with the window")
	-- Gear: the views list, the count is over the view whatever the filter hides, and the marks name faction and class.
	J.OpenSection("gear", true)
	tick(0.5)
	assert(textShown("^Lawbringer Armor$") and textShown("^The Earthfury$") and railRow("R").category.done == 1 and railRow("R").category.total == 5, "Gear on Account")
	J.SetMasterView("A")
	assert(textShown("^Lawbringer Armor$") and not textShown("^The Earthfury$") and railRow("R").category.total == 4, "Gear on Alliance")
	J.SetMasterView("C")
	assert(textShown("^Battlegear of Might$") and not textShown("^Lawbringer Armor$") and railRow("R").category.total == 2, "Gear on Character")
	J.SetFilterShown("gear", "complete", false)
	assert(not textShown("^Battlegear of Might$") and railRow("R").category.total == 2 and textShown("^Tier 2$") and not textShown("^Tier 1$"), "Gear's Complete")
	J.SetMasterView("E")
	local gearBox = find(function (f) return f.__kind == "EditBox" and rawget(f, "hint") and f.hint:GetText() == "Search set name" end)
	JournalCharDB.tofuGear.group = "P"
	gearBox:SetText("wrath")
	tick(0.5)
	assert(textShown("^Battlegear of Wrath$"), "a search doesn't look through every group")
	JournalCharDB.tofuGear.group = "R"
	gearBox:SetText("")
	tick(0.5)
	J.SetFilterShown("gear", "locked", false)
	assert(not textShown("^Tier 5$"), "Gear's Locked")
	J.ResetFilters("gear")
	-- Rares, Critters, World Bosses: a page each, from the continents; Loved and Not loved only on Critters; a world boss once per faction.
	J.OpenSection("rares", true)
	tick(0.5)
	fb.__scripts.OnClick(fb)
	assert(check("Killed") and not check("Loved"), "love filters outside Critters")
	J.filterMenu:Hide()
	assert(railRow("R:Eastern Kingdoms").category.total == 2 and railRow(1) and not railRow(2) and not railRow("R:Kalimdor"), "Rares' sidebar, and the first group picked")
	assert(textShown("^Slark$") and textShown("^Master Digger$"), "Rares' list")
	J.SetFilterShown("rares", "killed", false)
	assert(not textShown("^Slark$") and textShown("^Master Digger$"), "Rares' Killed")
	J.ResetFilters("rares")
	J.SetFilterShown("rares", "locked", false)
	assert(textShown("^Slark$") and not textShown("^Master Digger$"), "Rares' Locked")
	J.ResetFilters("rares")
	J.OpenSection("critters", true)
	tick(0.5)
	J.SetFilterShown("critters", "loved", false)
	assert(fb:GetText():find("on") and not textShown("^Rabbit$") and textShown("^Deer$"), "Critters' Loved")
	J.ResetFilters("critters")
	J.OpenSection("bosses", true)
	tick(0.5)
	assert(railRow("W:Kalimdor").category.done == 1 and railRow("W:Kalimdor").category.total == 4, "World Bosses count once per faction")
	J.SetFilterShown("bosses", "killed", false)
	assert(textShown("^Azuregos$") and not textShown("^Twice Slain$"), "a boss killed by one faction isn't Killed")
	J.ResetFilters("bosses")
	local azuregos = find(function (f) return type(rawget(f, "entry")) == "table" and f.entry.name == "Azuregos" and f:IsVisible() end)
	azuregos.__scripts.OnClick(azuregos)
	tick(0.5)
	assert(textShown("Killed on Horde") and textShown("^Still to kill on Alliance$"), "a half-done boss's page")
	-- Professions: a recipe from several sources shows while one is ticked; a locked one has no filter.
	local spellInfo = GetSpellInfo
	GetSpellInfo = function (id) local names = { [2330] = "Minor Healing", [2337] = "Lesser Healing", [28590] = "Fel Mana" } if names[id] then return names[id], "", "Interface\\Icons\\X" end return spellInfo(id) end
	J.OpenSection("professions", true)
	tick(0.5)
	assert(textShown("^Minor Healing$") and textShown("^Lesser Healing$") and textShown("^Fel Mana$"), "Professions' list")
	J.SetFilterShown("professions", "vendor", false)
	assert(textShown("^Lesser Healing$") and textShown("^Fel Mana$"), "a recipe hid while one of its sources is ticked")
	J.SetFilterShown("professions", "drop", false)
	assert(textShown("^Lesser Healing$") and not textShown("^Fel Mana$"), "Professions' Drop")
	J.ResetFilters("professions")
	J.SetFilterShown("professions", "known", false)
	assert(not textShown("^Minor Healing$") and textShown("^Fel Mana$"), "Professions' Known")
	J.ResetFilters("professions")
	fb.__scripts.OnClick(fb)
	assert(not check("Locked by a later stage"), "Professions offers to hide locked recipes")
	J.filterMenu:Hide()
	GetSpellInfo = spellInfo
	J.OpenSection("mounts", true)
	tick(0.5)
	-- The view decides whose entries are listed.
	local cat
	J.LoadCatalog("mounts", function (c) cat = c end)
	local counts = {}
	for _, v in ipairs({ "E", "H", "A", "C" }) do
		J.SetMasterView(v)
		counts[v] = 0
		for _, e in ipairs(J.FilteredEntries("mounts", cat, "")) do
			assert(v == "E" or v == "H" and e.faction ~= "A" or v ~= "H" and e.faction ~= "H" or e.mine, "view " .. v .. " lists the other faction's")
			counts[v] = counts[v] + 1
		end
	end
	assert(textShown("^Collected: "), "the Character view's count")
	assert(counts.E >= counts.A and counts.E >= counts.H and counts.A >= counts.C, "views")
	J.SetMasterView("E")
	-- A section an entry can be several of (any), a category that starts off, and one that doesn't apply.
	local on = true
	local cats = {
		{ key = "v", section = "Source", any = true, text = "V", test = function (e) return e.v end },
		{ key = "d", section = "Source", any = true, text = "D", test = function (e) return e.d end },
		{ key = "gone", text = "Gone", default = false, test = function (e) return e.gone end },
		{ key = "odd", text = "Odd", when = function () return on end, test = function (e) return e.odd end },
	}
	J.RegisterFilter("smokefilter", cats)
	local list = { { v = true }, { d = true }, { v = true, d = true }, {}, { gone = true }, { odd = true } }
	local function n() return #J.FilterEntries(list, "smokefilter") end
	assert(n() == 5, "a category that starts off shows")
	J.SetFilterShown("smokefilter", "v", false)
	assert(n() == 4, "only the entry with nothing but V should go")
	J.SetFilterShown("smokefilter", "d", false)
	assert(n() == 2, "an entry of no source, or the odd one, went with the sources")
	J.SetFilterShown("smokefilter", "odd", false)
	assert(n() == 1 and #J.FiltersChanged("smokefilter") == 3, "odd shown")
	on = false
	assert(n() == 2 and #J.FiltersChanged("smokefilter") == 2, "a category that doesn't apply still hides")
	local fires = 0
	J.On("FILTER_CHANGED", function (scope) if scope == "smokefilter" then fires = fires + 1 end end)
	J.ShowAll("smokefilter")
	assert(n() == 6 and fires == 1, "Show all: one event for all")
	-- Restrictions: the player is a Human Warrior.
	local function marks(e) local t = {} for _, r in ipairs(J.Restrictions(e)) do table.insert(t, r.text) end return table.concat(t, "|") end
	assert(marks({}) == "" and marks({ faction = "H" }) == "Horde only", "faction mark")
	assert(marks({ raceMask = 690 }) == "Horde only" and marks({ raceMask = 1791 }) == "", "whole-faction race masks")
	assert(marks({ raceMask = 2 }) == "Horde only|Orc only" and marks({ raceMask = 2 + 128 }) == "Horde only|Orc or Troll only|Orc or Troll only", "race marks: " .. marks({ raceMask = 130 }))
	assert(marks({ classMask = 1 }) == "Warrior only" and marks({ classMask = 1535 }) == "", "class marks")
	assert(J.CountIn({ raceMask = 4 }, "C") == 0 and not J.InView({ raceMask = 4 }, "C") and J.InView({ raceMask = 4 }, "A") and not J.InView({ raceMask = 4 }, "H") and J.InView({ raceMask = 1 }, "C"), "race mask in the views")
	assert(J.RestrictionColor({ faction = "H", classMask = 1 }) == 1 and J.RestrictionColor({ classMask = 1 }) == 0.78 and J.RestrictionColor({ classMask = 129 }) == nil, "title colors")
	local host = CreateFrame("Button", nil, UIParent)
	local clicked
	host:SetScript("OnClick", function () clicked = true end)
	local m = J.CreateMarks(host, 16)
	assert(m:SetEntry({ raceMask = 2, classMask = 1 }) == 54 and m:IsShown(), "marks width")
	local icon = find(function (f) return f.__parent == m and f.__kind == "Button" end)
	icon.__scripts.OnEnter(icon)
	assert(tipLines[1] == "Horde only", "mark hover")
	icon.__scripts.OnClick(icon)
	assert(clicked, "a click on a mark isn't a click on its row")
	assert(m:SetEntry({}) == 0 and not m:IsShown(), "marks not cleared")
end)

step("the redirected keys open one page each", function ()
	for key, page in pairs({ achievements = "achievements", pvp = "pvpcombat", lfd = "lfd", help = "services" }) do
		local other = ({ achievements = "titles", pvp = "pvpbg", lfd = "raids", help = "server" })[key]
		J.OpenSection(other, true)
		tick(0.3)
		local press = _G["JournalTofuRedirect_" .. key].__scripts.OnClick
		press()
		tick(0.3)
		assert(J.frame:IsShown() and J.view.section == page, key .. " from " .. other .. " opened " .. J.view.section)
		press()
		assert(not J.frame:IsShown(), key .. " again didn't close the journal")
		press()
		assert(J.frame:IsShown() and J.view.section == page, key .. " with the journal closed")
		tick(0.3)
	end
end)

step("Back: links, tabs, pages of Dungeons and Raids, what was picked, and mouse button 4", function ()
	local A = J.Accomplish
	local steps = J.HistorySteps()
	local function open(key) J.OpenSection(key, true) tick(1) end
	local function back() assert(Journal.Back(), "nothing to go back to") tick(1) end
	open("dungeons")
	wipe(steps)
	-- an achievement, a quest, another achievement: each comes back as it was
	open("achievements")
	Journal.OpenAchievement(900)
	tick(1)
	assert(#steps == 2, "steps after a link inside Achievements: " .. #steps)
	Journal.OpenQuest(167)
	tick(1)
	assert(J.view.section == "quests" and #steps == 3, "the quest")
	Journal.OpenAchievement(7)
	tick(1)
	assert(#steps == 4, "steps after two links: " .. #steps)
	JournalCharDB.questTab.heading = 12
	back()
	assert(J.view.section == "quests" and JournalCharDB.questTab.heading == 40 and textShown("Part 2 of 2"), "the quest didn't come back")
	J.backButton.__scripts.OnEnter(J.backButton)
	assert(tipLines[2] == "Achievements: " .. A.Info(900).name, "the hover: " .. tostring(tipLines[2]))
	J.backButton.__scripts.OnLeave(J.backButton)
	back()
	assert(J.view.section == "achievements" and textShown("^" .. A.Info(900).name .. "$"), "the achievement didn't come back")
	-- a category or a filter is no step
	local n = #steps
	J.SetFilterShown("achievements", "earned", false)
	J.ResetFilters("achievements")
	local row = find(function (f) return f.__kind == "Button" and type(rawget(f, "category")) == "table" and f.category.id ~= JournalCharDB.tofuAchievements.category and f:IsVisible() end)
	row.__scripts.OnClick(row)
	tick(0.5)
	assert(#steps == n, "a category or a filter became a step")
	back() back()
	assert(J.view.section == "dungeons" and #steps == 0 and not Journal.Back(), "the first page, and the end")
	assert(not J.backButton.__enabled, "Back isn't gray at the end")
	-- pages, instances, and bosses; the tabs of a boss are no steps
	J.view.instance, J.view.boss = nil, nil
	J.OpenInstance(6)
	tick(1)
	J.Show({ boss = 3 })
	tick(0.5)
	J.Show({ tab = "loot" })
	tick(0.5)
	assert(#steps == 2, "steps in an instance: " .. #steps)
	open("mounts")
	back()
	assert(J.view.section == "dungeons" and J.view.instance == 6 and J.view.boss == 3 and J.view.tab == "loot", "the boss's loot")
	back()
	assert(J.view.page == "instance" and J.view.boss == nil, "the instance without a boss: " .. tostring(J.view.boss))
	back()
	assert(J.view.page == "home", "the list of instances")
	-- every page: what is picked survives a look at another entry
	local function picked(key)
		local n = #steps
		J.RememberPlace(key)
		local p = steps[#steps].pick
		if #steps > n then table.remove(steps) end
		local out = {}
		for k, v in pairs(p or {}) do table.insert(out, k .. "=" .. (type(v) == "table" and tostring(v.area or v.entry) or tostring(v))) end
		table.sort(out)
		return table.concat(out, " ")
	end
	local function roundTrip(key, first, second)
		open(key)
		first() tick(1.5)
		local was = picked(key)
		J.RememberPlace(key)
		second() tick(1.5)
		local now = picked(key)
		assert(was ~= "" and now ~= was, key .. ": two picks alike: " .. was)
		back() tick(1)
		assert(picked(key) == was, key .. " inside the page: " .. picked(key) .. " instead of " .. was)
		second() tick(1.5)
		open("titles")
		back() tick(1)
		assert(J.view.section == key and picked(key) == now, key .. " from another page: " .. picked(key) .. " instead of " .. now)
		-- another entry opened there in the meantime
		local depth = #steps
		open("titles")
		open(key)
		first() tick(1.5)
		while #steps > depth do back() end
		tick(1)
		assert(J.view.section == key and picked(key) == now, key .. " after another pick: " .. picked(key) .. " instead of " .. now)
	end
	local function railOf(id, group) return function () if not railRow(id) then clickRail(group) end clickRail(id) end end
	local function textClick(text) return function ()
		local fs = assert(textShown("^" .. text .. "$"), text .. " isn't shown")
		local b = fs.__parent
		while b and not (b.__kind == "Button" and b.__scripts.OnClick) do b = b.__parent end
		assert(b, text .. " can't be clicked").__scripts.OnClick(b, "LeftButton")
	end end
	J.SetMasterView("E")
	for _, key in ipairs({ "quests", "gear", "rares", "mounts" }) do J.ResetFilters(key) end
	roundTrip("quests", railOf(12, "ZE"), railOf(40, "ZE"))
	roundTrip("quests", function () Journal.OpenQuest(167) end, railOf(12, "ZE"))
	roundTrip("explore", function () J.OpenLore(12) end, function () J.OpenLore(40) end)
	roundTrip("library", function () J.OpenLibrary(1001) end, railOf("all"))
	roundTrip("gear", function () railOf("R:Tier 1", "R")() textClick("Battlegear of Might")() end, function () railOf("R:Tier 2", "R")() textClick("Battlegear of Wrath")() end)
	roundTrip("rares", textClick("Slark"), textClick("Master Digger"))
	roundTrip("directory", railOf("c7"), railOf("c" .. 1))
	local function wikiCategory(n) return function ()
		local rows = findAll(function (f) return f.__kind == "Button" and type(rawget(f, "category")) == "table" and f:IsVisible() end)
		assert(rows[n], "the Wiki's row " .. n).__scripts.OnClick(rows[n])
	end end
	roundTrip("server", wikiCategory(1), wikiCategory(2))
	roundTrip("mounts", function () Journal.ShowCollection("mounts", 458) end, function () Journal.ShowCollection("mounts", 23214) end)
	wipe(steps)
	-- the thumb button: only over the window, once per press
	open("pvp")
	open("titles")
	open("pvp")
	buttonsDown.Button4, mouseFocus = true, UIParent
	tick(0.2)
	assert(J.view.section == "pvp", "mouse button 4 away from the window")
	mouseFocus = J.viewButton
	tick(0.2)
	assert(J.view.section == "pvp", "a press that began elsewhere")
	buttonsDown.Button4 = nil
	tick(0.1)
	buttonsDown.Button4 = true
	tick(0.5)
	assert(J.view.section == "titles", "mouse button 4 over the window: " .. J.view.section)
	buttonsDown.Button4, mouseFocus = nil, nil
	tick(0.1)
	-- closed and opened again, the steps are still there; never more than 50
	J.frame:Hide()
	assert(not Journal.Back(), "Back while closed")
	open("pvp")
	assert(#steps >= 2, "the steps went with the window")
	for _ = 1, 40 do J.OpenSection("titles") J.OpenSection("pvp") end
	assert(#steps == 50, "steps kept: " .. #steps)
	open("dungeons")
end)

step("slash commands", function ()
	SlashCmdList.JOURNAL("help")
	SlashCmdList.JOURNAL("minimap")
	assert(JournalDB.minimap.hide, "minimap toggle")
	SlashCmdList.JOURNAL("minimap")
	SlashCmdList.JOURNAL("reset")
	SlashCmdList.JOURNAL("smite")
	tick(1)
end)

print(errors == 0 and "OK" or (errors .. " error(s)"))
os.exit(errors == 0 and 0 or 1)
