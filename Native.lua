-- Game-driven display: the client's aura container fills and shows our bars
-- from the real Maelstrom Weapon buff, also in combat when addons can't read it.
--
-- Rules learned from Blizzard_AuraContainer (Forever build 71139) and from
-- MaelstromBar, which ships the same technique:
--   * containers and slots can only be created out of combat;
--   * every widget the game drives must be created inside the slot's
--     initializeFrame and be a descendant of that slot frame;
--   * several slots with the same filter all receive the same aura;
--   * SetApplicationBar(bar, {minApplications = lo, maxApplications = hi}):
--     bar range lo..hi, value = stacks, bar shown only from lo stacks on.
--   * once built, a slot frame and its children are off limits to us while the
--     game hides aura data (combat, PvP matches, encounters): any call on them,
--     even IsShown() or anchoring to them, raises "Attempt to access forbidden
--     object". To react to a missing aura, anchor to a container with a group.
local _, ns = ...

local STAGES = { 1028136, 1028137, 1028138, 1028139, 450927 } -- retail maelstrom_weapon_1..4, full
local WHITE = "Interface\\Buttons\\WHITE8X8"
local RING = "Interface\\Buttons\\UI-ActionButton-Border"
local CC_ART = 449486 -- retail Clearcasting side overlay
ns.STAGES = STAGES -- shared with the settings preview

ns.glowHosts = {}

-- Every game-driven container we made, so we can ask for full refreshes
ns.liveContainers = setmetatable({}, { __mode = "k" })

-- In game the containers did show the right state after a full refresh
-- (/reload) but missed stack changes in combat. A full refresh is cheap
-- (it only marks the container dirty; the game redoes it next frame), so we
-- request one on every aura change of that unit.
function ns.RefreshContainers(unit)
	for c, u in pairs(ns.liveContainers) do
		if u == unit and c:IsVisible() then
			local ok, err = pcall(c.UpdateAllAuras, c)
			if not ok then
				ns.Run("refresh", error, err) -- reported once; the other containers still refresh
			end
		end
	end
end

function ns.TrackContainer(c, unit)
	ns.liveContainers[c] = unit
	return c
end

-- Retire a host we replace: hide it and stop refreshing the containers under it
-- (frames are never freed in WoW, so the table would only grow otherwise)
function ns.Abandon(host)
	if not host then
		return
	end
	host:Hide()
	ns.ForgetAnimations(host)
	for c in pairs(ns.liveContainers) do
		local p = c
		for _ = 1, 4 do
			p = p and p:GetParent()
			if p == host then
				ns.liveContainers[c] = nil
				break
			end
		end
	end
end

-- Saved positions are stored in screen units, so changing a frame's scale
-- does not move it: offsets are multiplied by the scale on save, divided on load
function ns.PlaceScaled(frame, p, scale)
	scale = (scale and scale > 0) and scale or 1
	frame:ClearAllPoints()
	frame:SetPoint(p[1], p[2] or "UIParent", p[3], (p[4] or 0) / scale, (p[5] or 0) / scale)
end

function ns.SavedPoint(frame)
	local a, _, ra, x, y = frame:GetPoint()
	local s = frame:GetScale() or 1
	return { a, "UIParent", ra, (x or 0) * s, (y or 0) * s }
end

-- initializeFrame runs inside the game's securecallfunction, which swallows
-- errors; keep them so /swatch status can show which slot failed
ns.initErrors = {}
local initReported = {}
function ns.SafeInit(key, init)
	local function OnError(err)
		if not initReported[key] then
			initReported[key] = true
			ns.ReportError(err)
		end
		return err
	end
	return function(f)
		local ok, err = xpcall(init, OnError, f)
		if ok then
			ns.initErrors[key] = nil
		else
			ns.initErrors[key] = tostring(err):gsub("\n.*", "")
			ns.lastError = "slot " .. key .. ": " .. ns.initErrors[key]
		end
	end
end

local function NewContainer(parent)
	local c = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
	c:SetUnit("player")
	return ns.TrackContainer(c, "player")
end

-- One slot; init(frame) builds its game-driven widgets
local function AddSlot(container, key, ids, init)
	local frame = container:AddAuraSlot(key, "HELPFUL", {
		candidateFilters = { includeSpellIDs = ids },
		initializeFrame = ns.SafeInit(key, function(f)
			pcall(f.SetMouseClickEnabled, f, false)
			pcall(f.EnableMouseMotion, f, false)
			init(f)
		end),
	})
	if not frame then
		error("aura slot '" .. key .. "' unavailable")
	end
	return frame
end

local function NewBar(parent, texture)
	local s = CreateFrame("StatusBar", nil, parent)
	s:SetStatusBarTexture(texture)
	return s
end

-- A bar used only as an on/off switch: the game shows it when stacks >= min.
-- With min = max its fill has no range and draws empty, so the visible art
-- is a plain child texture (b.art), which simply follows the bar's visibility.
function ns.GateBar(parent, texture)
	local s = CreateFrame("StatusBar", nil, parent)
	s:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	s:SetStatusBarColor(0, 0, 0, 0)
	s.art = s:CreateTexture(nil, "ARTWORK")
	s.art:SetAllPoints(s)
	if texture then
		s.art:SetTexture(texture)
	end
	return s
end
local GateBar = ns.GateBar

-- Parent for widgets that should only show from n stacks ("Show the overlay
-- from"): a gate the game shows from n stacks on. n <= 1 needs no gate.
local function ShownFrom(f, n)
	if not n or n <= 1 then
		return f
	end
	local g = GateBar(f)
	g:SetAllPoints(f)
	f:SetApplicationBar(g, { minApplications = n, maxApplications = ns.MAX })
	return g
end

-- One formatter rule per format: formats[i] is used from i - 1 on
local function CountRules(formats)
	local down = Enum.NumericRuleFormatRounding.Down
	local rules = {}
	for i, format in ipairs(formats) do
		rules[i] = {
			threshold = i - 1,
			min = 0,
			step = 1,
			rounding = down,
			format = format,
			components = { { div = 1, step = 1, rounding = down } },
		}
	end
	return rules
end

local function NewFormatter()
	if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter and Enum and Enum.NumericRuleFormatRounding) then
		return nil
	end
	local ok, f = pcall(C_StringUtil.CreateNumericRuleFormatter)
	if ok and f then
		return f
	end
end

-- Whole-number stack text, also for 1 stack (the default formatter hides 1)
local function CountFormatter()
	local f = NewFormatter()
	if f then
		pcall(f.SetBreakpoints, f, CountRules({ "%d" }))
	end
	return f
end

-- The shield number's formatter: 1 orange, 2 yellow, 3+ white (seen working in
-- game, 2026-12-09). SetBreakpoints returns nothing, so only an error tells it
-- refused the color codes; then the plain rules, in one color.
-- Returns the formatter and whether it took the colors; nil without one.
local SHIELD_FORMATS = { "%d", "|cffff7300%d|r", "|cffffd11a%d|r", "|cffffffff%d|r" }
local function CreateShieldFormatter()
	local f = NewFormatter()
	if not f then
		return nil
	end
	local colored = pcall(f.SetBreakpoints, f, CountRules(SHIELD_FORMATS))
	if colored or pcall(f.SetBreakpoints, f, CountRules({ "%d" })) then
		return f, colored
	end
end

-- The settings and live slot use the same validated rules for this session.
local shieldFormatter, shieldColored
function ns.ShieldFormatter()
	if shieldFormatter == nil then
		shieldFormatter, shieldColored = CreateShieldFormatter()
		shieldFormatter = shieldFormatter or false
	end
	return shieldFormatter or nil, shieldColored
end

function ns.HasCountFormatter()
	local formatter, colored = ns.ShieldFormatter()
	return formatter ~= nil, colored
end

-- Play an ns.SOUNDS entry by key (a file of ours or a game sound kit) on the
-- Master channel. Unknown keys fall back to the first entry. true = played.
function ns.PlaySoundEntry(key)
	local snd = ns.SOUND[key] or ns.SOUNDS[1]
	local ok, willPlay
	if snd.file then
		ok, willPlay = pcall(PlaySoundFile, snd.file, "Master")
	else
		ok, willPlay = pcall(PlaySound, snd.kit, "Master")
	end
	return ok and willPlay ~= false
end

-- 5-stack sound. Two triggers, whichever fires first (at most once per 2 s):
-- the game showing our "5 stacks" bar (OnShow), and Lightning Bolt turning
-- free and instant (polled in combat, only when the game lets us read it).
-- Its throttle is its own: the Stormstrike sound below does not share it.
local lastAlert = 0
local function PlayAlert(force, source)
	local db = ns.db
	local now = GetTime()
	ns.Count("alertCalls_" .. (source or "other"))
	if not force and (now - lastAlert < 2 or now < (ns.soundQuietUntil or 0)) then
		return
	end
	lastAlert = now
	if db and db.sound then
		local played = ns.PlaySoundEntry(db.alertSound)
		ns.Count(played and "alertPlayed" or "alertPlayFailed")
		if played and InCombatLockdown() then
			ns.Count("alertPlayedInCombat")
		end
	end
end

-- true = Lightning Bolt is free and instant (5 stacks), false = not, nil = can't tell
local function BoltAtMax()
	-- set here too: FindBoltButtons (which also sets it) only runs with the glow on
	ns.boltName = ns.boltName or (C_Spell and ns.Get(C_Spell.GetSpellName, ns.BOLT_ID))
	local name = ns.boltName
	if not (name and C_Spell) then
		return nil
	end
	local info = ns.Get(C_Spell.GetSpellInfo, name)
	-- the rank you hold (by name), not rank 1: Forever has spell ranks
	local isOv = C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed
	if isOv then
		local id = type(info) == "table" and not ns.Secret(info.spellID) and info.spellID or ns.BOLT_ID
		if ns.Get(isOv, id) == true then
			return true
		end
	end
	if type(info) ~= "table" or ns.Secret(info.castTime) or type(info.castTime) ~= "number" then
		return nil
	end
	if info.castTime ~= 0 then
		return false
	end
	local costs = ns.Get(C_Spell.GetSpellPowerCost, name)
	if type(costs) ~= "table" then
		return nil
	end
	for _, c in ipairs(costs) do
		if type(c) ~= "table" or ns.Secret(c.cost) then
			return nil
		end
		if type(c.cost) == "number" and c.cost > 0 then
			return false
		end
	end
	return true
end

-- Bars handed to the aura container must carry NO scripts: the game shows and
-- hides them with a secret value, and StatusBar:SetShown refuses secrets on a
-- frame with script handlers (the bar then never appears). So animations that
-- must restart on show are kept alive from here, outside the secret frames.
-- owner: the host the group goes away with (ns.Abandon); without one the
-- group's parent chain is walked instead
local keepAlive = {}
local keepOwner = {}
function ns.KeepPlaying(group, owner)
	keepAlive[#keepAlive + 1] = group
	keepOwner[group] = owner
end

-- Drop the kept-alive groups that live under a retired host (ns.Abandon),
-- so the list does not grow with every rebuild
function ns.ForgetAnimations(host)
	for i = #keepAlive, 1, -1 do
		local g = keepAlive[i]
		local ok, p = pcall(g.GetParent, g)
		if keepOwner[g] then
			ok, p = true, keepOwner[g]
		end
		for _ = 1, 8 do
			if not ok or p == nil or p == host then
				break
			end
			ok, p = pcall(p.GetParent, p)
		end
		if ok and p == host then
			table.remove(keepAlive, i)
			keepOwner[g] = nil
		end
	end
end
local keeper = CreateFrame("Frame")
keeper.t = 0
keeper:SetScript("OnUpdate", function(self, elapsed)
	self.t = self.t + elapsed
	if self.t < 0.25 then
		return
	end
	self.t = 0
	for _, g in ipairs(keepAlive) do
		local ok, playing = pcall(g.IsPlaying, g)
		if ok and playing == false then
			pcall(g.Play, g)
		end
	end
end)

-- A plain child frame whose OnShow runs when the game shows the bar above it.
-- In game (build 71139) SetScript here is blocked ("blocked by secret
-- aspects", counter onShownFailed), so in practice the poll below plays the
-- sound. Kept because it is harmless and the counters show if that changes.
local function OnShownChild(bar, fn)
	local ok, err = pcall(function()
		local c = CreateFrame("Frame", nil, bar)
		c:SetScript("OnHide", function(self)
			self.parentHid = not UIParent:IsShown()
		end)
		c:SetScript("OnShow", function(self)
			local real = not self.parentHid
			self.parentHid = nil
			ns.Count(real and "onShowReal" or "onShowAltZ")
			fn(real)
		end)
	end)
	ns.Count(ok and "onShownAttached" or "onShownFailed")
	if not ok then
		ns.ProbeNote("onShownError", tostring(err))
	end
end

local wasMax = false
local poll = CreateFrame("Frame")
poll.t = 0
poll:SetScript("OnUpdate", function(self, elapsed)
	self.t = self.t + elapsed
	if self.t < 0.1 then
		return
	end
	self.t = 0
	-- the poll only feeds the sound: skip it when the sound is off
	if not (ns.active and InCombatLockdown() and ns.db and ns.db.sound) then
		wasMax = false
		return
	end
	local ok, atMax = pcall(BoltAtMax)
	if not ok or atMax == nil then
		return
	end
	if atMax and not wasMax then
		PlayAlert(false, "poll")
	end
	wasMax = atMax
end)

--------------------------------------------------
-- OVERLAY
--------------------------------------------------
-- Stage j (1-4) is shown at exactly j stacks. Its bar (range j-1..j) is full
-- from j stacks on; its slot frame is a clip window whose left edge rides a
-- hidden "driver" bar (range 0..j+1, j+1 frames wide, right-aligned), whose
-- fill edge sits at frame left at j stacks and at frame right from j+1 on.
-- So the window closes the moment the next stage takes over, and stage
-- textures never stack up. The driver never reads the count; the game moves it.
local function MakeHost()
	local db = ns.db
	local host = CreateFrame("Frame", nil, UIParent)
	host:SetSize(db.width, db.height)
	host:SetScale(db.scale)
	host:SetFrameStrata("MEDIUM")
	host:SetClampedToScreen(true)
	ns.PlaceScaled(host, db.point, db.scale)
	-- our own (not game-driven) art for /swatch test and move mode
	host.preview = host:CreateTexture(nil, "ARTWORK")
	host.preview:SetAllPoints()
	host.preview:SetTexture(STAGES[ns.MAX])
	host.preview:Hide()
	return host
end

function ns.BuildOverlay()
	local db = ns.db
	ns.Abandon(ns.overlayHost) -- an old layer is abandoned, not reused
	ns.overlayHost, ns.overlayBuilt, ns.nativeError = nil, false, nil
	if not db.overlay then
		return
	end
	local host = MakeHost()
	ns.overlayHost = host
	local W, H = db.width, db.height
	local ok, err = pcall(function()
		local container = NewContainer(host)
		container:SetAllPoints(host)
		local ids = ns.MW_IDS
		local level = host:GetFrameLevel()

		AddSlot(container, "full", ids, function(f)
			f:ClearAllPoints()
			f:SetAllPoints(host)
			f:SetFrameLevel(level + ns.MAX)
			local b = NewBar(f, STAGES[ns.MAX])
			b:SetAllPoints(f)
			f:SetApplicationBar(b, { minApplications = ns.MAX - 1, maxApplications = ns.MAX })
		end)

		-- shown only at 5 stacks: pulse and the 5-stack sound hang off its OnShow
		AddSlot(container, "max", ids, function(f)
			f:ClearAllPoints()
			f:SetAllPoints(host)
			f:SetFrameLevel(level + ns.MAX + 1)
			local b = GateBar(f, STAGES[ns.MAX])
			b:SetAllPoints(f)
			b.art:SetBlendMode("ADD")
			local pulse = b:CreateAnimationGroup()
			pulse:SetLooping("BOUNCE")
			local a = pulse:CreateAnimation("Alpha")
			a:SetFromAlpha(0)
			a:SetToAlpha(0.6)
			a:SetDuration(0.52)
			a:SetSmoothing("IN_OUT")
			if db.pulse then
				pulse:Play()
				ns.KeepPlaying(pulse, host)
			else
				b:SetAlpha(0)
			end
			f:SetApplicationBar(b, { minApplications = ns.MAX, maxApplications = ns.MAX })
			-- 5-stack sound; Alt+Z (UIParent hidden and shown) is not a real 5th stack
			OnShownChild(b, function(real)
				if real then
					PlayAlert(false, "onShow")
				end
			end)
		end)

		if db.showCount then
			AddSlot(container, "count", ids, function(f)
				f:ClearAllPoints()
				f:SetAllPoints(host)
				f:SetFrameLevel(level + ns.MAX + 2)
				local fs = ShownFrom(f, db.showFrom):CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
				fs:SetPoint("CENTER", host, "CENTER", 0, -4)
				fs:SetTextColor(0.75, 0.9, 1)
				f:SetApplicationCount(fs, { formatter = CountFormatter() })
			end)
		end

		if db.durationBar then
			AddSlot(container, "duration", ids, function(f)
				f:ClearAllPoints()
				f:SetSize(W * 0.5, 5)
				f:SetPoint("TOP", host, "BOTTOM", 0, -2)
				local gate = ShownFrom(f, db.showFrom)
				local bg = gate:CreateTexture(nil, "BACKGROUND")
				bg:SetAllPoints(f)
				bg:SetColorTexture(0, 0, 0, 0.5)
				local b = NewBar(gate, WHITE)
				b:SetAllPoints(f)
				b:SetStatusBarColor(0.25, 0.65, 1, 0.9)
				f:SetDurationBar(b)
			end)
		end

		-- Stages last and one by one: the clip windows are our own construction,
		-- so a failure here must not take the proven slots above down with it.
		for j = math.max(1, db.showFrom), ns.MAX - 1 do
			ns.Run("stage" .. j, function()
				local driverTex
				AddSlot(container, "drv" .. j, ids, function(f)
					f:ClearAllPoints()
					f:SetSize((j + 1) * W, H)
					f:SetPoint("TOPRIGHT", host, "TOPRIGHT")
					local d = NewBar(f, WHITE)
					d:SetAllPoints(f)
					d:SetStatusBarColor(0, 0, 0, 0)
					driverTex = d:GetStatusBarTexture()
					driverTex:SetAlpha(0)
					f:SetApplicationBar(d, { minApplications = 0, maxApplications = j + 1 })
				end)
				AddSlot(container, "stage" .. j, ids, function(f)
					f:ClearAllPoints()
					f:SetClipsChildren(true)
					f:SetPoint("TOPLEFT", driverTex, "TOPRIGHT")
					f:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT")
					f:SetFrameLevel(level + j)
					local b = NewBar(f, STAGES[j])
					b:SetAllPoints(host)
					f:SetApplicationBar(b, { minApplications = j - 1, maxApplications = j })
				end)
			end)
		end
	end)
	if ok then
		ns.overlayBuilt = true
	else
		ns.nativeError = tostring(err):gsub("\n.*", "")
		ns.Print("|cffff6060could not build the game-driven overlay:|r " .. ns.nativeError)
	end
end

--------------------------------------------------
-- LIGHTNING BOLT GLOW
--------------------------------------------------
-- Size of the glow around a w x h button for a glow style
local function GlowSize(style, w, h)
	local k = (style == "ring") and 1.8 or 1.4
	return w * k, h * k
end

-- The glow art for a style. art is parent's texture to tint (a GateBar's
-- art); the proc animation is a child of parent covering anchor (default parent).
-- No scripts: parent may be a bar the game shows and hides.
local function GlowArt(parent, art, style, anchor, owner)
	art:SetTexture(RING)
	art:SetBlendMode("ADD")
	if style == "ring" then
		art:SetVertexColor(1, 0.85, 0.3, 1)
		return
	end
	-- a static ring under the animation, so the button still glows
	-- if the client stops the animation while the game hides the bar
	art:SetVertexColor(1, 0.85, 0.3, 0.6)
	local alert = CreateFrame("Frame", nil, parent, "ActionButtonSpellAlertTemplate")
	alert:SetAllPoints(anchor or parent)
	alert:Show()
	if alert.ProcStartFlipbook then
		alert.ProcStartFlipbook:SetAlpha(0)
	end
	if alert.ProcLoopFlipbook then
		alert.ProcLoopFlipbook:SetAlpha(1)
	end
	if alert.ProcLoop then
		alert.ProcLoop:Play()
		ns.KeepPlaying(alert.ProcLoop, owner)
	end
end

-- One small container per button; its bar (min = max = 5) is shown by the
-- game only at 5 stacks, and the glow lives inside it.
local function BuildGlowSlot(host, btn, style, w, h)
	local container = NewContainer(host)
	container:SetAllPoints(host)
	AddSlot(container, "glow", ns.MW_IDS, function(f)
		f:ClearAllPoints()
		f:SetSize(GlowSize(style, w, h))
		f:SetPoint("CENTER", btn, "CENTER")
		f:SetFrameLevel(host:GetFrameLevel() + 1)
		local b = GateBar(f, RING)
		b:SetAllPoints(f)
		GlowArt(b, b.art, style, f, host)
		f:SetApplicationBar(b, { minApplications = ns.MAX, maxApplications = ns.MAX })
	end)
end

local function ButtonSize(btn)
	local w = btn:GetWidth()
	local h = btn:GetHeight()
	if not w or w < 10 then
		w = 36
	end
	if not h or h < 10 then
		h = 36
	end
	return w, h
end

local function BuildGlow(btn)
	local db = ns.db
	local w, h = ButtonSize(btn)
	local style = db.glowStyle
	local host = CreateFrame("Frame", nil, btn)
	host:SetAllPoints(btn)
	host:SetFrameLevel(btn:GetFrameLevel() + 8)
	host.style = style
	local ok, err = pcall(BuildGlowSlot, host, btn, style, w, h)
	if not ok then
		ns.Abandon(host)
		error(err, 0)
	end
	return host
end

-- shared with the Stormstrike glow (Stormstrike.lua)
ns.GlowArt, ns.GlowSize, ns.ButtonSize = GlowArt, GlowSize, ButtonSize

-- Out of combat only: (re)attach glows to the buttons that hold Lightning Bolt
local glowFailed = {} -- button -> style that failed, so it is not retried every scan
function ns.RefreshGlows()
	local db = ns.db
	local want = {}
	local list = db.glow and ns.FindBoltButtons() or {}
	ns.glowCount = #list
	for _, btn in ipairs(list) do
		want[btn] = true
	end
	for btn, host in pairs(ns.glowHosts) do
		if not want[btn] or host.style ~= db.glowStyle then
			ns.Abandon(host)
			ns.glowHosts[btn] = nil
		end
	end
	for _, btn in ipairs(list) do
		if not ns.glowHosts[btn] and glowFailed[btn] ~= db.glowStyle then
			local ok, host = pcall(BuildGlow, btn)
			if ok then
				ns.glowHosts[btn] = host
				glowFailed[btn] = nil
			else
				glowFailed[btn] = db.glowStyle
				ns.Run("glow", error, host)
			end
		end
	end
	if ns.RefreshSSGlows then
		ns.Run("stormstrike glows", ns.RefreshSSGlows)
	end
end

--------------------------------------------------
-- CLEARCASTING
--------------------------------------------------
-- The two side images, placed around the middle of host; returns left, right
function ns.ClearcastingArt(parent, host)
	local l = parent:CreateTexture(nil, "OVERLAY")
	l:SetTexture(CC_ART)
	l:SetSize(128, 256)
	l:SetPoint("RIGHT", host, "CENTER", -110, 0)
	local r = parent:CreateTexture(nil, "OVERLAY")
	r:SetTexture(CC_ART)
	r:SetTexCoord(1, 0, 0, 1)
	r:SetSize(128, 256)
	r:SetPoint("LEFT", host, "CENTER", 110, 0)
	return l, r
end

function ns.BuildClearcasting()
	local db = ns.db
	ns.Abandon(ns.ccHost)
	ns.ccHost, ns.ccBuilt = nil, false
	if not db.cc then
		return
	end
	local host = CreateFrame("Frame", nil, UIParent)
	host:SetSize(400, 256)
	host:SetScale(db.ccScale)
	host:SetFrameStrata("BACKGROUND")
	ns.PlaceScaled(host, db.ccPoint, db.ccScale)
	host.preview = {}
	ns.ccHost = host
	-- our own copy for /swatch test and move mode
	local pl, pr = ns.ClearcastingArt(host, host)
	pl:Hide()
	pr:Hide()
	host.preview = { pl, pr }
	local ok, err = pcall(function()
		local container = NewContainer(host)
		container:SetAllPoints(host)
		AddSlot(container, "cc", { [ns.CC_ID] = true }, function(f)
			f:ClearAllPoints()
			f:SetAllPoints(host)
			ns.ClearcastingArt(f, host)
		end)
	end)
	if ok then
		ns.ccBuilt = true
	else
		ns.Run("clearcasting", error, err)
	end
end

--------------------------------------------------
-- TEST / MOVE MODE (our own frames only)
--------------------------------------------------
local previewGlows = {}

local function PreviewGlow(btn, on)
	local g = previewGlows[btn]
	if not g then
		if not on then
			return
		end
		g = CreateFrame("Frame", nil, btn, "ActionButtonSpellAlertTemplate")
		local w, h = btn:GetSize()
		g:SetSize((w or 36) * 1.4, (h or 36) * 1.4)
		g:SetPoint("CENTER", btn, "CENTER")
		g:SetFrameLevel(btn:GetFrameLevel() + 9)
		previewGlows[btn] = g
	end
	if on then
		g:Show()
		if g.ProcStartAnim then
			g.ProcStartAnim:Play()
		end
		if g.ProcLoop then
			g.ProcLoop:Play()
		end
	else
		if g.ProcStartAnim then
			g.ProcStartAnim:Stop()
		end
		if g.ProcLoop then
			g.ProcLoop:Stop()
		end
		g:Hide()
	end
end

-- Show or hide everything that stands in for the real thing during the test
-- and move mode. Each part on its own, so a failure leaves no other one behind.
function ns.UpdateSamples()
	local on = (ns.unlocked or ns.previewing) == true
	local artUpdated = true
	if ns.overlayHost then
		artUpdated = ns.Run("overlay sample", function()
			ns.overlayHost.preview:SetShown(on)
		end)
	end
	if ns.ccHost then
		for i, t in ipairs(ns.ccHost.preview) do
			if not ns.Run("Clearcasting sample " .. i, t.SetShown, t, on) then
				artUpdated = false
			end
		end
	end
	if ns.shieldHost then
		artUpdated = ns.Run("shield number sample", ns.ShowShieldSample, on) and artUpdated
	end
	ns.Run("target icons", ns.UpdateTargetIcons)
	ns.Run("reminders", ns.UpdateReminders)
	ns.Run("visibility", ns.UpdateVisibility)
	return artUpdated
end

local function ShowPreview(on)
	ns.previewing = on or nil
	local artUpdated = ns.UpdateSamples()
	if on and not artUpdated then
		return false
	end
	if not on then
		for btn in pairs(previewGlows) do
			PreviewGlow(btn, false)
		end
	elseif not InCombatLockdown() then
		for _, btn in ipairs(ns.FindBoltButtons()) do
			PreviewGlow(btn, true)
		end
	end
	ns.UpdateSSGlows()
	return true
end

local function FinishPreview()
	ns.previewToken = nil
	ns.Run("test cleanup", ShowPreview, false)
	ns.AfterCombat("window after test", ns.ShowWindowAfterTest)
end

function ns.Preview(seconds)
	if InCombatLockdown() then
		ns.Print("test works out of combat.")
		return
	end
	ns.Run("window", ns.HideWindowForTest) -- it would cover what the test shows
	local started
	local ok = ns.Run("test start", function()
		started = ShowPreview(true)
	end)
	if not ok or not started then
		FinishPreview()
		return
	end
	-- only the latest preview's timer may end it
	local token = {}
	ns.previewToken = token
	C_Timer.After(seconds, function()
		if ns.previewToken == token then
			FinishPreview()
		end
	end)
	ns.Run("test sound", PlayAlert, true)
	ns.Print(("showing the 5-stack look for %d seconds."):format(seconds))
end

-- After a rebuild the new frames start without sample art, and the handles of
-- move mode still sit where the old frames were
function ns.ReapplyModes()
	if ns.unlocked then
		ns.UpdateSamples()
		ns.RefreshMovers()
	end
	if ns.previewing then
		ShowPreview(true)
	end
end

ns.AddMover({
	key = "overlay",
	name = "Maelstrom overlay",
	anchor = "CENTER",
	getFrame = function()
		return ns.overlayHost
	end,
	setPoint = function(p)
		ns.db.point = p
	end,
	place = function(p)
		local host = ns.overlayHost
		if host then
			ns.PlaceScaled(host, p or ns.db.point, host:GetScale())
		end
	end,
	reset = function()
		ns.db.point = ns.Copy(ns.DEFAULTS.point)
	end,
})

ns.AddMover({
	key = "clearcasting",
	name = "Clearcasting",
	anchor = "CENTER",
	getFrame = function()
		return ns.ccHost
	end,
	setPoint = function(p)
		ns.db.ccPoint = p
	end,
	place = function(p)
		local host = ns.ccHost
		if host then
			ns.PlaceScaled(host, p or ns.db.ccPoint, host:GetScale())
		end
	end,
	reset = function()
		ns.db.ccPoint = ns.Copy(ns.DEFAULTS.ccPoint)
	end,
})
