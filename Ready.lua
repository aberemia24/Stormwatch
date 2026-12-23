-- Ready alerts: a glow on the buttons of a spell while it is off cooldown in
-- combat, and a sound when it comes back. One entry per spell (or group of
-- spells that share a cooldown) in ALERTS; each keeps its own state and settings.
local _, ns = ...

-- No aura says "Stormstrike is ready", so these glows can't be game-driven:
-- they are our own plain frames on the buttons (same art and style as the
-- Lightning Bolt glow), shown and hidden from the cooldown flags that
-- C_Spell.GetSpellCooldown keeps readable in combat (isActive, isOnGCD).
-- Start time and duration are secret, so there are no cooldown numbers.
-- They do not depend on the 5-stack sound or the Lightning Bolt glow settings.
--
-- Settings, by the names of their keys: glowKey, gcdKey (ignore the global
-- cooldown), soundKey, soundNameKey and, for a tracker icon, trackKey.
-- State of each entry:
--   state   "ready", "cd" or nil (unknown)
--   known   the spell ID to read, false when not known, nil when not looked up yet
--   glows   button -> our glow frame (kept apart from ns.glowHosts)
--   failed  button -> style that failed, so it is not retried every scan
--   valid   the glows match the bars (false from a bar change to the next scan)
local ALERTS = {
	{
		key = "stormstrike",
		name = "Stormstrike",
		ids = { ns.SS_ID },
		glowKey = "ssAlert",
		gcdKey = "ssIgnoreGCD",
		soundKey = "ssSound",
		soundNameKey = "ssSoundName",
		trackKey = "ssTrackGlow",
	},
	{
		-- Earth, Flame and Frost Shock share one cooldown, so one of them is
		-- read for all. In the probe data of 2026-12-23 (40 fights) all known
		-- shocks always gave the same flags.
		key = "shocks",
		name = "Shock",
		ids = { 8042, 8050, 8056 },
		glowKey = "shockAlert",
		gcdKey = "shockIgnoreGCD",
		soundKey = "shockSound",
		soundNameKey = "shockSoundName",
	},
}
for _, a in ipairs(ALERTS) do
	a.glows, a.failed, a.names = {}, {}, {}
	a.lastSound, a.count, a.valid = 0, 0, false
end
ns.READY = ALERTS
ns.ssGlows = ALERTS[1].glows
ns.ssTrackGlow = nil -- the same glow on the tracker's Stormstrike icon (built by BuildTracker)
local inCombat = false

-- The localized names, which match every rank on the bars
local function Name(a, i)
	a.names[i] = a.names[i] or (C_Spell and ns.Get(C_Spell.GetSpellName, a.ids[i]))
	return a.names[i]
end

local function ButtonHolds(a, btn)
	for i in ipairs(a.ids) do
		local name = Name(a, i)
		if name and ns.Get(ns.ButtonHolds, btn, name) then
			return true
		end
	end
	return false
end

local function TrackGlow(a)
	return a.trackKey and ns.ssTrackGlow
end

-- Does anything use this alert's state?
local function Wanted(a, db)
	return db and (db[a.glowKey] or db[a.soundKey] or TrackGlow(a))
end

-- The duration API can exclude the GCD even between cooldown events.
-- Pass a secret result straight to the client's alpha conversion.
local function ButtonOpacity(a)
	local duration = ns.Get(C_Spell.GetSpellCooldownDuration, a.known, true)
	if duration then
		local zero = duration:IsZero()
		if ns.Secret(zero) then
			return C_CurveUtil.EvaluateColorValueFromBoolean(zero, 1, 0)
		elseif type(zero) == "boolean" then
			return zero and 1 or 0
		end
	end
end

-- Glows show exactly while the spell is ready in combat (and in the preview)
local function UpdateGlows(a)
	local db = ns.db
	local preview = not inCombat and ns.previewing
	local ready = inCombat and a.state == "ready"
	local direct = db and db[a.glowKey] and db[a.gcdKey] and inCombat and a.known
	local alpha = 1
	local on = db and db[a.glowKey] and (preview or ready)
	if direct and next(a.glows) then
		local ok, value = pcall(ButtonOpacity, a)
		if ok and (ns.Secret(value) or type(value) == "number") then
			alpha, on = value, true
		end
	end
	for btn, g in pairs(a.glows) do
		local valid = a.valid or (direct and ButtonHolds(a, btn))
		g:SetAlpha(alpha)
		g:SetShown(on == true and valid == true)
	end
	-- the tracker icon does not depend on the action bars
	if TrackGlow(a) then
		ns.ssTrackGlow:SetShown((db and db[a.trackKey] and (preview or ready)) == true)
	end
end

function ns.UpdateSSGlows()
	for _, a in ipairs(ALERTS) do
		ns.Run(a.key, UpdateGlows, a)
	end
end

-- After a bar change, only light buttons we can verify until the next scan.
function ns.InvalidateSSGlows()
	for _, a in ipairs(ALERTS) do
		if a.valid then
			a.valid = false
			ns.Run(a.key, UpdateGlows, a)
		end
	end
end

local function BuildGlow(btn, style, w, h, level)
	if not w then
		w, h = ns.ButtonSize(btn)
	end
	local g = CreateFrame("Frame", nil, btn)
	g:SetSize(ns.GlowSize(style, w, h))
	g:SetPoint("CENTER", btn, "CENTER")
	g:SetFrameLevel(btn:GetFrameLevel() + (level or 8))
	g.style = style
	g:Hide() -- before the art: if it fails halfway, nothing is left on screen
	local art = g:CreateTexture(nil, "ARTWORK")
	art:SetAllPoints(g)
	ns.GlowArt(g, art, style, nil, g)
	return g
end

local function RefreshGlows(a)
	local db = ns.db
	local style = db.glowStyle
	local want = {}
	a.count = 0
	if db[a.glowKey] then
		for i in ipairs(a.ids) do
			for _, btn in ipairs(ns.FindSpellButtons(Name(a, i))) do
				if not want[btn] then
					want[btn] = true
					a.count = a.count + 1
				end
			end
		end
	end
	for btn, g in pairs(a.glows) do
		if not want[btn] or g.style ~= style then
			ns.Abandon(g)
			a.glows[btn] = nil
		end
	end
	for btn in pairs(want) do
		if not a.glows[btn] and a.failed[btn] ~= style then
			local ok, g = pcall(BuildGlow, btn, style)
			if ok then
				a.glows[btn] = g
				a.failed[btn] = nil
			else
				a.failed[btn] = style
				ns.Run(a.key .. " glow", error, g)
			end
		end
	end
	a.valid = true
	UpdateGlows(a)
end

-- Out of combat only (from RefreshGlows in Native.lua): glows on the buttons
-- that hold the spells
function ns.RefreshSSGlows()
	for _, a in ipairs(ALERTS) do
		ns.Run(a.key .. " glows", RefreshGlows, a)
	end
end

-- Out of combat only (from BuildTracker): the glow on the tracker's Stormstrike
-- icon. A plain frame on the icon's holder, above the game-driven slot (holder
-- level + 10, its cooldown and text a few levels higher), so the opaque icon
-- does not cover it. The holder goes with every rebuild, and so does the glow.
function ns.BuildSSTrackGlow(holder)
	ns.ssTrackGlow = nil
	local db = ns.db
	if not db.ssTrackGlow then
		return
	end
	local size = holder:GetWidth()
	ns.ssTrackGlow = BuildGlow(holder, db.glowStyle, size, size, 20)
	ns.UpdateSSGlows()
end

-- The spell ID to read, or false when none of the spells is known: the first
-- one the spellbook finds by name (its known rank). Talents such as Stormstrike
-- only answer C_SpellBook.IsSpellKnown; can't tell (no API, error, secret)
-- counts as known.
local function FindSpell(a)
	for i, id in ipairs(a.ids) do
		local name = Name(a, i)
		if name and C_Spell then
			local ok, info = pcall(C_Spell.GetSpellInfo, name)
			if ok and type(info) == "table" and not ns.Secret(info) then
				local found = info.spellID
				return (type(found) == "number" and not ns.Secret(found)) and found or id
			end
		end
	end
	local isKnown = C_SpellBook and C_SpellBook.IsSpellKnown
	if not isKnown then
		return a.ids[1]
	end
	for _, id in ipairs(a.ids) do
		local ok, v = pcall(isKnown, id)
		if not ok or ns.Secret(v) or v ~= false then
			return id
		end
	end
	return false
end

local function Known(a)
	if a.known == nil then
		a.known = FindSpell(a)
	end
	return a.known
end

-- For /swatch status
function ns.ReadyKnown(a)
	return Known(a) ~= false
end

-- "ready", "cd", or nil when the flags don't tell (only the GCD, nil, secret).
-- isOnGCD is only trustworthy inside SPELL_UPDATE_COOLDOWN (API docs), so
-- elsewhere only "ready" (isActive false) is read.
local function Read(a, trustGCD)
	if not (Known(a) and C_Spell) then
		return nil
	end
	local ok, cd = pcall(C_Spell.GetSpellCooldown, a.known)
	if not ok or ns.Secret(cd) or type(cd) ~= "table" then
		return nil
	end
	local active, gcd = cd.isActive, cd.isOnGCD
	if ns.Secret(active) or ns.Secret(gcd) then
		return nil
	end
	if active == false then
		return "ready"
	end
	if trustGCD and active == true and gcd == false then
		return "cd"
	end
	-- on cooldown, but not sure it is a real one (isOnGCD nil): unknown
	if trustGCD and active == true and gcd == nil then
		return "unknown"
	end
	return nil
end

-- Its own throttle: another alert at the same moment does not silence it
local function PlayReady(a)
	local db = ns.db
	local now = GetTime()
	if not db[a.soundKey] or now - a.lastSound < 1 then
		return
	end
	a.lastSound = now
	ns.Count(a.soundKey .. (ns.PlaySoundEntry(db[a.soundNameKey]) and "Played" or "Failed"))
end

local function Update(a, trustGCD)
	if not (inCombat and Wanted(a, ns.db)) then
		a.state = nil
	else
		local new = Read(a, trustGCD)
		if new == "unknown" then
			-- not ready any more: glow off, and no sound when it ends
			if a.state == "ready" then
				a.state = nil
			end
		elseif new then
			-- only a real cooldown ending is "ready again", not the first read
			if new == "ready" and a.state == "cd" then
				PlayReady(a)
			end
			a.state = new
		end
	end
	UpdateGlows(a)
end

-- Out of combat a cooldown's start and duration are readable. Remember when
-- a real cooldown (longer than a GCD) ends, so a fight opened with the spell,
-- whose cooldown event comes before the fight starts, begins in "cd" and
-- sounds when it ends. A failed or secret read keeps what is stored.
local function RememberCooldown(a)
	if Known(a) ~= a.cdSpell then
		a.cdEnd, a.cdSpell = nil, nil
	end
	if not (a.known and C_Spell and Wanted(a, ns.db)) then
		return
	end
	local ok, cd = pcall(C_Spell.GetSpellCooldown, a.known)
	if not ok or ns.Secret(cd) or type(cd) ~= "table" then
		return
	end
	local start, duration = cd.startTime, cd.duration
	if ns.Secret(start) or ns.Secret(duration) or type(start) ~= "number" or type(duration) ~= "number" then
		return
	end
	if duration > 1.5 then
		a.cdEnd = start + duration
	elseif duration <= 0 or not (a.cdEnd and a.cdEnd > GetTime()) then
		-- a GCD-only read (the cooldown's last moments under a GCD) keeps a
		-- stored end that is still ahead; nothing left (0) clears it
		a.cdEnd = nil
	end
	a.cdSpell = a.known
end

-- A new fight: forget the last one's state. Start in "cd" when a remembered
-- cooldown is still running (the pull itself was this spell), otherwise read
-- the flags (a first read is never "ready again")
local function StartFight(a)
	RememberCooldown(a)
	if Wanted(a, ns.db) and a.known and a.cdEnd and a.cdEnd > GetTime() + 0.2 then
		a.state = "cd"
		UpdateGlows(a)
	else
		Update(a, false)
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		if not ns.IsShaman() then
			self:SetScript("OnUpdate", nil)
			return
		end
		self:RegisterEvent("SPELL_UPDATE_COOLDOWN")
		self:RegisterEvent("PLAYER_REGEN_DISABLED")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		self:RegisterEvent("SPELLS_CHANGED")
		inCombat = InCombatLockdown()
		return
	end
	if event == "PLAYER_REGEN_DISABLED" then
		inCombat = true
	elseif event == "PLAYER_REGEN_ENABLED" then
		inCombat = false
	end
	for _, a in ipairs(ALERTS) do
		if event == "PLAYER_REGEN_DISABLED" then
			a.state, a.known = nil, nil
			ns.Run(a.key, StartFight, a)
		elseif event == "PLAYER_REGEN_ENABLED" then
			a.state = nil
			ns.Run(a.key, UpdateGlows, a)
			-- a cooldown still running now counts for the next pull
			ns.Run(a.key, RememberCooldown, a)
		elseif event == "SPELL_UPDATE_COOLDOWN" then
			if inCombat then
				ns.Run(a.key, Update, a, true)
			else
				ns.Run(a.key, RememberCooldown, a)
			end
		elseif event == "SPELLS_CHANGED" then
			a.known = nil
		end
	end
end)

-- The cooldown can end without a SPELL_UPDATE_COOLDOWN, and a fight that
-- starts on a GCD leaves the state unknown: poll for "ready" in combat
-- (isActive only, readable outside the event too; unknown -> ready is silent)
local function Poll(a)
	local db = ns.db
	if a.state ~= "ready" and Wanted(a, db) then
		ns.Run(a.key, Update, a, false)
	elseif db and db[a.glowKey] and db[a.gcdKey] then
		if a.known == nil then
			ns.Run(a.key, Update, a, false)
		else
			ns.Run(a.key, UpdateGlows, a)
		end
	end
end

frame.t = 0
frame:SetScript("OnUpdate", function(self, elapsed)
	self.t = self.t + elapsed
	if self.t < 0.1 then
		return
	end
	self.t = 0
	if inCombat then
		for _, a in ipairs(ALERTS) do
			Poll(a)
		end
	end
end)
