-- The sidebar of the Collections pages (CollectionTree.lua): every category the generated SQL writes is on its page, each entry is counted where it should be in all three orders, and a group of one category gives way to it. Run: lua tools/collection_tree_test.lua addon/Journal (Lua 5.1 or later; the core doc's Testing section has the runner).
local dir = arg and arg[1] or "addon/Journal"
bit = bit or { band = function (a, b)
	local out, p = 0, 1
	while a > 0 and b > 0 do
		if a % 2 == 1 and b % 2 == 1 then out = out + p end
		a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
	end
	return out
end }
JournalCharDB = {}
local progression = true
local list = {}
Journal = {
	HELLO_PROGRESSION = 1, Has = function () return progression end,
	KINDS = { mounts = { name = "Mounts" }, pets = { name = "Pets" }, toys = { name = "Toys" }, consumables = { name = "Consumables" }, appearance = { name = "Tabards and Shirts" }, curiosities = { name = "Curiosities" }, fish = { name = "Trophy Fish" } },
	SOURCE = { { bit = 1, name = "Vendor" }, { bit = 2, name = "Drop" }, { bit = 0x1000, name = "Guild Vendor" } },
	EachListed = function (_, _, fn) for _, e in ipairs(list) do fn(e, e.mine) end end,
}
local J = Journal
assert(loadfile(dir .. "/CollectionTree.lua"))()

local errors = 0
local function check(what, ok) if not ok then errors = errors + 1 print("ERROR " .. what) end end

-- The SQL's keys, and no id used twice on a page.
local letters = { M = "mounts", P = "pets", T = "toys", K = "consumables", A = "appearance", U = "curiosities", F = "fish" }
local keys, used = {}, {}
for kind, groups in pairs(J.COLLECTION_TYPES) do
	keys[kind], used[kind] = {}, {}
	local function add(c, key)
		check(kind .. ": category " .. key .. " twice", not keys[kind][key])
		check(kind .. ": " .. key .. " has no name or icon", type(c[2]) == "string" and type(c[3]) == "string")
		keys[kind][key] = c[4] and "group" or "leaf"
	end
	for _, g in ipairs(groups) do
		add(g, g[1])
		for _, c in ipairs(g[4] or {}) do add(c, c[1]) end
	end
end
local rows, moved = 0, {}
-- The items of Curiosities and Trophy Fish (tools/build_curiosities.py): on no other page, so a row of Toys or Consumables for one files nothing.
for line in io.lines(dir .. "/../../data/sql/db-world/updates/mod_forever_journal_tofu_collections_2026_12_26_01.sql") do
	local item, letter, key = line:match("^%((%d+), '([UFA])', '([%w%-]+)', '")
	if item then
		check("item " .. item .. " is on two pages", not moved[item])
		moved[item] = true
		check(letters[letter] .. ": item " .. item .. " is filed under " .. key .. ", which is not a category of the page", keys[letters[letter]][key] == "leaf")
		used[letters[letter]][key] = true
	end
end
check("no rows read from the curiosities SQL", moved["4984"] and moved["6292"])
for line in io.lines(dir .. "/../../data/sql/db-world/updates/mod_forever_journal_tofu_collections_2026_12_26_00.sql") do
	local letter, id, key = line:match("^%('(%u)', (%d+), '([%w%-]+)'%)")
	if letter and (letter == "M" or letter == "P" or not moved[id]) then
		rows = rows + 1
		if keys[letters[letter]][key] ~= "leaf" and not used[letters[letter]][key] then check(letters[letter] .. ": the SQL files under " .. key .. ", which is not a category of the page", false) end
		used[letters[letter]][key] = true
	end
end
check("no rows read from the SQL", rows > 5000)
for kind, all in pairs(keys) do
	for key, what in pairs(all) do if what == "leaf" and key ~= "other" and not used[kind][key] then check(kind .. ": nothing is filed under " .. key, false) end end
end

list = {
	{ id = 1, category = "wolf", sources = 1, era = 0, mine = true }, { id = 2, category = "cat", sources = 3, era = 8 }, { id = 3, category = "-", sources = 0, era = 0 },
	{ id = 4, category = "drake", sources = 0x1000, era = 13, mine = true }, { id = 5, category = "nonsense", sources = 2, era = 18 }, { id = 6, sources = 1, era = 12 },
}
local function names(tree) local out = {} for _, r in ipairs(tree) do table.insert(out, r.name .. " " .. r.done .. "/" .. r.total) end return table.concat(out, "; ") end
local tree, byId = J.CollectionTree("mounts", "T", {})
check("by type: " .. names(tree), names(tree) == "All Mounts 2/6; Wolves, Cats, and Bears 1/2; Drakes 1/1; Miscellaneous 0/3")
check("a group's categories", #tree[2].children == 2 and tree[2].children[1].id == "T:wolf" and byId["T:cat"].total == 1 and not tree[3].children)
tree = J.CollectionTree("mounts", "S", {})
check("by source: " .. names(tree), names(tree) == "All Mounts 2/6; Vendor 1/3; Drop 0/2; Guild Vendor 1/1; No Known Source 0/1")
tree = J.CollectionTree("mounts", "E", {})
check("by expansion: " .. names(tree), names(tree) == "All Mounts 2/6; Classic 1/1; The Burning Crusade 0/2; Wrath of the Lich King 1/2; No Known Source 0/1")
for _, order in ipairs({ "T", "S", "E" }) do
	local _, ids = J.CollectionTree("mounts", order, {})
	for id, row in pairs(ids) do
		local n = 0
		for _, e in ipairs(list) do if J.InCategory("mounts", id, e) then n = n + 1 end end
		check(id .. " lists " .. n .. ", its row counts " .. row.total, n == row.total)
	end
	for _, e in ipairs(list) do check("the home of entry " .. e.id .. " by " .. order, ids[J.CategoryHome("mounts", order, e)] and J.InCategory("mounts", J.CategoryHome("mounts", order, e), e)) end
end
check("the default order", J.CollectionOrder("mounts") == "T")
J.CollectionChoice("mounts").order = "E"
check("the picked order", J.CollectionOrder("mounts") == "E" and J.CollectionOrder("pets") == "T")
progression = false
check("by expansion on a server without progression", J.CollectionOrder("mounts") == "T")
print(errors == 0 and "collection tree test OK" or errors .. " error(s)")
