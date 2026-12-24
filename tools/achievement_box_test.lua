-- The Journal's shared achievement box (Widgets.lua, J.CreateAchievementBox and J.AchievementEntriesFromFactions): counts and rows in every view, the open state, resizing, locks, the tooltip, and the faction merge. Run: lua tools/achievement_box_test.lua addon/Journal (Lua 5.1 or later; the core doc's Testing section has the runner).
local dir = arg and arg[1] or "addon/Journal"
bit = bit or { band = function (a, b)
	local out, p = 0, 1
	while a > 0 and b > 0 do
		if a % 2 == 1 and b % 2 == 1 then out = out + p end
		a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
	end
	return out
end }
unpack = unpack or table.unpack

-- A frame stand-in that keeps what the box reads back: text, size, shown, scripts, and its children.
local frames = {}
local function stub(kind)
	local f = { __kind = kind, __shown = true, __w = 0, __h = 0, __scripts = {}, __text = "" }
	table.insert(frames, f)
	return setmetatable(f, { __index = function (t, k)
		local m = ({
			SetText = function (self, x) self.__text = x or "" end,
			GetText = function (self) return self.__text end,
			Show = function (self) self.__shown = true end,
			Hide = function (self) self.__shown = false end,
			IsShown = function (self) return self.__shown end,
			SetWidth = function (self, w) self.__w = w end,
			GetWidth = function (self) return self.__w end,
			SetHeight = function (self, h) self.__h = h end,
			GetHeight = function (self) return self.__h end,
			SetSize = function (self, w, h) self.__w, self.__h = w, h end,
			SetScript = function (self, name, fn) self.__scripts[name] = fn end,
			GetScript = function (self, name) return self.__scripts[name] end,
			CreateFontString = function () return stub("FontString") end,
			CreateTexture = function () return stub("Texture") end,
			SetTexture = function (self, x) self.__texture = x end,
			SetValue = function (self, v) self.__value = v end,
			SetMinMaxValues = function (self, lo, hi) self.__max = hi end,
			SetStatusBarColor = function (self, r, g, b) self.__color = { r, g, b } end,
		})[k]
		return m or function () end
	end })
end
function CreateFrame(kind) return stub(kind) end
UIParent = stub("Frame")
local tip = { lines = {} }
GameTooltip = setmetatable(tip, { __index = function (t, k)
	if k == "AddLine" then return function (self, s) table.insert(self.lines, s) end end
	return function () end
end })
local faction = "Alliance"
function UnitFactionGroup() return faction end
function UnitClass() return "WARRIOR", "WARRIOR" end
function date(fmt, t) return os.date(fmt, t) end
local names = { [100] = "Master of Warsong Gulch", [101] = "Alliance Only", [102] = "Horde Only", [103] = "Nobody Has It", [104] = "Locked One" }
function GetAchievementInfo(id) if names[id] then return id, names[id], 10, false, nil, nil, nil, "Do the thing.", 0, "icon" end end
JournalCharDB, JournalDB = {}, {}
local opened
Journal = {
	state = 3, HELLO_PROGRESSION = 4,
	Has = function () return true end,
	Fire = function () end, On = function () end, After = function () end,
	Unescape = function (s) return s end,
	Request = function (_, _, done) done(nil) end,
	Dragon = function () return nil end,
	OpenAchievement = function (id) opened = id end,
}
local J = Journal
assert(loadfile(dir .. "/Widgets.lua"))()
assert(loadfile(dir .. "/TofuAccount.lua"))()
J.Number = J.Number or function (n)
	local out = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end
GetTime = GetTime or function () return 1000 end
assert(loadfile(dir .. "/TofuSeries.lua"))()

local errors = 0
local function check(what, got, want)
	if got ~= want then
		errors = errors + 1
		print("FAIL " .. what .. ": got " .. tostring(got) .. ", want " .. tostring(want))
	end
end

-- Two per-faction lists as PvP's PVPA sends them: 100 neutral, done by the Alliance only; 101 only the Alliance can earn; 102 only the Horde, done; 103 neutral, done by neither; 104 neutral, past the stage (3).
local A = { { id = 100, done = true, date = 1766102400, by = "Zhaal" }, { id = 101, done = false, date = 0, by = "-" }, { id = 103, done = false }, { id = 104, done = false } }
local H = { { id = 100, done = false }, { id = 102, done = true, date = 0, by = "Grimtusk" }, { id = 103, done = false }, { id = 104, done = false } }
local entries = J.AchievementEntriesFromFactions(A, H, function (id) return id == 104 and 9 or 0 end)
check("merged entries", #entries, 5)
check("order", entries[1].id .. "," .. entries[2].id .. "," .. entries[5].id, "100,101,102")
local byId = {}
for _, e in ipairs(entries) do byId[e.id] = e end
check("neutral has no faction", byId[100].faction, nil)
check("Alliance-only tag", byId[101].faction, "A")
check("Horde-only tag", byId[102].faction, "H")
check("scope", byId[100].scope, "faction")
check("by Alliance", byId[100].by.A and byId[100].by.A.name, "Zhaal")
check("not by Horde", byId[100].by.H, nil)
check("undated first", byId[102].first and byId[102].first.name, "Grimtusk")
check("era from a function", byId[104].era, 9)

-- counts by view
local resized = 0
local box = J.CreateAchievementBox(UIParent, { onResize = function () resized = resized + 1 end })
box:SetWidth(400)
local function counts(view) box:SetData("test", "Achievements", entries, view) local d, t = box:GetCounts() return d .. "/" .. t end
check("Alliance view: neutral plus Alliance-only", counts("A"), "1/4")
check("Horde view: neutral plus Horde-only", counts("H"), "1/4")
check("account view: a neutral one twice", counts("E"), "2/8")
check("header text", box.text:GetText(), "|cffd8c8a0Achievements 2 / 8|r")
check("bar value", box.bar.__value, 2)
check("bar max", box.bar.__max, 8)

-- closed by default: the header only
check("closed height", box:GetContentHeight(), J.ACH_BOX_HEADER)
check("shown", box:IsShown(), true)
local before = resized
box.header.__scripts.OnClick(box.header)
check("open", box:IsOpen(), true)
check("kept per character", JournalCharDB.achBoxOpen.test, true)
check("open height (6 rows in 2 columns)", box:GetContentHeight(), J.ACH_BOX_HEADER + 3 * J.ACH_BOX_ROW + 4)
check("resize callback", resized, before + 1)

-- the rows on the account view: 100 half (gold), 101 open, 103 open, 104 locked, 102 done (green)
local function row(id)
	for _, f in ipairs(frames) do
		if f.__kind == "Button" and rawget(f, "entry") and f.entry.id == id and f.__shown then return f end
	end
end
check("half done is gold", row(100).text:GetText(), "|cffffd200Master of Warsong Gulch|r")
check("done is green", row(102).text:GetText(), "|cff40ff40Horde Only|r")
check("not done is gray", row(103).text:GetText(), "|cff8a8a8aNobody Has It|r")
check("locked has a padlock", row(104).lock.__shown, true)
check("open has none", row(103).lock.__shown, false)
row(102).__scripts.OnClick(row(102))
check("click opens the achievement", opened, 102)

-- the tooltip on the account view
tip.lines = {}
row(100).__scripts.OnEnter(row(100))
local text = table.concat(tip.lines, "|")
check("tooltip: Alliance's first", text:find("Alliance:|r First earned %d%d/%d%d/%d%d by Zhaal") ~= nil, true)
check("tooltip: Horde missing", text:find("Horde:|r not earned yet", 1, true) ~= nil, true)
check("tooltip: who still needs it", text:find("Your Horde characters still need it.", 1, true) ~= nil, true)
tip.lines = {}
row(104).__scripts.OnEnter(row(104))
check("tooltip: lock line", table.concat(tip.lines, "|"):find("Advance to progression stage 9/18", 1, true) ~= nil, true)

-- a faction view: only that faction's earner, and its own entries
box:SetData("test", "Achievements", entries, "H")
check("Horde rows", row(101), nil)
tip.lines = {}
row(100).__scripts.OnEnter(row(100))
check("Horde tooltip", table.concat(tip.lines, "|"):find("Not earned by any of your Horde characters yet.", 1, true) ~= nil, true)
tip.lines = {}
row(102).__scripts.OnEnter(row(102))
check("undated earner", table.concat(tip.lines, "|"):find("Earned by Grimtusk", 1, true) ~= nil, true)

-- complete: green header
box:SetData("full", "Done", { { id = 100, scope = "faction", by = { A = { date = 0, name = "Zhaal" } } } }, "A")
check("complete header", box.text:GetText(), "|cff40ff40Done 1 / 1|r")
check("complete bar color", box.bar.__color[2], 1)
check("another key starts closed", box:IsOpen(), false)

-- closing again, and an empty box
box:SetData("test", "Achievements", entries, "E")
box:SetOpen(false)
check("closed", box:GetContentHeight(), J.ACH_BOX_HEADER)
check("closed state cleared", JournalCharDB.achBoxOpen.test, nil)
box:SetData("empty", "Nothing", {}, "E")
check("empty height", box:GetContentHeight(), 0)
check("empty hides", box:IsShown(), false)

-- series: 200, 201, and 202 neutral (100, 200, and 1,500 wins); 210 neutral, 211 (Alliance) and 212 (Horde), 213 neutral, 214 (Alliance) and 215 (Horde), as a battleground's victories
J.Series.Set({ { 200, 201, 202 }, { 210, 211, 212, 213, 214, 215 } })
local names = { [200] = "Gladiator: One", [201] = "Gladiator: Two", [202] = "Gladiator: Three" }
local stockInfo = GetAchievementInfo
GetAchievementInfo = function (id) if names[id] then return id, names[id], 10, false, nil, nil, nil, "Win battlegrounds." end return stockInfo(id) end
local function amount(need, a, h) return { kind = "N", need = need, of = 1, best = { C = a, A = a, H = h, E = math.max(a, h) }, who = { A = 1, H = 2, E = a > h and 1 or 2 }, together = { C = a, A = a, H = h, E = math.max(a, h) } } end
J.Series.amounts = { [200] = amount(100, 312, 40), [201] = amount(200, 312, 40), [202] = amount(1500, 312, 40) }
local function side(ids, done)
	local out = {}
	for _, id in ipairs(ids) do table.insert(out, { id = id, done = done[id] or false, date = 1766102400, by = "Zhaal" }) end
	return out
end
local function build(doneA, doneH) return J.AchievementEntriesFromFactions(side({ 200, 201, 202, 210, 211, 213, 214, 300 }, doneA), side({ 200, 201, 202, 210, 212, 213, 215, 300 }, doneH)) end
entries = build({ [200] = true, [201] = true, [210] = true }, {})
check("series: a faction view counts each once", counts("A"), "0/3")
check("series: the account view counts the last steps", counts("E"), "0/6")
box:SetOpen(true)
box:SetData("test", "Achievements", entries, "E")
check("series: rows on the account view", row(202) and row(214) and row(215) and row(300) and not row(200) and not row(211) and not row(213) and true, true)
check("series: the row's progress", row(202).text:GetText(), "|cff8a8a8aGladiator: Three|r  |cffd8c8a0312 / 1,500|r")
box:SetData("test", "Achievements", entries, "H")
check("series: Horde rows", row(202) and row(215) and not row(214) and true, true)
check("series: Horde progress", row(202).text:GetText(), "|cff8a8a8aGladiator: Three|r  |cffd8c8a040 / 1,500|r")
check("series: steps without a number", row(215).text:GetText():match("|cffd8c8a0(.-)|r$"), "0 / 4")
check("no progress on a lone one", row(300).text:GetText():find(" / ", 1, true), nil)
box:SetData("test", "Achievements", entries, "A")
tip.lines = {}
row(202).__scripts.OnEnter(row(202))
text = table.concat(tip.lines, "|")
check("series hover: count", text:find("Step 2 of 3 earned · 312 / 1,500", 1, true) ~= nil, true)
check("series hover: steps", text:find("100 · One|200 · Two|1,500 · Three (next)", 1, true) ~= nil, true)
entries = build({ [202] = true }, {})
box:SetData("test", "Achievements", entries, "E")
check("series: last step of one faction is half, with the other's progress", row(202).text:GetText(), "|cffffd200Gladiator: Three|r  |cffd8c8a040 / 1,500|r")
check("series: the last step counts", counts("A"), "1/3")

print(errors == 0 and "achievement box test OK" or (errors .. " error(s)"))
if errors > 0 then error("achievement box test failed") end
