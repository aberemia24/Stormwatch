-- The live preview at the top of the settings window: one per page, drawn from
-- the saved settings with plain frames of our own. Nothing here is game-driven
-- and no real action button is touched, so it also works in combat.
local _, ns = ...

local YELLOW = { 1, 0.82, 0.1 }
local ORANGE = { 1, 0.45, 0 }
local DARK = { 0, 0, 0 }
local EARTH_SHOCK = 8042 -- stands for all three shocks

-- Sizes are drawn at a fixed share of the real one, chosen so that the largest
-- setting still fits: every step of a size slider can be seen
local OVERLAY_SHARE = 0.68
local CC_SHARE = 0.42
local COLUMN_SHARE = 0.48
local TEXT_SHARE = 0.75

local function SpellIcon(parent, id, size)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(size, size)
	f.border = f:CreateTexture(nil, "BACKGROUND")
	f.border:SetPoint("TOPLEFT", -2, 2)
	f.border:SetPoint("BOTTOMRIGHT", 2, -2)
	f.border:SetColorTexture(0, 0, 0)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints()
	f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.icon:SetTexture(C_Spell and ns.Get(C_Spell.GetSpellTexture, id) or 134400)
	return f
end

-- The button glow in the chosen style; each style is built once and kept
local function SetGlow(icon, on)
	icon.glows = icon.glows or {}
	local style = ns.db.glowStyle == "ring" and "ring" or "proc"
	if on and not icon.glows[style] then
		local g = CreateFrame("Frame", nil, icon)
		g:SetSize(ns.GlowSize(style, icon:GetSize()))
		g:SetPoint("CENTER")
		local art = g:CreateTexture(nil, "OVERLAY")
		art:SetAllPoints()
		ns.GlowArt(g, art, style, nil, g)
		icon.glows[style] = g
	end
	for s, g in pairs(icon.glows) do
		g:SetShown(on and s == style)
	end
end

local function Play(group, on)
	if not on then
		group:Stop()
	elseif not group:IsPlaying() then
		group:Play()
	end
end

-- page key -> function(frame) that builds the preview and returns its update
-- function, which returns the caption
local BUILD = {}

function BUILD.maelstrom(f)
	local stacks = ns.MAX
	local over = CreateFrame("Frame", nil, f)
	local art = over:CreateTexture(nil, "ARTWORK")
	art:SetAllPoints()
	local flash = over:CreateTexture(nil, "ARTWORK", nil, 1)
	flash:SetAllPoints()
	flash:SetTexture(ns.STAGES[ns.MAX])
	flash:SetBlendMode("ADD")
	local pulse = flash:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local a = pulse:CreateAnimation("Alpha")
	a:SetFromAlpha(0)
	a:SetToAlpha(0.6)
	a:SetDuration(0.52)
	a:SetSmoothing("IN_OUT")
	local count = over:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	count:SetPoint("CENTER", 0, -4)
	count:SetTextColor(0.75, 0.9, 1)
	local bar = CreateFrame("Frame", nil, over)
	bar:SetPoint("TOP", over, "BOTTOM", 0, -2)
	local back = bar:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	back:SetColorTexture(0, 0, 0, 0.5)
	local left = bar:CreateTexture(nil, "ARTWORK")
	left:SetPoint("TOPLEFT")
	left:SetPoint("BOTTOMLEFT")
	left:SetColorTexture(0.25, 0.65, 1, 0.9)
	local bolt = SpellIcon(f, ns.BOLT_ID, 46)
	bolt:SetPoint("CENTER", 250, 14)

	-- the stack control: five diamonds, lit up to the chosen stack
	local steps = {}
	f.steps = steps
	for i = 1, ns.MAX do
		local b = CreateFrame("Button", nil, f)
		b:SetSize(30, 30)
		b:SetPoint("BOTTOM", (i - 3) * 32, 4)
		b.diamond = ns.UI.Diamond(b, 20)
		b.diamond:SetPoint("CENTER")
		b:SetScript("OnClick", function()
			stacks = i
			ns.Run("preview", ns.RefreshWindow)
		end)
		steps[i] = b
	end
	f.overlay, f.count, f.bar, f.flash, f.bolt = over, count, bar, flash, bolt

	return function()
		local db = ns.db
		local w, h = db.width, db.height
		-- custom sizes from the saved file can be larger than the default
		local scale = db.scale * math.min(OVERLAY_SHARE, 360 / (2 * w), 176 / (2 * h))
		over:SetSize(w, h)
		over:SetScale(scale)
		over:ClearAllPoints()
		over:SetPoint("CENTER", -60 / scale, 18 / scale)
		over:SetAlpha(db.alpha)
		local visible = db.overlay and stacks >= db.showFrom
		over:SetShown(visible)
		art:SetTexture(ns.STAGES[stacks])
		local flashing = visible and db.pulse and stacks == ns.MAX
		flash:SetShown(flashing)
		Play(pulse, flashing)
		count:SetText(stacks)
		count:SetShown(db.showCount)
		bar:SetSize(w * 0.5, 5)
		left:SetWidth(w * 0.3)
		bar:SetShown(db.durationBar)
		SetGlow(bolt, db.glow and stacks == ns.MAX)
		for i, b in ipairs(steps) do
			b.diamond:SetLit(i <= stacks)
		end
		if not db.overlay then
			return "the overlay is off"
		elseif not visible then
			return ("the overlay shows from %d stacks"):format(db.showFrom)
		end
		return stacks == 1 and "1 stack" or stacks .. " stacks"
	end
end

function BUILD.stormstrike(f)
	local icon = SpellIcon(f, ns.SS_ID, 56)
	icon:SetPoint("CENTER", -60, 0)
	local shock = SpellIcon(f, EARTH_SHOCK, 56)
	shock:SetPoint("CENTER", 60, 0)
	f.icon, f.shock = icon, shock
	return function()
		local db = ns.db
		SetGlow(icon, db.ssAlert or db.ssTrackGlow)
		SetGlow(shock, db.shockAlert)
		local parts = {}
		if db.ssAlert or db.ssTrackGlow then
			parts[1] = db.ssAlert and "Stormstrike is ready" or "Stormstrike is ready (tracker icon only)"
		end
		if db.shockAlert then
			parts[#parts + 1] = "shocks are ready"
		end
		return #parts > 0 and table.concat(parts, ", ") or "the glows are off"
	end
end

-- What the icons show in the preview: seconds left, charges, border
local SAMPLE = {
	flameShock = { time = "3", border = ORANGE, expiring = true },
	stormstrike = { time = "9" },
	shield = { count = "2", border = YELLOW },
	farseer = { time = "14" },
	flurry = { time = "11", count = "3" },
	impStormstrike = { time = "7" },
}

function BUILD.tracker(f)
	local strip = CreateFrame("Frame", nil, f)
	strip:SetSize(1, 1)
	local icons = {}
	f.strip, f.icons = strip, icons
	for _, def in ipairs(ns.TRACKERS) do
		local sample = SAMPLE[def.key] or {}
		local holder = CreateFrame("Frame", nil, strip)
		local icon = SpellIcon(holder, def.ids[1], 36)
		icon:ClearAllPoints()
		icon:SetAllPoints()
		local c = sample.border or DARK
		icon.border:SetColorTexture(c[1], c[2], c[3])
		local time = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
		time:SetPoint("CENTER")
		time:SetText(sample.time or "")
		local count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
		count:SetPoint("BOTTOMRIGHT", -1, 2)
		count:SetText(sample.count or "")
		if sample.expiring then
			holder.pulse = ns.ExpiringPulse(icon)
		end
		icons[def.key] = holder
	end
	-- the big shield number, at 2 charges; its own frame like the real one
	local number = CreateFrame("Frame", nil, f)
	number:SetSize(1, 1)
	number:SetPoint("RIGHT", -60, -4)
	local digits = number:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	digits:SetPoint("CENTER")
	f.number, f.digits = number, digits

	return function()
		local db = ns.db
		local showNumber, colored = false, false
		if db.shieldNumber then
			showNumber, colored = ns.HasCountFormatter()
		end
		number:SetShown(showNumber)
		if showNumber then
			ns.ShieldFont(digits, db.shieldSize * TEXT_SHARE)
			digits:SetText(colored and "|cffffd11a2|r" or "2")
			digits:SetTextColor(1, 1, 1)
		end
		local size, gap, apart = db.iconSize, 4, 28
		local column = db.trackLayout == "vertical"
		local bar, free = {}, {}
		for _, def in ipairs(ns.TRACKERS) do
			local holder = icons[def.key]
			local on = db.tracker and db[def.opt]
			holder:SetShown(on)
			if holder.pulse then
				Play(holder.pulse, on and db.expireAlert)
			end
			if on then
				local list = ns.IsFree(def) and free or bar
				list[#list + 1] = holder
			end
		end
		-- the bar, then the separate icons, each with some room around it
		local length = #bar * (size + gap) - gap
		local barWidth = #bar == 0 and 0 or (column and size or length)
		local width = barWidth + #free * (size + apart) - (#bar == 0 and #free > 0 and apart or 0)
		local scale = column and COLUMN_SHARE or 1
		strip:SetScale(scale)
		strip:ClearAllPoints()
		strip:SetPoint("CENTER", 0, -4 / scale)
		local x = -width / 2
		local function Put(holder, left, y)
			holder:SetSize(size, size)
			holder:ClearAllPoints()
			holder:SetPoint("LEFT", strip, "CENTER", left, y)
		end
		for i, holder in ipairs(bar) do
			local along = (i - 1) * (size + gap)
			if column then
				Put(holder, x, (length - size) / 2 - along)
			else
				Put(holder, x + along, 0)
			end
		end
		x = x + barWidth + (#bar > 0 and apart or 0)
		for i, holder in ipairs(free) do
			Put(holder, x + (i - 1) * (size + apart), 0)
		end
		local suffix = showNumber and ", shield number at 2 charges" or ""
		if not db.tracker then
			return "the tracker icons are off" .. suffix
		elseif #bar + #free == 0 then
			return "every icon is off" .. suffix
		end
		return showNumber and "shield number at 2 charges" or nil
	end
end

function BUILD.clearcasting(f)
	local host = CreateFrame("Frame", nil, f)
	host:SetSize(400, 256)
	host:SetPoint("CENTER")
	ns.ClearcastingArt(host, host)
	f.host = host
	return function()
		host:SetScale(ns.db.ccScale * CC_SHARE)
		host:SetShown(ns.db.cc)
		return not ns.db.cc and "the alert is off" or nil
	end
end

function BUILD.reminders(f)
	local holder = CreateFrame("Frame", nil, f)
	holder:SetSize(1, 1)
	holder:SetPoint("CENTER")
	local text = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	text:SetPoint("CENTER")
	text:SetJustifyH("CENTER")
	f.text, f.holder = text, holder
	local lines, run, start = {}, nil, 0
	holder:SetScript("OnUpdate", function()
		if run and not ns.Run("preview effect", run, text, ns.RemindWave(start), lines) then
			run = nil -- reported once; don't fail on every frame
		end
	end)
	return function()
		ns.FontRemindText(text)
		lines = ns.SampleLines()
		text:SetText(ns.RemindText(lines, 0))
		local effect, maxScale = ns.RemindEffect()
		local widest = text:GetStringWidth() * (maxScale or 1)
		holder:SetScale(math.min(TEXT_SHARE, 730 / math.max(1, widest)))
		if effect ~= run then
			run, start = effect, GetTime()
		end
		holder:SetShown(ns.db.reminders)
		return not ns.db.reminders and "the reminders are off" or nil
	end
end

-- The setup's first step: everything it can switch on, at 5 stacks
function BUILD.setup(f)
	local over = CreateFrame("Frame", nil, f)
	over:SetSize(256, 128)
	over:SetScale(0.6)
	over:SetPoint("CENTER", -300 / 0.6, 14 / 0.6)
	local art = over:CreateTexture(nil, "ARTWORK")
	art:SetAllPoints()
	art:SetTexture(ns.STAGES[ns.MAX])
	local bolt = SpellIcon(f, ns.BOLT_ID, 46)
	bolt:SetPoint("CENTER", -180, 14)
	local strike = SpellIcon(f, ns.SS_ID, 46)
	strike:SetPoint("CENTER", -124, 14)
	local shock = SpellIcon(f, EARTH_SHOCK, 46)
	shock:SetPoint("CENTER", -68, 14)
	local icons = {}
	for i, key in ipairs({ "flameShock", "shield" }) do
		local sample = SAMPLE[key]
		local icon = SpellIcon(f, ns.TRACKER[key].ids[1], 36)
		icon:SetPoint("CENTER", -14 + (i - 1) * 42, 14)
		local c = sample.border or DARK
		icon.border:SetColorTexture(c[1], c[2], c[3])
		local text =
			icon:CreateFontString(nil, "OVERLAY", sample.count and "NumberFontNormalSmall" or "NumberFontNormal")
		if sample.count then
			text:SetPoint("BOTTOMRIGHT", -1, 2)
		else
			text:SetPoint("CENTER")
		end
		text:SetText(sample.count or sample.time)
		icons[i] = icon
	end
	local digits = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	digits:SetPoint("CENTER", 80, 14)
	digits:SetTextColor(1, 1, 1)
	local cc = CreateFrame("Frame", nil, f)
	cc:SetSize(400, 256)
	cc:SetScale(0.24)
	cc:SetPoint("CENTER", 250 / 0.24, 14 / 0.24)
	ns.ClearcastingArt(cc, cc)
	local holder = CreateFrame("Frame", nil, f)
	holder:SetSize(1, 1)
	holder:SetPoint("BOTTOM", 0, 26)
	local text = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	text:SetPoint("CENTER")
	f.shock = shock
	f.overlay, f.bolt, f.strike, f.icons, f.digits, f.cc, f.reminder = over, bolt, strike, icons, digits, cc, holder

	return function()
		local db = ns.db
		over:SetShown(db.overlay)
		SetGlow(bolt, db.glow)
		SetGlow(strike, db.ssAlert)
		SetGlow(shock, db.shockAlert)
		for _, icon in ipairs(icons) do
			icon:SetShown(db.tracker)
		end
		local showNumber, colored = false, false
		if db.shieldNumber then
			showNumber, colored = ns.HasCountFormatter()
		end
		digits:SetShown(showNumber)
		if showNumber then
			ns.ShieldFont(digits, 40)
			digits:SetText(colored and "|cffffd11a2|r" or "2")
		end
		cc:SetShown(db.cc)
		ns.FontRemindText(text)
		text:SetText(ns.RemindText(ns.SampleLines(), 0))
		holder:SetScale(math.min(0.6, 600 / math.max(1, text:GetStringWidth())))
		holder:SetShown(db.reminders)
		return "at 5 stacks"
	end
end

function BUILD.general(f)
	local logo = f:CreateTexture(nil, "ARTWORK")
	logo:SetSize(128, 128)
	logo:SetPoint("CENTER")
	logo:SetTexture(ns.UI.ART .. "logo")
	return function()
		return false
	end
end

function ns.BuildPreview(parent)
	local stage = CreateFrame("Frame", nil, parent)
	stage:SetClipsChildren(true)
	local sky = stage:CreateTexture(nil, "BACKGROUND")
	sky:SetAllPoints()
	sky:SetTexture("Interface\\Buttons\\WHITE8X8")
	sky:SetGradient("VERTICAL", CreateColor(0.039, 0.071, 0.133, 1), CreateColor(0.086, 0.161, 0.29, 1))
	stage.caption = ns.UI.Text(stage, "GameFontHighlightSmall", ns.UI.COLORS.dim)
	stage.caption:SetPoint("TOPLEFT", 16, -12)
	stage.pages = {}
	return stage
end

-- Show a page's preview with the settings as they are now
function ns.UpdatePreview(stage, key)
	for k, f in pairs(stage.pages) do
		f:SetShown(k == key)
	end
	local f = stage.pages[key]
	if not f then
		f = CreateFrame("Frame", nil, stage)
		f:Hide()
		f:SetAllPoints()
		if not ns.Run("build preview " .. key, function()
			f.Update = BUILD[key](f)
		end) then
			stage.caption:SetText("Preview unavailable")
			return
		end
		stage.pages[key] = f
		f:Show()
	end
	local caption = f.Update()
	if ns.db.hideOOC and (key == "maelstrom" or key == "clearcasting") then
		caption = caption and caption .. " (Only show in combat)" or "Only show in combat"
	end
	if caption == false then
		stage.caption:SetText("")
	else
		stage.caption:SetText(caption and "Preview: " .. caption or "Preview")
	end
end
