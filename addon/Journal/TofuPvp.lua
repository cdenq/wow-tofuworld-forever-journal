-- Tofu Worldview fork: the PvP tab (batch dec18-journal, built in wave 3 from T8's spec). Server prefix PVP (src/JournalTofuPvp.cpp).
-- Until the wave 3 build replaces this file, the tab shows "Coming soon." so the H key and the PvP micro button have a page to open (T7, Chris 2026-12-18); the "Default window" button in the title bar (TofuRedirect.lua) opens the stock PvP window.

local function build(panel)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	title:SetPoint("CENTER", panel, "CENTER", 0, 30)
	title:SetText("Coming soon.")
	local sub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	sub:SetPoint("TOP", title, "BOTTOM", 0, -12)
	sub:SetWidth(520)
	sub:SetText("This page will show your PvP record, ranks, titles, and gear. For honor, arena teams, and battleground queues, use Default window at the top left.")
end

Journal.TofuTab("pvp", { enabled = true, build = build })
