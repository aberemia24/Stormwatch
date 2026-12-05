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
			for _, ch in ipairs(choices) do
				c:Add(ch[1], ch[2])
			end
			return c:GetData()
		end
		Settings.CreateDropdown(category, s, Options, tip)
	end

	Button(
		"Move frames",
		"Unlock / Lock",
		function()
			ns.SetUnlocked(not ns.unlocked)
		end,
		"Unlock to drag the overlay, the tracker icons, the Clearcasting alert and the reminder text. Click again to lock."
	)
	Button("Preview", "Test 5 s", function()
		ns.Preview(5)
	end, "Shows the 5-stack look, the glow and plays the sound.")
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
		sounds[#sounds + 1] = { snd.id, snd.name }
	end
	Dropdown("soundKit", "Sound", sounds, nil, Nothing)
	Check(
		"cc",
		"Clearcasting alert",
		"Elemental Focus: your next damage spell costs no mana (best spent on Fire Nova)."
	)
	Slider("ccScale", "Clearcasting alert size", 0.5, 2, 0.05, "%.2f")

	Header("Tracker icons")
	Check(
		"trackFlameShock",
		"Track Flame Shock on the target",
		"Border: yellow at half its time left, orange at a quarter, red when it is not on the target."
	)
	Check(
		"trackStormstrike",
		"Track the Stormstrike debuff",
		"+20% on your next Lightning Bolt or Earth Shock: cast the 5-stack Bolt inside it."
	)
	Check(
		"trackShield",
		"Track Lightning / Water Shield",
		"Border: yellow at 2 charges, orange at 1, red when the shield is gone."
	)
	Check("trackFarseer", "Track Rage of the Farseer", "Buff time while active, then its cooldown.")
	Check(
		"trackFlurry",
		"Track Flurry",
		"Shows the Flurry buff and its charges while an enemy is selected. Only with the Flurry talent."
	)
	Check(
		"trackImpStormstrike",
		"Track Improved Stormstrike",
		"Shows the Improved Stormstrike buff while an enemy is selected. Only with the talent."
	)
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

	Settings.RegisterAddOnCategory(category)
end

function ns.OpenOptions()
	if category and Settings.OpenToCategory then
		Settings.OpenToCategory(category:GetID())
	else
		ns.Print("/swatch test | unlock | lock | status | reset")
	end
end
