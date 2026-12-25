-- Tofu Worldview fork: the Character Stats tab, and the Stats and Titles buttons on the game's character window. Server prefix CST (src/JournalTofuStats.cpp).
--
-- A snapshot of the character: at the left what its stats come to against a target (white damage, one ability, caps, effective health), at the right every stat with its rating, what the rating is worth, and everything else. The other view does the same for the player or creature targeted, with a player's gear, talents, and glyphs at the left. The server works every number out; nothing is measured in a fight.

local J = Journal

local ICONS = "Interface\\Icons\\"
local EMPTY_SLOT = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local GOLD, GRAY, GREEN, RED = "ffffd200", "ff9d9d9d", "ff40ff40", "ffff6060"
local LEFT_WIDTH = 440
local SLOT = 36

local SCHOOLS = { "holy", "fire", "nature", "frost", "shadow", "arcane" }
local SCHOOL_NAME = { phys = "Physical", holy = "Holy", fire = "Fire", nature = "Nature", frost = "Frost", shadow = "Shadow", arcane = "Arcane" }
local TARGETS = {
	{ key = "S", text = "Same Level", tip = "A creature of your own level." },
	{ key = "D", text = "Dungeon Boss", tip = "A creature 2 levels above you, as heroic dungeon bosses are at level 80." },
	{ key = "R", text = "Raid Boss", tip = "A boss 3 levels above you, as raid bosses are at level 80." },
	{ key = "P", text = "Arena and PvP", tip = "A player of your own level, with the armor and resilience you type in." },
	{ key = "T", text = "My Target", tip = "What you have targeted, friend or enemy, with its real armor, resilience, avoidance, and buffs." },
}
local POWER = { [0] = "Mana", [1] = "Rage", [2] = "Focus", [3] = "Energy", [6] = "Runic Power" }

local function color(code, text) return "|c" .. code .. text .. "|r" end

-- A number with commas and at most n decimals, without trailing zeros.
local function num(value, n)
	value = tonumber(value) or 0
	local text = string.format("%." .. (n or 0) .. "f", value)
	if text:find("%.") then text = text:gsub("0+$", ""):gsub("%.$", "") end
	local sign, whole, rest = text:match("^(%-?)(%d+)(.*)$")
	whole = whole:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	if whole == "0" and rest == "" then sign = "" end
	return sign .. whole .. rest
end
local function pct(value) return num(value, 2) .. "%" end
local function signed(value) return (value > 0 and "+" or "") .. pct(value) end

-----------------------------------------
-- the list of every stat
--
-- key: the server's. show(v) turns its numbers into the Total text; without one it is a number (kind "n"), a percent ("p"), or a percent that adds to or takes from what is normal ("s"). hidden: the game's own character window does not show it. always: listed under Only What I Have even at its normal value. rating: the row has the rating columns.

local LIST = {}
local function group(name) table.insert(LIST, { group = name, rows = {} }) end
local function stat(key, name, kind, tip, opts)
	local r = opts or {}
	r.key, r.name, r.kind, r.tip = key, name, kind, tip
	table.insert(LIST[#LIST].rows, r)
end
local H = { hidden = true }
local function hidden(extra)
	local r = { hidden = true }
	for k, v in pairs(extra or {}) do r[k] = v end
	return r
end

group("Attributes")
stat("str", "Strength", "n", "Raises attack power for classes that fight in melee, and how much a shield blocks.")
stat("agi", "Agility", "n", "Raises crit and dodge chance and armor, and attack power for some classes.")
stat("sta", "Stamina", "n", "Raises health.")
stat("int", "Intellect", "n", "Raises mana and spell crit chance.")
stat("spi", "Spirit", "n", "Raises health and mana regeneration.")
for _, a in ipairs({ { "str", "Strength" }, { "agi", "Agility" }, { "sta", "Stamina" }, { "int", "Intellect" }, { "spi", "Spirit" } }) do
	stat(a[1] .. "Pct", a[2] .. " Bonus", "s", "Multiplies your " .. a[2]:lower() .. " after gear and buffs.", hidden())
end
stat("hp", "Health", "n", "How much damage you can take.")
stat("hpPct", "Health Bonus", "s", "Multiplies your health.", hidden())
stat("power", "Mana, Rage, or Energy", "n", "The most you can hold of what your abilities use.", { always = true, title = function (s) return POWER[s.powerType and s.powerType[1] or 0] end })

group("Melee")
stat("ap", "Attack Power", "n", "Every 14 attack power add 1 damage per second to your weapon.")
stat("apPct", "Attack Power Bonus", "s", "Multiplies your attack power.", hidden())
stat("mhDmg", "Main Hand Damage", "range", "What one swing does before the target's armor.")
stat("mhSpeed", "Main Hand Speed", "sec", "Seconds between swings, haste counted.")
stat("ohDmg", "Off Hand Damage", "range", "What one swing does before the target's armor, the off hand penalty counted.")
stat("ohSpeed", "Off Hand Speed", "sec", "Seconds between swings, haste counted.")
stat("ohPenalty", "Off Hand Penalty", "s", "What your off hand's damage loses. Talents make it smaller.", hidden())
stat("mhit", "Melee Hit", "p", "Takes away from your chance to miss. The game's own window shows only the rating; hit from talents and buffs is counted here too.", { rating = true })
stat("mcrit", "Melee Crit", "p", "Your chance for double damage, before the target's defense.", { rating = true })
stat("mhaste", "Melee Haste", "p", "How much faster you swing.", { rating = true })
stat("expMh", "Expertise, Main Hand", "n", "Each point takes 0.25% off the target's chance to dodge and to parry.", { rating = true, points = true })
stat("expOh", "Expertise, Off Hand", "n", "Each point takes 0.25% off the target's chance to dodge and to parry.", { rating = true, points = true })
stat("arp", "Armor Penetration", "p", "How much of the target's armor you ignore, up to a limit set by its level.", { rating = true })
stat("critDmg", "Critical Strike Damage", "s", "On top of the double damage of a normal crit.", hidden())
stat("done_phys", "Physical Damage Done", "s", "Multiplies your physical damage.", hidden())
stat("mhSkill", "Weapon Skill, Main Hand", "n", "Below 5 times your level you miss and glance more.", hidden())
stat("ohSkill", "Weapon Skill, Off Hand", "n", "Below 5 times your level you miss and glance more.", hidden())
stat("enemyDodge", "Enemy Dodge", "s", "Changes the target's chance to dodge you.", hidden())
stat("rage", "Rage from Damage Dealt", "s", "How much more rage your swings give.", hidden())

group("Ranged")
stat("rap", "Ranged Attack Power", "n", "Every 14 ranged attack power add 1 damage per second to your ranged weapon.")
stat("rapPct", "Ranged Attack Power Bonus", "s", "Multiplies your ranged attack power.", hidden())
stat("rwDmg", "Ranged Damage", "range", "What one shot does before the target's armor.")
stat("rwSpeed", "Ranged Speed", "sec", "Seconds between shots, haste counted.")
stat("rhit", "Ranged Hit", "p", "Takes away from your chance to miss with ranged attacks.", { rating = true })
stat("rcrit", "Ranged Crit", "p", "Your chance for double damage with ranged attacks, before the target's defense.", { rating = true })
stat("rhaste", "Ranged Haste", "p", "How much faster you shoot.", { rating = true })
stat("ammo", "Ammunition Damage", "n", "Damage per second your arrows or bullets add.", hidden({ decimals = 1 }))
stat("rwSkill", "Weapon Skill, Ranged", "n", "Below 5 times your level you miss more.", hidden())

group("Spells and Healing")
for _, s in ipairs(SCHOOLS) do stat("sp_" .. s, "Spell Power, " .. SCHOOL_NAME[s], "n", "Added to your " .. s .. " spells, each by its own share.") end
stat("heal", "Healing Power", "n", "Added to your healing spells, each by its own share.")
stat("shit", "Spell Hit", "p", "Takes away from your chance to miss with spells. The same rating is worth more here than for melee.", { rating = true })
for _, s in ipairs(SCHOOLS) do stat("scrit_" .. s, "Spell Crit, " .. SCHOOL_NAME[s], "p", "Your chance for a critical " .. s .. " spell.", { rating = true }) end
stat("shaste", "Spell Haste", "p", "How much faster you cast.", { rating = true })
stat("spen", "Spell Penetration", "n", "Takes away from the target's magic resistances.")
stat("critDmgSpell", "Critical Spell Damage", "s", "On top of the 1.5 times damage of a normal spell crit.", hidden())
stat("critHeal", "Critical Healing", "s", "On top of the 1.5 times healing of a normal crit.", hidden())
stat("healPct", "Healing Done", "s", "Multiplies your healing.", hidden())
for _, s in ipairs(SCHOOLS) do stat("done_" .. s, SCHOOL_NAME[s] .. " Damage Done", "s", "Multiplies your " .. s .. " damage.", hidden()) end
stat("costPct", "Ability Cost", "s", "Changes what your abilities cost.", hidden())

group("Against Certain Enemies")
stat("dmgVs", "Damage", "s", "Only against some kinds of creatures. The hover lists where it comes from.", hidden())
stat("dmgVsFlat", "Weapon Damage", "n", "Only against some kinds of creatures.", hidden())
stat("apVs", "Attack Power", "n", "Only against some kinds of creatures.", hidden())
stat("rapVs", "Ranged Attack Power", "n", "Only against some kinds of creatures.", hidden())
stat("spVs", "Spell Power", "n", "Only against some kinds of creatures.", hidden())
stat("critVs", "Critical Damage", "s", "Only against some kinds of creatures.", hidden())

group("Avoiding Attacks")
stat("missMelee", "Enemy Melee Miss Chance", "s", "Added to the 5% every enemy has to miss you. This is not dodge: the attack never reaches you. Defense and some talents and racials give it, such as Frigid Dreadplate and Quickness.", hidden())
stat("missRanged", "Enemy Ranged Miss Chance", "s", "Added to the 5% every enemy has to miss you with ranged attacks.", hidden())
stat("missSpell", "Enemy Spell Miss Chance", "s", "Added to the chance of enemy spells to miss you.", hidden())
stat("dodge", "Dodge", "p", "Your chance to dodge a melee attack. The more you have, the less each point adds; that is counted.", { rating = true })
stat("parry", "Parry", "p", "Your chance to parry a melee attack from the front. The more you have, the less each point adds; that is counted.", { rating = true })
stat("block", "Block", "p", "Your chance to block an attack from the front. Needs a shield.", { rating = true })
stat("blockValue", "Block Value", "n", "Damage a block stops.")
stat("blockPct", "Block Value Bonus", "s", "Multiplies your block value.", hidden())
stat("blockCrit", "Critical Block", "p", "Your chance to block twice as much.", hidden())
stat("defense", "Defense", "n", "Each point above 5 times your level adds 0.04% to miss, dodge, parry, and block, and takes 0.04% off enemy crits.", { rating = true, points = true })
stat("reflect", "Spell Reflect", "p", "Your chance to send a spell back.", hidden())
stat("deflect", "Spell Deflect", "p", "Your chance to deflect a spell from the front.", hidden())

group("Taking Damage")
stat("armor", "Armor", "n", "Lowers physical damage. How much depends on the attacker's level: see Effective Health.")
stat("resilience", "Resilience", "n", "Protects you against other players and their pets.")
stat("resilCut", "Damage from Players", "less", "What resilience takes off everything players do to you.", hidden())
stat("resilCritCut", "Crit Damage from Players", "less", "What resilience takes off the damage of a player's crit, before the cut above.", hidden())
stat("critTakenMelee", "Enemy Melee Crit Chance", "s", "Changes the chance of melee attacks to crit you, defense not counted.", hidden())
stat("critTakenRanged", "Enemy Ranged Crit Chance", "s", "Changes the chance of ranged attacks to crit you, defense not counted.", hidden())
stat("critTakenSpell", "Enemy Spell Crit Chance", "s", "Changes the chance of spells to crit you.", hidden())
for _, s in ipairs({ "phys", "holy", "fire", "nature", "frost", "shadow", "arcane" }) do stat("taken_" .. s, SCHOOL_NAME[s] .. " Damage Taken", "s", "Multiplies the " .. SCHOOL_NAME[s]:lower() .. " damage you take.", hidden()) end
for _, s in ipairs({ "phys", "holy", "fire", "nature", "frost", "shadow", "arcane" }) do stat("takenFlat_" .. s, SCHOOL_NAME[s] .. " Damage Taken, Each Hit", "n", "Added to every " .. SCHOOL_NAME[s]:lower() .. " hit you take.", hidden()) end
stat("takenMelee", "Melee Damage Taken", "s", "Multiplies the melee damage you take.", hidden())
stat("takenRanged", "Ranged Damage Taken", "s", "Multiplies the ranged damage you take.", hidden())
stat("takenMeleeFlat", "Melee Damage Taken, Each Hit", "n", "Added to every melee hit you take.", hidden())
stat("takenRangedFlat", "Ranged Damage Taken, Each Hit", "n", "Added to every ranged hit you take.", hidden())
stat("takenBleed", "Bleed Damage Taken", "s", "Multiplies the damage bleeds do to you.", hidden())
stat("aoeAvoid", "Area Damage Taken", "s", "Multiplies the damage you take from area attacks.", hidden())
for _, s in ipairs(SCHOOLS) do stat("res_" .. s, "Resistance, " .. SCHOOL_NAME[s], "n", "Stops a part of " .. s .. " damage. How much depends on the caster's level: see Effective Health.") end
stat("absorb", "Absorb Shields", "n", "Damage your shields still take in.", hidden())
stat("thorns", "Damage to Attackers", "n", "What each melee attacker takes when it hits you.", hidden())
stat("healTaken", "Healing Received", "s", "Multiplies the healing you get.", hidden())

group("Regeneration")
stat("hpRegen", "Health, Out of Combat", "n", "Health per second while standing. Sitting gives a third more from spirit.", hidden({ decimals = 1, unit = " per sec" }))
stat("hpRegenCombat", "Health, In Combat", "n", "Health per second.", hidden({ decimals = 1, unit = " per sec" }))
stat("regenCombat", "Health Kept in Combat", "p", "How much of your health regeneration from spirit goes on in combat.", hidden())
stat("mana5", "Mana, Not Casting", "n", "Mana every 5 seconds, once you have not cast for 5 seconds.", { unit = " per 5 sec" })
stat("mana5c", "Mana, While Casting", "n", "Mana every 5 seconds within 5 seconds of a cast.", { unit = " per 5 sec" })
stat("regenCast", "Mana Kept While Casting", "p", "How much of your mana regeneration from spirit goes on while you cast.", hidden())
stat("energy", "Energy", "n", "Energy per second.", hidden({ decimals = 1, unit = " per sec" }))

group("Movement")
stat("run", "Ground Speed", "speed", "Your speed on foot, or on your mount while you ride. 100% is the game's original running speed.", hidden({ always = true }))
stat("fly", "Flying Speed", "speed", "Your speed in the air. 100% is the game's original running speed.", hidden({ always = true }))
stat("swim", "Swimming Speed", "speed", "100% is the game's original swimming speed.", hidden({ always = true }))
stat("slow", "Strongest Slow", "s", "The strongest slow on you now.", hidden())
stat("minSpeed", "Slowest You Can Get", "p", "Slows cannot take you below this.", hidden())
stat("safeFall", "Safe Fall", "n", "Yards you can fall further without being hurt.", hidden({ unit = " yd" }))

group("Resisting Effects")
for _, r in ipairs({ { "Stun", "stuns" }, { "Fear", "fears" }, { "Charm", "charms" }, { "Poly", "polymorphs" }, { "Root", "roots" }, { "Snare", "slows" }, { "Silence", "silences" }, { "Interrupt", "interrupts" }, { "Disarm", "disarms" }, { "Bleed", "bleeds" }, { "Magic", "magic effects" }, { "Curse", "curses" }, { "Disease", "diseases" }, { "Poison", "poisons" } }) do
	stat("res" .. r[1], "Resist " .. r[2]:gsub("^%l", string.upper):gsub(" %l", string.upper), "p", "Your chance to resist " .. r[2] .. " outright.", hidden())
end
for _, r in ipairs({ { "Stun", "Stun" }, { "Fear", "Fear" }, { "Root", "Root" }, { "Snare", "Slow" }, { "Silence", "Silence" }, { "Interrupt", "Interrupt" }, { "Disarm", "Disarm" }, { "Magic", "Magic Effect" }, { "Curse", "Curse" }, { "Disease", "Disease" }, { "Poison", "Poison" } }) do
	stat("dur" .. r[1], r[2] .. " Duration", "s", "How much longer or shorter these last on you.", hidden())
end
stat("dispel", "Dispel Resistance", "p", "The chance of your effects to resist being dispelled.", hidden())

group("Threat and Stealth")
for _, s in ipairs({ "phys", "holy", "fire", "nature", "frost", "shadow", "arcane" }) do stat("threat_" .. s, "Threat, " .. SCHOOL_NAME[s], "s", "Multiplies the threat of your " .. SCHOOL_NAME[s]:lower() .. " damage.", hidden()) end
stat("threatCrit", "Threat of Crits", "s", "Multiplies the threat of your critical hits.", hidden())
stat("stealth", "Stealth", "n", "Makes you harder to notice while you sneak.", hidden())
stat("stealthDet", "Stealth Detection", "n", "Helps you notice others who sneak.", hidden())
stat("invisDet", "Invisibility Detection", "n", "Helps you see the invisible.", hidden())
stat("notice", "Notice Distance", "n", "Changes how far away creatures notice you.", hidden({ unit = " yd" }))

group("Appearance and Rewards")
stat("size", "Character Size", "p", "The size of your model, with every buff that grows or shrinks it.", hidden({ always = true }))
stat("reach", "Reach", "n", "How far your body reaches in melee, in yards. It grows with your size.", hidden({ always = true, decimals = 2, unit = " yd" }))
stat("water", "Water Breathing", "yes", "Whether you can breathe under water.", hidden())
stat("breath", "Breath under Water", "s", "How much longer you can hold your breath.", hidden())
stat("petDmg", "Pet Damage", "s", "Multiplies your pet's damage.", hidden())
stat("xp", "Experience from Kills", "s", "More experience from kills.", hidden())
stat("xpQuest", "Experience from Quests", "s", "More experience from quests.", hidden())
stat("rep", "Reputation Gained", "s", "More reputation.", hidden())
stat("honor", "Honor Gained", "s", "More honor.", hidden())

local SHOW = {
	n = function (r, v) return num(v[1], r.decimals or (r.points and 1 or 0)) .. (r.unit or "") end,
	p = function (_, v) return pct(v[1]) end,
	s = function (_, v) return signed(v[1]) end,
	less = function (_, v) return v[1] > 0 and "-" .. pct(v[1]) or "0%" end,
	range = function (_, v) return (v[2] or 0) > 0 and num(v[1]) .. " to " .. num(v[2]) or "None" end,
	sec = function (_, v) return v[1] > 0 and num(v[1], 2) .. " sec" or "None" end,
	speed = function (_, v) return num(v[2]) .. "%, " .. num(v[1], 1) .. " yd/sec" end,
	yes = function (_, v) return v[1] ~= 0 and "Yes" or "No" end,
}

-- Whether a stat goes in Only What I Have.
local function has(r, v)
	if r.always then return true end
	if r.kind == "range" then return (v[2] or 0) > 0 end
	return math.abs(v[1] or 0) >= 0.005
end
J.StatsList, J.StatsHas = LIST, has -- tools/stats_test.lua

-----------------------------------------
-- state and requests

local state = { view = "M", stats = {}, target = nil, abilities = nil, work = {}, sources = {}, inspect = nil, who = nil }
local panel, renderAll

-- The player's choices, kept per character.
local function saved()
	JournalCharDB.stats = JournalCharDB.stats or {}
	local s = JournalCharDB.stats
	s.target = s.target or "R"
	if s.behind == nil then s.behind = true end
	s.armor = s.armor or 5000
	s.resilience = s.resilience or 500
	s.hands = s.hands or {}
	return s
end

local function targetFields()
	local s = saved()
	return s.target, s.behind and "1" or "0", tostring(s.armor), tostring(s.resilience)
end

-- Rows of numbers by their first value.
local function byKey(rows)
	local out = {}
	for _, r in ipairs(rows) do
		local values = {}
		for i = 2, #r do values[i - 1] = tonumber(r[i]) or 0 end
		out[tostring(r[1])] = values
	end
	return out
end

-- An answer counts only when nothing newer was asked for under the same name.
local asked = {}
local function ask(name, cmd, fields, done)
	asked[name] = (asked[name] or 0) + 1
	local mine = asked[name]
	J.Request(cmd, fields, function (result, err)
		if asked[name] ~= mine then return end
		done(result, err)
		if panel and panel:IsVisible() then renderAll() end
	end)
end

local function loadStats()
	local fields = state.view == "T" and { "T" } or nil
	ask("stats", "CSTS", fields, function (result, err)
		state.sources = {}
		if not result then
			state.stats, state.failed, state.who = nil, err, nil
			return
		end
		state.failed = nil
		state.stats = byKey(result.rows)
		state.who = { name = J.Unescape(tostring(result.meta[2] or "")), level = tonumber(result.meta[3]) or 0, class = tonumber(result.meta[4]) or 0, race = tonumber(result.meta[5]) or 0, player = result.meta[6] == "P" }
	end)
end

local function loadTarget()
	local t, behind, armor, resilience = targetFields()
	ask("target", "CSTD", { t, behind, armor, resilience }, function (result, err)
		state.target = result and byKey(result.rows) or nil
		state.noTarget = err == "none"
	end)
end

local function loadAbility(card)
	local pick = saved()[card]
	if not pick then
		asked[card] = (asked[card] or 0) + 1
		state.work[card] = nil
		return
	end
	local t, behind, armor, resilience = targetFields()
	ask(card, "CSTB", { tostring(pick.id), pick.mode, t, behind, armor, resilience }, function (result, err)
		if err == "unknown" then saved()[card] = nil end -- not known any more: a respec or a higher rank
		local work = result and byKey(result.rows) or nil
		if work then for k, v in pairs(work) do work[k] = v[1] end end
		state.work[card] = work
	end)
end

local function loadAbilities()
	ask("abilities", "CSTL", nil, function (result)
		if not result then return end
		state.abilities = { weapon = {}, spell = {} }
		for _, r in ipairs(result.rows) do
			local name, rank, icon = GetSpellInfo(r[1])
			if name then
				table.insert(state.abilities[r[2] == "W" and "weapon" or "spell"], { id = r[1], mode = r[3], name = name, rank = rank or "", icon = icon })
			end
		end
		for _, list in pairs(state.abilities) do
			table.sort(list, function (a, b)
				if a.mode ~= b.mode then return a.mode < b.mode end -- damage, healing, and what can't be worked out
				if a.name ~= b.name then return a.name < b.name end
				return a.id < b.id
			end)
		end
	end)
end

local function loadInspect()
	ask("inspect", "CSTI", nil, function (result)
		state.inspect = nil
		if not result then return end
		local info = { items = {}, points = {}, talents = { {}, {}, {} }, glyphs = {} }
		for _, r in ipairs(result.rows) do
			if r[1] == "I" then
				info.items[r[2]] = { id = r[3], link = string.format("item:%d:%d:%d:%d:%d:0:%d:%d:%d", r[3], r[4], r[5], r[6], r[7], r[8], r[9], tonumber(result.meta[3]) or 0) }
			elseif r[1] == "P" then
				info.points[r[2]] = r[3]
			elseif r[1] == "T" and info.talents[r[2]] then
				table.insert(info.talents[r[2]], { row = r[3], col = r[4], spell = r[5], rank = r[6], ranks = r[7] })
			elseif r[1] == "G" then
				table.insert(info.glyphs, { major = r[2] == 1, spell = r[3] })
			end
		end
		for _, list in ipairs(info.talents) do
			table.sort(list, function (a, b) return a.row < b.row or (a.row == b.row and a.col < b.col) end)
		end
		state.inspect = info
	end)
end

local function loadAll()
	if not J.serverReady then return end
	loadStats()
	if state.view == "T" then
		loadInspect()
	else
		loadTarget()
		loadAbility("weapon")
		loadAbility("spell")
		if not state.abilities then loadAbilities() end
	end
end

-----------------------------------------
-- what one ability comes to

-- What an ability does to n enemies: each one's average, and all of them together. The core splits the damage of an area ability that hits more than 10; a chain's next target takes a part of the one before.
local function toEnemies(work, n)
	if work.most > 0 then n = math.min(n, work.most) end
	n = math.max(1, n)
	local share = n > 10 and 10 / n or 1
	local direct = work.direct * (work.sharesDirect == 1 and share or 1)
	local over = work.over * (work.sharesOver == 1 and share or 1)
	local count = n
	if work.area ~= 1 and work.chain ~= 1 then
		count = 0
		for i = 0, n - 1 do count = count + work.chain ^ i end
	end
	local base = work.direct + work.over
	local each = direct + over
	return n, each, each * count, base > 0 and work.perSecond * each * count / base or 0
end
J.StatsToEnemies = toEnemies -- tools/stats_test.lua

local NOTES = {
	{ 0x01, "Worked out with 5 combo points." },
	{ 0x04, "Worked out with 30 rage." },
	{ 0x40, "Worked out with 5 doses of Deadly Poison on the target." },
	{ 0x20, "Does more when your diseases are on the target. They count for My Target." },
	{ 0x08, "Takes the place of your next white swing." },
	{ 0x02, "The game gives this ability special rules. Some may be missing here." },
}

-----------------------------------------
-- small pieces of the page

local function text(parent, font, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH(justify or "LEFT")
	return fs
end

-- A card in the left column: a border, a title, and lines that are made once and used again. Everything is on the card itself, so nothing is drawn behind it.
local function createCard(parent, title)
	local card = CreateFrame("Frame", nil, parent)
	card:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	card:SetBackdropBorderColor(0.75, 0.62, 0.35, 1)
	card.title = text(card, "GameFontNormal")
	card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
	card.title:SetText(title or "")
	card.lines = J.CreatePool(function ()
		local l = CreateFrame("Frame", nil, card)
		l:SetHeight(16)
		l:EnableMouse(true)
		l.left = text(l)
		l.left:SetPoint("LEFT", l, "LEFT", 0, 0)
		l.right = text(l, nil, "RIGHT")
		l.right:SetPoint("RIGHT", l, "RIGHT", 0, 0)
		return l
	end)
	function card:Begin(y)
		self.lines:Reset()
		self.y = y or 28
	end
	function card:Line(left, right, tip)
		local l = self.lines:Get()
		l:ClearAllPoints()
		l:SetPoint("TOPLEFT", self, "TOPLEFT", 12, -self.y)
		l:SetPoint("RIGHT", self, "RIGHT", -12, 0)
		l.left:SetText(left)
		l.right:SetText(right or "")
		if tip then J.SetTooltip(l, tip) else l:SetScript("OnEnter", nil) l:SetScript("OnLeave", nil) end
		self.y = self.y + 16
		return l
	end
	function card:Finish()
		self:SetHeight(self.y + 10)
		return self.y + 10
	end
	return card
end

local function createBar(parent)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetHeight(6)
	bar:SetStatusBarTexture(WHITE)
	bar:SetMinMaxValues(0, 1)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(bar)
	bg:SetTexture(0.15, 0.15, 0.15, 1)
	return bar
end

-- An action bar slot.
local function createSlot(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(SLOT, SLOT)
	b.icon = b:CreateTexture(nil, "BORDER")
	b.icon:SetAllPoints(b)
	local ring = b:CreateTexture(nil, "ARTWORK")
	ring:SetTexture("Interface\\Buttons\\UI-Quickslot2")
	ring:SetSize(SLOT * 64 / 37, SLOT * 64 / 37)
	ring:SetPoint("CENTER", b, "CENTER", 0, -1)
	b.on = b:CreateTexture(nil, "OVERLAY")
	b.on:SetTexture("Interface\\Buttons\\CheckButtonHilight")
	b.on:SetBlendMode("ADD")
	b.on:SetAllPoints(b)
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	return b
end

-- Buttons of which one is picked.
local function createChoice(parent, list, onPick, height)
	local buttons = {}
	for i, c in ipairs(list) do
		local b = J.CreateButton(parent, c.text, 60, height or 22)
		b:SetWidth(math.max(50, (b:GetFontString() and b:GetFontString():GetStringWidth() or 60) + 22))
		if i > 1 then b:SetPoint("LEFT", buttons[i - 1], "RIGHT", 2, 0) end
		b:SetScript("OnClick", function ()
			PlaySound("igMainMenuOptionCheckBoxOn")
			onPick(c.key)
		end)
		if c.tip then J.SetTooltip(b, c.tip, "ANCHOR_BOTTOM") end
		b.key = c.key
		buttons[i] = b
	end
	function buttons.Set(key)
		for _, b in ipairs(buttons) do if b.key == key then b:LockHighlight() else b:UnlockHighlight() end end
	end
	return buttons
end

-----------------------------------------
-- the picker: the abilities that can go in a slot

local picker
local function showPicker(owner, card)
	if picker and picker:IsShown() and picker.owner == owner then
		picker:Hide()
		return
	end
	if not picker then
		picker = CreateFrame("Frame", "JournalStatsPicker", UIParent)
		picker:SetFrameStrata("DIALOG")
		picker:SetSize(270, 330)
		picker:SetClampedToScreen(true)
		picker:EnableMouse(true)
		picker:SetBackdrop({ bgFile = WHITE, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		picker:SetBackdropColor(0.04, 0.04, 0.04, 0.98)
		picker:SetBackdropBorderColor(0.75, 0.62, 0.35, 1)
		picker.empty = text(picker, "GameFontDisable", "CENTER")
		picker.empty:SetPoint("CENTER", picker, "CENTER", 0, 0)
		picker.empty:SetWidth(220)
		picker.area = J.CreateScrollArea(picker)
		picker.area:SetPoint("TOPLEFT", picker, "TOPLEFT", 8, -8)
		picker.area:SetPoint("BOTTOMRIGHT", picker, "BOTTOMRIGHT", -28, 8)
		picker.rows = J.CreatePool(function ()
			local b = CreateFrame("Button", nil, picker.area.content)
			b:SetSize(230, 22)
			b.icon = b:CreateTexture(nil, "ARTWORK")
			b.icon:SetSize(18, 18)
			b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
			b.name = text(b, "GameFontHighlightSmall")
			b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
			b.kind = text(b, "GameFontDisableSmall", "RIGHT")
			b.kind:SetPoint("RIGHT", b, "RIGHT", -4, 0)
			b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			return b
		end)
		table.insert(UISpecialFrames, "JournalStatsPicker")
	end
	picker.owner = owner
	picker:ClearAllPoints()
	picker:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -4)
	picker:Show()
	picker.rows:Reset()
	local list = state.abilities and state.abilities[card] or {}
	for i, a in ipairs(list) do
		local b = picker.rows:Get()
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", picker.area.content, "TOPLEFT", 0, -(i - 1) * 22)
		b.icon:SetTexture(a.icon)
		b.name:SetText(a.mode == "U" and color(GRAY, a.name) or a.name)
		b.icon:SetDesaturated(a.mode == "U")
		b.kind:SetText(a.mode == "H" and "Healing" or a.mode == "U" and "Can't be worked out" or "")
		b:SetScript("OnClick", function ()
			if a.mode == "U" then return end
			PlaySound("igMainMenuOptionCheckBoxOn")
			saved()[card] = { id = a.id, mode = a.mode }
			state.work[card], state.enemies = nil, state.enemies or {}
			state.enemies[card] = 1
			picker:Hide()
			loadAbility(card)
			renderAll()
		end)
		b:SetScript("OnEnter", function (self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink("spell:" .. a.id)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
	end
	picker.area:SetContentHeight(#list * 22 + 4)
	picker.area:ScrollToTop()
	picker.empty:SetText(#list > 0 and "" or (state.abilities and "You know no ability that fits here." or "Loading..."))
end

-- A spell dragged from the spellbook onto a slot. True when the cursor held one.
local function dropSpell(card)
	local kind, slot, book = GetCursorInfo()
	if kind ~= "spell" then return false end
	ClearCursor()
	local link = GetSpellLink(slot, book)
	local id = link and tonumber(link:match("spell:(%d+)"))
	local name = id and GetSpellInfo(id)
	for _, a in ipairs(state.abilities and state.abilities[card] or {}) do
		if a.mode ~= "U" and (a.id == id or a.name == name) then
			saved()[card] = { id = a.id, mode = a.mode }
			state.enemies = state.enemies or {}
			state.enemies[card] = 1
			loadAbility(card)
			renderAll()
			return true
		end
	end
	J.Print((name or "That") .. " can't go there: " .. (card == "weapon" and "this slot takes attacks made with a weapon." or "this slot takes spells that do damage or heal."))
	return true
end

-----------------------------------------
-- the left column: what the stats come to

local function buildResults(host)
	local area = J.CreateScrollArea(host)
	area:SetPoint("TOPLEFT", host, "TOPLEFT", 4, -4)
	area:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -26, 4)
	local content = area.content

	-- Four figures at the top.
	local tiles = {}
	for i = 1, 4 do
		local t = createCard(content)
		t:SetHeight(64)
		t:EnableMouse(true)
		t.title:SetFontObject(GameFontNormalSmall)
		t.big = text(t, "GameFontHighlightLarge")
		t.big:SetPoint("TOPLEFT", t, "TOPLEFT", 12, -24)
		t.note = text(t, "GameFontDisableSmall")
		t.note:SetPoint("TOPLEFT", t, "TOPLEFT", 12, -45)
		tiles[i] = t
	end
	local function tile(i, title, big, note, tip)
		tiles[i].title:SetText(title)
		tiles[i].big:SetText(big)
		tiles[i].note:SetText(note)
		J.SetTooltip(tiles[i], tip)
	end

	local weapon, spell = createCard(content), createCard(content)
	local caps, ehp = createCard(content, "Caps"), createCard(content, "Effective Health")
	J.SetTooltip(ehp, "How much damage of each kind it takes to kill you: your health with armor, resistance, damage reduction, and against players resilience counted. Dodging and other luck is not.")

	-- The slots, the title, and the enemies slider of the weapon and the spell card.
	for name, card in pairs({ weapon = weapon, spell = spell }) do
		card.name = name
		card.slots = {}
		card.head = text(card, "GameFontNormal")
		card.head:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -56)
		card.big = text(card, "GameFontHighlightLarge", "RIGHT")
		card.big:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -54)
		card.pick = createSlot(card)
		card.pick:SetScript("OnClick", function (self, button)
			if dropSpell(name) then return end
			if button == "RightButton" then
				saved()[name] = nil
				loadAbility(name)
				renderAll()
			else
				showPicker(self, name)
			end
		end)
		card.pick:SetScript("OnReceiveDrag", function () dropSpell(name) end)
		card.pick:SetScript("OnEnter", function (self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			local pick = saved()[name]
			if pick then
				GameTooltip:SetHyperlink("spell:" .. pick.id)
				GameTooltip:AddLine("Click to pick another ability. Right-click to empty the slot.", 0.6, 0.6, 0.6, 1)
			else
				GameTooltip:SetText("Empty Slot", 1, 0.82, 0)
				GameTooltip:AddLine("Click to pick an ability, or drag one here from your spellbook.", 1, 1, 1, 1)
			end
			GameTooltip:Show()
		end)
		card.pick:SetScript("OnLeave", function () GameTooltip:Hide() end)
		card.pick:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -12)

		local slider = CreateFrame("Slider", "JournalStatsEnemies" .. name, card, "OptionsSliderTemplate")
		slider:SetHeight(16)
		slider:SetValueStep(1)
		slider:SetMinMaxValues(1, 25)
		_G[slider:GetName() .. "Low"]:SetText("")
		_G[slider:GetName() .. "High"]:SetText("")
		slider:SetScript("OnValueChanged", function (_, value)
			value = math.floor(value + 0.5)
			state.enemies = state.enemies or {}
			if state.enemies[name] == value or card.drawing then return end
			state.enemies[name] = value
			renderAll()
		end)
		slider:Hide()
		card.slider = slider
	end

	local HANDS = { { key = "mh", slot = 16, name = "Main Hand" }, { key = "oh", slot = 17, name = "Off Hand" }, { key = "rw", slot = 18, name = "Ranged" } }
	for i, h in ipairs(HANDS) do
		local b = createSlot(weapon)
		b:SetScript("OnClick", function ()
			if dropSpell("weapon") then return end
			local s = saved()
			if s.weapon then
				s.weapon = nil
				loadAbility("weapon")
			elseif h.key == "rw" then
				s.hands = { rw = true }
			else
				s.hands.rw = nil
				-- The last one on stays on.
				local other = h.key == "mh" and "oh" or "mh"
				if s.hands[h.key] == false or s.hands[other] == false or not state.target or not state.target.oh then s.hands[h.key] = nil else s.hands[h.key] = false end
			end
			renderAll()
		end)
		b:SetScript("OnReceiveDrag", function () dropSpell("weapon") end)
		b:SetScript("OnEnter", function (self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if not GameTooltip:SetInventoryItem("player", h.slot) then GameTooltip:SetText(h.key == "mh" and "Bare Hands" or h.name) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		weapon.slots[i] = b
	end
	local any = createSlot(spell)
	any.icon:SetTexture(ICONS .. "INV_Misc_QuestionMark")
	any:SetPoint("TOPLEFT", spell, "TOPLEFT", 12, -12)
	any:SetScript("OnClick", function ()
		if dropSpell("spell") then return end
		saved().spell = nil
		loadAbility("spell")
		renderAll()
	end)
	J.SetTooltip(any, "Any spell: how much of a spell's damage reaches the target on average.")
	spell.slots[1] = any

	-- One ability's lines.
	local function drawAbility(card, work)
		local healing = saved()[card.name].mode == "H"
		local label = GetSpellInfo(saved()[card.name].id) or ""
		card.head:SetText((healing and "Healing per Second" or card.name == "weapon" and "Ability DPS" or "Spell DPS"))
		card:Begin(74)
		if not work then
			card.big:SetText("")
			card:Line(color(GRAY, label), "Loading...")
			card.slider:Hide()
			return
		end
		local n, each, all, perSecond = toEnemies(work, state.enemies and state.enemies[card.name] or 1)
		card.big:SetText(num(perSecond))
		card:Line(color(GRAY, label .. (work.cooldown > 0 and ", used on cooldown" or ", used back to back")), "", "Used as often as its cast time, the global cooldown, and its cooldown allow. What it costs is not counted: that would take a rotation.")
		if work.paperOver > 0 and work.paperDirect > 0 then
			card:Line(healing and "Heals at Once" or "Direct, on Paper", num(work.paperDirect))
			card:Line("Over " .. num(work.duration, 1) .. " Seconds" .. (healing and "" or ", on Paper"), num(work.paperOver))
		elseif work.paperOver > 0 then
			card:Line("Over " .. num(work.duration, 1) .. " Seconds" .. (healing and "" or ", on Paper"), num(work.paperOver))
		else
			card:Line(healing and "Heals" or "On Paper", num(work.paperDirect))
		end
		card:Line(healing and "Average per Cast" or work.most ~= 1 and "Average on Each Enemy" or "Average on This Target", num(each), healing and "Crits counted." or "Misses, crits, and what armor or resistance stops counted.")
		if work.most ~= 1 then card:Line(healing and "All Targets Together" or "All Enemies Together", num(all)) end
		if not healing then card:Line(card.name == "weapon" and "Miss, Dodge, or Parry" or "Miss", pct(work.miss)) end
		card:Line("Crit", pct(work.crit))
		if not healing then card:Line("Stopped by Armor or Resistance", pct(work.stopped)) end
		card:Line("Time per Use", num(work.every, 2) .. " sec")
		if work.most ~= 1 then
			card.y = card.y + 18
			card.drawing = true
			card.slider:SetMinMaxValues(1, work.most > 0 and work.most or 25)
			card.slider:SetValue(n)
			card.drawing = false
			_G[card.slider:GetName() .. "Text"]:SetText((healing and "Targets: " or "Enemies Hit: ") .. n)
			card.slider:ClearAllPoints()
			card.slider:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -card.y)
			card.slider:SetPoint("RIGHT", card, "RIGHT", -14, 0)
			card.slider:Show()
			card.y = card.y + 20
			if not healing and work.sharesDirect + work.sharesOver > 0 then
				card:Line(color(GRAY, n > 10 and "Past 10 enemies the damage is split, so each takes less." or "Each takes full damage, up to 10 enemies."))
			end
		else
			card.slider:Hide()
		end
		for _, note in ipairs(NOTES) do
			if math.floor(work.notes / note[1]) % 2 == 1 then card:Line(color(GRAY, note[2])) end
		end
	end

	local function drawWeapon(d)
		local s = saved()
		local x = 12
		local on, dps, paper = {}, 0, 0
		local ranged = s.hands.rw and d.rw
		for i, h in ipairs(HANDS) do
			local b, row = weapon.slots[i], d[h.key]
			if row then
				local shown = not s.weapon and ((h.key == "rw" and ranged) or (h.key ~= "rw" and not ranged and s.hands[h.key] ~= false))
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", weapon, "TOPLEFT", x, -12)
				b.icon:SetTexture(GetInventoryItemTexture("player", h.slot) or ICONS .. "INV_Gauntlets_04")
				J.SetShown(b.on, shown)
				b:Show()
				x = x + SLOT + 8
				if shown then
					table.insert(on, { h = h, row = row })
					paper, dps = paper + row[10], dps + row[11]
				end
			else
				b:Hide()
			end
		end
		weapon.pick:ClearAllPoints()
		weapon.pick:SetPoint("TOPLEFT", weapon, "TOPLEFT", x, -12)
		local _, _, icon = GetSpellInfo(s.weapon and s.weapon.id or 0)
		weapon.pick.icon:SetTexture(icon or EMPTY_SLOT)
		J.SetShown(weapon.pick.on, s.weapon ~= nil)
		if s.weapon then
			drawAbility(weapon, state.work.weapon)
		else
			weapon.slider:Hide()
			weapon.head:SetText("White DPS")
			weapon.big:SetText(num(dps))
			weapon:Begin(74)
			for _, o in ipairs(on) do
				local r, range = o.row, state.stats and state.stats[o.h.key .. "Dmg"] or {}
				if #on > 1 then weapon:Line(color(GOLD, o.h.name), num(r[11]) .. " DPS") end
				weapon:Line("Damage", num(range[1]) .. " to " .. num(range[2]))
				weapon:Line("Average, Speed", num(r[8]) .. ", " .. num(r[9], 2) .. " sec")
				weapon:Line("DPS on Paper", num(r[10]), "Before misses, the target's armor, and crits.")
				for _, part in ipairs({ { 1, "Miss" }, { 2, "Dodge" }, { 3, "Parry" }, { 4, "Block" }, { 5, "Glancing Blow", "Only against creatures of your level or higher. It does less damage, and nothing prevents it." }, { 6, "Crit" }, { 7, "Normal Hit" } }) do
					if r[part[1]] > 0 or part[1] == 1 or part[1] >= 6 then weapon:Line(part[2], pct(r[part[1]]), part[3]) end
				end
				weapon:Line("Stopped by Armor", pct(r[12]))
			end
		end
		return dps, paper
	end

	local function drawSpell(d)
		local s = saved()
		J.SetShown(any.on, not s.spell)
		spell.pick:ClearAllPoints()
		spell.pick:SetPoint("TOPLEFT", spell, "TOPLEFT", 12 + SLOT + 8, -12)
		local _, _, icon = GetSpellInfo(s.spell and s.spell.id or 0)
		spell.pick.icon:SetTexture(icon or EMPTY_SLOT)
		J.SetShown(spell.pick.on, s.spell ~= nil)
		if s.spell then return drawAbility(spell, state.work.spell) end
		local r = d.spell
		spell.slider:Hide()
		spell.head:SetText("Spell Output")
		spell.big:SetText(num(r[4], 1) .. "%")
		spell:Begin(74)
		spell:Line("Miss", pct(r[1]))
		spell:Line("Crit", pct(r[2]), "The best of your schools.")
		spell:Line("A Crit Does", num(r[5], 2) .. " times the damage")
		spell:Line("Resisted on Average", pct(r[3]))
		spell:Line("1,000 Damage Becomes", num(r[4] * 10))
	end

	local CAPS = {
		{ "capMelee", "Melee Hit, Abilities", "%", "hit rating", "Your abilities never miss" },
		{ "capDual", "Melee Hit, Two Weapons", "%", "hit rating", "Your white swings never miss" },
		{ "capRanged", "Ranged Hit", "%", "hit rating", "Your shots never miss" },
		{ "capSpell", "Spell Hit", "%", "hit rating", "Your spells never miss" },
		{ "capDodge", "Expertise against Dodge", "", "expertise rating", "Can't dodge you" },
		{ "capParry", "Expertise against Parry", "", "expertise rating", "Can't parry you" },
		{ "capArp", "Armor Penetration", "%", "armor penetration rating", "More does nothing" },
		{ "capDefense", "Defense against Crits", "", "defense rating", "Can't crit you in melee" },
	}
	local bars = J.CreatePool(function () return createBar(caps) end)
	local function drawCaps(d)
		caps:Begin()
		bars:Reset()
		for _, c in ipairs(CAPS) do
			local r = d[c[1]]
			-- Armor penetration and defense only for those who gather them.
			local wanted = r and not ((c[1] == "capArp" and r[1] <= 0) or (c[1] == "capDefense" and not (state.stats and state.stats.defense and (state.stats.defense[2] or 0) > 0)))
			if wanted then
				local have, need, rating = r[1], r[2], r[3]
				local n = c[3] == "%" and 2 or 1
				caps:Line(c[2], num(have, n) .. c[3] .. " / " .. num(need, n) .. c[3])
				local bar = bars:Get()
				bar:ClearAllPoints()
				bar:SetPoint("TOPLEFT", caps, "TOPLEFT", 12, -caps.y)
				bar:SetPoint("RIGHT", caps, "RIGHT", -12, 0)
				local done = have >= need - 0.005
				bar:SetValue(need > 0 and math.max(0, math.min(1, have / need)) or 1)
				if done then bar:SetStatusBarColor(0.25, 0.75, 0.25) else bar:SetStatusBarColor(0.9, 0.7, 0.1) end
				caps.y = caps.y + 8
				local over = math.floor(-rating + 0.001)
				caps:Line(done and color(GREEN, c[5]) .. (over >= 1 and color(GRAY, ", " .. num(over) .. " " .. c[4] .. " over") or "") or color(GRAY, num(math.ceil(rating - 0.001)) .. " more " .. c[4]))
				caps.y = caps.y + 4
			end
		end
		return caps:Finish()
	end

	local function drawHealth(d)
		ehp:Begin()
		for _, s in ipairs({ "phys", "holy", "fire", "nature", "frost", "shadow", "arcane" }) do
			local r = d["ehp_" .. s]
			ehp:Line(SCHOOL_NAME[s] .. (r[2] >= 0.05 and color(GRAY, "  " .. num(r[2], 1) .. "% stopped by " .. (s == "phys" and "armor" or "resistance")) or ""), r[1] > 0 and num(r[1]) or "Immune")
		end
		local a = d.avoid
		ehp:Line("Attacks from the Front Avoided", pct(math.min(100, a[1] + a[2] + a[3])), "Miss " .. pct(a[1]) .. ", dodge " .. pct(a[2]) .. ", and parry " .. pct(a[3]) .. " against an attacker of this level. Not counted in effective health. Block: " .. pct(a[4]) .. ".")
		return ehp:Finish()
	end

	function host.Render()
		local d = state.target
		local width = math.max(200, content:GetWidth())
		local list = { weapon, spell, caps, ehp }
		J.SetShown(area, d ~= nil)
		if not d then return end
		local half = (width - 6) / 2
		for i, t in ipairs(tiles) do
			t:ClearAllPoints()
			t:SetWidth(half)
			t:SetPoint("TOPLEFT", content, "TOPLEFT", (i - 1) % 2 * (half + 6), -math.floor((i - 1) / 2) * 68)
		end
		local dps, paper = drawWeapon(d)
		if saved().weapon then
			-- The figure at the top stays the white damage of what is held.
			dps, paper = 0, 0
			for _, k in ipairs({ "mh", "oh" }) do if d[k] then dps, paper = dps + d[k][11], paper + d[k][10] end end
		end
		drawSpell(d)
		local worst, school
		for _, s in ipairs(SCHOOLS) do
			local v = d["ehp_" .. s][1]
			if v > 0 and (not worst or v < worst) then worst, school = v, s end
		end
		local health = state.stats and state.stats.hp and state.stats.hp[1] or 0
		tile(1, "White DPS", num(dps), num(paper) .. " on paper", "What your weapon does each second by swinging alone, on this target: misses, dodges, glancing blows, crits, and armor counted.")
		tile(2, "Spell Output", num(d.spell[4], 1) .. "%", "of a spell's damage on average", "How much of a spell's damage reaches this target on average: misses, crits, and resistance counted. Over 100% means your crits make up for the misses.")
		tile(3, "eHP, Physical", d.ehp_phys[1] > 0 and num(d.ehp_phys[1]) or "Immune", num(health) .. " health", "How much physical damage it takes to kill you, your armor and damage reduction counted.")
		tile(4, "eHP, Spells", worst and num(worst) or "Immune", school and "lowest: " .. SCHOOL_NAME[school] or "", "How much spell damage of your weakest school it takes to kill you, resistance and damage reduction counted.")
		local y = 140
		for _, card in ipairs(list) do
			local h = card == caps and drawCaps(d) or card == ehp and drawHealth(d) or card:Finish()
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			card:SetWidth(width)
			y = y + h + 6
		end
		area:SetContentHeight(y)
	end
end

-----------------------------------------
-- the left column of My Target: a player's gear, talents, and glyphs

local SLOTS = { { 1, "Head" }, { 2, "Neck" }, { 3, "Shoulder" }, { 15, "Back" }, { 5, "Chest" }, { 4, "Shirt" }, { 19, "Tabard" }, { 9, "Wrist" }, { 10, "Hands" }, { 6, "Waist" }, { 7, "Legs" }, { 8, "Feet" }, { 11, "Finger" }, { 12, "Finger" }, { 13, "Trinket" }, { 14, "Trinket" }, { 16, "Main Hand" }, { 17, "Off Hand" }, { 18, "Ranged" } }

local function buildInspect(host)
	local area = J.CreateScrollArea(host)
	area:SetPoint("TOPLEFT", host, "TOPLEFT", 4, -4)
	area:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -26, 4)
	local content = area.content
	local note = text(host, "GameFontHighlight", "CENTER")
	note:SetPoint("CENTER", host, "CENTER", 0, 0)
	note:SetWidth(320)

	local heads = J.CreatePool(function () return text(content, "GameFontNormal") end)
	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, content)
		b:SetHeight(24)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(20, 20)
		b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
		b.name = text(b, "GameFontHighlightSmall")
		b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
		b.side = text(b, "GameFontDisableSmall", "RIGHT")
		b.side:SetPoint("RIGHT", b, "RIGHT", -6, 0)
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		return b
	end)

	function host.Render()
		heads:Reset()
		rows:Reset()
		local info = state.inspect
		J.SetShown(area, info ~= nil)
		note:SetText(info and "" or state.who and not state.who.player and "Only players have gear and talents to look at." or state.who and "Loading..." or "")
		if not info then return end
		local width, y = math.max(200, content:GetWidth()), 6
		local function head(label)
			local fs = heads:Get()
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", content, "TOPLEFT", 6, -y)
			fs:SetText(label)
			y = y + 20
		end
		local function row(icon, name, side, link, onClick)
			local b = rows:Get()
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			b:SetWidth(width)
			b.icon:SetTexture(icon)
			b.name:SetText(name)
			b.side:SetText(side)
			b:SetScript("OnEnter", function (self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetHyperlink(link)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function () GameTooltip:Hide() end)
			b:SetScript("OnClick", onClick)
			y = y + 24
		end
		head("Gear")
		for _, slot in ipairs(SLOTS) do
			local item = info.items[slot[1]]
			if item then
				local name, link, quality = GetItemInfo(item.link)
				if not name then J.QueryItem(item.id) end
				local r, g, b = GetItemQualityColor(quality or 1)
				row(J.ItemIcon(item.id), name and string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, name) or "Loading...", slot[2], item.link, function ()
					if link then HandleModifiedItemClick(link) end
				end)
			end
		end
		y = y + 8
		head("Talents: " .. (info.points[1] or 0) .. " / " .. (info.points[2] or 0) .. " / " .. (info.points[3] or 0))
		for tree = 1, 3 do
			if #info.talents[tree] > 0 then
				y = y + 4
				head(color(GRAY, "Tree " .. tree .. ", " .. (info.points[tree] or 0) .. " points"))
				for _, t in ipairs(info.talents[tree]) do
					local name, _, icon = GetSpellInfo(t.spell)
					row(icon, name or "", t.rank .. " / " .. t.ranks, "spell:" .. t.spell)
				end
			end
		end
		if #info.glyphs > 0 then
			y = y + 8
			head("Glyphs")
			for _, major in ipairs({ true, false }) do
				for _, g in ipairs(info.glyphs) do
					if g.major == major then
						local name, _, icon = GetSpellInfo(g.spell)
						row(icon, name or "", major and "Major" or "Minor", "spell:" .. g.spell)
					end
				end
			end
		end
		area:SetContentHeight(y + 6)
	end
	J.On("ITEM_INFO", function () if host:IsVisible() and state.inspect then J.Debounce("tofu-stats-items", 0.2, host.Render) end end)
end

-----------------------------------------
-- the right column: every stat

local COLUMNS = { 0, 0.42, 0.63, 0.86 }

local function statTooltip(row, r, v)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetText(r.title and r.title(state.stats) or r.name, 1, 0.82, 0)
	GameTooltip:AddLine(r.tip, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("Total", SHOW[r.kind](r, v), 0.8, 0.8, 0.8, 1, 1, 1)
	if r.rating and #v >= 4 then
		local unit = r.points and "" or "%"
		GameTooltip:AddDoubleLine("From " .. num(v[2]) .. " rating", num(v[3], 2) .. unit, 0.8, 0.8, 0.8, 1, 1, 1)
		GameTooltip:AddDoubleLine("From everything else", num(v[4], 2) .. unit, 0.8, 0.8, 0.8, 1, 1, 1)
	end
	local list = state.sources[r.key]
	if type(list) == "table" and #list > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Talents and buffs", 1, 0.82, 0)
		for i, s in ipairs(list) do
			if i > 14 then GameTooltip:AddLine("and " .. (#list - 14) .. " more", 0.6, 0.6, 0.6) break end
			GameTooltip:AddDoubleLine(GetSpellInfo(s[1]) or ("Spell " .. s[1]), (s[2] > 0 and "+" or "") .. num(s[2]) .. (s[3] == "p" and "%" or ""), 0.8, 0.8, 0.8, 1, 1, 1)
		end
	end
	if r.hidden then GameTooltip:AddLine("The game's own character window doesn't show this.", 0.6, 0.6, 0.6, 1) end
	GameTooltip:Show()
end

local function buildList(host)
	local choice = createChoice(host, { { key = "have", text = "Only What I Have" }, { key = "all", text = "Every Stat" } }, function (key)
		saved().every = key == "all"
		renderAll()
	end)
	choice[1]:SetPoint("TOPLEFT", host, "TOPLEFT", 8, -8)
	local search = J.CreateEditBox(host, 120)
	search:SetPoint("LEFT", choice[2], "RIGHT", 14, 0)
	search:SetScript("OnTextChanged", function () J.Debounce("tofu-stats-search", 0.15, function () if host.Render and host:IsVisible() then host.Render() end end) end)
	J.SetTooltip(search, "Search the stats by name.")
	local count = text(host, "GameFontDisableSmall", "RIGHT")
	count:SetPoint("TOPRIGHT", host, "TOPRIGHT", -10, -13)
	local titles = {}
	for i, label in ipairs({ "Stat", "Total", "Rating", "Other" }) do
		titles[i] = text(host, "GameFontNormalSmall")
		titles[i]:SetText(label)
	end
	local legend = text(host, "GameFontDisableSmall")
	legend:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 10, 8)
	legend:SetText(color(GOLD, "*") .. " not in the game's own character window. Hover a stat for where it comes from.")

	local area = J.CreateScrollArea(host)
	area:SetPoint("TOPLEFT", host, "TOPLEFT", 6, -52)
	area:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -26, 24)
	local content = area.content
	local heads = J.CreatePool(function () return text(content, "GameFontNormal") end)
	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, content)
		b:SetHeight(17)
		b.cells = {}
		for i = 1, 4 do b.cells[i] = text(b) end
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		b:SetScript("OnEnter", function (self)
			local r, v = self.r, self.v
			statTooltip(self, r, v)
			if state.sources[r.key] == nil then
				local sources = state.sources
				sources[r.key] = false
				local fields = { r.key }
				if state.view == "T" then fields[2] = "T" end
				J.Request("CSTH", fields, function (result)
					if not result then sources[r.key] = nil return end
					sources[r.key] = result.rows
					if state.sources == sources and self:IsVisible() and self.r == r and GameTooltip:IsOwned(self) then statTooltip(self, r, v) end
				end)
			end
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end)

	function host.Render()
		local every = saved().every
		choice.Set(every and "all" or "have")
		heads:Reset()
		rows:Reset()
		if not state.stats then
			count:SetText("")
			return
		end
		local width = math.max(200, content:GetWidth())
		for i, t in ipairs(titles) do
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", host, "TOPLEFT", 12 + COLUMNS[i] * width, -36)
		end
		local want = (search:GetText() or ""):lower()
		local y, shown, total = 2, 0, 0
		for _, g in ipairs(LIST) do
			local started = false
			for _, r in ipairs(g.rows) do
				local v = state.stats[r.key]
				if v and #v > 0 then
					total = total + 1
					local name = r.title and r.title(state.stats) or r.name
					if (every or has(r, v)) and (want == "" or (name .. " " .. g.group):lower():find(want, 1, true)) then
						if not started then
							started = true
							local h = heads:Get()
							h:ClearAllPoints()
							h:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -(y + 6))
							h:SetText(g.group)
							y = y + 24
						end
						local b = rows:Get()
						b.r, b.v = r, v
						b:ClearAllPoints()
						b:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
						b:SetWidth(width)
						local rated = r.rating and #v >= 4
						local unit = r.points and "" or "%"
						local cells = { name .. (r.hidden and color(GOLD, " *") or ""), SHOW[r.kind](r, v), rated and num(v[2]) .. " = " .. num(v[3], 2) .. unit or "", rated and num(v[4], 2) .. unit or "" }
						for i, cell in ipairs(b.cells) do
							cell:ClearAllPoints()
							cell:SetPoint("LEFT", b, "LEFT", 6 + COLUMNS[i] * width, 0)
							cell:SetText(cells[i])
							if has(r, v) then cell:SetTextColor(1, 1, 1) else cell:SetTextColor(0.5, 0.5, 0.5) end
						end
						y = y + 17
						shown = shown + 1
					end
				end
			end
		end
		count:SetText(shown .. " of " .. total)
		area:SetContentHeight(y + 6)
	end
end

-----------------------------------------
-- the page

local function build(p)
	panel = p
	local body = CreateFrame("Frame", nil, p)
	body:SetAllPoints(p)
	local status = text(p, "GameFontNormalLarge", "CENTER")
	status:SetPoint("CENTER", p, "CENTER", 0, 20)
	status:SetWidth(560)

	local views = createChoice(body, { { key = "M", text = "My Character" }, { key = "T", text = "My Target", tip = "The stats of the player or creature you have targeted, and a player's gear, talents, and glyphs. Enemies too." } }, function (key)
		state.view, state.stats, state.who, state.inspect, state.failed = key, nil, nil, nil, nil
		loadAll()
		renderAll()
	end)
	views[1]:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -4)
	local who = text(body, "GameFontHighlight")
	who:SetPoint("LEFT", views[2], "RIGHT", 12, 0)

	-- The second row: the target the left column is worked out against.
	local bar = CreateFrame("Frame", nil, body)
	bar:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -30)
	bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -30)
	bar:SetHeight(26)
	local against = text(bar, "GameFontNormalSmall")
	against:SetPoint("LEFT", bar, "LEFT", 8, 0)
	against:SetText("Against")
	local function changed()
		loadTarget()
		loadAbility("weapon")
		loadAbility("spell")
		renderAll()
	end
	local targets = createChoice(bar, TARGETS, function (key)
		saved().target = key
		changed()
	end)
	targets[1]:SetPoint("LEFT", against, "RIGHT", 8, 0)
	local sides = createChoice(bar, { { key = "B", text = "Behind", tip = "You attack from behind: nothing can parry or block, and players can't dodge." }, { key = "F", text = "Front", tip = "You attack from the front." } }, function (key)
		saved().behind = key == "B"
		changed()
	end)
	sides[1]:SetPoint("LEFT", targets[#targets], "RIGHT", 14, 0)
	local boxes = {}
	for i, spec in ipairs({ { "armor", "Armor", 60000 }, { "resilience", "Resilience", 3000 } }) do
		local label = text(bar, "GameFontNormalSmall")
		label:SetText(spec[2])
		label:SetPoint("LEFT", i == 1 and sides[2] or boxes[1].box, "RIGHT", 12, 0)
		local box = J.CreateEditBox(bar, 44, true)
		box:SetMaxLetters(5)
		box:SetPoint("LEFT", label, "RIGHT", 8, 0)
		box:SetScript("OnTextChanged", function (self)
			local value = math.min(spec[3], tonumber(self:GetText()) or 0)
			if value == saved()[spec[1]] then return end
			saved()[spec[1]] = value
			J.Debounce("tofu-stats-boxes", 0.5, function () if p:IsVisible() then changed() end end)
		end)
		boxes[i] = { label = label, box = box, key = spec[1] }
	end

	local left = J.CreateInset(body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -58)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(LEFT_WIDTH)
	local results = CreateFrame("Frame", nil, left)
	results:SetAllPoints(left)
	buildResults(results)
	local inspect = CreateFrame("Frame", nil, left)
	inspect:SetAllPoints(left)
	buildInspect(inspect)
	local empty = text(left, "GameFontHighlight", "CENTER")
	empty:SetPoint("CENTER", left, "CENTER", 0, 0)
	empty:SetWidth(320)
	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	local list = CreateFrame("Frame", nil, right)
	list:SetAllPoints(right)
	buildList(list)

	renderAll = function ()
		if not p:IsVisible() then return end
		if not J.serverReady then
			body:Hide()
			status:SetText(J.noServer and "The journal's server part isn't answering." or "Loading...")
			status:Show()
			return
		end
		status:Hide()
		body:Show()
		local s, mine = saved(), state.view == "M"
		views.Set(state.view)
		local w = state.who
		if w then
			who:SetText(w.name .. color(GRAY, "  Level " .. w.level .. " " .. (w.player and (J.RACE_NAME[w.race] or "") .. " " .. (J.ClassName(w.class) or "") or "creature")))
		else
			who:SetText(state.failed == "none" and color(GRAY, "Target a player or a creature you can see.") or state.failed and color(RED, "The stats couldn't be loaded. Try again in a moment.") or "")
		end
		J.SetShown(bar, mine)
		targets.Set(s.target)
		sides.Set(s.behind and "B" or "F")
		for _, b in ipairs(boxes) do
			J.SetShown(b.label, s.target == "P")
			J.SetShown(b.box, s.target == "P")
			if not b.box:HasFocus() and tonumber(b.box:GetText()) ~= s[b.key] then b.box:SetText(tostring(s[b.key])) end
		end
		J.SetShown(results, mine)
		J.SetShown(inspect, not mine)
		empty:SetText(mine and not state.target and (state.noTarget and "Target a player or a creature you can see, or pick another target above." or "Loading...") or "")
		if mine then results.Render() else inspect.Render() end
		list.Render()
	end

	p.Open = function ()
		loadAll()
		renderAll()
	end

	-- Everything the numbers depend on, while the page is open.
	local watch = CreateFrame("Frame", nil, p)
	for _, event in ipairs({ "UNIT_AURA", "UNIT_STATS", "UNIT_INVENTORY_CHANGED", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_ATTACK_SPEED", "UNIT_MAXHEALTH", "COMBAT_RATING_UPDATE", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "GLYPH_ADDED", "GLYPH_REMOVED", "GLYPH_UPDATED", "UPDATE_SHAPESHIFT_FORM", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "PLAYER_TARGET_CHANGED" }) do watch:RegisterEvent(event) end
	watch:SetScript("OnEvent", function (_, event, unit)
		if event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "ACTIVE_TALENT_GROUP_CHANGED" then state.abilities = nil end
		if not p:IsVisible() or not J.serverReady then return end
		local usesTarget = state.view == "T" or saved().target == "T"
		if event == "PLAYER_TARGET_CHANGED" then
			if not usesTarget then return end
			if state.view == "T" then state.stats, state.who, state.inspect, state.failed = nil, nil, nil, nil end
			state.target = saved().target ~= "T" and state.target or nil
		elseif event:find("^UNIT_") and unit ~= "player" and not (unit == "target" and usesTarget) then
			return
		end
		-- Buffs come and go all the time in a fight: ask less often there.
		if watch.waiting then return end
		watch.waiting = true
		J.After(InCombatLockdown() and 2 or 0.5, function ()
			watch.waiting = nil
			if p:IsVisible() and J.serverReady then
				loadAll()
				renderAll()
			end
		end)
	end)

	J.On("READY", function () if p:IsVisible() then p.Open() end end)
	J.On("NO_SERVER", function () if p:IsVisible() then renderAll() end end)
end

Journal.TofuTab("stats", {
	enabled = true,
	icon = ICONS .. "INV_Misc_Spyglass_02",
	build = build,
	onShow = function (p) if p.Open then p.Open() end end,
	onHide = function () if picker then picker:Hide() end end,
})

-----------------------------------------
-- the buttons on the game's character window

local function windowButton(name, parent, size, icon, title, tip, key)
	local b = CreateFrame("Button", name, parent)
	b:SetSize(size, size)
	b:SetFrameLevel(parent:GetFrameLevel() + 5)
	local t = b:CreateTexture(nil, "ARTWORK")
	t:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
	t:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
	t:SetTexture(ICONS .. icon)
	t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 8 })
	b:SetBackdropBorderColor(0.75, 0.62, 0.35, 1)
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	b:SetScript("OnClick", function ()
		PlaySound("igCharacterInfoTab")
		J.ToggleSection(key)
	end)
	J.SetTooltip(b, function (tooltip)
		tooltip:SetText(title, 1, 0.82, 0)
		tooltip:AddLine(tip, 1, 1, 1, 1)
	end)
	return b
end

if PaperDollFrame and MagicResFrame5 then
	windowButton("JournalStatsButton", PaperDollFrame, 28, "INV_Misc_Spyglass_02", "Character Stats", "Opens every stat of your character in the Journal, with caps, damage, and effective health.", "stats"):SetPoint("TOP", MagicResFrame5, "BOTTOM", 0, -14)
end
if PlayerTitleFrame and PlayerTitleFrameButton then
	-- On the title dropdown, so it hides with it when the character has no title.
	windowButton("JournalTitlesButton", PlayerTitleFrame, 16, "INV_Scroll_11", "Titles", "Opens the Titles page of the Journal.", "titles"):SetPoint("LEFT", PlayerTitleFrameButton, "RIGHT", 0, 0)
end
