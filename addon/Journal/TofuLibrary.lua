-- Tofu Worldview fork: World's Library tab (key library), a bookcase of everything in the game that can be read. Server prefix LIB (src/JournalTofuLibrary.cpp); a book's text is Lore.lua's J.LoadBook.
--
-- Every book has its place on a shelf: one that has been read stands there with its title and opens at a click; one that hasn't is a gap, whose hover tells its title and where it is, never its text (Chris, 2026-12-26). The shelves are by place: zones by continent, dungeons, raids, and what is carried (letters and other items that no place gives). A book in several places stands on each of their shelves and counts once.
--
-- A book counts once for the account; the ones only one faction's quests give are in that faction's views and the account's alone.
--
-- Shared with Exploration: J.LoadShelves, J.LoadBooksRead, and J.CountBooks, so both show the same numbers.

local J = Journal
local setShown = J.SetShown
local Unescape = J.Unescape

local KEY = "library"
local ART = "Interface\\AddOns\\Journal\\Art\\Library\\"
local INSTANCE = 200000 -- the server's place IDs from here on are instance maps
local CARRIED = "carried"

local GROUPS = {
	{ key = "E", name = "Eastern Kingdoms" },
	{ key = "K", name = "Kalimdor" },
	{ key = "O", name = "Outland" },
	{ key = "N", name = "Northrend" },
	{ key = "D", name = "Dungeons", icon = "Interface\\Icons\\Achievement_Boss_EdwinVancleef" },
	{ key = "R", name = "Raids", icon = "Interface\\Icons\\Achievement_Boss_LichKing" },
	{ key = "B", name = "Battlegrounds", icon = "Interface\\Icons\\Achievement_BG_winWSG" },
	{ key = "X", name = "Elsewhere", icon = "Interface\\Icons\\INV_Misc_Map02" },
}

-----------------------------------------
-- talking to the server

-- { list = { { id, kind = "O" or "I", item, pages, team = 0, 1, or 2, era, title, places } }, byId, places = { [id] = { id, group, name } } }: the same for everyone, so asked once a session.
local shelves
function J.LoadShelves(done)
	if shelves then done(shelves) return end
	J.Fetch("LIB", "LIB", nil, function (result)
		local out = { list = {}, byId = {}, places = {} }
		for _, r in ipairs(result.rows) do
			if r[1] == "Z" then
				out.places[r[2]] = { id = r[2], group = tostring(r[3]), name = Unescape(tostring(r[4] or "-")) }
			elseif r[1] == "B" then
				local b = { id = r[2], kind = tostring(r[3]), item = tonumber(r[4]) or 0, pages = tonumber(r[5]) or 1, team = tonumber(r[6]) or 0,
					era = tonumber(r[7]) or 0, title = Unescape(tostring(r[8] or "-")), places = {} }
				for place in tostring(r[9] or "-"):gmatch("%d+") do table.insert(b.places, tonumber(place)) end
				table.insert(out.list, b)
				out.byId[b.id] = b
			end
		end
		table.sort(out.list, function (a, b)
			if a.title ~= b.title then return a.title < b.title end
			return a.id < b.id
		end)
		return out
	end, function (out)
		if out and #out.list > 0 then shelves = out end
		done(out)
	end)
end
J.On("CACHE_RESET", function () shelves = nil end)

-- The books a view has read: { [book] = { time, by }, view }.
local reads, readsAt = {}, {}
function J.LoadBooksRead(view, done, force)
	if not force and reads[view] and GetTime() - readsAt[view] < 5 then done(reads[view]) return end
	J.Fetch("LIBS" .. view, "LIBS", { view }, function (result)
		local out = { view = view }
		for _, r in ipairs(result.rows) do
			if tonumber(r[1]) then out[r[1]] = { time = tonumber(r[2]) or 0, by = J.NonEmpty(Unescape(tostring(r[3] or "-"))) } end
		end
		return out
	end, function (out)
		if out then reads[view], readsAt[view] = out, GetTime() end
		done(out)
	end)
end
J.On("BOOK_FOUND", function () for k in pairs(readsAt) do readsAt[k] = 0 end end)

-- Whether a view can have a book: the account both factions' books, a faction and a character their own.
local function inView(b, view)
	if b.team == 0 or view == "E" then return true end
	local side = view == "C" and J.OwnFaction() or view
	return (b.team == 1) == (side == "A")
end

-- How many of the books of a place (all of them without one) the view has read, and how many there are.
function J.CountBooks(view, read, place)
	local done, total = 0, 0
	for _, b in ipairs(shelves and shelves.list or {}) do
		local here = place == nil or place == CARRIED and #b.places == 0
		for _, p in ipairs(not here and b.places or {}) do if p == place then here = true end end
		if here and inView(b, view) then
			total = total + 1
			if read and read[b.id] then done = done + 1 end
		end
	end
	return done, total
end

-----------------------------------------
-- the Filter and the label

J.RegisterViews(KEY, { E = true, A = true, H = true, C = true })

local readNow = {} -- the page's read books, for the filter's tests
local function lockedEra(era)
	return (era or 0) > 0 and J.Has(J.HELLO_PROGRESSION) and era > (J.state or 18)
end
J.RegisterFilter(KEY, {
	{ key = "read", section = "Progress", text = "Read", test = function (b) return readNow[b.id] ~= nil end },
	{ key = "unread", section = "Progress", text = "Not read", test = function (b) return readNow[b.id] == nil end },
	{ key = "locked", section = "Progression", text = "Locked by a later stage", when = function () return J.Has(J.HELLO_PROGRESSION) end, test = function (b) return lockedEra(b.era) and not readNow[b.id] end },
	{ key = "object", section = "Kind", text = "Books, plaques, and gravestones", test = function (b) return b.kind == "O" end },
	{ key = "item", section = "Kind", text = "Letters and books you carry", test = function (b) return b.kind == "I" end },
})

local function report(view, read)
	local done, total = J.CountBooks(view, read)
	if total == 0 then return end
	J.ReportProgress(KEY, view, done, total, "Books read, in the view shown. One reader counts for the whole account.", function (faction, got)
		J.LoadBooksRead(faction, function (r) if r then got(J.CountBooks(faction, r)) else got(nil) end end)
	end)
end

J.ProvideProgress(KEY, function ()
	local view = J.ViewFor(KEY)
	J.LoadShelves(function (all)
		if not all then return end
		J.LoadBooksRead(view, function (read) if read and view == J.ViewFor(KEY) then report(view, read) end end)
	end)
end)

-----------------------------------------
-- how a book looks

local STONE = { "grave", "tomb", "headstone", "monument", "shrine", "altar", "relic", "statue", "inscription", "here lies", "memorial", "tablet", "rune", "sigil", "plaque", "marker", "obelisk", "stone" }
local PAPER = { "letter", "note", "scroll", "orders", "missive", "report", "page", "fortune", "parchment", "memorandum", "map", "poster", "flyer", "list", "recipe", "poem", "invitation", "document", "papers", "contract" }
local CLOTH = { { 0.62, 0.17, 0.13 }, { 0.18, 0.33, 0.52 }, { 0.2, 0.42, 0.2 }, { 0.44, 0.24, 0.56 }, { 0.62, 0.4, 0.13 }, { 0.16, 0.42, 0.42 }, { 0.52, 0.18, 0.34 }, { 0.42, 0.29, 0.18 } }

-- Its strip of books.tga (0 to 3 spines, 4 a slab, 5 a scroll), color, width, and height: always the same for a book.
local function lookOf(b)
	if b.look then return b.look end
	local lower, hash = b.title:lower(), (b.id * 7919) % 1009
	local strip, color = hash % 4, CLOTH[hash % #CLOTH + 1]
	local function has(words) for _, w in ipairs(words) do if lower:find(w, 1, true) then return true end end end
	if b.kind == "O" and has(STONE) then strip, color = 4, { 1, 1, 1 } elseif has(PAPER) then strip, color = 5, { 1, 0.92, 0.72 } end
	local title = J.BOOK_TITLES[b.title]
	b.look = { strip = strip, color = color, title = title, wide = math.max(20, (title and title[4] or 14) + 6) + math.min(8, b.pages), high = 97 + hash % 10 }
	return b.look
end

-----------------------------------------
-- the page

local ROW = 125        -- a shelf: the books' height, their board, and air over them
local BOARD = 16

local function placeText(b)
	local names = {}
	for i, id in ipairs(b.places) do
		if i > 4 then table.insert(names, "and " .. (#b.places - 4) .. " more places") break end
		names[i] = shelves.places[id] and shelves.places[id].name or nil
	end
	return #names > 0 and table.concat(names, ", ") or nil
end

local function build(panel)
	local db = JournalCharDB.tofuLibrary or {}
	JournalCharDB.tofuLibrary = db
	local state = { read = nil, view = nil, shelf = db.shelf or "all", book = nil }

	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(520)
	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	local render, renderShelves, openBook
	local searched = "" -- the search last drawn

	-- left: the search and the places
	local left = CreateFrame("Frame", nil, body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(J.RAIL_WIDE)
	local searchBox = J.CreateEditBox(left, J.RAIL_WIDE - 16)
	searchBox:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -4)
	searchBox.hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	searchBox.hint:SetPoint("LEFT", searchBox, "LEFT", 2, 0)
	searchBox.hint:SetText("Search titles")
	searchBox.hint:SetTextColor(0.6, 0.6, 0.6)
	local rail = J.CreateRail(left, function (id)
		state.shelf, db.shelf, state.book = id, id, nil
		searched = ""
		if searchBox:GetText() ~= "" then searchBox:SetText("") searchBox:ClearFocus() end
		render(true)
	end, { top = 30, width = J.RAIL_WIDE })

	-- right: the bookcase, or an open book over it
	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	local case = CreateFrame("Frame", nil, right)
	case:SetPoint("TOPLEFT", right, "TOPLEFT", 5, -5)
	case:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -5, 5)
	local wall = case:CreateTexture(nil, "BACKGROUND")
	wall:SetTexture(ART .. "wood")
	wall:SetAllPoints(case)
	local top = case:CreateTexture(nil, "BORDER")
	top:SetTexture(ART .. "shelf")
	top:SetPoint("TOPLEFT", case, "TOPLEFT", 0, 0)
	top:SetPoint("TOPRIGHT", case, "TOPRIGHT", 0, 0)
	top:SetHeight(28)
	local heading = case:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	heading:SetPoint("LEFT", top, "LEFT", 14, 0)
	local count = case:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	count:SetPoint("RIGHT", top, "RIGHT", -14, 0)

	local scrollName = J.UniqueName("TofuLibraryScroll")
	local scroll = CreateFrame("ScrollFrame", scrollName, case, "FauxScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", case, "BOTTOMRIGHT", -22, 0)
	J.SkinScrollBar(scroll, scrollName)

	local empty = case:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	empty:SetPoint("TOP", case, "TOP", 0, -90)
	empty:SetWidth(380)

	local function makeSpine(shelf)
		local b = CreateFrame("Button", nil, shelf)
		b.art = b:CreateTexture(nil, "ARTWORK")
		b.art:SetAllPoints(b)
		b.title = b:CreateTexture(nil, "OVERLAY")
		b.title:SetPoint("CENTER", b, "CENTER", 0, -1)
		local shine = b:CreateTexture(nil, "HIGHLIGHT")
		shine:SetTexture(ART .. "books")
		shine:SetTexCoord(7 / 8, 1, 0, 1)
		shine:SetBlendMode("ADD")
		shine:SetAllPoints(b)
		b:SetScript("OnClick", function (self) openBook(self.book) end)
		b:SetScript("OnEnter", function (self)
			local book = self.book
			if not book then return end
			local read = state.read and state.read[book.id]
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(book.title, 1, 0.82, 0)
			local where = placeText(book)
			if read then
				GameTooltip:AddLine(book.pages .. (book.pages == 1 and " page" or " pages"), 1, 1, 1)
				if where then GameTooltip:AddLine(where, 0.8, 0.8, 0.8, true) end
				local day = read.time > 0 and date("%Y-%m-%d", read.time) or nil
				GameTooltip:AddLine("Read" .. (read.by and (" by " .. read.by) or "") .. (day and (" on " .. day) or ""), 0.4, 1, 0.4)
				GameTooltip:AddLine("Click to read it again.", 0.6, 0.6, 0.6)
			else
				GameTooltip:AddLine("Not read yet", 1, 0.45, 0.4)
				if book.kind == "I" then
					GameTooltip:AddLine("An item you find and open" .. (where and (": " .. where) or "."), 1, 1, 1, true)
					if book.team ~= 0 then GameTooltip:AddLine("Only " .. (book.team == 1 and "Alliance" or "Horde") .. " quests give it.", 0.8, 0.8, 0.8, true) end
				else
					GameTooltip:AddLine("Stands in " .. (where or "a place the Journal doesn't know") .. ".", 1, 1, 1, true)
					GameTooltip:AddLine("Click to flag the nearest one on your map.", 0.6, 0.6, 0.6)
				end
				if lockedEra(book.era) then GameTooltip:AddLine("Opens at progression stage " .. book.era, 1, 0.33, 0.33) end
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end

	local rows = {}
	local function makeRow(i)
		local s = CreateFrame("Frame", nil, case)
		s:SetHeight(ROW)
		s:SetPoint("TOPLEFT", case, "TOPLEFT", 0, -28 - (i - 1) * ROW)
		s:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
		local back = s:CreateTexture(nil, "BACKGROUND")
		back:SetTexture(ART .. "wood")
		back:SetAllPoints(s)
		s.board = s:CreateTexture(nil, "BORDER")
		s.board:SetTexture(ART .. "shelf")
		s.board:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 0, 0)
		s.board:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 0, 0)
		s.board:SetHeight(BOARD)
		s.name = s:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		s.name:SetPoint("LEFT", s.board, "LEFT", 14, 1)
		s.count = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		s.count:SetPoint("RIGHT", s.board, "RIGHT", -14, 1)
		s.spines = J.CreatePool(function () return makeSpine(s) end)
		return s
	end

	-- The open book.
	local reader = CreateFrame("Frame", nil, right)
	reader:SetAllPoints(case)
	reader:EnableMouse(true)
	reader:Hide()
	local paper = reader:CreateTexture(nil, "BACKGROUND")
	paper:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment")
	paper:SetAllPoints(reader)
	local back = J.CreateButton(reader, "Back to the shelf", 130, 22)
	back:SetPoint("TOPLEFT", reader, "TOPLEFT", 10, -10)
	back:SetScript("OnClick", function () state.book = nil render() end)
	local title = reader:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", back, "BOTTOMLEFT", 10, -12)
	title:SetPoint("RIGHT", reader, "RIGHT", -40, 0)
	title:SetJustifyH("LEFT")
	local where = reader:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	where:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	where:SetPoint("RIGHT", reader, "RIGHT", -40, 0)
	where:SetJustifyH("LEFT")
	where:SetTextColor(0.75, 0.7, 0.6)
	local area = J.CreateScrollArea(reader)
	area:SetPoint("TOPLEFT", reader, "TOPLEFT", 20, -84)
	area:SetPoint("BOTTOMRIGHT", reader, "BOTTOMRIGHT", -30, 12)
	-- A fixed width, set before each text: a string sized by two anchors stops at a few lines.
	local text = area.content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("TOPLEFT", area.content, "TOPLEFT", 2, -2)
	text:SetJustifyH("LEFT")
	text:SetJustifyV("TOP")
	text:SetSpacing(3)
	local function setText(str)
		text:SetWidth(math.max(200, area:GetWidth() - 12))
		text:SetText(str)
		area:ScrollToTop()
		area:SetContentHeight(text:GetStringHeight() + 12)
	end

	openBook = function (b)
		if not b then return end
		if not (state.read and state.read[b.id]) then
			if b.kind ~= "O" then return end
			J.Request("LIBM", { tostring(b.id) }, function (result)
				if result and result.meta[1] == "ok" then
					J.Print(b.title .. ": " .. Unescape(result.meta[2] or "") .. ". It is flagged on your map.")
				else
					J.Print(b.title .. ": there is none on this continent" .. (placeText(b) and (". Look in " .. placeText(b)) or "") .. ".")
				end
			end)
			return
		end
		GameTooltip:Hide()
		state.book = b
		render()
	end

	local serial = 0
	local function renderBook()
		local b = state.book
		serial = serial + 1
		local mine = serial
		title:SetText(b.title)
		where:SetText(placeText(b) or "")
		setText("Loading...")
		J.LoadBook(b.id, function (book)
			if mine ~= serial or state.book ~= b then return end
			if not book then setText("The book couldn't be loaded. Try again in a moment.") return end
			local parts = {}
			for i, page in ipairs(book.pages) do
				if #book.pages > 1 then table.insert(parts, "|cffffd200Page " .. i .. "|r") end
				table.insert(parts, page)
			end
			setText(table.concat(parts, "\n\n"))
			J.LoreMarkRead("b" .. b.id)
		end)
	end

	-----------------------------------------
	-- the shelves

	-- Which places a row of the sidebar shows, in order: { { name, books } }.
	local function shelvesOf(id)
		local query = (searchBox:GetText() or ""):lower():match("^%s*(.-)%s*$")
		local passes = J.FilterTest(KEY)
		local function pick(books)
			local out = {}
			for _, b in ipairs(books) do
				if inView(b, state.view) and passes(b, state.view) then table.insert(out, b) end
			end
			return out
		end
		if #query >= 2 then
			local found = {}
			for _, b in ipairs(shelves.list) do if b.title:lower():find(query, 1, true) then table.insert(found, b) end end
			return { { name = "Titles with \"" .. query .. "\"", books = pick(found) } }
		end
		local byPlace, carried = {}, {}
		for _, b in ipairs(shelves.list) do
			for _, place in ipairs(b.places) do
				byPlace[place] = byPlace[place] or {}
				table.insert(byPlace[place], b)
			end
			if #b.places == 0 then table.insert(carried, b) end
		end
		local out = {}
		for _, g in ipairs(GROUPS) do
			local places = {}
			for place in pairs(byPlace) do
				local p = shelves.places[place]
				if p and p.group == g.key and (id == "all" or id == g.key or id == place) then table.insert(places, p) end
			end
			table.sort(places, function (a, b) return a.name < b.name end)
			for _, p in ipairs(places) do table.insert(out, { id = p.id, name = p.name, books = pick(byPlace[p.id]) }) end
		end
		if id == "all" or id == CARRIED then table.insert(out, { id = CARRIED, name = "Letters and books you carry", books = pick(carried) }) end
		return out
	end

	-- The shelves as rows that fit the case: { { name, count, books } }. A place starts a row of its own; one with few books shares it with nobody, so its name on the board is always right.
	local lines = {}
	local function fill()
		lines = {}
		local wide = math.max(300, (scroll:GetWidth() or 0)) - 28
		for _, unit in ipairs(shelvesOf(state.shelf)) do
			if #unit.books > 0 then
				local done = 0
				for _, b in ipairs(unit.books) do if state.read[b.id] then done = done + 1 end end
				local line = { name = unit.name, done = done, total = #unit.books, books = {} }
				table.insert(lines, line)
				local x = 0
				for _, b in ipairs(unit.books) do
					local w = lookOf(b).wide + 2
					if x + w > wide and #line.books > 0 then
						line = { name = unit.name .. " (continued)", books = {} }
						table.insert(lines, line)
						x = 0
					end
					table.insert(line.books, b)
					x = x + w
				end
			end
		end
	end

	renderShelves = function ()
		local offset = FauxScrollFrame_GetOffset(scroll)
		local fits = J.FitRows(rows, scroll, ROW, makeRow, function () if shelves and state.read then fill() renderShelves() end end, 0)
		for i = 1, fits do
			local s, line = rows[i], lines[offset + i]
			s.spines:Reset()
			s:Show()
			s.name:SetText(line and line.name or "")
			s.count:SetText(line and line.total and (line.done .. " / " .. line.total) or "")
			if line and line.total and line.done == line.total then s.count:SetTextColor(0.4, 1, 0.4) else s.count:SetTextColor(1, 0.95, 0.85) end
			local x = 14
			for _, b in ipairs(line and line.books or {}) do
				local look, read = lookOf(b), state.read[b.id]
				local t = s.spines:Get()
				t.book = b
				t:ClearAllPoints()
				t:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", x, BOARD - 2)
				t:SetSize(look.wide, look.high)
				t.art:SetTexture(ART .. "books")
				local strip = read and look.strip or 6
				t.art:SetTexCoord((strip * 32 + 0.5) / 256, (strip * 32 + 31.5) / 256, 0, 1)
				if read then t.art:SetVertexColor(look.color[1], look.color[2], look.color[3]) else t.art:SetVertexColor(1, 1, 1) end
				setShown(t.title, read and look.title ~= nil)
				if read and look.title then
					local n, tx, ty, w = unpack(look.title)
					t.title:SetTexture(ART .. "titles" .. n)
					t.title:SetTexCoord(tx / 1024, (tx + w) / 1024, ty / 1024, (ty + J.BOOK_TITLE_HIGH) / 1024)
					t.title:SetSize(w, J.BOOK_TITLE_HIGH)
					if look.strip == 5 or look.strip == 4 then t.title:SetVertexColor(0.16, 0.1, 0.05) else t.title:SetVertexColor(1, 0.91, 0.66) end
				end
				x = x + look.wide + 2
			end
		end
		FauxScrollFrame_Update(scroll, #lines, fits, ROW)
	end
	scroll:SetScript("OnVerticalScroll", function (self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW, renderShelves)
	end)

	local function buildTree()
		local view, read = state.view, state.read
		local done, total = J.CountBooks(view, read)
		local tree = { { id = "all", name = "Every shelf", icon = "Interface\\Icons\\INV_Misc_Book_09", done = done, total = total, tip = "Books read. One in several places counts once." } }
		for _, g in ipairs(GROUPS) do
			local row = { id = g.key, name = g.name, icon = g.icon or J.NameIcon(g.name), done = 0, total = 0, tip = "Books read", children = {} }
			for id, p in pairs(shelves.places) do
				if p.group == g.key then
					local d, t = J.CountBooks(view, read, id)
					if t > 0 then table.insert(row.children, { id = id, name = p.name, icon = J.NameIcon(p.name), done = d, total = t, tip = "Books read" }) end
				end
			end
			-- a book in two zones counts once for their continent
			for _, b in ipairs(shelves.list) do
				local here = false
				for _, place in ipairs(b.places) do if shelves.places[place] and shelves.places[place].group == g.key then here = true end end
				if here and inView(b, view) then
					row.total = row.total + 1
					if read[b.id] then row.done = row.done + 1 end
				end
			end
			table.sort(row.children, function (a, b) return a.name < b.name end)
			if #row.children > 0 then table.insert(tree, row) end
		end
		local d, t = J.CountBooks(view, read, CARRIED)
		if t > 0 then table.insert(tree, { id = CARRIED, name = "Carried", icon = "Interface\\Icons\\INV_Letter_15", done = d, total = t, tip = "Letters and books from items that no single place gives." }) end
		return tree
	end

	render = function (fresh, reveal)
		readNow = state.read
		report(state.view, state.read)
		local searching = #(searchBox:GetText() or "") >= 2
		rail:Set(buildTree(), not searching and state.shelf or nil, reveal)
		setShown(reader, state.book ~= nil)
		setShown(case, state.book == nil)
		if state.book then renderBook() return end
		if fresh then
			FauxScrollFrame_SetOffset(scroll, 0)
			local bar = _G[scrollName .. "ScrollBar"]
			if bar then bar:SetValue(0) end
		end
		fill()
		local done, total = 0, 0
		local seen = {}
		for _, line in ipairs(lines) do
			for _, b in ipairs(line.books) do
				if not seen[b.id] then
					seen[b.id] = true
					total = total + 1
					if state.read[b.id] then done = done + 1 end
				end
			end
		end
		heading:SetText(searching and "Search" or state.shelf == "all" and "The Library" or state.shelf == CARRIED and "Letters and books you carry" or (shelves.places[state.shelf] and shelves.places[state.shelf].name) or "")
		for _, g in ipairs(GROUPS) do if g.key == state.shelf and not searching then heading:SetText(g.name) end end
		count:SetText(done .. " of " .. total .. " read")
		empty:SetText("Nothing here matches the filter.")
		setShown(empty, #lines == 0)
		renderShelves()
	end

	-----------------------------------------
	-- loading

	local function problem(str)
		body:Hide()
		status:SetText(str)
		status:Show()
	end

	local function load()
		local wrong = J.ServerStatus()
		if not wrong and not J.Has(J.HELLO_LIBRARY) then wrong = "This realm has no Library yet." end
		if wrong then problem(wrong) return end
		if not (shelves and state.read) then problem("Opening the Library...") end
		local view = J.ViewFor(KEY)
		J.LoadShelves(function (all)
			if not all or #all.list == 0 then problem("The Library couldn't be loaded. Open the tab again to retry.") return end
			J.LoadBooksRead(view, function (read)
				if view ~= J.ViewFor(KEY) then return end
				if not read then if not state.read then problem("The Library couldn't be loaded. Open the tab again to retry.") end return end
				status:Hide()
				body:Show()
				local first = not state.read
				state.read, state.view = read, view
				local target = J.libraryTarget
				J.libraryTarget = nil
				if target then
					searched = ""
					searchBox:SetText("")
				end
				if target and target.book then
					local b = all.byId[target.book]
					if b and read[b.id] then
						state.book = b
						state.shelf = target.shelf or b.places[1] or CARRIED
					end
				elseif target and target.shelf then
					state.shelf, state.book = target.shelf, nil
				elseif target and target.place then
					state.shelf, state.book = target.place, nil
				end
				db.shelf = state.shelf
				if state.shelf ~= "all" and state.shelf ~= CARRIED and not all.places[state.shelf] then
					local known = false
					for _, g in ipairs(GROUPS) do if g.key == state.shelf then known = true end end
					if not known then state.shelf = "all" end
				end
				if state.book and not read[state.book.id] then state.book = nil end
				render(first or target ~= nil, first or target ~= nil)
			end)
		end)
	end

	searchBox:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function (self) setShown(self.hint, (self:GetText() or "") == "") end)
	searchBox:SetScript("OnEscapePressed", function (self) self:SetText("") self:ClearFocus() end)
	searchBox:SetScript("OnTextChanged", function (self)
		setShown(self.hint, (self:GetText() or "") == "" and not self:HasFocus())
		J.Debounce("tofu-library-search", 0.3, function ()
			if not (shelves and state.read) or not panel:IsVisible() or searchBox:GetText() == searched then return end
			searched = searchBox:GetText()
			state.book = nil
			render(true)
		end)
	end)

	local function shown() return panel:IsVisible() end
	J.On("BOOK_FOUND", function () if shown() then J.Debounce("tofu-library", 1.0, function () if shown() then load() end end) end end)
	J.On("LIBRARY_TARGET", function () if shown() then load() end end)
	J.On("READY", function () if shown() then load() end end)
	J.On("MASTER_VIEW", function () if shown() then load() end end)
	J.On("FILTER_CHANGED", function (scope) if scope == KEY and shown() and shelves and state.read then state.book = nil render(true) end end)

	-- The Back button.
	J.RegisterPlace(KEY, {
		get = function () return { shelf = state.shelf, book = state.book and state.book.id, name = state.book and state.book.title or nil } end,
		set = function (p)
			if state.shelf == p.shelf and (state.book and state.book.id) == p.book then return end
			J.libraryTarget = { shelf = p.shelf, book = p.book }
			load()
		end,
	})

	panel.Load = load
	panel.Rows = rows -- for tools/addon_smoke_test.lua
end

-- Opens the Library on a place's shelf.
function J.OpenShelf(place)
	J.RememberPlace(KEY)
	J.libraryTarget = { place = place }
	J.OpenSection(KEY)
	J.Fire("LIBRARY_TARGET")
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Book_09",
	build = build,
	onShow = function (panel) if panel.Load then panel.Load() end end,
})
