-- Tofu Worldview fork: the PvP top tab's Arena sub-tab (key pvparena; views and layout from Chris's draft, 2026-12-21). Shared code: TofuPvp.lua. Server: PVP (arena points, the stage lock), PVPA (achievement boxes), PVPY arena (Sync), PVPG (killing blows and deaths, P.LoadFigures), and PVPF, PVPQ, and PVPT (JournalTofuPvpArena.cpp).
--
-- Views (the master view), all four. PVPT brings the whole account's record once, and the page picks from it: Character shows this character's own teams, peaks, and results; Horde, Alliance, and Account show, for each team size, the highest rated team any of the view's characters is on, with those characters' names, and their results added up (a match two of them played on the same side counts once, by the server's repeats). Achievements count by the view as on Battlegrounds: Character counts the player's own faction, the account view each achievement once per faction. Every arena achievement is neutral.
-- From the top: the Sync row (core's J.CreateSyncBar); all the arena achievements; this character's arena points with Nearest Arena Organizer and Arena Vendors (pg:PointsCard); a box per team size with its own queue buttons, the members, that size's figures and achievements; and the results by arena.
-- A box's figures cover all the view's characters, not only the team's: all rated games (the Journal's own record) and deaths (the game's statistic, which counts skirmishes and games from before that record too, as its hover says), and honorable kills and killing blows on players (P.OwnArenaKills and P.OwnArenaBlows, the Journal's own). A size without a team also shows the best ratings those characters reached.
-- The queue buttons belong to the character played: they are gray on a team it isn't on (Chris: the skirmishes too). Without a team a skirmish still works. The server joins the queue, so no arena battlemaster is needed; entering a ready game stays with the game's own pop-up and minimap icon.

local J = Journal
local P = J.Pvp
local n = P.n

J.RegisterViews("pvparena", { E = true, H = true, A = true, C = true })

local SIZES = { 2, 3, 5 }

-- The game's statistics by team size (PVPG). They count every arena game of the size, skirmishes too.
local DEATHS = { [2] = 1057, [3] = 1107, [5] = 1108 }

-- The arenas' loading screens (LoadingScreens.dbc), by map.
local ART = {
	[559] = "Interface\\Glues\\LoadingScreens\\LoadScreenNagrandArenaBattlegrounds",
	[562] = "Interface\\Glues\\LoadingScreens\\LoadScreenBladesEdgeArena",
	[572] = "Interface\\Glues\\LoadingScreens\\LoadScreenRuinsofLordaeronBattlegrounds",
	[617] = "Interface\\Glues\\LoadingScreens\\LoadScreenDalaranSewersArena",
	[618] = "Interface\\Glues\\LoadingScreens\\LoadScreenOrgrimmarArena",
}

-- What the server's answer to joining a queue means; "refused" comes with the game's own message.
local JOIN_RESULT = {
	stage = "This character's progression has not reached the arenas yet.",
	level = "This character's level can't enter an arena.",
	disabled = "Arenas are turned off on this server.",
	battle = "You are already in a battleground or arena.",
	queued = "You are already in a queue. Leave it from the minimap icon first.",
	leader = "Only the leader of a group can queue it.",
	team = "You have no arena team of that size.",
	season = "No arena season is running, so there are no rated games.",
	refused = "The arena queue didn't take you.",
	bad = "The server didn't understand the request.",
}

-- The queue buttons, left to right: mode (PVPQ), text, width.
local QUEUE_BUTTONS = { { "R", "Rated", 64 }, { "S", "Skirmish", 76 }, { "G", "Skirmish as group", 128 } }
local QUEUE_GAP = 6
local QUEUE_WIDTH = 64 + 76 + 128 + 2 * QUEUE_GAP

local BANNER_X = J.CARET_SIZE + 8   -- the banner, right of the arrow
local TEXT_X = BANNER_X + 60       -- where a team box's text starts, right of the banner
local BANNER_HEIGHT = 94   -- the least height of a team box, for its banner
local ORGANIZER_WIDTH = 170

-- The members' columns: head, share of the width; the first holds the race and class icons.
local MEMBER_COLUMNS = {
	{ "Class", 0.06, function (m) return (P.ClassName(m.class) or "") .. " " .. (P.RACE_NAME[m.race] or "") end },
	{ "Name", 0.22, function (m) return m.name end },
	{ "Status", 0.12, function (m) return m.online and "Online" or "Offline" end },
	{ "Week Played", 0.14, function (m) return m.weekGames end },
	{ "Season Played", 0.14, function (m) return m.seasonGames end },
	{ "Season Won", 0.13, function (m) return m.seasonWins end },
	{ "Personal Rating", 0.15, function (m) return m.rating end },
}

local function bracketName(size) return size .. "v" .. size end

-- "60% (12 / 20)", or "-" without a game
local function rate(wins, games)
	return games > 0 and string.format("%d%% (%d / %d)", math.floor(100 * wins / games), wins, games) or "-"
end

-- "a match", "3 matches"
local function matches(count) return count == 1 and "1 match" or J.Number(count) .. " matches" end

-- An ARGB color number as red, green, and blue from 0 to 1.
local function rgb(v)
	return math.floor(v / 65536) % 256 / 255, math.floor(v / 256) % 256 / 255, v % 256 / 255
end

-- The account's arena record (PVPT, its rows in JournalTofuPvpArena.cpp): arenas = { { map, name }, ... }, characters = { { guid, team, class, me, name }, ... }, teams, and by guid peaks[guid][size], bestRank[guid][size], and results[guid][map][size]. done(record) or done(nil).
local function loadRecord(done)
	J.Request("PVPT", nil, function (result)
		if not result then done(nil) return end
		local out = { arenas = {}, characters = {}, byGuid = {}, teams = {}, byTeam = {}, peaks = {}, bestRank = {}, results = {} }
		local function slot(t, key)
			t[key] = t[key] or {}
			return t[key]
		end
		local function name(v) return J.Unescape(tostring(v or "-")) end
		for _, r in ipairs(result.rows) do
			local kind, id = r[1], n(r[2])
			if kind == "D" then
				table.insert(out.arenas, { map = id, name = name(r[3]) })
			elseif kind == "C" then
				local c = { guid = id, team = tostring(r[3]), class = n(r[4]), me = n(r[5]) == 1, name = name(r[6]) }
				table.insert(out.characters, c)
				out.byGuid[id] = c
			elseif kind == "T" then
				local t = { id = id, size = n(r[3]), rating = n(r[4]), weekGames = n(r[5]), weekWins = n(r[6]), seasonGames = n(r[7]), seasonWins = n(r[8]), rank = n(r[9]), name = name(r[10]), members = {} }
				table.insert(out.teams, t)
				out.byTeam[id] = t
			elseif kind == "M" and out.byTeam[id] then
				table.insert(out.byTeam[id].members, { guid = n(r[3]), class = n(r[4]), rating = n(r[5]), seasonGames = n(r[6]), seasonWins = n(r[7]), weekGames = n(r[8]), online = n(r[9]) == 1, name = name(r[10]), race = n(r[11]), gender = n(r[12]) })
			elseif kind == "E" and out.byTeam[id] then
				out.byTeam[id].banner = { background = n(r[3]), emblem = n(r[4]), emblemColor = n(r[5]), border = n(r[6]), borderColor = n(r[7]) }
			elseif kind == "K" then
				slot(out.peaks, id)[n(r[3])] = { team = n(r[4]), personal = n(r[5]) }
			elseif kind == "B" then
				slot(out.bestRank, id)[n(r[3])] = { rank = n(r[4]), date = n(r[5]) }
			elseif kind == "G" then
				slot(slot(out.results, id), n(r[3]))[n(r[4])] = { games = n(r[5]), wins = n(r[6]), first = n(r[7]), factionGames = n(r[8]), factionWins = n(r[9]), accountGames = n(r[10]), accountWins = n(r[11]) }
			end
		end
		-- a server older than this page sends no characters
		done(#out.characters > 0 and out or nil)
	end)
end

local function build(panel)
	local pg = P.Page(panel)
	local data, record, ach, loading = nil, nil, nil, false
	local figures, showing = nil, 0    -- the statistics (P.LoadFigures), nil until they are in; which loading they belong to
	local render
	local queueText, queueLine    -- the queued bracket's text on the page, and what it says now

	local function view() return J.ViewFor("pvparena") end

	-- Whether a character of the account counts in the view.
	local function inView(c, v)
		if v == "C" then return c.me end
		return v == "E" or c.team == v
	end

	-- Whose figures the view shows, for the hovers.
	local function whose(v)
		if v == "C" then return "this character" end
		return v == "E" and "your account" or ("your " .. P.NAME[v] .. " characters")
	end

	-- The view's characters on a team, this one first, then by name.
	local function ownersOf(t, v)
		local out = {}
		for _, m in ipairs(t.members) do
			local c = record.byGuid[m.guid]
			if c and inView(c, v) then table.insert(out, c) end
		end
		table.sort(out, function (a, b)
			if a.me ~= b.me then return a.me end
			return a.name < b.name
		end)
		return out
	end

	-- The view's highest rated team of a size and its characters; the better ranked one, then this character's, on a tie.
	local function bestTeam(size, v)
		local best, owners
		for _, t in ipairs(record.teams) do
			local o = t.size == size and ownersOf(t, v) or {}
			if #o > 0 then
				local better = not best or t.rating > best.rating
				if best and t.rating == best.rating then
					local a, b = t.rank > 0 and t.rank or math.huge, best.rank > 0 and best.rank or math.huge
					better = a < b or (a == b and o[1].me and not owners[1].me)
				end
				if better then best, owners = t, o end
			end
		end
		return best, owners
	end

	-- The view's games and wins on an arena with a team size, and each character's own.
	local function resultsOf(map, size, v)
		local sum = { games = 0, wins = 0, first = 0, by = {} }
		for _, c in ipairs(record.characters) do
			local r = inView(c, v) and record.results[c.guid]
			r = r and r[map] and r[map][size]
			if r and r.games > 0 then
				local games, wins = r.games, r.wins
				if v == "E" then games, wins = games - r.accountGames, wins - r.accountWins elseif v ~= "C" then games, wins = games - r.factionGames, wins - r.factionWins end
				sum.games, sum.wins = sum.games + games, sum.wins + wins
				if r.first > 0 and (sum.first == 0 or r.first < sum.first) then sum.first = r.first end
				table.insert(sum.by, { c = c, games = r.games, wins = r.wins })
			end
		end
		return sum
	end

	-- The view's rated games and wins of a team size over every arena, and each character's own.
	local function totalsOf(size, v)
		local sum, own = { games = 0, wins = 0, first = 0, by = {} }, {}
		for _, a in ipairs(record.arenas) do
			local r = resultsOf(a.map, size, v)
			sum.games, sum.wins = sum.games + r.games, sum.wins + r.wins
			if r.first > 0 and (sum.first == 0 or r.first < sum.first) then sum.first = r.first end
			for _, x in ipairs(r.by) do
				local o = own[x.c.guid]
				if not o then
					o = { c = x.c, games = 0, wins = 0 }
					own[x.c.guid] = o
					table.insert(sum.by, o)
				end
				o.games, o.wins = o.games + x.games, o.wins + x.wins
			end
		end
		return sum
	end

	-- This character's battleground and arena queues: the arena one's size, status, and text, and whether it is in any.
	local function queueState()
		local q = { any = false }
		if not GetBattlefieldStatus then return q end
		for i = 1, MAX_BATTLEFIELD_QUEUES or 2 do
			local ok, status, _, _, _, _, teamSize, rated = pcall(GetBattlefieldStatus, i)
			if ok and (status == "queued" or status == "confirm" or status == "active") then
				q.any = true
				if (teamSize or 0) > 0 then
					local what = rated and "Rated" or "Skirmish"
					q.size = teamSize
					if status == "queued" then
						q.text = string.format("|cff40ff40In queue:|r %s · %s", what, J.Duration((GetBattlefieldTimeWaited and GetBattlefieldTimeWaited(i) or 0) / 1000))
					elseif status == "confirm" then
						q.text = "|cffffd200Ready:|r " .. what .. " · enter from the minimap icon"
					else
						q.text = "|cffffd200In the arena:|r " .. what
					end
				end
			end
		end
		return q
	end

	local function join(size, mode)
		P.JoinArena(size, mode, function (result)
			if result == nil then
				J.Print("The arena queue didn't answer. Try again in a moment.")
			elseif result ~= "ok" then
				J.Print(JOIN_RESULT[result] or JOIN_RESULT.refused)
			end
			render()
		end)
	end

	-- A team size's queue buttons, or the queue it is in. t: the team shown, nil without one; mine: this character is on it.
	local function queueButtons(size, t, mine, top, v)
		local q = queueState()
		if q.size == size then
			local _, fs = pg:Cell(q.text, pg.width - QUEUE_WIDTH, top - 4, QUEUE_WIDTH, GameFontHighlight)
			queueText, queueLine = fs, q.text
			return
		end
		local name = bracketName(size)
		local party = (GetNumPartyMembers and GetNumPartyMembers() or 0) + 1
		local raid = GetNumRaidMembers and GetNumRaidMembers() or 0
		local leads = party > 1 and raid == 0 and (not IsPartyLeader or IsPartyLeader() and true or false)
		-- why every button is off
		local off
		if data.arena.locked then
			off = P.LockText(data.arena.era)
		elseif q.any then
			off = JOIN_RESULT.queued
		elseif t and not mine then
			off = "This character isn't on " .. t.name .. ". Pick Character at the top left to queue for its own " .. name .. "."
		elseif not t and v ~= "C" and v ~= "E" and v ~= P.Own() then
			off = "You're on a " .. P.NAME[P.Own()] .. " character. Pick Character at the top left to queue for its own " .. name .. "."
		end
		local group = not (leads and party == size) and ("Lead a party of exactly " .. size .. " to queue it.") or nil
		local reasons = { R = off or (not t and "A rated game needs a " .. name .. " team.") or group, S = off, G = off or group }
		local tips = {
			R = "A rated " .. name .. " game with " .. (t and t.name or "your team") .. ".",
			S = "A " .. name .. " practice game alone: you are put in a team with others in the queue. It changes no rating and counts only in kills and deaths.",
			G = "A " .. name .. " practice game with your party. It changes no rating and counts only in kills and deaths.",
		}
		local x = pg.width - QUEUE_WIDTH
		for _, def in ipairs(QUEUE_BUTTONS) do
			local mode, reason = def[1], reasons[def[1]]
			pg:Button(def[2], x, top, def[3], function () join(size, mode) end, function (tip)
				tip:AddLine(def[2])
				if reason then tip:AddLine(reason, 1, 0.3, 0.3, true) end
				tip:AddLine(tips[mode], 1, 1, 1, true)
			end, not reason)
			x = x + def[3] + QUEUE_GAP
		end
	end

	-- The stock banner: the cloth, its border, and its emblem in the team's colors, layered and placed as in the PvP window; plain and dark without a team.
	local function banner(size, top, t)
		local path = "Interface\\PVPFrame\\PVP-Banner-" .. size
		local c = t and t.banner
		local r, g, b = 0.3, 0.3, 0.3
		if c then r, g, b = rgb(c.background) elseif t then r, g, b = 1, 1, 1 end
		pg:Texture(path, BANNER_X, top, 45, 90, nil, r, g, b):SetDrawLayer("BORDER")
		if not c then return end
		if c.border > 0 then
			r, g, b = rgb(c.borderColor)
			pg:Texture(path .. "-Border-" .. c.border, BANNER_X, top, 45, 90, nil, r, g, b)
		end
		if c.emblem > 0 then
			r, g, b = rgb(c.emblemColor)
			pg:Texture("Interface\\PVPFrame\\Icons\\PVP-Banner-Emblem-" .. c.emblem, BANNER_X + 5, top - 16, 24, 24, nil, r, g, b):SetDrawLayer("OVERLAY")
		end
	end

	-- The best peaks among the view's characters on a team: { value, c } for the team and the personal rating, { rank, date, c } for the rank.
	local function peaksOf(size, owners)
		local team, personal, rank = { value = 0 }, { value = 0 }, nil
		for _, c in ipairs(owners) do
			local k = record.peaks[c.guid] and record.peaks[c.guid][size]
			if k and k.team > team.value then team = { value = k.team, c = c } end
			if k and k.personal > personal.value then personal = { value = k.personal, c = c } end
			local b = record.bestRank[c.guid] and record.bestRank[c.guid][size]
			if b and b.rank > 0 and (not rank or b.rank < rank.rank) then rank = { rank = b.rank, date = b.date, c = c } end
		end
		return team, personal, rank
	end

	local function ratingTip(t, owners)
		local team, personal, rank = peaksOf(t.size, owners)
		local name = bracketName(t.size)
		return function (tip)
			tip:AddLine(t.name)
			if team.c then
				tip:AddLine("Peak rating: " .. team.c.name .. "'s highest " .. name .. " team rating, with this or any earlier team.", 1, 1, 1, true)
			else
				tip:AddLine("Peak rating: no rated game has raised it yet.", 1, 1, 1, true)
			end
			if personal.c then tip:AddLine("Highest personal rating: " .. J.Number(personal.value) .. " (" .. personal.c.name .. ").", 0.8, 0.8, 0.8, true) end
			local reached = rank and P.Date(rank.date)
			tip:AddLine("Peak rank: the best place among this server's " .. name .. " teams right after a rated game" .. (rank and (", " .. rank.c.name .. "'s" .. (reached and " on " .. reached or "")) or "") .. ". Kept since the Journal began to.", 1, 1, 1, true)
		end
	end

	-- Games won of games played, since when, and each character's part, under a hover's title. none: the text without a game.
	local function tellResults(tip, sum, v, none)
		if sum.games == 0 then
			tip:AddLine(none, 1, 1, 1, true)
			return
		end
		local since = P.Date(sum.first)
		tip:AddLine(string.format("%d won of %s of %s%s.", sum.wins, matches(sum.games), whose(v), since and ", since " .. since or ""), 1, 1, 1, true)
		if v ~= "C" then
			for _, x in ipairs(sum.by) do tip:AddLine(P.ClassColored(x.c.name, x.c.class) .. "  " .. rate(x.wins, x.games)) end
			if #sum.by > 1 then tip:AddLine("A match two of them played together counts once.", 0.7, 0.7, 0.7, true) end
		end
	end

	-- A box's two lines of figures from y down: before (this team's records or, without a team, the peak ratings) with all rated games, then honorable kills, killing blows, and deaths as icons and numbers. explain(tip) says what before is. Returns the y under them.
	local function figureLines(size, v, y, before, explain)
		local w, name, sum = pg.width - TEXT_X, bracketName(size), totalsOf(size, v)
		-- the color is in the text: the links are pooled and pg:Link never resets a color set on one
		y = y - pg:Link("|cffccbf99" .. before .. " · " .. P.Icon("wins", 14) .. " All Rated " .. rate(sum.wins, sum.games) .. "|r", nil, nil, function (tip)
			explain(tip)
			tip:AddLine("All Rated " .. name .. " Games")
			tellResults(tip, sum, v, "No rated " .. name .. " game of " .. whose(v) .. " yet.")
			tip:AddLine("With any team, counted since the Journal began to. Skirmishes don't count.", 0.7, 0.7, 0.7, true)
		end, { TEXT_X, y, w }):GetHeight() - 3
		local function figure(id, view) return figures and J.Number(P.Figure(figures, id, view)) or "-" end
		local function combat(icon, label, id, text)
			return { icon, figure(id, v), function (tip)
				tip:AddLine(label .. ", " .. name)
				if not figures then
					tip:AddLine("The game's statistics aren't loaded.", 1, 1, 1, true)
					return
				end
				tip:AddLine(text .. " Rated games and skirmishes both count, with players and bots as enemies.", 1, 1, 1, true)
				if v ~= "E" then return end
				for _, f in ipairs({ "H", "A" }) do tip:AddLine(P.FactionText(f) .. "  " .. figure(id, f), 1, 1, 1) end
			end }
		end
		pg.y = y
		pg:Stats({
			combat("kills", "Honorable Kills", P.OwnArenaKills(size), "Enemies killed by you or by a team mate near you. Pets don't count. The game keeps no such count, so it starts on the day the Journal added it."),
			combat("blows", "Killing Blows", P.OwnArenaBlows(size), "Enemies you landed the killing blow on. Pets don't count. The game keeps no such count, so it starts on the day the Journal added it."),
			combat("deaths", "Deaths", DEATHS[size], "The game's own count, from your first arena game."),
		}, TEXT_X, w)
		return pg.y
	end

	local function memberTable(t, size)
		local w = pg.width - TEXT_X
		local function row(values, font, r, g, b)
			local cells, x = {}, 0
			for i, col in ipairs(MEMBER_COLUMNS) do
				cells[i] = { values[i], TEXT_X + math.floor(x * w), math.floor(col[2] * w) - 4 }
				x = x + col[2]
			end
			pg:Row(cells, font, r, g, b)
		end
		local columns, x = {}, 0
		for i, col in ipairs(MEMBER_COLUMNS) do
			columns[i] = { key = col[1], head = col[1], value = col[3], x = TEXT_X + math.floor(x * w), w = math.floor(col[2] * w) - 4 }
			x = x + col[2]
		end
		pg:SortRows("arena" .. size, t.members, columns, function (a, b)
			if a.rating ~= b.rating then return a.rating > b.rating end
			return a.name < b.name
		end)
		pg:SortHeads("arena" .. size, columns, render)
		for _, m in ipairs(t.members) do
			local c = record.byGuid[m.guid]
			local top = pg.y
			pg:CharacterIcons(m, TEXT_X, top + 2)
			row({ "", P.ClassColored(m.name, m.class) .. (c and c.me and " (you)" or ""), m.online and "|cff40ff40Online|r" or "|cff9d9d9dOffline|r",
				tostring(m.weekGames), tostring(m.seasonGames), tostring(m.seasonWins), J.Number(m.rating) }, GameFontHighlightSmall)
			pg.y = math.min(pg.y, top - 18)
		end
	end

	local function teamBox(size, v)
		local start = pg.y
		local t, owners = bestTeam(size, v)
		local mine = owners and owners[1].me or false
		local titleW = pg.width - TEXT_X - QUEUE_WIDTH - 12
		local name = bracketName(size)
		local open = pg:Fold("arena-" .. size, t and t.name or "No " .. name .. " Team", 0, start, pg.width - QUEUE_WIDTH - 12, render, "The " .. name .. " team, its members, and its achievements.")
		-- a closed box: the size's icon in place of the banner, then the title, a team's rating, and the queue buttons
		local textX = open and TEXT_X or BANNER_X + 34
		titleW = titleW + TEXT_X - textX
		if open then banner(size, start, t) else pg:FramedIcon("Interface\\Icons\\Achievement_Arena_" .. name .. "_7", BANNER_X + 2, start - 1, 22) end
		queueButtons(size, t, mine, start - 2, v)
		if t then
			local title = (open and "" or name .. ": ") .. "|cffffd200" .. t.name .. "|r"
			if v ~= "C" then
				local names, factions = {}, {}
				for _, c in ipairs(owners) do
					table.insert(names, c.name)
					factions[c.team] = true
				end
				title = title .. " (" .. table.concat(names, ", ") .. ")"
				if v == "E" then
					local tags = {}
					for _, f in ipairs({ "H", "A" }) do if factions[f] then table.insert(tags, P.Crest(f, 18)) end end
					title = title .. "  " .. table.concat(tags, " ")
				end
			end
			local y = start - 4
			y = y - pg:Cell(title, textX, y, titleW, GameFontNormalLarge, 1, 1, 1) - 5
			local peak, _, rank = peaksOf(size, owners)
			local l = pg:Link(string.format(P.Icon("Interface\\Icons\\Achievement_Arena_" .. bracketName(size) .. "_7", 14) .. " Rating %s (Peak: %s) · " .. P.Icon("wins", 14) .. " Rank %s (Peak: %s)", J.Number(t.rating), peak.value > 0 and J.Number(peak.value) or "-", t.rank > 0 and J.Number(t.rank) or "-", rank and J.Number(rank.rank) or "-"),
				nil, nil, ratingTip(t, owners), { textX, y, titleW })
			y = y - l:GetHeight() - 3
			if not open then
				pg.y = math.min(y, start - 28)
				pg:Box(start)
				return
			end
			y = figureLines(size, v, y, P.Icon("today", 14) .. " This Week " .. rate(t.weekWins, t.weekGames) .. " · Season " .. rate(t.seasonWins, t.seasonGames), function (tip)
				tip:AddLine("This Week and Season")
				tip:AddLine("Rated games of " .. t.name .. ", whoever of its members played.", 1, 1, 1, true)
			end)
			pg.y = y - 6
			memberTable(t, size)
			pg.y = pg.y - 4
		else
			local y = start - 4
			y = y - pg:Cell("No " .. bracketName(size) .. " Team", textX, y, titleW, GameFontNormalLarge, 0.6, 0.6, 0.6) - 5
			if not open then
				pg.y = math.min(y, start - 28)
				pg:Box(start)
				return
			end
			local all = {}
			for _, c in ipairs(record.characters) do if inView(c, v) then table.insert(all, c) end end
			local team, personal = peaksOf(size, all)
			local function peak(p) return p.c and J.Number(p.value) or "-" end
			y = figureLines(size, v, y, "Peak Team Rating " .. peak(team) .. " · Peak Personal Rating " .. peak(personal), function (tip)
				tip:AddLine("Peak Ratings, " .. bracketName(size))
				tip:AddLine("The highest " .. bracketName(size) .. " ratings reached with any team" .. (team.c and "." or ": none yet."), 1, 1, 1, true)
				if team.c then tip:AddLine("Team rating: " .. peak(team) .. " (" .. team.c.name .. ")", 1, 1, 1) end
				if personal.c then tip:AddLine("Personal rating: " .. peak(personal) .. " (" .. personal.c.name .. ")", 1, 1, 1) end
			end)
			pg.y = math.min(y - 6, start - BANNER_HEIGHT + J.ACH_BOX_HEADER + 2)
		end
		pg:AchBox("pvparena-" .. size, "Achievements", ach.entries("ARENA" .. size), ach.view, TEXT_X, render)
		pg.y = math.min(pg.y, start - BANNER_HEIGHT)
		pg:Box(start)
	end

	local function findOrganizer()
		P.FindOrganizer(function (found, where)
			if found == nil then
				J.Print("The server didn't answer. Try again in a moment.")
			elseif found then
				J.Print("Nearest Arena Organizer: " .. where .. ". A red flag marks the spot on your map.")
			else
				J.Print("There is no Arena Organizer on this continent. Look in Gadgetzan, at the Ring of Trials in Nagrand, at the Circle of Blood in Blade's Edge Mountains, or in Dalaran.")
			end
		end)
	end

	-- This character's arena points, in every view, the organizer who sells team charters, and the vendors.
	local function pointsBox()
		pg:PointsCard({
			kind = "P", icon = "arena", label = "Arena Points", value = data.arenaPoints, cap = data.arenaCap, vendors = "Arena Vendors", screens = { ART[559] }, redraw = render,
			buttons = { { "Nearest Arena Organizer", ORGANIZER_WIDTH, findOrganizer, "Marks the nearest Arena Organizer with a flag on your map. The organizer sells the team charter." } },
			note = function ()
				if data.arena.locked then pg:Line(P.LockText(data.arena.era), GameFontHighlightSmall, 4) end
			end,
		})
	end

	local function resultsTip(a, size, sum, v)
		return function (tip)
			tip:AddLine(a.name .. ", " .. bracketName(size))
			tellResults(tip, sum, v, "No rated game of " .. whose(v) .. " here yet.")
		end
	end

	local function resultsBox(v)
		local start = pg.y
		local _, _, open = pg:FoldHeader("arena-results", "Results by Arena", "arena", render, "Rated games won in each arena.")
		if not open then
			pg:Box(start)
			return
		end
		pg.y = pg.y - 6
		local gap, count = 18, math.max(1, #record.arenas)
		local cardW = math.floor((pg.width - 12 - gap * (count - 1)) / count)
		local artH = math.floor(cardW * 0.36)
		local top = pg.y
		for i, a in ipairs(record.arenas) do
			local x = 6 + (i - 1) * (cardW + gap)
			-- A band from the middle of the loading screen.
			if ART[a.map] then pg:Texture(ART[a.map], x - 2, top + 2, cardW + 4, artH, { 0, 1, 0.36, 0.66 }) end
			pg:Cell(a.name, x, top - artH - 5, cardW, GameFontNormalSmall, 1, 0.82, 0)
			for k, s in ipairs(SIZES) do
				local y = top - artH - 24 - (k - 1) * 16
				local sum = resultsOf(a.map, s, v)
				pg:Cell("|cffc9b88f" .. bracketName(s) .. "|r", x, y, 30)
				pg:Link(rate(sum.wins, sum.games), nil, nil, resultsTip(a, s, sum, v), { x + 32, y, cardW - 32 })
			end
			pg:CellCard(x - 6, top + 6, cardW + 12, artH + 24 + #SIZES * 16 + 12)
		end
		pg.y = top - artH - 24 - #SIZES * 16 - 6
		pg:Box(start)
	end

	-- Every arena achievement: the general ones, then each team size's.
	local function allEntries()
		local out = {}
		for _, key in ipairs({ "ARENA", "ARENA2", "ARENA3", "ARENA5" }) do
			for _, e in ipairs(ach.entries(key)) do table.insert(out, e) end
		end
		return out
	end

	local function draw()
		local v = view()
		queueText, queueLine = nil, nil
		local start = pg.y
		pg:AchBox("pvparena-all", "Achievements", allEntries(), ach.view, 0, render)
		if pg.y ~= start then pg:Box(start) end
		pointsBox()
		for _, s in ipairs(SIZES) do teamBox(s, v) end
		resultsBox(v)
		pg:WorkCard("arena", "Arenas to Come", "arena", {
			"Gladiator titles and mounts that can be earned here.",
			"The arena system tied into this server: seasons, bots, and rewards.",
			"A ladder of bot teams to fight in rated games.",
			"A graph of your rating over time.",
		}, "Arenas aren't finished on this server. Gladiator titles, seasons, and a rating graph are still being built.")
	end

	-- The Sync row.
	local sync = P.TabSyncSpec("arena", "arena achievement", "", function () panel.Render() end)
	J.CreateSyncBar(panel, {
		-- achievements the player's faction has that this character lacks and its stage allows (not on the other faction's view, where Sync is off)
		notice = function ()
			if not ach or P.View() ~= P.Own() then return end
			local open = {}
			for _, e in ipairs(allEntries()) do
				if not J.StageLocked(e.era) then table.insert(open, e) end
			end
			local missing = P.MissingHere({ open })
			if missing > 0 then
				return string.format("This character is missing %d arena achievement%s your %s characters have.", missing, missing == 1 and "" or "s", P.NAME[P.Own()])
			end
		end,
		blocked = function ()
			local own = P.NAME[P.Own()]
			if P.View() ~= P.Own() then
				return string.format("You're on a %s character, so Sync works only on the %s view. Pick %s at the top left to sync.", own, own, own)
			end
		end,
		auto = {
			get = function () return P.auto and P.auto.arena end,
			set = function (on) P.LoadAutoSync("arena", on) end,
			tip = "When on, this character gets these achievements from your other " .. P.NAME[P.Own()] .. " characters each time it logs in, up to its progression stage, with their titles and rewards (reward items come by mail). On by default.",
		},
		tip = function ()
			return "Gives this character the arena achievements your other " .. P.NAME[P.Own()] .. " characters have earned (titles and rewards come with them), once its progression has reached the arenas. Nothing is taken away."
		end,
		run = sync.run,
	})
	pg.area:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6 - J.SYNC_BAR_HEIGHT)

	render = function ()
		if not panel:IsVisible() then return end
		if not J.serverReady then
			pg:Status(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		local boxView = P.BoxView("pvparena")
		if not data or not record or not ach or ach.view ~= boxView then
			pg:Status("Loading your arena record...")
			if loading then return end
			loading = true
			local function failed()
				loading = false
				pg:Status("Your arena record couldn't be loaded. Try again in a moment.")
			end
			local function boxes()
				P.LoadAchievements(boxView, function (a)
					if not a then failed() return end
					loading = false
					ach = a
					P.RefreshSyncBar()
					render()
				end)
			end
			-- another view needs only its achievements
			if data and record then boxes() return end
			-- the statistics come beside the rest and the page doesn't wait for them
			showing = showing + 1
			local mine = showing
			P.LoadFigures(function (f)
				if mine ~= showing then return end
				figures = f
				if data and record and ach then render() end
			end)
			P.LoadPvp(function (d)
				if not d then failed() return end
				loadRecord(function (r)
					if not r then failed() return end
					data, record = d, r
					boxes()
				end)
			end)
			return
		end
		pg:Begin()
		local ok, err = pcall(draw)
		if not ok then pg:Line("This page couldn't be drawn: " .. tostring(err), GameFontHighlightSmall, 0, 1, 0.3, 0.3) end
		pg:Finish()
	end

	panel.Render = function ()
		data, record, ach, figures = nil, nil, nil, nil
		render()
	end

	-- The queue and the party change while the page is open; a game played changes everything on it.
	local events = CreateFrame("Frame")
	for _, ev in ipairs({ "UPDATE_BATTLEFIELD_STATUS", "PARTY_MEMBERS_CHANGED", "PARTY_LEADER_CHANGED", "RAID_ROSTER_UPDATE", "ARENA_TEAM_UPDATE", "PLAYER_ENTERING_WORLD" }) do events:RegisterEvent(ev) end
	events:SetScript("OnEvent", function (_, event)
		if not panel:IsVisible() or not data then return end
		if event == "PLAYER_ENTERING_WORLD" then panel.Render() else J.Debounce("pvparena", 0.3, render) end
	end)
	-- the time waited, each second
	local elapsed = 0
	events:SetScript("OnUpdate", function (_, dt)
		elapsed = elapsed + (dt or 0)
		if elapsed < 1 then return end
		elapsed = 0
		if not queueText or not panel:IsVisible() then return end
		local text = queueState().text
		if text and text ~= queueLine then
			queueLine = text
			queueText:SetText(text)
		end
	end)
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
	J.On("PVP_VIEW", function () if panel:IsVisible() then render() end end)
end

Journal.TofuTab("pvparena", {
	enabled = true,
	icon = "Interface\\Icons\\INV_BannerPVP_02",
	build = build,
	onShow = function (p)
		P.OnShow("pvparena") -- also refreshes the Sync row (J.RefreshTitleSync)
		if p.Render then p.Render() end
	end,
	onHide = function () P.OnHide("pvparena") end,
})
