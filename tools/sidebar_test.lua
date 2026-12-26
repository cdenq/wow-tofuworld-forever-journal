-- The Journal's sidebar (Widgets.lua, J.CreateRail) and its arrow (J.SetCaret): the icon, arrow, padlock, and bar of every row stay inside the plate, and both arrows are the same button. Run: lua tools/sidebar_test.lua addon/Journal (Lua 5.1 or later; the core doc's Testing section has the runner).
local dir = arg and arg[1] or "addon/Journal"
unpack = unpack or table.unpack

-- A frame stand-in that keeps its size, anchors, texture, and texture coordinates.
local frames = {}
local function stub()
	local f = { __w = 0, __h = 0, __shown = true, __points = {} }
	table.insert(frames, f)
	return setmetatable(f, { __index = function (_, k)
		return ({
			CreateTexture = function () return stub() end,
			CreateFontString = function () return stub() end,
			SetHeight = function (self, h) self.__h = h end,
			GetHeight = function (self) return self.__h end,
			SetWidth = function (self, w) self.__w = w end,
			GetWidth = function (self) return self.__w end,
			GetFrameLevel = function () return 1 end,
			GetVerticalScroll = function () return 0 end,
			GetVerticalScrollRange = function () return 0 end,
			SetSize = function (self, w, h) self.__w, self.__h = w, h end,
			Show = function (self) self.__shown = true end,
			Hide = function (self) self.__shown = false end,
			ClearAllPoints = function (self) self.__points = {} end,
			SetPoint = function (self, point, to, toPoint, x, y) self.__points[point] = { to = to, toPoint = toPoint, x = x or 0, y = y or 0 } end,
			SetTexture = function (self, t) self.__texture = t end,
			SetTexCoord = function (self, ...) self.__coords = { ... } end,
		})[k] or (k:match("^%u") and function () end or nil) -- a field nobody set is nil
	end })
end
function CreateFrame() return stub() end
UIParent, GameTooltip = stub(), stub()
JournalCharDB, JournalDB = {}, {}
Journal = { Fire = function () end, On = function () end, After = function () end, Has = function () return true end, Dragon = function () return nil end, SetShown = function (f, on) if on then f:Show() else f:Hide() end end }
local J = Journal
assert(loadfile(dir .. "/Widgets.lua"))()

local errors = 0
local function check(what, ok)
	if not ok then
		errors = errors + 1
		print("FAIL " .. what)
	end
end

local rail = J.CreateRail(UIParent, function () end, {})
rail:Set({
	{ id = "open", name = "Kalimdor", done = 1, total = 4, children = { { id = "child", name = "Westfall", done = 1, total = 2, locked = true } } },
	{ id = "closed", name = "Outland", done = 0, total = 3, children = { { id = "other", name = "Nagrand" } } },
	{ id = "plain", name = "No count" },
}, "open")

-- The plate's face, from the row's top and bottom (30 high): inside the art's border.
local TOP, BOTTOM, LEFT = 4, 26, 10
local ROW = 30
local function middle(region) -- a region held by its LEFT point: its top and bottom from the row's top
	local at = ROW / 2 - region.__points.LEFT.y
	return at - region.__h / 2, at + region.__h / 2
end
local seen = {}
for _, b in ipairs(frames) do
	if rawget(b, "category") then
		local id = b.category.id
		seen[id] = b
		local top, bottom = middle(b.icon)
		check(id .. ": icon inside the plate, " .. top .. " to " .. bottom, top >= TOP and bottom <= BOTTOM and b.icon.__points.LEFT.x >= LEFT)
		if b.caret.__shown then
			local ct, cb = middle(b.caret)
			check(id .. ": arrow inside the plate, " .. ct .. " to " .. cb, ct >= TOP and cb <= BOTTOM and b.caret.__points.LEFT.x >= LEFT)
			check(id .. ": arrow clear of the icon", b.caret.__points.LEFT.x + b.caret.__w <= b.icon.__points.LEFT.x)
		end
		if b.progress.__shown then
			local from = b.progress.__points.BOTTOMLEFT
			local under = ROW - from.y
			check(id .. ": bar inside the plate, " .. under - b.progress.__h .. " to " .. under, under <= BOTTOM and from.x >= LEFT)
			check(id .. ": bar under the icon", bottom <= under - b.progress.__h)
		end
		if b.tofuLock and b.category.locked then
			local p = b.tofuLock.__points.CENTER
			check(id .. ": padlock over the bar", bottom - p.y + b.tofuLock.__h / 2 <= ROW - b.progress.__points.BOTTOMLEFT.y - b.progress.__h)
		end
	end
end
check("every row drawn", seen.open and seen.child and seen.closed and seen.plain)
check("one button for both arrows", seen.open.caret.__texture == seen.closed.caret.__texture)
check("open arrow upright, closed arrow turned", #seen.open.caret.__coords == 4 and #seen.closed.caret.__coords == 8)

print(errors == 0 and "sidebar test OK" or errors .. " error(s)")
if errors > 0 then os.exit(1) end
