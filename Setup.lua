-- The first-time setup: three steps over what matters most (what shows, what
-- plays, where it goes). Every choice is saved at once, like in the settings
-- window, so an interrupted setup keeps what was chosen.
-- It opens by itself only while setupPending is set (a new install, see
-- Core.lua), on a shaman, out of combat. Finish, Skip, X and Esc clear the flag;
-- a fight and move mode only put it away. Nothing is built until it opens.
local _, ns = ...

local WIDTH, HEIGHT = 960, 660
local TOP, FOOT, PAD, STAGE = 56, 52, 60, 180
local COLUMN = (WIDTH - 2 * PAD) / 2

local STEPS = {
	{
		title = "What do you want to see?",
		next = "Next: sounds",
		preview = true,
		columns = {
			{
				{ key = "overlay", label = "Maelstrom overlay" },
				{ key = "glow", label = "Lightning Bolt glow" },
				{ key = "ssAlert", label = "Stormstrike glow" },
				{ key = "shockAlert", label = "Shock glow" },
				{ key = "tracker", label = "Tracker icons" },
			},
			{
				{ key = "ssTrackGlow", label = "Stormstrike glow on the tracker" },
				{ key = "cc", label = "Clearcasting alert" },
				{ key = "reminders", label = "Pre-pull reminders" },
				{ key = "shieldNumber", label = "Big shield number" },
			},
		},
	},
	{
		title = "What do you want to hear?",
		text = "Picking a sound plays it once.",
		next = "Next: placing",
		columns = {
			{
				{ header = "At 5 Maelstrom Weapon stacks" },
				"sound",
				{ key = "alertSound", auditionCurrent = true },
				{ header = "When Stormstrike is ready" },
				"ssSound",
				{ key = "ssSoundName", auditionCurrent = true },
			},
			{
				{ header = "When your shocks are ready" },
				"shockSound",
				{ key = "shockSoundName", auditionCurrent = true },
			},
		},
	},
	{
		title = "Where should it go?",
		text = "Click Move frames to show a box for each enabled frame. Drag a box or select it and use the arrow keys. Click Done to return here.",
		next = "Finish",
		columns = {
			{
				{
					label = "Move enabled frames",
					button = "Move frames",
					noCombat = true,
					onClick = function()
						ns.SetUnlocked(true)
					end,
				},
			},
		},
	},
}

local setup -- nil until it first opens
local backAfterMove = false

-- Where the player can open it again
local function Again()
	return ns.db.setupPending and "It opens again at your next login."
		or "Open it again from General in the settings (/swatch)."
end

-- Finish, Skip, X and Esc: the only ways that end the setup for good. Any
-- other hide (a fight, move mode, a loading screen, the settings window)
-- keeps the flag.
local function Leave(msg)
	ns.db.setupPending = nil
	backAfterMove = false
	setup:Hide()
	if msg then
		ns.Print(msg)
	end
end

local function GoTo(i)
	setup.step = i
	local step = STEPS[i]
	for n, s in ipairs(setup.steps) do
		s:SetShown(n == i)
	end
	setup.title:SetText(step.title)
	setup.sub:SetText(("Step %d of %d. You can change all of this later."):format(i, #STEPS))
	setup.text:SetText(step.text or "")
	setup.stage:SetShown(step.preview == true)
	setup.back:SetShown(i > 1)
	setup.go.label:SetText(step.next)
	ns.RefreshSetup()
end

local function BuildStep(i, step)
	local body = CreateFrame("Frame", nil, setup)
	body:Hide()
	body:SetPoint("TOPLEFT", PAD - 20, -TOP - (step.preview and 90 + STAGE + 8 or 160))
	body:SetPoint("BOTTOMRIGHT", -(PAD - 20), FOOT + 2)
	body.lists = {}
	local width = #step.columns == 1 and WIDTH - 2 * PAD + 40 or COLUMN + 20
	for c, rows in ipairs(step.columns) do
		local list = CreateFrame("Frame", nil, body)
		list:SetPoint("TOPLEFT", (c - 1) * (COLUMN + 20), 0)
		ns.UI.BuildRows(list, { rows = rows }, width)
		for _, b in ipairs(list.noCombat) do
			setup.noCombat[#setup.noCombat + 1] = b
		end
		body.lists[c] = list
	end
	setup.steps[i] = body
end

local function CloseSoundMenu()
	if setup.step == 2 then
		for _, list in ipairs(setup.steps[2].lists) do
			for _, key in ipairs({ "alertSound", "ssSoundName", "shockSoundName" }) do
				local dropdown = list.controls[key]
				if dropdown and dropdown:IsMenuOpen() then
					dropdown:CloseMenu()
					return true
				end
			end
		end
	end
	return false
end

local function Build()
	local UI = ns.UI
	local C = UI.COLORS
	setup = CreateFrame("Frame", "StormwatchSetup", UIParent)
	setup:Hide()
	setup:SetSize(WIDTH, HEIGHT)
	setup:SetFrameStrata("HIGH")
	setup:SetToplevel(true)
	setup:SetClampedToScreen(true)
	setup:EnableMouse(true)
	UI.Box(setup, C.deep, C.line)
	setup.noCombat, setup.steps = {}, {}

	local top = CreateFrame("Frame", nil, setup)
	top:SetPoint("TOPLEFT", 1, -1)
	top:SetPoint("TOPRIGHT", -1, -1)
	top:SetHeight(TOP)
	UI.Fill(top, C.ink):SetAllPoints()
	local logo = top:CreateTexture(nil, "ARTWORK")
	logo:SetSize(36, 36)
	logo:SetPoint("LEFT", 16, 0)
	logo:SetTexture(UI.ART .. "logo")
	UI.Text(top, "GameFontNormalHuge", C.text, "Set up Stormwatch"):SetPoint("LEFT", logo, "RIGHT", 12, 0)
	setup.close = UI.Button(top, "X", 30, function()
		Leave()
	end)
	setup.close:SetPoint("RIGHT", -13, 0)

	setup.title = UI.Text(setup, "GameFontNormalHuge", C.text)
	setup.title:SetPoint("TOPLEFT", PAD, -TOP - 26)
	setup.sub = UI.Text(setup, "GameFontHighlight", C.dim)
	setup.sub:SetPoint("TOPLEFT", setup.title, "BOTTOMLEFT", 0, -8)
	setup.text = UI.Text(setup, "GameFontHighlight", C.text)
	setup.text:SetPoint("TOPLEFT", setup.sub, "BOTTOMLEFT", 0, -18)
	setup.text:SetWidth(WIDTH - 2 * PAD)
	setup.text:SetJustifyH("LEFT")

	setup.stage = ns.BuildPreview(setup)
	setup.stage:SetPoint("TOPLEFT", PAD, -TOP - 90)
	setup.stage:SetPoint("TOPRIGHT", -PAD, -TOP - 90)
	setup.stage:SetHeight(STAGE)

	local foot = CreateFrame("Frame", nil, setup)
	foot:SetPoint("BOTTOMLEFT", 1, 1)
	foot:SetPoint("BOTTOMRIGHT", -1, 1)
	foot:SetHeight(FOOT)
	UI.Fill(foot, C.ink):SetAllPoints()
	setup.skip = UI.Button(foot, "Skip setup", 130, function()
		Leave("setup skipped. Open it again from General in the settings (/swatch).")
	end)
	setup.skip:SetPoint("LEFT", 17, 0)
	setup.back = UI.Button(foot, "Back", 110, function()
		GoTo(setup.step - 1)
	end)
	setup.back:SetPoint("LEFT", setup.skip, "RIGHT", 10, 0)
	setup.go = UI.Button(foot, "", 150, function()
		if setup.step < #STEPS then
			GoTo(setup.step + 1)
		else
			Leave("all set. Type /swatch to change anything later.")
		end
	end, C.gold)
	setup.go:SetPoint("RIGHT", -17, 0)

	for i, step in ipairs(STEPS) do
		BuildStep(i, step)
	end

	setup:RegisterEvent("PLAYER_REGEN_DISABLED")
	setup:RegisterEvent("PLAYER_REGEN_ENABLED")
	setup:RegisterEvent("PLAYER_LEAVING_WORLD")
	setup:RegisterEvent("PLAYER_ENTERING_WORLD")
	setup:RegisterEvent("PLAYER_DEAD")
	setup:SetScript("OnEvent", function(self, event)
		ns.Run("setup event", function()
			if event == "PLAYER_REGEN_ENABLED" then
				ns.RefreshSetup()
			elseif self:IsShown() then
				self:Hide()
				if event == "PLAYER_REGEN_DISABLED" then
					ns.Print("combat started: setup closed. " .. Again())
				end
			elseif backAfterMove and event ~= "PLAYER_REGEN_DISABLED" then
				ns.EndMove("lock")
			end
		end)
	end)
	-- Esc closes it. Not through UISpecialFrames: the game also closes those
	-- on loading screens, death and Alt+Z. Only Esc is ours; it is never open
	-- in combat, when the game would not let us choose.
	setup.escapeOnly = true
	setup:EnableKeyboard(true)
	setup:SetScript("OnKeyDown", function(self, key)
		ns.Run("setup key", function()
			if InCombatLockdown() then
				return
			end
			self:SetPropagateKeyboardInput(key ~= "ESCAPE")
			if key == "ESCAPE" and not CloseSoundMenu() then
				Leave()
			end
		end)
	end)
	setup:SetScript("OnKeyUp", function(self, key)
		if not InCombatLockdown() then
			ns.Run("setup key", self.SetPropagateKeyboardInput, self, key ~= "ESCAPE")
		end
	end)
end

local function Show(step)
	if not ns.active then
		return
	end
	if InCombatLockdown() then
		ns.Print("not in combat.")
		return
	end
	if not setup and not ns.Run("build setup", Build) then
		-- half of it is no use: try again next time
		if setup then
			setup:Hide()
			setup:UnregisterAllEvents()
		end
		setup = nil
		return
	end
	backAfterMove = false
	if ns.unlocked then
		ns.EndMove("lock")
	end
	if ns.HideWindow then
		ns.HideWindow() -- never both open
	end
	if not setup:IsShown() then
		local scale = math.min(1, UIParent:GetWidth() / (WIDTH + 20), UIParent:GetHeight() / (HEIGHT + 20))
		setup:SetScale(scale)
		setup:ClearAllPoints()
		setup:SetPoint("CENTER")
		setup:SetPropagateKeyboardInput(true)
		setup:Show()
	end
	setup:Raise()
	GoTo(step)
end

-- The General page's button: from the first step
function ns.OpenSetup()
	Show(1)
end

-- After login, while setupPending is set (out of combat: see Core.lua).
-- Not while the interface is hidden (a new character's intro cinematic): when
-- it comes back, the game closes every window in UISpecialFrames, like Esc.
function ns.OpenSetupAtLogin()
	if not ns.db.setupPending or ns.unlocked or (setup and setup.step) then
		return
	end
	if ns.IsWindowShown and ns.IsWindowShown() then
		return -- the player is in the settings: next login
	end
	if not UIParent:IsVisible() then
		C_Timer.After(1, function()
			ns.AfterCombat("setup", ns.OpenSetupAtLogin)
		end)
		return
	end
	Show(1)
end

-- The settings window opens: the setup goes away (the flag stays)
function ns.CloseSetup()
	backAfterMove = false
	if setup and setup:IsShown() then
		setup:Hide()
	end
end

-- Step 3 opens move mode: out of the way meanwhile, back at that step after
-- Done or Esc. Anything else (a fight, lock) leaves it closed.
function ns.HideSetupForMove()
	if setup and setup:IsShown() then
		setup:Hide()
		backAfterMove = true
	end
end

function ns.ShowSetupAfterMove(back, reason)
	if not backAfterMove then
		return
	end
	backAfterMove = false
	if back and not InCombatLockdown() then
		Show(setup.step or #STEPS)
	else
		ns.Print((reason == "combat" and "combat started: setup closed. " or "setup closed. ") .. Again())
	end
end

-- Show the saved values and the preview
function ns.RefreshSetup()
	if not (setup and setup.step and setup:IsShown()) then
		return
	end
	local combat = InCombatLockdown()
	for _, b in ipairs(setup.noCombat) do
		ns.UI.Enable(b, not combat)
	end
	for _, list in ipairs(setup.steps[setup.step].lists) do
		for key, show in pairs(list.show) do
			ns.Run("setup " .. key, show)
		end
	end
	if STEPS[setup.step].preview then
		ns.Run("setup preview", ns.UpdatePreview, setup.stage, "setup")
	end
end
