-- Tofu Worldview fork: the Journal's Back button and the pages it goes back through (Chris, 2026-12-26).
--
-- A step is a change of tab or sub-tab, a link followed (also one inside the same sub-tab: an achievement's other steps, a Wiki page's links), or another page, instance, or boss of Dungeons and Raids. Sidebar categories, filters, and searches are no steps. J.Show records a step by itself (J.RecordStep). What opens another entry on the sub-tab already shown calls J.RememberPlace(key) first.
--
-- What was picked on a page comes back through J.RegisterPlace(key, { get = fn() -> table or nil, set = fn(table) }): get describes what is open there (name: what the Back button's hover calls it), set opens it again and runs right after the page is shown. A page that registers nothing comes back as it was left.
--
-- Ways back: the arrow at the left of the title bar, mouse button 4 over the window, and the key binding "Back" (JOURNAL_BACK). The thumb button is read here and not bound, so what the player bound it to still works everywhere else, and Back works in combat; the client hands a mouse press to the window under the pointer before it looks at key bindings.
--
-- Kept until logout or /reload, also while the window is closed.

local J = Journal

local MAX_STEPS = 50
local BUTTON = "Button4"
local DUNGEON_FIELDS = { "page", "tier", "raids", "instance", "boss", "variant", "tab" }

local steps = {}
local places = {}
local goingBack = false
local seen = false -- the page in J.view has been on screen since login: the one saved from last time is no step until then

function J.RegisterPlace(key, spec) places[key] = spec end

local function isDungeon(section) return section == "dungeons" or section == "raids" end

local function currentPlace()
	local v = J.view
	local place = { section = v.section }
	if isDungeon(v.section) then
		place.dungeon = {}
		for _, k in ipairs(DUNGEON_FIELDS) do place.dungeon[k] = v[k] end
	end
	local spec = places[v.section]
	if spec then
		local ok, pick = pcall(spec.get)
		place.pick = ok and pick or nil
	end
	return place
end

local function same(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then return a == b end
	for k, v in pairs(a) do if not same(v, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end

local update

local function push()
	if goingBack or not seen then return end
	local place = currentPlace()
	if same(place, steps[#steps]) then return end
	table.insert(steps, place)
	if #steps > MAX_STEPS then table.remove(steps, 1) end
	update()
end

-- Remembers what is open now, before something else opens on the same sub-tab. With a key, only while that sub-tab is the one shown: a change of sub-tab is recorded by J.Show.
function J.RememberPlace(key)
	if key and J.view.section ~= key then return end
	push()
end

-- J.Show(changes) asks before it moves: a step when the page is another one afterwards.
function J.RecordStep(changes)
	local v = J.view
	local section = changes.section or v.section
	local moved = section ~= v.section
	if not moved and isDungeon(section) then
		moved = (changes.raids ~= nil and changes.raids ~= v.raids) or (changes.page ~= nil and changes.page ~= v.page)
		if not moved and v.page == "instance" then
			local instance = changes.instance or v.instance
			local boss = changes.boss
			if boss == nil then boss = instance == v.instance and v.boss or nil end
			moved = instance ~= v.instance or (boss or nil) ~= v.boss
		end
	end
	if moved then push() end
end

-- One step back. False when there is none, or while the window is closed.
function Journal.Back()
	if not J.frame:IsShown() then return false end
	local place = table.remove(steps)
	-- A page the server has turned off since is passed over.
	while place and not J.SectionName(place.section) do place = table.remove(steps) end
	if not place then update() return false end
	PlaySound("igMainMenuOptionCheckBoxOn")
	goingBack = true
	local ok, err = pcall(function ()
		if place.dungeon then
			for _, k in ipairs(DUNGEON_FIELDS) do J.view[k] = place.dungeon[k] end
		end
		J.Show({ section = place.section })
		local spec = places[place.section]
		if spec and place.pick then spec.set(place.pick) end
	end)
	goingBack = false
	if not ok then J.Print("the last page couldn't be opened again: " .. tostring(err)) end
	update()
	return true
end

-- The steps, oldest first, for the smoke test.
function J.HistorySteps() return steps end

-----------------------------------------
-- the button, left of Viewing and Filter

local button = J.CreateButton(J.titleLeft, "", 24, 20)
button:SetPoint("LEFT", J.titleLeft, "LEFT", 0, 0)
button.arrow = button:CreateTexture(nil, "OVERLAY")
button.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
button.arrow:SetTexCoord(1, 0, 0, 1) -- the stock arrow points right
button.arrow:SetSize(12, 14)
button.arrow:SetPoint("CENTER", button, "CENTER", -1, 0)
J.viewButton:ClearAllPoints()
J.viewButton:SetPoint("LEFT", button, "RIGHT", 4, 0)
J.backButton = button

local function stepName(place)
	local name = J.SectionName(place.section) or "the last page"
	local entry = place.pick and place.pick.name
	if place.dungeon and place.dungeon.page == "instance" then
		local inst = J.Instance and J.Instance(place.dungeon.instance)
		entry = inst and inst.name
	end
	return entry and (name .. ": " .. entry) or name
end

update = function ()
	J.SetEnabled(button, #steps > 0)
	local shade = #steps > 0 and 1 or 0.4
	button.arrow:SetVertexColor(shade, shade, shade)
	if button.hovered then button:GetScript("OnEnter")(button) end
end

if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
button:SetScript("OnClick", function () Journal.Back() end)
button:SetScript("OnEnter", function (self)
	self.hovered = true
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
	GameTooltip:AddLine("Back")
	local place = steps[#steps]
	if place then
		GameTooltip:AddLine(stepName(place), 1, 1, 1, true)
		GameTooltip:AddLine("Mouse button 4 over this window does the same.", 0.7, 0.7, 0.7, true)
	else
		GameTooltip:AddLine("No page to go back to.", 1, 1, 1, true)
	end
	GameTooltip:Show()
end)
button:SetScript("OnLeave", function (self)
	self.hovered = nil
	GameTooltip:Hide()
end)

-----------------------------------------
-- mouse button 4 over the window

-- Whether the pointer is on the window or anything of it, its tabs below the edge included, and not on another window over it.
local function overJournal()
	local f = GetMouseFocus()
	while f do
		if f == J.frame then return true end
		f = f.GetParent and f:GetParent()
	end
	return false
end

local watcher = CreateFrame("Frame", nil, J.frame)
local held = false
watcher:SetScript("OnShow", function () held = IsMouseButtonDown(BUTTON) and true or false end)
watcher:SetScript("OnUpdate", function ()
	seen = true
	local down = IsMouseButtonDown(BUTTON) and true or false
	if down and not held and overJournal() then Journal.Back() end
	held = down
end)

update()
