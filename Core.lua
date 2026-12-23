-- Stormwatch: Maelstrom Weapon helper for Enhancement Shamans on WoW Forever.
--
-- How it works in combat: Forever hides buff data from addons in combat
-- ("secret values"). Instead of reading the stack count, Stormwatch asks the
-- game's own aura container (CustomAuraContainerTemplate) to drive our
-- StatusBars. The game fills/shows them per stack, so the overlay, the
-- Lightning Bolt glow, the stack number and the duration bar all follow the
-- real buff in combat, and no Cooldown Manager setup is needed.
-- Everything the game drives must be created out of combat (see Native.lua).
-- luacheck: globals StormwatchDB Stormwatch_OnAddonCompartmentClick, ignore 131/Stormwatch_OnAddonCompartmentClick
local ADDON, ns = ...

ns.MW_IDS = { [408505] = true, [408498] = true, [53817] = true, [344179] = true } -- Forever buff first
ns.CC_ID = 16246 -- Clearcasting (Elemental Focus)
ns.BOLT_ID = 403 -- Lightning Bolt (matched by name, so every rank counts)
ns.SS_ID = 17364 -- Stormstrike (matched by name, like Lightning Bolt)
ns.MAX = 5

-- Diagnostics hooks; Probe.lua replaces them while "/swatch probe on" is set,
-- so the addon works the same without that file
function ns.Count() end
function ns.ProbeNote() end

ns.DEFAULTS = {
	overlay = true, -- main switch: overlay art, stack number, time bar and pulse
	tracker = true, -- main switch: tracker bar and separate icons
	point = { "CENTER", "UIParent", "CENTER", 0, 160 },
	width = 256,
	height = 128,
	scale = 1.0,
	alpha = 1.0,
	showFrom = 1, -- first stack that shows the overlay
	pulse = true, -- pulse the overlay at 5 stacks
	showCount = false, -- stack number on the overlay
	durationBar = true, -- thin bar under the overlay with the buff's time left
	hideOOC = false, -- only show in combat
	glow = true, -- glow Lightning Bolt buttons at 5 stacks
	glowStyle = "proc", -- "proc" (Blizzard proc animation) or "ring" (classic border)
	sound = true,
	alertSound = "surge", -- key of an ns.SOUNDS entry (1.1 saved a kit ID in soundKit instead)
	cc = true, -- Clearcasting alert
	ccScale = 1.0,
	ccPoint = { "CENTER", "UIParent", "CENTER", 0, 0 },
	-- tracker strip
	trackFlameShock = true,
	trackStormstrike = true,
	trackShield = true,
	trackFarseer = true,
	trackFlurry = true,
	trackImpStormstrike = true,
	iconSize = 36,
	trackPoint = { "CENTER", "UIParent", "CENTER", 0, 60 },
	trackLayout = "horizontal", -- "horizontal", "vertical" or "separate" (every icon on its own)
	trackBarLayout = "horizontal", -- last grouped layout, used to place newly separated icons
	-- icons moved on their own, off the bar (keys of ns.TRACKERS in Tracker.lua)
	trackFree_flameShock = false,
	trackFree_stormstrike = false,
	trackFree_shield = false,
	trackFree_farseer = false,
	trackFree_flurry = false,
	trackFree_impStormstrike = false,
	trackPoints = {}, -- tracker key -> saved point of a detached icon
	-- Stormstrike ready alert (in combat)
	ssAlert = true, -- glow Stormstrike buttons while it is ready
	ssIgnoreGCD = false,
	ssTrackGlow = true, -- also glow the tracker's Stormstrike icon while it is ready
	ssSound = true, -- sound when it comes off cooldown
	ssSoundName = "strike", -- key of an ns.SOUNDS entry
	-- shock ready alert (in combat; Earth, Flame and Frost Shock share a cooldown)
	shockAlert = true,
	shockIgnoreGCD = false,
	shockSound = false,
	shockSoundName = "bell",
	-- pre-pull reminders
	reminders = true,
	remindCombatOnly = false,
	remindShieldContinuous = false,
	remindAfterCombat = false,
	imbueWarn = 5, -- minutes
	remindPoint = { "CENTER", "UIParent", "CENTER", 0, 240 },
	remindSize = 24, -- font height
	remindFont = "default", -- key of an ns.FONTS entry, or "lsm:<name>" (LibSharedMedia)
	remindOutline = "OUTLINE", -- "NONE", "OUTLINE" or "THICKOUTLINE"
	remindColor = "ffff6060", -- something is missing (AARRGGBB, as the color swatch saves it)
	remindWarnColor = "ffffd100", -- something is running out
	remindEffect = "fade", -- key of an ns.REMIND_EFFECTS entry (Tracker.lua)
	remindSpeed = 1, -- effect cycles per second
	expireAlert = true, -- tracker icons grow and pulse while running out, pop when gone
	-- big shield charge number (its own frame: works with the tracker off)
	shieldNumber = false,
	shieldSize = 48, -- font height
	shieldPoint = { "CENTER", "UIParent", "CENTER", -190, 160 }, -- left of the overlay
	minimapIcon = true,
}

-- Alert sounds: our own loud files (sounds/, made by the workspace's
-- scripts/gen_sounds.py) or a game sound kit. Settings store the key.
local SOUND_DIR = "Interface\\AddOns\\" .. ADDON .. "\\sounds\\"
ns.SOUNDS = {
	{ key = "surge", name = "Surge (loud)", file = SOUND_DIR .. "surge.ogg" },
	{ key = "strike", name = "Strike (loud)", file = SOUND_DIR .. "strike.ogg" },
	{ key = "bell", name = "Bell (loud)", file = SOUND_DIR .. "bell.ogg" },
	{ key = "alarm", name = "Alarm (loud)", file = SOUND_DIR .. "alarm.ogg" },
	{ key = "raidWarning", name = "Raid Warning", kit = 8959 },
	{ key = "readyCheck", name = "Ready Check", kit = 8960 },
	{ key = "alarmClock", name = "Alarm Clock", kit = 12889 },
	{ key = "mapPing", name = "Map Ping", kit = 3175 },
	{ key = "powerAura", name = "Power Aura", kit = 23287 },
}
ns.SOUND = {}
for _, snd in ipairs(ns.SOUNDS) do
	ns.SOUND[snd.key] = snd
end

local function Copy(v)
	if type(v) ~= "table" then
		return v
	end
	local t = {}
	for k, x in pairs(v) do
		t[k] = Copy(x)
	end
	return t
end
ns.Copy = Copy

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff3fa9ffStormwatch|r " .. tostring(msg))
end

-- Forever hands addons "secret" values in combat; they must never be compared.
function ns.Secret(v)
	return issecretvalue ~= nil and issecretvalue(v) == true
end

-- fn(...)'s first result, or nil when it errors or comes back secret
function ns.Get(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, v = pcall(fn, ...)
	if ok and not ns.Secret(v) then
		return v
	end
end

-- Hand an error to the game's error handler (BugGrabber/BugSack when
-- installed), so it lands in !BugGrabber.lua with its stack. Call it from
-- inside an xpcall message handler: the stack is still the failing one there.
function ns.ReportError(err)
	local handler = geterrorhandler and geterrorhandler()
	if handler then
		pcall(handler, err)
	end
end

-- Report the first error of each kind once (chat line + error handler), keep running
local warned = {}
local currentTag
local function OnRunError(err)
	local tag = currentTag or "?"
	ns.lastError = tag .. ": " .. tostring(err)
	if not warned[tag] then
		warned[tag] = true
		ns.Print("|cffff6060" .. ns.lastError .. "|r")
		ns.ReportError(err)
	end
	return err
end
function ns.Run(tag, fn, ...)
	local prev = currentTag
	currentTag = tag
	local ok = xpcall(fn, OnRunError, ...)
	currentTag = prev
	return ok
end

-- Work that has to wait until combat ends (building game-driven frames)
local pending = {}
function ns.AfterCombat(key, fn)
	if not InCombatLockdown() then
		ns.Run(key, fn)
	else
		pending[key] = fn
	end
end

local function FlushPending()
	for key, fn in pairs(pending) do
		pending[key] = nil
		ns.Run(key, fn)
	end
end

-- Forever may give Maelstrom Weapon a spell ID we don't know. Out of combat
-- aura data is readable, so find the buff by name, remember its ID and
-- rebuild: from then on the game drives our frames for that ID too.
-- (localized names are looked up once per ID, not on every aura change)
local MW_NAMES = { ["maelstrom weapon"] = true }
local namedIds = {}
local function MaelstromNames()
	for id in pairs(ns.MW_IDS) do
		if not namedIds[id] then
			local n = C_Spell and ns.Get(C_Spell.GetSpellName, id)
			if type(n) == "string" then
				MW_NAMES[n:lower()] = true
				namedIds[id] = true
			end
		end
	end
	return MW_NAMES
end

-- returns spellId, stacks of the player's Maelstrom Weapon buff (out of combat), or nil
function ns.FindMaelstrom()
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then
		return nil
	end
	local names = MaelstromNames()
	for i = 1, 40 do
		local a = ns.Get(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
		if type(a) ~= "table" then
			break
		end
		local name, id = a.name, a.spellId
		if
			type(name) == "string"
			and not ns.Secret(name)
			and names[name:lower()]
			and type(id) == "number"
			and not ns.Secret(id)
		then
			return id, (not ns.Secret(a.applications)) and a.applications or nil
		end
	end
end

function ns.LearnMaelstrom()
	if InCombatLockdown() or not ns.db then
		return
	end
	local id = ns.FindMaelstrom()
	if id and not ns.MW_IDS[id] then
		ns.MW_IDS[id] = true
		ns.db.learnedIds = ns.db.learnedIds or {}
		ns.db.learnedIds[id] = true
		ns.Print(("learned this client's Maelstrom Weapon ID (%d); rebuilding."):format(id))
		-- glow drivers hold the old ID list: drop them so RefreshGlows rebuilds
		for _, host in pairs(ns.glowHosts or {}) do
			ns.Abandon(host)
		end
		if ns.glowHosts then
			wipe(ns.glowHosts)
		end
		ns.Rebuild()
	end
end

function ns.IsShaman()
	local _, class = UnitClass("player")
	return class == "SHAMAN"
end

function ns.InCombat()
	return InCombatLockdown() or UnitAffectingCombat("player") == true
end

-- Full rebuild of everything game-driven (settings changed). Debounced, so
-- dragging a slider builds once when it settles instead of on every step.
local rebuildQueued = false
function ns.Rebuild()
	if rebuildQueued or not ns.active then
		return
	end
	rebuildQueued = true
	C_Timer.After(0.3, function()
		rebuildQueued = false
		-- each step on its own, so one failure does not skip the others
		ns.AfterCombat("rebuild", function()
			-- new frames showing at 5 stacks are not a new 5th stack: no sound
			ns.soundQuietUntil = GetTime() + 1.5
			ns.Count("rebuilds")
			ns.Run("overlay", ns.BuildOverlay)
			ns.Run("clearcasting", ns.BuildClearcasting)
			ns.Run("tracker", ns.BuildTracker)
			ns.Run("shield number", ns.BuildShieldNumber)
			ns.Run("reminder", ns.PlaceReminder)
			ns.Run("shield warning", ns.BuildShieldWarning)
			ns.Run("reminders", ns.UpdateReminders)
			ns.Run("glows", ns.RefreshGlows)
			-- the new frames start without sample art: carry the modes over
			ns.Run("modes", ns.ReapplyModes)
			ns.Run("visibility", ns.UpdateVisibility)
		end)
	end)
end

-- "Only show in combat" for the overlay and the Clearcasting alert; either one
-- can be switched off without the other. Alpha (not Show/Hide) so it can
-- change in combat without touching the game-driven children.
function ns.UpdateVisibility()
	local db = ns.db
	if not db then
		return
	end
	local visible = not db.hideOOC or ns.InCombat() or ns.unlocked or ns.previewing
	if ns.overlayHost then
		ns.overlayHost:SetAlpha(visible and db.alpha or 0)
	end
	if ns.ccHost then
		ns.ccHost:SetAlpha(visible and 1 or 0)
	end
end

-- Put a whole set of settings in place; what t leaves out gets its default.
-- Written into the same table, because frames and LibDBIcon hold references
-- to it. Keys in ns.PRIVATE (Options.lua) are not settings and stay.
function ns.ReplaceSettings(t)
	local db = ns.db
	ns.EndMove("replace") -- first: it may still save the position of a frame being dragged
	for k in pairs(db) do
		if not ns.PRIVATE[k] then
			db[k] = nil
		end
	end
	for k, default in pairs(ns.DEFAULTS) do
		local v = t[k]
		if v == nil and k == "ssTrackGlow" and t.ssAlert == false then
			v = false -- older shared text: same rule as an older saved profile
		end
		if v == nil then
			v = default
		end
		db[k] = Copy(v)
	end
	ns.Run("minimap", ns.UpdateMinimap)
	ns.Rebuild()
	ns.Run("window", ns.SettingsReplaced)
end

-- Back to the defaults. Also drops what was measured or collected, but keeps
-- the other private keys. Out of combat only; true when done.
function ns.ResetSettings()
	if InCombatLockdown() then
		ns.Print("not in combat.")
		return false
	end
	if ns.StopProbe then
		ns.StopProbe() -- a running probe would save its data again at logout
	end
	local db = ns.db
	db.importUndo, db.farseerCD, db.probe, db.probeOn = nil, nil, nil, nil
	ns.ReplaceSettings({})
	ns.Print("settings reset.")
	return true
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")

local setupTimer = false -- the setup's wait after the first loading screen started

local BAR_EVENTS = {
	ACTIONBAR_SLOT_CHANGED = true,
	ACTIONBAR_PAGE_CHANGED = true,
	UPDATE_BONUS_ACTIONBAR = true,
	SPELLS_CHANGED = true,
	PLAYER_ENTERING_WORLD = true,
	UPDATE_MACROS = true,
}

frame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		-- a new install, whatever the class: the defaults below are saved for
		-- every class, so later "no settings" can't tell a new player apart
		if StormwatchDB == nil then
			StormwatchDB = { setupPending = true }
		elseif StormwatchDB == false then
			StormwatchDB = {}
		end
		-- before 1.6 the Stormstrike glow was on the buttons only: whoever
		-- switched it off does not want a new glow on the tracker either
		if StormwatchDB.ssTrackGlow == nil and StormwatchDB.ssAlert == false then
			StormwatchDB.ssTrackGlow = false
		end
		-- 1.1 saved the 5-stack sound as a kit ID: keep that choice
		if StormwatchDB.alertSound == nil and StormwatchDB.soundKit ~= nil then
			for _, snd in ipairs(ns.SOUNDS) do
				if snd.kit == StormwatchDB.soundKit then
					StormwatchDB.alertSound = snd.key
				end
			end
		end
		for k, v in pairs(ns.DEFAULTS) do
			if StormwatchDB[k] == nil then
				StormwatchDB[k] = Copy(v)
			end
		end
		ns.db = StormwatchDB
		for id in pairs(StormwatchDB.learnedIds or {}) do
			ns.MW_IDS[id] = true
		end
		self:UnregisterEvent("ADDON_LOADED")
	elseif event == "PLAYER_LOGIN" then
		-- other classes get nothing: no options, minimap button, events or timers
		if not ns.IsShaman() then
			return
		end
		ns.active = true
		ns.Run("options", ns.BuildOptions)
		ns.Run("minimap", ns.BuildMinimap)
		for e in pairs(BAR_EVENTS) do
			self:RegisterEvent(e)
		end
		self:RegisterEvent("PLAYER_REGEN_DISABLED")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		self:RegisterUnitEvent("UNIT_AURA", "player")
		ns.Rebuild()
	elseif event == "PLAYER_REGEN_DISABLED" then
		ns.Run("move end", ns.EndMove, "combat")
		ns.Run("shield number sample", ns.ShowShieldSample, false)
		ns.UpdateVisibility()
	elseif event == "UNIT_AURA" then
		ns.RefreshContainers("player")
		if not InCombatLockdown() then
			ns.Run("learn", ns.LearnMaelstrom)
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		FlushPending()
		ns.Run("learn", ns.LearnMaelstrom)
		ns.UpdateVisibility()
	elseif BAR_EVENTS[event] then
		-- the first-time setup, once the first loading screen is over (it closes
		-- the game's windows) and out of combat
		if event == "PLAYER_ENTERING_WORLD" and not setupTimer and ns.db.setupPending and ns.OpenSetupAtLogin then
			setupTimer = true
			C_Timer.After(1, function()
				ns.AfterCombat("setup", ns.OpenSetupAtLogin)
			end)
		end
		ns.ButtonsChanged()
	end
end)

--------------------------------------------------
-- Slash command
--------------------------------------------------
local function Status()
	local db = ns.db
	ns.Print("status:")
	ns.Print(
		("  game-driven overlay: %s"):format(
			not db.overlay and "off"
				or ns.overlayBuilt and "|cff00ff00built|r"
				or ("|cffff6060not built|r" .. (ns.nativeError and (" (" .. ns.nativeError .. ")") or ""))
		)
	)
	local n = 0
	for _ in pairs(ns.glowHosts or {}) do
		n = n + 1
	end
	ns.Print(
		("  Lightning Bolt buttons that will glow: %d (glow %s)"):format(ns.glowCount or 0, db.glow and "on" or "off")
	)
	ns.Print(("  glow drivers built: %d"):format(n))
	for _, a in ipairs(ns.READY) do
		ns.Print(
			("  %s buttons that glow when ready: %d (glow %s, sound %s%s)"):format(
				a.name,
				a.count,
				db[a.glowKey] and "on" or "off",
				db[a.soundKey] and "on" or "off",
				ns.ReadyKnown(a) and "" or ", not known"
			)
		)
	end
	ns.Print(
		("  Stormstrike glow on the tracker: %s"):format(
			not db.ssTrackGlow and "off"
				or ns.ssTrackGlow and "built"
				or "not built (tracker or its Stormstrike icon off)"
		)
	)
	ns.Print(("  Clearcasting alert: %s"):format(db.cc and (ns.ccBuilt and "built" or "not built") or "off"))
	local ids = {}
	for id in pairs(ns.MW_IDS) do
		ids[#ids + 1] = tostring(id)
	end
	table.sort(ids)
	ns.Print("  watching Maelstrom IDs: " .. table.concat(ids, ", "))
	local id, stacks = ns.FindMaelstrom()
	if id then
		ns.Print(
			("  Maelstrom Weapon right now: %s stacks, spell ID %d%s"):format(
				tostring(stacks),
				id,
				ns.MW_IDS[id] and "" or " |cffff6060(NOT watched)|r"
			)
		)
	elseif InCombatLockdown() then
		ns.Print("  Maelstrom Weapon right now: hidden by the game in combat")
	else
		ns.Print("  Maelstrom Weapon right now: not on you")
	end
	local built = {}
	for _, holder in ipairs(ns.trackIcons or {}) do
		built[#built + 1] = holder.def.key .. (holder.container and "" or " (|cffff6060failed|r)")
	end
	ns.Print("  tracker icons: " .. (not db.tracker and "off" or #built > 0 and table.concat(built, ", ") or "none"))
	local shieldError = ns.initErrors.shieldNumber or ns.shieldError
	ns.Print(
		("  shield number: %s"):format(
			not db.shieldNumber and "off"
				or not ns.HasCountFormatter() and "|cffff6060not possible in this client|r"
				or ns.shieldBuilt and not shieldError and ("built" .. (ns.shieldHost.colored == false and " (one color)" or ""))
				or ("|cffff6060not built|r" .. (shieldError and (" (" .. shieldError .. ")") or ""))
		)
	)
	ns.Print("  weapon enchants: " .. ns.EnchantStatus())
	for key, err in pairs(ns.initErrors or {}) do
		ns.Print(("  |cffff6060slot '%s' failed to build:|r %s"):format(key, err))
	end
	if ns.lastError then
		ns.Print("  last error: " .. ns.lastError)
	end
end

SLASH_STORMWATCH1 = "/stormwatch"
SLASH_STORMWATCH2 = "/swatch" -- "/sw" is Blizzard's stopwatch
SlashCmdList.STORMWATCH = function(msg)
	msg = (msg or ""):lower():match("^%s*(.-)%s*$")
	if not ns.active then
		ns.Print("only runs on shamans.")
		return
	end
	if msg == "test" then
		ns.Preview(5)
	elseif msg == "unlock" or msg == "move" then
		ns.SetUnlocked(true)
	elseif msg == "lock" then
		ns.SetUnlocked(false)
	elseif msg == "auras" then
		ns.DumpAuras()
	elseif msg == "status" then
		Status()
	elseif msg == "probe" or msg == "probe on" or msg == "probe off" then
		if ns.RunProbe then
			ns.RunProbe(msg:match("^probe (%a+)$"))
		end
	elseif msg == "reset" then
		ns.ResetSettings()
	elseif msg == "" or msg == "settings" or msg == "config" or msg == "options" then
		ns.OpenOptions()
	else
		ns.Print("/swatch  settings | /swatch test | unlock | lock | status | auras | reset")
	end
end

function Stormwatch_OnAddonCompartmentClick()
	if not ns.active then
		ns.Print("only runs on shamans.")
		return
	end
	ns.OpenOptions()
end
