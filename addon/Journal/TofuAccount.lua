-- Tofu Worldview fork: account-wide progress, client side (Journal silo Account, item X1). Server side: src/JournalAccount.h and .cpp.
--
-- Data only: the roster of the account's characters and who has one entry. How a tab draws account progress (first-done tooltips, done states, locks, filters, totals) is Shell's helpers and the tab's own file.
--
--   J.Account.Roster(function (roster) end)    -- roster.list (the viewer first), roster.byGuid; nil when the server didn't answer
--   J.Account.Character(guid)                  -- { guid, name, race, class, gender, level, team, stage, online } from the last roster, or nil
--   J.Account.Name(guid)                       -- that character's name, or nil
--   J.Account.Who(kind, id, function (list) end) -- every character that has the entry, earliest first: { guid, date, name }; date 0 = not kept
--   J.Account.Refresh()                        -- forget the roster (it is asked for again at the next call)
--
-- kind is the server's letter: A achievement, Q quest, T title, S spell, K kill, L love, G gear seen, U used, H held.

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

function Account.Who(kind, id, done)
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
					table.insert(list, { guid = guid, date = tonumber(r[3]) or 0, name = Account.Name(guid) })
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
