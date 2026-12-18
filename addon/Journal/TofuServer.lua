-- Tofu Worldview fork: the Server tab (batch dec18-journal, T9). Server prefix SRV (src/JournalTofuServer.cpp).
--
-- Kreemo's "What's new in Azeroth?" pages (mod-tofu-innkeeper), read from the menu Kreemo has loaded, so the tab and Kreemo always say the same thing. Left: the categories (click to open or close) and their pages, with a search box over labels and text. Right: the page, Kreemo's paragraph in gold and what changed from stock below it in white; a category page lists its pages as links.

local J = Journal

local ROW_HEIGHT = 18
local INDENT = 12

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

-- The tree: SRVT. Returns { available, generation, root, nodes = { [id] = { id, parent, label, children } }, order = { ids depth first } }.
local function loadTree(done)
	J.Request("SRVT", nil, function (result)
		if not result then done(nil) return end
		local meta = result.meta
		local tree = {
			available = tonumber(meta[2]) == 1, generation = tonumber(meta[3]) or 0, root = tonumber(meta[4]) or 0,
			nodes = {}, order = {}, top = {},
		}
		for _, r in ipairs(result.rows) do
			local kind, id, parent, label = split(r[1], 4)
			id, parent = tonumber(id), tonumber(parent) or 0
			if kind == "N" and id then
				local n = { id = id, parent = parent, label = J.Unescape(label or "-"), children = {} }
				tree.nodes[id] = n
				table.insert(tree.order, id)
			end
		end
		for _, id in ipairs(tree.order) do
			local n = tree.nodes[id]
			local p = tree.nodes[n.parent]
			if p then table.insert(p.children, id) elseif id ~= tree.root then table.insert(tree.top, id) end
		end
		-- With the What's new page as the root, the tab's top level is its pages.
		if tree.nodes[tree.root] then tree.top = tree.nodes[tree.root].children end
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

-- Search: SRVS. done({ [id] = true }, generation).
local function search(text, done)
	-- ':' separates fields and '|' is refused in chat messages.
	text = text:gsub("[:;|]", " "):sub(1, 60)
	J.Request("SRVS", { text }, function (result)
		if not result then done(nil) return end
		local hits = {}
		for _, r in ipairs(result.rows) do
			local id = tonumber(r[1])
			if id then hits[id] = true end
		end
		done(hits, tonumber(result.meta[2]) or 0)
	end, true)
end

local function setShown(f, shown) if shown then f:Show() else f:Hide() end end

local function build(panel)
	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(560)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	local state = { tree = nil, loading = false, pages = {}, open = {}, selected = nil, hits = nil }

	-----------------------------------------
	-- left: search and the page list

	local left = J.CreateInset(body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(250)

	local searchBox = J.CreateEditBox(left, 206)
	searchBox:SetPoint("TOPLEFT", left, "TOPLEFT", 14, -8)
	searchBox.hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	searchBox.hint:SetPoint("LEFT", searchBox, "LEFT", 2, 0)
	searchBox.hint:SetText("Search the pages")
	searchBox.hint:SetTextColor(0.6, 0.6, 0.6)

	local list = J.CreateScrollArea(left)
	list:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -34)
	list:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -26, 6)
	local lc = list.content

	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, lc)
		b:SetHeight(ROW_HEIGHT)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetPoint("LEFT", b, "LEFT", 0, 0)
		b.text:SetPoint("RIGHT", b, "RIGHT", -2, 0)
		b.text:SetJustifyH("LEFT")
		b.text:SetWordWrap(false)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b.sel = b:CreateTexture(nil, "BACKGROUND")
		b.sel:SetAllPoints(b)
		b.sel:SetTexture(1, 0.82, 0, 0.18)
		return b
	end)

	-----------------------------------------
	-- right: the page

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

	local page = J.CreateScrollArea(right)
	page:SetPoint("TOPLEFT", right, "TOPLEFT", 14, -12)
	page:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -30, 10)
	local pc = page.content

	local crumb = pc:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	crumb:SetPoint("TOPLEFT", pc, "TOPLEFT", 0, 0)
	crumb:SetJustifyH("LEFT")
	local title = pc:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	title:SetJustifyH("LEFT")
	local lore = pc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	lore:SetJustifyH("LEFT")
	lore:SetSpacing(3)
	local plain = pc:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	plain:SetJustifyH("LEFT")
	plain:SetSpacing(3)
	local linksHead = pc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	linksHead:SetJustifyH("LEFT")

	local links = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, pc)
		b:SetHeight(20)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		b.text:SetPoint("LEFT", b, "LEFT", 12, 0)
		b.text:SetJustifyH("LEFT")
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		return b
	end)

	local renderList, renderPage, select, refresh

	local function pathOf(id)
		local out, n = {}, state.tree and state.tree.nodes[id]
		while n and n.id ~= state.tree.root do
			table.insert(out, 1, n)
			n = state.tree.nodes[n.parent]
		end
		return out
	end

	-- A node is shown in the list while every ancestor is open, or, while searching, when it or a page under it matches.
	local function matches(id)
		if not state.hits then return true end
		if state.hits[id] then return true end
		for _, c in ipairs(state.tree.nodes[id].children) do
			if matches(c) then return true end
		end
		return false
	end

	renderList = function ()
		rows:Reset()
		local tree = state.tree
		if not tree then return end
		local width = math.max(100, (list:GetWidth() or 220) - 4)
		local y = 0
		local function add(id, depth, isOverview)
			local n = tree.nodes[id]
			local b = rows:Get()
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", lc, "TOPLEFT", depth * INDENT, y)
			b:SetWidth(width - depth * INDENT)
			local hasChildren = not isOverview and #n.children > 0
			local open = state.open[id] or (state.hits ~= nil)
			local label = isOverview and "Overview" or n.label
			if hasChildren then
				label = (open and "|cffffd200-|r " or "|cffffd200+|r ") .. label
			end
			b.text:SetText(label)
			if depth == 0 then b.text:SetFontObject(GameFontNormal) else b.text:SetFontObject(GameFontHighlightSmall) end
			if state.hits and state.hits[id] and not isOverview then
				b.text:SetTextColor(0.4, 1, 0.4)
			elseif depth == 0 then
				b.text:SetTextColor(1, 0.82, 0)
			else
				b.text:SetTextColor(1, 1, 1)
			end
			setShown(b.sel, state.selected == id)
			b:SetScript("OnClick", function ()
				if hasChildren and state.selected == id then state.open[id] = not state.open[id] elseif hasChildren then state.open[id] = true end
				select(id)
			end)
			y = y - ROW_HEIGHT
			if hasChildren and open then
				for _, c in ipairs(n.children) do
					if matches(c) then add(c, depth + 1) end
				end
			end
		end
		if tree.nodes[tree.root] and not state.hits then add(tree.root, 0, true) end
		for _, id in ipairs(tree.top) do
			if matches(id) then add(id, 0) end
		end
		list:SetContentHeight(-y + 4)
	end

	local function layoutPage(id, text)
		local tree = state.tree
		local n = tree.nodes[id]
		local width = math.max(200, (page:GetWidth() or 500) - 8)
		links:Reset()
		local path = pathOf(id)
		local names = {}
		for i = 1, #path - 1 do table.insert(names, path[i].label) end
		crumb:SetText(#names > 0 and table.concat(names, "  >  ") or "What's new in Azeroth?")
		title:ClearAllPoints()
		title:SetPoint("TOPLEFT", crumb, "BOTTOMLEFT", 0, -4)
		title:SetWidth(width)
		title:SetText(id == tree.root and "What's new in Azeroth?" or n.label)

		-- Kreemo's paragraph, then what changed from stock (the pages put a blank line between them).
		local first, rest = text, ""
		local cut = text:find("\n%s*\n")
		if cut then
			first = text:sub(1, cut - 1)
			rest = text:sub(cut):gsub("^%s+", "")
		end
		lore:ClearAllPoints()
		lore:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
		lore:SetWidth(width)
		lore:SetText(first)
		local y = -(crumb:GetStringHeight() + 4 + title:GetStringHeight() + 10 + lore:GetStringHeight())
		plain:ClearAllPoints()
		plain:SetWidth(width)
		plain:SetPoint("TOPLEFT", pc, "TOPLEFT", 0, y - 12)
		plain:SetText(rest)
		setShown(plain, rest ~= "")
		if rest ~= "" then y = y - 12 - plain:GetStringHeight() end

		if #n.children > 0 then
			y = y - 18
			linksHead:ClearAllPoints()
			linksHead:SetPoint("TOPLEFT", pc, "TOPLEFT", 0, y)
			linksHead:SetText(id == tree.root and "Categories" or "Pages")
			linksHead:Show()
			y = y - 20
			for _, c in ipairs(n.children) do
				local b = links:Get()
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", pc, "TOPLEFT", 0, y)
				b:SetWidth(width)
				b.text:SetText("|cffffd200>|r  " .. tree.nodes[c].label)
				b:SetScript("OnClick", function ()
					state.open[id] = true
					select(c)
				end)
				y = y - 20
			end
		else
			linksHead:Hide()
		end
		page:SetContentHeight(-y + 12)
		page:ScrollToTop()
	end

	renderPage = function ()
		local tree, id = state.tree, state.selected
		if not tree or not id or not tree.nodes[id] then return end
		local text = state.pages[id]
		if text then
			layoutPage(id, text)
			return
		end
		layoutPage(id, "Loading...")
		loadPage(id, function (t, generation)
			if not t then return end
			if generation ~= tree.generation then
				-- Kreemo's menu was reloaded: start over.
				refresh()
				return
			end
			state.pages[id] = t
			if state.selected == id and state.tree == tree then layoutPage(id, t) end
		end)
	end

	select = function (id)
		state.selected = id
		for _, n in ipairs(pathOf(id)) do
			if n.id ~= id then state.open[n.id] = true end
		end
		renderList()
		renderPage()
	end

	local function render()
		if not J.serverReady then
			body:Hide()
			status:SetText(J.noServer and "The journal's server part isn't answering." or "Loading...")
			status:Show()
			return
		end
		local tree = state.tree
		if not tree then
			body:Hide()
			status:SetText("Loading the server's pages...")
			status:Show()
			if state.loading then return end
			state.loading = true
			loadTree(function (t)
				state.loading = false
				if not t then
					status:SetText("The server's pages couldn't be loaded. Try again in a moment.")
					return
				end
				if not state.generation or state.generation ~= t.generation then
					-- A new menu: node ids may mean other pages now.
					state.pages, state.open, state.hits = {}, {}, nil
					state.selected = nil
				end
				state.generation = t.generation
				state.tree = t
				render()
			end)
			return
		end
		if not tree.available then
			body:Hide()
			status:SetText("Kreemo's pages aren't on this server.")
			status:Show()
			return
		end
		if #tree.order == 0 then
			body:Hide()
			status:SetText("Kreemo has no pages to show right now.")
			status:Show()
			return
		end
		status:Hide()
		body:Show()
		if not state.selected or not tree.nodes[state.selected] then
			state.selected = tree.nodes[tree.root] and tree.root or tree.top[1]
		end
		renderList()
		renderPage()
	end

	refresh = function ()
		state.tree = nil
		render()
	end

	searchBox:SetScript("OnEditFocusGained", function (self) self.hint:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function (self) setShown(self.hint, self:GetText() == "") end)
	searchBox:SetScript("OnTextChanged", function (self)
		local value = self:GetText() or ""
		J.Debounce("tofu-server-search", 0.4, function ()
			if value ~= (searchBox:GetText() or "") then return end
			if #value < 2 then
				state.hits = nil
				renderList()
				return
			end
			search(value, function (hits, generation)
				if (searchBox:GetText() or "") ~= value or not state.tree then return end
				if generation ~= state.tree.generation then refresh() return end
				state.hits = hits or {}
				renderList()
			end)
		end)
	end)

	panel.Render = function ()
		-- Kreemo's menu can change with .reload config while the tab is closed: ask for the tree each time it opens (pages stay cached while the generation is the same).
		if not state.loading then state.tree = nil end
		render()
	end

	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("CACHE_RESET", function ()
		state.pages = {}
	end)
end

Journal.TofuTab("server", {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Book_09",
	build = build,
	onShow = function (p) if p.Render then p.Render() end end,
})
