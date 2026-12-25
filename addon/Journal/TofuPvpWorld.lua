-- Tofu Worldview fork: the PvP top tab's Objectives sub-tab (key pvpworld, once named World Objectives; layout from Chris's draft, 2026-12-21). Shared code: TofuPvp.lua. Server: PVP (Gurubashi Arena, world PvP zones, currencies), PVPA (objectives, and the achievement boxes GURU and GH), PVPM (tokens), PVPY world (Sync). Docs: claude/cj/pvp.md, World Objectives.
--
-- Views (the master view): Account, Horde, and Alliance; Character shows the player's own faction. The account view gives each objective a column per faction and counts it once for each.
-- Two columns of cards, one per zone, each over that zone's world map: its tokens, who holds it, what holding it gives, its objectives with the first date and who, and its achievements. An objective is done once one of a faction's characters stood at the capture point when it turned (core patch 0010) or turned Silithyst in, or opened the Gurubashi Arena's chest.
-- Wintergrasp is on Battlegrounds (P.WintergraspCard; Chris, 2026-12-23).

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
}

-- The achievement box of each card that has one (server box keys); what the objective count is called where it isn't "Captured".
local BOX = { GURU = "GURU", GH = "GH" }
local EVERY_ZONE = "WORLD"   -- the box of achievements that take every zone
local COUNTED = { SI = "Turned In", GURU = "Looted" }
-- What counts as done, for the count's hover; the capture points' is in objectiveRows. These two are recorded by a server without core patch 0010 too.
local COUNTED_TIP = { SI = "Silithyst turned in at your faction's camp.", GURU = "The chest of a booty run opened by one of your characters. The first item taken from it counts it." }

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
}

-- Each card's icon.
local ICON = {}
for key, name in pairs({ GURU = "Achievement_Zone_Stranglethorn_01", HP = "Achievement_Zone_HellfirePeninsula_01", ZM = "Achievement_Zone_Zangarmarsh", TF = "INV_BannerPVP_03", NA = "Achievement_Zone_Nagrand_01", EP = "Achievement_Zone_EasternPlaguelands", SI = "Achievement_Zone_Silithus_01", GH = "Achievement_Zone_GrizzlyHills_01" }) do ICON[key] = "Interface\\Icons\\" .. name end

-- A card's text stays this far inside its map, on top of the card's own padding: the sides, and the top and bottom (Chris, 2026-12-24).
local PAD_SIDE, PAD_TOP = 12, 8
-- The cards, from the newest objective to the oldest (Chris, 2026-12-24): Wrath of the Lich King (Venture Bay), The Burning Crusade, patch 1.12 (Eastern Plaguelands and Silithus), then Gurubashi Arena.
local NEWEST_FIRST = { "GH", "HP", "ZM", "TF", "NA", "EP", "SI", "GURU" }
local BAR_HEIGHT = 18
local DONE, HALF, OPEN = "40ff40", "ffd200", "b8b0a0"

local function build(panel)
	local pg = P.Page(panel)
	local data, ach, marks, loading = nil, nil, nil, false
	local render
	local rightAligned = {}   -- the pooled texts a draw set to the right, set back before the next one

	-- E, H, or A
	local function view() return P.BoxView("pvpworld") end
	local function factions() return view() == "E" and { "H", "A" } or { view() } end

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

	-- A token's text: its icon, on the character's own faction's view how many it has, and in parentheses the factions' totals, Horde first on the account view. The hover names it.
	local function tokenText(c)
		local parts, own = {}, ""
		for _, f in ipairs(factions()) do
			if not TOKEN_FACTION[c.item] or TOKEN_FACTION[c.item] == f then
				local m = marks[f] and marks[f][c.item]
				if view() == P.Own() then own = "|cffffffff" .. J.Number(m and m.own or 0) .. "|r " end
				table.insert(parts, "|cff" .. P.COLOR[f] .. J.Number(m and m.total or 0) .. "|r")
			end
		end
		local icon = GetItemIcon and GetItemIcon(c.item)
		return (icon and P.Icon(icon) or c.name) .. " " .. own .. "|cff9d9d9d(|r" .. table.concat(parts, "|cff9d9d9d | |r") .. "|cff9d9d9d)|r"
	end

	local function tokenTip(name)
		return function (tip)
			tip:AddLine(name)
			tip:AddLine("View in Currency tab.", 1, 1, 1, true)
		end
	end

	local function tokens(key, x, w)
		local cx, any = x, false
		for _, c in ipairs(data.currencies) do
			local only = TOKEN_FACTION[c.item]
			if c.group == key and (view() == "E" or not only or only == view()) then
				local l = pg:Link(tokenText(c), nil, P.OpenCurrency, tokenTip(c.name), { cx, pg.y, w })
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

	-- Done and total of a zone's objectives in the view; 0 of 0 when captures aren't tracked.
	local function objectiveCount(key)
		local done, total = 0, 0
		if not COUNTED_TIP[key] and not tracked() then return done, total end
		for _, r in ipairs(objectivesOf(key)) do
			for _, f in ipairs(factions()) do
				if r[f] then
					total = total + 1
					if r[f].done then done = done + 1 end
				end
			end
		end
		return done, total
	end

	-- The count, its bar, and a line per objective with the first date and who for each faction shown. Returns done and total.
	local function objectiveRows(key, x, w)
		local rows, shown = objectivesOf(key), factions()
		if not COUNTED_TIP[key] and #rows > 0 and not tracked() then
			pg:Line("|cff9d9d9dCaptures aren't tracked on this server.|r", GameFontHighlightSmall, x, nil, nil, nil, w)
			return 0, 0
		end
		if #rows == 0 then return 0, 0 end
		local done, total = objectiveCount(key)
		countBar(COUNTED[key] or "Captured", done, total, x, w, function (tip)
			tip:AddLine(COUNTED[key] or "Captured")
			tip:AddLine(COUNTED_TIP[key] or "Points your characters stood at when they turned to your faction.", 1, 1, 1, true)
			if #shown == 2 then tip:AddLine("Each one counts once for the Horde and once for the Alliance.", 1, 1, 1, true) end
			tip:AddLine("Counted from the day the Journal began to track it.", 0.6, 0.6, 0.6, true)
		end)
		local first = math.floor(w * 0.36)
		local cw = math.floor((w - first) / #shown)
		if #shown == 2 then
			for i, f in ipairs(shown) do pg:Cell(P.Crest(f, 14) .. " " .. P.FactionText(f), x + first + (i - 1) * cw, pg.y, cw - 6, GameFontHighlightSmall) end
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
					text = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t |cff" .. DONE .. (when and when .. " " or "") .. o.by .. "|r"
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

	-- Who holds a zone, from the server: what each card says of it.
	local function holderText(key, h)
		local held = h.team == "H" or h.team == "A"
		local by = P.Crest(h.team) .. " " .. P.FactionText(h.team)
		local function parts(what) return string.format("%s: %s %d  %s %d  of %d.", what, P.Crest("H"), h.H, P.Crest("A"), h.A, h.of) end
		if key == "SI" then return parts("Silithyst turned in") end
		if key == "GH" then return held and "Venture Bay is held by " .. by .. "." or "Nobody has taken Venture Bay since the server started." end
		if key == "NA" then return held and string.format("Halaa is held by %s, %d of %d guards left.", by, h[h.team], h.of) or "Nobody holds Halaa." end
		if key == "ZM" then return parts("Beacons") .. " " .. (held and "Twin Spire Graveyard is held by " .. by .. "." or "Nobody holds Twin Spire Graveyard.") end
		return parts("Towers") .. (held and " Held by " .. by .. "." or "")
	end

	-- Who holds the zone: inside it the zone's own world state lines, which are live; elsewhere what the server said when the page opened.
	local function zoneState(z, x, w)
		if not GetRealZoneText or GetRealZoneText() ~= z.name or not GetNumWorldStateUI then
			if z.holder then
				pg:Line(holderText(z.key, z.holder), GameFontHighlight, x, nil, nil, nil, w)
			else
				pg:Line("Visit the zone to see who holds it.", GameFontHighlightSmall, x, 0.8, 0.8, 0.8, w)
			end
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

	-- One card's content at x, w wide; c = { key, name, loaded, locked, era, state }. Returns whether everything on it is done, and whether the card is open; a closed one shows its name and the objectives done.
	local function zoneCard(c, x, w)
		local top = pg.y
		local _, _, open = pg:FoldHeader("world-" .. c.key, c.name, ICON[c.key] or "world", render, "This objective.", w, x)
		if not open then
			local done, total = objectiveCount(c.key)
			if total > 0 then
				local _, fs = pg:Cell("|cff" .. (done >= total and DONE or "d8c8a0") .. done .. " / " .. total .. "|r", x + w - 60, top - 5, 60, GameFontHighlight)
				fs:SetJustifyH("RIGHT")
				table.insert(rightAligned, fs)
			end
			local d, t = 0, 0
			if BOX[c.key] then d, t = P.CountBox(ach.entries(BOX[c.key]), ach.view) end
			return total + t > 0 and done + d >= total + t, false
		end
		tokens(c.key, x, w)
		if c.loaded then c.state(x, w) else pg:Line("Off on this server.", GameFontHighlightSmall, x, 0.8, 0.8, 0.8, w) end
		if c.locked then pg:Line(P.LockText(c.era), GameFontHighlightSmall, x, nil, nil, nil, w) end
		pg:Line(GIVES[c.key] or "", GameFontHighlightSmall, x, 0.92, 0.88, 0.78, w)
		pg.y = pg.y - 2
		local done, total = objectiveRows(c.key, x, w)
		if BOX[c.key] then
			local box = pg:AchBox("pvpworld-" .. c.key, "Achievements", ach.entries(BOX[c.key]), ach.view, x, render, w)
			local d, t = box:GetCounts()
			done, total = done + d, total + t
		end
		return total > 0 and done >= total, true
	end

	local function draw()
		-- pg:Cell never sets the alignment, so the texts of the last draw go back to left
		for _, fs in ipairs(rightAligned) do fs:SetJustifyH("LEFT") end
		rightAligned = {}
		counts:Reset()
		local cards = {}
		local g = data.gurubashi
		if g then table.insert(cards, { key = "GURU", name = "Gurubashi Arena", loaded = g.valid, locked = g.locked, era = g.era, state = gurubashiState }) end
		for _, z in ipairs(data.zones) do
			table.insert(cards, { key = z.key, name = z.name, loaded = z.loaded, locked = z.locked, era = z.era, state = function (x, w) zoneState(z, x, w) end })
		end

		local rank = {}
		for i, key in ipairs(NEWEST_FIRST) do rank[key] = i end
		-- a zone not in the list goes last; order keeps equal ones as the server sent them
		for i, c in ipairs(cards) do c.order = (rank[c.key] or #NEWEST_FIRST + 1) * 100 + i end
		table.sort(cards, function (a, b) return a.order < b.order end)

		-- the achievement of no single zone (Every Banner on the Map)
		local start = pg.y
		pg:AchBox("pvpworld-WORLD", "Achievements", ach.entries(EVERY_ZONE), ach.view, 0, render)
		if pg.y ~= start then pg:Box(start) end

		local cw = math.floor((pg.width - pg.CARD_GAP) / 2)
		for i = 1, #cards, 2 do
			local top, row = pg.y, {}
			for j = 0, 1 do
				local c = cards[i + j]
				if c then
					local x = j * (cw + pg.CARD_GAP)
					pg.y = top - PAD_TOP
					local complete, open = zoneCard(c, x + PAD_SIDE, cw - 2 * PAD_SIDE)
					table.insert(row, { low = pg.y - PAD_TOP, open = open, key = c.key, x = x, complete = complete })
				end
			end
			local bottom = pg:RowEnds(row)
			for _, r in ipairs(row) do
				pg.y = r.bottom
				local card = pg:Card(top, r.x, cw, { complete = r.complete })
				if MAPS[r.key] then pg:Map(card, MAPS[r.key], r.complete) end
			end
			pg.y = bottom - pg.CARD_NEXT
		end
		pg:WorkCard("world", "Battles to Come", "world", {
			"Bots that march on these zones at set times and fight to capture the objectives.",
		}, "Bots don't attack these objectives yet. Scripted battles for each zone are still being built.")
	end

	-- The Sync row.
	local sync = P.TabSyncSpec("world", "world objective achievement", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not ach or P.View() ~= P.Own() then return end
			local open = {}
			local function take(key)
				for _, e in ipairs(ach.entries(key)) do
					if not J.StageLocked(e.era) then table.insert(open, e) end
				end
			end
			for _, key in pairs(BOX) do take(key) end
			take(EVERY_ZONE)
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
			return "Gives this character the Gurubashi Arena and Venture Bay achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them). Captures, turn-ins, chests, and tokens stay with each character. Nothing is taken away."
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
		P.OnShow("pvpworld") -- also refreshes the Sync row (J.RefreshTitleSync)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvpworld") end,
})
