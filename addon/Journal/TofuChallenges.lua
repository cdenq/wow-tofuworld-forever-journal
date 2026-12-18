-- Tofu Worldview fork: the Challenges tab (batch dec18-journal, T3). Server prefix CHL (src/JournalTofuChallenges.cpp).
--
-- One card per challenge of the Shrine of Challenge (mod-challenge-modes): whether this character has it active, finished it, or never took it, its rules, and its level 80 rewards as the server's live settings have them; the Master of Challenges progress above; and, for a Progression character, its raid tier and the next gate.

local J = Journal

local STATUS = {
	[0] = { "Not taken", 0.6, 0.6, 0.6 },
	[1] = { "Active", 0.4, 1, 0.4 },
	[2] = { "Completed", 1, 0.82, 0 },
	[3] = { "Dead", 1, 0.3, 0.3 },
}
local PROGRESSION = 10
local TIER_MAX = 18

local function loadChallenges(done)
	J.Request("CHL", nil, function (result)
		if not result then done(nil) return end
		local meta = result.meta
		local out = {
			on = tonumber(meta[2]) == 1, master = tonumber(meta[3]) or 0, masterGold = tonumber(meta[4]) or 0,
			masterDone = tonumber(meta[5]) or 0, masterOf = tonumber(meta[6]) or 0,
			list = {}, byIndex = {}, progression = nil,
		}
		local function card(index)
			local c = out.byIndex[index]
			if not c then
				c = { index = index, rules = {}, items = {}, codes = {} }
				out.byIndex[index] = c
			end
			return c
		end
		for _, r in ipairs(result.rows) do
			local kind = r[1]
			if kind == "C" then
				local c = card(tonumber(r[2]) or -1)
				c.status = tonumber(r[3]) or 0
				c.endLevel = tonumber(r[4]) or 0
				c.talents = tonumber(r[5]) or 0
				c.gold = tonumber(r[6]) or 0
				c.achievement = tonumber(r[7]) or 0
				c.titleBit = tonumber(r[8]) or -1
				c.name = J.Unescape(tostring(r[9] or "-"))
				c.title = J.Unescape(tostring(r[10] or "-"))
				table.insert(out.list, c)
			elseif kind == "R" then
				table.insert(card(tonumber(r[2]) or -1).rules, J.Unescape(tostring(r[3] or "-")))
			elseif kind == "I" then
				table.insert(card(tonumber(r[2]) or -1).items, { item = tonumber(r[3]) or 0, count = tonumber(r[4]) or 1 })
			elseif kind == "K" then
				table.insert(card(tonumber(r[2]) or -1).codes, J.Unescape(tostring(r[3] or "-")))
			elseif kind == "P" then
				out.progression = { tier = tonumber(r[2]) or 0, name = J.Unescape(tostring(r[3] or "-")), next = J.Unescape(tostring(r[4] or "-")) }
			end
		end
		done(out)
	end)
end

local function achievementName(id)
	local ok, _, name = pcall(GetAchievementInfo, id)
	return ok and name or ("Achievement " .. id)
end

local function createBar(parent)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(0.9, 0.7, 0.1)
	bar:SetHeight(14)
	bar.bg = bar:CreateTexture(nil, "BACKGROUND")
	bar.bg:SetAllPoints(bar)
	bar.bg:SetTexture(0, 0, 0, 0.5)
	bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.text:SetPoint("CENTER", bar, "CENTER", 0, 0)
	return bar
end

local function build(panel)
	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(560)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	-----------------------------------------
	-- top: Master of Challenges, and the Progression tier

	local top = J.CreateInset(body)
	top:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	top:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
	top:SetHeight(78)

	local masterTitle = top:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	masterTitle:SetPoint("TOPLEFT", top, "TOPLEFT", 12, -10)
	masterTitle:SetText("Master of Challenges")
	local masterText = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	masterText:SetPoint("TOPLEFT", masterTitle, "BOTTOMLEFT", 0, -4)
	masterText:SetWidth(380)
	masterText:SetJustifyH("LEFT")
	local masterBar = createBar(top)
	masterBar:SetPoint("BOTTOMLEFT", top, "BOTTOMLEFT", 12, 10)
	masterBar:SetWidth(380)
	local masterLink = CreateFrame("Button", nil, top)
	masterLink:SetAllPoints(masterTitle)

	local progTitle = top:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	progTitle:SetPoint("TOPLEFT", top, "TOP", 20, -10)
	progTitle:SetText("Progression")
	local progText = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	progText:SetPoint("TOPLEFT", progTitle, "BOTTOMLEFT", 0, -4)
	progText:SetPoint("RIGHT", top, "RIGHT", -12, 0)
	progText:SetJustifyH("LEFT")
	local progBar = createBar(top)
	progBar:SetPoint("BOTTOMLEFT", top, "BOTTOM", 20, 10)
	progBar:SetPoint("RIGHT", top, "RIGHT", -12, 0)
	progBar:SetStatusBarColor(0.3, 0.6, 1)

	-----------------------------------------
	-- the cards

	local area = J.CreateScrollArea(body)
	area:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -6)
	area:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -22, 0)
	local content = area.content

	local cards = J.CreatePool(function ()
		local f = J.CreateInset(content)
		f.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		f.name:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
		f.badge = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		f.badge:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
		f.rules = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.rules:SetJustifyH("LEFT")
		f.rules:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -6)
		f.rewardHead = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		f.rewardHead:SetJustifyH("LEFT")
		f.rewards = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.rewards:SetJustifyH("LEFT")
		f.achievement = CreateFrame("Button", nil, f)
		f.achievement.text = f.achievement:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.achievement.text:SetPoint("TOPLEFT", f.achievement, "TOPLEFT", 0, 0)
		f.achievement.text:SetJustifyH("LEFT")
		local hl = f.achievement:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(f.achievement)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		f.achievement:SetScript("OnClick", function (self)
			if self.id and Journal.OpenAchievement then Journal.OpenAchievement(self.id) end
		end)
		f.achievement:SetScript("OnEnter", function (self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("Click to open the achievement.", 1, 1, 1)
			GameTooltip:Show()
		end)
		f.achievement:SetScript("OnLeave", function () GameTooltip:Hide() end)
		f.items = {}
		return f
	end)

	local function itemButton(f, i)
		local b = f.items[i]
		if not b then
			b = J.CreateItemButton(f, 30)
			b:SetScript("OnEnter", function (self) if self.item then J.ShowItemTooltip(self, self.item) end end)
			b:SetScript("OnLeave", function () GameTooltip:Hide() end)
			b:SetScript("OnClick", function (self)
				if self.item then J.HandleItemClick(self.item) end
			end)
			f.items[i] = b
		end
		return b
	end

	local function layoutCard(f, c, width)
		f:SetWidth(width)
		local inner = width - 24
		f.name:SetText(c.name)
		local st = STATUS[c.status] or STATUS[0]
		f.badge:SetText(st[1])
		f.badge:SetTextColor(st[2], st[3], st[4])
		f.rules:SetWidth(inner)
		f.rules:SetText(table.concat(c.rules, ""))
		local y = -10 - 20 - 6 - f.rules:GetStringHeight() - 10
		f.rewardHead:ClearAllPoints()
		f.rewardHead:SetPoint("TOPLEFT", f, "TOPLEFT", 12, y)
		f.rewardHead:SetText(c.endLevel > 0 and ("Rewards at level " .. c.endLevel) or "Rewards at level 80")
		y = y - 18
		local lines = {}
		if c.talents > 0 then table.insert(lines, "+" .. c.talents .. " bonus talent point" .. (c.talents == 1 and "" or "s")) end
		if c.gold > 0 then table.insert(lines, J.Money(c.gold)) end
		for _, code in ipairs(c.codes) do table.insert(lines, "Redemption code: " .. code) end
		f.rewards:ClearAllPoints()
		f.rewards:SetPoint("TOPLEFT", f, "TOPLEFT", 16, y)
		f.rewards:SetWidth(inner - 4)
		f.rewards:SetText(table.concat(lines, "\n"))
		if #lines > 0 then y = y - f.rewards:GetStringHeight() - 4 end
		if c.achievement > 0 then
			local a = f.achievement
			a:ClearAllPoints()
			a:SetPoint("TOPLEFT", f, "TOPLEFT", 16, y)
			a:SetWidth(inner - 4)
			a.text:SetWidth(inner - 4)
			local title = c.title ~= "" and ("  |cffffffffTitle: " .. c.title:gsub("%%s", UnitName("player")) .. "|r") or ""
			a.text:SetText("|cffffd200Achievement: " .. achievementName(c.achievement) .. "|r" .. title)
			a:SetHeight(a.text:GetStringHeight() + 2)
			a.id = c.achievement
			a:Show()
			y = y - a:GetHeight() - 4
		else
			f.achievement:Hide()
		end
		for _, b in ipairs(f.items) do b:Hide() end
		local x = 16
		for i, it in ipairs(c.items) do
			local b = itemButton(f, i)
			if x + 30 > width - 12 then
				x = 16
				y = y - 34
			end
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
			local _, _, quality = GetItemInfo(it.item)
			if not quality then J.QueryItem(it.item) end
			b:SetItem(J.ItemIcon(it.item), quality, it.count)
			b.item = it.item
			b:Show()
			x = x + 34
		end
		if #c.items > 0 then y = y - 34 end
		local height = -y + 8
		f:SetHeight(height)
		return height
	end

	local data
	local loading = false

	local function render()
		if not J.serverReady then
			body:Hide()
			status:SetText(J.noServer and "The journal's server part isn't answering." or "Loading...")
			status:Show()
			return
		end
		if not data then
			body:Hide()
			status:SetText("Loading challenges...")
			status:Show()
			if loading then return end
			loading = true
			loadChallenges(function (d)
				loading = false
				if not d then
					status:SetText("The challenges couldn't be loaded. Try again in a moment.")
					return
				end
				data = d
				render()
			end)
			return
		end
		if not data.on then
			body:Hide()
			status:SetText("Challenges are off on this server.")
			status:Show()
			return
		end
		status:Hide()
		body:Show()

		-- Master of Challenges
		local masterHas = data.master > 0 and select(5, pcall(GetAchievementInfo, data.master))
		local parts = { string.format("Earn all %d challenge achievements on one character.", data.masterOf) }
		local okm, _, _, _, _, _, _, _, _, _, _, rewardText = pcall(GetAchievementInfo, data.master)
		if okm and rewardText and rewardText ~= "" then table.insert(parts, rewardText .. ".") end
		if data.masterGold > 0 then table.insert(parts, "Letter from Rhonin: " .. J.Money(data.masterGold) .. ".") end
		masterText:SetText(table.concat(parts, " "))
		masterBar:SetMinMaxValues(0, math.max(1, data.masterOf))
		masterBar:SetValue(data.masterDone)
		masterBar.text:SetText(masterHas and "Completed" or (data.masterDone .. " / " .. data.masterOf))
		masterLink:SetScript("OnClick", function ()
			if data.master > 0 and Journal.OpenAchievement then Journal.OpenAchievement(data.master) end
		end)

		-- Progression
		local p = data.progression
		local prog = data.byIndex[PROGRESSION]
		if p then
			progText:SetText("Tier " .. p.tier .. ": " .. p.name .. (p.next ~= "" and p.next ~= "..." and ("\nNext: " .. p.next) or ""))
			progBar:SetMinMaxValues(0, TIER_MAX)
			progBar:SetValue(p.tier)
			progBar.text:SetText(p.tier .. " / " .. TIER_MAX)
			progBar:Show()
		else
			progText:SetText(prog and "This character is not on Progression. It can only be taken at level 1, at the Shrine of Challenge." or "Progression is off on this server.")
			progBar:Hide()
		end

		-- the cards, two to a row
		cards:Reset()
		local width = math.max(560, area:GetWidth() or 840)
		local cardWidth = math.floor((width - 10) / 2)
		local y, rowHeight = 0, 0
		for i, c in ipairs(data.list) do
			local f = cards:Get()
			local h = layoutCard(f, c, cardWidth)
			local col = (i - 1) % 2
			if col == 0 and i > 1 then
				y = y - rowHeight - 8
				rowHeight = 0
			end
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", content, "TOPLEFT", col * (cardWidth + 10), y)
			rowHeight = math.max(rowHeight, h)
		end
		if #data.list == 0 then
			status:SetText("No challenges are offered on this server.")
			status:Show()
		end
		area:SetContentHeight(-y + rowHeight + 8)
	end

	panel.Render = function ()
		-- The character's state changes as it plays: ask again each time the tab is shown.
		data = nil
		render()
	end

	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
end

Journal.TofuTab("challenges", {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01",
	build = build,
	onShow = function (p) if p.Render then p.Render() end end,
})
