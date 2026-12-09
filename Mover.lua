-- Move mode: a plain handle over every frame that can be placed, a center line,
-- and a bar with the selected frame's name and buttons.
--
-- The player drags the handles, never the real frames: those hold aura
-- containers, which may be protected in combat. The real frame follows its
-- handle out of combat and is never anchored to it. Opening move mode saves
-- nothing; only a real move does.
-- Nothing is created here until move mode is used for the first time.
local _, ns = ...

local SNAP = 12 -- how close to the center line a drop snaps to it
local REPEAT_AFTER, REPEAT_EVERY = 0.35, 0.03 -- a held arrow key, in seconds
local BAR_WIDTH, BAR_HEIGHT = 850, 50
local LEVEL = 500 -- above the action bars and our own frames, under the settings window
local STEPS = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, 1 }, DOWN = { 0, -1 } }

local START_FAILED = "|cffff6060move mode could not start.|r"

local movers = {}
local mode -- the frames of move mode; nil until first used
local selected, dragging -- handles
local snap = true -- until /reload
local held = {} -- captured arrow key -> next repeat time, or false until release

-- Register a frame that can be placed. m:
--   key, name  name is what the player sees
--   anchor     the point of the frame that is saved: "CENTER", "TOP" or "TOPLEFT"
--   getFrame   the real frame as it is now; nil while its feature is off
--   setPoint   saves a point { anchor, "UIParent", "BOTTOMLEFT", x, y }, in screen units
--   place      puts the real frame at a point, or at the saved one without it
--   reset      saves the default position
function ns.AddMover(m)
	movers[#movers + 1] = m
end

--------------------------------------------------
-- POSITIONS (a handle keeps its center x, y and size w, h in screen units)
--------------------------------------------------
-- Center and size of a real frame on the screen, or nil when the game can't tell
local function ScreenRect(frame)
	local x, y = frame:GetCenter()
	local w, h = frame:GetSize()
	for i = 1, 4 do
		local v = select(i, x, y, w, h)
		if ns.Secret(v) or v == nil then
			return nil
		end
	end
	local scale = frame:GetScale()
	return x * scale, y * scale, w * scale, h * scale
end

-- The point to save for a handle with its center at x, y
local function PointAt(handle, x, y)
	local anchor = handle.mover.anchor
	if anchor == "TOPLEFT" then
		x = x - handle.w / 2
	end
	if anchor ~= "CENTER" then
		y = y + handle.h / 2
	end
	return { anchor, "UIParent", "BOTTOMLEFT", x, y }
end

-- Keep v between margin and size - margin. A frame that already is outside may
-- stay there, but not move further out.
local function Limit(v, margin, size, old)
	local low, high = margin, size - margin
	if low > high then
		low, high = size / 2, size / 2
	end
	return math.max(math.min(low, old), math.min(math.max(high, old), v))
end

-- Clamped frames stay on the screen whole, the others (Clearcasting) with their middle
local function OnScreen(handle, x, y)
	local width, height = UIParent:GetSize()
	local mx, my = 0, 0
	if handle.clamped then
		mx, my = handle.w / 2, handle.h / 2
	end
	return Limit(x, mx, width, handle.x), Limit(y, my, height, handle.y)
end

-- The name sits inside a tall handle and above a low one. Where it is wider
-- than the handle (single icons) it shows only for the one in use.
local function ShowName(handle)
	local name = handle.name
	local inside = handle.h >= 60 and name:GetStringWidth() <= handle.w
	name:ClearAllPoints()
	if inside then
		name:SetPoint("CENTER")
	elseif handle.y + handle.h / 2 + 20 > UIParent:GetHeight() then
		name:SetPoint("TOP", handle, "BOTTOM", 0, -4)
	else
		name:SetPoint("BOTTOM", handle, "TOP", 0, 4)
	end
	name:SetShown(name:GetStringWidth() <= handle.w or handle == selected or handle.hover == true)
end

local function PutHandle(handle, x, y)
	handle.x, handle.y = x, y
	handle:ClearAllPoints()
	handle:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
	ShowName(handle)
end

-- Put the real frame where its saved position says, now or after the fight
local function Place(m)
	ns.AfterCombat("move " .. m.key, function()
		m.place()
	end)
end

local function IsAt(handle, x, y)
	return math.abs(x - handle.x) < 0.01 and math.abs(y - handle.y) < 0.01
end

local function SaveAt(handle, x, y)
	PutHandle(handle, x, y)
	handle.mover.setPoint(PointAt(handle, x, y))
	Place(handle.mover)
end

local function MoveTo(handle, x, y)
	if not IsAt(handle, x, y) then
		SaveAt(handle, x, y)
	end
end

--------------------------------------------------
-- HANDLES
--------------------------------------------------
local function PaintEdges(handle, color)
	for _, edge in ipairs(handle.edges) do
		ns.UI.Paint(edge, color)
	end
end

local function Select(handle)
	local old = selected
	if old ~= handle then
		for key in pairs(held) do
			held[key] = false -- keep consuming the key until it comes up
		end
	end
	selected = handle
	if old then
		PaintEdges(old, ns.UI.COLORS.sky)
		ShowName(old)
	end
	if handle then
		PaintEdges(handle, ns.UI.COLORS.gold)
		ShowName(handle)
	end
	mode.name:SetText(handle and handle.mover.name or "Nothing to move")
	mode.hint:SetText(handle and "Arrow keys move it by 1" or "Every frame is off")
	ns.UI.Enable(mode.center, handle ~= nil)
	ns.UI.Enable(mode.reset, handle ~= nil)
end

-- End the drag and save where the handle is. Only a real drop snaps to the
-- center line; when something else ends the drag the frame stays right there.
local function StopDrag(dropped)
	local handle = dragging
	if not handle then
		return
	end
	dragging = nil
	handle:StopMovingOrSizing()
	handle:SetUserPlaced(false) -- we save the position ourselves
	local x, y = handle:GetCenter()
	if not (x and y) then
		x, y = handle.x, handle.y
	end
	local moved = not IsAt(handle, x, y)
	-- the real frame may have changed its size on the way (a rebuild, another
	-- reminder text): around the same center, go on with the size it has now
	local w, h
	ns.Run("move size " .. handle.mover.name, function()
		local frame = handle.mover.getFrame()
		if frame then
			w, h = select(3, ScreenRect(frame))
		end
	end)
	local resized = w ~= nil and (math.abs(w - handle.w) >= 0.01 or math.abs(h - handle.h) >= 0.01)
	if resized then
		handle.w, handle.h = w, h
		handle:SetSize(w, h)
	end
	local width, height = UIParent:GetSize()
	local middle = width / 2
	if handle.clamped then
		-- not OnScreen: where the drag began says nothing about the new size
		x, y = Limit(x, handle.w / 2, width, middle), Limit(y, handle.h / 2, height, height / 2)
	end
	if dropped and snap and moved and math.abs(x - middle) <= SNAP then
		x = middle
	end
	if moved and (resized or not IsAt(handle, x, y)) then
		SaveAt(handle, x, y)
	else
		-- back where it started: nothing to save, only put both frames there
		PutHandle(handle, handle.x, handle.y)
		Place(handle.mover)
		if resized then
			ns.RefreshMovers() -- the saved corner has another center now
		end
	end
end

local function NewHandle(m)
	local UI = ns.UI
	local handle = CreateFrame("Frame", nil, mode.root)
	handle:Hide()
	handle.mover = m
	handle:SetFrameStrata("MEDIUM")
	handle:SetMovable(true)
	handle:EnableMouse(true)
	handle:RegisterForDrag("LeftButton")
	local fill = handle:CreateTexture(nil, "BACKGROUND")
	fill:SetAllPoints()
	fill:SetColorTexture(0.165, 0.42, 1, 0.27)
	handle.edges = {}
	for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local edge = handle:CreateTexture(nil, "BORDER")
		if i <= 2 then
			edge:SetPoint(side .. "LEFT")
			edge:SetPoint(side .. "RIGHT")
			edge:SetHeight(1)
		else
			edge:SetPoint("TOP" .. side)
			edge:SetPoint("BOTTOM" .. side)
			edge:SetWidth(1)
		end
		handle.edges[i] = edge
	end
	PaintEdges(handle, UI.COLORS.sky)
	handle.name = UI.Text(handle, "GameFontHighlightOutline", UI.COLORS.text, m.name)
	handle:SetScript("OnMouseDown", function(self)
		ns.Run("move select", Select, self)
	end)
	handle:SetScript("OnEnter", function(self)
		self.hover = true
		ShowName(self)
	end)
	handle:SetScript("OnLeave", function(self)
		self.hover = nil
		ShowName(self)
	end)
	handle:SetScript("OnDragStart", function(self)
		if ns.unlocked and not InCombatLockdown() then
			ns.Run("move select", Select, self)
			dragging = self
			self:StartMoving()
		end
	end)
	handle:SetScript("OnDragStop", function()
		ns.Run("move drop", StopDrag, true)
	end)
	handle:SetScript("OnHide", function(self)
		self.hover = nil
		if dragging == self then
			ns.Run("move drop", StopDrag, false) -- hidden on the way (Alt+Z)
		end
	end)
	mode.handles[m.key] = handle
	return handle
end

local function RefreshHandle(m)
	local handle = mode.handles[m.key]
	local frame = m.getFrame()
	if handle and handle == dragging then
		if frame then
			return
		end
		StopDrag(false)
	end
	local x, y, w, h
	if frame then
		x, y, w, h = ScreenRect(frame)
	end
	if not x then
		if handle then
			handle:Hide()
		end
		return
	end
	handle = handle or NewHandle(m)
	handle.w, handle.h = w, h
	handle.clamped = frame:IsClampedToScreen()
	handle:SetSize(w, h)
	-- only like the real frame: a clamped handle could not show where an
	-- unclamped frame near the edge really is
	handle:SetClampedToScreen(handle.clamped)
	PutHandle(handle, x, y)
	handle:Show()
end

-- Match the handles to the real frames (after a rebuild, a reset, or when a
-- frame changes its size). The one being dragged is left alone.
function ns.RefreshMovers()
	if not (ns.unlocked and mode) then
		return
	end
	local shown = {}
	for _, m in ipairs(movers) do
		local ok = ns.Run("move " .. m.name, RefreshHandle, m)
		local handle = mode.handles[m.key]
		if handle then
			if not ok then
				handle:Hide()
			elseif handle:IsShown() then
				shown[#shown + 1] = handle
			end
		end
	end
	if not (selected and selected:IsShown()) then
		Select(shown[1])
	end
	-- small handles above large ones: Clearcasting reaches over most of the others
	table.sort(shown, function(a, b)
		return a.w * a.h > b.w * b.h
	end)
	for i, handle in ipairs(shown) do
		handle:SetFrameLevel(LEVEL + i * 2)
	end
end

--------------------------------------------------
-- KEYS
--------------------------------------------------
local function Nudge(key)
	if selected and not dragging then
		local step = STEPS[key]
		MoveTo(selected, OnScreen(selected, selected.x + step[1], selected.y + step[2]))
	end
end

-- Only the arrow keys and Esc are ours, every other key goes on to the game.
-- The game does not let addons change that in combat, and by then it is over.
local function OnKeyDown(self, key)
	if InCombatLockdown() then
		return
	end
	local arrow = STEPS[key] ~= nil and (selected ~= nil or held[key] ~= nil)
	self:SetPropagateKeyboardInput(not (arrow or key == "ESCAPE"))
	if key == "ESCAPE" then
		ns.EndMove("esc")
	elseif arrow and held[key] == nil then
		held[key] = GetTime() + REPEAT_AFTER
		Nudge(key)
	end
end

-- A key that was pressed before move mode opened, or that we passed on, also
-- has to come up for the game: the character would keep running otherwise
local function OnKeyUp(self, key)
	if not InCombatLockdown() then
		self:SetPropagateKeyboardInput(held[key] == nil)
	end
	held[key] = nil
end

local function OnUpdate()
	if InCombatLockdown() then
		ns.EndMove("combat")
		return
	end
	if dragging then
		local x, y = dragging:GetCenter()
		if x and y then
			dragging.mover.place(PointAt(dragging, x, y))
		end
	end
	local now = GetTime()
	for key, at in pairs(held) do
		if not IsKeyDown(key) then
			held[key] = nil -- came up while the game window was in the background
		elseif at and now >= at then
			held[key] = now + REPEAT_EVERY
			Nudge(key)
		end
	end
end

--------------------------------------------------
-- THE MODE
--------------------------------------------------
local function BuildBar(root)
	local UI = ns.UI
	local C = UI.COLORS
	local bar = CreateFrame("Frame", nil, root)
	bar:SetSize(BAR_WIDTH, BAR_HEIGHT)
	bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 24)
	bar:SetFrameStrata("DIALOG")
	bar:SetClampedToScreen(true)
	UI.Box(bar, C.ink, C.line)
	-- it can be pushed aside when it covers a frame
	bar:SetMovable(true)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	local function Stop(self)
		self:StopMovingOrSizing()
		self:SetUserPlaced(false)
	end
	bar:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	bar:SetScript("OnDragStop", Stop)
	bar:SetScript("OnHide", Stop)
	mode.bar = bar

	mode.name = UI.Text(bar, "GameFontHighlight", C.gold)
	mode.name:SetPoint("LEFT", 16, 0)
	mode.name:SetWidth(180)
	mode.name:SetJustifyH("LEFT")
	mode.name:SetWordWrap(false)
	mode.hint = UI.Text(bar, "GameFontHighlight", C.dim)
	mode.hint:SetPoint("LEFT", mode.name, "RIGHT", 10, 0)
	mode.done = UI.Button(bar, "Done", 90, function()
		ns.EndMove("done")
	end, C.gold)
	mode.done:SetPoint("RIGHT", -12, 0)
	mode.snap = UI.Button(bar, "Snap: on", 90, function()
		snap = not snap
		mode.snap.label:SetText(snap and "Snap: on" or "Snap: off")
	end)
	mode.snap:SetPoint("RIGHT", mode.done, "LEFT", -10, 0)
	mode.reset = UI.Button(bar, "Reset position", 130, function()
		selected.mover.reset()
		Place(selected.mover)
		ns.RefreshMovers()
	end)
	mode.reset:SetPoint("RIGHT", mode.snap, "LEFT", -10, 0)
	mode.center = UI.Button(bar, "Center", 80, function()
		MoveTo(selected, UIParent:GetWidth() / 2, selected.y)
	end)
	mode.center:SetPoint("RIGHT", mode.reset, "LEFT", -10, 0)
end

local function ResizeControls()
	mode.bar:SetScale(math.min(1, UIParent:GetWidth() / (BAR_WIDTH + 20)))
	ns.RefreshMovers()
end

local function Build()
	local root = CreateFrame("Frame", nil, UIParent)
	root:Hide()
	root:SetAllPoints()
	mode = { root = root, handles = {} }

	local line = CreateFrame("Frame", nil, root)
	line:SetFrameStrata("MEDIUM")
	line:SetFrameLevel(LEVEL)
	line:SetWidth(2)
	line:SetPoint("TOP", UIParent, "TOP")
	line:SetPoint("BOTTOM", UIParent, "BOTTOM")
	local art = line:CreateTexture(nil, "ARTWORK")
	art:SetAllPoints()
	ns.UI.Paint(art, ns.UI.COLORS.gold)
	art:SetAlpha(0.7)
	mode.line = line

	BuildBar(root)
	root:RegisterEvent("DISPLAY_SIZE_CHANGED")
	root:RegisterEvent("UI_SCALE_CHANGED")
	root:SetScript("OnEvent", function()
		if ns.unlocked and not InCombatLockdown() then
			ns.Run("move resize", ResizeControls)
		end
	end)

	-- its own frame: hiding it is what gives the keyboard back
	local keys = CreateFrame("Frame", nil, root)
	keys:SetFrameStrata("DIALOG")
	keys:EnableKeyboard(true)
	keys:SetPropagateKeyboardInput(true)
	keys:SetScript("OnKeyDown", function(...)
		ns.Run("move key", OnKeyDown, ...)
	end)
	keys:SetScript("OnKeyUp", function(...)
		ns.Run("move key", OnKeyUp, ...)
	end)
	keys:SetScript("OnUpdate", function()
		ns.Run("move frames", OnUpdate)
	end)
	keys:SetScript("OnHide", function()
		wipe(held)
	end)
	mode.keys = keys
end

local function StartMove()
	if InCombatLockdown() then
		ns.Print("not in combat.")
		return
	end
	if ns.unlocked or not ns.active then
		return
	end
	if not mode and not ns.Run("build move mode", Build) then
		mode = nil -- half of it is no use: try again next time
		ns.Print(START_FAILED)
		return
	end
	ns.unlocked = true
	local started
	local ok = ns.Run("move start", function()
		ns.HideWindowForMove()
		if ns.HideSetupForMove then
			ns.HideSetupForMove()
		end
		if ns.UpdateSamples() then
			mode.root:Show()
			ResizeControls()
			started = true
		end
	end)
	if not ok or not started then
		ns.EndMove("failed")
		return
	end
	ns.Run("window", ns.RefreshWindow)
	ns.Print("drag the frames or use the arrow keys, then click Done.")
end

-- The one way out. reason: "done", "esc" or "failed" (it could not start), which
-- bring the settings window or the setup back, "lock", "combat" or "replace" (every setting
-- is about to change).
-- Must also work in combat: it only touches our own plain frames and the
-- sample art; the real frame is placed by ns.AfterCombat.
function ns.EndMove(reason)
	if not ns.unlocked then
		return
	end
	ns.unlocked = nil
	ns.Run("move drop", StopDrag, false)
	wipe(held)
	mode.root:Hide()
	ns.Run("move samples", ns.UpdateSamples)
	local back = reason == "done" or reason == "esc" or reason == "failed"
	ns.Run("window", ns.ShowWindowAfterMove, back)
	if ns.ShowSetupAfterMove then
		ns.Run("setup", ns.ShowSetupAfterMove, back, reason)
	end
	ns.Run("window", ns.RefreshWindow)
	if reason == "combat" then
		ns.Print("combat started: move mode is over, the frames stay where you put them.")
	elseif reason == "failed" then
		ns.Print(START_FAILED)
	else
		ns.Print("frames locked.")
	end
end

-- /swatch unlock and lock, the minimap button and the settings window
function ns.SetUnlocked(on)
	if on then
		StartMove()
	else
		ns.EndMove("lock")
	end
end
