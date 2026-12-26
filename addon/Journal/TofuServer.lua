-- Tofu Worldview fork: the Wiki, the Server top tab's last sub-tab. Server prefix SRV (src/JournalTofuServer.cpp).
--
-- How this server differs from the original game (the server's mod_forever_journal_wiki folder, one file per category). Left: a search box over names and texts, and the categories. Right: the picked entry: its first paragraph in gold, then its text, and links to the entries under it and to those it names.
--
-- Markup of the texts: a blank line between paragraphs, **Heading** alone on a line, "- " bullets (two more spaces: a level deeper), "| a | b |" table rows with the first as the header, `code` for what a player types, and [[Name]] or [[Category > Name]] for another entry.

local J = Journal

local RAIL_WIDTH = 236
local CODE, LINK = "|cff69ccf0", "|cffffd200"

-- Splits a raw row on ',' into at most n values (the last keeps any further commas).
local function split(row, n)
	local out, start = {}, 1
	while #out < n - 1 do
		local at = row:find(",", start, true)
		if not at then break end
		table.insert(out, row:sub(start, at - 1))
		start = at + 1
	end
	table.insert(out, row:sub(start))
	return unpack(out)
end

-- The tree: SRVT, with the generation of the one already held. Returns that one when it is still current, else { available, generation, nodes = { [id] = { id, parent, name, icon, children } }, order = { ids depth first }, top = { category ids } }.
local function loadTree(old, done)
	J.Request("SRVT", old and { tostring(old.generation) } or nil, function (result)
		if not result then done(nil) return end
		local meta = result.meta
		local generation = tonumber(meta[3]) or 0
		if old and old.generation == generation and #result.rows == 0 then done(old) return end
		local tree = { available = tonumber(meta[2]) == 1, generation = generation, nodes = {}, order = {}, top = {} }
		for _, r in ipairs(result.rows) do
			local kind, id, parent, name, icon = split(r[1], 5)
			id = tonumber(id)
			if kind == "N" and id then
				icon = J.Unescape(icon or "-")
				tree.nodes[id] = { id = id, parent = tonumber(parent) or 0, name = J.Unescape(name or "-"), icon = icon ~= "" and "Interface\\Icons\\" .. icon or nil, children = {} }
				table.insert(tree.order, id)
			end
		end
		for _, id in ipairs(tree.order) do
			local p = tree.nodes[tree.nodes[id].parent]
			table.insert(p and p.children or tree.top, id)
		end
		done(tree)
	end, true)
end

-- One page's text: SRVP. done(text, generation).
local function loadPage(id, done)
	J.Request("SRVP", { tostring(id) }, function (result)
		if not result then done(nil) return end
		local pieces = {}
		for _, r in ipairs(result.rows) do
			local n, piece = split(r[1], 2)
			n = tonumber(n)
			if n then pieces[n] = piece or "" end
		end
		done(J.Unescape(table.concat(pieces, "")), tonumber(result.meta[2]) or 0)
	end, true)
end

-- Search: SRVS. done({ ids, best first }, generation).
local function search(text, done)
	-- ':' separates fields and '|' is refused in chat messages.
	text = text:gsub("[:;|]", " "):sub(1, 60)
	J.Request("SRVS", { text }, function (result)
		if not result then done(nil) return end
		local hits = {}
		for _, r in ipairs(result.rows) do
			local id = tonumber(r[1])
			if id then table.insert(hits, id) end
		end
		done(hits, tonumber(result.meta[2]) or 0)
	end, true)
end

-- "Category > Section > Name" of an entry, without the name itself when bare.
local function pathOf(tree, id, bare)
	local names, n = {}, tree.nodes[id]
	if bare then n = n and tree.nodes[n.parent] end
	while n do
		table.insert(names, 1, n.name)
		n = tree.nodes[n.parent]
	end
	return table.concat(names, "  >  ")
end

-- The entry a [[link]] names; "A > B" wants B somewhere under A. When several have the name: a neighbor, then one in the same category, then a category, then the first. The server repo's tools/wiki.py checks links by the same order.
local function findLink(tree, from, link)
	local above, name = link:match("^(.-)%s*>%s*([^>]+)$")
	name = (name or link):lower()
	local function under(id, wanted)
		local n = tree.nodes[tree.nodes[id].parent]
		while n do
			if n.name:lower() == wanted then return true end
			n = tree.nodes[n.parent]
		end
	end
	local function top(id)
		while tree.nodes[tree.nodes[id].parent] do id = tree.nodes[id].parent end
		return id
	end
	local best, bestScore
	for _, id in ipairs(tree.order) do
		local n = tree.nodes[id]
		if n.name:lower() == name and (not above or under(id, above:lower())) then
			local score = n.parent == tree.nodes[from].parent and 4 or top(id) == top(from) and 3 or n.parent == 0 and 2 or 1
			if id ~= from and (not best or score > bestScore) then best, bestScore = id, score end
		end
	end
	return best
end

-- Inline markup to the client's color codes; every link found is added to links. A "|" of the text itself is doubled, so that the client doesn't read it as a code.
local function inline(text, links)
	text = text:gsub("|", "||")
	text = text:gsub("%[%[(.-)%]%]", function (link)
		if links then table.insert(links, link) end
		return LINK .. (link:match(">%s*([^>]+)$") or link) .. "|r"
	end)
	text = text:gsub("`([^`]+)`", CODE .. "%1|r")
	return (text:gsub("%*%*(.-)%*%*", LINK .. "%1|r"))
end

-- Cuts a page's text into blocks: { kind = "text" | "head" | "item" | "table", text, depth, rows }.
local function parse(text)
	local blocks, last = {}, nil
	for line in (text .. "\n"):gmatch("(.-)\n") do
		local body = line:match("^%s*(.-)%s*$")
		if body == "" then
			last = nil
		elseif body:match("^|.*|$") then
			local cells = {}
			for cell in body:sub(2):gmatch("(.-)|") do table.insert(cells, cell:match("^%s*(.-)%s*$")) end
			if not last or last.kind ~= "table" then
				last = { kind = "table", rows = {} }
				table.insert(blocks, last)
			end
			table.insert(last.rows, cells)
		elseif body:match("^%*%*[^*]+%*%*$") then
			last = { kind = "head", text = body:sub(3, -3) }
			table.insert(blocks, last)
		elseif body:match("^%- ") then
			last = { kind = "item", text = body:sub(3), depth = math.floor(#line:match("^%s*") / 2) }
			table.insert(blocks, last)
		else
			last = { kind = "text", text = body }
			table.insert(blocks, last)
		end
	end
	return blocks
end

-- Draws blocks into a scroll area's content. write(blocks, y, width, links) returns the y below them; reset() starts a page.
local function createWriter(content)
	local lines, bands = {}, {}
	local usedLines, usedBands = 0, 0
	local writer = {}

	local function line(font, text, x, y, width)
		usedLines = usedLines + 1
		local fs = lines[usedLines]
		if not fs then
			fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			fs:SetJustifyH("LEFT")
			fs:SetJustifyV("TOP")
			fs:SetSpacing(3)
			lines[usedLines] = fs
		end
		fs:SetFontObject(font)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
		fs:SetWidth(width)
		fs:SetText(text)
		fs:Show()
		return fs:GetStringHeight(), fs
	end

	local function band(y, height, header)
		usedBands = usedBands + 1
		local t = bands[usedBands]
		if not t then
			t = content:CreateTexture(nil, "BACKGROUND")
			bands[usedBands] = t
		end
		if header then t:SetTexture(1, 0.82, 0, 0.16) else t:SetTexture(1, 1, 1, 0.05) end
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
		t:SetPoint("RIGHT", content, "RIGHT", 0, 0)
		t:SetHeight(height)
		t:Show()
	end

	-- Column widths: each as wide as its widest cell when all fit, else shrunk in proportion, never under 60.
	local function columns(rows, width)
		local wants, total = {}, 0
		for r, row in ipairs(rows) do
			for i, cell in ipairs(row) do
				-- A width of 0 lets the text run on one line, so that it can be measured.
				local _, fs = line(r == 1 and GameFontNormal or GameFontHighlight, inline(cell), 0, 0, 0)
				wants[i] = math.max(wants[i] or 0, fs:GetStringWidth() + 18)
				fs:Hide()
				usedLines = usedLines - 1
			end
		end
		for _, w in ipairs(wants) do total = total + w end
		if total > width then
			local spare, wide = width, 0
			for _, w in ipairs(wants) do if w * width / total < 60 then spare = spare - 60 else wide = wide + w end end
			for i, w in ipairs(wants) do wants[i] = w * width / total < 60 and 60 or math.floor(w * spare / wide) end
		end
		return wants
	end

	function writer.reset()
		for i = 1, usedLines do lines[i]:Hide() end
		for i = 1, usedBands do bands[i]:Hide() end
		usedLines, usedBands = 0, 0
	end

	function writer.write(blocks, y, width, links)
		local before
		for i, block in ipairs(blocks) do
			local kind = block.kind
			if before then y = y + (kind == "head" and 16 or (kind == "item" and (before == "item" or before == "head")) and 4 or before == "head" and 5 or 10) end
			if kind == "table" then
				local widths = columns(block.rows, width)
				for r, row in ipairs(block.rows) do
					local x, height = 0, 0
					for c, w in ipairs(widths) do
						if row[c] and row[c] ~= "" then height = math.max(height, (line(r == 1 and GameFontNormal or GameFontHighlight, inline(row[c], links), x + 6, y + 4, w - 12))) end
						x = x + w
					end
					height = math.max(height, 12) + 8
					if r == 1 or r % 2 == 1 then band(y, height, r == 1) end
					y = y + height
				end
			elseif kind == "item" then
				local x = 6 + block.depth * 16
				line(GameFontNormal, block.depth > 0 and "-" or "\226\128\162", x, y, 12)
				y = y + line(GameFontHighlight, inline(block.text, links), x + 14, y, width - x - 14)
			elseif kind == "head" then
				y = y + line(GameFontNormalLarge, inline(block.text), 0, y, width)
			else
				y = y + line(i == 1 and GameFontNormal or GameFontHighlight, inline(block.text, links), 0, y, width)
			end
			before = kind
		end
		return y
	end
	return writer
end

local function build(panel)
	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(560)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	-- texts: page texts by id. hits: the ids a search found, or nil without one.
	local state = { tree = nil, loading = false, texts = {}, selected = nil, hits = nil }
	local select, refresh

	-----------------------------------------
	-- left: search and the categories

	local searchBox = J.CreateEditBox(body, RAIL_WIDTH - 20)
	searchBox:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -4)
	searchBox.hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	searchBox.hint:SetPoint("LEFT", searchBox, "LEFT", 2, 0)
	searchBox.hint:SetText("Search the Wiki")
	searchBox.hint:SetTextColor(0.6, 0.6, 0.6)

	local rail = J.CreateRail(body, function (id) select(id) end, { top = 30, width = RAIL_WIDTH })

	local none = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	none:SetPoint("TOP", rail, "TOP", 0, -20)
	none:SetWidth(RAIL_WIDTH - 30)
	none:SetText("Nothing found.")

	local function renderRail()
		local tree = state.tree
		if not tree then return end
		local rows = {}
		if state.hits then
			for _, id in ipairs(state.hits) do
				local n = tree.nodes[id]
				local with = n
				while with and not with.icon do with = tree.nodes[with.parent] end
				if n then table.insert(rows, { id = id, name = n.name, icon = with and with.icon, tip = pathOf(tree, id, true) }) end
			end
		else
			local function row(id)
				local n = tree.nodes[id]
				local children = {}
				for _, c in ipairs(n.children) do table.insert(children, row(c)) end
				return { id = id, name = n.name, icon = n.icon, children = children }
			end
			for _, id in ipairs(tree.top) do table.insert(rows, row(id)) end
		end
		rail:Set(rows, state.selected)
		J.SetShown(none, #rows == 0)
	end

	-----------------------------------------
	-- right: the page

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", body, "TOPLEFT", RAIL_WIDTH + 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	local page = J.CreateScrollArea(right)
	page:SetPoint("TOPLEFT", right, "TOPLEFT", 14, -12)
	page:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -30, 10)
	local pc = page.content

	local crumb = pc:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	crumb:SetPoint("TOPLEFT", pc, "TOPLEFT", 0, 0)
	crumb:SetJustifyH("LEFT")
	local title = pc:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	title:SetPoint("TOPLEFT", crumb, "BOTTOMLEFT", 0, -4)
	title:SetJustifyH("LEFT")
	local writer = createWriter(pc)

	local links = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, pc)
		b:SetHeight(20)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		b.text:SetPoint("LEFT", b, "LEFT", 6, 0)
		b.text:SetJustifyH("LEFT")
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		return b
	end)

	local function draw(id, text)
		local tree = state.tree
		local n = tree.nodes[id]
		local width = math.max(200, (page:GetWidth() or 500) - 8)
		links:Reset()
		writer.reset()
		crumb:SetText(pathOf(tree, id, true))
		title:SetWidth(width)
		title:SetText(n.name)
		local y = crumb:GetStringHeight() + 4 + title:GetStringHeight() + 10
		local named = {}
		y = writer.write(parse(text), y, width, named)

		local function linkRows(head, ids)
			if #ids == 0 then return end
			y = writer.write({ { kind = "head", text = head } }, y + 16, width) + 4
			for _, to in ipairs(ids) do
				local b = links:Get()
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", pc, "TOPLEFT", 0, -y)
				b:SetWidth(width)
				b.text:SetText("|cffffd200>|r  " .. tree.nodes[to].name)
				b:SetScript("OnClick", function ()
					J.RememberPlace("server")
					select(to)
				end)
				y = y + 20
			end
		end
		linkRows("Pages", n.children)
		local seen, also = { [id] = true }, {}
		for _, c in ipairs(n.children) do seen[c] = true end
		for _, name in ipairs(named) do
			local to = findLink(tree, id, name)
			if to and not seen[to] then
				seen[to] = true
				table.insert(also, to)
			end
		end
		linkRows("See Also", also)
		page:SetContentHeight(y + 12)
	end

	local function renderPage()
		local tree, id = state.tree, state.selected
		if not tree or not tree.nodes[id] then return end
		page:ScrollToTop()
		if state.texts[id] then
			draw(id, state.texts[id])
			return
		end
		draw(id, "Loading...")
		loadPage(id, function (text, generation)
			if state.tree ~= tree then return end
			if not text then
				if state.selected == id then draw(id, "This page couldn't be loaded. Pick it again in a moment.") end
				return
			end
			-- The files were reloaded: start over.
			if generation ~= tree.generation then refresh() return end
			state.texts[id] = text
			if state.selected == id then draw(id, text) end
		end)
	end

	select = function (id)
		state.selected = id
		renderRail()
		renderPage()
	end

	local function say(text)
		body:Hide()
		status:SetText(text)
		status:Show()
	end

	local function render()
		local tree = state.tree
		if not tree.available then say("The Wiki isn't on this server yet.") return end
		if #tree.order == 0 then say("The Wiki has no pages right now.") return end
		status:Hide()
		body:Show()
		if not tree.nodes[state.selected] then state.selected = tree.top[1] end
		renderRail()
		renderPage()
	end

	-- Asks for the tree (one small answer while it hasn't changed) and draws.
	refresh = function ()
		if not J.serverReady then
			say(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		if state.loading then return end
		state.loading = true
		if not state.tree then say("Loading the Wiki...") end
		loadTree(state.tree, function (tree)
			state.loading = false
			if not tree then
				if not state.tree then say("The Wiki couldn't be loaded. Try again in a moment.") end
				return
			end
			if tree ~= state.tree then
				-- New files: the ids may mean other pages now. The shown page is found again by its place in the tree.
				local path = state.tree and state.selected and pathOf(state.tree, state.selected)
				state.tree, state.texts, state.hits, state.selected = tree, {}, nil, nil
				searchBox:SetText("")
				for _, id in ipairs(tree.order) do
					if path and pathOf(tree, id) == path then state.selected = id break end
				end
			end
			render()
		end)
	end

	searchBox:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function (self) J.SetShown(self.hint, self:GetText() == "") end)
	searchBox:SetScript("OnTextChanged", function (self)
		J.SetShown(self.hint, self:GetText() == "" and not self:HasFocus())
		J.Debounce("tofu-server-search", 0.4, function ()
			local value = searchBox:GetText() or ""
			if #value < 2 then
				if state.hits then
					state.hits = nil
					renderRail()
				end
				return
			end
			search(value, function (hits, generation)
				if (searchBox:GetText() or "") ~= value or not state.tree then return end
				if hits and generation ~= state.tree.generation then refresh() return end
				state.hits = hits or {}
				renderRail()
			end)
		end)
	end)

	-- The Back button. A page is kept by its place in the tree, because a reload of the files gives the ids to other pages.
	J.RegisterPlace("server", {
		get = function ()
			local n = state.tree and state.tree.nodes[state.selected]
			return n and { path = pathOf(state.tree, state.selected), name = n.name } or nil
		end,
		set = function (p)
			local tree = state.tree
			for _, id in ipairs(tree and tree.order or {}) do
				if pathOf(tree, id) == p.path then
					if id ~= state.selected then select(id) end
					return
				end
			end
		end,
	})

	-- The files can change with .reload config while the tab is closed, so each opening asks.
	panel.Render = refresh
	J.On("READY", function () if panel:IsVisible() then refresh() end end)
	J.On("CACHE_RESET", function () state.texts = {} end)
end

Journal.TofuTab("server", {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Book_09",
	build = build,
	onShow = function (p) if p.Render then p.Render() end end,
})
