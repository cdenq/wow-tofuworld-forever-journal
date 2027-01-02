-- The Journal's core: the one sidebar, and the icon of a name. Split from Widgets.lua by purpose; the list of core files is in claude/cj/core.md, What core owns.

local J = Journal

-----------------------------------------
-- the sidebar

-- Icons by the name a page lists (a continent, zone, city, class, profession, or quest heading). The zones' are those of the "Explore <zone>" achievements; every file is in the client's SpellIcon.dbc.
local NAME_ICONS = {
	["Eastern Kingdoms"] = "Achievement_Zone_EasternKingdoms_01", ["Kalimdor"] = "Achievement_Zone_Kalimdor_01", ["Outland"] = "Achievement_Zone_Outland_01", ["Northrend"] = "Achievement_Zone_Northrend_01", ["GM Island"] = "INV_Shirt_GuildTabard_01",
	["Alterac Mountains"] = "Achievement_Zone_AlteracMountains_01", ["Arathi Highlands"] = "Achievement_Zone_ArathiHighlands_01", ["Badlands"] = "Achievement_Zone_Badlands_01", ["Blasted Lands"] = "Achievement_Zone_BlastedLands_01", ["Burning Steppes"] = "Achievement_Zone_BurningSteppes_01", ["Deadwind Pass"] = "Achievement_Zone_DeadwindPass",
	["Dun Morogh"] = "Achievement_Zone_DunMorogh", ["Duskwood"] = "Achievement_Zone_Duskwood", ["Eastern Plaguelands"] = "Achievement_Zone_EasternPlaguelands", ["Elwynn Forest"] = "Achievement_Zone_ElwynnForest", ["Eversong Woods"] = "Achievement_Zone_EversongWoods", ["Ghostlands"] = "Achievement_Zone_Ghostlands",
	["Hillsbrad Foothills"] = "Achievement_Zone_HillsbradFoothills", ["The Hinterlands"] = "Achievement_Zone_Hinterlands_01", ["Isle of Quel'Danas"] = "Achievement_Zone_IsleOfQuelDanas", ["Loch Modan"] = "Achievement_Zone_LochModan", ["Redridge Mountains"] = "Achievement_Zone_RedridgeMountains", ["Searing Gorge"] = "Achievement_Zone_SearingGorge_01",
	["Silverpine Forest"] = "Achievement_Zone_Silverpine_01", ["Stranglethorn Vale"] = "Achievement_Zone_Stranglethorn_01", ["Swamp of Sorrows"] = "Achievement_Zone_SwampSorrows_01", ["Tirisfal Glades"] = "Achievement_Zone_TirisfalGlades_01", ["Western Plaguelands"] = "Achievement_Zone_WesternPlaguelands_01", ["Westfall"] = "Achievement_Zone_WestFall_01", ["Wetlands"] = "Achievement_Zone_Wetlands_01",
	["Ashenvale"] = "Achievement_Zone_Ashenvale_01", ["Azshara"] = "Achievement_Zone_Azshara_01", ["Azuremyst Isle"] = "Achievement_Zone_AzuremystIsle_01", ["The Barrens"] = "Achievement_Zone_Barrens_01", ["Bloodmyst Isle"] = "Achievement_Zone_BloodmystIsle_01", ["Darkshore"] = "Achievement_Zone_Darkshore_01", ["Desolace"] = "Achievement_Zone_Desolace",
	["Durotar"] = "Achievement_Zone_Durotar", ["Dustwallow Marsh"] = "Achievement_Zone_DustwallowMarsh", ["Felwood"] = "Achievement_Zone_Felwood", ["Feralas"] = "Achievement_Zone_Feralas", ["Moonglade"] = "Spell_Arcane_TeleportMoonglade", ["Mulgore"] = "Achievement_Zone_Mulgore_01", ["Silithus"] = "Achievement_Zone_Silithus_01",
	["Stonetalon Mountains"] = "Achievement_Zone_Stonetalon_01", ["Tanaris"] = "Achievement_Zone_Tanaris_01", ["Teldrassil"] = "Achievement_Zone_Darnassus", ["Thousand Needles"] = "Achievement_Zone_ThousandNeedles_01", ["Un'Goro Crater"] = "Achievement_Zone_UnGoroCrater_01", ["Winterspring"] = "Achievement_Zone_Winterspring",
	["Blade's Edge Mountains"] = "Achievement_Zone_BladesEdgeMtns_01", ["Hellfire Peninsula"] = "Achievement_Zone_HellfirePeninsula_01", ["Nagrand"] = "Achievement_Zone_Nagrand_01", ["Netherstorm"] = "Achievement_Zone_Netherstorm_01", ["Shadowmoon Valley"] = "Achievement_Zone_Shadowmoon", ["Terokkar Forest"] = "Achievement_Zone_Terrokar", ["Zangarmarsh"] = "Achievement_Zone_Zangarmarsh",
	["Borean Tundra"] = "Achievement_Zone_BoreanTundra_01", ["Crystalsong Forest"] = "Achievement_Zone_CrystalSong_01", ["Dragonblight"] = "Achievement_Zone_DragonBlight_01", ["Grizzly Hills"] = "Achievement_Zone_GrizzlyHills_01", ["Howling Fjord"] = "Achievement_Zone_HowlingFjord_01", ["Icecrown"] = "Achievement_Zone_IceCrown_01",
	["Sholazar Basin"] = "Achievement_Zone_Sholazar_01", ["The Storm Peaks"] = "Achievement_Zone_StormPeaks_01", ["Zul'Drak"] = "Achievement_Zone_ZulDrak_03", ["Wintergrasp"] = "Achievement_Win_Wintergrasp",
	["Stormwind City"] = "Spell_Arcane_TeleportStormWind", ["Ironforge"] = "Spell_Arcane_TeleportIronForge", ["Darnassus"] = "Spell_Arcane_TeleportDarnassus", ["The Exodar"] = "Spell_Arcane_TeleportExodar", ["Orgrimmar"] = "Spell_Arcane_TeleportOrgrimmar", ["Undercity"] = "Spell_Arcane_TeleportUnderCity", ["Thunder Bluff"] = "Spell_Arcane_TeleportThunderBluff",
	["Silvermoon City"] = "Spell_Arcane_TeleportSilvermoon", ["Shattrath City"] = "Spell_Arcane_TeleportShattrath", ["Dalaran"] = "Spell_Arcane_TeleportDalaran",
	["Alchemy"] = "Trade_Alchemy", ["Blacksmithing"] = "Trade_BlackSmithing", ["Enchanting"] = "Trade_Engraving", ["Engineering"] = "Trade_Engineering", ["Herbalism"] = "Spell_Nature_NatureTouchGrow", ["Inscription"] = "INV_Inscription_Tradeskill01", ["Jewelcrafting"] = "INV_Misc_Gem_01", ["Leatherworking"] = "INV_Misc_ArmorKit_17",
	["Mining"] = "Trade_Mining", ["Skinning"] = "INV_Misc_Pelt_Wolf_01", ["Tailoring"] = "Trade_Tailoring", ["Cooking"] = "INV_Misc_Food_15", ["First Aid"] = "Spell_Holy_SealOfSacrifice", ["Fishing"] = "Trade_Fishing",
	["Midsummer"] = "INV_SummerFest_Symbol_High", ["Lunar Festival"] = "Achievement_WorldEvent_Lunar", ["Love is in the Air"] = "Achievement_WorldEvent_Valentine", ["Brewfest"] = "INV_Holiday_BrewfestBuff_01", ["Noblegarden"] = "Achievement_Noblegarden_Chocolate_Egg", ["Pilgrim's Bounty"] = "Achievement_WorldEvent_Thanksgiving", ["Argent Tournament"] = "INV_Spear_05",
}
local CLASS_BY_NAME = { Warrior = "WARRIOR", Paladin = "PALADIN", Hunter = "HUNTER", Rogue = "ROGUE", Priest = "PRIEST", ["Death Knight"] = "DEATHKNIGHT", Shaman = "SHAMAN", Mage = "MAGE", Warlock = "WARLOCK", Druid = "DRUID" }

-- J.NameIcon(name) gives the icon, and its coords when it is part of a larger texture; nil for a name it doesn't know. A class may be given by its token too ("MAGE").
function J.NameIcon(name)
	local file = NAME_ICONS[name]
	if file then return "Interface\\Icons\\" .. file end
	local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[CLASS_BY_NAME[name] or name]
	if coords then return "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes", coords end
end

-- The one sidebar of every page that lists categories at its left (Chris, 2026-12-24 and 2026-12-25; claude/cj/core/sidebar.md): stock achievement buttons on parchment, an icon on every row, a green bar under each with its count on hover, and core's arrow on every row that opens. One branch is open at a time at each level. The scroll bar shows when the rows don't fit.
--
-- J.CreateRail(parent, onSelect, opts) fills the parent's left side; onSelect(id) runs at a click. opts: top (how far below the parent's top it starts, 0 by default), width (J.RAIL_WIDTH by default; J.RAIL_WIDE for lists of zones), icons (textures by row id, for rows that bring none), folders (true: a row with children only opens and closes; without it such a row is a page of its own, and a second click on it closes it).
-- rail:Mark(id) and rail:EachRow(run) are for secure buttons over the rows: see there.
-- rail:Set(tree, selected, reveal): tree = { { id, name, icon, coords, color, note, locked, done, total, countText, tip, children = { the same }, opens } }. opens = true: the row opens, but its children are asked for when it is picked; it has the arrow from the start, and the page sets the tree again once it has them. countText() replaces "done / total" in the hover. A row without an icon has its parent's, else a question mark; one without a total has no bar. note is a short gray text at the right; locked draws the padlock and grays the name; tip is a line of the hover, or fn(tooltip). The branch that holds selected opens when selected changes; reveal opens it again and scrolls to it.
J.RAIL_WIDTH, J.RAIL_WIDE = 196, 244
local RAIL_ROW = 30
local RAIL_ART = "Interface\\AchievementFrame\\"
local RAIL_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local RAIL_CROP = { 0.07, 0.93, 0.07, 0.93 }
-- The stock button's plate is 18 high in art of 32, too low for an icon over a bar. So the art is drawn in three slices, its top and bottom edges at their own height and the middle stretched: the plate then reaches from 1 below the row's top to 3 above its bottom, and everything in a row stays inside it.
local RAIL_SLICES = { { 0, 10 }, { 10, 19 }, { 19, 32 } } -- top and bottom of each in the art
local RAIL_OVER = 4 -- how far the art's shadow reaches above the row
local RAIL_ART_HEIGHT = 41

-- The three slices of a stock category texture on a row, as a list.
local function railArt(b, layer, file, blend)
	local parts, y = {}, RAIL_OVER
	for i, s in ipairs(RAIL_SLICES) do
		local t = b:CreateTexture(nil, layer)
		t:SetTexture(RAIL_ART .. file)
		t:SetTexCoord(0, 0.6640625, s[1] / 32, s[2] / 32)
		if blend then t:SetBlendMode(blend) end
		local height = i == 2 and RAIL_ART_HEIGHT - RAIL_SLICES[1][2] - (32 - RAIL_SLICES[3][1]) or s[2] - s[1]
		t:SetPoint("TOPLEFT", b, "TOPLEFT", 0, y)
		t:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, y)
		t:SetHeight(height)
		y = y - height
		parts[i] = t
	end
	return parts
end

-- The names of one list all have the same size (Chris, 2026-12-31): a list at the top has the normal font, one under a heading the small font, and where a name needs more room than it has, every name of its list gets the next smaller size. A name too long at the last size goes on a second line.
local RAIL_SMALL, RAIL_SMALLEST = 10, 9 -- the small font's size, and the last one
local RAIL_SPARE = 0.96 -- the client drew "Thousand Needles" wider than J.TextWidth allows for, so a name counts as fitting only with this much of its room

-- The room a row's name has.
local function nameRoom(c, width, gutter, depth)
	local note = (c.note or "") ~= "" and J.TextWidth(c.note, GameFontDisableSmall) + 4 or 0
	return width - 38 - (33 + gutter + depth * 14 + 12) - note
end

-- The font of a list's names, and a size when it is smaller than any font.
local function listFont(list, width, gutter, depth)
	local function fits(font)
		for _, c in ipairs(list) do if J.TextWidth(c.name, font) > nameRoom(c, width, gutter, depth) * RAIL_SPARE then return false end end
		return true
	end
	if depth == 0 and fits(GameFontNormal) then return GameFontNormal end
	local small = depth > 0 and GameFontHighlightSmall or GameFontNormalSmall
	return small, not fits(small) and RAIL_SMALLEST or nil
end

function J.CreateRail(parent, onSelect, opts)
	opts = opts or {}
	local rail = J.CreateInset(parent)
	rail:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(opts.top or 0))
	rail:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
	rail:SetWidth(opts.width or J.RAIL_WIDTH)
	local paper = rail:CreateTexture(nil, "BORDER")
	paper:SetTexture(RAIL_ART .. "UI-Achievement-Parchment")
	paper:SetPoint("TOPLEFT", rail, "TOPLEFT", 4, -4)
	paper:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", -4, 4)

	local area = J.CreateScrollArea(rail)
	area:SetPoint("TOPLEFT", rail, "TOPLEFT", 6, -7)
	area:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", -8, 6)
	rail.area = area

	local opened = {} -- [parent row's id, "" at the top] = the id of the row open under it
	local click

	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, area.content)
		b:SetHeight(RAIL_ROW)
		b.progress = J.CreateBar(b, 3)
		b.progress:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 12, 5)
		b.progress:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 5)
		b.bg = railArt(b, "BACKGROUND", "UI-Achievement-Category-Background")
		b.caret = b:CreateTexture(nil, "OVERLAY")
		b.caret:SetSize(J.CARET_SIZE, J.CARET_SIZE)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(15, 15)
		b.note = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		b.note:SetJustifyH("RIGHT")
		b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.label:SetHeight(14) -- one line (listFont), or two for a name that is too long even so; the hover has the name too
		b.label:SetJustifyH("LEFT")
		railArt(b, "HIGHLIGHT", "UI-Achievement-Category-Highlight", "ADD")
		b.chosen = railArt(b, "BORDER", "UI-Achievement-Category-Highlight", "ADD") -- over the plate, under the icon
		b:SetScript("OnClick", function (self)
			PlaySound("igMainMenuOptionCheckBoxOn")
			click(self)
		end)
		J.SetTooltip(b, function (tip, self)
			local c = self.category
			if not c then return end
			tip:AddLine(c.name)
			if (c.total or 0) > 0 then tip:AddLine(c.countText and c.countText() or J.Count(c.done or 0, c.total), 1, 1, 1) end
			if type(c.tip) == "function" then c.tip(tip) elseif c.tip then tip:AddLine(c.tip, 1, 1, 1, true) end
		end)
		return b
	end)

	local function hasChildren(c) return c.children ~= nil and #c.children > 0 end
	local function canOpen(c) return hasChildren(c) or c.opens == true end

	-- Opens every branch on the way to a row, and the row's own.
	local function openTo(list, key, id)
		for _, c in ipairs(list) do
			if c.id == id or openTo(c.children or {}, c.id, id) then
				if hasChildren(c) or not opts.folders then opened[key] = c.id end -- a plain row leaves the open branch of a list of folders open
				return true
			end
		end
		return false
	end

	local drawn = {} -- the rows on the sidebar, from the top
	local function draw(reveal)
		rows:Reset()
		drawn = {}
		local y, chosenAt = 0, nil
		local function add(list, key, depth, parentRow)
			local gutter = 0
			for _, c in ipairs(list) do if canOpen(c) then gutter = 16 end end
			local font, size = listFont(list, opts.width or J.RAIL_WIDTH, gutter, depth)
			for _, c in ipairs(list) do
				local b = rows:Get()
				b.category, b.parentKey, b.at, b.depth = c, key, y, depth
				table.insert(drawn, b)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", area.content, "TOPLEFT", depth * 14, -y)
				b:SetPoint("RIGHT", area.content, "RIGHT", 0, 0)
				if c.id == rail.selected then chosenAt = y end
				y = y + RAIL_ROW
				local shade = depth > 0 and 0.6 or 1
				for _, t in ipairs(b.bg) do t:SetVertexColor(shade, shade, shade) end
				local counted = (c.total or 0) > 0
				local lift = counted and 2 or 0 -- over the bar, or in the middle of the plate
				local open = hasChildren(c) and opened[key] == c.id
				J.SetShown(b.caret, canOpen(c))
				if canOpen(c) then
					J.SetCaret(b.caret, open)
					b.caret:ClearAllPoints()
					b.caret:SetPoint("LEFT", b, "LEFT", 12, lift)
				end
				b.icon:ClearAllPoints()
				b.icon:SetPoint("LEFT", b, "LEFT", 13 + gutter, lift)
				b.note:ClearAllPoints()
				b.note:SetPoint("RIGHT", b, "RIGHT", -12, lift)
				b.note:SetText(c.note or "")
				J.SetLocked(b, c.locked, { size = 12, point = { "CENTER", b.icon, "BOTTOMRIGHT", -2, 5 } })
				local color = c.locked and { r = 0.6, g = 0.6, b = 0.6 } or c.color or depth > 0 and { r = 1, g = 1, b = 1 } or { r = 1, g = 0.82, b = 0 }
				J.SetFont(b.label, font, size)
				b.label:SetTextColor(color.r, color.g, color.b)
				b.label:ClearAllPoints()
				b.label:SetPoint("LEFT", b, "LEFT", 33 + gutter, lift)
				if c.note and c.note ~= "" then b.label:SetPoint("RIGHT", b.note, "LEFT", -4, 0) else b.label:SetPoint("RIGHT", b, "RIGHT", -12, lift) end
				b.label:SetText(c.name)
				b.label:SetHeight(14)
				local room = nameRoom(c, opts.width or J.RAIL_WIDTH, gutter, depth)
				b.label.cut = size ~= nil and J.TextWidth(c.name, font) * size / RAIL_SMALL > room -- the row's hover has it whole (tools/layout_test.py)
				if b.label.cut then -- on two lines, a little higher when the bar is under them
					J.FitLines(b.label, c.name, room, 2, 14, font)
					b.label:SetPoint("LEFT", b, "LEFT", 33 + gutter, lift * 2)
					if not (c.note and c.note ~= "") then b.label:SetPoint("RIGHT", b, "RIGHT", -12, lift * 2) end
				end
				b.progress:SetCount(c.done, c.total)
				J.SetShown(b.progress, counted)
				local icon = c.icon or opts.icons and opts.icons[c.id]
				if icon or not parentRow then
					b.shownIcon, b.shownCoords = icon or RAIL_ICON, c.icon and c.coords or RAIL_CROP
				else
					b.shownIcon, b.shownCoords = parentRow.shownIcon, parentRow.shownCoords
				end
				b.icon:SetTexture(b.shownIcon)
				b.icon:SetTexCoord(b.shownCoords[1], b.shownCoords[2], b.shownCoords[3], b.shownCoords[4])
				for _, t in ipairs(b.chosen) do J.SetShown(t, rail.selected ~= nil and c.id == rail.selected) end
				if open then add(c.children, c.id, depth + 1, b) end
			end
		end
		add(rail.tree or {}, "", 0)
		local height, view = y + 8, area:GetHeight() or 0
		rail.drawnAt = view
		area:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", view > 0 and height > view and -28 or -8, 6) -- room for the scroll bar
		area:SetContentHeight(height)
		rail.wantReveal = view <= 1 and (reveal or rail.wantReveal) -- no height yet: when it has one
		if reveal and chosenAt and view > 1 then
			local at = area:GetVerticalScroll() or 0
			if chosenAt < at or chosenAt + RAIL_ROW > at + view then area:SetVerticalScroll(math.max(0, math.min(chosenAt - RAIL_ROW * 2, height - view))) end
		end
	end

	-- The window's first layout gives the sidebar its height.
	area:HookScript("OnSizeChanged", function (self)
		if rail.tree and math.abs((self:GetHeight() or 0) - (rail.drawnAt or 0)) > 1 then draw(rail.wantReveal) end
	end)

	click = function (b)
		local c = b.category
		if hasChildren(c) and (opts.folders or c.id == rail.selected) then
			opened[b.parentKey] = opened[b.parentKey] ~= c.id and c.id or nil
			rail.browsing = true -- the player's own opening and closing stays until another row is picked
			draw()
		else
			J.Step(onSelect, c.id)
		end
	end

	function rail:Set(tree, selected, reveal)
		self.tree = tree
		if reveal or selected ~= self.selected then self.browsing = false end
		if selected == nil then
			if not opts.folders then opened = {} end
		elseif not self.browsing then
			openTo(tree, "", selected)
		end
		self.selected = selected
		draw(reveal)
	end

	J.On("START_OVER", function () opened, rail.selected, rail.browsing = {}, nil, nil end)

	-- Marks another row as picked and moves nothing: for a page whose secure buttons lie over the rows in combat (TofuSpells.lua).
	function rail:Mark(id)
		self.selected = id
		for _, b in ipairs(drawn) do for _, t in ipairs(b.chosen) do J.SetShown(t, b.category.id == id) end end
	end

	-- Runs run(category, x, y, width, height) for each row in view, x and y from the sidebar's top left corner, down.
	function rail:EachRow(run)
		local scrolled, view = area:GetVerticalScroll() or 0, area:GetHeight() or 0
		for _, b in ipairs(drawn) do
			local y = b.at - scrolled
			if y >= -1 and (view <= 1 or y + RAIL_ROW <= view + 1) then run(b.category, 6 + b.depth * 14, 7 + y, (area:GetWidth() or 0) - 4 - b.depth * 14, RAIL_ROW) end
		end
	end
	return rail
end
