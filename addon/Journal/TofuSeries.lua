-- Tofu Worldview fork: achievement series and progress toward an achievement, for every tab (core file, claude/cj/core.md). Loads before TofuAccomplish.lua. Server: src/JournalTofuSeries.cpp (ACHN), src/JournalTofuProgress.cpp (ACHP).
--
--   S.Load(done)                 asks for the series once per login; done(true) or done(false). Fires SERIES when they arrive
--   S.lists, S.byId              every series as its ids in order; { [achievement id] = its list }
--   S.Rows(entries, view)        core entries as rows { entry, steps }: of each series only the last step in the view, with its steps in order (steps nil for an achievement in no series)
--   S.LoadAmounts(done)          asks for the progress of every achievement; fires AMOUNTS
--   S.WantAmounts()              the same, at most once a minute
--   S.AmountIn(id, view)         have, need, kind, of, who, together
--   S.Progress(row, view)        a series row's { side, done, total, have, need, who }: steps earned, and the numbers toward the last step when it counts one thing

local J = Journal

local S = { lists = {}, byId = {}, amounts = {} }
J.Series = S

local AMOUNTS_FRESH = 60 -- seconds

-----------------------------------------
-- series

local loaded, waiting = false, nil

function S.Set(lists)
	S.lists, S.byId = lists, {}
	for _, ids in ipairs(lists) do
		for _, id in ipairs(ids) do S.byId[id] = ids end
	end
end

function S.Load(done)
	done = done or function () end
	if loaded then done(true) return end
	if waiting then table.insert(waiting, done) return end
	waiting = { done }
	J.Request("ACHN", nil, function (result)
		if result then
			local lists = {}
			for _, r in ipairs(result.rows) do
				local ids = {}
				for _, id in ipairs(r) do table.insert(ids, tonumber(id)) end
				if #ids > 1 then table.insert(lists, ids) end
			end
			loaded = true
			S.Set(lists)
		end
		local list = waiting or {}
		waiting = nil
		for _, fn in ipairs(list) do fn(loaded) end
		if loaded then J.Fire("SERIES") end
	end)
end

J.On("READY", function () S.Load() end)

local function fits(step, entry)
	return not step.faction or not entry.faction or step.faction == entry.faction
end

function S.Rows(entries, view)
	local byId, rows = {}, {}
	for _, e in ipairs(entries) do
		if J.InView(e, view) then byId[e.id] = e end
	end
	for _, e in ipairs(entries) do
		if byId[e.id] == e then
			local ids = S.byId[e.id]
			local steps, last, passed = nil, true, false
			if ids then
				steps = {}
				for _, id in ipairs(ids) do
					local step = byId[id]
					if step and fits(step, e) then
						if passed then last = false break end
						table.insert(steps, step)
					end
					if id == e.id then passed = true end
				end
				if #steps < 2 then steps = nil end
			end
			if last then table.insert(rows, { entry = e, steps = steps }) end
		end
	end
	return rows
end

-----------------------------------------
-- progress by view (src/JournalTofuProgress.cpp): { [achievement id] = { kind, need, of, best = { C, A, H, E }, who = { A, H, E } (guid of that best character), together = { C, A, H, E }, needs = { A, H } } }. needs only where each faction is asked for another number (every bounty target there is now). Best is the furthest single character, the only one that can complete it; together the union of what the view's characters have (mounts, quests, a list's criteria), a counter's best for a counter.

function S.LoadAmounts(done)
	J.Request("ACHP", nil, function (result)
		if result then
			local out = {}
			for _, r in ipairs(result.rows) do
				local n = function (i) return tonumber(r[i]) or 0 end
				out[n(1)] = { kind = tostring(r[2] or "N"), need = math.max(1, n(3)), of = math.max(1, n(4)),
					best = { C = n(5), A = n(6), H = n(8), E = n(10) }, who = { A = n(7), H = n(9), E = n(11) },
					together = { C = n(5), A = n(12), H = n(13), E = n(14) },
					needs = r[16] and { A = math.max(1, n(15)), H = math.max(1, n(16)) } or nil }
			end
			S.amounts = out
			J.Fire("AMOUNTS")
		end
		if done then done() end
	end)
end

local asked
function S.WantAmounts()
	local now = GetTime()
	if asked and now - asked < AMOUNTS_FRESH then return end
	asked = now
	S.LoadAmounts()
end

-- have, need, kind, of, who, together: the furthest character's progress in the view (have capped at need), its guid (0 for the viewer's own), and the view's characters together.
function S.AmountIn(id, view)
	local a = S.amounts[id]
	if not a then return nil end
	local who = view ~= "C" and a.who[view] or 0
	local need = a.needs and a.needs[view == "C" and J.OwnFaction() or view] or a.need
	return math.min(a.best[view] or 0, need), need, a.kind, a.of, who, a.together[view] or 0
end

-- On the account view, a last step only one faction has shows the other faction's way to it.
function S.Progress(row, view)
	local e, side = row.entry, view
	if view == "E" and J.AchievementState(e, view) == "half" then side = e.by and e.by.A and "H" or "A" end
	local p = { side = side, done = 0, total = #row.steps }
	for _, step in ipairs(row.steps) do
		if J.CountIn(step, side) > 0 then p.done = p.done + 1 end
	end
	local have, need, _, of, who = S.AmountIn(e.id, side)
	if have and of == 1 and need > 1 then p.have, p.need, p.who = have, need, who end
	return p
end

-- What each step asks for, when that number grows along the series; else nil.
function S.Needs(steps)
	local out, before = {}, 0
	for i, step in ipairs(steps) do
		local a = S.amounts[step.id]
		local need = a and a.of == 1 and a.need or i == 1 and 1
		if not need or need < before then return nil end
		out[i], before = need, need
	end
	return out[#out] > out[1] and out or nil
end
