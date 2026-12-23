-- What can be set: every setting, the pages of the settings window (Window.lua)
-- and the one button left in the game's own menu (Esc > Options > AddOns).
local _, ns = ...

-- Saved, but not settings: kept when the settings are replaced (ns.ReplaceSettings)
-- and never shared with other players
ns.PRIVATE = {
	minimap = true, -- LibDBIcon's table
	learnedIds = true, -- Maelstrom Weapon IDs learned on this client
	farseerCD = true, -- cooldown seen on this character
	probe = true,
	probeOn = true,
	windowPoint = true, -- where the settings window was left
	-- names kept for the first-time setup and for undoing an import
	setupPending = true,
	importUndo = true,
}

--------------------------------------------------
-- SETTINGS
--------------------------------------------------
-- key -> { label, tip, note, kind, apply, check, ... }
--   tip    tooltip; note = the small line under the label
--   kind   "toggle", "slider" (lo, hi, step, fmt), "choice" (choices), "color",
--          or "point" / "points" (positions, set by moving frames)
--   apply  runs with the new value after it is saved
--   check  returns the value to save (numbers are clamped), or nil for a bad one
ns.SETTINGS = {}

-- { value, text } pairs of a "choice"; a function when the list can grow
function ns.Choices(s)
	return type(s.choices) == "function" and s.choices() or s.choices
end

local function Finite(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local ANCHORS = {}
for _, a in ipairs({
	"TOPLEFT",
	"TOP",
	"TOPRIGHT",
	"LEFT",
	"CENTER",
	"RIGHT",
	"BOTTOMLEFT",
	"BOTTOM",
	"BOTTOMRIGHT",
}) do
	ANCHORS[a] = true
end

local function CheckPoint(v)
	if type(v) == "table" and ANCHORS[v[1]] and ANCHORS[v[3]] and Finite(v[4]) and Finite(v[5]) then
		return { v[1], "UIParent", v[3], v[4], v[5] }
	end
end

local CHECK = {
	toggle = function(_, v)
		if type(v) == "boolean" then
			return v
		end
	end,
	slider = function(s, v)
		if Finite(v) then
			return math.max(s.lo, math.min(s.hi, v))
		end
	end,
	choice = function(s, v)
		for _, ch in ipairs(ns.Choices(s)) do
			if ch[1] == v then
				return v
			end
		end
	end,
	color = function(_, v)
		if type(v) == "string" and #v == 8 and not v:find("%X") then
			return v
		end
	end,
	point = function(_, v)
		return CheckPoint(v)
	end,
	points = function(_, v)
		if type(v) ~= "table" then
			return nil
		end
		local out = {}
		for key in pairs(ns.TRACKER) do
			out[key] = CheckPoint(v[key])
		end
		return out
	end,
}

local function Add(key, kind, s)
	s.kind = kind
	s.check = s.check or function(v)
		return CHECK[kind](s, v)
	end
	ns.SETTINGS[key] = s
end

-- What a change does. Settings that need new frames rebuild them (after combat)
local function Rebuild()
	ns.Rebuild()
end
local function Visibility()
	ns.UpdateVisibility()
end
local function Reminders()
	ns.QueueReminders()
end
local function Sample()
	ns.SampleReminder() -- every text setting shows a sample for a few seconds
end
-- picking a sound plays it once, so the choice can be heard
local function Hear(value)
	if not InCombatLockdown() then
		ns.PlaySoundEntry(value)
	end
end

local function Toggle(key, label, tip, apply, note)
	Add(key, "toggle", { label = label, tip = tip, apply = apply, note = note })
end
local function Slider(key, label, range, fmt, apply, tip)
	Add(key, "slider", {
		label = label,
		tip = tip,
		lo = range[1],
		hi = range[2],
		step = range[3],
		fmt = fmt,
		apply = apply,
	})
end
local function Choice(key, label, choices, apply, tip, check)
	Add(key, "choice", { label = label, tip = tip, choices = choices, apply = apply, check = check })
end

local function KeyNames(list)
	local out = {}
	for i, e in ipairs(list) do
		out[i] = { e.key, e.name }
	end
	return out
end
local sounds = KeyNames(ns.SOUNDS)

-- Maelstrom Weapon
Toggle(
	"overlay",
	"Stack overlay",
	"The image that fills in with every Maelstrom Weapon stack, with its number and time bar. The Lightning Bolt glow and the sound have their own switches.",
	Rebuild
)
Slider("showFrom", "Show from", { 1, 5, 1 }, "%d stacks", Rebuild, "The overlay stays hidden below this many stacks.")
Toggle("pulse", "Pulse at 5 stacks", nil, Rebuild)
Toggle("showCount", "Stack number", nil, Rebuild)
Toggle("durationBar", "Time left bar", "A thin bar under the overlay with the buff's time left.", Rebuild)
Slider("scale", "Size", { 0.5, 2, 0.05 }, "%.2f", Rebuild)
Slider("alpha", "Opacity", { 0.2, 1, 0.05 }, "%.2f", Visibility)
Toggle("hideOOC", "Only show in combat", nil, Rebuild, "Overlay and Clearcasting")
Toggle(
	"glow",
	"Glow Lightning Bolt",
	"Glows every Lightning Bolt button at 5 stacks.",
	Rebuild,
	"Blizzard bars, ElvUI, Bartender4, Dominos"
)
Choice("glowStyle", "Glow style", {
	{ "proc", "Blizzard proc animation" },
	{ "ring", "Classic ring" },
}, Rebuild, "Also used for the ready alerts.")
Toggle("sound", "Play a sound", "Plays when you reach 5 stacks.")
Choice("alertSound", "Sound", sounds, Hear, "Plays when you reach 5 stacks.")

-- Stormstrike
Toggle(
	"ssAlert",
	"Glow when ready",
	"Glows every Stormstrike button. Uses the glow style from the Maelstrom page.",
	Rebuild,
	"In combat, while it is off cooldown"
)
Toggle(
	"ssIgnoreGCD",
	"Ignore the global cooldown",
	"With Glow when ready on, check Stormstrike's own cooldown even during the global cooldown. This only affects action buttons.",
	ns.UpdateSSGlows,
	"Glow as soon as Stormstrike's own cooldown ends"
)
Toggle(
	"ssTrackGlow",
	"Glow the tracker icon",
	"Glows the Stormstrike icon of the tracker while Stormstrike is ready. Needs that icon on and an enemy selected.",
	function()
		-- switched off in a fight: the glow goes now, the rebuild after combat
		ns.Run("stormstrike", ns.UpdateSSGlows)
		Rebuild()
	end,
	"In combat, while it is off cooldown"
)
Toggle("ssSound", "Play a sound", "Plays in combat when Stormstrike comes off cooldown.")
Choice("ssSoundName", "Sound", sounds, Hear)

-- Shocks
Toggle(
	"shockAlert",
	"Glow when ready",
	"Glows every Earth, Flame and Frost Shock button, as they share one cooldown. Uses the glow style from the Maelstrom page.",
	Rebuild,
	"In combat, while they are off cooldown"
)
Toggle(
	"shockIgnoreGCD",
	"Ignore the global cooldown",
	"With Glow when ready on, check the shocks' own cooldown even during the global cooldown.",
	ns.UpdateSSGlows,
	"Glow as soon as the shocks' own cooldown ends"
)
Toggle("shockSound", "Play a sound", "Plays in combat when your shocks come off cooldown.")
Choice("shockSoundName", "Sound", sounds, Hear)

-- Tracker icons
Toggle("tracker", "Show tracker icons", "The icon bar and the icons you moved off it.", Rebuild)
Choice("trackLayout", "Layout", {
	{ "horizontal", "One row" },
	{ "vertical", "One column" },
	{ "separate", "Every icon on its own" },
}, Rebuild, "On its own, every icon gets its own place. Click Move frames to drag them.")
Slider("iconSize", "Icon size", { 24, 64, 2 }, "%d", Rebuild)
Toggle("expireAlert", "Highlight icons that run out", "The icon grows and pulses while it is about to expire.", Rebuild)
-- Only where the game can format the count, with or without colors.
Toggle(
	"shieldNumber",
	"Big charge number",
	"Your Lightning or Water Shield charges in big digits. White at 3 or more, yellow at 2 and orange at 1 when supported. Otherwise the number is white. Also shows with the tracker icons off.",
	Rebuild,
	"Colors show when charges run low, if supported"
)
Slider("shieldSize", "Number size", { 24, 96, 2 }, "%d", Rebuild)
ns.SETTINGS.shieldNumber.offered = ns.HasCountFormatter
ns.SETTINGS.shieldSize.offered = ns.HasCountFormatter
local function Icon(key, what, tip)
	local def = ns.TRACKER[key]
	Toggle(def.opt, def.name, tip, Rebuild)
	Toggle(
		"trackFree_" .. key,
		"Move " .. what .. " separately",
		'Takes the icon off the bar so you can place it on its own with Move frames. Always on with the layout "Every icon on its own".',
		Rebuild
	)
end
Icon(
	"flameShock",
	"Flame Shock",
	"Border: yellow at half its time left, orange at a quarter, red when it is not on the target."
)
Icon(
	"stormstrike",
	"the Stormstrike debuff",
	"+20% on your next Lightning Bolt or Earth Shock: cast the 5-stack Bolt inside it."
)
Icon("shield", "the shield", "Border: yellow at 2 charges, orange at 1, red when the shield is gone.")
Icon("farseer", "Rage of the Farseer", "Buff time while active, then its cooldown.")
Icon(
	"flurry",
	"Flurry",
	"Shows the Flurry buff and its charges while an enemy is selected. Only with the Flurry talent."
)
Icon(
	"impStormstrike",
	"Improved Stormstrike",
	"Shows the Improved Stormstrike buff while an enemy is selected. Only with the talent."
)

-- Clearcasting
Toggle(
	"cc",
	"Clearcasting alert",
	"Elemental Focus: best spent on Fire Nova.",
	Rebuild,
	"Your next damage spell costs no mana"
)
Slider("ccScale", "Size", { 0.5, 2, 0.05 }, "%.2f", Rebuild)

-- Reminders
local function CombatReminders()
	ns.AfterCombat("shield warning", ns.BuildShieldWarning)
	ns.QueueReminders()
end

Toggle(
	"reminders",
	"Shield and weapon reminders",
	nil,
	ns.SetRemindersEnabled,
	"Missing shield or imbue, or an imbue about to expire"
)
Toggle(
	"remindCombatOnly",
	"Only show in combat",
	"Show reminders in combat instead of before a pull. Hidden buff information can limit these checks.",
	CombatReminders
)
Toggle(
	"remindShieldContinuous",
	"Keep shield reminder active during combat",
	"Show the warning whenever your shield is missing, including after the last charge is used. Uses your chosen text effect.",
	CombatReminders,
	"Requires Only show in combat"
)
Toggle(
	"remindAfterCombat",
	"Also show for 10 seconds after combat",
	"With Only show in combat on, keep checking for missing buffs for 10 seconds after each fight.",
	Reminders,
	"Requires Only show in combat"
)
Slider("imbueWarn", "Warn when the imbue has less than", { 1, 15, 1 }, "%d min", Reminders)
Slider("remindSize", "Text size", { 12, 64, 1 }, "%d", Sample)
Choice(
	"remindFont",
	"Font",
	ns.FontChoices,
	Sample,
	"Fonts from ElvUI and other addons that share theirs are listed too.",
	function(v)
		-- a shared font can be missing for now (its addon is off): the choice is kept
		if type(v) == "string" and v:find("^lsm:.") then
			return v
		end
		return CHECK.choice({ choices = KeyNames(ns.FONTS) }, v)
	end
)
Choice("remindOutline", "Outline", {
	{ "NONE", "None" },
	{ "OUTLINE", "Thin" },
	{ "THICKOUTLINE", "Thick" },
}, Sample)
Add("remindColor", "color", {
	label = "Color: missing",
	tip = "A shield or weapon imbue is missing.",
	apply = Sample,
})
Add("remindWarnColor", "color", {
	label = "Color: running out",
	tip = "A weapon imbue is about to run out.",
	apply = Sample,
})
Choice("remindEffect", "Effect", KeyNames(ns.REMIND_EFFECTS), Sample)
Slider("remindSpeed", "Effect speed", { 0.25, 2, 0.25 }, "%.2f per second", Sample)

-- General
Toggle("minimapIcon", "Minimap button", "Left click: settings. Right click: move frames.", function()
	ns.UpdateMinimap()
end)

-- Without a row: positions, and values no control ever changed
ns.NO_ROW = {}
local function Hidden(key, kind, s)
	s.apply = Rebuild
	Add(key, kind, s)
	ns.NO_ROW[key] = true
end
Hidden("point", "point", { label = "Overlay position" })
Hidden("ccPoint", "point", { label = "Clearcasting position" })
Hidden("trackPoint", "point", { label = "Tracker bar position" })
Hidden("trackPoints", "points", { label = "Separate icon positions" })
Hidden("remindPoint", "point", { label = "Reminder position" })
Hidden("shieldPoint", "point", { label = "Shield number position" })
Hidden("width", "slider", { label = "Overlay width", lo = 32, hi = 1024, step = 1, fmt = "%d" })
Hidden("height", "slider", { label = "Overlay height", lo = 16, hi = 1024, step = 1, fmt = "%d" })
Hidden("trackBarLayout", "choice", {
	label = "Last bar layout",
	choices = { { "horizontal", "One row" }, { "vertical", "One column" } },
})

-- Save one setting and let it take effect
function ns.ChangeSetting(key, value)
	local s = ns.SETTINGS[key]
	value = s.check(value)
	if value == nil or value == ns.db[key] then
		return
	end
	ns.db[key] = value
	if s.apply then
		ns.Run("setting " .. key, s.apply, value)
	end
	ns.Run("window", ns.RefreshWindow)
	if ns.RefreshSetup then
		ns.Run("setup", ns.RefreshSetup)
	end
end

-- Settings as text (Share.lua) needs the game's encoder
local function CanShare()
	return ns.CanShare()
end
local function ShareNote()
	if not ns.CanShare() then
		return "Not possible in this game client"
	end
end

--------------------------------------------------
-- PAGES
--------------------------------------------------
-- rows: a setting's key, { header }, { key, label, auditionCurrent } (a setup
-- setting with custom presentation), or { label, button, onClick }, where
-- noCombat disables the button in combat, and enabled() while it returns false;
-- note can be a function. A row (or setting) with offered()
-- is left out while that returns false.
-- The page's diamond is lit while one of onKeys is on (and mainKey, when the
-- page has a switch above them all), or one of ownKeys, which mainKey does not
-- switch off. No onKeys: no diamond.
ns.PAGES = {
	{
		key = "maelstrom",
		name = "Maelstrom",
		onKeys = { "overlay", "glow", "sound" },
		rows = {
			"overlay",
			"showFrom",
			"pulse",
			"showCount",
			"durationBar",
			"scale",
			"alpha",
			"hideOOC",
			{ header = "At 5 stacks" },
			"glow",
			"glowStyle",
			"sound",
			"alertSound",
		},
	},
	{
		key = "stormstrike",
		name = "Ready alerts",
		onKeys = { "ssAlert", "ssTrackGlow", "ssSound", "shockAlert", "shockSound" },
		rows = {
			{ header = "Stormstrike" },
			"ssAlert",
			"ssIgnoreGCD",
			"ssTrackGlow",
			"ssSound",
			"ssSoundName",
			{ header = "Shocks" },
			"shockAlert",
			"shockIgnoreGCD",
			"shockSound",
			"shockSoundName",
		},
	},
	{
		key = "tracker",
		name = "Tracker icons",
		mainKey = "tracker",
		onKeys = {},
		ownKeys = { "shieldNumber" },
		rows = { "tracker", "trackLayout", "iconSize", "expireAlert", { header = "Icons" } },
	},
	{ key = "clearcasting", name = "Clearcasting", onKeys = { "cc" }, rows = { "cc", "ccScale" } },
	{
		key = "reminders",
		name = "Reminders",
		onKeys = { "reminders" },
		rows = {
			"reminders",
			"remindCombatOnly",
			"remindShieldContinuous",
			"remindAfterCombat",
			"imbueWarn",
			{ header = "Text" },
			"remindSize",
			"remindFont",
			"remindOutline",
			"remindColor",
			"remindWarnColor",
			"remindEffect",
			"remindSpeed",
		},
	},
	{
		key = "general",
		name = "General",
		rows = {
			"minimapIcon",
			{ header = "Settings as text" },
			{
				label = "Copy your settings to share them",
				button = "Export",
				note = ShareNote,
				enabled = CanShare,
				onClick = function()
					ns.ShowExport()
				end,
			},
			{
				label = "Paste settings from someone else",
				button = "Import",
				note = ShareNote,
				noCombat = true,
				enabled = CanShare,
				onClick = function()
					ns.ShowImport()
				end,
			},
			{
				label = "Go back to the settings from before the last import",
				button = "Undo import",
				noCombat = true,
				enabled = function()
					return ns.CanUndoImport()
				end,
				onClick = function()
					ns.AskUndoImport()
				end,
			},
			{ header = "Start over" },
			{
				label = "Run the first-time setup again",
				button = "Open setup",
				noCombat = true,
				onClick = function()
					ns.OpenSetup()
				end,
			},
			{
				label = "Reset all settings",
				button = "Reset",
				noCombat = true,
				onClick = function()
					ns.AskReset()
				end,
			},
		},
	},
}
for _, page in ipairs(ns.PAGES) do
	if page.key == "tracker" then
		for _, def in ipairs(ns.TRACKERS) do
			page.onKeys[#page.onKeys + 1] = def.opt
			page.rows[#page.rows + 1] = def.opt
			page.rows[#page.rows + 1] = "trackFree_" .. def.key
		end
		page.rows[#page.rows + 1] = { header = "Shield number", offered = ns.HasCountFormatter }
		page.rows[#page.rows + 1] = "shieldNumber"
		page.rows[#page.rows + 1] = "shieldSize"
	end
end

-- Is this row (a key or a table) on the page now?
function ns.Offered(entry)
	local s = type(entry) == "table" and (entry.key and ns.SETTINGS[entry.key] or entry) or ns.SETTINGS[entry]
	return not s.offered or s.offered() == true
end

-- Can anything on this page show or play?
function ns.PageLit(page)
	local db = ns.db
	for _, key in ipairs(page.ownKeys or {}) do
		if db[key] and ns.Offered(key) then
			return true
		end
	end
	if page.mainKey and not db[page.mainKey] then
		return false
	end
	for _, key in ipairs(page.onKeys or {}) do
		if db[key] then
			return true
		end
	end
	return false
end

--------------------------------------------------
-- THE GAME'S OPTIONS MENU
--------------------------------------------------
function ns.BuildOptions()
	if not (Settings and Settings.RegisterVerticalLayoutCategory and CreateSettingsButtonInitializer) then
		return
	end
	local category, layout = Settings.RegisterVerticalLayoutCategory("Stormwatch")
	layout:AddInitializer(CreateSettingsButtonInitializer("Stormwatch settings", "Open Stormwatch", function()
		-- Open on top in combat or while the player has pending game settings.
		if SettingsPanel and not InCombatLockdown() and not SettingsPanel:HasUnappliedSettings() then
			SettingsPanel:Close(true)
		end
		ns.OpenOptions()
	end, "Opens the Stormwatch window. You can also left-click the minimap button or type /swatch.", true))
	Settings.RegisterAddOnCategory(category)
end

function ns.OpenOptions()
	ns.Run("window", ns.ShowWindow)
end
