-- Tofu Worldview fork: the Patch Notes tab and its login pop-up. Server prefix PNT (src/JournalTofuPatches.cpp).
--
-- The tab: every patch at the left, newest first, and the picked one's notes at the right. The pop-up: at login, the patches this client has not seen yet, all in one window. The server remembers what a client has seen by TOFU_CLIENT_ID, a hash the Tofu launcher writes into the TofuClientId addon, so a PC's other accounts and characters do not get the pop-up again; a client without one is counted by its account.

local J = Journal

local ROW_HEIGHT = 34
local POPUP_WIDTH, POPUP_MIN, POPUP_MAX = 430, 170, 480
local TAG_COLORS = { Added = "ff40ff40", Changed = "ffffd200", Fixed = "ff69ccf0", Removed = "ffff6060" }

-- "Added: x" with its tag colored.
local function noteText(note)
	local tag, rest = note:match("^(%a+):%s*(.*)$")
	local color = tag and TAG_COLORS[tag]
	if not color then return note end
	return "|c" .. color .. tag .. ":|r " .. rest
end

-- Splits a raw row on ',' into at most n values (the last keeps any further commas).
local function split(row, n)
	local out, start = {}, 1
	while #out < n - 1 do
		local at = row:find(",", start, true)
		if not at then break end
		table.insert(out, row:sub(start, at - 1))
		start = at + 1
	end
	table.insert(out, row:sub(start))
	return unpack(out)
end

-- P and B rows as a list of { number, version, date, title, notes }, in the order sent; loose = the B rows whose patch was not sent.
local function readRows(rows)
	local list, byNumber, loose = {}, {}, {}
	for _, r in ipairs(rows) do
		local kind, number, a, b, c = split(r[1], 5)
		number = tonumber(number)
		if kind == "P" and number then
			local p = { number = number, version = J.Unescape(a or "-"), date = J.Unescape(b or "-"), title = J.Unescape(c or "-"), notes = {} }
			byNumber[number] = p
			table.insert(list, p)
		elseif kind == "B" and number then
			local _, _, text = split(r[1], 3)
			table.insert(byNumber[number] and byNumber[number].notes or loose, J.Unescape(text or "-"))
		end
	end
	return list, loose
end

-- Draws patches into a scroll area's content, one under the other; returns the height used.
local function createWriter(content)
	local lines = {}
	local used = 0
	local function line(font, text, x, y, width)
		used = used + 1
		local fs = lines[used]
		if not fs then
			fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			fs:SetJustifyH("LEFT")
			fs:SetSpacing(2)
			lines[used] = fs
		end
		fs:SetFontObject(font)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
		fs:SetWidth(width - x)
		fs:SetText(text)
		fs:Show()
		return fs:GetStringHeight()
	end
	return function (patches, width)
		used = 0
		local y = 0
		for i, p in ipairs(patches) do
			if i > 1 then y = y + 16 end
			y = y + line(GameFontNormalLarge, p.title ~= "" and p.title or p.version, 0, y, width) + 3
			y = y + line(GameFontDisableSmall, p.version .. (p.date ~= "" and ("  -  " .. p.date) or ""), 0, y, width) + 8
			for _, note in ipairs(p.notes) do
				line(GameFontNormal, "\226\128\162", 4, y, 20)
				y = y + line(GameFontHighlight, noteText(note), 18, y, width) + 5
			end
		end
		for i = used + 1, #lines do lines[i]:Hide() end
		return y
	end
end

-----------------------------------------
-- the tab

local function build(panel)
	local status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	status:SetPoint("CENTER", panel, "CENTER", 0, 20)
	status:SetWidth(560)

	local body = CreateFrame("Frame", nil, panel)
	body:SetAllPoints(panel)

	local left = J.CreateInset(body)
	left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	left:SetWidth(250)
	local list = J.CreateScrollArea(left)
	list:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -8)
	list:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -26, 6)

	local right = J.CreateInset(body)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
	right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	local page = J.CreateScrollArea(right)
	page:SetPoint("TOPLEFT", right, "TOPLEFT", 14, -12)
	page:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -30, 10)
	local writePage = createWriter(page.content)

	local rows = J.CreatePool(function ()
		local b = CreateFrame("Button", nil, list.content)
		b:SetHeight(ROW_HEIGHT)
		b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -4)
		b.title:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.title:SetJustifyH("LEFT")
		b.title:SetWordWrap(false)
		b.version = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		b.version:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -2)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(b)
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		b.sel = b:CreateTexture(nil, "BACKGROUND")
		b.sel:SetAllPoints(b)
		b.sel:SetTexture(1, 0.82, 0, 0.18)
		return b
	end)

	local state = { patches = nil, generation = nil, selected = 1, loading = false }
	local render

	local function say(text)
		body:Hide()
		status:SetText(text)
		status:Show()
	end

	local function drawPage()
		local p = state.patches[state.selected]
		page:SetContentHeight(writePage({ p }, math.max(200, (page:GetWidth() or 500) - 8)) + 12)
		page:ScrollToTop()
		if p.loaded then return end
		local generation = state.generation
		J.Request("PNTP", { tostring(p.number) }, function (result)
			if not result then return end
			if tonumber(result.meta[2]) ~= generation then
				-- The patches were reloaded: start over.
				state.patches = nil
				if panel:IsVisible() then render() end
				return
			end
			local _, notes = readRows(result.rows)
			p.notes, p.loaded = notes, true
			if state.patches and state.patches[state.selected] == p then drawPage() end
		end, true)
	end

	local function drawList()
		rows:Reset()
		local width = math.max(100, (list:GetWidth() or 220) - 4)
		for i, p in ipairs(state.patches) do
			local b = rows:Get()
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", list.content, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
			b:SetWidth(width)
			b.title:SetText(p.title ~= "" and p.title or p.version)
			b.version:SetText(p.version .. (p.date ~= "" and ("  -  " .. p.date) or ""))
			J.SetShown(b.sel, i == state.selected)
			b:SetScript("OnClick", function ()
				state.selected = i
				drawList()
				drawPage()
			end)
		end
		list:SetContentHeight(#state.patches * ROW_HEIGHT + 4)
	end

	render = function ()
		if not J.serverReady then
			say(J.noServer and "The journal's server part isn't answering." or "Loading...")
			return
		end
		if state.patches then
			if #state.patches == 0 then
				say("There are no patch notes yet.")
				return
			end
			status:Hide()
			body:Show()
			drawList()
			drawPage()
			return
		end
		say("Loading...")
		if state.loading then return end
		state.loading = true
		J.Request("PNTL", nil, function (result)
			state.loading = false
			if not result then
				say("The patch notes couldn't be loaded. Try again in a moment.")
				return
			end
			state.patches = readRows(result.rows)
			state.generation = tonumber(result.meta[2])
			state.selected = 1
			render()
		end, true)
	end

	-- A new patch can arrive while the tab is closed: ask again each time it opens.
	panel.Render = function ()
		state.patches = nil
		render()
	end
	J.On("READY", function () if panel:IsVisible() then panel.Render() end end)
end

Journal.TofuTab("patches", {
	enabled = true,
	icon = "Interface\\Icons\\INV_Misc_Note_01",
	build = build,
	onShow = function (p) if p.Render then p.Render() end end,
})

-----------------------------------------
-- the pop-up

local popup

local function createPopup()
	local f = CreateFrame("Frame", "JournalPatchNotesFrame", UIParent)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:SetSize(POPUP_WIDTH, POPUP_MIN)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:Hide()
	local _, top = J.DressWindow(f, { closeName = "JournalPatchNotesFrameCloseButton" })
	f:SetTitleText("Patch Notes")
	table.insert(UISpecialFrames, "JournalPatchNotesFrame")
	f.top = -top + 10

	f.scroll = J.CreateScrollArea(f)
	f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 26, -f.top)
	f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -44, 54)
	f.write = createWriter(f.scroll.content)

	local ok = J.CreateButton(f, "Got It", 110, 24)
	ok:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 20)
	ok:SetScript("OnClick", function () f:Hide() end)
	local all = J.CreateButton(f, "All Patch Notes", 130, 24)
	all:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 20)
	all:SetScript("OnClick", function ()
		f:Hide()
		Journal.OpenTab("patches")
	end)
	return f
end

local function clientId()
	local id = _G.TOFU_CLIENT_ID
	return type(id) == "string" and id:match("^%x+$") or nil
end

local function showPopup(patches)
	popup = popup or createPopup()
	local width = POPUP_WIDTH - 26 - 44 - 8
	local height = popup.write(patches, width)
	popup:SetHeight(math.max(POPUP_MIN, math.min(POPUP_MAX, height + popup.top + 66)))
	popup:Show()
	popup.scroll:SetContentHeight(height + 4)
	popup.scroll:ScrollToTop()
	-- Shown: this client is not told again. The first patch is the newest.
	J.Request("PNTS", { tostring(patches[1].number), clientId() })
end

local waiting
local combat = CreateFrame("Frame")
combat:RegisterEvent("PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function ()
	if not waiting then return end
	local patches = waiting
	waiting = nil
	showPopup(patches)
end)

local asked = false
J.On("READY", function ()
	if asked then return end
	asked = true
	J.After(2, function ()
		J.Request("PNTN", { clientId() }, function (result)
			if not result then return end
			local patches = readRows(result.rows)
			if #patches == 0 then return end
			if InCombatLockdown() then waiting = patches else showPopup(patches) end
		end, true)
	end)
end)
