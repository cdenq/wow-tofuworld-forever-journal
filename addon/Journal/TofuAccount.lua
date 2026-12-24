-- Tofu Worldview fork: account-wide progress, client side (claude/cj/core.md, Account data). Server side: src/JournalAccount.h and .cpp.
--
-- Data only: the roster of the account's characters and who has one entry. How a tab draws and counts it is in Widgets.lua (completion views, done states, filters, totals) and the tab's own file.
--
--   J.Account.Roster(function (roster) end)    -- roster.list (the viewer first), roster.byGuid; nil when the server didn't answer
--   J.Account.Character(guid)                  -- { guid, name, race, class, gender, level, team, stage, online } from the last roster, or nil
--   J.Account.Name(guid)                       -- that character's name, or nil
--   J.Account.InView(guid, view)               -- whether that character's records count in a view ("C", "E", "A", "H"; nil is "E")
--   J.Account.Who(kind, id, function (list) end, view) -- every character of the view that has the entry, earliest first: { guid, date, name }; date 0 = not kept
--   J.Account.Fill(entry, list)                -- sets an entry's doneHere, first, and by from a Who list of the whole account; returns the entry
--   J.Account.Refresh()                        -- forget the roster (it is asked for again at the next call)
--
-- kind is the server's letter: A achievement, Q quest, T title, S spell, K kill, L love, G gear seen, U used, H held, N lore, B book, P ganker, O world PvP objective, M arena games, W arena wins, R arena rank, D duel honor, V PvP figure, Y achievement copied by Sync.

local J = Journal

local Account = {}
J.Account = Account

local roster = nil
local waiting = nil

local function parseRoster(result)
	if not result then return nil end
	local out = { list = {}, byGuid = {} }
	for _, r in ipairs(result.rows) do
		if r[1] == "C" then
			local c = {
				guid = tonumber(r[2]) or 0, name = J.Unescape(tostring(r[3] or "")), race = tonumber(r[4]) or 0, class = tonumber(r[5]) or 0,
				gender = tonumber(r[6]) or 0, level = tonumber(r[7]) or 0, team = tonumber(r[8]) or 0, stage = tonumber(r[9]) or 0, online = tonumber(r[10]) == 1,
			}
			table.insert(out.list, c)
			out.byGuid[c.guid] = c
		end
	end
	return out
end

function Account.Roster(done)
	if roster then
		if done then done(roster) end
		return
	end
	if waiting then
		if done then table.insert(waiting, done) end
		return
	end
	waiting = { done }
	J.Request("ACCT", nil, function (result)
		roster = parseRoster(result)
		local callbacks = waiting
		waiting = nil
		for _, cb in ipairs(callbacks) do cb(roster) end
	end)
end

function Account.Refresh()
	roster = nil
end

function Account.Character(guid)
	return roster and roster.byGuid[tonumber(guid) or 0] or nil
end

function Account.Name(guid)
	local c = Account.Character(guid)
	return c and c.name or nil
end

function Account.InView(guid, view)
	if view == nil or view == "E" then return true end
	if view == "C" then return roster ~= nil and roster.list[1] ~= nil and roster.list[1].guid == tonumber(guid) end
	local c = Account.Character(guid)
	return c ~= nil and (c.team == 1) == (view == "H")
end

-- The earliest of a list, dated only when every date is kept: with one missing, nobody can be called first.
local function firstOf(list)
	if #list == 0 then return nil end
	local out = { guid = list[1].guid, name = list[1].name, date = list[1].date }
	for _, w in ipairs(list) do if (w.date or 0) == 0 then out.date = 0 end end
	return out
end

function Account.Fill(entry, list)
	local sides = { A = {}, H = {} }
	entry.doneHere = false
	for _, w in ipairs(list or {}) do
		if Account.InView(w.guid, "C") then entry.doneHere = true end
		for side, own in pairs(sides) do if Account.InView(w.guid, side) then table.insert(own, w) end end
	end
	entry.first = firstOf(list or {})
	entry.by = { A = firstOf(sides.A), H = firstOf(sides.H) }
	return entry
end

function Account.Who(kind, id, done, view)
	J.Request("ACCTW", { tostring(kind), tostring(id) }, function (result)
		if not result then
			if done then done(nil) end
			return
		end
		Account.Roster(function ()
			local list = {}
			for _, r in ipairs(result.rows) do
				if r[1] == "W" then
					local guid = tonumber(r[2]) or 0
					if Account.InView(guid, view) then table.insert(list, { guid = guid, date = tonumber(r[3]) or 0, name = Account.Name(guid) }) end
				end
			end
			if done then done(list) end
		end)
	end)
end

-- A new character list (login, a swap) means a new roster.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function () Account.Refresh() end)
