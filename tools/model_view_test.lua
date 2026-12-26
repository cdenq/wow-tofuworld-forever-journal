-- The Journal's one model viewer (J.CreateModelView, J.ShowCreature, and J.ShowPlayer in Widgets.lua, ModelView.lua), on the smoke test's stand-in for the game: the frame type, the buttons and when they show, the "Loading..." and "No preview available" lines, the view kept per creature and for the player's character, and the options. Runs addon_smoke_test.lua with its own steps in place of the others. Run: lua tools/model_view_test.lua addon/Journal (Lua 5.3 or later); expected: model view test OK.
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

	t.step("a creature: loading, buttons, and its own view", function ()
		local m = J.CreateModelView(host)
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
		assert(m.__scale == zoomed, "the view didn't come back")
		run(b[4], "OnClick")
		assert(m.__scale > zoomed, "Zoom in")
		run(b[5], "OnClick")
		assert(m.__scale == 1 and not ModelViewLib.views[308], "Reset")
		over = false
		run(m.bar, "OnUpdate", 0.1)
		assert(not m.bar:IsShown(), "the buttons stay when the mouse leaves")
		over = true
	end)

	t.step("the player's character", function ()
		local m = J.CreateModelView(host, { backdrop = false })
		assert(not m.backdrop, "a backdrop where the page has its own")
		J.ShowPlayer(m, "gear", function () worn = worn + 1 end)
		assert(units == 1 and worn == 1, "not loaded once: " .. units .. ", " .. worn)
		run(m, "OnMouseWheel", 1)
		assert(m.__scale > 1 and ModelViewLib.views.gear, "no view kept for it")
		local zoomed = m.__scale
		run(m, "OnHide")
		run(m, "OnShow")
		assert(units == 2 and worn == 2 and m.__scaleAtLoad == 1 and m.__scale == zoomed, "shown again, it isn't loaded, dressed, and framed")
		ModelViewLib.views.gear = nil
	end)

	t.step("the options", function ()
		local m = J.CreateModelView(host, { wheel = false, raise = 20 })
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
