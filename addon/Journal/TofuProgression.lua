-- Tofu Worldview fork: the Progression sub-tab of Accomplishments (claude/cj/achievements.md): how far each class got on Progression (mod-challenge-modes, mod-individual-progression). Shared parts: TofuAccomplish.lua; data, class list, and plates: TofuChallenges.lua. Server prefix CHL.
--
-- Only characters that took Progression count: the others are held at the last tier by the server, which says nothing about what they did. The tier names are the server's (mod-individual-progression-announce).

local J = Journal
local A = J.Accomplish

local KEY = "progression"

-- The furthest character of a class on Progression in a view, or nil.
local function best(data, view, class)
	local out
	for _, c in ipairs(A.CharactersOf(data, view, class)) do
		if c.tier >= 0 and (not out or c.tier > out.tier) then out = c end
	end
	return out
end

-- The steps, every tier but the start; every class with how many it reached; and the label from it.
local function classTree(data, view, selected)
	local steps = {}
	for _, t in ipairs(data.tiers) do if t.tier > 0 then table.insert(steps, t) end end
	local tree, picked = A.ClassTree(view, selected, function (class)
		local c = best(data, view, class)
		local done = 0
		for _, t in ipairs(steps) do if c and t.tier <= c.tier then done = done + 1 end end
		return done, #steps
	end)
	Journal.SetTabProgress(KEY, tree[1].done, tree[1].total, "Progression tiers reached" .. (view == "C" and "." or ", the furthest character of each class."))
	return tree, picked, steps
end

J.ProvideProgress(KEY, function (fresh)
	A.SharedChallenges(fresh, function (d) if d and d.on and d.byIndex[A.PROGRESSION] then classTree(d, J.ViewFor(KEY), A.ALL) end end)
end)

local function build(panel)
	local db = JournalCharDB.tofuProgression or {}
	JournalCharDB.tofuProgression = db
	local page = A.CreatePage(panel)
	local body = page.body
	local data
	local render
	local bar = A.CreateTopBar(body, KEY, function () render() end)
	local rail = A.CreateRail(body, function (id)
		db.class = id
		render()
	end)
	local stage = A.CreateStage(body, rail)
	local list = A.CreateList(stage, { plate = A.PLATE, mini = A.MINI, header = A.HEADER, bars = A.BARS, note = A.NOTE })

	local function tierName(tier)
		local name = ""
		for _, t in ipairs(data.tiers) do if t.tier <= tier then name = t.name end end
		return name
	end

	render = function (keepScroll)
		if not page.Ready() then return end
		if not data then page.Say("Loading progression...") return end
		local mode = data.byIndex[A.PROGRESSION]
		if not data.on or not mode then page.Say("Progression is off on this server.") return end
		page.Show()
		bar.Update()
		local view = bar.view()
		local tree, selected, steps = classTree(data, view, db.class or A.ALL)
		local items = {}
		A.AddTakeRows(items, data, { mode }, function () panel.Load() end)
		if selected == A.ALL then
			table.insert(items, { kind = "header", height = 26, text = "Progression by Class", gap = 4 })
			for i = 2, #tree do
				local class = tree[i]
				local c = best(data, view, class.id)
				table.insert(items, { kind = "mini", height = 48, gap = 2, spec = {
					name = class.name, description = c and (c.name .. ": " .. tierName(c.tier)) or "No character on Progression", icon = class.icon, iconCoords = class.coords, noShield = true,
					done = class.total > 0 and class.done == class.total, tag = c and (class.done .. " / " .. class.total) or "",
					click = function ()
						db.class = class.id
						render()
					end,
				} })
			end
		else
			local c = best(data, view, selected)
			local state = c and (c.dead and "dead" or "active") or nil
			local spec = A.ChallengeSpec(data, mode, state, c and { c } or {})
			table.insert(items, { kind = "plate", spec = spec, height = A.PlateHeight(spec, list.Width()), gap = 4 })
			local done = 0
			for _, t in ipairs(steps) do if c and t.tier <= c.tier then done = done + 1 end end
			table.insert(items, { kind = "bars", height = 32, gap = 4, bars = { { text = c and c.name or "Nobody yet", done = done, total = #steps } } })
			local previous = data.tiers[1]
			for _, t in ipairs(steps) do
				local reached = c ~= nil and t.tier <= c.tier
				table.insert(items, { kind = "mini", height = 48, gap = 2, spec = {
					name = t.name, description = previous and ("Goal: " .. previous.next) or "", done = reached, noShield = true,
					icon = t.tier >= 13 and "Interface\\Icons\\Achievement_Boss_LichKing" or t.tier >= 8 and "Interface\\Icons\\Achievement_Boss_Illidan" or "Interface\\Icons\\Achievement_Boss_Ragnaros",
					tag = "Tier " .. t.tier,
				} })
				previous = t
			end
		end
		rail:Set(tree, selected)
		list:Set(items, keepScroll)
	end

	panel.Load = function ()
		if not page.Ready() then return end
		A.ReportTop()
		render(true)
		A.LoadChallenges(function (d)
			if not d then
				if not data then page.Say("The progression couldn't be loaded. Try again in a moment.") end
				return
			end
			data = d
			if panel:IsVisible() then render(true) end
		end)
	end
	J.On("READY", function () if panel:IsVisible() then panel.Load() end end)
end

Journal.TofuTab(KEY, {
	enabled = true,
	icon = "Interface\\Icons\\Achievement_Zone_Northrend_01",
	build = build,
	onShow = function (p) if p.Load then p.Load() end end,
})
