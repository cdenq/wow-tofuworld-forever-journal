-- Tofu Worldview fork: the PvP top tab's World Objectives sub-tab (key pvpworld; layout from Chris's draft, 2026-12-21). Shared code: TofuPvp.lua. Server: PVP (Gurubashi Arena, world PvP zones, Wintergrasp, currencies), PVPA (objectives, and the achievement boxes GURU, GH, and WG), PVPM (tokens), PVPY world (Sync). Docs: claude/cj/pvp.md, World Objectives.
--
-- Views (the master view): Account, Horde, and Alliance; Character shows the player's own faction. The account view gives each objective a column per faction and counts it once for each.
-- Two columns of cards, one per zone, each over that zone's world map: its tokens, who holds it, what holding it gives, its objectives with the first date and who, and its achievements. An objective is done once one of a faction's characters stood at the capture point when it turned (core patch 0010) or turned Silithyst in.
-- Wintergrasp's card is last and leaves once Battlegrounds has one (Chris, 2026-12-21).

local J = Journal
local P = J.Pvp

J.RegisterViews("pvpworld", { E = true, H = true, A = true })

-- What holding each zone gives (3.3.5a, from recall), by the server's zone key.
local GIVES = {
	GURU = "Short John Mithril brings a chest every 3 hours. First to open it takes it; it can hold the Arena Master trinket.",
	HP = "Holding all three towers gives a damage buff in the zone and its dungeons.",
	ZM = "Holding both beacons lets your faction take the graveyard at Twin Spire Ruins, with a damage buff in the zone and its dungeons.",
	TF = "Holding all five towers gives a buff in the zone and its dungeons, and Spirit Shards from Auchindoun's bosses.",
	NA = "Holding Halaa opens its vendors and its bombing-run wyverns.",
	EP = "Each tower held adds to a damage buff and gives a reward of its own.",
	SI = "Turning in Silithyst at your faction's camp gives honor, reputation, and a damage buff.",
	GH = "Holding Venture Bay gives a buff in the zone. Its quests pay Venture Coins.",
	WG = "Holding Wintergrasp opens the Vault of Archavon and the fortress vendors.",
}

-- The achievement box of each card that has one (server box keys), and what the objective count is called where it isn't "Captured".
local BOX = { GURU = "GURU", GH = "GH", WG = "WG" }
local BOX_LABEL = { GH = "Venture Bay achievements" }
local COUNTED = { SI = "Turned in" }

-- Tokens only one faction earns; the other faction's view leaves them out.
local TOKEN_FACTION = { [24579] = "A", [24581] = "H" }

-- Each card's background: the zone's world map as the client draws it fully explored. map: its folder in Interface\WorldMap; x, y: the map pixel (of 1002 x 668) the card centers on, the middle of the zone's objectives; w: how many map pixels fit across the card; overlays: { texture, width, height, x, y } of the explored areas that can show there. Names and numbers read in WorldMapArea.dbc and WorldMapOverlay.dbc (build 12340), positions from the core's OutdoorPvP scripts.
local MAPS = {
	GURU = { map = "Stranglethorn", x = 306, y = 320, w = 520, overlays = { { "JAGUEROISLE", 125, 120, 314, 493 }, { "WILDSHORE", 165, 190, 229, 422 }, { "BOOTYBAY", 145, 128, 203, 433 }, { "NEKMANIWELLSPRING", 90, 115, 211, 359 }, { "MISTVALEVALLEY", 125, 125, 280, 368 }, { "BLOODSAILCOMPOUND", 165, 175, 194, 284 }, { "RUINSOFABORAZ", 95, 95, 350, 335 }, { "RUINSOFJUBUWAL", 110, 110, 306, 301 }, { "CRYSTALVEINMINE", 120, 120, 345, 276 }, { "ZIATAJAIRUINS", 128, 125, 364, 231 }, { "THEARENA", 200, 185, 235, 189 }, { "RUINSOFZULMAMWE", 170, 125, 394, 212 }, { "BALIAMAHRUINS", 110, 140, 371, 129 }, { "MIZJAHRUINS", 105, 110, 311, 131 }, { "GROMGOLBASECAMP", 110, 105, 260, 132 }, { "MOSHOGGOGREMOUND", 128, 175, 432, 94 }, { "VENTURECOBASECAMP", 105, 125, 387, 64 }, { "LAKENAZFERITI", 128, 125, 331, 59 }, { "KALAIRUINS", 95, 95, 299, 88 }, { "BALALRUINS", 90, 80, 241, 92 }, { "THEVILEREEF", 190, 175, 152, 90 }, { "ZUULDAIARUINS", 115, 115, 156, 42 }, { "RUINSOFZULKUNDA", 125, 140, 196, 3 }, { "NESINGWARYSEXPEDITION", 140, 110, 269, 26 }, { "REBELCAMP", 170, 90, 284, 0 }, { "KURZENSCOMPOUND", 155, 150, 388, 0 }, { "ZULGURUB", 245, 220, 483, 8 } } },
	HP = { map = "Hellfire", x = 387, y = 348, w = 560, overlays = { { "ExpeditionArmory", 512, 255, 261, 413 }, { "FalconWatch", 512, 342, 183, 326 }, { "HellfireCitadel", 256, 458, 338, 210 }, { "HonorHold", 256, 256, 469, 298 }, { "MagharPost", 256, 256, 206, 110 }, { "PoolsofAggonar", 256, 512, 326, 45 }, { "RuinsofShanaar", 256, 378, 25, 290 }, { "TempleofTelhamat", 512, 512, 38, 152 }, { "TheLegionFront", 256, 512, 579, 128 }, { "Thrallmar", 256, 256, 467, 154 }, { "ThroneofKiljaeden", 512, 256, 477, 6 }, { "ZethGor", 422, 238, 580, 430 }, { "DenofHaalesh", 256, 256, 182, 412 }, { "FallenSkyRidge", 256, 256, 34, 142 }, { "ForgeCampRage", 512, 512, 478, 25 }, { "VoidRidge", 256, 256, 705, 368 }, { "WarpFields", 256, 260, 308, 408 } } },
	ZM = { map = "Zangarmarsh", x = 475, y = 322, w = 640, overlays = { { "AngoroshGrounds", 256, 256, 88, 50 }, { "CenarionRefuge", 308, 256, 694, 321 }, { "FeralfenVillage", 512, 336, 314, 332 }, { "TheHewnBog", 256, 512, 219, 51 }, { "MarshlightLake", 256, 256, 81, 152 }, { "QuaggRidge", 256, 343, 141, 325 }, { "Telredor", 256, 512, 569, 112 }, { "TheDeadMire", 286, 512, 716, 128 }, { "TheLagoon", 256, 256, 512, 303 }, { "TwinspireRuins", 256, 256, 342, 249 }, { "UmbrafenVillage", 256, 207, 720, 461 }, { "Sporeggar", 512, 256, 20, 202 }, { "AngoroshStronghold", 256, 128, 124, 0 }, { "CoilfangReservoir", 256, 512, 462, 90 }, { "OreborHarborage", 256, 512, 329, 25 }, { "TheSpawningGlen", 256, 256, 31, 339 }, { "ZabraJin", 256, 256, 175, 232 }, { "BloodscaleEnclave", 256, 256, 596, 412 } } },
	TF = { map = "TerokkarForest", x = 424, y = 431, w = 600, overlays = { { "AllerianStronghold", 256, 256, 480, 277 }, { "BleedingHollowClanRuins", 256, 367, 103, 301 }, { "CenarionThicket", 256, 256, 314, 0 }, { "FirewingPoint", 385, 512, 617, 149 }, { "GrangolvarVilliage", 512, 256, 143, 171 }, { "SkethylMountains", 512, 320, 449, 348 }, { "StonebreakerHold", 256, 256, 397, 165 }, { "Tuurem", 256, 512, 455, 34 }, { "ShattrathCity", 512, 512, 104, 4 }, { "RaastokGlade", 256, 256, 505, 154 }, { "TheBarrierHills", 256, 256, 116, 4 }, { "RazorthornShelf", 256, 256, 478, 19 }, { "BonechewerRuins", 256, 256, 521, 275 }, { "AuchenaiGrounds", 256, 234, 247, 434 }, { "CarrionHill", 256, 256, 377, 272 }, { "RefugeCaravan", 128, 256, 316, 268 }, { "RingofObservance", 256, 256, 310, 345 }, { "SethekkTomb", 256, 256, 245, 289 }, { "SmolderingCaravan", 256, 208, 321, 460 }, { "VeilRhaze", 256, 256, 222, 362 }, { "WrithingMound", 256, 256, 417, 327 } } },
	NA = { map = "Nagrand", x = 426, y = 293, w = 560, overlays = { { "ForgeCampFear", 512, 420, 36, 248 }, { "Garadar", 256, 256, 431, 143 }, { "Halaa", 256, 256, 335, 193 }, { "KilsorrowFortress", 256, 241, 558, 427 }, { "LaughingSkullRuins", 256, 256, 351, 52 }, { "OshuGun", 512, 334, 168, 334 }, { "SunspringPost", 256, 256, 219, 199 }, { "Telaar", 256, 256, 387, 390 }, { "RingofTrials", 256, 256, 533, 267 }, { "ThroneoftheElements", 256, 256, 504, 53 }, { "WarmaulHill", 256, 256, 157, 32 }, { "BurningBladeRUins", 256, 334, 660, 334 }, { "ClanWatch", 256, 256, 532, 363 }, { "ForgeCampHate", 256, 256, 162, 154 }, { "SouthwindCleft", 256, 256, 391, 258 }, { "TwilightRidge", 256, 512, 10, 107 }, { "WindyreedPass", 256, 256, 598, 79 }, { "WindyreedVillage", 256, 256, 666, 233 }, { "ZangarRidge", 256, 256, 277, 54 } } },
	EP = { map = "EasternPlaguelands", x = 422, y = 263, w = 800, overlays = { { "STRATHOLME", 256, 243, 164, 0 }, { "PLAGUEWOOD", 384, 288, 139, 61 }, { "TERRORDALE", 256, 256, 49, 76 }, { "QUELLITHIENLODGE", 256, 256, 392, 14 }, { "NORTHPASSTOWER", 256, 256, 427, 87 }, { "ZULMASHAR", 256, 256, 584, 8 }, { "NORTHDALE", 256, 256, 590, 106 }, { "BLACKWOODLAKE", 256, 256, 412, 177 }, { "EASTWALLTOWER", 256, 256, 562, 219 }, { "THENOXIOUSGLADE", 256, 256, 692, 144 }, { "TheInfectisScar", 256, 256, 379, 323 }, { "LIGHTSHOPECHAPEL", 256, 256, 656, 277 }, { "TYRSHAND", 256, 197, 687, 449 }, { "LAKEMERELDAR", 256, 205, 474, 412 }, { "CORINSCROSSING", 256, 256, 471, 345 }, { "PestilentScar", 256, 288, 590, 269 }, { "DARROWSHIRE", 256, 179, 279, 467 }, { "THEFUNGALVALE", 256, 256, 241, 239 }, { "CROWNGUARDTOWER", 256, 256, 261, 379 }, { "THEUNDERCROFT", 256, 191, 142, 455 }, { "THEMARRISSTEAD", 256, 256, 126, 338 }, { "THONDRORILRIVER", 256, 384, 0, 209 }, { "ScarletEnclave", 284, 450, 718, 218 } } },
	SI = { map = "Silithus", x = 501, y = 334, w = 800, overlays = { { "THECRYSTALVALE", 320, 289, 104, 24 }, { "HIVEASHI", 512, 320, 265, 12 }, { "SOUTHWINDVILLAGE", 384, 384, 500, 65 }, { "TWILIGHTBASECAMP", 320, 256, 344, 197 }, { "HIVEZORA", 384, 512, 97, 144 }, { "HIVEREGAL", 512, 384, 245, 285 }, { "THESCARABWALL", 288, 256, 116, 413 } } },
	GH = { map = "GrizzlyHills", x = 146, y = 579, w = 560, overlays = { { "ConquestHold", 332, 294, 17, 307 }, { "DrakTheronKeep", 382, 285, 0, 46 }, { "DunArgol", 455, 400, 547, 257 }, { "GraniteSprings", 356, 224, 7, 207 }, { "GrizzleMaw", 294, 227, 358, 187 }, { "RageFangShrine", 475, 362, 312, 294 }, { "ThorModan", 329, 246, 509, 0 }, { "VentureBay", 274, 207, 18, 461 }, { "Voldrune", 283, 247, 176, 421 }, { "AmberpineLodge", 278, 290, 217, 244 }, { "BlueSkyLoggingGrounds", 249, 235, 232, 129 }, { "CampOneqwah", 324, 265, 548, 137 }, { "UrsocsDen", 328, 260, 331, 32 } } },
	WG = { map = "LakeWintergrasp", x = 501, y = 334, w = 900, overlays = {} },
}
local MAP_WIDTH, MAP_HEIGHT, TILE = 1002, 668, 256
local MAP_SHADE = 0.38   -- brightness: dark enough for the text on it

local GAP = 18
local BAR_HEIGHT = 18
local DONE, HALF, OPEN = "40ff40", "ffd200", "b8b0a0"

-- The smallest texture file side that holds this many pixels (WorldMapFrame.lua: 16 doubled until it fits).
local function fileSide(pixels)
	local side = 16
	while side < pixels do side = side * 2 end
	return side
end

local function build(panel)
	local pg = P.Page(panel)
	local data, ach, marks, loading = nil, nil, nil, false
	local render

	-- E, H, or A
	local function view() return P.BoxView("pvpworld") end
	local function factions() return view() == "E" and { "H", "A" } or { view() } end

	-----------------------------------------
	-- the map behind a card

	local maps = J.CreatePool(function ()
		local f = CreateFrame("Frame", nil, pg.area.content)
		f.pieces = J.CreatePool(function () return f:CreateTexture(nil, "BACKGROUND") end)
		f.glow = f:CreateTexture(nil, "OVERLAY")
		f.glow:SetAllPoints(f)
		f.glow:SetTexture(0.1, 0.6, 0.1, 0.25)
		return f
	end)

	-- Draws the part of the zone's map that fits the card. Frames can't clip in 3.3.5a, so every piece is cut with its texture coordinates.
	local function mapBehind(card, key, w, h, complete)
		local m = MAPS[key]
		if not m then return end
		local f = maps:Get()
		-- between the card (scroll child + 1) and the text (+ 4)
		f:SetFrameLevel(pg.area.content:GetFrameLevel() + 2)
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", card, "TOPLEFT", 4, -4)
		f:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -4, 4)
		w, h = w - 8, h - 8
		local cw = m.w
		local ch = cw * h / w
		if ch > MAP_HEIGHT then cw, ch = cw * MAP_HEIGHT / ch, MAP_HEIGHT end
		local cx = math.max(0, math.min(MAP_WIDTH - cw, m.x - cw / 2))
		local cy = math.max(0, math.min(MAP_HEIGHT - ch, m.y - ch / 2))
		local scale = w / cw
		f.pieces:Reset()
		-- a piece at px, py of the map showing pw x ph pixels of a file fw x fh
		local function piece(layer, path, px, py, pw, ph, fw, fh)
			local x1, y1 = math.max(px, cx), math.max(py, cy)
			local x2, y2 = math.min(px + pw, cx + cw), math.min(py + ph, cy + ch)
			if x2 <= x1 or y2 <= y1 then return end
			local t = f.pieces:Get()
			t:SetDrawLayer(layer)
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", f, "TOPLEFT", (x1 - cx) * scale, -(y1 - cy) * scale)
			t:SetSize((x2 - x1) * scale, (y2 - y1) * scale)
			t:SetTexture(path)
			t:SetTexCoord((x1 - px) / fw, (x2 - px) / fw, (y1 - py) / fh, (y2 - py) / fh)
			t:SetVertexColor(MAP_SHADE, MAP_SHADE, MAP_SHADE)
		end
		local folder = "Interface\\WorldMap\\" .. m.map .. "\\"
		for i = 0, 11 do
			local px, py = (i % 4) * TILE, math.floor(i / 4) * TILE
			piece("BACKGROUND", folder .. m.map .. (i + 1), px, py, math.min(TILE, MAP_WIDTH - px), math.min(TILE, MAP_HEIGHT - py), TILE, TILE)
		end
		for _, o in ipairs(m.overlays) do
			local wide, tall = math.ceil(o[2] / TILE), math.ceil(o[3] / TILE)
			for row = 0, tall - 1 do
				for col = 0, wide - 1 do
					local pw, ph = math.min(TILE, o[2] - col * TILE), math.min(TILE, o[3] - row * TILE)
					piece("BORDER", folder .. o[1] .. (row * wide + col + 1), o[4] + col * TILE, o[5] + row * TILE, pw, ph, fileSide(pw), fileSide(ph))
				end
			end
		end
		J.SetShown(f.glow, complete)
	end

	-----------------------------------------
	-- the pieces of a card

	-- The objective count and its bar, with the look of the bar in core's achievement box.
	local counts = J.CreatePool(function ()
		local f = CreateFrame("Frame", nil, pg.content)
		f:SetHeight(BAR_HEIGHT)
		f:EnableMouse(true)
		f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.text:SetPoint("LEFT", f, "LEFT", 0, 0)
		local bar = CreateFrame("StatusBar", nil, f)
		bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		bar:SetHeight(12)
		bar:SetPoint("LEFT", f.text, "RIGHT", 8, 0)
		bar:SetPoint("RIGHT", f, "RIGHT", -2, 0)
		bar.edge = bar:CreateTexture(nil, "BACKGROUND")
		bar.edge:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 1)
		bar.edge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
		bar.edge:SetTexture(0.5, 0.45, 0.35, 1)
		bar.bg = bar:CreateTexture(nil, "BORDER")
		bar.bg:SetAllPoints(bar)
		bar.bg:SetTexture(0.06, 0.05, 0.04, 1)
		bar:EnableMouse(false)
		f.bar = bar
		return f
	end)

	local function countBar(label, done, total, x, w, tip)
		local f = counts:Get()
		f:SetFrameLevel(pg.content:GetFrameLevel() + 1)
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", pg.content, "TOPLEFT", x, pg.y)
		f:SetWidth(w)
		local full = total > 0 and done >= total
		f.text:SetText(string.format("|cff%s%s %d / %d|r", full and DONE or "d8c8a0", label, done, total))
		f.bar:SetMinMaxValues(0, math.max(1, total))
		f.bar:SetValue(done)
		if full then f.bar:SetStatusBarColor(0.25, 1, 0.25) else f.bar:SetStatusBarColor(0.9, 0.7, 0.1) end
		J.SetTooltip(f, tip)
		pg.y = pg.y - BAR_HEIGHT - 2
	end

	-- A token's text: the shared chip on a faction view; on the account view both factions' totals, Horde first.
	local function tokenText(c)
		local short = c.name:gsub("^Wintergrasp ", ""):gsub("^Halaa ", "")
		if view() ~= "E" then return P.MarkText(c.item, c.name, marks[view()] and marks[view()][c.item], short) end
		local icon = GetItemIcon and GetItemIcon(c.item)
		local parts = {}
		for _, f in ipairs(factions()) do
			if not TOKEN_FACTION[c.item] or TOKEN_FACTION[c.item] == f then
				local m = marks[f] and marks[f][c.item]
				table.insert(parts, "|cff" .. P.COLOR[f] .. J.Number(m and m.total or 0) .. "|r")
			end
		end
		return (icon and ("|T" .. icon .. ":14:14|t ") or "") .. "|cffd8c8a0" .. short .. "|r " .. table.concat(parts, " | ")
	end

	local function tokens(key, x, w)
		local cx, any = x, false
		for _, c in ipairs(data.currencies) do
			local only = TOKEN_FACTION[c.item]
			if c.group == key and (view() == "E" or not only or only == view()) then
				local l = pg:Link(tokenText(c), nil, P.OpenCurrency, P.MarkTip(c.name), { cx, pg.y, w })
				local tw = l.text:GetStringWidth() + 14
				-- the next line when it doesn't fit beside the one before
				if cx > x and cx + tw > x + w then
					pg.y = pg.y - 18
					cx = x
					l:ClearAllPoints()
					l:SetPoint("TOPLEFT", pg.content, "TOPLEFT", cx, pg.y)
				end
				cx, any = cx + tw, true
			end
		end
		if any then pg.y = pg.y - 18 end
	end

	-- A zone's objectives with each faction's record: { { name, H = o, A = o }, ... }. Silithyst is one row, although each faction has its own camp.
	local function objectivesOf(key)
		local rows, byId = {}, {}
		for _, f in ipairs(factions()) do
			local boxes = ach[f]
			for _, o in ipairs(boxes and boxes.objectives and boxes.objectives[key] or {}) do
				local id = key == "SI" and "SI" or o.id
				if not byId[id] then
					byId[id] = { name = o.name }
					table.insert(rows, byId[id])
				end
				byId[id][f] = o
			end
		end
		return rows
	end

	local function tracked()
		for _, f in ipairs(factions()) do
			if ach[f] and ach[f].objectivesTracked then return true end
		end
		return false
	end

	-- The count, its bar, and a line per objective with the first date and who for each faction shown. Returns done and total.
	local function objectiveRows(key, x, w)
		local rows, shown = objectivesOf(key), factions()
		if key ~= "SI" and #rows > 0 and not tracked() then
			pg:Line("|cff9d9d9dCaptures aren't tracked on this server.|r", GameFontHighlightSmall, x, nil, nil, nil, w)
			return 0, 0
		end
		if #rows == 0 then return 0, 0 end
		local done, total = 0, 0
		for _, r in ipairs(rows) do
			for _, f in ipairs(shown) do
				if r[f] then
					total = total + 1
					if r[f].done then done = done + 1 end
				end
			end
		end
		countBar(COUNTED[key] or "Captured", done, total, x, w, function (tip)
			tip:AddLine(COUNTED[key] or "Captured")
			tip:AddLine(key == "SI" and "Silithyst turned in at your faction's camp." or "Points your characters stood at when they turned to your faction.", 1, 1, 1, true)
			if #shown == 2 then tip:AddLine("Each one counts once for the Horde and once for the Alliance.", 1, 1, 1, true) end
			tip:AddLine("Counted from the day the Journal began to track it.", 0.6, 0.6, 0.6, true)
		end)
		local first = math.floor(w * 0.36)
		local cw = math.floor((w - first) / #shown)
		if #shown == 2 then
			for i, f in ipairs(shown) do pg:Cell(P.FactionText(f), x + first + (i - 1) * cw, pg.y, cw - 6, GameFontHighlightSmall) end
			pg.y = pg.y - 14
		end
		for _, r in ipairs(rows) do
			local n, h = 0, 0
			for i, f in ipairs(shown) do
				local o = r[f]
				local text = "|cff" .. OPEN .. "Not yet|r"
				if o and o.done then
					n = n + 1
					local when = P.Date(o.date)
					text = "|cff" .. DONE .. (when and when .. " " or "") .. o.by .. "|r"
				end
				h = math.max(h, (pg:Cell(text, x + first + (i - 1) * cw, pg.y, cw - 6, GameFontHighlightSmall)))
			end
			local color = n == #shown and DONE or n > 0 and HALF or "e8e0d0"
			h = math.max(h, (pg:Cell("|cff" .. color .. r.name .. "|r", x, pg.y, first - 6, GameFontHighlightSmall)))
			pg.y = pg.y - h - 3
		end
		pg.y = pg.y - 2
		return done, total
	end

	-----------------------------------------
	-- who holds it

	local function gurubashiState(x, w)
		local g = data.gurubashi
		if g.chests > 0 then
			pg:Line("A chest is waiting in the arena.", GameFontHighlight, x, 0.4, 1, 0.4, w)
		elseif g.running then
			pg:Line("Short John Mithril is on his way with the chest.", GameFontHighlight, x, 1, 0.82, 0, w)
		else
			pg:Line("No chest right now. Next run in " .. J.Duration(g.seconds) .. ".", GameFontHighlight, x, 0.95, 0.95, 0.95, w)
		end
	end

	local function wintergraspState(x, w)
		local wg = data.wg
		pg:Line("Held by " .. P.FactionText(wg.defender) .. (wg.war and (". The battle is on: " .. J.Duration(wg.seconds) .. " left.") or (". Next battle in " .. J.Duration(wg.seconds) .. ".")), GameFontHighlight, x, nil, nil, nil, w)
		-- the character's own faction, whatever the view: it is who can enter
		local text = "|cffff5555Vault of Archavon: closed to your faction until it takes Wintergrasp.|r"
		if wg.war then
			text = "|cffff8040Vault of Archavon: closed while the battle is on.|r"
		elseif wg.defender == P.Own() then
			text = "|cff40ff40Vault of Archavon: open to your faction.|r"
		end
		pg:Line(text, GameFontHighlightSmall, x, nil, nil, nil, w)
	end

	-- The zone's own world state lines, which the client has only inside the zone.
	local function zoneState(name, x, w)
		if not GetRealZoneText or GetRealZoneText() ~= name or not GetNumWorldStateUI then
			pg:Line("Visit the zone to see who holds it.", GameFontHighlightSmall, x, 0.8, 0.8, 0.8, w)
			return
		end
		local any = false
		local okn, count = pcall(GetNumWorldStateUI)
		for i = 1, (okn and count) or 0 do
			local ok, _, state, text = pcall(GetWorldStateUIInfo, i)
			if ok and state and state > 0 and text and text ~= "" then
				pg:Line(text, GameFontHighlight, x, nil, nil, nil, w)
				any = true
			end
		end
		if not any then pg:Line("No objective is being fought over right now.", GameFontHighlightSmall, x, 0.8, 0.8, 0.8, w) end
	end

	-----------------------------------------
	-- the page

	-- One card's content at x, w wide; c = { key, name, loaded, locked, era, state }. Returns whether everything on it is done.
	local function zoneCard(c, x, w)
		local h = pg:Cell(c.name, x, pg.y, w, GameFontNormalLarge, 1, 0.82, 0)
		pg.y = pg.y - h - 4
		tokens(c.key, x, w)
		if c.loaded then c.state(x, w) else pg:Line("Off on this server.", GameFontHighlightSmall, x, 0.8, 0.8, 0.8, w) end
		if c.locked then pg:Line(P.LockText(c.era), GameFontHighlightSmall, x, nil, nil, nil, w) end
		pg:Line(GIVES[c.key] or "", GameFontHighlightSmall, x, 0.92, 0.88, 0.78, w)
		pg.y = pg.y - 2
		local done, total = objectiveRows(c.key, x, w)
		if BOX[c.key] then
			local box = pg:AchBox("pvpworld-" .. c.key, BOX_LABEL[c.key] or "Achievements", ach.entries(BOX[c.key]), ach.view, x, render, w)
			local d, t = box:GetCounts()
			done, total = done + d, total + t
		end
		return total > 0 and done >= total
	end

	local function draw()
		maps:Reset()
		counts:Reset()
		local cards = {}
		local g, wg = data.gurubashi, data.wg
		if g then table.insert(cards, { key = "GURU", name = "Gurubashi Arena", loaded = g.valid, locked = g.locked, era = g.era, state = gurubashiState }) end
		for _, z in ipairs(data.zones) do
			table.insert(cards, { key = z.key, name = z.name, loaded = z.loaded, locked = z.locked, era = z.era, state = function (x, w) zoneState(z.name, x, w) end })
		end
		if wg then table.insert(cards, { key = "WG", name = "Wintergrasp", loaded = wg.loaded, locked = wg.locked, era = wg.era, state = wintergraspState }) end

		local cw = math.floor((pg.width - GAP) / 2)
		for i = 1, #cards, 2 do
			local top, bottom, row = pg.y, pg.y, {}
			for j = 0, 1 do
				local c = cards[i + j]
				if c then
					local x = j * (cw + GAP)
					pg.y = top
					local complete = zoneCard(c, x, cw)
					bottom = math.min(bottom, pg.y)
					table.insert(row, { key = c.key, x = x, complete = complete })
				end
			end
			-- both cards as tall as the taller
			pg.y = bottom
			for _, r in ipairs(row) do
				local card = pg:Card(top, r.x, cw)
				mapBehind(card, r.key, cw + 12, top - bottom + 6, r.complete)
			end
			pg.y = bottom - 20
		end
	end

	-- The Sync row. This page sets no panel.syncSpec, so the title bar shows no Sync for it.
	local sync = P.TabSyncSpec("world", "world objective achievement", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not ach or P.View() ~= P.Own() then return end
			local open = {}
			for _, key in pairs(BOX) do
				for _, e in ipairs(ach.entries(key)) do
					if not J.StageLocked(e.era) then table.insert(open, e) end
				end
			end
			local missing = P.MissingHere({ open })
			if missing > 0 then
				return string.format("This character is missing %d achievement%s your %s characters have; sync to get %s.", missing, missing == 1 and "" or "s", P.NAME[P.Own()], missing == 1 and "it" or "them")
			end
		end,
		blocked = function ()
			local own = P.NAME[P.Own()]
			if P.View() ~= P.Own() then
				return string.format("You're on a %s character, so Sync works only on the %s view. Pick %s at the top left to sync.", own, own, own)
			end
		end,
		auto = {
			get = function () return P.auto and P.auto.world end,
			set = function (on) P.LoadAutoSync("world", on) end,
			tip = "When on, this character gets these achievements from your other " .. P.NAME[P.Own()] .. " characters each time it logs in, up to its progression stage, with their titles and rewards (reward items come by mail). On by default.",
		},
		tip = function ()
			return "Gives this character the Gurubashi Arena, Venture Bay, and Wintergrasp achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them). Captures and tokens stay with each character. Nothing is taken away."
		end,
		run = sync.run,
	})
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - J.SYNC_BAR_HEIGHT)

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local v = view()
		if not data or not ach or not marks or ach.view ~= v then
			pg:Status("Loading the world objectives...")
			if loading then return end
			loading = true
			local function failed()
				loading = false
				pg:Status("The world objectives couldn't be loaded. Try again in a moment.")
			end
			local need, got = v == "E" and { "H", "A" } or { v }, {}
			-- the tokens of each faction shown; without an answer they read 0
			local function loadMarks(i)
				local f = need[i]
				if f then
					P.LoadMarks(f, function (m)
						got[f] = m or {}
						loadMarks(i + 1)
					end)
					return
				end
				P.LoadAchievements(v, function (a)
					if not a then failed() return end
					loading = false
					marks = got
					ach = a
					P.RefreshSyncBar()
					render()
				end)
			end
			-- another view needs only its tokens and achievements
			if data then loadMarks(1) return end
			P.LoadPvp(function (d)
				if not d then failed() return end
				data = d
				loadMarks(1)
			end)
			return
		end
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		data, ach, marks = nil, nil, nil
		render()
	end
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvpworld", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.OnShow("pvpworld", p) -- also refreshes the Sync row (J.RefreshTitleSync)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvpworld") end,
})
