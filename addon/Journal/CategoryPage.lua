-- Tofu Worldview fork, core file (claude/cj/core/category-page.md): what a page with ranked categories shows, the same on every tab. Loads after Widgets.lua. Test: tools/category_page_test.lua.
--
-- The rule (Chris, 2026-12-26): a category lists only what is filed in it directly, never what is in its subcategories, and its heading counts that list. One with nothing of its own shows a bar for each subcategory, and its heading counts them all. The sidebar's hover always counts the whole branch.
-- A subcategory with fewer than two entries folds into its parent, and an empty one is left out. Both go by every entry there is, so the tree is the same whatever the view or the Filter; a category with nothing in the view is left out too.

local J = Journal

-- J.BuildCategories(top, opts): top = { { id, name, icon, tip, list = { entries }, children = { the same } } }, changed in place.
--   opts.keep(entry)   whether the view lists an entry (all without it)
--   opts.count(list)   done, total of a list of entries
--   opts.unit(entry)   entries with the same answer are one for the folding, as both factions' versions of an achievement (each is one without it)
-- Returns the top categories to show, a table of the shown ones by id, and a table that gives for every id, folded and left out ones too, the shown category it is found in (nil when none is). A shown category gets done and total (the whole branch, for the sidebar) and ownDone and ownTotal (its own list).
function J.BuildCategories(top, opts)
	local byId, home = {}, {}

	local function units(c, seen)
		local n = 0
		for _, e in ipairs(c.list) do
			local key = opts.unit and opts.unit(e) or e
			if not seen[key] then seen[key], n = true, n + 1 end
		end
		for _, child in ipairs(c.children) do n = n + units(child, seen) end
		return n
	end
	local function everything(c, out)
		for _, e in ipairs(c.list) do table.insert(out, e) end
		for _, child in ipairs(c.children) do everything(child, out) end
		return out
	end
	-- Whatever was found in one category is now found in another.
	local function send(from, to)
		for id, at in pairs(home) do if at == from then home[id] = to end end
	end

	local function fold(c)
		c.list, c.children = c.list or {}, c.children or {}
		home[c.id] = c.id
		local kept = {}
		for _, child in ipairs(c.children) do
			fold(child)
			if units(child, {}) < 2 then
				everything(child, c.list)
				send(child.id, c.id)
			else
				table.insert(kept, child)
			end
		end
		c.children = kept
	end

	-- Keeps what the view lists, and counts it.
	local function show(c, parent)
		local list = {}
		for _, e in ipairs(c.list) do if not opts.keep or opts.keep(e) then table.insert(list, e) end end
		c.list = list
		local children = {}
		for _, child in ipairs(c.children) do if show(child, c) then table.insert(children, child) end end
		c.children = children
		if #list == 0 and #children == 0 then
			c.left, c.parent = true, parent
			return false
		end
		c.ownDone, c.ownTotal = opts.count(list)
		c.done, c.total = opts.count(everything(c, {}))
		byId[c.id] = c
		return true
	end

	local shown, all = {}, {}
	local function note(c)
		all[c.id] = c
		for _, child in ipairs(c.children) do note(child) end
	end
	for _, c in ipairs(top) do
		fold(c)
		note(c)
	end
	for _, c in ipairs(top) do if show(c) then table.insert(shown, c) end end
	for id, at in pairs(home) do
		local c = all[at]
		while c and c.left do c = c.parent end
		home[id] = c and c.id or nil
	end
	return shown, byId, home
end

-- J.CategoryPage(c): what the page of a category from J.BuildCategories shows: its own entries, or nil and its subcategories, which the page draws as bars; then the done and total of its heading.
function J.CategoryPage(c)
	if #c.list > 0 then return c.list, nil, c.ownDone, c.ownTotal end
	return nil, c.children, c.done, c.total
end
