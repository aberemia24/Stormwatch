-- Settings panel (Esc > Options > AddOns > Stormwatch)
local _, ns = ...

local category

function ns.BuildOptions()
	if not (Settings and Settings.RegisterVerticalLayoutCategory) then
		return
	end
	local db = ns.db
	local layout
	category, layout = Settings.RegisterVerticalLayoutCategory("Stormwatch")

	local function OnChange()
		ns.Rebuild()
	end

	local function Button(name, text, onClick, tip)
		if layout and CreateSettingsButtonInitializer then
			layout:AddInitializer(CreateSettingsButtonInitializer(name, text, onClick, tip, true))
		end
	end

	local function Header(name)
		if layout and CreateSettingsListSectionHeaderInitializer then
			layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
		end
	end

	local function Check(key, name, tip, onChange)
		local s = Settings.RegisterAddOnSetting(
			category,
			"Stormwatch_" .. key,
			key,
			db,
			Settings.VarType.Boolean,
			name,
			ns.DEFAULTS[key]
		)
		s:SetValueChangedCallback(onChange or OnChange)
		Settings.CreateCheckbox(category, s, tip)
	end

	-- settings that need no new frames: apply them without a rebuild
	local function Visibility()
		ns.UpdateVisibility()
	end
	local function Reminders()
		ns.QueueReminders()
	end
	local function Nothing() end

	local function Slider(key, name, lo, hi, step, fmt, tip, onChange)
		local s = Settings.RegisterAddOnSetting(
			category,
			"Stormwatch_" .. key,
			key,
			db,
			Settings.VarType.Number,
			name,
			ns.DEFAULTS[key]
		)
		s:SetValueChangedCallback(onChange or OnChange)
		local o = Settings.CreateSliderOptions(lo, hi, step)
		o:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v)
			return fmt:format(v)
		end)
		Settings.CreateSlider(category, s, o, tip)
	end

	local function Dropdown(key, name, choices, tip, onChange)
		local s = Settings.RegisterAddOnSetting(
			category,
			"Stormwatch_" .. key,
			key,
			db,
			type(ns.DEFAULTS[key]) == "number" and Settings.VarType.Number or Settings.VarType.String,
			name,
			ns.DEFAULTS[key]
		)
		s:SetValueChangedCallback(onChange or OnChange)
		local function Options()
			local c = Settings.CreateControlTextContainer()
			for _, ch in ipairs(type(choices) == "function" and choices() or choices) do
				c:Add(ch[1], ch[2])
			end
			return c:GetData()
		end
		Settings.CreateDropdown(category, s, Options, tip)
	end

	local function Color(key, name, tip, onChange)
		if not Settings.CreateColorSwatch then
			return
		end
		local s = Settings.RegisterAddOnSetting(
			category,
			"Stormwatch_" .. key,
			key,
			db,
			Settings.VarType.String,
			name,
			ns.DEFAULTS[key]
		)
		s:SetValueChangedCallback(onChange or OnChange)
		Settings.CreateColorSwatch(category, s, tip)
	end

	Button(
		"Move frames",
		"Unlock / Lock",
		function()
			ns.SetUnlocked(not ns.unlocked)
		end,
		"Unlock to drag the overlay, the tracker icons (the bar and each icon you move separately), the Clearcasting alert and the reminder text. Click again to lock."
	)
	Button("Preview", "Test 5 s", function()
		ns.Preview(5)
	end, "Shows the 5-stack look, the Lightning Bolt and Stormstrike glows and plays the 5-stack sound.")
	Check("minimapIcon", "Minimap button", "Left click: options. Right click: move frames.", function()
		ns.UpdateMinimap()
	end)

	Header("Maelstrom Weapon")
	Check(
		"glow",
		"Glow Lightning Bolt at 5 stacks",
		"Glows every Lightning Bolt button (Blizzard bars, ElvUI, Bartender4, Dominos)."
	)
	Dropdown("glowStyle", "Glow style", { { "proc", "Blizzard proc animation" }, { "ring", "Classic ring" } })
	Slider("showFrom", "Show the overlay from", 1, 5, 1, "%d stacks")
	Check("pulse", "Pulse at 5 stacks")
	Check("showCount", "Show the stack number")
	Check("durationBar", "Show the buff's time left", "A thin bar under the overlay.")
	Check("hideOOC", "Only show in combat")
	Slider("scale", "Overlay size", 0.5, 2, 0.05, "%.2f")
	Slider("alpha", "Overlay opacity", 0.2, 1, 0.05, "%.2f", nil, Visibility)
	Check("sound", "Sound at 5 stacks", nil, Nothing)
	local sounds = {}
	for _, snd in ipairs(ns.SOUNDS) do
		sounds[#sounds + 1] = { snd.key, snd.name }
	end
	-- picking a sound plays it once, so the choice can be heard
	local function Hear(_, value)
		if not InCombatLockdown() then
			ns.PlaySoundEntry(value)
		end
	end
	Dropdown("alertSound", "Sound", sounds, "Plays when you reach 5 stacks.", Hear)
	Check(
		"cc",
		"Clearcasting alert",
		"Elemental Focus: your next damage spell costs no mana (best spent on Fire Nova)."
	)
	Slider("ccScale", "Clearcasting alert size", 0.5, 2, 0.05, "%.2f")

	Header("Stormstrike")
	Check(
		"ssAlert",
		"Glow Stormstrike when it is ready",
		"In combat, glows every Stormstrike button while it is off cooldown. Uses the glow style above."
	)
	Check("ssSound", "Sound when Stormstrike is ready", "Plays in combat when Stormstrike comes off cooldown.", Nothing)
	Dropdown("ssSoundName", "Stormstrike sound", sounds, nil, Hear)

	Header("Tracker icons")
	Dropdown("trackLayout", "Layout", {
		{ "horizontal", "One row" },
		{ "vertical", "One column" },
		{ "separate", "Every icon on its own" },
	}, "On its own, an icon is dragged separately while the frames are unlocked.")
	local function Free(key, what)
		Check(
			"trackFree_" .. key,
			"Move " .. what .. " separately",
			'Takes the icon off the bar so you can drag it on its own while the frames are unlocked. Always on with the layout "Every icon on its own".'
		)
	end
	Check(
		"trackFlameShock",
		"Track Flame Shock on the target",
		"Border: yellow at half its time left, orange at a quarter, red when it is not on the target."
	)
	Free("flameShock", "Flame Shock")
	Check(
		"trackStormstrike",
		"Track the Stormstrike debuff",
		"+20% on your next Lightning Bolt or Earth Shock: cast the 5-stack Bolt inside it."
	)
	Free("stormstrike", "Stormstrike debuff")
	Check(
		"trackShield",
		"Track Lightning / Water Shield",
		"Border: yellow at 2 charges, orange at 1, red when the shield is gone."
	)
	Free("shield", "the shield")
	Check("trackFarseer", "Track Rage of the Farseer", "Buff time while active, then its cooldown.")
	Free("farseer", "Rage of the Farseer")
	Check(
		"trackFlurry",
		"Track Flurry",
		"Shows the Flurry buff and its charges while an enemy is selected. Only with the Flurry talent."
	)
	Free("flurry", "Flurry")
	Check(
		"trackImpStormstrike",
		"Track Improved Stormstrike",
		"Shows the Improved Stormstrike buff while an enemy is selected. Only with the talent."
	)
	Free("impStormstrike", "Improved Stormstrike")
	Slider("iconSize", "Tracker icon size", 24, 64, 2, "%d")
	Check("expireAlert", "Highlight icons that run out", "The icon grows and pulses while it is about to expire.")
	Header("Reminders")
	Check(
		"reminders",
		"Pre-pull reminders",
		"Out of combat: missing shield, missing or expiring weapon imbue.",
		Reminders
	)
	Slider("imbueWarn", "Warn when the imbue has less than", 1, 15, 1, "%d min", nil, Reminders)
	-- every text setting shows a sample for a few seconds
	local function Sample()
		ns.Run("reminder sample", ns.SampleReminder)
	end
	Button("Reminder text", "Show a sample", function()
		if InCombatLockdown() then
			ns.Print("the sample works out of combat.")
			return
		end
		Sample()
	end, "Shows the reminder text for 5 seconds. Out of combat only.")
	Slider("remindSize", "Text size", 12, 64, 1, "%d", nil, Sample)
	Dropdown(
		"remindFont",
		"Font",
		ns.FontChoices,
		"Fonts from ElvUI and other addons that share theirs are listed too.",
		Sample
	)
	Dropdown("remindOutline", "Outline", {
		{ "NONE", "None" },
		{ "OUTLINE", "Thin" },
		{ "THICKOUTLINE", "Thick" },
	}, nil, Sample)
	Color("remindColor", "Color: missing", "A shield or weapon imbue is missing.", Sample)
	Color("remindWarnColor", "Color: running out", "A weapon imbue is about to run out.", Sample)
	local effects = {}
	for _, e in ipairs(ns.REMIND_EFFECTS) do
		effects[#effects + 1] = { e.key, e.name }
	end
	Dropdown("remindEffect", "Text effect", effects, nil, Sample)
	Slider("remindSpeed", "Effect speed", 0.25, 2, 0.25, "%.2f per second", nil, Sample)

	Settings.RegisterAddOnCategory(category)
end

function ns.OpenOptions()
	if category and Settings.OpenToCategory then
		Settings.OpenToCategory(category:GetID())
	else
		ns.Print("/swatch test | unlock | lock | status | reset")
	end
end
