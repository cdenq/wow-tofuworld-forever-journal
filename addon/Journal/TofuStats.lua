-- Tofu Worldview fork: the Character Stats tab, and the Stats and Titles buttons on the game's character window. Server prefix CST (src/JournalTofuStats.cpp).
--
-- A snapshot of the character: three cards at the top say what its stats come to against a target (white damage or one ability, spells, and effective health), and under them stands every stat with its rating, what the rating is worth, everything else, and its cap. The title bar's Filter picks the stats and the sections. The server works every number out; nothing is measured in a fight. GearScore and the average item level are TofuGearScore.lua's; inspecting enemies is TofuInspect.lua's.

local J = Journal

local ICONS = "Interface\\Icons\\"
local EMPTY_SLOT = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local GOLD, GRAY, GREEN, RED = "ffffd200", "ff9d9d9d", "ff40ff40", "ffff6060"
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
-- key: the server's. show(v) turns its numbers into the Total text; without one it is a number (kind "n"), a percent ("p"), or a percent that adds to or takes from what is normal ("s"). hidden: the game's own character window does not show it. always: listed without "Stats you don't have" even at its normal value. rating: the row has the rating columns.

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

local state = { stats = nil, target = nil, abilities = nil, work = {}, sources = {} }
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
	s.closed = s.closed or {} -- the sections folded in the list
	s.every = nil -- before 2026-12-26; the Filter button now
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
	ask("stats", "CSTS", nil, function (result, err)
		state.sources = {}
		state.stats, state.failed = result and byKey(result.rows) or nil, err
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

local function loadAll()
	if not J.serverReady then return end
	loadStats()
	loadTarget()
	loadAbility("weapon")
	loadAbility("spell")
	if not state.abilities then loadAbilities() end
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

-- A card: a border, a title, and lines that are made once and used again. Everything is on the card itself, so nothing is drawn behind it.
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
-- the three cards: what the stats come to

local HANDS = { { key = "mh", slot = 16, name = "Main Hand" }, { key = "oh", slot = 17, name = "Off Hand" }, { key = "rw", slot = 18, name = "Ranged" } }

-- What one hand's swing or shot turns into, for a hover.
local OUTCOMES = { { 1, "Miss" }, { 2, "Dodge" }, { 3, "Parry" }, { 4, "Block" }, { 5, "Glancing Blow" }, { 6, "Crit" }, { 7, "Normal Hit" } }
local function handTooltip(hand, row)
	return function (tooltip)
		local range = state.stats and state.stats[hand.key .. "Dmg"] or {}
		tooltip:SetText(hand.name, 1, 0.82, 0)
		tooltip:AddDoubleLine("Damage", num(range[1]) .. " to " .. num(range[2]), 0.8, 0.8, 0.8, 1, 1, 1)
		tooltip:AddDoubleLine("Average, Speed", num(row[8]) .. ", " .. num(row[9], 2) .. " sec", 0.8, 0.8, 0.8, 1, 1, 1)
		for _, o in ipairs(OUTCOMES) do
			if row[o[1]] > 0 then tooltip:AddDoubleLine(o[2], pct(row[o[1]]), 0.8, 0.8, 0.8, 1, 1, 1) end
		end
		tooltip:AddDoubleLine("Stopped by Armor", pct(row[12]), 0.8, 0.8, 0.8, 1, 1, 1)
		tooltip:AddDoubleLine("DPS on Paper", num(row[10]), 0.8, 0.8, 0.8, 1, 1, 1)
		tooltip:AddDoubleLine("DPS on This Target", num(row[11]), 0.8, 0.8, 0.8, 1, 1, 1)
	end
end

-- content: the frame the cards stand on. Returns draw(d, width), which gives the height they take.
local function buildCards(content)
	local weapon, spell, health = createCard(content), createCard(content), createCard(content, "Effective Health")
	for _, card in ipairs({ weapon, spell, health }) do
		card.big = text(card, "GameFontHighlightLarge")
		card.big:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -72)
		card.note = text(card, "GameFontDisableSmall")
		card.note:SetPoint("LEFT", card.big, "RIGHT", 6, -1)
	end

	-- The slots and the enemies slider of the weapon and the spell card.
	for name, card in pairs({ weapon = weapon, spell = spell }) do
		card.name = name
		card.slots = {}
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
	any:SetPoint("TOPLEFT", spell, "TOPLEFT", 12, -30)
	any:SetScript("OnClick", function ()
		if dropSpell("spell") then return end
		saved().spell = nil
		loadAbility("spell")
		renderAll()
	end)
	J.SetTooltip(any, "Any spell: how much of a spell's damage reaches the target on average.")
	for i, k in ipairs({ { key = "phys", icon = "INV_Shield_06", tip = "Effective health against physical damage." }, { key = "spell", icon = "Spell_Fire_FireBolt02", tip = "Effective health against the school of magic you resist least." } }) do
		local b = createSlot(health)
		b.icon:SetTexture(ICONS .. k.icon)
		b:SetPoint("TOPLEFT", health, "TOPLEFT", 12 + (i - 1) * (SLOT + 8), -30)
		b:SetScript("OnClick", function ()
			PlaySound("igMainMenuOptionCheckBoxOn")
			saved().health = k.key
			renderAll()
		end)
		J.SetTooltip(b, k.tip)
		b.key = k.key
		health.slots = health.slots or {}
		health.slots[i] = b
	end

	-- One ability's lines.
	local function drawAbility(card, work)
		local healing = saved()[card.name].mode == "H"
		local label = GetSpellInfo(saved()[card.name].id) or ""
		card.title:SetText(healing and "Healing per Second" or card.name == "weapon" and "Ability DPS" or "Spell DPS")
		card:Begin(98)
		if not work then
			card.big:SetText("")
			card.note:SetText("Loading...")
			card.slider:Hide()
			return
		end
		local n, each, all, perSecond = toEnemies(work, state.enemies and state.enemies[card.name] or 1)
		card.big:SetText(num(perSecond))
		card.note:SetText(label)
		card:Line(color(GRAY, work.cooldown > 0 and "Used on cooldown" or "Used back to back"), "", "Used as often as its cast time, the global cooldown, and its cooldown allow. What it costs is not counted: that would take a rotation.")
		if work.paperOver > 0 and work.paperDirect > 0 then
			card:Line(healing and "Heals at Once" or "Direct, on Paper", num(work.paperDirect))
			card:Line("Over " .. num(work.duration, 1) .. " Sec" .. (healing and "" or ", on Paper"), num(work.paperOver))
		elseif work.paperOver > 0 then
			card:Line("Over " .. num(work.duration, 1) .. " Sec" .. (healing and "" or ", on Paper"), num(work.paperOver))
		else
			card:Line(healing and "Heals" or "On Paper", num(work.paperDirect))
		end
		card:Line(healing and "Average per Cast" or work.most ~= 1 and "Average on Each Enemy" or "Average on This Target", num(each), healing and "Crits counted." or "Misses, crits, and what armor or resistance stops counted.")
		if work.most ~= 1 then card:Line(healing and "All Targets Together" or "All Enemies Together", num(all)) end
		if not healing then card:Line(card.name == "weapon" and "Miss, Dodge, or Parry" or "Miss", pct(work.miss)) end
		card:Line("Crit", pct(work.crit))
		if not healing then card:Line("Armor or Resistance Stops", pct(work.stopped)) end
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
				card:Line(color(GRAY, n > 10 and "The damage is split" or "Full damage to each"), "", "Up to 10 enemies each take full damage. Past 10 the damage is split, so each takes less.")
			end
		else
			card.slider:Hide()
		end
		local notes = {}
		for _, note in ipairs(NOTES) do
			if math.floor(work.notes / note[1]) % 2 == 1 then table.insert(notes, note[2]) end
		end
		if #notes > 0 then card:Line(color(GRAY, "How this was worked out"), "", table.concat(notes, "\n")) end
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
				b:SetPoint("TOPLEFT", weapon, "TOPLEFT", x, -30)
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
		weapon.pick:SetPoint("TOPLEFT", weapon, "TOPLEFT", x, -30)
		local _, _, icon = GetSpellInfo(s.weapon and s.weapon.id or 0)
		weapon.pick.icon:SetTexture(icon or EMPTY_SLOT)
		J.SetShown(weapon.pick.on, s.weapon ~= nil)
		if s.weapon then return drawAbility(weapon, state.work.weapon) end
		weapon.slider:Hide()
		weapon.title:SetText(ranged and "Ranged Damage" or "Melee Damage")
		weapon.big:SetText(num(dps))
		weapon.note:SetText("White DPS")
		weapon:Begin(98)
		weapon:Line("On Paper", num(paper), "What you would do each second with no misses, no armor, and no crits.")
		if #on > 1 then
			for _, o in ipairs(on) do weapon:Line(o.h.name, num(o.row[11]) .. " DPS", handTooltip(o.h, o.row)) end
		end
		local first = on[1]
		if not first then return end
		local r, tip = first.row, handTooltip(first.h, first.row)
		weapon:Line("Average, Speed", num(r[8]) .. ", " .. num(r[9], 2) .. " sec", tip)
		weapon:Line("Miss", pct(r[1]), tip)
		if r[2] + r[3] > 0 then weapon:Line("Dodge, Parry", pct(r[2]) .. ", " .. pct(r[3]), tip) end
		if r[5] > 0 then weapon:Line("Glancing Blow", pct(r[5]), "Only against creatures of your level or higher. It does less damage, and nothing prevents it.") end
		weapon:Line("Crit", pct(r[6]), tip)
		weapon:Line("Armor Stops", pct(r[12]), tip)
	end

	local function drawSpell(d)
		local s = saved()
		J.SetShown(any.on, not s.spell)
		spell.pick:ClearAllPoints()
		spell.pick:SetPoint("TOPLEFT", spell, "TOPLEFT", 12 + SLOT + 8, -30)
		local _, _, icon = GetSpellInfo(s.spell and s.spell.id or 0)
		spell.pick.icon:SetTexture(icon or EMPTY_SLOT)
		J.SetShown(spell.pick.on, s.spell ~= nil)
		if s.spell then return drawAbility(spell, state.work.spell) end
		local r = d.spell
		spell.slider:Hide()
		spell.title:SetText("Spell Output")
		spell.big:SetText(num(r[4], 1) .. "%")
		spell.note:SetText("of a spell lands")
		spell:Begin(98)
		spell:Line("Miss", pct(r[1]))
		spell:Line("Crit", pct(r[2]), "The best of your schools.")
		spell:Line("A Crit Does", num(r[5], 2) .. " times the damage")
		spell:Line("Resisted on Average", pct(r[3]))
		spell:Line("1,000 Damage Becomes", num(r[4] * 10), "Misses, crits, and resistance counted. More than 1,000 means your crits make up for the misses.")
	end

	local function drawHealth(d)
		local worst, school
		for _, s in ipairs(SCHOOLS) do
			local v = d["ehp_" .. s][1]
			if v > 0 and (not worst or v < worst) then worst, school = v, s end
		end
		local magic = saved().health == "spell"
		for _, b in ipairs(health.slots) do J.SetShown(b.on, (b.key == "spell") == magic) end
		local shown = magic and (worst or 0) or d.ehp_phys[1]
		health.big:SetText(shown > 0 and num(shown) or "Immune")
		health.note:SetText(not magic and "Physical" or school and SCHOOL_NAME[school] .. ", your lowest" or "Spells")
		health:Begin(98)
		health:Line("Health", num(state.stats and state.stats.hp and state.stats.hp[1] or 0))
		for _, s in ipairs({ "phys", "holy", "fire", "nature", "frost", "shadow", "arcane" }) do
			local r = d["ehp_" .. s]
			health:Line(SCHOOL_NAME[s] .. (r[2] >= 0.05 and color(GRAY, "  " .. num(r[2], 1) .. "% stopped") or ""), r[1] > 0 and num(r[1]) or "Immune", "How much " .. SCHOOL_NAME[s]:lower() .. " damage it takes to kill you: your health with " .. (s == "phys" and "armor" or "resistance") .. ", damage reduction, and against players resilience counted. Dodging and other luck is not.")
		end
		local a = d.avoid
		health:Line("Front Attacks Avoided", pct(math.min(100, a[1] + a[2] + a[3])), "Miss " .. pct(a[1]) .. ", dodge " .. pct(a[2]) .. ", and parry " .. pct(a[3]) .. " against an attacker of this level. Not counted in effective health. Block: " .. pct(a[4]) .. ".")
	end

	return function (d, width)
		for _, card in ipairs({ weapon, spell, health }) do J.SetShown(card, d ~= nil) end
		if not d then return 0 end
		drawWeapon(d)
		drawSpell(d)
		drawHealth(d)
		local tall, each = 0, math.floor((width - 16) / 3)
		for i, card in ipairs({ weapon, spell, health }) do
			tall = math.max(tall, card:Finish())
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", content, "TOPLEFT", (i - 1) * (each + 8), 0)
			card:SetWidth(each)
		end
		for _, card in ipairs({ weapon, spell, health }) do card:SetHeight(tall) end
		return tall
	end
end

-----------------------------------------
-- the list of every stat, with the caps

local COLUMNS = { 0, 0.29, 0.46, 0.62, 0.72 }

-- The caps of a stat: the server's keys, with the name of what each is for when the stat has more than one.
local CAPS = {
	mhit = { { "capMelee", "%", "hit rating", "your abilities never miss" }, { "capDual", "%", "hit rating", "your white swings never miss", "With Two Weapons, White Swings" } },
	rhit = { { "capRanged", "%", "hit rating", "your shots never miss" } },
	shit = { { "capSpell", "%", "hit rating", "your spells never miss" } },
	expMh = { { "capDodge", "", "expertise rating", "can't dodge you" }, { "capParry", "", "expertise rating", "can't parry you", "Against Parry" } },
	arp = { { "capArp", "%", "armor penetration rating", "more does nothing", nil, true } },
	defense = { { "capDefense", "", "defense rating", "can't crit you in melee", nil, true } },
}

-- A cap in words, and how full its bar is.
local function capText(c, r)
	local have, need, rating = r[1], r[2], r[3]
	local n = c[2] == "%" and 2 or 1
	local done = have >= need - 0.005
	local over = math.floor(-rating + 0.001)
	local what = done and color(GREEN, "Capped: " .. c[4]) .. (over >= 1 and color(GRAY, ", " .. num(over) .. " over") or "") or color(GRAY, num(have, n) .. c[2] .. " / " .. num(need, n) .. c[2] .. ", " .. num(math.ceil(rating - 0.001)) .. " more " .. c[3])
	return what, need > 0 and math.max(0, math.min(1, have / need)) or 1, done
end
J.StatsCapText = capText -- tools/stats_test.lua

local function statTooltip(row, r, v)
	GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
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
		GameTooltip:AddLine("Where it comes from", 1, 0.82, 0)
		for i, s in ipairs(list) do
			if i > 14 then GameTooltip:AddLine("and " .. (#list - 14) .. " more", 0.6, 0.6, 0.6) break end
			GameTooltip:AddDoubleLine(s[1] == 0 and "Tofu Worldview (everyone)" or GetSpellInfo(s[1]) or ("Spell " .. s[1]), (s[2] > 0 and "+" or "") .. num(s[2]) .. (s[3] == "p" and "%" or ""), 0.8, 0.8, 0.8, 1, 1, 1)
		end
	end
	if r.hidden then GameTooltip:AddLine("The game's own character window doesn't show this.", 0.6, 0.6, 0.6, 1) end
	GameTooltip:Show()
end

-- The title bar's Filter: which stats and which sections. An entry is { stat, its values, its section }.
local cats = {
	{ key = "zero", text = "Stats you don't have", section = "Show", default = false, test = function (e) return not has(e.r, e.v) end, tip = "Every stat there is, also those you have nothing in." },
	{ key = "stock", text = "Stats the game shows", section = "Show", test = function (e) return not e.r.hidden end },
	{ key = "hidden", text = "Stats the game hides", section = "Show", test = function (e) return e.r.hidden end },
}
for i, g in ipairs(LIST) do table.insert(cats, { key = "group" .. i, text = g.group, section = "Sections", test = function (e) return e.group == g end }) end
J.RegisterFilter("stats", cats)

-- content: the frame the list stands on. Returns draw(width, top), which gives where the list ends.
local function buildList(content)
	local title = text(content, "GameFontNormalLarge")
	title:SetText("All Stats")
	local count = text(content, "GameFontDisableSmall")
	count:SetPoint("LEFT", title, "RIGHT", 10, -1)
	local search = J.CreateEditBox(content, 150)
	search:SetScript("OnTextChanged", function () J.Debounce("tofu-stats-search", 0.15, function () if panel and panel:IsVisible() then renderAll() end end) end)
	J.SetTooltip(search, "Search the stats by name.")
	local function closed() return saved().closed end
	local fold = J.CreateFoldButton(content, function () return next(closed()) == nil end, function (open)
		saved().closed = {}
		if not open then for _, g in ipairs(LIST) do saved().closed[g.group] = true end end
		renderAll()
	end)
	local titles = {}
	for i, label in ipairs({ "Stat", "Total", "Rating", "Other", "Cap" }) do
		titles[i] = text(content, "GameFontNormalSmall")
		titles[i]:SetText(label)
	end
	local legend = text(content, "GameFontDisableSmall")
	legend:SetText(color(GOLD, "*") .. " not in the game's own character window. Hover a stat for where it comes from.")

	local heads = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, content)
		b:SetHeight(22)
		b.caret = b:CreateTexture(nil, "ARTWORK")
		b.caret:SetSize(J.CARET_SIZE, J.CARET_SIZE)
		b.caret:SetPoint("LEFT", b, "LEFT", 2, 0)
		b.name = text(b, "GameFontNormal")
		b.name:SetPoint("LEFT", b.caret, "RIGHT", 5, 0)
		b.count = text(b, "GameFontDisableSmall")
		b.count:SetPoint("LEFT", b.name, "RIGHT", 8, 0)
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		b:SetScript("OnClick", function (self)
			PlaySound("igMainMenuOptionCheckBoxOn")
			closed()[self.group] = not closed()[self.group] or nil
			renderAll()
		end)
		return b
	end)
	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, content)
		b.cells = {}
		for i = 1, 5 do b.cells[i] = text(b) end
		b.bar = createBar(b)
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		b:SetScript("OnEnter", function (self)
			local r, v = self.r, self.v
			statTooltip(self, r, v)
			if state.sources[r.key] == nil then
				local sources = state.sources
				sources[r.key] = false
				J.Request("CSTH", { r.key }, function (result)
					if not result then sources[r.key] = nil return end
					sources[r.key] = result.rows
					if state.sources == sources and self:IsVisible() and self.r == r and GameTooltip:IsOwned(self) then statTooltip(self, r, v) end
				end)
			end
		end)
		b:SetScript("OnLeave", function () GameTooltip:Hide() end)
		return b
	end)

	-- One row: the stat's cells, and its cap when it has one. extra: a further cap of the stat above, with its own name.
	local function drawRow(width, y, r, v, cap, extra)
		local b = rows:Get()
		b.r, b.v = r, v
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
		b:SetWidth(width)
		local rated = not extra and r.rating and #v >= 4
		local unit = r.points and "" or "%"
		local name = r.title and r.title(state.stats) or r.name
		local cells = { extra and color(GRAY, "    " .. extra) or name .. (r.hidden and color(GOLD, " *") or ""), not extra and SHOW[r.kind](r, v) or "", rated and num(v[2]) .. " = " .. num(v[3], 2) .. unit or "", rated and num(v[4], 2) .. unit or "" }
		local bar = b.bar
		J.SetShown(bar, cap ~= nil)
		local tall = cap and 28 or 18
		b:SetHeight(tall)
		if cap then
			local words, full, done = capText(cap[1], cap[2])
			cells[5] = words
			bar:ClearAllPoints()
			bar:SetPoint("TOPLEFT", b, "TOPLEFT", 6 + COLUMNS[5] * width, -4)
			bar:SetPoint("RIGHT", b, "RIGHT", -8, 0)
			bar:SetValue(full)
			if done then bar:SetStatusBarColor(0.25, 0.75, 0.25) else bar:SetStatusBarColor(0.9, 0.7, 0.1) end
		end
		local lit = has(r, v)
		for i, cell in ipairs(b.cells) do
			cell:ClearAllPoints()
			if i == 5 then cell:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6 + COLUMNS[5] * width, 2) else cell:SetPoint("LEFT", b, "LEFT", 6 + COLUMNS[i] * width, 0) end
			cell:SetText(cells[i] or "")
			if lit then cell:SetTextColor(1, 1, 1) else cell:SetTextColor(0.5, 0.5, 0.5) end
		end
		return y + tall
	end

	return function (width, y)
		heads:Reset()
		rows:Reset()
		title:ClearAllPoints()
		title:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -(y + 5))
		fold:ClearAllPoints()
		fold:SetPoint("TOPRIGHT", content, "TOPRIGHT", -4, -y)
		fold:Update()
		search:ClearAllPoints()
		search:SetPoint("RIGHT", fold, "LEFT", -8, 0)
		y = y + 30
		for i, t in ipairs(titles) do
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", content, "TOPLEFT", 6 + COLUMNS[i] * width, -y)
		end
		y = y + 16
		local shown, total = 0, 0
		if state.stats then
			local want = (search:GetText() or ""):lower()
			local passes = J.FilterTest("stats")
			for _, g in ipairs(LIST) do
				local found = {}
				for _, r in ipairs(g.rows) do
					local v = state.stats[r.key]
					if v and #v > 0 then
						total = total + 1
						local name = r.title and r.title(state.stats) or r.name
						if passes({ r = r, v = v, group = g }) and (want == "" or (name .. " " .. g.group):lower():find(want, 1, true)) then table.insert(found, { r = r, v = v }) end
					end
				end
				if #found > 0 then
					shown = shown + #found
					-- A search looks into closed sections too.
					local open = want ~= "" or not closed()[g.group]
					local h = heads:Get()
					h.group = g.group
					h:ClearAllPoints()
					h:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + 4))
					h:SetWidth(width)
					h.name:SetText(g.group)
					h.count:SetText(open and "" or #found .. (#found == 1 and " stat" or " stats"))
					J.SetCaret(h.caret, open)
					y = y + 28
					for _, f in ipairs(open and found or {}) do
						local mine = {}
						for _, c in ipairs(CAPS[f.r.key] or {}) do
							local cap = state.target and state.target[c[1]]
							-- Armor penetration and defense only for those who gather them.
							if cap and (not c[6] or (f.v[2] or 0) > 0) then table.insert(mine, { c, cap }) end
						end
						local first = mine[1] and not mine[1][1][5] and table.remove(mine, 1) or nil
						y = drawRow(width, y, f.r, f.v, first)
						for _, cap in ipairs(mine) do y = drawRow(width, y, f.r, f.v, cap, cap[1][5]) end
					end
				end
			end
		end
		count:SetText(state.stats and shown .. " of " .. total or "")
		J.SetShown(legend, shown > 0)
		legend:ClearAllPoints()
		legend:SetPoint("TOPLEFT", content, "TOPLEFT", 6, -(y + 10))
		return y + 28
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

	local who = text(body, "GameFontHighlight")
	who:SetPoint("TOPLEFT", body, "TOPLEFT", 8, -8)
	local gear = CreateFrame("Frame", nil, body)
	gear:SetPoint("LEFT", who, "RIGHT", 14, 0)
	gear:SetHeight(16)
	gear:EnableMouse(true)
	gear.text = text(gear)
	gear.text:SetPoint("LEFT", gear, "LEFT", 0, 0)
	J.SetTooltip(gear, J.GearScoreTooltip)

	local function changed()
		loadTarget()
		loadAbility("weapon")
		loadAbility("spell")
		renderAll()
	end
	-- What the cards and the caps are worked out against, and from which side.
	local against = J.CreateDropdown(body, 240, function ()
		local s = saved()
		local items = { { text = "Against", isTitle = true, notCheckable = true } }
		for _, t in ipairs(TARGETS) do
			table.insert(items, { text = t.text, checked = s.target == t.key, tooltipTitle = t.text, tooltipText = t.tip, func = function ()
				s.target = t.key
				CloseDropDownMenus()
				changed()
			end })
		end
		table.insert(items, { text = "Attacking From", isTitle = true, notCheckable = true })
		for _, side in ipairs({ { true, "Behind", "Nothing can parry or block, and players can't dodge." }, { false, "Front", "Creatures and players can also parry and block." } }) do
			table.insert(items, { text = side[2], checked = s.behind == side[1], tooltipTitle = side[2], tooltipText = side[3], func = function ()
				s.behind = side[1]
				CloseDropDownMenus()
				changed()
			end })
		end
		return items
	end)
	against:SetPoint("TOPRIGHT", body, "TOPRIGHT", -4, -4)
	local boxes = {}
	for i, spec in ipairs({ { "resilience", "Resilience", 3000 }, { "armor", "Armor", 60000 } }) do
		local box = J.CreateEditBox(body, 44, true)
		box:SetMaxLetters(5)
		box:SetPoint("RIGHT", i == 1 and against or boxes[1].label, "LEFT", -10, 0)
		local label = text(body, "GameFontNormalSmall")
		label:SetText(spec[2])
		label:SetPoint("RIGHT", box, "LEFT", -8, 0)
		box:SetScript("OnTextChanged", function (self)
			local value = math.min(spec[3], tonumber(self:GetText()) or 0)
			if value == saved()[spec[1]] then return end
			saved()[spec[1]] = value
			J.Debounce("tofu-stats-boxes", 0.5, function () if p:IsVisible() then changed() end end)
		end)
		boxes[i] = { label = label, box = box, key = spec[1] }
	end

	local area = J.CreateScrollArea(body)
	area:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -34)
	area:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -26, 4)
	local content = area.content
	local note = text(content, "GameFontHighlight")
	note:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -14)
	local drawCards, drawList = buildCards(content), buildList(content)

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
		local s = saved()
		who:SetText((UnitPVPName and UnitPVPName("player") or UnitName("player")) or "")
		gear.text:SetText(J.GearScoreText("player"))
		gear:SetWidth(math.max(10, gear.text:GetStringWidth() or 10))
		local name = ""
		for _, t in ipairs(TARGETS) do if t.key == s.target then name = t.text end end
		against:SetText("Against: " .. name .. ", " .. (s.behind and "Behind" or "Front"))
		for _, b in ipairs(boxes) do
			J.SetShown(b.label, s.target == "P")
			J.SetShown(b.box, s.target == "P")
			if not b.box:HasFocus() and tonumber(b.box:GetText()) ~= s[b.key] then b.box:SetText(tostring(s[b.key])) end
		end
		local width = math.max(300, content:GetWidth())
		note:SetText(state.failed and color(RED, "The stats couldn't be loaded. Try again in a moment.") or not state.target and (state.noTarget and "Target a player or a creature you can see, or pick another target at the top right." or "Loading...") or "")
		local y = drawCards(not state.failed and state.target or nil, width)
		area:SetContentHeight(drawList(width, math.max(y, 34) + 10))
	end

	p.Open = function ()
		loadAll()
		renderAll()
	end
	J.On("FILTER_CHANGED", function (scope) if scope == "stats" and p:IsVisible() then renderAll() end end)
	J.On("ITEM_INFO", function () if p:IsVisible() then J.Debounce("tofu-stats-items", 0.3, renderAll) end end)

	-- Everything the numbers depend on, while the page is open.
	local watch = CreateFrame("Frame", nil, p)
	for _, event in ipairs({ "UNIT_AURA", "UNIT_STATS", "UNIT_INVENTORY_CHANGED", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_ATTACK_SPEED", "UNIT_MAXHEALTH", "COMBAT_RATING_UPDATE", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "GLYPH_ADDED", "GLYPH_REMOVED", "GLYPH_UPDATED", "UPDATE_SHAPESHIFT_FORM", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "PLAYER_TARGET_CHANGED" }) do watch:RegisterEvent(event) end
	watch:SetScript("OnEvent", function (_, event, unit)
		if event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "ACTIVE_TALENT_GROUP_CHANGED" then state.abilities = nil end
		if not p:IsVisible() or not J.serverReady then return end
		local usesTarget = saved().target == "T"
		if event == "PLAYER_TARGET_CHANGED" then
			if not usesTarget then return end
			state.target = nil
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
if PlayerTitleFrame then
	-- At the left end of the title dropdown (its art starts 16 pixels in), so it hides with it when the character has no title.
	windowButton("JournalTitlesButton", PlayerTitleFrame, 16, "INV_Scroll_11", "Titles", "Opens the Titles page of the Journal.", "titles"):SetPoint("RIGHT", PlayerTitleFrame, "LEFT", 15, 9)
end
