-- The Journal's one model viewer (J.CreateModelView, J.ShowCreature, and J.ShowPlayer in Widgets.lua, ModelView.lua), on the smoke test's stand-in for the game: the frame type, the buttons and when they show, the "Loading..." and "No preview available" lines, the fit to the frame, the view that starts over with every model, the player's character, and the options. Runs addon_smoke_test.lua with its own steps in place of the others. Run: lua tools/model_view_test.lua addon/Journal (Lua 5.3 or later); expected: model view test OK.
local dir = arg and arg[1] or "addon/Journal"
arg = { dir }
local file = assert(io.open("tools/addon_smoke_test.lua"))
local source = file:read("*a")
file:close()
local first = assert(source:find('\nstep("raids tab', 1, true), "addon_smoke_test.lua no longer has its raids step")
source = source:sub(1, first) .. [==[
CHECK({ step = step, tick = tick, methods = methods, down = buttonsDown, errors = function () return errors end })
]==]

date = os.date

function CHECK(t)
	local J = Journal
	local over = true
	local focus
	function GetMouseFocus() return focus end
	function t.methods:IsMouseOver() return over end
	local getModel = t.methods.GetModel
	function t.methods:GetModel() return rawget(self, "__creature") == 999999 and "" or getModel(self) end
	local units, worn = 0, 0
	function t.methods:SetUnit(unit) assert(unit == "player") units = units + 1 self.__scaleAtLoad = self.__scale end
	local host = CreateFrame("Frame", nil, UIParent)
	local function run(b, script, ...) b.__scripts[script](b, ...) end
	-- A square frame shows a creature of unknown size at scale 1.
	local create = J.CreateModelView
	local function CreateModelView(...)
		local m = create(...)
		m:SetWidth(300) m:SetHeight(300)
		return m
	end

	t.step("a creature: loading, buttons, and a view that starts over", function ()
		local m = CreateModelView(host)
		assert(m.__kind == "DressUpModel", "a PlayerModel draws race-built creatures white")
		focus = m
		J.SetTooltip(m, "a page's own hover")
		J.ShowCreature(m, 999999)
		assert(m.status:GetText() == "Loading...", "no loading line")
		run(m.over, "OnUpdate", 0.1)
		assert(not m.bar:IsShown(), "buttons with nothing to turn")
		for _ = 1, 40 do t.tick(0.4) end
		assert(m.status:GetText() == "No preview available", "no line for a creature that never came: " .. tostring(m.status:GetText()))
		J.ShowCreature(m, 308)
		t.tick(1)
		assert(m.status:GetText() == "", "the line stayed over a drawn creature")
		run(m.over, "OnUpdate", 0.1)
		assert(m.bar:IsShown(), "no buttons under the mouse")
		assert(m.over:GetFrameLevel() > m:GetFrameLevel(), "buttons under the model")
		local b = m.bar.buttons
		local facing = m.__facing
		t.down.LeftButton = true
		run(b[2], "OnMouseDown")
		run(m.bar, "OnUpdate", 0.1)
		assert(m.__facing > facing, "Turn right doesn't turn")
		t.down.LeftButton = nil
		facing = m.__facing
		run(m.bar, "OnUpdate", 0.1)
		assert(m.__facing == facing and not m.bar.turning, "it turns on after the button is let go")
		run(b[3], "OnClick")
		assert(m.__scale < 1, "Zoom out")
		local zoomed = m.__scale
		J.ShowCreature(m, 7385)
		t.tick(1)
		assert(m.__scale == 1 and m.__scaleAtLoad == 1, "the next creature took the zoom over")
		J.ShowCreature(m, 308)
		t.tick(1)
		assert(m.__scale == 1, "it kept the zoom of the last time")
		run(b[4], "OnClick")
		assert(m.__scale > 1 and zoomed < 1, "Zoom in")
		J.ShowCreature(m, 308, true)
		assert(m.__scale > 1, "a padlock on the same creature reset its view")
		run(b[5], "OnClick")
		assert(m.__scale == 1, "Reset")
		over = false
		run(m.bar, "OnUpdate", 0.1)
		assert(not m.bar:IsShown(), "the buttons stay when the mouse leaves")
		over = true
	end)

	t.step("the player's character", function ()
		local m = CreateModelView(host, { backdrop = false })
		assert(not m.backdrop, "a backdrop where the page has its own")
		J.ShowPlayer(m, "gear", function () worn = worn + 1 end)
		assert(units == 1 and worn == 1, "not loaded once: " .. units .. ", " .. worn)
		run(m, "OnMouseWheel", 1)
		assert(m.__scale > 1, "no zoom on it")
		run(m, "OnHide")
		run(m, "OnShow")
		assert(units == 2 and worn == 2 and m.__scaleAtLoad == 1 and m.__scale == 1, "shown again, it isn't loaded, dressed, and framed")
		J.ShowPlayer(m, "item:1", nil, 3)
		run(m, "OnMouseWheel", 1)
		run(m, "OnMouseDown", "MiddleButton")
		assert(m.__facing == 3, "its own start angle is lost")
		J.ShowCreature(m, 308)
		run(m, "OnShow")
		assert(m.__creature == 308 and not m.playerKey and units == 3, "the character comes back over a creature")
	end)

	t.step("the fit", function ()
		local m = CreateModelView(host)
		local function near(a, b) return math.abs(a - b) < 0.01 end
		local rows = { { 2, 1.5, 0.5, 1, "11 12" }, { 4, nil, nil, nil, "13" } }
		ModelViewLib.LoadFits(rows, {})
		local function show(entry, w, h)
			m:SetWidth(w) m:SetHeight(h)
			ModelViewLib.BeforeLoad(m)
			ModelViewLib.Frame(m, entry)
			return m.__scale, m.__y
		end
		-- As wide as a square frame shows: the width decides, and its middle comes to where the camera looks.
		local s, y = show(12, 300, 300)
		assert(near(s, 0.92) and near(y, 1.5 - s * 2), "square: " .. s .. ", " .. y)
		-- Twice as wide a frame shows less from top to bottom, and the model still takes no more than the frame.
		s = show(12, 600, 300)
		local tall = math.tan(0.4 / math.sqrt(5)) / math.tan(0.4 / math.sqrt(2))
		assert(near(s, 0.92 * math.min(tall / 0.5, 2 * tall / 1)), "wide: " .. s)
		-- An unknown camera: the square its maker framed stays in view, in a wide and in a narrow frame.
		s, y = show(13, 600, 300)
		assert(near(s, tall) and near(y, 4 - s * 4), "unknown, wide: " .. s .. ", " .. y)
		assert(show(13, 150, 300) < 1, "unknown, narrow")
		assert(near(show(99, 300, 300), 1), "one not listed")
		for _ = 1, 60 do run(m, "OnMouseWheel", 1) end
		assert(near(m.__scale, 6), "no end to zooming in: " .. m.__scale)
		for _ = 1, 60 do run(m, "OnMouseWheel", -1) end
		assert(near(m.__scale, 0.2), "no end to zooming out: " .. m.__scale)
		-- The file's own list: a small pet's middle is low, a tall one's high, and the character has its race's.
		ModelViewLib.version = 0
		dofile(dir .. "/ModelView.lua")
		local function middle(entry) show(entry, 300, 300) return m.mvFit[1] end
		assert(middle(2442) > 0 and middle(12435) > middle(4075), "the list doesn't load: " .. middle(12435) .. ", " .. middle(4075))
		function UnitRace() return "Tauren", "Tauren" end
		function UnitSex() return 3 end
		assert(middle("gear") == 1.05, "the character's own height: " .. middle("gear"))
	end)

	t.step("the options", function ()
		local m = CreateModelView(host, { wheel = false, raise = 20 })
		assert(m:GetFrameLevel() == host:GetFrameLevel() + 21 and m.backdrop:GetFrameLevel() == host:GetFrameLevel() + 20, "raise")
		run(m, "OnHide")
		assert(not m.backdrop:IsShown() and not m.over:IsShown(), "its backdrop or buttons stay when it hides")
	end)

	t.step("no page makes a model frame of its own", function ()
		for line in io.lines(dir .. "/Journal.toc") do
			local name = line:match("^(%S+%.lua)")
			if name then
				local f = assert(io.open(dir .. "/" .. name))
				local text = f:read("*a")
				f:close()
				assert(not text:find('CreateFrame("PlayerModel"', 1, true), name .. " makes a PlayerModel")
				assert(name == "Widgets.lua" or not text:find('CreateFrame("DressUpModel"', 1, true), name .. " makes a model frame without J.CreateModelView")
			end
		end
	end)

	assert(t.errors() == 0, t.errors() .. " error(s)")
	print("model view test OK")
end

local chunk = assert(load(source, "@tools/addon_smoke_test.lua"))
chunk()
