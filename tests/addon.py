"""The whole addon on the stubs, in the order of the .toc, with helpers to log in,
click and fight. Shared by the tests that need more than one file.
"""
from stubs import ROOT, load

BEFORE = r'''
CLASS, prints, played, fighting = "SHAMAN", {}, {}, false
DEFAULT_CHAT_FRAME.AddMessage = function(_, m) prints[#prints + 1] = m end
function UnitClass() return "x", CLASS end
-- the event that starts a fight comes just before the lockdown
function UnitAffectingCombat() return fighting end
function UnitExists() return false end
function PlaySoundFile(f) played[#played + 1] = f return true end
function PlaySound(k) played[#played + 1] = k return true end
function IsShiftKeyDown() return false end
function CreateColor(...) return { ... } end
date = os.date
C_Spell.GetSpellTexture = function(id) return id end
C_Item.GetItemInfoInstant = function() end
Enum.NumericRuleFormatRounding = { Down = 0 }
-- the game's count formatter: the highest rule at or below the number wins.
-- formatterRejectsColors makes it raise on color codes, like a refusal would.
formatterRejectsColors = false
C_StringUtil = { CreateNumericRuleFormatter = function()
  local f = {}
  function f:SetBreakpoints(rules)
    for _, r in ipairs(rules) do
      if formatterRejectsColors and r.format:find("|c", 1, true) then error("format refused") end
    end
    self.rules = rules
  end
  function f:FormatNumber(n)
    local out = ""
    for _, r in ipairs(self.rules or {}) do if n >= r.threshold then out = r.format:format(n) end end
    return out
  end
  return f
end }
UISpecialFrames = {}
GameTooltip, SettingsPanel, ColorPickerFrame = CreateFrame("Frame"), CreateFrame("Frame"), CreateFrame("Frame")
ColorPickerFrame:Hide()
-- as Blizzard's: unapplied game settings keep the panel open behind a question
function SettingsPanel:HasUnappliedSettings() return self.unapplied == true end
function SettingsPanel:Close(skipGameMenu)
  self.closedWith = skipGameMenu
  if self.unapplied then self.asked = true else self:Hide() end
end
-- as Blizzard's: opening reports the color once, before the caller is done
function ColorPickerFrame:SetupColorPickerAndShow(info)
  self.swatchFunc, self.cancelFunc = info.swatchFunc, info.cancelFunc
  self:Pick(info.r, info.g, info.b)
  self:Show()
end
function ColorPickerFrame:Pick(r, g, b)
  assert(r >= 0 and r <= 1 and g >= 0 and g <= 1 and b >= 0 and b <= 1)
  self.rgb = { r, g, b }
  self.swatchFunc()
end
function ColorPickerFrame:GetColorRGB() return unpack(self.rgb) end
Settings = {
  RegisterVerticalLayoutCategory = function() return {}, { AddInitializer = function(_, b) menuButtons[#menuButtons + 1] = b end } end,
  RegisterAddOnCategory = function() end,
}
menuButtons = {}
function CreateSettingsButtonInitializer(_, text, click) return { text = text, click = click } end
local shared = LibStub
minimapLib = { Register = function(_, _, o, t) minimapObj, minimapTable = o, t end, Show = function() end, Hide = function() end }
LibStub = function(n)
  if n == "LibDataBroker-1.1" then return { NewDataObject = function(_, _, o) return o end } end
  return n == "LibDBIcon-1.0" and minimapLib or shared(n)
end
'''

HELPERS = r'''
function fire(event, ...)
  for i = 1, #frames do
    local f = frames[i]
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
function flush() for _ = 1, 5 do local t = timers; timers = {}; for _, f in ipairs(t) do f() end end end
function login(saved)
  StormwatchDB = saved
  fire("ADDON_LOADED", "Stormwatch"); fire("PLAYER_LOGIN"); flush()
end
function fight(on)
  fighting = on
  if on then fire("PLAYER_REGEN_DISABLED"); combat = true else combat = false; fire("PLAYER_REGEN_ENABLED") end
end
function click(b) if b.enabled then b.scripts.OnClick(b) end end
function choose(control, value)
  local selected = false
  control.menu(control, {
    SetScrollMode = function() end,
    CreateRadio = function(_, _, is, set, option)
      if option == value then set(option); selected = is(option) end
    end,
  })
  assert(selected, tostring(value))
end
function open() ns.OpenOptions(); W = StormwatchWindow; return W end
function go(key) click(W.nav[key]); return W.lists[key], W.stage.pages[key] end
function reminderFrame()
  for _, f in ipairs(frames) do
    if f.parent == UIParent and rawget(f, "text") and f.scripts.OnUpdate then return f end
  end
  error("missing reminder frame")
end
function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end
function copy(v) if type(v) ~= "table" then return v end local t = {} for k, x in pairs(v) do t[k] = copy(x) end return t end
function said(s) for _, m in ipairs(prints) do if m:find(s, 1, true) then return true end end return false end
function clean() assert(errors == 0 and ns.lastError == nil, ns.lastError) end
function value(key, n)
  local s = ns.SETTINGS[key]
  if s.kind == "toggle" then return not ns.db[key] end
  if s.kind == "color" then return n == 1 and "ff102030" or "ff405060" end
  if s.kind == "slider" then return n == 1 and s.hi or s.lo end
  for _, c in ipairs(ns.Choices(s)) do if c[1] ~= ns.db[key] then return c[1] end end
end
'''


def addon(extra=""):
    toc = (ROOT / "Stormwatch.toc").read_text(encoding="utf-8").splitlines()
    files = [f.strip() for f in toc if f.strip().endswith(".lua") and not f.startswith("Libs")]
    lua = load(files, BEFORE)
    lua.execute(HELPERS)
    lua.execute(extra)
    return lua
