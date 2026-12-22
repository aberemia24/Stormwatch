-- Enhancement tracker strip + pre-pull reminders.
--
-- Icons: Flame Shock (target), Stormstrike debuff (target), Lightning/Water
-- Shield with charges (player), Rage of the Farseer (player).
-- Each icon has two layers:
--   * our placeholder underneath: a dimmed icon with a red edge = "not up";
--   * the game-driven slots on top (colored border, icon, duration swipe and
--     text, stack count, expiring pulse), shown by the game only while the
--     aura is up.
-- The game's icon is opaque, so it covers the placeholder exactly while the
-- aura exists: a "missing" warning that also works in combat.
-- luacheck: globals LibStub
local _, ns = ...

ns.TRACKERS = {
	{
		key = "flameShock",
		name = "Flame Shock",
		ring = "time",
		opt = "trackFlameShock",
		unit = "target",
		filter = "HARMFUL|PLAYER",
		warn = true,
		ids = { 8050, 8052, 8053, 10447, 10448, 29228 },
	},
	{
		key = "stormstrike",
		name = "Stormstrike debuff",
		opt = "trackStormstrike",
		unit = "target",
		filter = "HARMFUL|PLAYER",
		ids = { 17364 },
	},
	{
		key = "shield",
		name = "Lightning / Water Shield",
		ring = "stacks",
		opt = "trackShield",
		unit = "player",
		filter = "HELPFUL",
		warn = true,
		count = true,
		ids = { 324, 325, 905, 945, 8134, 10431, 10432, 25469, 25472, 408510, 52127 },
	},
	{
		key = "farseer",
		name = "Rage of the Farseer",
		opt = "trackFarseer",
		unit = "player",
		filter = "HELPFUL",
		cooldown = true,
		ids = { 425336 },
	},
	-- talent procs: shown only with the talent (buff IDs seen in game, build 71139)
	{
		key = "flurry",
		name = "Flurry",
		opt = "trackFlurry",
		unit = "player",
		filter = "HELPFUL",
		count = true,
		needTarget = true, -- like the target icons: only with an enemy selected
		talent = { 16256, 16281, 16282, 16283, 16284 }, -- ranks 1-5
		ids = { 16257, 16277, 16278, 16279, 16280 },
	},
	{
		key = "impStormstrike",
		name = "Improved Stormstrike",
		opt = "trackImpStormstrike",
		unit = "player",
		filter = "HELPFUL",
		needTarget = true,
		talent = { 1223031 },
		ids = { 1238931 },
	},
}

-- by key, so the order of the list above can change freely
ns.TRACKER = {}
for _, def in ipairs(ns.TRACKERS) do
	ns.TRACKER[def.key] = def
end

local IMBUES = { 8232, 8017, 8024, 8033 } -- Windfury, Rockbiter, Flametongue, Frostbrand (rank 1)
local SHIELDS = { 324, 408510 } -- Lightning Shield, Water Shield (rank 1)

-- Spell lookups are cached until the spellbook changes (SPELLS_CHANGED):
-- reminders and the tracker ask the same questions on every aura change
local knownCache, idSetCache = {}, {}
function ns.ForgetSpellCache()
	wipe(knownCache)
	wipe(idSetCache)
end

-- Is a spell (any rank) known? true/false; the name lookup only answers for known spells
local function Known(id)
	local cached = knownCache[id]
	if cached ~= nil then
		return cached
	end
	local name = C_Spell and ns.Get(C_Spell.GetSpellName, id)
	local info = name and ns.Get(C_Spell.GetSpellInfo, name)
	knownCache[id] = type(info) == "table"
	return knownCache[id]
end

-- The listed IDs plus the rank the player knows (Forever may use new IDs)
local function IdSet(list)
	if idSetCache[list] then
		return idSetCache[list]
	end
	local set = {}
	for _, id in ipairs(list) do
		set[id] = true
	end
	for _, id in ipairs(list) do
		local name = C_Spell and ns.Get(C_Spell.GetSpellName, id)
		local info = name and ns.Get(C_Spell.GetSpellInfo, name)
		if type(info) == "table" and type(info.spellID) == "number" and not ns.Secret(info.spellID) then
			set[info.spellID] = true
		end
	end
	idSetCache[list] = set
	return set
end

local function SpellIDsKey(set)
	local ids = {}
	for id in pairs(set) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	return table.concat(ids, ",")
end

local function AnyKnown(list)
	for _, id in ipairs(list) do
		if Known(id) then
			return true
		end
	end
	return false
end

-- Talents only answer C_SpellBook.IsSpellKnown (not the name lookup), one ID
-- per rank. Can't tell (no API, error, secret) counts as known: better an
-- extra icon than a missing one. Only a readable "no" for every rank hides it.
local function TalentKnown(ranks)
	local isKnown = C_SpellBook and C_SpellBook.IsSpellKnown
	for _, id in ipairs(ranks) do
		if Known(id) then
			return true
		end
		if not isKnown then
			return true
		end
		local ok, v = pcall(isKnown, id)
		if not ok or ns.Secret(v) or v == nil or v == true then
			return true
		end
	end
	return false
end

local function Available(def)
	if def.talent then
		return TalentKnown(def.talent)
	end
	return AnyKnown(def.ids)
end

local function FormatTime(s)
	if s >= 60 then
		return ("%d:%02d"):format(s / 60, s % 60)
	end
	return ("%d"):format(s + 0.5)
end

--------------------------------------------------
-- Rage of the Farseer cooldown (ours: cooldowns are hidden from addons in combat)
--------------------------------------------------
local farseer = { start = 0, duration = 0 }

-- The cooldown seen out of combat (saved), else the API's base cooldown
-- (absent from Forever's API docs), else a guess
local function FarseerBaseCooldown()
	local seen = ns.db and ns.db.farseerCD
	if type(seen) == "number" and seen > 0 then
		return seen
	end
	local id = ns.TRACKER.farseer.ids[1]
	local ms = GetSpellBaseCooldown and ns.Get(GetSpellBaseCooldown, id)
	if type(ms) == "number" and ms > 0 then
		return ms / 1000
	end
	return 180
end

-- Out of combat the real cooldown is readable: keep ours in step with it
local function SyncFarseer()
	if InCombatLockdown() or not C_Spell then
		return
	end
	local cd = ns.Get(C_Spell.GetSpellCooldown, ns.TRACKER.farseer.ids[1])
	if
		type(cd) == "table"
		and not ns.Secret(cd.startTime)
		and not ns.Secret(cd.duration)
		and type(cd.duration) == "number"
		and cd.duration > 1.5
	then
		farseer.start, farseer.duration = cd.startTime, cd.duration
		if cd.duration > 10 and ns.db then
			ns.db.farseerCD = cd.duration -- the real cooldown, for the next fight
		end
	elseif type(cd) == "table" and not ns.Secret(cd.duration) and cd.duration == 0 then
		farseer.start, farseer.duration = 0, 0
	end
end

--------------------------------------------------
-- STRIP
--------------------------------------------------
-- An icon detached from the bar: every icon in the "separate" layout, else
-- the ones with their own "Move separately" check. Every layout and move
-- path asks this.
function ns.IsFree(def)
	local db = ns.db
	return db.trackLayout == "separate" or db["trackFree_" .. def.key] == true
end
local IsFree = ns.IsFree
local movables = {} -- tracker key -> its icon, while it is off the bar

local function MakeStrip()
	local host = CreateFrame("Frame", nil, UIParent)
	host:SetFrameStrata("MEDIUM")
	host:SetClampedToScreen(true)
	return host
end

-- Put the bar at a saved point and hang it from its top left corner; returns
-- that corner. Move mode saves the compact bar's corner. The default and older
-- saves use another anchor, which has to be resolved against the full strip
-- (every icon, also the detached ones).
local function PlaceStrip(host, p)
	local size, gap = host.iconSize, 4
	local function SizeBar(count)
		local length = math.max(1, count * (size + gap) - gap)
		if host.vertical then
			host:SetSize(size, length)
		else
			host:SetSize(length, size)
		end
	end
	local savedEdge = p[1] == "TOPLEFT" and p[2] == "UIParent" and p[3] == "BOTTOMLEFT"
	SizeBar(savedEdge and host.barCount or host.iconCount)
	host:ClearAllPoints()
	host:SetPoint(p[1], p[2] or "UIParent", p[3], p[4], p[5])
	local left, top = host:GetLeft(), host:GetTop()
	if left and top then
		host:ClearAllPoints()
		host:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	end
	SizeBar(host.barCount)
	return left, top
end

local function Edge(parent, layer, r, g, b, a)
	local e = parent:CreateTexture(nil, layer)
	e:SetPoint("TOPLEFT", -2, 2)
	e:SetPoint("BOTTOMRIGHT", 2, -2)
	e:SetColorTexture(r, g, b, a)
	return e
end

-- Our layer under the game's icon
local function Placeholder(holder, def)
	local ph = CreateFrame("Frame", nil, holder)
	ph:SetAllPoints(holder)
	ph:SetFrameLevel(holder:GetFrameLevel()) -- strictly under every game-driven layer
	ph.edge = Edge(ph, "BACKGROUND", 1, 0.15, 0.15, def.warn and 0.9 or 0)
	ph.icon = ph:CreateTexture(nil, "ARTWORK")
	ph.icon:SetAllPoints()
	ph.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	ph.icon:SetTexture(C_Spell and ns.Get(C_Spell.GetSpellTexture, def.ids[1]) or 134400)
	ph.icon:SetDesaturated(true)
	ph.icon:SetAlpha(def.cooldown and 1 or 0.45)
	if def.cooldown then
		ph.shade = ph:CreateTexture(nil, "OVERLAY")
		ph.shade:SetPoint("BOTTOMLEFT")
		ph.shade:SetPoint("BOTTOMRIGHT")
		ph.shade:SetColorTexture(0, 0, 0, 0.6)
		ph.text = ph:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
		ph.text:SetPoint("CENTER")
		ph:SetScript("OnUpdate", function(self)
			local left = farseer.start + farseer.duration - GetTime()
			if left > 0 then
				self.icon:SetDesaturated(true)
				self.shade:SetHeight(math.max(1, holder:GetHeight() * left / farseer.duration))
				self.shade:Show()
				self.text:SetText(FormatTime(left))
			else
				self.icon:SetDesaturated(false)
				self.shade:Hide()
				self.text:SetText("")
			end
		end)
	end
	return ph
end

-- "Running out": the game plays these while the aura is in its refresh window
-- (pandemic: roughly the last 30% for most DoTs and buffs that carry time over)
function ns.ExpiringPulse(target)
	local g = target:CreateAnimationGroup()
	g:SetLooping("BOUNCE")
	local s = g:CreateAnimation("Scale")
	s:SetScaleFrom(1, 1)
	s:SetScaleTo(1.22, 1.22)
	s:SetDuration(0.4)
	s:SetSmoothing("IN_OUT")
	return g
end

--------------------------------------------------
-- COLORED BORDERS (game-driven, so they work in combat)
--------------------------------------------------
-- Layers, bottom to top: our red "missing" edge (placeholder), then slots the
-- game shows only while the aura is up: a dark border that hides the red one,
-- then colored borders, then the icon itself on top (it covers the middle,
-- so each layer reads as a 2 px frame).
local WHITE8 = "Interface\\Buttons\\WHITE8X8"
local YELLOW = { 1, 0.82, 0.1 }
local ORANGE = { 1, 0.45, 0 }
local DARK = { 0, 0, 0 }
local TIME_STEPS = { { 0.5, YELLOW }, { 0.25, ORANGE } } -- share of the DoT left

local function RingSlot(container, holder, def, ids, key, level, setup)
	container:AddAuraSlot(def.key .. "_" .. key, def.filter, {
		candidateFilters = { includeSpellIDs = ids },
		initializeFrame = ns.SafeInit(def.key .. "_" .. key, function(f)
			pcall(f.SetMouseClickEnabled, f, false)
			pcall(f.EnableMouseMotion, f, false)
			f:ClearAllPoints()
			f:SetAllPoints(holder)
			f:SetFrameLevel(holder:GetFrameLevel() + 3 + level)
			setup(f)
		end),
	})
end

local function RingBar(f, holder, color)
	local b = ns.GateBar(f)
	b:SetPoint("TOPLEFT", holder, "TOPLEFT", -2, 2)
	b:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 2, -2)
	b.art:SetColorTexture(color[1], color[2], color[3], 1)
	return b
end

local function BuildRings(container, holder, def, ids)
	-- dark border whenever the aura is up (covers the red "missing" edge)
	RingSlot(container, holder, def, ids, "base", 1, function(f)
		local t = f:CreateTexture(nil, "BACKGROUND")
		t:SetPoint("TOPLEFT", holder, "TOPLEFT", -2, 2)
		t:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 2, -2)
		t:SetColorTexture(0, 0, 0, 1)
	end)
	if def.ring == "stacks" then
		-- shown from N charges up; higher layers cover lower ones:
		-- 1 = orange, 2 = yellow, 3+ = dark again
		for n, color in ipairs({ ORANGE, YELLOW, DARK }) do
			RingSlot(container, holder, def, ids, "c" .. n, 1 + n, function(f)
				f:SetApplicationBar(RingBar(f, holder, color), { minApplications = n, maxApplications = n })
			end)
		end
	elseif def.ring == "time" then
		-- An invisible, very long duration bar whose fill shrinks with the time
		-- left. It is placed so the end of its fill crosses our border's left
		-- edge exactly when the time left drops below the step. A clip window
		-- from that point to the right shows the colored border only after.
		for i, step in ipairs(TIME_STEPS) do
			local share, color = step[1], step[2]
			RingSlot(container, holder, def, ids, "t" .. i, 1 + i, function(f)
				local size = holder:GetHeight() + 4
				local L = size * 200
				local d = CreateFrame("StatusBar", nil, f)
				d:SetStatusBarTexture(WHITE8)
				d:SetStatusBarColor(0, 0, 0, 0)
				d:SetSize(L, size)
				d:SetPoint("TOPLEFT", holder, "TOPLEFT", -2 - L * share, 2)
				local fill = d:GetStatusBarTexture()
				local clip = CreateFrame("Frame", nil, f)
				clip:SetClipsChildren(true)
				clip:SetPoint("TOPLEFT", fill, "TOPRIGHT")
				clip:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 2, -2)
				local ring = clip:CreateTexture(nil, "ARTWORK")
				ring:SetPoint("TOPLEFT", holder, "TOPLEFT", -2, 2)
				ring:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 2, -2)
				ring:SetColorTexture(color[1], color[2], color[3], 1)
				local dir = Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1
				f:SetDurationBar(d, { direction = dir })
			end)
		end
	end
end

local function BuildIcon(holder, def)
	local db = ns.db
	local container = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
	container:SetUnit(def.unit)
	container:SetAllPoints(holder)
	ns.TrackContainer(container, def.unit)
	local ids = IdSet(def.ids)
	if def.ring then
		ns.Run("rings " .. def.key, BuildRings, container, holder, def, ids)
	end
	local frame = container:AddAuraSlot(def.key, def.filter, {
		candidateFilters = { includeSpellIDs = ids },
		initializeFrame = ns.SafeInit(def.key, function(f)
			pcall(f.SetMouseClickEnabled, f, false)
			pcall(f.EnableMouseMotion, f, false)
			f:ClearAllPoints()
			f:SetAllPoints(holder)
			f:SetFrameLevel(holder:GetFrameLevel() + 10)
			-- everything sits in "body" so the expiring pulse scales it as one
			local body = CreateFrame("Frame", nil, f)
			body:SetAllPoints(f)
			local icon = body:CreateTexture(nil, "ARTWORK")
			icon:SetAllPoints(body)
			icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			f:SetIcon(icon)
			local cd = CreateFrame("Cooldown", nil, body, "CooldownFrameTemplate")
			cd:SetAllPoints(body)
			pcall(cd.SetDrawEdge, cd, false)
			pcall(cd.SetHideCountdownNumbers, cd, true)
			f:SetDurationCooldown(cd)
			local top = CreateFrame("Frame", nil, body)
			top:SetAllPoints(body)
			top:SetFrameLevel(cd:GetFrameLevel() + 2)
			local t = top:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
			t:SetPoint("CENTER", body, "CENTER", 0, 0)
			f:SetDurationText(t)
			if def.count then
				local c = top:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
				c:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -1, 2)
				f:SetApplicationCount(c)
			end
			if db.expireAlert then
				ns.Run("pandemic pulse " .. def.key, f.AddPandemicActiveAnimation, f, ns.ExpiringPulse(body))
			end
		end),
	})
	if not frame then
		error("aura slot '" .. def.key .. "' unavailable")
	end
	return container
end

function ns.BuildTracker()
	local db = ns.db
	ns.ForgetSpellCache() -- fresh answers for a build (spell data may have been missing earlier)
	ns.Abandon(ns.trackHost) -- detached icons are children too: they go with it
	ns.trackHost, ns.trackIcons = nil, {}
	ns.ssTrackGlow = nil -- it lived on the old strip
	movables = {}
	ns.trackKnown = ns.TrackerKnownKey()
	if db.trackLayout ~= "separate" then
		db.trackBarLayout = db.trackLayout
	end
	if not db.tracker then
		return
	end
	local host = MakeStrip()
	ns.trackHost = host
	local size, gap = db.iconSize, 4
	local step = size + gap
	local vertical = db.trackBarLayout == "vertical"
	local shown, occupied, onBar = {}, {}, 0
	for _, def in ipairs(ns.TRACKERS) do
		if db[def.opt] and Available(def) then
			shown[#shown + 1] = def
			if IsFree(def) then
				local p = db.trackPoints[def.key]
				if type(p) == "table" and p[1] == "CENTER" and p[3] == "BOTTOMLEFT" then
					occupied[#occupied + 1] = p
				end
			else
				onBar = onBar + 1
			end
		end
	end
	host.iconSize, host.vertical = size, vertical -- sized by "Icon size", not the overlay's scale
	host.iconCount, host.barCount = #shown, onBar
	local left, top = PlaceStrip(host, db.trackPoint)
	local n, nextSlot = 0, onBar
	local screenWidth, screenHeight = UIParent:GetSize()
	local function DetachedSlot(slot)
		-- Wrap to a neighboring row or column if the bar is at a screen edge.
		local startX = math.max(0, math.min(left, screenWidth - size))
		local startY = math.max(size, math.min(top, screenHeight))
		local length = vertical and startY or screenWidth - startX
		local slots = math.max(1, math.floor((length - size) / step) + 1)
		local along = (slot % slots) * step
		local across = math.floor(slot / slots) * step
		if vertical then
			local direction = screenWidth - startX - size >= startX and 1 or -1
			return startX + direction * across + size / 2, startY - along - size / 2
		end
		local direction = screenHeight - startY >= startY - size and 1 or -1
		return startX + along + size / 2, startY + direction * across - size / 2
	end
	local function NextDetachedPoint()
		-- Start after the compact bar and skip positions already saved for
		-- other detached icons. Advance once for every candidate tested.
		while true do
			local x, y = DetachedSlot(nextSlot)
			nextSlot = nextSlot + 1
			local free = true
			for _, p in ipairs(occupied) do
				if math.abs(x - (p[4] or 0)) < size and math.abs(y - (p[5] or 0)) < size then
					free = false
					break
				end
			end
			if free then
				return { "CENTER", "UIParent", "BOTTOMLEFT", x, y }
			end
		end
	end
	for _, def in ipairs(shown) do
		-- detached icons stay children of the strip (its alpha and Abandon still
		-- apply) but are anchored to UIParent
		local holder = CreateFrame("Frame", nil, host)
		holder:SetSize(size, size)
		if IsFree(def) then
			local p = db.trackPoints[def.key]
			if (type(p) ~= "table" or not p[1]) and left and top then
				p = NextDetachedPoint()
				db.trackPoints[def.key] = p
			end
			if type(p) == "table" and p[1] then
				holder:SetPoint(p[1], UIParent, p[3], p[4] or 0, p[5] or 0)
			else
				if vertical then
					holder:SetPoint("TOP", host, "TOP", 0, -nextSlot * step)
				else
					holder:SetPoint("LEFT", host, "LEFT", nextSlot * step, 0)
				end
				nextSlot = nextSlot + 1
			end
			holder:SetClampedToScreen(true)
			movables[def.key] = holder
		else
			if vertical then
				holder:SetPoint("TOP", host, "TOP", 0, -n * step)
			else
				holder:SetPoint("LEFT", host, "LEFT", n * step, 0)
			end
			n = n + 1
		end
		holder.def = def
		holder.placeholder = Placeholder(holder, def)
		local ok, res = pcall(BuildIcon, holder, def)
		if ok then
			holder.container = res
		else
			ns.Run("tracker " .. def.key, error, res)
		end
		if def.key == "stormstrike" and ns.BuildSSTrackGlow then
			ns.Run("stormstrike tracker glow", ns.BuildSSTrackGlow, holder)
		end
		ns.trackIcons[#ns.trackIcons + 1] = holder
	end
	SyncFarseer()
	ns.UpdateTargetIcons()
end

--------------------------------------------------
-- BIG SHIELD NUMBER
--------------------------------------------------
-- The shield's charges in big digits, colored by the game per charge (see
-- ns.ShieldFormatter). A frame of its own, so it works with the tracker off.

-- The template's font at our size (if that fails, the template's size stays)
function ns.ShieldFont(fs, size)
	pcall(fs.SetFont, fs, (fs:GetFont()), size, "THICKOUTLINE")
end
local ShieldFont = ns.ShieldFont
local shieldKnown

function ns.BuildShieldNumber()
	local db = ns.db
	ns.Abandon(ns.shieldHost)
	ns.shieldHost, ns.shieldBuilt, ns.shieldError = nil, false, nil
	ns.initErrors.shieldNumber = nil
	shieldKnown = nil
	-- without the game's formatter 1 charge would show as nothing: not offered
	if not db.shieldNumber then
		return
	end
	local formatter, colored = ns.ShieldFormatter()
	if not formatter then
		return
	end
	local def = ns.TRACKER.shield
	local ids = IdSet(def.ids)
	shieldKnown = SpellIDsKey(ids)
	local size = db.shieldSize
	local host, container
	local ok, err = pcall(function()
		host = CreateFrame("Frame", nil, UIParent)
		host:SetSize(size * 1.5, size * 1.2) -- room for two digits; move mode's box takes this size
		host:SetFrameStrata("MEDIUM")
		host:SetClampedToScreen(true)
		ns.PlaceScaled(host, db.shieldPoint, 1)
		host.formatter, host.colored = formatter, colored
		-- The game-driven number fades out while our sample is shown.
		host.live = CreateFrame("Frame", nil, host)
		host.live:SetAllPoints(host)
		host.sample = host:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
		ShieldFont(host.sample, size)
		host.sample:SetPoint("CENTER")
		host.sample:SetTextColor(1, 1, 1)
		host.sample:SetText("3")
		host.sample:Hide()
		container = CreateFrame("AuraContainer", nil, host.live, "CustomAuraContainerTemplate")
		container:SetUnit(def.unit)
		container:SetAllPoints(host)
		local frame = container:AddAuraSlot("shieldNumber", def.filter, {
			candidateFilters = { includeSpellIDs = ids },
			initializeFrame = ns.SafeInit("shieldNumber", function(f)
				pcall(f.SetMouseClickEnabled, f, false)
				pcall(f.EnableMouseMotion, f, false)
				f:ClearAllPoints()
				f:SetAllPoints(host)
				local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
				ShieldFont(fs, size)
				fs:SetPoint("CENTER", host, "CENTER")
				fs:SetTextColor(1, 1, 1) -- the one color when the game refuses the colored rules
				f:SetApplicationCount(fs, { formatter = formatter })
				host.count = fs
			end),
		})
		if not frame then
			error("aura slot 'shieldNumber' unavailable")
		end
	end)
	if not ok then
		ns.Abandon(host)
		ns.shieldError = tostring(err):gsub("\n.*", "")
		ns.Run("shield number", error, err)
		return
	elseif ns.initErrors.shieldNumber then
		ns.Abandon(host)
		return
	end
	ns.TrackContainer(container, def.unit)
	ns.shieldHost, ns.shieldBuilt = host, true
	ns.UpdateStripAlpha()
end

-- Move mode and the test: our own number instead of the game's. Never in a
-- fight: it would hide the real charges (a test can still run when one starts).
function ns.ShowShieldSample(on)
	local host = ns.shieldHost
	on = on and not ns.InCombat() and not ns.initErrors.shieldNumber
	if host then
		host.live:SetAlpha(on and 0 or 1)
		host.sample:SetShown(on)
	end
end

-- Which trackers have a known spell, and which spell IDs each one watches:
-- when this changes (a spell or a new rank learned on level up), the strip is
-- rebuilt so the new icon or rank shows without /reload
function ns.TrackerKnownKey()
	local parts = {}
	for _, def in ipairs(ns.TRACKERS) do
		if Available(def) then
			parts[#parts + 1] = def.key .. "=" .. SpellIDsKey(IdSet(def.ids))
		else
			parts[#parts + 1] = def.key .. "=-"
		end
	end
	return table.concat(parts, ";")
end

-- On a flight path or flying (IsFlying may not exist in every client)
function ns.Traveling()
	return ns.Get(UnitOnTaxi, "player") == true or (IsFlying and ns.Get(IsFlying) == true)
end

-- The whole strip hides while you are dead, a ghost, on a flight path or
-- flying: a red "shield missing" icon means nothing then. Move mode and
-- the test keep it visible so it can still be placed. The big shield number
-- hides with it.
function ns.UpdateStripAlpha()
	local away = (UnitIsDeadOrGhost("player") or ns.Traveling()) and not ns.unlocked and not ns.previewing
	if ns.trackHost then
		ns.trackHost:SetAlpha(away and 0 or 1)
	end
	if ns.shieldHost then
		ns.shieldHost:SetAlpha(away and 0 or 1)
	end
end

-- Target icons (and the procs marked needTarget) only make sense with
-- something you can attack selected
function ns.UpdateTargetIcons()
	ns.UpdateStripAlpha()
	local hostile = UnitExists("target")
		and ns.Get(UnitCanAttack, "player", "target") ~= false
		and ns.Get(UnitIsDead, "target") ~= true
	for _, holder in ipairs(ns.trackIcons or {}) do
		if holder.def.unit == "target" or holder.def.needTarget then
			holder:SetAlpha((hostile or ns.unlocked or ns.previewing) and 1 or 0)
			if holder.def.unit == "target" and holder.container then
				ns.Run("target refresh", holder.container.UpdateAllAuras, holder.container)
			end
		end
	end
end

--------------------------------------------------
-- SHIELD AND WEAPON REMINDERS
--------------------------------------------------
local reminder = CreateFrame("Frame", nil, UIParent)
reminder:SetClampedToScreen(true)
-- The frame takes the size of its text, so it hangs from the middle of its top
-- edge: longer or extra lines then grow evenly to the sides and downward
local function HangReminder()
	local x, top = reminder:GetCenter(), reminder:GetTop()
	if x and top then
		reminder:ClearAllPoints()
		reminder:SetPoint("TOP", UIParent, "BOTTOMLEFT", x, top)
	end
end
reminder.text = reminder:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
reminder.text:SetPoint("CENTER")
reminder.text:SetJustifyH("CENTER")
reminder:Hide()

-- The game's own fonts. Fonts other addons share through LibSharedMedia
-- (ElvUI, for one) are added when that library is loaded; we don't ship it.
-- The _CYR files hold Latin and Cyrillic; none of the three has Korean or
-- Chinese letters, and spell names are localized, so those clients skip them.
local DEFAULT_FONT = GameFontNormalLarge:GetFont()
ns.FONTS = { { key = "default", name = "Game default", file = DEFAULT_FONT } }
if not ({ koKR = true, zhCN = true, zhTW = true })[GetLocale()] then
	ns.FONTS[2] = { key = "arial", name = "Arial Narrow", file = "Fonts\\ARIALN.TTF" }
	ns.FONTS[3] = { key = "morpheus", name = "Morpheus", file = "Fonts\\MORPHEUS_CYR.TTF" }
	ns.FONTS[4] = { key = "skurri", name = "Skurri", file = "Fonts\\SKURRI_CYR.TTF" }
end

local function SharedMedia()
	return LibStub and LibStub("LibSharedMedia-3.0", true)
end

-- {key, name} pairs for the font dropdown
function ns.FontChoices()
	local list, seen = {}, {}
	for _, f in ipairs(ns.FONTS) do
		list[#list + 1] = { f.key, f.name }
		seen[f.name] = true
	end
	local lsm = SharedMedia()
	for _, name in ipairs(lsm and lsm:List("font") or {}) do
		if not seen[name] then
			list[#list + 1] = { "lsm:" .. name, name }
		end
	end
	return list
end

local function FontFile(key)
	local shared = key:match("^lsm:(.+)$")
	if shared then
		local lsm = SharedMedia()
		return lsm and lsm:Fetch("font", shared, true) or DEFAULT_FONT
	end
	for _, f in ipairs(ns.FONTS) do
		if f.key == key then
			return f.file
		end
	end
	return DEFAULT_FONT
end

-- "AARRGGBB" -> r, g, b (0-255)
function ns.HexRGB(hex)
	local r, g, b = tostring(hex):match("(%x%x)(%x%x)(%x%x)$")
	if not r then
		return 255, 255, 255
	end
	return tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
end

-- Colored text for { text, warn } lines (warn = running out, the second
-- color). white (0-1) blends the colors toward white.
function ns.RemindText(lines, white)
	local db = ns.db
	local out = {}
	for i, line in ipairs(lines) do
		local r, g, b = ns.HexRGB(line.warn and db.remindWarnColor or db.remindColor)
		r, g, b = r + (255 - r) * white, g + (255 - g) * white, b + (255 - b) * white
		out[i] = ("|cff%02x%02x%02x%s|r"):format(math.floor(r), math.floor(g), math.floor(b), line.text)
	end
	return table.concat(out, "\n")
end

-- Text effects: run(text, wave, lines). wave runs 0 -> 1 -> 0 once per cycle.
-- The text is our own (the reminder, or the one in the settings preview), so a
-- plain OnUpdate can drive it.
local GROWTH = 0.25
ns.REMIND_EFFECTS = {
	{ key = "none", name = "None" },
	{
		key = "fade",
		name = "Pulse (fade)",
		run = function(text, wave)
			text:SetAlpha(1 - 0.65 * wave)
		end,
	},
	{
		key = "grow",
		name = "Pulse (size)",
		maxScale = 1 + GROWTH,
		run = function(text, wave)
			text:SetTextScale(1 + GROWTH * wave)
		end,
	},
	{
		key = "bounce",
		name = "Bounce",
		run = function(text, wave)
			text:SetPoint("CENTER", 0, 12 * wave)
		end,
	},
	{
		key = "blink",
		name = "Blink",
		run = function(text, wave)
			text:SetAlpha(wave < 0.5 and 1 or 0.1)
		end,
	},
	{
		key = "color",
		name = "Color flash",
		run = function(text, wave, lines)
			text:SetText(ns.RemindText(lines, 0.8 * wave))
		end,
	},
}

function ns.RemindEffect()
	for _, e in ipairs(ns.REMIND_EFFECTS) do
		if e.key == ns.db.remindEffect then
			return e.run, e.maxScale
		end
	end
end

function ns.RemindWave(start)
	return (1 - math.cos((GetTime() - start) * ns.db.remindSpeed * 2 * math.pi)) / 2
end

local remindLines = {} -- what the reminder shows now
local remindRun -- the chosen effect's run function
local remindStart = 0
local remindSample -- set while a settings sample shows
local shieldDriver, shieldRanks -- shieldRanks: the spell IDs it was built for, nil if not built
local shieldWarning

-- Undo what an effect left on the text
function ns.StillText(fs)
	fs:SetAlpha(1)
	fs:SetTextScale(1)
	fs:SetPoint("CENTER", 0, 0)
end

reminder:SetScript("OnUpdate", function(self)
	-- the "drag me" label holds still
	if not remindRun or (ns.unlocked and not remindSample) then
		return
	end
	if not ns.Run("reminder effect", remindRun, self.text, ns.RemindWave(remindStart), remindLines) then
		remindRun = nil -- reported once; don't fail on every frame
	end
end)

-- Show these lines. Called every 2 s and on many events: an unchanged text is
-- left alone, so the running effect does not jump.
local remindShown
local function ShowReminder(lines)
	remindLines = lines
	local text = ns.RemindText(lines, 0)
	if text ~= remindShown then
		remindShown = text
		local fs = reminder.text
		fs:SetTextScale(1)
		fs:SetText(text)
		-- its handle in move mode takes the frame's size: keep it as big as the text
		reminder:SetSize(math.max(fs:GetStringWidth(), 40), math.max(fs:GetStringHeight(), 20))
		ns.RefreshMovers()
	end
	reminder:Show()
end

-- Font, size and outline from the settings
function ns.FontRemindText(fs)
	local db = ns.db
	local flags = db.remindOutline ~= "NONE" and db.remindOutline or ""
	local ok, set = pcall(fs.SetFont, fs, FontFile(db.remindFont), db.remindSize, flags)
	if not ok or set == false then
		-- a font file that is gone or broken
		fs:SetFont(DEFAULT_FONT, db.remindSize, flags)
	end
	ns.StillText(fs)
end

function ns.StyleReminder()
	ns.FontRemindText(reminder.text)
	if shieldWarning then
		ns.FontRemindText(shieldWarning.label)
		ns.FontRemindText(shieldWarning.ruler)
	end
	local run = ns.RemindEffect()
	-- only a new effect starts over: dragging a slider or a color, or a
	-- rebuild, keeps the running one going
	if run ~= remindRun then
		remindRun, remindStart = run, GetTime()
	end
	remindShown = nil -- new size or colors: lay the text out again
end

-- In a PvP match, a boss encounter, a keystone or a restricted map the game hides
-- aura data from addons (secret values / nil), so "not found" means "can't see".
local RESTRICTIONS = { "PvPMatch", "Encounter", "ChallengeMode", "Map" }
local function AurasHidden()
	local api, types = C_RestrictedActions, Enum.AddOnRestrictionType
	if not (api and api.IsAddOnRestrictionActive and types) then
		return false
	end
	for _, name in ipairs(RESTRICTIONS) do
		if types[name] and ns.Get(api.IsAddOnRestrictionActive, types[name]) == true then
			return true
		end
	end
	return false
end

-- true / false, or nil when the game does not let us see the answer
local function PlayerHasAny(list, combat)
	for id in pairs(IdSet(list)) do
		-- A restricted lookup can return nil even with a shield up.
		if combat and C_Secrets and ns.Get(C_Secrets.ShouldSpellAuraBeSecret, id) == true then
			return nil
		end
		local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
		if not ok or ns.Secret(a) then
			return nil
		end
		if a ~= nil then
			return true
		end
	end
	return false
end

local function OffhandIsWeapon()
	local item = ns.Get(GetInventoryItemID, "player", 17)
	if not item then
		return false
	end
	local ok, _, _, _, _, _, classID = pcall(C_Item.GetItemInfoInstant, item)
	return ok and not ns.Secret(classID) and classID == 2
end

-- {hasEnchant, secondsLeft} for a weapon slot, or nil when unreadable. A weapon
-- can carry more than one enchant at once: the one that lasts longest counts,
-- so a short one next to a fresh imbue does not look like an imbue running out.
local function Imbue(slot)
	if C_Item and C_Item.GetWeaponEnchantInfo and Enum.WeaponSlot then
		local list = ns.Get(C_Item.GetWeaponEnchantInfo, slot)
		if type(list) ~= "table" then
			return nil
		end
		local has, left = false, 0
		for _, e in pairs(list) do
			if ns.Secret(e) or type(e) ~= "table" or ns.Secret(e.hasEnchant) or ns.Secret(e.timeLeft) then
				return nil
			end
			if e.hasEnchant == true then
				has, left = true, math.max(left, (e.timeLeft or 0) / 1000)
			end
		end
		return has, left
	end
end

-- Every enchant the game reports on both weapons, for /swatch status
function ns.EnchantStatus()
	local out = {}
	for _, s in ipairs({ { "MainHand", "main hand" }, { "OffHand", "off hand" } }) do
		local slot = Enum.WeaponSlot and Enum.WeaponSlot[s[1]]
		local list = slot and C_Item and ns.Get(C_Item.GetWeaponEnchantInfo, slot)
		for _, e in pairs(type(list) == "table" and list or {}) do
			if ns.Secret(e) or type(e) ~= "table" or ns.Secret(e.hasEnchant) or ns.Secret(e.timeLeft) then
				out[#out + 1] = s[2] .. " hidden by the game"
			elseif e.hasEnchant == true then
				local id = ns.Secret(e.enchantID) and "?" or tostring(e.enchantID)
				local kind = ns.Secret(e.enchantType) and "?" or tostring(e.enchantType)
				out[#out + 1] = ("%s ID %s type %s (%s left)"):format(
					s[2],
					id,
					kind,
					FormatTime((e.timeLeft or 0) / 1000)
				)
			end
		end
	end
	return #out > 0 and table.concat(out, ", ") or "none"
end

-- The shield this shaman uses: Water Shield once talented (Restoration), else
-- Lightning Shield; the game's (localized) name
local function ShieldName()
	local id = Known(SHIELDS[2]) and SHIELDS[2] or SHIELDS[1]
	return (C_Spell and ns.Get(C_Spell.GetSpellName, id)) or (id == SHIELDS[2] and "Water Shield" or "Lightning Shield")
end

-- The combat shield warning. In combat an addon can neither look the shield up
-- nor touch an aura slot (even slot:IsShown() raises an error). But the game
-- sizes a container that holds an aura GROUP: 1 wide when the group is empty,
-- AWAY wide with a shield up. The text hangs from the container's right edge, so
-- the game itself pushes it off the screen while there is a shield.
local AWAY = 10000

local function AnimateShieldWarning(warning)
	if remindRun then
		remindRun(warning.label, ns.RemindWave(remindStart), warning.lines)
	end
end

local function NewShieldWarning()
	local warning = CreateFrame("Frame", nil, UIParent)
	warning:Hide()
	warning:SetClampedToScreen(true)
	warning:SetPoint("TOP", reminder, "TOP")
	-- where the label ends up is secret, so a second, hidden text is measured
	warning.ruler = warning:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	warning.ruler:Hide()
	-- only frames with this template may be anchored to a container with a group
	warning.slider = CreateFrame("Frame", nil, warning, "DisableUntrustedLayoutScriptsTemplate")
	warning.slider:SetSize(1, 1)
	warning.label = warning.slider:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	ns.FontRemindText(warning.label)
	ns.FontRemindText(warning.ruler)
	warning:SetScript("OnUpdate", function(self)
		if not ns.Run("shield warning", AnimateShieldWarning, self) then
			self:Hide()
		end
	end)
	return warning
end

function ns.BuildShieldWarning()
	local db = ns.db
	local enabled = db.remindCombatOnly and db.remindShieldContinuous
	if not enabled and not shieldDriver then
		return
	end
	local def = ns.TRACKER.shield
	local ids = IdSet(def.ids)
	local ranks = SpellIDsKey(ids)
	if enabled and ranks == shieldRanks and not ns.initErrors.shieldWarning then
		return
	end
	if shieldDriver then
		shieldWarning:Hide()
		ns.liveContainers[shieldDriver] = nil
		shieldDriver:Hide()
		shieldDriver, shieldRanks = nil, nil
	end
	if not enabled then
		return
	end
	shieldWarning = shieldWarning or NewShieldWarning()
	-- Not a child of the warning: it has to stay live while the warning is hidden
	local driver = CreateFrame("AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
	shieldDriver = driver
	driver:SetSize(1, 1)
	driver:SetPoint("LEFT", shieldWarning, "CENTER")
	driver:SetUnit(def.unit)
	driver:AddAuraGroup("shieldWarning", def.filter, {
		candidateFilters = { includeSpellIDs = ids },
		maxFrameCount = 1,
		layout = { elementWidth = AWAY, elementHeight = 1 },
		initializeFrame = ns.SafeInit("shieldWarning", function(f)
			f:SetSize(1, 1)
			pcall(f.SetMouseClickEnabled, f, false)
			pcall(f.EnableMouseMotion, f, false)
		end),
	})
	shieldWarning.slider:ClearAllPoints()
	shieldWarning.slider:SetPoint("CENTER", driver, "RIGHT", -1, 0)
	ns.TrackContainer(driver, def.unit)
	shieldRanks = ranks
end

local function ShowShieldWarning(hasImbues)
	local w = shieldWarning
	w.lines = { { text = ShieldName() .. " missing" } }
	local text = ns.RemindText(w.lines, 0)
	w.label:SetText(text)
	w.ruler:SetText(text)
	w:SetSize(w.ruler:GetStringWidth(), w.ruler:GetStringHeight())
	w:ClearAllPoints()
	w:SetPoint("TOP", reminder, hasImbues and "BOTTOM" or "TOP")
	AnimateShieldWarning(w)
	w:Show()
end

-- Many events can ask for the reminders at once (an aura change fires
-- several): check once, 0.2 s after the first request
local remindQueued = false
function ns.QueueReminders()
	if remindQueued then
		return
	end
	remindQueued = true
	C_Timer.After(0.2, function()
		remindQueued = false
		ns.Run("reminders", ns.UpdateReminders)
	end)
end

-- One line of each kind, for the sample and the settings preview
function ns.SampleLines()
	return {
		{ text = ShieldName() .. " missing" },
		{ text = ("Main hand: imbue %s left"):format(FormatTime(ns.db.imbueWarn * 60 - 1)), warn = true },
	}
end

-- A text setting changed: show both kinds of line for a few seconds where the
-- reminder sits on screen. It stays under the settings window, which has its
-- own preview of the text.
function ns.SampleReminder()
	ns.StyleReminder()
	if not InCombatLockdown() then
		local token = {}
		remindSample = token
		C_Timer.After(5, function()
			if remindSample == token then
				remindSample = nil
				ns.Run("reminders", ns.UpdateReminders)
			end
		end)
	end
	ns.UpdateReminders()
end

function ns.SetRemindersEnabled(on)
	if on and not ns.unlocked then
		ns.QueueReminders()
		return
	end
	remindSample = nil
	ns.UpdateReminders()
	ns.RefreshMovers()
end

-- Combat can start just before lockdown. Use the event for that first refresh.
local fighting, remindUntil = false, 0
local function ReminderCombatChanged(started)
	fighting, remindUntil = started, 0
	local db = ns.db
	if not started and db.reminders and db.remindCombatOnly and db.remindAfterCombat then
		remindUntil = GetTime() + 10
		C_Timer.After(10, function()
			ns.Run("reminders", ns.UpdateReminders)
		end)
	end
	ns.UpdateReminders()
end

function ns.UpdateReminders()
	if shieldWarning then
		shieldWarning:Hide()
	end
	local db = ns.db
	if not (db and ns.active) then
		return
	end
	local combat = fighting or InCombatLockdown()
	if remindSample and not combat then
		ShowReminder(ns.SampleLines())
		return
	end
	if ns.unlocked and db.reminders and not combat then
		ns.StillText(reminder.text)
		ShowReminder({ { text = "Reminders (drag me)" } })
		return
	end
	local visible = not combat
	if db.remindCombatOnly then
		visible = combat or (db.remindAfterCombat and GetTime() < remindUntil)
	end
	if not db.reminders or not visible or UnitIsDeadOrGhost("player") or ns.Traveling() then
		reminder:Hide()
		return
	end
	local lines = {}
	local hidden = AurasHidden()
	if hidden and not db.remindCombatOnly then
		reminder:Hide()
		return
	end
	local known = AnyKnown(SHIELDS)
	local gameDriven = combat
		and db.remindShieldContinuous
		and known
		and shieldRanks
		and not ns.initErrors.shieldWarning
	if not gameDriven and not hidden and known and PlayerHasAny(ns.TRACKER.shield.ids, combat) == false then
		lines[#lines + 1] = { text = ShieldName() .. " missing" }
	end
	if AnyKnown(IMBUES) then
		local slots = { { Enum.WeaponSlot and Enum.WeaponSlot.MainHand or 0, "Main hand" } }
		if OffhandIsWeapon() then
			slots[2] = { Enum.WeaponSlot and Enum.WeaponSlot.OffHand or 1, "Off hand" }
		end
		for _, s in ipairs(slots) do
			local has, left = Imbue(s[1])
			if has == false then
				lines[#lines + 1] = { text = s[2] .. ": weapon imbue missing" }
			elseif has and left > 0 and left < db.imbueWarn * 60 then
				lines[#lines + 1] = { text = ("%s: imbue %s left"):format(s[2], FormatTime(left)), warn = true }
			end
		end
	end
	if ns.previewing and not combat and #lines == 0 then
		lines[1] = { text = ShieldName() .. " missing (preview)" }
	end
	if #lines > 0 then
		ShowReminder(lines)
	else
		reminder:Hide()
	end
	if gameDriven then
		ShowShieldWarning(#lines > 0)
	end
end

local function PutReminder(p)
	reminder:ClearAllPoints()
	if p[1] == "TOP" and p[3] == "BOTTOMLEFT" then
		reminder:SetPoint(p[1], UIParent, p[3], p[4], p[5]) -- saved by move mode
		return
	end
	-- the default and points saved up to 1.2 belong to a fixed 260 x 20 frame
	-- with the text at its top: place that, then hang the text from the same spot
	local w, h = reminder:GetSize()
	reminder:SetSize(260, 20)
	reminder:SetPoint(p[1], p[2] or "UIParent", p[3], p[4], p[5])
	HangReminder()
	if w > 0 and h > 0 then
		reminder:SetSize(w, h)
	end
end

function ns.PlaceReminder()
	ns.StyleReminder()
	PutReminder(ns.db.remindPoint)
end

--------------------------------------------------
-- EVENTS
--------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, unit, ...)
	if event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		if not ns.IsShaman() then
			return
		end
		self:RegisterEvent("PLAYER_TARGET_CHANGED")
		self:RegisterEvent("PLAYER_DEAD")
		self:RegisterEvent("PLAYER_ALIVE")
		self:RegisterEvent("PLAYER_UNGHOST")
		self:RegisterEvent("PLAYER_CONTROL_LOST") -- flight path starts
		self:RegisterEvent("PLAYER_CONTROL_GAINED") -- and ends
		self:RegisterUnitEvent("UNIT_FLAGS", "target")
		self:RegisterEvent("WEAPON_ENCHANT_CHANGED")
		self:RegisterUnitEvent("UNIT_AURA", "player", "target")
		self:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
		self:RegisterEvent("PLAYER_REGEN_DISABLED")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		self:RegisterEvent("SPELL_UPDATE_COOLDOWN")
		self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
		self:RegisterUnitEvent("UNIT_HEALTH", "target")
		self:RegisterEvent("SPELLS_CHANGED")
		C_Timer.NewTicker(2, function()
			ns.Run("travel", ns.UpdateStripAlpha) -- flying has no event of its own
			ns.Run("reminders", ns.UpdateReminders)
			ns.Run("farseer", SyncFarseer)
		end)
		return
	end
	if not ns.active then
		return
	end
	if event == "PLAYER_CONTROL_LOST" or event == "PLAYER_CONTROL_GAINED" then
		-- flight paths, but also stuns, fears and charms. The taxi flag can lag
		-- the event a moment: check again shortly
		ns.UpdateTargetIcons()
		C_Timer.After(0.5, function()
			ns.Run("travel", ns.UpdateStripAlpha)
			ns.Run("reminders", ns.UpdateReminders)
		end)
	elseif event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
		ns.UpdateTargetIcons()
		ns.Run("reminders", ns.UpdateReminders)
	elseif event == "PLAYER_TARGET_CHANGED" or (event == "UNIT_FLAGS" and unit == "target") then
		ns.UpdateTargetIcons()
	elseif event == "UNIT_AURA" and unit == "target" then
		ns.RefreshContainers("target")
	elseif event == "UNIT_HEALTH" then
		-- target died: its icons hide
		if ns.Get(UnitIsDead, "target") == true then
			ns.UpdateTargetIcons()
		end
	elseif event == "SPELLS_CHANGED" then
		ns.ForgetSpellCache()
		ns.QueueReminders()
		local known = ns.TrackerKnownKey()
		local trackerChanged = ns.db.tracker and ns.trackKnown and known ~= ns.trackKnown
		local ranks = (shieldKnown or shieldRanks) and SpellIDsKey(IdSet(ns.TRACKER.shield.ids))
		local shieldChanged = (ns.db.shieldNumber and shieldKnown and ranks ~= shieldKnown)
			or (shieldRanks and ranks ~= shieldRanks)
		if trackerChanged or shieldChanged then
			ns.Rebuild()
		else
			ns.trackKnown = known
		end
	elseif event == "SPELL_UPDATE_COOLDOWN" then
		ns.Run("farseer", SyncFarseer)
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		-- second trigger for the Farseer cooldown (the spell ID may be secret in combat)
		local _, spellID = ... -- after unit: castGUID, spellID
		if not ns.Secret(spellID) and spellID == ns.TRACKER.farseer.ids[1] then
			farseer.start, farseer.duration = GetTime(), FarseerBaseCooldown()
		end
	elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
		if event == "PLAYER_REGEN_ENABLED" then
			ns.ForgetSpellCache()
		end
		ns.Run("reminders", ReminderCombatChanged, event == "PLAYER_REGEN_DISABLED")
	elseif event == "UNIT_AURA" or event == "UNIT_INVENTORY_CHANGED" or event == "WEAPON_ENCHANT_CHANGED" then
		-- player aura (target auras are handled above) or gear change
		ns.QueueReminders()
	end
end)

-- /swatch auras: your buffs and your target's debuffs with spell IDs (out of combat)
function ns.DumpAuras()
	if InCombatLockdown() then
		ns.Print("out of combat only.")
		return
	end
	for _, q in ipairs({ { "player", "HELPFUL" }, { "target", "HARMFUL|PLAYER" } }) do
		if UnitExists(q[1]) then
			ns.Print(q[1] .. " (" .. q[2] .. "):")
			for i = 1, 40 do
				local a = ns.Get(C_UnitAuras.GetAuraDataByIndex, q[1], i, q[2])
				if type(a) ~= "table" then
					break
				end
				ns.Print(
					("  %s  id=%s  stacks=%s"):format(tostring(a.name), tostring(a.spellId), tostring(a.applications))
				)
			end
		end
	end
end

--------------------------------------------------
-- MOVE MODE
--------------------------------------------------
ns.AddMover({
	key = "tracker",
	name = "Tracker icons",
	anchor = "TOPLEFT",
	getFrame = function()
		-- with every icon detached the bar is empty: nothing to move there
		local host = ns.trackHost
		return host and host.barCount > 0 and host or nil
	end,
	setPoint = function(p)
		ns.db.trackPoint = p
	end,
	place = function(p)
		if ns.trackHost then
			PlaceStrip(ns.trackHost, p or ns.db.trackPoint)
		end
	end,
	reset = function()
		ns.db.trackPoint = ns.Copy(ns.DEFAULTS.trackPoint)
	end,
})

for _, def in ipairs(ns.TRACKERS) do
	local key = def.key
	ns.AddMover({
		key = "icon " .. key,
		name = def.name,
		anchor = "CENTER",
		getFrame = function()
			return movables[key]
		end,
		setPoint = function(p)
			ns.db.trackPoints[key] = p
		end,
		place = function(p)
			local holder = movables[key]
			p = p or ns.db.trackPoints[key]
			if holder and p then
				holder:ClearAllPoints()
				holder:SetPoint(p[1], UIParent, p[3], p[4] or 0, p[5] or 0)
			elseif holder then
				ns.BuildTracker() -- no position of its own: the builder finds a free one by the bar
			end
		end,
		reset = function()
			ns.db.trackPoints[key] = nil
		end,
	})
end

ns.AddMover({
	key = "shield",
	name = "Shield number",
	anchor = "CENTER",
	getFrame = function()
		return not ns.initErrors.shieldNumber and ns.shieldHost or nil
	end,
	setPoint = function(p)
		ns.db.shieldPoint = p
	end,
	place = function(p)
		if ns.shieldHost then
			ns.PlaceScaled(ns.shieldHost, p or ns.db.shieldPoint, 1)
		end
	end,
	reset = function()
		ns.db.shieldPoint = ns.Copy(ns.DEFAULTS.shieldPoint)
	end,
})

ns.AddMover({
	key = "reminders",
	name = "Reminders",
	anchor = "TOP",
	getFrame = function()
		return ns.db.reminders and reminder or nil
	end,
	setPoint = function(p)
		ns.db.remindPoint = p
	end,
	place = function(p)
		PutReminder(p or ns.db.remindPoint)
	end,
	reset = function()
		ns.db.remindPoint = ns.Copy(ns.DEFAULTS.remindPoint)
	end,
})
