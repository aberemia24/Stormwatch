"""Stubbed WoW frames and API shared by the tests.

The stubs answer any method, so the tests prove our logic, not that a game
function, template or texture exists.
Needs lupa (the wowaddons workspace keeps a copy in tools/pylib).
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT.parents[1] / "tools" / "pylib"))
from lupa import lua51  # noqa: E402

STUBS = r'''
now, combat, timers, frames, shield, imbue = 100, false, {}, {}, nil, nil
-- WoW's xpcall hands extra arguments to the function; plain Lua 5.1's does not
local plain_xpcall = xpcall
function xpcall(f, handler, ...)
  local n, args = select("#", ...), { ... }
  return plain_xpcall(function() return f(unpack(args, 1, n)) end, handler)
end
local FX = { LEFT = 0, TOPLEFT = 0, BOTTOMLEFT = 0, RIGHT = 1, TOPRIGHT = 1, BOTTOMRIGHT = 1 }
local FY = { BOTTOM = 0, BOTTOMLEFT = 0, BOTTOMRIGHT = 0, TOP = 1, TOPLEFT = 1, TOPRIGHT = 1 }
local function obj(parent)
  local o = { scripts = {}, events = {}, kids = {}, alpha = 1, scale = 1, shown = true, enabled = true, w = 0, h = 0 }
  o.parent = parent
  if parent then parent.kids[#parent.kids + 1] = o end
  setmetatable(o, { __index = function(_, k)
    if type(k) == "string" and k:match("^%u") then return function() end end
  end })
  function o:SetScript(k, f) self.scripts[k] = f end
  function o:HookScript(k, f)
    local old = self.scripts[k]
    self.scripts[k] = old and function(...) old(...) f(...) end or f
  end
  function o:RegisterEvent(e) self.events[e] = true end
  function o:RegisterUnitEvent(e) self.events[e] = true end
  function o:UnregisterEvent(e) self.events[e] = nil end
  function o:UnregisterAllEvents() self.events = {} end
  function o:Show() self:SetShown(true) end
  function o:Hide() self:SetShown(false) end
  function o:SetShown(on)
    local was = self.shown
    self.shown = on and true or false
    if was and not on and self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  function o:IsShown() return self.shown end
  function o:IsVisible() return self.shown and (self.parent == nil or self.parent:IsVisible()) end
  function o:GetParent() return self.parent end
  function o:GetFrameLevel() return 1 end
  function o:SetEnabled(on) self.enabled = on end
  function o:EnableKeyboard(on) self.keyboard = on end
  function o:EnableMouse(on) self.mouse = on end
  function o:RegisterForDrag(...)
    self.dragButtons = {}
    for _, button in ipairs({ ... }) do self.dragButtons[button] = true end
  end
  function o:SetScale(s) self.frameScale = s end
  function o:GetScale() return self.frameScale or 1 end
  function o:GetSize() return self.w, self.h end
  function o:GetWidth() return self.w end
  function o:GetHeight() return self.h end
  function o:SetTexture(t) self.texture = t end
  function o:GetPoint() return unpack(self.point) end
  function o:Play() self.playing = true end
  function o:Stop() self.playing = false end
  function o:IsPlaying() return self.playing == true end
  function o:CreateAnimationGroup() return obj(self) end
  function o:CreateAnimation() return obj() end
  function o:GetStatusBarTexture() self.fillTexture = self.fillTexture or obj(self) return self.fillTexture end
  function o:GetThumbTexture() self.thumb = self.thumb or obj(self) return self.thumb end
  function o:SetMinMaxValues(lo, hi) self.lo, self.hi = lo, hi end
  -- like the game: clamps, snaps to the step, and reports every change
  function o:SetValue(v)
    v = math.max(self.lo, math.min(self.hi, v))
    if self.step then v = self.lo + math.floor((v - self.lo) / self.step + 0.5) * self.step end
    if v ~= self.value then
      self.value = v
      if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end
    end
  end
  function o:SetValueStep(s) self.step = s end
  function o:SetupMenu(f) self.menu = f end
  function o:AddAuraSlot(key, _, opts)
    local f = obj(self)
    self.slots = self.slots or {}
    self.slots[key] = f
    opts.initializeFrame(f)
    -- like the game: no access to a built slot while aura data is secret
    for _, k in ipairs({ "IsShown", "IsVisible", "GetAlpha", "SetAlpha", "SetPoint", "GetWidth", "Show", "Hide" }) do
      local method = f[k]
      f[k] = function(...)
        if aurasSecret then error("calling '" .. k .. "' on bad self (Attempt to access forbidden object)") end
        return method(...)
      end
    end
    return f
  end
  -- the game sizes the container: empty 1 wide, with a matching aura elementWidth
  function o:AddAuraGroup(key, filter, opts)
    assert(not combat, "aura group created in combat")
    self.groups = self.groups or {}
    self.groups[key] = { filter = filter, opts = opts }
    opts.initializeFrame(obj(self))
  end
  function o:SetAlpha(a) self.alpha = a end
  function o:SetTextScale(a) self.scale = a end
  function o:SetText(a) self.txt = tostring(a); self.sets = (self.sets or 0) + 1 end
  function o:GetText() return self.txt end
  function o:SetPoint(...) self.point = { ... } end
  function o:SetFrameStrata(s) self.strata = s end
  function o:SetSize(w, h) self.w, self.h = w, h end
  function o:SetHeight(h) self.h = h end
  function o:SetWidth(w) self.w = w end
  function o:SetScrollChild(child) self.scrollChild = child end
  function o:GetScrollChild() return self.scrollChild end
  function o:SetVerticalScroll(offset) self.scrollOffset = offset end
  function o:GetVerticalScroll() return self.scrollOffset or 0 end
  function o:GetFrameStrata() return self.strata or (self.parent and self.parent:GetFrameStrata()) or "MEDIUM" end
  function o:GetStringWidth() return #(self.txt or "") * 10 end
  function o:GetStringHeight() local _, n = self.txt:gsub("\n", ""); return 24 * (n + 1) end
  function o:SetFont(f, s, fl) if f == "bad" then return false end self.font = { f, s, fl } return true end
  function o:GetFont() return "FRIZ", 16, "" end
  function o:SetTextColor(...) self.rgb = { ... } end
  function o:CreateFontString(_, _, font)
    local fs = obj(self)
    if font == "GameFontNormalHuge" then fs:SetTextColor(1, 0.82, 0) end
    return fs
  end
  function o:CreateTexture() return obj(self) end
  -- left, bottom on the current screen, in the frame's own (scaled) units
  function o:Rect()
    local p, _, rp, x, y = unpack(self.point)
    local s = self:GetScale()
    return UIParent:GetWidth() / s * (FX[rp] or 0.5) + (x or 0) - self.w * (FX[p] or 0.5),
      UIParent:GetHeight() / s * (FY[rp] or 0.5) + (y or 0) - self.h * (FY[p] or 0.5)
  end
  function o:GetLeft() return (self:Rect()) end
  function o:SetClampedToScreen(on) self.clamp = on end
  function o:IsClampedToScreen() return self.clamp == true end
  function o:SetFrameLevel(n) self.level = n end
  function o:SetPropagateKeyboardInput(on)
    assert(not combat, "key propagation changed in combat")
    self.propagate = on
  end
  function o:GetCenter() local l, b = self:Rect() return l + self.w / 2, b + self.h / 2 end
  function o:GetTop() local _, b = self:Rect() return b + self.h end
  return o
end
UIParent, GameFontNormalLarge, DEFAULT_CHAT_FRAME = obj(), obj(), obj()
UIParent:SetSize(1920, 1080)
function CreateFrame(kind, name, parent, template)
  local o = obj(parent)
  if kind == "EditBox" then
    function o:IsEnabled() return self.enabled end
    function o:HasFocus() return self.focused == true end
    function o:SetFocus()
      if self.enabled and self:IsVisible() and not self:HasFocus() then
        self.focused = true
        if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
      end
    end
    function o:ClearFocus() self.focused = false end
  end
  if kind == "DropdownButton" then
    function o:SetMenuOpen(open) self.menuOpen = open end
    function o:IsMenuOpen() return self.menuOpen == true end
    function o:CloseMenu() self:SetMenuOpen(false) end
  end
  if template == "ActionButtonSpellAlertTemplate" then
    o.ProcStartFlipbook, o.ProcLoopFlipbook, o.ProcStartAnim, o.ProcLoop = obj(o), obj(o), obj(o), obj(o)
  end
  o.kind, o.template = kind, template
  if name then _G[name] = o end
  frames[#frames + 1] = o
  return o
end
function GetTime() return now end
-- like Forever: a surname as the second result, and no realm name
PLAYER_NAME, SURNAME = "Tester", "Testson"
function UnitName() return PLAYER_NAME, SURNAME end
function GetRealmName() return "" end
keysDown = {}
function IsKeyDown(key) return keysDown[key] == true end
function GetLocale() return LOCALE end
function InCombatLockdown() return combat end
function UnitIsDeadOrGhost() return false end
function GetInventoryItemID() end
Enum = { WeaponSlot = { MainHand = 0, OffHand = 1 } }
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
C_Timer = { After = function(_, f) timers[#timers + 1] = f end, NewTicker = function() end }
C_UnitAuras = { GetPlayerAuraBySpellID = function() return shield end }
C_Item = { GetWeaponEnchantInfo = function() return imbue and { { hasEnchant = true, timeLeft = imbue } } or {} end }
C_Spell = { GetSpellName = function() return "Lightning Shield" end, GetSpellInfo = function() return { spellID = 1 } end }
C_SpellBook = { IsSpellKnown = function() return true end }
SlashCmdList = {}
issecretvalue = function() return false end
errors = 0
geterrorhandler = function() return function() errors = errors + 1 end end
local lsm = {
  List = function() return { "Morpheus", "Expressway", "Broken" } end,
  Fetch = function(_, _, n) return ({ Expressway = "EXPR", Broken = "bad" })[n] end,
}
LibStub = function(n) return n == "LibSharedMedia-3.0" and lsm or nil end
ns = {}
function load_file(src, name) assert(loadstring(src, name))("Stormwatch", ns) end
'''


def load(files, before=""):
    """A fresh Lua with the stubs, then `before`, then the addon files."""
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(STUBS)
    lua.execute(before)
    for name in files:
        lua.globals()["load_file"]((ROOT / name).read_text(encoding="utf-8"), "@" + name)
    return lua


def run(tests, make):
    """Run each test in its own Lua; returns the number of failures."""
    failed = 0
    for title, code in tests.items():
        try:
            make().execute(code)
            print("ok  ", title)
        except Exception as e:  # noqa: BLE001
            failed += 1
            print("FAIL", title, "-", e)
    return failed
