-- Stormstrike ready alert: glow on the Stormstrike buttons while it is off
-- cooldown in combat, and a sound when it comes back.
local _, ns = ...

-- No aura says "Stormstrike is ready", so this glow can't be game-driven: it
-- is our own plain frame on each Stormstrike button (same art and style as
-- the Lightning Bolt glow), shown and hidden from the cooldown flags that
-- C_Spell.GetSpellCooldown keeps readable in combat (isActive, isOnGCD).
-- Start time and duration are secret, so there are no cooldown numbers.
-- It does not depend on the 5-stack sound or the Lightning Bolt glow settings.
ns.ssGlows = {} -- button -> our glow frame (kept apart from ns.glowHosts)
ns.ssTrackGlow = nil -- the same glow on the tracker's Stormstrike icon (built by BuildTracker)
local ss = { inCombat = false, lastSound = 0 } -- state: "ready", "cd" or nil (unknown)
local ssFailed = {} -- button -> style that failed, so it is not retried every scan
local bindingsValid = false

local function StormstrikeName()
	ns.ssName = ns.ssName or (C_Spell and ns.Get(C_Spell.GetSpellName, ns.SS_ID))
	return ns.ssName
end

-- The duration API can exclude the GCD even between cooldown events.
-- Pass a secret result straight to the client's alpha conversion.
local function ButtonOpacity()
	local duration = ns.Get(C_Spell.GetSpellCooldownDuration, ss.known, true)
	if duration then
		local zero = duration:IsZero()
		if ns.Secret(zero) then
			return C_CurveUtil.EvaluateColorValueFromBoolean(zero, 1, 0)
		elseif type(zero) == "boolean" then
			return zero and 1 or 0
		end
	end
end

-- Glows show exactly while Stormstrike is ready in combat (and in the preview)
function ns.UpdateSSGlows()
	local db = ns.db
	local preview = not ss.inCombat and ns.previewing
	local ready = ss.inCombat and ss.state == "ready"
	local direct = db and db.ssAlert and db.ssIgnoreGCD and ss.inCombat and ss.known
	local alpha = 1
	local on = db and db.ssAlert and (preview or ready)
	if direct and next(ns.ssGlows) then
		local ok, value = pcall(ButtonOpacity)
		if ok and (ns.Secret(value) or type(value) == "number") then
			alpha, on = value, true
		end
	end
	for btn, g in pairs(ns.ssGlows) do
		local valid = bindingsValid or (direct and ns.Get(ns.ButtonHolds, btn, ns.ssName))
		g:SetAlpha(alpha)
		g:SetShown(on == true and valid == true)
	end
	-- the tracker icon does not depend on the action bars
	if ns.ssTrackGlow then
		ns.ssTrackGlow:SetShown((db and db.ssTrackGlow and (preview or ready)) == true)
	end
end

-- After a bar change, only light buttons we can verify until the next scan.
function ns.InvalidateSSGlows()
	if bindingsValid then
		bindingsValid = false
		ns.UpdateSSGlows()
	end
end

local function BuildSSGlow(btn, style, w, h, level)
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

-- Out of combat only (from RefreshGlows): glows on the buttons that hold Stormstrike
function ns.RefreshSSGlows()
	local db = ns.db
	local style = db.glowStyle
	local list = db.ssAlert and ns.FindSpellButtons(StormstrikeName()) or {}
	ns.ssGlowCount = #list
	local want = {}
	for _, btn in ipairs(list) do
		want[btn] = true
	end
	for btn, g in pairs(ns.ssGlows) do
		if not want[btn] or g.style ~= style then
			ns.Abandon(g)
			ns.ssGlows[btn] = nil
		end
	end
	for _, btn in ipairs(list) do
		if not ns.ssGlows[btn] and ssFailed[btn] ~= style then
			local ok, g = pcall(BuildSSGlow, btn, style)
			if ok then
				ns.ssGlows[btn] = g
				ssFailed[btn] = nil
			else
				ssFailed[btn] = style
				ns.Run("stormstrike glow", error, g)
			end
		end
	end
	bindingsValid = true
	ns.UpdateSSGlows()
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
	ns.ssTrackGlow = BuildSSGlow(holder, db.glowStyle, size, size, 20)
	ns.UpdateSSGlows()
end

-- The Stormstrike spell ID to read, or false when it is not known. Stormstrike
-- is a talent, and talents only answer C_SpellBook.IsSpellKnown (not the
-- name lookup); can't tell (no API, error, secret) counts as known.
local function StormstrikeSpell()
	local name = StormstrikeName()
	if name and C_Spell then
		local ok, info = pcall(C_Spell.GetSpellInfo, name)
		if ok and type(info) == "table" and not ns.Secret(info) then
			local id = info.spellID
			return (type(id) == "number" and not ns.Secret(id)) and id or ns.SS_ID
		end
	end
	local isKnown = C_SpellBook and C_SpellBook.IsSpellKnown
	if not isKnown then
		return ns.SS_ID
	end
	local ok, v = pcall(isKnown, ns.SS_ID)
	if not ok or ns.Secret(v) or v ~= false then
		return ns.SS_ID
	end
	return false
end

-- "ready", "cd", or nil when the flags don't tell (only the GCD, nil, secret).
-- isOnGCD is only trustworthy inside SPELL_UPDATE_COOLDOWN (API docs), so
-- elsewhere only "ready" (isActive false) is read.
local function ReadStormstrike(trustGCD)
	if ss.known == nil then
		ss.known = StormstrikeSpell()
	end
	if not (ss.known and C_Spell) then
		return nil
	end
	local ok, cd = pcall(C_Spell.GetSpellCooldown, ss.known)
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

-- Its own throttle: a 5-stack sound at the same moment does not silence it
local function PlayStormstrikeSound()
	local db = ns.db
	local now = GetTime()
	if not db.ssSound or now - ss.lastSound < 1 then
		return
	end
	ss.lastSound = now
	ns.Count(ns.PlaySoundEntry(db.ssSoundName) and "ssSoundPlayed" or "ssSoundFailed")
end

local function UpdateStormstrike(trustGCD)
	local db = ns.db
	if not (ss.inCombat and db and (db.ssAlert or db.ssSound or ns.ssTrackGlow)) then
		ss.state = nil
	else
		local new = ReadStormstrike(trustGCD)
		if new == "unknown" then
			-- not ready any more: glow off, and no sound when it ends
			if ss.state == "ready" then
				ss.state = nil
			end
		elseif new then
			-- only a real cooldown ending is "ready again", not the first read
			if new == "ready" and ss.state == "cd" then
				PlayStormstrikeSound()
			end
			ss.state = new
		end
	end
	ns.UpdateSSGlows()
end

-- Out of combat a cooldown's start and duration are readable. Remember when
-- a real Stormstrike cooldown (longer than a GCD) ends, so a fight opened
-- with Stormstrike, whose cooldown event comes before the fight starts, begins
-- in "cd" and sounds when it ends. A failed or secret read keeps what is stored.
local function RememberCooldown()
	if ss.known == nil then
		ss.known = StormstrikeSpell()
	end
	if ss.known ~= ss.cdSpell then
		ss.cdEnd, ss.cdSpell = nil, nil
	end
	local db = ns.db
	if not (ss.known and C_Spell and db and (db.ssAlert or db.ssSound or ns.ssTrackGlow)) then
		return
	end
	local ok, cd = pcall(C_Spell.GetSpellCooldown, ss.known)
	if not ok or ns.Secret(cd) or type(cd) ~= "table" then
		return
	end
	local start, duration = cd.startTime, cd.duration
	if ns.Secret(start) or ns.Secret(duration) or type(start) ~= "number" or type(duration) ~= "number" then
		return
	end
	if duration > 1.5 then
		ss.cdEnd = start + duration
	elseif duration <= 0 or not (ss.cdEnd and ss.cdEnd > GetTime()) then
		-- a GCD-only read (the cooldown's last moments under a GCD) keeps a
		-- stored end that is still ahead; nothing left (0) clears it
		ss.cdEnd = nil
	end
	ss.cdSpell = ss.known
end

-- A new fight: start in "cd" when a remembered cooldown is still running,
-- otherwise read the flags (a first read is never "ready again")
local function StartFight()
	RememberCooldown()
	local db = ns.db
	local on = db and (db.ssAlert or db.ssSound or ns.ssTrackGlow)
	if on and ss.known and ss.cdEnd and ss.cdEnd > GetTime() + 0.2 then
		ss.state = "cd"
		ns.UpdateSSGlows()
	else
		UpdateStormstrike(false)
	end
end

local ssFrame = CreateFrame("Frame")
ssFrame:RegisterEvent("PLAYER_LOGIN")
ssFrame:SetScript("OnEvent", function(self, event)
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
		ss.inCombat = InCombatLockdown()
		return
	end
	if event == "PLAYER_REGEN_DISABLED" then
		-- a new fight: forget the last one's state, read it fresh (or start
		-- in "cd" when the pull itself was Stormstrike)
		ss.inCombat, ss.state = true, nil
		ss.known = nil
		ns.Run("stormstrike", StartFight)
	elseif event == "PLAYER_REGEN_ENABLED" then
		ss.inCombat, ss.state = false, nil
		ns.Run("stormstrike", ns.UpdateSSGlows)
		-- a cooldown still running now counts for the next pull
		ns.Run("stormstrike", RememberCooldown)
	elseif event == "SPELL_UPDATE_COOLDOWN" then
		if ss.inCombat then
			ns.Run("stormstrike", UpdateStormstrike, true)
		else
			ns.Run("stormstrike", RememberCooldown)
		end
	elseif event == "SPELLS_CHANGED" then
		ss.known = nil
	end
end)

-- The cooldown can end without a SPELL_UPDATE_COOLDOWN, and a fight that
-- starts on a GCD leaves the state unknown: poll for "ready" in combat
-- (isActive only, readable outside the event too; unknown -> ready is silent)
ssFrame.t = 0
ssFrame:SetScript("OnUpdate", function(self, elapsed)
	self.t = self.t + elapsed
	if self.t < 0.1 then
		return
	end
	self.t = 0
	local db = ns.db
	if ss.inCombat and ss.state ~= "ready" and db and (db.ssAlert or db.ssSound or ns.ssTrackGlow) then
		ns.Run("stormstrike", UpdateStormstrike, false)
	elseif ss.inCombat and db and db.ssAlert and db.ssIgnoreGCD then
		if ss.known == nil then
			ns.Run("stormstrike", UpdateStormstrike, false)
		else
			ns.Run("stormstrike buttons", ns.UpdateSSGlows)
		end
	end
end)
