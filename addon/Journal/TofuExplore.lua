-- Tofu Worldview fork: World's Exploration tab (key explore), the summary of the PvE: World pages on a map. Server prefix EXP (src/JournalTofuExplore.cpp); the cells and their positions are WorldMapData.lua and Art\World, made by tools/build_world_map.py.
--
-- Three pages: the world (its four continents), one continent, and one zone. On the first two each zone is a cell over the game's own painted map, muted so the colors read: blue unexplored, yellow in progress, green explored, and dark slate for lands nobody can enter. A zone's page is its painted map in full color with a cell for each place, the quest givers, inns, and flight masters, its progress on every World tab, and its lore; a place's lore opens once the place is found.
--
-- A zone is green when ONE character has explored every place of it (and so everything the game's own achievement asks for); it is green for places alone, whatever is left of its quests or rares (Chris, 2026-12-26). The other numbers are the other tabs' own: J.LoadQuestHeadings, J.LoadBounty, J.CountBooks, J.LoadLoreZones.
--
-- Nothing in 3.3.5a can cut a frame's art to a shape or turn it, so every texture is cut to the map with its texture coordinates, a cell is a texture of its own, and what the mouse is over is looked up in WorldMapData.lua's rows (J.WorldCell).

local J = Journal
local setShown = J.SetShown
local Unescape = J.Unescape
local LORE = J.LORE

local KEY = "explore"
local ART = "Interface\\AddOns\\Journal\\Art\\World\\"
local MAP_WIDTH, MAP_HEIGHT, TILE = 1002, 668, 256

local UNEXPLORED, STARTED, EXPLORED, CLOSED = 0, 1, 2, 3
-- cell: the tint of a cell; head: the top of the hover card, light enough for dark text
local STATE = {
	[UNEXPLORED] = { text = "Unexplored", cell = { 0.2, 0.5, 1 }, head = { 0.62, 0.78, 0.96 }, name = { 0.5, 0.72, 1 } },
	[STARTED] = { text = "In progress", cell = { 1, 0.82, 0.1 }, head = { 0.96, 0.86, 0.48 }, name = { 1, 0.82, 0 }, mark = "Interface\\RaidFrame\\ReadyCheck-Waiting" },
	[EXPLORED] = { text = "Explored", cell = { 0.25, 0.85, 0.25 }, head = { 0.65, 0.89, 0.61 }, name = { 0.25, 1, 0.25 }, mark = "Interface\\RaidFrame\\ReadyCheck-Ready" },
	[CLOSED] = { text = "Inaccessible", cell = { 0.16, 0.18, 0.25 }, head = { 0.6, 0.62, 0.68 }, name = { 0.6, 0.62, 0.68 }, mark = "Interface\\RaidFrame\\ReadyCheck-NotReady" },
}
local PINS = {
	Q = { key = "givers", icon = "Interface\\GossipFrame\\AvailableQuestIcon", done = "Interface\\GossipFrame\\ActiveQuestIcon", text = "Quest giver" },
	I = { key = "inns", icon = "Interface\\Minimap\\Tracking\\Innkeeper", text = "Inn" },
	F = { key = "flights", icon = "Interface\\Minimap\\Tracking\\FlightMaster", text = "Flight master" },
}
-- the capitals' cells on icons.tga, 64 across, in this order (tools/build_world_art.py)
local CITY_ICONS = { 1519, 1537, 1657, 3557, 1637, 1638, 1497, 3487, 3703, 4395 }
local RING, DOT = 11, 12
local CITY_ICON = {}
for i, zone in ipairs(CITY_ICONS) do CITY_ICON[zone] = i end
local SANCTUARY = { [3703] = true, [4395] = true }

local CONTINENT = {}
for _, c in ipairs(J.WORLD_CONTINENTS) do CONTINENT[c.key] = c end

local function iconCoords(i)
	local x, y = (i - 1) % 4 / 4, math.floor((i - 1) / 4) / 4
	return x, x + 0.25, y, y + 0.25
end

local function lockedEra(era)
	return (era or 0) > 0 and J.Has(J.HELLO_PROGRESSION) and era > (J.state or 18)
end

-- What is at x, y (map pixels) by a table of WorldMapData.lua: an ID of its ids, or nil. A row is pairs of a value and how many squares have it, each a character from # on without the backslash.
function J.WorldCell(look, x, y)
	local row = look.rows[math.floor((y - look.y) / look.h) + 1]
	local column = math.floor((x - look.x) / look.w)
	if not row or column < 0 then return nil end
	local function value(i)
		local b = row:byte(i)
		return b > 92 and b - 36 or b - 35
	end
	for i = 1, #row - 1, 2 do
		column = column - value(i + 1)
		if column < 0 then return look.ids[value(i)] end
	end
	return nil
end

-----------------------------------------
-- talking to the server

-- { zones = { [zone] = { places, best, together, points, bestPoints, achievement, state, era, who } }, explored, total, here, view }
local worlds, worldsAt = {}, {}
local function loadWorld(view, done, force)
	if not force and worlds[view] and GetTime() - worldsAt[view] < 5 then done(worlds[view]) return end
	J.Fetch("EXP" .. view, "EXP", { view }, function (result)
		local out = { zones = {}, total = tonumber(result.meta[1]) or 0, explored = tonumber(result.meta[2]) or 0, here = tonumber(result.meta[3]) or 0, view = view }
		for _, r in ipairs(result.rows) do
			if tonumber(r[1]) then
				out.zones[r[1]] = { places = tonumber(r[2]) or 0, best = tonumber(r[3]) or 0, together = tonumber(r[4]) or 0, points = tonumber(r[5]) or 0, bestPoints = tonumber(r[6]) or 0,
					achievement = tonumber(r[7]) or 0, state = tonumber(r[8]) or 0, era = tonumber(r[9]) or 0, who = J.NonEmpty(Unescape(tostring(r[10] or "-"))) }
			end
		end
		return out
	end, function (out)
		if out then worlds[view], worldsAt[view] = out, GetTime() end
		done(out)
	end)
end

-- A zone's places and pins: { places = { { area, found, mine, asked, name } }, byArea, pins = { { kind, entry, x, y, left, total, name } } }
local function loadZone(zone, view, done)
	J.Fetch("EXPZ" .. zone .. view, "EXPZ", { tostring(zone), view }, function (result)
		local out = { places = {}, byArea = {}, pins = {} }
		for _, r in ipairs(result.rows) do
			if r[1] == "P" then
				local p = { area = r[2], found = r[3] == 1, mine = r[4] == 1, asked = r[5] == 1, name = Unescape(tostring(r[6] or "-")) }
				table.insert(out.places, p)
				out.byArea[p.area] = p
			elseif r[1] == "N" and PINS[r[2]] then
				table.insert(out.pins, { kind = r[2], entry = r[3], x = (tonumber(r[4]) or 0) / 1000, y = (tonumber(r[5]) or 0) / 1000, left = tonumber(r[6]) or 0, total = tonumber(r[7]) or 0, name = Unescape(tostring(r[8] or "-")) })
			end
		end
		table.sort(out.places, function (a, b) return a.name < b.name end)
		return out
	end, done)
end

-----------------------------------------
-- the Filter and the label

J.RegisterViews(KEY, { E = true, A = true, H = true, C = true })
local function stateFilter(state, key, text) return { key = key, section = "Zones and places", text = text, test = function (e) return e.state == state end } end
local function pinFilter(kind) return { key = PINS[kind].key, section = "On a zone's map", text = PINS[kind].text .. "s", test = function (e) return e.pin == kind end } end
J.RegisterFilter(KEY, {
	stateFilter(EXPLORED, "explored", "Explored"),
	stateFilter(STARTED, "started", "In progress"),
	stateFilter(UNEXPLORED, "unexplored", "Unexplored"),
	stateFilter(CLOSED, "closed", "Inaccessible"),
	pinFilter("Q"), pinFilter("I"), pinFilter("F"),
})
local STATE_KEY = { [UNEXPLORED] = "unexplored", [STARTED] = "started", [EXPLORED] = "explored", [CLOSED] = "closed" }
local function showsState(state) return J.FilterShown(KEY, STATE_KEY[state]) end

local function countPlaces(world)
	local best, places = 0, 0
	for _, z in pairs(world.zones) do best, places = best + z.best, places + z.places end
	return best, places
end
local function report(world)
	local best, places = countPlaces(world)
	if places > 0 then
		J.ReportProgress(KEY, world.view, best, places, "Places explored, in the view shown: for each zone, by the character who has explored the most of it. " .. world.explored .. " of " .. world.total .. " zones are explored.", function (faction, got)
			loadWorld(faction, function (w) if w then got(countPlaces(w)) else got(nil) end end)
		end)
	end
end

J.ProvideProgress(KEY, function ()
	local view = J.ViewFor(KEY)
	loadWorld(view, function (world) if world and view == J.ViewFor(KEY) then report(world) end end)
end)

-----------------------------------------
-- drawing on a map

-- A frame that shows a part of a painted map with cells and marks on it. canvas:Begin(map) clears it and sets what it shows: map = { folder, tile, x, y, w = the part shown in map pixels (its height follows the frame's shape), muted }. canvas.width and canvas.height are set by the caller, since a frame has no size before it is laid out.
local function createCanvas(parent)
	local f = CreateFrame("Button", nil, parent)
	f.pieces = J.CreatePool(function () return f:CreateTexture(nil, "BACKGROUND") end)
	f.cells = J.CreatePool(function () return f:CreateTexture(nil, "ARTWORK") end)
	f.glow = f:CreateTexture(nil, "OVERLAY")
	f.glow:Hide()
	f.top = CreateFrame("Frame", nil, f) -- names and marks, over the cells
	f.top:SetAllPoints(f)
	f.labels = J.CreatePool(function ()
		local fs = f.top:CreateFontString(nil, "OVERLAY")
		fs:SetShadowOffset(0, 0)
		return fs
	end)
	local edge = CreateFrame("Frame", nil, f)
	edge:SetAllPoints(f)
	edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14 })
	edge:SetBackdropBorderColor(0.62, 0.5, 0.3, 1)

	-- Puts a texture over x, y, w, h of the map (map pixels), cut to the part shown. u1, u2, v1, v2: the texture's own part.
	function f:Cut(t, x, y, w, h, u1, u2, v1, v2)
		local m, s = self.map, self.scale
		local x1, y1, x2, y2 = math.max(x, m.x), math.max(y, m.y), math.min(x + w, m.x + m.w), math.min(y + h, m.y + m.h)
		if x2 - x1 < 0.01 or y2 - y1 < 0.01 then t:Hide() return false end
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", self, "TOPLEFT", (x1 - m.x) * s, -(y1 - m.y) * s)
		t:SetSize((x2 - x1) * s, (y2 - y1) * s)
		local du, dv = (u2 - u1) / w, (v2 - v1) / h
		t:SetTexCoord(u1 + (x1 - x) * du, u1 + (x2 - x) * du, v1 + (y1 - y) * dv, v1 + (y2 - y) * dv)
		return true
	end

	function f:Begin(m)
		self:SetSize(self.width, self.height)
		self.map, self.scale = m, self.width / m.w
		m.h = self.height / self.scale
		self.pieces:Reset()
		self.cells:Reset()
		self.labels:Reset()
		self.glow:Hide()
		self.lit = nil
		-- the smallest texture file side that holds this many pixels (WorldMapFrame.lua: 16 doubled until it fits)
		local function side(pixels)
			local s = 16
			while s < pixels do s = s * 2 end
			return s
		end
		local function piece(path, x, y, w, h, fw, fh, layer)
			local t = self.pieces:Get()
			t:SetDrawLayer(layer)
			if not self:Cut(t, x, y, w, h, 0, w / fw, 0, h / fh) then return end
			t:SetTexture(path)
			-- desaturated first: a card that can't do that still gets the warm tint
			t:SetDesaturated(m.muted and true or false)
			if m.muted then t:SetVertexColor(0.88, 0.8, 0.67) else t:SetVertexColor(1, 1, 1) end
		end
		local folder = "Interface\\WorldMap\\" .. m.folder .. "\\"
		for i = 0, 11 do
			local x, y = (i % 4) * TILE, math.floor(i / 4) * TILE
			piece(folder .. (m.tile or m.folder) .. (i + 1), x, y, math.min(TILE, MAP_WIDTH - x), math.min(TILE, MAP_HEIGHT - y), TILE, TILE, "BACKGROUND")
		end
		-- the explored land, all of it: the painted map is the same for everyone, the cells tell what is found
		for _, o in ipairs(m.overlays or {}) do
			local wide = math.ceil(o[2] / TILE)
			for row = 0, math.ceil(o[3] / TILE) - 1 do
				for col = 0, wide - 1 do
					local w, h = math.min(TILE, o[2] - col * TILE), math.min(TILE, o[3] - row * TILE)
					piece(folder .. o[1] .. (row * wide + col + 1), o[4] + col * TILE, o[5] + row * TILE, w, h, side(w), side(h), "BORDER")
				end
			end
		end
	end

	function f:Cell(path, color, alpha, x, y, w, h, u1, u2, v1, v2)
		local t = self.cells:Get()
		if self:Cut(t, x, y, w, h, u1, u2, v1, v2) then
			t:SetTexture(path)
			t:SetVertexColor(color[1], color[2], color[3], alpha)
		end
	end

	-- Lights the cell under the mouse; the same arguments as Cell's.
	function f:Light(path, x, y, w, h, u1, u2, v1, v2)
		self.glow:Show()
		if self:Cut(self.glow, x, y, w, h, u1, u2, v1, v2) then
			self.glow:SetTexture(path)
			self.glow:SetBlendMode("ADD")
			self.glow:SetVertexColor(1, 0.95, 0.7, 0.55)
		end
	end

	-- A name on a cell, on one line or a line a word, if it fits the room (map pixels) around x, y; slack: how far it may reach past the cell. A capital's icon in the way moves it down, or leaves it out where slack is small.
	function f:Label(str, x, y, room, size, slack)
		local fs = self.labels:Get()
		fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
		fs:SetTextColor(1, 0.95, 0.8)
		local space, best = room * 2 * self.scale, nil
		for _, try in ipairs({ str, (str:gsub("^The ", "")), (str:gsub("^The ", ""):gsub(" ", "\n")) }) do
			fs:SetText(try)
			if fs:GetStringWidth() <= space * slack and fs:GetStringHeight() <= space * 1.1 then best = try break end
		end
		local m = self.map
		for _, c in ipairs(self.covers or {}) do
			if best and math.abs(c[1] - x) * self.scale < (c[3] + fs:GetStringWidth()) / 2 and math.abs(c[2] - y) * self.scale < (c[3] + fs:GetStringHeight()) / 2 then
				y = c[2] + (c[3] / 2 + 8) / self.scale
				if slack < 1.4 then best = nil end
			end
		end
		if not best or x < m.x or x > m.x + m.w or y < m.y or y > m.y + m.h then fs:Hide() return end
		fs:SetText(best)
		fs:ClearAllPoints()
		fs:SetPoint("CENTER", self, "TOPLEFT", (x - m.x) * self.scale, -(y - m.y) * self.scale)
	end

	-- Where the mouse is, in map pixels.
	function f:Mouse()
		local x, y = GetCursorPosition()
		local s, left, up = self:GetEffectiveScale(), self:GetLeft(), self:GetTop()
		if not left or not up or not self.map then return nil end
		return self.map.x + (x / s - left) / self.scale, self.map.y + (up - y / s) / self.scale
	end

	-- over(x, y): called with the mouse's place while it is over the map, and with nil when it leaves. click(x, y).
	f:SetScript("OnUpdate", function (self)
		if self.isOver then
			local x, y = self:Mouse()
			if x and self.over then self.over(x, y) end
		end
	end)
	f:SetScript("OnEnter", function (self) self.isOver = true end)
	f:SetScript("OnLeave", function (self) self.isOver = nil if self.over then self.over(nil) end end)
	f:SetScript("OnClick", function (self)
		local x, y = self:Mouse()
		if x and self.click then self.click(x, y) end
	end)
	return f
end
J.CreateMapCanvas = createCanvas -- also the Quests page's

-----------------------------------------
-- the hover card: a colored top with the name, what it is, and its state, then rows

local card
local function createCard()
	card = CreateFrame("Frame", nil, J.content)
	card:SetFrameStrata("TOOLTIP")
	card:SetWidth(236)
	card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	card:SetBackdropColor(0.05, 0.04, 0.03, 0.96)
	card:SetBackdropBorderColor(0.66, 0.52, 0.25, 1)
	card.head = card:CreateTexture(nil, "BORDER")
	card.head:SetTexture("Interface\\Buttons\\WHITE8X8")
	card.head:SetPoint("TOPLEFT", card, "TOPLEFT", 4, -4)
	card.head:SetPoint("TOPRIGHT", card, "TOPRIGHT", -4, -4)
	local function text(font, dark)
		local fs = card:CreateFontString(nil, "OVERLAY", font)
		fs:SetJustifyH("LEFT")
		fs:SetWidth(208)
		if dark then
			fs:SetTextColor(0.1, 0.07, 0.03)
			fs:SetShadowOffset(0, 0)
		end
		return fs
	end
	card.name = text("GameFontNormalLarge", true)
	card.name:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -11)
	card.sub = text("GameFontHighlightSmall", true)
	card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -2)
	card.mark = card:CreateTexture(nil, "OVERLAY")
	card.mark:SetSize(15, 15)
	card.state = text("GameFontNormal", true)
	card.state:SetWidth(190)
	card.lines = J.CreatePool(function () local fs = text("GameFontHighlightSmall") return fs end)
	card:Hide()
end

-- rows = { { left, right, r, g, b } or a text }
local function showCard(owner, name, sub, state, rows)
	if not card then createCard() end
	local s = STATE[state]
	card.head:SetVertexColor(s.head[1], s.head[2], s.head[3])
	card.name:SetText(name)
	card.sub:SetText(sub or "")
	card.state:SetText(s.text)
	card.mark:SetTexture(s.mark)
	setShown(card.mark, s.mark ~= nil)
	local y = 11 + card.name:GetStringHeight() + (sub and sub ~= "" and card.sub:GetStringHeight() + 2 or 0) + 4
	card.mark:SetPoint("TOPLEFT", card, "TOPLEFT", 13, -y)
	card.state:SetPoint("TOPLEFT", card, "TOPLEFT", s.mark and 32 or 14, -y - 1)
	y = y + 20
	card.head:SetHeight(y - 4)
	y = y + 7
	card.lines:Reset()
	for _, r in ipairs(rows or {}) do
		local fs = card.lines:Get()
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -y)
		if type(r) == "table" then
			fs:SetWidth(150)
			fs:SetText(r[1])
			fs:SetTextColor(0.92, 0.88, 0.78)
			local v = card.lines:Get()
			v:ClearAllPoints()
			v:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -y)
			v:SetWidth(90)
			v:SetJustifyH("RIGHT")
			v:SetText(r[2])
			v:SetTextColor(r[3] or 1, r[4] or 1, r[5] or 1)
			fs:SetJustifyH("LEFT")
		else
			fs:SetWidth(208)
			fs:SetJustifyH("LEFT")
			fs:SetText(r)
			fs:SetTextColor(0.75, 0.72, 0.65)
		end
		y = y + fs:GetStringHeight() + 4
	end
	card:SetHeight(y + 7)
	card.owner = owner
	-- beside the mouse, inside the window
	local x, up = GetCursorPosition()
	local scale = J.content:GetEffectiveScale()
	local left, bottom, wide, high = J.content:GetLeft() or 0, J.content:GetBottom() or 0, J.content:GetWidth(), J.content:GetHeight()
	x, up = x / scale - left + 18, up / scale - bottom - 14
	if x + 236 > wide then x = x - 236 - 36 end
	up = math.min(high, math.max(card:GetHeight(), up))
	card:ClearAllPoints()
	card:SetPoint("TOPLEFT", J.content, "BOTTOMLEFT", math.max(0, x), up)
	card:Show()
end

local function hideCard(owner)
	if card and (not owner or card.owner == owner) then card:Hide() end
end

-----------------------------------------
-- a zone's numbers, from the same sources as the tabs

local ROWS = {
	{ key = "places", text = "Places explored" },
	{ key = "points", text = "Achievement places" },
	{ key = "quests", text = "Quests", tab = "Quests" },
	{ key = "rares", text = "Rares killed", tab = "Rares" },
	{ key = "critters", text = "Critters loved", tab = "Critters" },
	{ key = "bosses", text = "World bosses", tab = "World Bosses" },
	{ key = "books", text = "Books read", tab = "Library" },
	{ key = "lore", text = "Lore found" },
}

-- data = { world, quests, bounty, books, lore }: whatever of them has come so far. zone nil: everything there is.
local function numbersOf(data, zone, continent)
	local out = {}
	local function add(key, done, total)
		if (total or 0) <= 0 then return end
		out[key] = out[key] or { 0, 0 }
		out[key][1], out[key][2] = out[key][1] + (done or 0), out[key][2] + total
	end
	local function here(id) return zone == nil and (continent == nil or J.WORLD_ZONES[id] and J.WORLD_ZONES[id].continent == continent) or id == zone end
	for id, z in pairs(data.world and data.world.zones or {}) do
		if here(id) then
			add("places", z.best, z.places)
			add("points", z.bestPoints, z.points)
		end
	end
	if zone == nil and continent == nil then
		-- the tabs' own totals: what lives or stands in several zones counts once
		for _, h in ipairs(data.quests and data.quests.list or {}) do add("quests", h.done, h.countable) end
		if data.bounty then
			local t = data.bounty.totals
			add("rares", t.R.killed, t.R.total)
			add("critters", t.C.loved, t.C.total)
			add("bosses", t.W.killed, t.W.total)
		end
		if data.books then add("books", J.CountBooks(data.view, data.books)) end
	else
		for id, h in pairs(data.quests and data.quests.byId or {}) do if J.WORLD_ZONES[id] and here(id) then add("quests", h.done, h.countable) end end
		for _, g in ipairs(data.bounty and data.bounty.groups or {}) do
			if g.zone and g.zone > 0 and here(g.zone) then
				add(g.section == "R" and "rares" or g.section == "C" and "critters" or "bosses", g.section == "C" and g.loved or g.killed, g.total)
			end
		end
		if data.books then for id in pairs(J.WORLD_ZONES) do if here(id) then add("books", J.CountBooks(data.view, data.books, id)) end end end
	end
	for id, l in pairs(data.lore and data.lore.byId or {}) do if here(id) then add("lore", l.known, l.total) end end
	return out
end

-- "Level 10-20, Contested"
local function kindOf(zone)
	local z = J.WORLD_ZONES[zone]
	local side = z.team == "A" and "Alliance" or z.team == "H" and "Horde" or SANCTUARY[zone] and "Sanctuary" or "Contested"
	if z.level then return "Level " .. (z.level[1] == z.level[2] and z.level[1] or z.level[1] .. "-" .. z.level[2]) .. ", " .. side end
	return z.city and "Capital city, " .. side or side
end

local function zoneCardRows(data, zone)
	local rows, n, info = {}, numbersOf(data, zone), data.world.zones[zone]
	for _, r in ipairs(ROWS) do
		local v = n[r.key]
		if v then
			local full = v[1] >= v[2]
			table.insert(rows, { r.text, v[1] .. " / " .. v[2], full and 0.4 or 1, 1, full and 0.4 or 1 })
		end
	end
	if info.together > info.best then table.insert(rows, "Your characters have found " .. info.together .. " places between them. One of them has to find them all.") end
	if info.state ~= UNEXPLORED and info.who and data.view ~= "C" then table.insert(rows, (info.state == EXPLORED and "Explored by " or "Furthest: ") .. info.who) end
	if lockedEra(info.era) then table.insert(rows, "|cffff5555Opens at progression stage " .. info.era .. "|r") end
	return rows
end

-----------------------------------------
-- the page

local STRIP = 52      -- the summary under the world's and a continent's map
local SIDE = 224      -- the panel right of a zone's map
local GAP = 6

local function build(panel)
	local db = JournalCharDB.tofuExplore or {}
	JournalCharDB.tofuExplore = db
	JournalCharDB.loreTab = nil -- the old Lore tab's choices
	-- page: "world", a continent's key, or a zone's ID. pick: the place or lore entry open on a zone's page: { area } or { entry }.
	local state = { page = db.page or "world", data = {}, zone = nil, entries = nil, pick = nil }

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)
	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	local render, load, open

	local rail = J.CreateRail(body, function (id) open(id) end, { width = J.RAIL_WIDTH })
	local stage = CreateFrame("Frame", nil, body)
	stage:SetPoint("TOPLEFT", rail, "TOPRIGHT", GAP, 0)
	stage:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	open = function (page, pick)
		hideCard()
		if state.page ~= page then state.zone, state.entries, state.spot = nil, nil, nil end
		state.page, state.pick = page, pick
		db.page = page
		render()
		if type(page) == "number" then load() end
	end

	local function stateOf(zone)
		local z = state.data.world and state.data.world.zones[zone]
		return z and z.state or UNEXPLORED
	end

	-----------------------------------------
	-- the world's and a continent's page

	local wide = CreateFrame("Frame", nil, stage)
	wide:SetAllPoints(stage)

	-- A capital's icon with a ring in its state's color, over the map.
	local function makeCity(canvas)
		local b = CreateFrame("Button", nil, canvas.top)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetTexture(ART .. "icons")
		b.icon:SetAllPoints(b)
		b.ring = b:CreateTexture(nil, "OVERLAY")
		b.ring:SetTexture(ART .. "icons")
		b.ring:SetTexCoord(iconCoords(RING))
		b.ring:SetAllPoints(b)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetTexture(ART .. "icons")
		hl:SetTexCoord(iconCoords(RING))
		hl:SetBlendMode("ADD")
		hl:SetAllPoints(b)
		b:SetScript("OnEnter", function (self)
			showCard(self, J.WORLD_ZONES[self.zone].name, kindOf(self.zone), stateOf(self.zone), zoneCardRows(state.data, self.zone))
		end)
		b:SetScript("OnLeave", function (self) hideCard(self) end)
		b:SetScript("OnClick", function (self) open(self.zone) end)
		return b
	end

	local maps = {}
	for _, c in ipairs(J.WORLD_CONTINENTS) do
		local m = createCanvas(wide)
		m.continent = c
		m.cities = J.CreatePool(function () return makeCity(m) end)
		m.title = J.CreateButton(m.top, c.name, 130, 22)
		m.title:SetPoint("BOTTOM", m, "BOTTOM", 0, 8)
		m.title:SetScript("OnClick", function () open(state.page == c.key and "world" or c.key) end)
		m.over = function (x, y)
			local id = x and J.WorldCell(c.look, x, y)
			if id and id > 0 and (not state.data.world or not showsState(stateOf(id))) then id = nil end
			if id and id < 0 and not showsState(CLOSED) then id = nil end
			if not id then
				m.lit = nil
				m.glow:Hide()
				hideCard(m)
				return
			end
			if m.lit ~= id then
				m.lit = id
				local cell = id > 0 and J.WORLD_ZONES[id].cell or id < 0 and c.closed[-id].cell
				if cell then m:Light(ART .. (id > 0 and "z" .. id or c.closed[-id].art), cell[1], cell[2], cell[3], cell[4], 0, cell[5], 0, cell[6]) end
			end
			if id > 0 then
				showCard(m, J.WORLD_ZONES[id].name, kindOf(id), stateOf(id), zoneCardRows(state.data, id))
			else
				showCard(m, c.closed[-id].name or "Unnamed highlands", nil, CLOSED, { c.closed[-id].why })
			end
		end
		m.click = function (x, y)
			local id = J.WorldCell(c.look, x, y)
			if id and id > 0 then open(id) end
		end
		maps[c.key] = m
	end

	-- Over the four maps: how many zones are explored.
	local headline = wide:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	headline:SetPoint("TOP", wide, "TOP", 0, -5)
	local HEADLINE = 28

	-- The part of a continent's map that shows all of its land in a frame of this shape.
	local function partOf(c, w, h)
		local x, y, lw, lh = unpack(c.land)
		x, y = x - 6, math.max(0, y - 4)
		lw, lh = lw + 12, math.min(MAP_HEIGHT - y, lh + 8)
		local s = math.min(w / lw, h / lh)
		s = math.max(s, w / MAP_WIDTH, h / MAP_HEIGHT) -- never past the painted map
		local pw, ph = w / s, h / s
		return { folder = c.map, muted = true, x = math.max(0, math.min(MAP_WIDTH - pw, x + lw / 2 - pw / 2)), y = math.max(0, math.min(MAP_HEIGHT - ph, y + lh / 2 - ph / 2)), w = pw }
	end

	local function drawContinent(m, left, top, w, h, size)
		local c = m.continent
		m:ClearAllPoints()
		m:SetPoint("TOPLEFT", wide, "TOPLEFT", left, -top)
		m.width, m.height = w, h
		m:Begin(partOf(c, w, h))
		m.cities:Reset()
		m.covers = {}
		for id, z in pairs(J.WORLD_ZONES) do
			if z.continent == c.key and z.city and showsState(stateOf(id)) then table.insert(m.covers, { z.at[1], z.at[2], size }) end
		end
		if showsState(CLOSED) then
			for _, n in ipairs(c.closed) do m:Cell(ART .. n.art, STATE[CLOSED].cell, 1, n.cell[1], n.cell[2], n.cell[3], n.cell[4], 0, n.cell[5], 0, n.cell[6]) end
		end
		local painted = c.key == "nor" or c.key == "out" -- the painted map names its zones
		for id, z in pairs(J.WORLD_ZONES) do
			local s = stateOf(id)
			if z.continent == c.key and showsState(s) then
				if z.cell then m:Cell(ART .. "z" .. id, STATE[s].cell, 1, z.cell[1], z.cell[2], z.cell[3], z.cell[4], 0, z.cell[5], 0, z.cell[6]) end
				if z.city then
					local b = m.cities:Get()
					b.zone = id
					b:SetSize(size, size)
					b:ClearAllPoints()
					b:SetPoint("CENTER", m, "TOPLEFT", (z.at[1] - m.map.x) * m.scale, -(z.at[2] - m.map.y) * m.scale)
					b.icon:SetTexCoord(iconCoords(CITY_ICON[id]))
					b.ring:SetVertexColor(unpack(STATE[s].cell))
				elseif not painted then
					m:Label(z.name, z.at[1], z.at[2], z.at[3], 9, state.page == "world" and 1.15 or 1.6)
				end
			end
		end
		if showsState(CLOSED) and not painted then
			for _, n in ipairs(c.closed) do if n.name then m:Label(n.name, n.at[1], n.at[2], n.at[3], 9, 1.3) end end
		end
		m.title:SetText(state.page == c.key and "Back to Azeroth" or c.name)
		m:Show()
	end

	-- The summary: what each World tab counts, for what the map shows. A click opens the tab.
	local strip = {}
	for i, r in ipairs(ROWS) do
		local b = CreateFrame("Button", nil, wide)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.text:SetPoint("TOP", b, "TOP", 0, -8)
		b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		b.count:SetPoint("TOP", b.text, "BOTTOM", 0, -3)
		b.bar = CreateFrame("StatusBar", nil, b)
		b.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		b.bar:SetStatusBarColor(0.1, 0.6, 0.1)
		b.bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 8, 5)
		b.bar:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -8, 5)
		b.bar:SetHeight(4)
		local track = b.bar:CreateTexture(nil, "BACKGROUND")
		track:SetAllPoints(b.bar)
		track:SetTexture(0.2, 0.165, 0.125, 1)
		if r.tab then
			local hl = b:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints(b)
			hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			hl:SetBlendMode("ADD")
			b:SetScript("OnClick", function () J.OpenSection(r.key == "books" and "library" or r.key) end)
			J.SetTooltip(b, "Open " .. r.tab, "ANCHOR_TOP")
		end
		strip[i] = b
	end

	local function setCount(b, v)
		b.count:SetText(v and (J.Number(v[1]) .. " / " .. J.Number(v[2])) or "...")
		local full = v and v[1] >= v[2]
		if full then b.count:SetTextColor(0.4, 1, 0.4) else b.count:SetTextColor(1, 1, 1) end
		b.bar:SetMinMaxValues(0, v and v[2] or 1)
		b.bar:SetValue(v and v[1] or 0)
	end

	local function renderWide(w, h)
		local high = h - STRIP
		setShown(headline, state.page == "world")
		for _, c in ipairs(J.WORLD_CONTINENTS) do maps[c.key]:Hide() end
		if state.page == "world" then
			-- Kalimdor and the Eastern Kingdoms at the sides, Northrend over Outland between them, each frame in its land's shape, as large as all four fit
			local west, east = CONTINENT.kal.land[3] + 12, CONTINENT.ek.land[3] + 16 -- map pixels
			local north, south = MAP_HEIGHT / MAP_WIDTH, 0.96
			-- the height at which the three columns are as wide as the page: tall = west and east at MAP_HEIGHT, and mid * (north + south) + 5
			local room = w - 8
			local tall = math.min(high - HEADLINE - 3, (room + 5 / (north + south)) / ((west + east) / MAP_HEIGHT + 1 / (north + south)))
			local s, mid = tall / MAP_HEIGHT, (tall - 5) / (north + south)
			west, east = west * s, east * s
			local left = (w - west - east - mid - 8) / 2
			local top = HEADLINE + (high - HEADLINE - 3 - tall) / 2
			drawContinent(maps.kal, left, top, west, tall, 24)
			drawContinent(maps.nor, left + west + 4, top, mid, mid * north, 24)
			drawContinent(maps.out, left + west + 4, top + mid * north + 5, mid, mid * south, 24)
			drawContinent(maps.ek, left + west + mid + 8, top, east, tall, 24)
			local world = state.data.world
			headline:SetText("Azeroth: " .. world.explored .. " of " .. world.total .. " zones explored")
		else
			drawContinent(maps[state.page], 0, 0, w, high - 3, 34)
		end
		local n = numbersOf(state.data, nil, state.page ~= "world" and state.page or nil)
		local part = w / #ROWS
		for i, r in ipairs(ROWS) do
			local b = strip[i]
			b:ClearAllPoints()
			b:SetPoint("BOTTOMLEFT", wide, "BOTTOMLEFT", (i - 1) * part, 0)
			b:SetSize(part, STRIP - 2)
			b.text:SetText((r.text:gsub(" explored$", ""):gsub(" killed$", ""):gsub(" loved$", ""):gsub(" read$", ""):gsub(" found$", ""):gsub("^Achievement places$", "Achievement")))
			setCount(b, n[r.key])
		end
	end

	-----------------------------------------
	-- a zone's page: the map, the text under it, and the panel at its right

	local near = CreateFrame("Frame", nil, stage)
	near:SetAllPoints(stage)
	near:Hide()
	local map = createCanvas(near)
	map:SetPoint("TOPLEFT", near, "TOPLEFT", 0, 0)

	local reader = J.CreateInset(near)
	reader:SetPoint("TOPLEFT", map, "BOTTOMLEFT", 0, -GAP)
	reader:SetPoint("BOTTOMLEFT", near, "BOTTOMLEFT", 0, 0)
	local title = reader:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", reader, "TOPLEFT", 12, -9)
	title:SetPoint("RIGHT", reader, "RIGHT", -110, 0)
	title:SetJustifyH("LEFT")
	local kind = reader:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	kind:SetPoint("TOPRIGHT", reader, "TOPRIGHT", -14, -12)
	kind:SetTextColor(0.7, 0.7, 0.7)
	local area = J.CreateScrollArea(reader)
	area:SetPoint("TOPLEFT", reader, "TOPLEFT", 12, -32)
	area:SetPoint("BOTTOMRIGHT", reader, "BOTTOMRIGHT", -28, 8)
	-- A fixed width, set before each text: a string sized by two anchors stops at a few lines.
	local text = area.content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("TOPLEFT", area.content, "TOPLEFT", 0, -2)
	text:SetJustifyH("LEFT")
	text:SetJustifyV("TOP")
	text:SetSpacing(2)
	local function setText(str)
		text:SetWidth(math.max(200, area:GetWidth() - 10))
		text:SetText(str)
		area:ScrollToTop()
		area:SetContentHeight(text:GetStringHeight() + 10)
	end

	local side = J.CreateInset(near)
	side:SetPoint("TOPRIGHT", near, "TOPRIGHT", 0, 0)
	side:SetPoint("BOTTOMRIGHT", near, "BOTTOMRIGHT", 0, 0)
	side:SetWidth(SIDE)
	local list = J.CreateScrollArea(side)
	list:SetPoint("TOPLEFT", side, "TOPLEFT", 8, -8)
	list:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -26, 8)
	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, list.content)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.name:SetJustifyH("LEFT")
		b.right = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.right:SetPoint("TOPRIGHT", b, "TOPRIGHT", -2, -4)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(12, 12)
		b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -3)
		b.bar = CreateFrame("StatusBar", nil, b)
		b.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		b.bar:SetStatusBarColor(0.1, 0.6, 0.1)
		b.bar:SetHeight(3)
		b.bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 2, 2)
		b.bar:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
		local track = b.bar:CreateTexture(nil, "BACKGROUND")
		track:SetAllPoints(b.bar)
		track:SetTexture(0.2, 0.165, 0.125, 1)
		b.chosen = b:CreateTexture(nil, "BACKGROUND")
		b.chosen:SetAllPoints(b)
		b.chosen:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
		b.chosen:SetBlendMode("ADD")
		b.chosen:SetVertexColor(1, 0.82, 0, 0.5)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b:SetScript("OnClick", function (self) if self.click then self.click() end end)
		b:SetScript("OnEnter", function (self)
			if self.area and map.lightPlace then map.lightPlace(self.area) end
			if not self.tip then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			self.tip(GameTooltip)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() map.glow:Hide() map.lit = nil end)
		return b
	end)

	-- The lore entry about a place, by its area.
	local function entryOf(place)
		for _, e in ipairs(state.entries or {}) do
			for _, a in ipairs(e.areas) do if a == place and e.kind == 1 then return e end end
		end
	end

	local function pinsShown(p) return J.FilterShown(KEY, PINS[p.kind].key) end
	local pins = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, map.top)
		b:SetSize(16, 16)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints(b)
		b:SetScript("OnEnter", function (self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.pin.name, 1, 0.82, 0)
			GameTooltip:AddLine(PINS[self.pin.kind].text, 1, 1, 1)
			if self.pin.kind == "Q" then
				if self.pin.left > 0 then GameTooltip:AddLine(self.pin.left .. " of " .. self.pin.total .. (self.pin.total == 1 and " quest" or " quests") .. " still to do", 0.8, 0.8, 0.8)
				else GameTooltip:AddLine("Every quest done", 0.4, 1, 0.4) end
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end)
	-- A place off the map's ground (a reef, a city under it): a round mark instead of a cell.
	local marks = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, map.top)
		b:SetSize(18, 18)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetTexture(ART .. "icons")
		b.icon:SetTexCoord(iconCoords(DOT))
		b.icon:SetAllPoints(b)
		b:SetScript("OnEnter", function (self) map.placeCard(self, self.area) end)
		b:SetScript("OnLeave", function (self) hideCard(self) end)
		b:SetScript("OnClick", function (self) state.pick = { area = self.area } render() end)
		return b
	end)

	-- The spot another page sent the player to (J.OpenExploreSpot): a ring with its name.
	local spotMark = CreateFrame("Frame", nil, map.top)
	spotMark:SetSize(40, 40)
	spotMark.ring = spotMark:CreateTexture(nil, "OVERLAY")
	spotMark.ring:SetTexture(ART .. "icons")
	spotMark.ring:SetTexCoord(iconCoords(RING))
	spotMark.ring:SetVertexColor(1, 0.25, 0.15)
	spotMark.ring:SetAllPoints(spotMark)
	spotMark.name = spotMark:CreateFontString(nil, "OVERLAY")
	spotMark.name:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
	spotMark.name:SetTextColor(1, 0.9, 0.5)
	spotMark.name:SetPoint("BOTTOM", spotMark, "TOP", 0, -2)
	spotMark:Hide()

	local function placeState(p) return p and p.found and EXPLORED or UNEXPLORED end
	map.placeCard = function (owner, place)
		local p = state.zone and state.zone.byArea[place]
		if not p then return end
		local lines = {}
		if not p.asked then table.insert(lines, "An extra place: the achievement doesn't ask for it.") end
		if p.found and not p.mine and state.data.view ~= "C" then table.insert(lines, "This character hasn't been here.") end
		table.insert(lines, p.found and "Click to read its lore." or "Its lore opens when you find it.")
		showCard(owner, p.name, nil, placeState(p), lines)
	end

	local function placeCell(zone, place)
		local q = J.WORLD_ZONES[zone].places[place]
		if q then return ART .. "p" .. zone, q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8] end
	end
	map.lightPlace = function (place)
		if type(state.page) == "number" and J.WORLD_ZONES[state.page].places[place] then map:Light(placeCell(state.page, place)) else map.glow:Hide() end
	end
	map.over = function (x, y)
		local z = J.WORLD_ZONES[state.page]
		local place = x and z and z.look and J.WorldCell(z.look, x, y)
		local p = place and state.zone and state.zone.byArea[place]
		if not p or not showsState(placeState(p)) then
			if map.lit then map.glow:Hide() end
			map.lit = nil
			hideCard(map)
			return
		end
		if map.lit ~= place then
			map.lit = place
			map.lightPlace(place)
		end
		map.placeCard(map, place)
	end
	map.click = function (x, y)
		local z = J.WORLD_ZONES[state.page]
		local place = z and z.look and J.WorldCell(z.look, x, y)
		if place and state.zone and state.zone.byArea[place] then
			state.pick = { area = place }
			render()
		end
	end

	local backButton = J.CreateButton(map.top, "", 130, 22)
	backButton:SetPoint("TOPLEFT", map, "TOPLEFT", 8, -8)
	backButton:SetScript("OnClick", function () open(J.WORLD_ZONES[state.page].continent) end)

	-- Over the map at the right: a button for each kind of pin that shows or hides it. The choices are the Filter menu's own.
	local pinButtons = {}
	for i, k in ipairs({ "F", "Q", "I" }) do -- from the right edge
		local info = PINS[k]
		local b = CreateFrame("Button", nil, map.top)
		b:SetSize(26, 26)
		b:SetPoint("TOPRIGHT", map, "TOPRIGHT", -8 - (i - 1) * 29, -8)
		b:SetFrameLevel(map.top:GetFrameLevel() + 5) -- over the pins
		b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
		b:SetBackdropColor(0.05, 0.04, 0.03, 0.85)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(18, 18)
		b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
		b.icon:SetTexture(info.icon)
		local function tip()
			GameTooltip:SetOwner(b, "ANCHOR_BOTTOMLEFT")
			GameTooltip:SetText(info.text .. "s", 1, 0.82, 0)
			GameTooltip:AddLine(J.FilterShown(KEY, info.key) and "Click to hide them on the map." or "Click to show them on the map.", 1, 1, 1)
			GameTooltip:Show()
		end
		b:SetScript("OnEnter", tip)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		b:SetScript("OnClick", function ()
			J.SetFilterShown(KEY, info.key, not J.FilterShown(KEY, info.key))
			tip()
		end)
		b.pinKind = k
		pinButtons[k] = b
	end
	local function drawPinButtons()
		for k, b in pairs(pinButtons) do
			local on = J.FilterShown(KEY, PINS[k].key)
			b.icon:SetDesaturated(not on)
			b.icon:SetAlpha(on and 1 or 0.35)
			if on then b:SetBackdropBorderColor(1, 0.82, 0, 1) else b:SetBackdropBorderColor(0.4, 0.4, 0.4, 1) end
		end
	end

	local function renderMap(w, h)
		drawPinButtons()
		local z = J.WORLD_ZONES[state.page]
		map.width, map.height = w, h
		map:Begin({ folder = z.map, tile = z.tile, x = 0, y = 0, w = MAP_WIDTH, overlays = z.overlays })
		backButton:SetText(CONTINENT[z.continent].name)
		pins:Reset()
		marks:Reset()
		local spot = state.spot
		setShown(spotMark, spot and spot.x and spot.y and true or false)
		if spotMark:IsShown() then
			spotMark:ClearAllPoints()
			spotMark:SetPoint("CENTER", map, "TOPLEFT", spot.x * MAP_WIDTH * map.scale, -spot.y * MAP_HEIGHT * map.scale)
			spotMark:SetFrameLevel(map.top:GetFrameLevel() + 6)
			spotMark.name:SetText(spot.name or "")
		end
		local found = state.zone
		if not found then return end
		for place in pairs(z.places) do
			local p = found.byArea[place]
			local s = placeState(p)
			if p and showsState(s) then
				local picked = state.pick and state.pick.area == place
				local path, x, y, cw, ch, u1, u2, v1, v2 = placeCell(state.page, place)
				map:Cell(path, picked and { 1, 0.95, 0.6 } or STATE[s].cell, s == UNEXPLORED and 0.85 or 1, x, y, cw, ch, u1, u2, v1, v2)
			end
		end
		for place, at in pairs(z.marks or {}) do
			local p = found.byArea[place]
			local s = placeState(p)
			if p and showsState(s) then
				local b = marks:Get()
				b.area = place
				b:ClearAllPoints()
				b:SetPoint("CENTER", map, "TOPLEFT", at[1] * map.scale, -at[2] * map.scale)
				b.icon:SetVertexColor(unpack(STATE[s].cell))
			end
		end
		for _, p in ipairs(found.pins) do
			if pinsShown(p) then
				local b = pins:Get()
				b.pin = p
				local kindInfo = PINS[p.kind]
				local finished = p.kind == "Q" and p.left == 0
				b.icon:SetTexture(kindInfo.icon)
				b.icon:SetDesaturated(finished)
				b:SetAlpha(finished and 0.6 or 1)
				b:ClearAllPoints()
				b:SetPoint("CENTER", map, "TOPLEFT", p.x * MAP_WIDTH * map.scale, -p.y * MAP_HEIGHT * map.scale)
				b:SetFrameLevel(map.top:GetFrameLevel() + (finished and 1 or p.kind == "Q" and 2 or 3))
			end
		end
	end

	local serial = 0
	local function renderText()
		serial = serial + 1
		local mine = serial
		local pick, entry, p = state.pick, nil, nil
		if pick and pick.area then
			p = state.zone and state.zone.byArea[pick.area]
			entry = entryOf(pick.area)
		elseif pick and pick.entry then
			for _, e in ipairs(state.entries or {}) do if e.id == pick.entry then entry = e end end
		else
			entry = state.entries and state.entries[1] and state.entries[1].kind == 0 and state.entries[1] or nil
		end
		title:SetText(p and p.name or entry and entry.title or J.WORLD_ZONES[state.page].name)
		kind:SetText(entry and entry.kind ~= 0 and (J.LORE_KINDS[entry.kind] or ""):gsub("^Places$", "Place") or p and "Place" or "The zone")
		if not state.entries or (pick and pick.area and not state.zone) then setText("Loading...") return end
		if not entry then
			setText(p and (p.found and "Nothing is written about this place." or "Not found yet. Go there to put it on your map.") or "Nothing is written about this zone.")
			return
		end
		if entry.state == LORE.UNKNOWN then
			if lockedEra(entry.era) then setText("|cffff5555This part of the world's story opens at progression stage " .. entry.era .. ".|r")
			else setText("|cff9d9d9dNot found yet.|r\n\n" .. (entry.hint or "Keep exploring") .. " to read about it.") end
			return
		end
		setText("Loading...")
		J.LoadLoreEntry(entry.id, function (full)
			if mine ~= serial then return end
			setText(full and full.text or "The text couldn't be loaded. Try again in a moment.")
			if full then J.LoreMarkRead(entry.id) end
		end)
	end

	local function renderSide()
		rows:Reset()
		local zone = state.page
		local info = state.data.world.zones[zone]
		local y, width = 0, math.max(150, list.content:GetWidth() - 2)
		local function row(high)
			local b = rows:Get()
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", list.content, "TOPLEFT", 0, -y)
			b:SetSize(width, high)
			b.click, b.tip, b.area = nil, nil, nil
			b.icon:Hide()
			b.bar:Hide()
			b.chosen:Hide()
			b.right:SetText("")
			b.name:ClearAllPoints()
			b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -3)
			b.name:SetWidth(width - 4)
			b.name:SetFontObject(GameFontHighlightSmall)
			b.name:SetTextColor(1, 1, 1)
			y = y + high
			return b
		end
		-- A name of more than one line makes its row higher, so the next row starts below it.
		local function fit(b)
			local more = math.ceil(b.name:GetStringHeight()) + 7 - b:GetHeight()
			if more > 0 then
				b:SetHeight(b:GetHeight() + more)
				y = y + more
			end
		end
		local function head(str, note)
			y = y + 6
			local b = row(19)
			b.name:SetFontObject(GameFontNormal)
			b.name:SetTextColor(1, 0.82, 0)
			b.name:SetText(str)
			b.right:SetText(note or "")
			b.right:SetTextColor(1, 1, 1)
			b:EnableMouse(false)
		end
		local s = STATE[info.state]
		local b = row(22)
		b.name:SetFontObject(GameFontNormalLarge)
		b.name:SetTextColor(1, 0.82, 0)
		b.name:SetText(J.WORLD_ZONES[zone].name)
		b:EnableMouse(false)
		b = row(16)
		b.name:SetText(kindOf(zone))
		b.name:SetTextColor(0.75, 0.75, 0.75)
		b:EnableMouse(false)
		b = row(17)
		b.name:SetText(s.text .. (info.who and state.data.view ~= "C" and (info.state == EXPLORED and " by " .. info.who or info.state == STARTED and ", furthest " .. info.who or "") or ""))
		b.name:SetTextColor(unpack(s.name))
		if s.mark then
			b.icon:SetTexture(s.mark)
			b.icon:SetVertexColor(1, 1, 1)
			b.icon:SetTexCoord(0, 1, 0, 1)
			b.icon:Show()
			b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 18, -3)
		end
		b:EnableMouse(info.together > info.best)
		if info.together > info.best then
			b.tip = function (tip) tip:SetText("Your characters have found " .. info.together .. " of " .. info.places .. " places between them. The zone turns green when one character has found them all.", 1, 1, 1, 1, true) end
		end

		head("Progress")
		local n = numbersOf(state.data, zone)
		for _, r in ipairs(ROWS) do
			local v = n[r.key]
			if v then
				b = row(22)
				b:EnableMouse(true)
				b.name:SetText(r.text)
				b.right:SetText(v[1] .. " / " .. v[2])
				if v[1] >= v[2] then b.right:SetTextColor(0.4, 1, 0.4) else b.right:SetTextColor(1, 1, 1) end
				b.bar:SetMinMaxValues(0, v[2])
				b.bar:SetValue(v[1])
				b.bar:Show()
				if r.tab then
					b.tip = function (tip) tip:SetText("Open " .. r.tab .. " on " .. J.WORLD_ZONES[zone].name, 1, 1, 1, 1, true) end
					b.click = function ()
						GameTooltip:Hide()
						if r.key == "quests" then J.OpenQuestHeading(zone)
						elseif r.key == "books" then J.OpenShelf(zone)
						else J.OpenBounty(r.key == "rares" and "R" or r.key == "critters" and "C" or "W", zone) end
					end
				elseif r.key == "points" then
					local id = info.achievement
					b.tip = function (tip) tip:SetText("The places that the game's own achievement asks for" .. (id > 0 and GetAchievementInfo and (": " .. (select(2, GetAchievementInfo(id)) or "")) or "") .. ".", 1, 1, 1, 1, true) end
				end
			end
		end

		-- The places, then the people and the history of the zone's lore.
		if state.zone then
			local found = 0
			for _, p in ipairs(state.zone.places) do if p.found then found = found + 1 end end
			head("Places", found .. " / " .. #state.zone.places)
			for _, p in ipairs(state.zone.places) do
				b = row(17)
				b:EnableMouse(true)
				b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 18, -3)
				b.name:SetWidth(width - 20)
				b.name:SetText(p.name)
				fit(b)
				if p.found then b.name:SetTextColor(1, 1, 1) else b.name:SetTextColor(0.55, 0.55, 0.55) end
				b.icon:SetTexture(ART .. "icons")
				b.icon:SetTexCoord(iconCoords(DOT))
				b.icon:SetVertexColor(unpack(STATE[placeState(p)].cell))
				b.icon:Show()
				setShown(b.chosen, state.pick ~= nil and state.pick.area == p.area)
				b.area = p.area
				b.click = function () state.pick = { area = p.area } render() end
			end
		end
		for k = 2, 3 do
			local known, total = 0, 0
			for _, e in ipairs(state.entries or {}) do
				if e.kind == k then
					total = total + 1
					if e.state ~= LORE.UNKNOWN then known = known + 1 end
				end
			end
			if total > 0 then head(J.LORE_KINDS[k], known .. " / " .. total) end
			for _, e in ipairs(state.entries or {}) do
				if e.kind == k then
					b = row(17)
					b:EnableMouse(true)
					b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -3)
					b.name:SetWidth(width - 40)
					b.name:SetText(e.title)
					fit(b)
					if e.state == LORE.UNKNOWN then b.name:SetTextColor(0.55, 0.55, 0.55) end
					b.right:SetText(J.LoreIsNew(e) and "|cff40ff40New|r" or "")
					setShown(b.chosen, state.pick ~= nil and state.pick.entry == e.id)
					b.click = function () state.pick = { entry = e.id } render() end
				end
			end
		end
		list:SetContentHeight(y + 6)
	end

	-----------------------------------------
	-- the sidebar

	local function buildTree()
		local world = state.data.world
		local top = { id = "world", name = "Azeroth", icon = "Interface\\Icons\\INV_Misc_Map02", done = 0, total = 0, tip = "Places explored, by the character who has explored the most of each zone" }
		local tree = { top }
		for _, c in ipairs({ CONTINENT.ek, CONTINENT.kal, CONTINENT.out, CONTINENT.nor }) do
			local row = { id = c.key, name = c.name, icon = J.NameIcon(c.name), done = 0, total = 0, tip = "Places explored", children = {} }
			for id, z in pairs(J.WORLD_ZONES) do
				local info = world.zones[id]
				if z.continent == c.key and info then
					row.done, row.total = row.done + info.best, row.total + info.places
					if showsState(info.state) or id == state.page then
						local color = STATE[info.state].name
						table.insert(row.children, { id = id, name = z.name, icon = J.NameIcon(z.name), done = info.best, total = info.places, locked = lockedEra(info.era), color = { r = color[1], g = color[2], b = color[3] }, tip = function (tip)
							tip:AddLine(STATE[info.state].text, color[1], color[2], color[3])
							tip:AddLine(kindOf(id), 0.8, 0.8, 0.8)
							if lockedEra(info.era) then tip:AddLine("Opens at progression stage " .. info.era, 1, 0.33, 0.33) end
						end })
					end
				end
			end
			table.sort(row.children, function (a, b) return a.name < b.name end)
			top.done, top.total = top.done + row.done, top.total + row.total
			table.insert(tree, row)
		end
		return tree
	end

	render = function (reveal)
		if not state.data.world then return end
		report(state.data.world)
		rail:Set(buildTree(), state.page, reveal)
		local w, h = stage:GetWidth() or 0, stage:GetHeight() or 0
		if w < 100 or h < 100 then w, h = 744, 530 end -- not laid out yet
		local zone = type(state.page) == "number"
		setShown(near, zone)
		setShown(wide, not zone)
		if zone then
			local mw = w - SIDE - GAP
			reader:SetWidth(mw)
			renderMap(mw, math.floor(mw * MAP_HEIGHT / MAP_WIDTH))
			renderText()
			renderSide()
		else
			renderWide(w, h)
		end
	end

	-----------------------------------------
	-- loading

	local function problem(str)
		body:Hide()
		status:SetText(str)
		status:Show()
	end

	-- What of the other tabs has come is drawn at once: the map first, then its numbers.
	local function redraw() if panel:IsVisible() then J.Debounce("tofu-explore-draw", 0.05, function () if panel:IsVisible() then render() end end) end end

	load = function ()
		local wrong = J.ServerStatus()
		if wrong then problem(wrong) return end
		if not state.data.world then problem("Unrolling the map...") end
		local view = J.ViewFor(KEY)
		local function now() return view == J.ViewFor(KEY) end
		loadWorld(view, function (world, err)
			if not now() then return end
			if not world then
				if not state.data.world then problem("The map couldn't be loaded. Open the tab again to retry.") end
				return
			end
			status:Hide()
			body:Show()
			local first = state.data.world == nil
			if state.data.view ~= view then state.data, state.zone, state.entries = { view = view }, nil, nil end
			local data = state.data
			data.world = world
			local target = J.exploreTarget
			J.exploreTarget = nil
			if target and world.zones[target.zone] then
				state.page, state.pick, state.zone, state.entries = target.zone, target.entry and { entry = target.entry } or nil, nil, nil
				-- a spot another page wants to show, and its subzone, when the map has it
				state.spot = target.spot
				local area = target.spot and target.spot.area
				if area and J.WORLD_ZONES[target.zone] and (J.WORLD_ZONES[target.zone].places[area] or (J.WORLD_ZONES[target.zone].marks or {})[area]) then state.pick = { area = area } end
				db.page = state.page
			end
			if state.page ~= "world" and not CONTINENT[state.page] and not (J.WORLD_ZONES[state.page] and world.zones[state.page]) then state.page = "world" end
			render(first or target ~= nil)

			local page = state.page
			if type(page) == "number" then
				loadZone(page, view, function (zone)
					if zone and now() and state.page == page then state.zone = zone redraw() end
				end)
				J.LoadLoreZone(page, function (entries)
					if not now() or state.page ~= page then return end
					state.entries = entries or {}
					-- an entry about a place opens as that place
					local pick = state.pick
					if pick and pick.entry then
						for _, e in ipairs(state.entries) do if e.id == pick.entry and e.kind == 1 and e.areas[1] then state.pick = { area = e.areas[1] } end end
					end
					redraw()
				end, view)
			end
			local function got(key) return function (value) if value and now() and state.data == data then data[key] = value redraw() end end end
			J.LoadQuestHeadings(got("quests"), false, view, "Z")
			J.LoadBounty(view, got("bounty"))
			J.LoadLoreZones(got("lore"), view)
			J.LoadShelves(function (all) if all then J.LoadBooksRead(view, got("books")) end end)
		end)
	end

	local function shown() return panel:IsVisible() end
	-- What was found just now isn't in an answer from before it.
	local function again()
		for view in pairs(worldsAt) do worldsAt[view] = 0 end
		if shown() then J.Debounce("tofu-explore", 1.0, function () if shown() then load() end end) end
	end
	J.On("LORE_FOUND", again)
	J.On("BOOK_FOUND", again)
	J.On("EXPLORE_TARGET", function () if shown() then load() end end)
	J.On("READY", function () if shown() then load() end end)
	J.On("MASTER_VIEW", function () if shown() then hideCard() load() end end)
	J.On("FILTER_CHANGED", function (scope) if scope == KEY and shown() then hideCard() render() end end)
	panel:SetScript("OnHide", function () hideCard() end)
	-- a place found while the page is open
	local events = CreateFrame("Frame", nil, panel)
	events:RegisterEvent("UI_INFO_MESSAGE")
	events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	events:SetScript("OnEvent", again)

	-- The Back button.
	J.RegisterPlace(KEY, {
		get = function () return { page = state.page, pick = state.pick, name = type(state.page) == "number" and J.WORLD_ZONES[state.page] and J.WORLD_ZONES[state.page].name or nil } end,
		set = function (p)
			if state.page == p.page and state.pick == p.pick then return end
			if state.data.world then open(p.page, p.pick) else state.page, state.pick, db.page = p.page, p.pick, p.page end
		end,
	})

	panel.Load = load
	-- for tools/addon_smoke_test.lua
	panel.Explore = { state = state, maps = maps, map = map, strip = strip, rows = rows, open = open, pins = pins, marks = marks, card = function () return card end, title = title, text = text }
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Map02",
	build = build,
	onShow = function (panel) if panel.Load then panel.Load() end end,
})
