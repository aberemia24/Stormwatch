-- The settings window: pages and rows from Options.lua, the preview from
-- Preview.lua. Plain frames of our own, built the first time it opens (also in
-- combat: nothing here is game-driven).
local ADDON, ns = ...

local ART = "Interface\\AddOns\\" .. ADDON .. "\\art\\"
local WIDTH, HEIGHT = 960, 660
local TOP, FOOT, NAV, STAGE = 56, 52, 210, 230
local ROW, HEAD = 44, 42

local C = {
	ink = { 0.024, 0.043, 0.086 },
	deep = { 0.039, 0.078, 0.149 },
	row = { 0.063, 0.114, 0.208 },
	line = { 0.114, 0.192, 0.337 },
	edge = { 0.278, 0.376, 0.561 },
	blue = { 0.078, 0.235, 0.561 },
	sky = { 0.373, 0.824, 1 },
	gold = { 1, 0.761, 0.204 },
	text = { 0.902, 0.945, 1 },
	dim = { 0.553, 0.639, 0.78 },
}

local win -- nil until it is first opened

--------------------------------------------------
-- PARTS (shared with Preview.lua and Mover.lua)
--------------------------------------------------
local function Fill(parent, color, layer, sub)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
	t:SetColorTexture(color[1], color[2], color[3])
	return t
end

-- A filled box with a 1 px edge
local function Box(frame, fill, edge)
	frame.edge = Fill(frame, edge, "BACKGROUND", -8)
	frame.edge:SetAllPoints()
	frame.fill = Fill(frame, fill, "BACKGROUND", -7)
	frame.fill:SetPoint("TOPLEFT", 1, -1)
	frame.fill:SetPoint("BOTTOMRIGHT", -1, 1)
end

local function Paint(texture, color)
	texture:SetColorTexture(color[1], color[2], color[3])
end

local function Thumb(slider, color, width, height)
	slider:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
	local t = slider:GetThumbTexture()
	t:SetVertexColor(color[1], color[2], color[3])
	t:SetSize(width, height)
end

local function Text(parent, font, color, text)
	local fs = parent:CreateFontString(nil, "OVERLAY", font)
	fs:SetTextColor(color[1], color[2], color[3])
	fs:SetText(text or "")
	return fs
end

-- The mark for "on" and for one stack: lit gold, or an empty outline
local function Diamond(parent, size)
	local d = CreateFrame("Frame", nil, parent)
	d:SetSize(size, size)
	d.edge = d:CreateTexture(nil, "ARTWORK", nil, 1)
	d.edge:SetAllPoints()
	d.edge:SetTexture(ART .. "diamond")
	d.fill = d:CreateTexture(nil, "ARTWORK", nil, 2)
	d.fill:SetPoint("TOPLEFT", 2, -2)
	d.fill:SetPoint("BOTTOMRIGHT", -2, 2)
	d.fill:SetTexture(ART .. "diamond")
	function d:SetLit(lit)
		self.lit = lit
		if lit then
			self.edge:SetVertexColor(1, 0.94, 0.69)
			self.fill:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
		else
			self.edge:SetVertexColor(C.edge[1], C.edge[2], C.edge[3])
			self.fill:SetVertexColor(C.ink[1], C.ink[2], C.ink[3])
		end
	end
	d:SetLit(false)
	return d
end

local function Hover(b)
	b:HookScript("OnEnter", function(self)
		Paint(self.edge, C.sky)
	end)
	b:HookScript("OnLeave", function(self)
		Paint(self.edge, self.edgeColor)
	end)
end

local function Button(parent, text, width, onClick, color)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 30)
	b.edgeColor = color or C.line
	Box(b, C.row, b.edgeColor)
	b.label = Text(b, "GameFontHighlight", color or C.text, text)
	b.label:SetPoint("CENTER")
	b:SetScript("OnClick", function()
		ns.Run("window button", onClick)
	end)
	Hover(b)
	return b
end

local function Enable(b, on)
	b:SetEnabled(on)
	b:SetAlpha(on and 1 or 0.4)
end

ns.UI = {
	COLORS = C,
	Fill = Fill,
	ART = ART,
	Text = Text,
	Diamond = Diamond,
	Box = Box,
	Paint = Paint,
	Button = Button,
	Enable = Enable,
}

local function Tooltip(frame, s)
	if not s.tip then
		return
	end
	frame:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(s.label, C.sky[1], C.sky[2], C.sky[3])
		GameTooltip:AddLine(s.tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then
			GameTooltip:Hide()
		end
	end)
end

--------------------------------------------------
-- CONTROLS: each returns the frame and a function that shows the saved value
--------------------------------------------------
local CONTROL = {}

function CONTROL.toggle(row, key)
	local b = CreateFrame("Button", nil, row)
	b:SetSize(40, 20)
	b.edgeColor = C.edge
	Box(b, C.ink, C.edge)
	local knob = Fill(b, C.dim, "ARTWORK")
	knob:SetSize(16, 14)
	b:SetScript("OnClick", function()
		ns.ChangeSetting(key, not ns.db[key])
	end)
	Hover(b)
	return b,
		function()
			local on = ns.db[key]
			b.edgeColor = on and C.sky or C.edge
			Paint(b.edge, b.edgeColor)
			Paint(b.fill, on and C.blue or C.ink)
			Paint(knob, on and C.text or C.dim)
			knob:ClearAllPoints()
			knob:SetPoint("LEFT", on and 21 or 3, 0)
		end
end

function CONTROL.slider(row, key, s)
	local box = CreateFrame("Frame", nil, row)
	box:SetSize(310, 22)
	local value = Text(box, "GameFontHighlight", C.dim)
	value:SetPoint("RIGHT")

	local function SaveStep(step)
		ns.ChangeSetting(key, tonumber(("%.4f"):format(s.lo + step * s.step)))
	end
	-- Step toward the next grid value, allowing for roundoff at an exact step.
	local function StepDown()
		local step = (ns.db[key] - s.lo) / s.step
		SaveStep(math.ceil(step - 1e-8) - 1)
	end
	local function StepUp()
		local step = (ns.db[key] - s.lo) / s.step
		SaveStep(math.floor(step + 1e-8) + 1)
	end

	local minus = Button(box, "-", 24, StepDown)
	minus:SetHeight(22)
	minus:SetPoint("LEFT")
	local sl = CreateFrame("Slider", nil, box)
	sl:SetSize(150, 20)
	sl:SetPoint("LEFT", minus, "RIGHT", 6, 0)
	local plus = Button(box, "+", 24, StepUp)
	plus:SetHeight(22)
	plus:SetPoint("LEFT", sl, "RIGHT", 6, 0)
	box.slider, box.minus, box.plus = sl, minus, plus
	sl:SetOrientation("HORIZONTAL")
	local track = Fill(sl, C.line)
	track:SetHeight(4)
	track:SetPoint("LEFT")
	track:SetPoint("RIGHT")
	Thumb(sl, C.sky, 10, 18)
	sl:SetMinMaxValues(s.lo, s.hi)
	sl:SetValueStep(s.step)
	sl:SetObeyStepOnDrag(true)
	-- showing a saved value must never write it: one from an older version can
	-- lie between two steps
	local showing = false
	sl:SetScript("OnValueChanged", function(_, v)
		if not showing then
			SaveStep(math.floor((v - s.lo) / s.step + 0.5))
		end
	end)
	Tooltip(minus, s)
	Tooltip(sl, s)
	Tooltip(plus, s)
	return box,
		function()
			local current = ns.db[key]
			showing = true
			sl:SetValue(current)
			showing = false
			value:SetText(s.fmt:format(current))
			Enable(minus, current > s.lo)
			Enable(plus, current < s.hi)
		end
end

function CONTROL.choice(row, key, s)
	local d = CreateFrame("DropdownButton", nil, row)
	d:SetSize(220, 26)
	d.edgeColor = C.line
	Box(d, C.ink, C.line)
	local arrow = d:CreateTexture(nil, "ARTWORK")
	arrow:SetSize(14, 14)
	arrow:SetPoint("RIGHT", -6, 0)
	arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
	arrow:SetRotation(-math.pi / 2)
	local text = Text(d, "GameFontHighlight", C.text)
	text:SetPoint("LEFT", 8, 0)
	text:SetPoint("RIGHT", arrow, "LEFT", -4, 0)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(false)
	local function IsChosen(v)
		return ns.db[key] == v
	end
	local function Choose(v)
		if s.auditionCurrent and IsChosen(v) then
			ns.Run("sound sample", s.apply, v)
		else
			ns.ChangeSetting(key, v)
		end
	end
	d:SetupMenu(function(_, menu)
		local choices = ns.Choices(s)
		if #choices > 12 then
			menu:SetScrollMode(300)
		end
		for _, ch in ipairs(choices) do
			menu:CreateRadio(ch[2], IsChosen, Choose, ch[1])
		end
	end)
	Hover(d)
	return d,
		function()
			local saved = ns.db[key]
			-- not in the list: a shared font whose addon is not loaded
			local name = tostring(saved):gsub("^lsm:", ""):gsub("|", "||")
			for _, ch in ipairs(ns.Choices(s)) do
				if ch[1] == saved then
					name = ch[2]
				end
			end
			text:SetText(name)
		end
end

-- The game's color picker is shared by all addons: it is ours while it still
-- holds our cancel function
local cancelColor
local function ClosePicker(restore)
	local cancel = cancelColor
	cancelColor = nil
	if cancel and ColorPickerFrame:IsShown() and ColorPickerFrame.cancelFunc == cancel then
		if restore then
			cancel()
		end
		ColorPickerFrame:Hide()
	end
end

function CONTROL.color(row, key)
	local b = CreateFrame("Button", nil, row)
	b:SetSize(46, 24)
	b.edgeColor = C.edge
	Box(b, C.ink, C.edge)
	b:SetScript("OnClick", function()
		local old = ns.db[key]
		local r, g, bl = ns.HexRGB(old)
		local ready = false -- the picker also reports the color it opens with
		cancelColor = function()
			ns.ChangeSetting(key, old)
		end
		ColorPickerFrame:SetupColorPickerAndShow({
			r = r / 255,
			g = g / 255,
			b = bl / 255,
			hasOpacity = false,
			swatchFunc = function()
				if ready then
					local nr, ng, nb = ColorPickerFrame:GetColorRGB()
					ns.ChangeSetting(
						key,
						("ff%02x%02x%02x"):format(
							math.floor(nr * 255 + 0.5),
							math.floor(ng * 255 + 0.5),
							math.floor(nb * 255 + 0.5)
						)
					)
				end
			end,
			cancelFunc = cancelColor,
		})
		ready = true
	end)
	Hover(b)
	return b, function()
		local r, g, bl = ns.HexRGB(ns.db[key])
		Paint(b.fill, { r / 255, g / 255, bl / 255 })
	end
end

-- Buttons that wait for the end of combat (noCombat) or for something to do (isOn)
local function ButtonOn(b)
	return not (b.noCombat and win.combat) and (not b.isOn or b.isOn() == true)
end

local function UpdateButtons()
	for _, b in ipairs(win.noCombat) do
		Enable(b, ButtonOn(b))
	end
end

--------------------------------------------------
-- PAGES
--------------------------------------------------
-- One setting or button; returns its height
-- Entries can name a setting, add a header or button, or override a setting's row.
local function AddRow(list, entry, y)
	if not ns.Offered(entry) then
		return 0
	end
	if type(entry) == "table" and entry.header then
		local h = Text(list, "GameFontNormalLarge", C.sky, entry.header)
		h:SetPoint("BOTTOMLEFT", list, "TOPLEFT", 20, -y - HEAD + 6)
		return HEAD
	end
	local custom = type(entry) == "table" and entry.key ~= nil
	local isButton = type(entry) == "table" and not custom
	local s = isButton and entry or ns.SETTINGS[entry]
	if custom then
		s = setmetatable(
			{ label = entry.label, auditionCurrent = entry.auditionCurrent },
			{ __index = ns.SETTINGS[entry.key] }
		)
		entry = entry.key
	end
	local row = CreateFrame("Frame", nil, list)
	row:SetPoint("TOPLEFT", 20, -y)
	row:SetPoint("TOPRIGHT", -24, -y)
	row:SetHeight(ROW)
	local line = Fill(row, C.row)
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	local noteText = s.note
	if type(noteText) == "function" then
		noteText = noteText()
	end
	local label = Text(row, "GameFontHighlight", C.text, s.label)
	label:SetPoint("LEFT", 0, noteText and 7 or 0)
	if noteText then
		local note = Text(row, "GameFontHighlightSmall", C.dim, noteText)
		note:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
	end
	row:EnableMouse(true)
	Tooltip(row, s)
	if isButton then
		local b = Button(row, s.button, 120, s.onClick)
		b:SetPoint("RIGHT")
		b.noCombat, b.isOn = s.noCombat, s.enabled
		if s.noCombat or s.enabled then
			list.noCombat[#list.noCombat + 1] = b
		end
		list.buttons[s.button] = b
		return ROW
	end
	local control, show = CONTROL[s.kind](row, entry, s)
	control:SetPoint("RIGHT")
	if s.kind ~= "slider" then
		Tooltip(control, s)
	end
	list.controls[entry] = control
	list.show[entry] = show
	return ROW
end

local function BuildPage(list, page, width)
	list:SetWidth(width or WIDTH - NAV - 2)
	list.controls, list.show, list.buttons, list.noCombat = {}, {}, {}, {}
	local y = 6
	for _, entry in ipairs(page.rows) do
		y = y + AddRow(list, entry, y)
	end
	list.height = y + 16
	list:SetHeight(list.height)
end

-- the setup builds its lists the same way
ns.UI.BuildRows = BuildPage

local function ScrollTo(v)
	local range = math.max(0, win.lists[win.page.key].height - win.scroll.height)
	v = math.max(0, math.min(range, v))
	win.scroll:SetVerticalScroll(v)
	win.scroll.at = v
	local bar = win.scroll.bar
	bar:SetShown(range > 0)
	bar:SetMinMaxValues(0, range)
	bar:SetValue(v)
end

local function ShowPage(page)
	local list = win.lists[page.key]
	if not list then
		list = CreateFrame("Frame", nil, win.scroll)
		list:Hide()
		if not ns.Run("build settings page " .. page.key, BuildPage, list, page) then
			return false
		end
		for _, b in ipairs(list.noCombat) do
			win.noCombat[#win.noCombat + 1] = b
			Enable(b, ButtonOn(b))
		end
		win.lists[page.key] = list
	end
	local old = win.page and win.lists[win.page.key]
	win.scroll:SetScrollChild(list)
	if old and old ~= list then
		old:Hide()
	end
	win.page = page
	list:Show()
	ScrollTo(0)
	ns.RefreshWindow()
	return true
end

--------------------------------------------------
-- THE WINDOW
--------------------------------------------------
local function UpdateShareInput(share)
	local enabled = share.mode == "export" or not win.combat
	if not enabled then
		share.edit:ClearFocus()
	end
	share.edit:SetEnabled(enabled)
	return enabled
end

-- What rebuilds or moves frames right away has to wait for the end of combat
local function SetCombat(on)
	win.combat = on
	UpdateButtons()
	win.combatLine:SetShown(on)
	if win.share then
		UpdateShareInput(win.share)
	end
	if on then
		win.ask:Hide()
	end
end

local function StopDrag()
	if win.moving then
		win.moving = false
		win:StopMovingOrSizing()
		win:SetUserPlaced(false) -- we save the place ourselves
		ns.db.windowPoint = ns.SavedPoint(win)
	end
end

local function BuildTop()
	local top = CreateFrame("Frame", nil, win)
	top:SetPoint("TOPLEFT", 1, -1)
	top:SetPoint("TOPRIGHT", -1, -1)
	top:SetHeight(TOP)
	Fill(top, C.ink):SetAllPoints()
	top:EnableMouse(true)
	top:RegisterForDrag("LeftButton")
	top:SetScript("OnDragStart", function()
		win.moving = true
		win:StartMoving()
	end)
	top:SetScript("OnDragStop", StopDrag)
	win.top = top
	local logo = top:CreateTexture(nil, "ARTWORK")
	logo:SetSize(36, 36)
	logo:SetPoint("LEFT", 16, 0)
	logo:SetTexture(ART .. "logo")
	Text(top, "GameFontNormalHuge", C.text, "Stormwatch"):SetPoint("LEFT", logo, "RIGHT", 12, 0)
	local close = Button(top, "X", 30, function()
		win:Hide()
	end)
	close:SetPoint("RIGHT", -13, 0)
	local version = C_AddOns and ns.Get(C_AddOns.GetAddOnMetadata, ADDON, "Version") or ""
	if version:find("^@") then
		version = "dev" -- run from the source: the packager fills the number in
	end
	Text(top, "GameFontHighlightSmall", C.dim, version):SetPoint("RIGHT", close, "LEFT", -14, 0)
end

local function BuildNav()
	local nav = CreateFrame("Frame", nil, win)
	nav:SetPoint("TOPLEFT", 1, -TOP - 2)
	nav:SetPoint("BOTTOMLEFT", 1, FOOT + 2)
	nav:SetWidth(NAV)
	Fill(nav, C.ink):SetAllPoints()
	win.nav = {}
	for i, page in ipairs(ns.PAGES) do
		local b = CreateFrame("Button", nil, nav)
		b:SetSize(NAV, 42)
		b:SetPoint("TOPLEFT", 0, -12 - (i - 1) * 42)
		b.bg = Fill(b, C.row)
		b.bg:SetAllPoints()
		b.diamond = Diamond(b, 16)
		b.diamond:SetPoint("LEFT", 15, 0)
		b.diamond:SetShown(page.onKeys ~= nil)
		b.label = Text(b, "GameFontHighlight", C.dim, page.name)
		b.label:SetPoint("LEFT", 43, 0)
		b:SetScript("OnClick", function()
			ns.Run("window page", ShowPage, page)
		end)
		b:SetScript("OnEnter", function(self)
			self.label:SetTextColor(C.sky[1], C.sky[2], C.sky[3])
		end)
		b:SetScript("OnLeave", function(self)
			local c = win.page == page and C.text or C.dim
			self.label:SetTextColor(c[1], c[2], c[3])
		end)
		win.nav[page.key] = b
	end
end

local function BuildScroll()
	local scroll = CreateFrame("ScrollFrame", nil, win)
	scroll:SetPoint("TOPLEFT", NAV + 2, -TOP - STAGE - 3)
	scroll:SetPoint("BOTTOMRIGHT", -1, FOOT + 2)
	scroll.height = HEIGHT - TOP - STAGE - FOOT - 5
	scroll.at = 0
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		ScrollTo(self.at - delta * ROW)
	end)
	win.scroll = scroll
	local bar = CreateFrame("Slider", nil, win)
	bar:SetOrientation("VERTICAL")
	bar:SetWidth(10)
	bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -4, -6)
	bar:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -4, 6)
	bar:SetFrameLevel(scroll:GetFrameLevel() + 10)
	Fill(bar, C.ink):SetAllPoints()
	Thumb(bar, C.edge, 10, 60)
	bar:SetScript("OnValueChanged", function(_, v)
		if v ~= scroll.at then
			scroll.at = v
			scroll:SetVerticalScroll(v)
		end
	end)
	scroll.bar = bar
end

local function BuildFoot()
	local foot = CreateFrame("Frame", nil, win)
	foot:SetPoint("BOTTOMLEFT", 1, 1)
	foot:SetPoint("BOTTOMRIGHT", -1, 1)
	foot:SetHeight(FOOT)
	Fill(foot, C.ink):SetAllPoints()
	win.move = Button(foot, "Move frames", 130, function()
		ns.SetUnlocked(not ns.unlocked)
	end)
	win.move:SetPoint("LEFT", 17, 0)
	win.test = Button(foot, "Test on screen", 130, function()
		ns.Preview(5)
	end)
	win.test:SetPoint("LEFT", win.move, "RIGHT", 10, 0)
	win.move.noCombat, win.test.noCombat = true, true
	win.noCombat = { win.move, win.test }
	win.done = Button(foot, "Done", 110, function()
		win:Hide()
	end, C.gold)
	win.done:SetPoint("RIGHT", -17, 0)
	win.combatLine =
		Text(foot, "GameFontHighlight", C.gold, "In combat: most changes show on your screen when the fight ends.")
	win.combatLine:SetPoint("LEFT", win.test, "RIGHT", 16, 0)
	win.combatLine:SetPoint("RIGHT", win.done, "LEFT", -16, 0)
	win.combatLine:SetJustifyH("LEFT")
end

-- A question over the whole window
local function BuildAsk()
	local ask = CreateFrame("Frame", nil, win)
	ask:SetAllPoints()
	ask:SetFrameLevel(win:GetFrameLevel() + 100)
	ask:EnableMouse(true)
	ask:EnableMouseWheel(true)
	local shade = ask:CreateTexture(nil, "BACKGROUND")
	shade:SetAllPoints()
	shade:SetColorTexture(0, 0, 0, 0.7)
	local box = CreateFrame("Frame", nil, ask)
	box:SetSize(420, 150)
	box:SetPoint("CENTER")
	Box(box, C.deep, C.gold)
	ask.text = Text(box, "GameFontHighlight", C.text)
	ask.text:SetPoint("TOP", 0, -28)
	ask.text:SetWidth(370)
	ask.yes = Button(box, "", 130, function()
		ask:Hide()
		ask.onYes()
	end, C.gold)
	ask.yes:SetPoint("BOTTOMRIGHT", box, "BOTTOM", -6, 20)
	ask.no = Button(box, "Cancel", 130, function()
		ask:Hide()
	end)
	ask.no:SetPoint("BOTTOMLEFT", box, "BOTTOM", 6, 20)
	ask:Hide()
	win.ask = ask
end

local function Ask(text, yes, onYes)
	win.ask.text:SetText(text)
	win.ask.yes.label:SetText(yes)
	win.ask.onYes = onYes
	win.ask:Show()
end

--------------------------------------------------
-- SETTINGS AS TEXT (Share.lua): one box for export and import, made on first use
--------------------------------------------------
local function ShareMessage(text, good)
	local c = good and C.sky or C.gold
	win.share.message:SetTextColor(c[1], c[2], c[3])
	win.share.message:SetText(text or "")
end

-- keeps the cursor in view while the text scrolls
local function FollowCursor(scroll, y, h)
	local top, height = scroll:GetVerticalScroll(), scroll:GetHeight()
	y = -y
	if y < top then
		scroll:SetVerticalScroll(y)
	elseif y + h > top + height then
		scroll:SetVerticalScroll(y + h - height)
	end
end

local function UndoImport()
	if ns.UndoImport() and win.share and win.share:IsShown() then
		ShareMessage("The settings from before the import are back.", true)
	end
end

local function AskUndoImport()
	Ask("Go back to the settings from before the last import?", "Undo import", UndoImport)
end

local function BuildShare()
	local share = CreateFrame("Frame", nil, win)
	share:Hide() -- until it is whole
	share:SetAllPoints()
	share:SetFrameLevel(win:GetFrameLevel() + 50) -- under the questions
	share:EnableMouse(true)
	share:EnableMouseWheel(true)
	local shade = share:CreateTexture(nil, "BACKGROUND")
	shade:SetAllPoints()
	shade:SetColorTexture(0, 0, 0, 0.7)
	local box = CreateFrame("Frame", nil, share)
	box:SetSize(600, 380)
	box:SetPoint("CENTER")
	Box(box, C.deep, C.sky)
	share.title = Text(box, "GameFontNormalLarge", C.sky)
	share.title:SetPoint("TOPLEFT", 20, -18)
	share.hint = Text(box, "GameFontHighlight", C.text)
	share.hint:SetPoint("TOPLEFT", share.title, "BOTTOMLEFT", 0, -8)

	local field = CreateFrame("Frame", nil, box)
	field:SetPoint("TOPLEFT", 20, -70)
	field:SetPoint("BOTTOMRIGHT", -20, 100)
	Box(field, C.ink, C.line)
	local scroll = CreateFrame("ScrollFrame", nil, field)
	scroll:SetPoint("TOPLEFT", 8, -8)
	scroll:SetPoint("BOTTOMRIGHT", -8, 8)
	local edit = CreateFrame("EditBox", nil, scroll)
	edit:SetMultiLine(true)
	edit:SetAutoFocus(false)
	edit:SetFontObject("ChatFontNormal")
	edit:SetWidth(544)
	edit:SetHeight(200)
	scroll:SetScrollChild(edit)
	edit:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	edit:SetScript("OnCursorChanged", function(_, _, y, _, h)
		FollowCursor(scroll, y, h)
	end)
	-- the export text can be selected and copied, not changed
	edit:SetScript("OnTextChanged", function(self, byUser)
		if byUser and share.mode == "export" and share.text then
			self:SetText(share.text)
			self:HighlightText()
		end
	end)
	-- select the whole export again when the player returns to the field
	local function SelectExport(self)
		if share.mode == "export" and share.text then
			self:HighlightText()
		end
	end
	edit:SetScript("OnEditFocusGained", SelectExport)
	edit:SetScript("OnMouseUp", SelectExport)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local range = self:GetVerticalScrollRange() or 0
		self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 20)))
	end)
	field:EnableMouse(true)
	field:SetScript("OnMouseDown", function()
		if edit:IsEnabled() then
			edit:SetFocus()
		end
	end)
	share.edit = edit

	share.message = Text(box, "GameFontHighlight", C.gold)
	share.message:SetPoint("TOPLEFT", field, "BOTTOMLEFT", 0, -10)
	share.message:SetPoint("TOPRIGHT", field, "BOTTOMRIGHT", 0, -10)
	share.message:SetJustifyH("LEFT")

	share.import = Button(box, "Import", 130, function()
		local ok, msg = ns.ImportSettings(edit:GetText())
		if ok then
			edit:SetText("") -- a second click must not import again and lose the undo copy
		end
		ShareMessage(msg, ok)
	end, C.gold)
	share.import:SetPoint("BOTTOMLEFT", 20, 20)
	share.import.noCombat, share.import.isOn = true, ns.CanShare
	share.undo = Button(box, "Undo import", 130, AskUndoImport)
	share.undo:SetPoint("LEFT", share.import, "RIGHT", 10, 0)
	share.undo.noCombat, share.undo.isOn = true, ns.CanUndoImport
	share.close = Button(box, "Close", 110, function()
		share:Hide()
	end)
	share.close:SetPoint("BOTTOMRIGHT", -20, 20)
	share:SetScript("OnHide", function()
		edit:ClearFocus()
	end)
	win.noCombat[#win.noCombat + 1] = share.import
	win.noCombat[#win.noCombat + 1] = share.undo
	win.share = share
	UpdateButtons()
end

local function OpenShare(mode)
	if not win.share then
		BuildShare()
	end
	local share = win.share
	share.mode, share.text = mode, nil
	share.import:SetShown(mode == "import")
	share.undo:SetShown(mode == "import")
	ShareMessage("")
	share.edit:SetText("")
	if mode == "export" then
		share.title:SetText("Export settings")
		local text, err = ns.ExportSettings()
		share.text = text
		share.hint:SetText(text and "Press Ctrl+C to copy. Click the text to select it again." or "")
		share.edit:SetText(text or "")
		if not text then
			ShareMessage(err)
		end
	else
		share.title:SetText("Import settings")
		share.hint:SetText("Paste with Ctrl+V, then click Import. This replaces your shareable settings.")
	end
	share:Show()
	if UpdateShareInput(share) then
		share.edit:SetFocus()
	end
	if share.text then
		share.edit:HighlightText()
	end
	UpdateButtons()
end

function ns.ShowExport()
	OpenShare("export")
end

function ns.ShowImport()
	OpenShare("import")
end

function ns.AskUndoImport()
	AskUndoImport()
end

local function Build()
	win = CreateFrame("Frame", "StormwatchWindow", UIParent)
	win:Hide()
	win:SetSize(WIDTH, HEIGHT)
	win:SetFrameStrata("HIGH") -- under the color picker and the game's dialogs
	win:SetToplevel(true)
	win:SetClampedToScreen(true)
	win:SetMovable(true)
	win:EnableMouse(true)
	Box(win, C.deep, C.line)
	win.lists = {}
	BuildTop()
	BuildNav()
	BuildScroll()
	BuildFoot()
	BuildAsk()
	win.stage = ns.BuildPreview(win)
	win.stage:SetPoint("TOPLEFT", NAV + 2, -TOP - 2)
	win.stage:SetPoint("TOPRIGHT", -1, -TOP - 2)
	win.stage:SetHeight(STAGE)
	win:RegisterEvent("PLAYER_REGEN_DISABLED")
	win:RegisterEvent("PLAYER_REGEN_ENABLED")
	win:SetScript("OnEvent", function(_, event)
		ns.Run("window combat", SetCombat, event == "PLAYER_REGEN_DISABLED")
	end)
	win:SetScript("OnHide", function(self)
		StopDrag()
		if self:IsShown() then
			return -- only the whole interface was hidden (Alt+Z)
		end
		self.ask:Hide()
		if self.share then
			self.share:Hide()
		end
		ClosePicker(true)
	end)
	SetCombat(InCombatLockdown())
	if ShowPage(ns.PAGES[1]) then
		UISpecialFrames[#UISpecialFrames + 1] = "StormwatchWindow" -- closes with Esc
	end
end

local hiddenForTest, hiddenForMove = false, false

function ns.ShowWindow()
	if not ns.active then
		return
	end
	hiddenForTest, hiddenForMove = false, false
	if not win then
		if not ns.Run("build window", Build) or not win.page then
			-- half a window is no use: say so once (ns.Run did) and try again next time
			if win then
				win:Hide()
				win:UnregisterAllEvents()
			end
			win = nil
			return
		end
	end
	-- never both open (only once there is a window to show instead)
	if ns.CloseSetup then
		ns.Run("setup", ns.CloseSetup)
	end
	if not win:IsShown() then
		-- whole on small screens and with a large UI scale
		local scale = math.min(1, UIParent:GetWidth() / (WIDTH + 20), UIParent:GetHeight() / (HEIGHT + 20))
		win:SetScale(scale)
		ns.PlaceScaled(win, ns.db.windowPoint or { "CENTER", "UIParent", "CENTER", 0, 0 }, scale)
		win:Show()
	end
	win:Raise()
	ns.RefreshWindow()
end

-- Show the saved values, the diamonds and the preview
function ns.RefreshWindow()
	if not (win and win.page) then
		return -- not opened yet
	end
	local list = win.lists[win.page.key]
	for key, show in pairs(list.show) do
		ns.Run("window " .. key, show)
	end
	for _, page in ipairs(ns.PAGES) do
		local b = win.nav[page.key]
		local here = page == win.page
		local c = here and C.text or C.dim
		b.bg:SetShown(here)
		b.label:SetTextColor(c[1], c[2], c[3])
		b.diamond:SetLit(ns.PageLit(page))
	end
	win.move.label:SetText(ns.unlocked and "Lock frames" or "Move frames")
	UpdateButtons()
	ns.Run("preview", ns.UpdatePreview, win.stage, win.page.key)
end

-- Every setting was replaced: an open color picker belongs to the old ones
function ns.SettingsReplaced()
	ClosePicker(false)
	ns.RefreshWindow()
	if ns.RefreshSetup then
		ns.Run("setup", ns.RefreshSetup)
	end
end

function ns.IsWindowShown()
	return win ~= nil and win:IsShown()
end

-- The setup opens: the window goes, and nothing brings it back by itself
function ns.HideWindow()
	hiddenForTest, hiddenForMove = false, false
	if win then
		win:Hide()
	end
end

function ns.AskReset()
	Ask("Reset all settings and frame positions to their defaults?", "Reset", ns.ResetSettings)
end

-- /swatch test and the Test button: out of the way while it runs, back after
function ns.HideWindowForTest()
	if win and win:IsShown() then
		win:Hide()
		hiddenForTest = true
	end
end

function ns.ShowWindowAfterTest()
	if hiddenForTest then
		hiddenForTest = false
		if ns.unlocked then
			hiddenForMove = true
		else
			ns.ShowWindow()
		end
	end
end

-- Move mode: out of the way meanwhile, back after Done or Esc. When it starts
-- or ends during a test, the one that ends last brings the window back.
function ns.HideWindowForMove()
	hiddenForMove = hiddenForTest
	hiddenForTest = false
	if win and win:IsShown() then
		win:Hide()
		hiddenForMove = true
	end
end

function ns.ShowWindowAfterMove(back)
	local show = hiddenForMove and back
	hiddenForMove = false
	if show and ns.previewing then
		hiddenForTest = true
	elseif show then
		ns.ShowWindow()
	end
end
