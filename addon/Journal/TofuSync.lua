-- Tofu Worldview fork: Sync, client side (claude/cj/core.md, Sync): asks the server to copy what the account has to this character (src/JournalTofuSync.cpp) and runs Auto-sync at login. The controls are core's Sync row (J.CreateSyncBar), drawn by the page.
--
--   J.Sync.State(what, function (state) end)          -- { auto, missing, held } or nil; what: "ach" (achievements). held = waiting for a later progression stage
--   J.Sync.Run(what, function (result, err) end, auto) -- { copied, held, gm }; auto: the login run, which the server skips while Auto-sync is off
--   J.Sync.SetAuto(what, on, function (on) end)       -- turns Auto-sync on or off for this character; nil when the server didn't answer
--   J.Sync.Running(what)
--
-- Fires SYNCED (what, copied) at the end of every run.

local J = Journal
local S = {}
J.Sync = S

local running = {}
local muted = 0

-- The game shows a pop-up for each achievement as it arrives; hundreds may arrive at once. The one summary line takes their place.
local function mute(on)
	if not AlertFrame then return end
	if on then
		muted = muted + 1
		if muted == 1 then AlertFrame:UnregisterEvent("ACHIEVEMENT_EARNED") end
	else
		muted = muted - 1
		if muted == 0 then AlertFrame:RegisterEvent("ACHIEVEMENT_EARNED") end
	end
end

function S.Running(what) return running[what] or false end

function S.State(what, done)
	J.Request("SYNCS", { what }, function (result)
		local m = result and result.meta
		done(m and m[3] and { auto = m[1] == "1", missing = tonumber(m[2]) or 0, held = tonumber(m[3]) or 0 } or nil)
	end)
end

function S.SetAuto(what, on, done)
	J.Request("SYNCU", { what, on and "1" or "0" }, function (result)
		if not done then return end
		if result and result.meta[1] then done(result.meta[1] == "1") else done(nil) end
	end)
end

function S.Run(what, done, auto)
	if running[what] then return end
	running[what] = true
	mute(true)
	J.Request("SYNCY", { what, auto and "auto" or "now" }, function (result, err)
		running[what] = nil
		mute(false)
		local m = result and result.meta
		local out = m and m[3] and { copied = tonumber(m[1]) or 0, held = tonumber(m[2]) or 0, gm = m[3] == "1" } or nil
		if done then done(out, err) end
		J.Fire("SYNCED", what, out and out.copied or 0)
	end)
end

local function plural(n) return J.Number(n) .. (n == 1 and " achievement" or " achievements") end

-- What a run did, as one chat line. A login run says something only when it copied something.
function S.Report(result, auto)
	if auto and not (result and result.copied > 0) then return end
	if not result then J.Print("Sync got no answer from the server. Try again in a moment.") return end
	if result.gm then J.Print("Sync gives no achievements in GM mode. Type .gm off, then Sync again.") return end
	local held = result.held > 0 and " " .. plural(result.held) .. (result.held == 1 and " waits" or " wait") .. " for a later progression stage." or ""
	if result.copied > 0 then
		J.Print("Sync copied " .. plural(result.copied) .. " from your account to this character." .. held)
	else
		J.Print("This character already has every achievement Sync can copy." .. held)
	end
end

-- Auto-sync: once after login, a while after the other login requests.
local asked = false
J.On("READY", function ()
	if asked then return end
	asked = true
	J.After(12, function () S.Run("ach", function (result) S.Report(result, true) end, true) end)
end)
