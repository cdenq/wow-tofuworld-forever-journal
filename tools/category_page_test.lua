-- Core's rule for category pages (addon/Journal/CategoryPage.lua): folding, what a page shows, counts, and where a folded or hidden category is found. Run: lua tools/category_page_test.lua addon/Journal (Lua 5.1 or later); expected: category page test OK.
Journal = {}
dofile((arg and arg[1] or "addon/Journal") .. "/CategoryPage.lua")
local J = Journal

local function entry(id, view, done, pair) return { id = id, view = view, done = done, pair = pair } end
local function cat(id, list, children) return { id = id, name = id, list = list or {}, children = children or {} } end
local function build(top, view)
	return J.BuildCategories(top, {
		keep = function (e) return not e.view or not view or e.view == view end,
		count = function (list) local n = 0 for _, e in ipairs(list) do if e.done then n = n + 1 end end return n, #list end,
		unit = function (e) return e.pair or e.id end,
	})
end
local function names(list) local t = {} for _, c in ipairs(list or {}) do table.insert(t, tostring(c.id)) end return table.concat(t, " ") end
local function tree()
	return {
		cat("top", { entry(1, nil, true) }, {
			cat("one", { entry(2) }),                                                                  -- folds
			cat("pair", { entry(3, "A", nil, "p"), entry(4, "H", nil, "p") }),                         -- folds: one achievement for each faction
			cat("two", { entry(5, "A", true), entry(6, "H") }),
			cat("empty"),
		}),
		cat("bars", nil, { cat("x", { entry(7), entry(8, nil, true) }), cat("deep", nil, { cat("deeper", nil, { cat("deepest", { entry(9) }) }) }), cat("y", nil, { cat("y1", { entry(10), entry(11) }) }) }),
		cat("alliance", nil, { cat("only", { entry(12, "A"), entry(13, "A") }) }),
		cat("nothing"),
	}
end

local top, byId, home = build(tree())
assert(names(top) == "top bars alliance", "the top: " .. names(top))
local list, bars, done, total = J.CategoryPage(byId.top)
assert(names(list) == "1 2 3 4" and not bars and done == 1 and total == 4, "a page lists its own and what folded: " .. names(list))
assert(byId.top.done == 2 and byId.top.total == 6 and names(byId.top.children) == "two", "the branch's count")
assert(home.one == "top" and home.pair == "top" and home.empty == "top" and home.two == "two" and home.nothing == nil, "where they are found")
-- "deepest" has one entry, so it folds up to bars, which then has something of its own
list, bars, done, total = J.CategoryPage(byId.bars)
assert(names(list) == "9" and not bars and total == 1 and byId.bars.total == 5 and home.deepest == "bars" and home.deeper == "bars" and home.deep == "bars", "folding over several levels")
list, bars, done, total = J.CategoryPage(byId.y)
assert(not list and names(bars) == "y1" and done == 0 and total == 2, "a page with nothing of its own shows bars and the branch's count")

top, byId, home = build(tree(), "H")
assert(names(top) == "top bars" and byId.two and #byId.two.list == 1 and not byId.only and home.only == nil and home.two == "two", "a view hides, and never folds more")
top, byId, home = build({ cat("a", { entry(1) }, { cat("b", { entry(2, "A"), entry(3, "A") }) }) }, "H")
assert(home.b == "a" and not byId.b, "one with nothing in the view is found in its parent")
print("category page test OK")
