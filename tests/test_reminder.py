"""Reminder text checks against stubbed WoW frames.

Run from anywhere: python tests/test_reminder.py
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
local function obj()
  local o = { scripts = {}, alpha = 1, scale = 1, shown = true, w = 0, h = 0 }
  setmetatable(o, { __index = function(_, k)
    if type(k) == "string" and k:match("^%u") then return function() end end
  end })
  function o:SetScript(k, f) self.scripts[k] = f end
  function o:Show() self.shown = true end
  function o:Hide() self.shown = false end
  function o:SetAlpha(a) self.alpha = a end
  function o:SetTextScale(a) self.scale = a end
  function o:SetText(a) self.txt = a; self.sets = (self.sets or 0) + 1 end
  function o:SetPoint(...) self.point = { ... } end
  function o:SetFrameStrata(s) self.strata = s end
  function o:SetSize(w, h) self.w, self.h = w, h end
  function o:GetStringWidth() return #self.txt * 10 end
  function o:GetStringHeight() local _, n = self.txt:gsub("\n", ""); return 24 * (n + 1) end
  function o:SetFont(f, s, fl) if f == "bad" then return false end self.font = { f, s, fl } return true end
  function o:GetFont() return "FRIZ", 16, "" end
  function o:CreateFontString() return obj() end
  function o:CreateTexture() return obj() end
  -- left, bottom on a 1920 x 1080 screen
  function o:Rect()
    local p, _, rp, x, y = unpack(self.point)
    return 1920 * (FX[rp] or 0.5) + x - self.w * (FX[p] or 0.5), 1080 * (FY[rp] or 0.5) + y - self.h * (FY[p] or 0.5)
  end
  function o:GetCenter() local l, b = self:Rect() return l + self.w / 2, b + self.h / 2 end
  function o:GetTop() local _, b = self:Rect() return b + self.h end
  return o
end
UIParent, GameFontNormalLarge, DEFAULT_CHAT_FRAME = obj(), obj(), obj()
function CreateFrame() local o = obj(); frames[#frames + 1] = o; return o end
function GetTime() return now end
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
ns = { AddUnlocker = function() end }
function load_file(src, name) assert(loadstring(src, name))("Stormwatch", ns) end
function setup()
  ns.db = {}
  for k, v in pairs(ns.DEFAULTS) do ns.db[k] = v end
  ns.active, ns.Traveling = true, function() return false end
  for _, f in ipairs(frames) do
    if rawget(f, "text") and f.scripts.OnUpdate then R = f end
    if f.scripts.OnEvent then EV = f end
  end
  T = R.text
  ns.PlaceReminder()
  ns.UpdateReminders()
end
function tick(s) now = now + s; R.scripts.OnUpdate(R) end
function flush() local t = timers; timers = {}; for _, f in ipairs(t) do f() end end
function has(s) return T.txt:find(s, 1, true) ~= nil end
function still() return T.alpha == 1 and T.scale == 1 and T.point[3] == 0 end
'''

TESTS = {
    "each kind of line uses its own color": r'''
      imbue = 60000; ns.db.remindColor, ns.db.remindWarnColor = "ff112233", "ff445566"
      ns.UpdateReminders()
      assert(has("|cff112233Lightning Shield missing|r") and has("|cff445566Main hand: imbue 1:00 left|r"), T.txt)''',
    "switching effects leaves nothing behind": r'''
      for _, e in ipairs(ns.REMIND_EFFECTS) do
        ns.db.remindEffect = e.key; ns.StyleReminder(); tick(0.5)
        assert(e.key == "none" or not still() or not has("|cffff6060"), e.key .. " does nothing")
        ns.db.remindEffect = "none"; ns.StyleReminder(); ns.UpdateReminders(); tick(0.5)
        assert(still() and has("|cffff6060"), e.key)
      end''',
    "restyling keeps the running effect's phase": r'''
      tick(0.5); local a = T.alpha; assert(a < 0.4)
      ns.db.remindSize = 30; ns.StyleReminder(); tick(0); assert(T.alpha == a)''',
    "a missing or broken shared font falls back": r'''
      ns.db.remindFont = "lsm:Expressway"; ns.PlaceReminder(); assert(T.font[1] == "EXPR")
      for _, f in ipairs({ "lsm:Broken", "lsm:Gone", "nonsense" }) do
        ns.db.remindFont = f; R.point = nil; ns.PlaceReminder(); assert(T.font[1] == "FRIZ" and R.point, f)
      end
      LibStub = nil; ns.db.remindFont = "lsm:Expressway"; ns.PlaceReminder(); assert(T.font[1] == "FRIZ")''',
    "combat hides a running sample": r'''
      ns.SampleReminder(); assert(R.shown and R.strata == "TOOLTIP" and has("ffd100"))
      combat = true; EV.scripts.OnEvent(EV, "PLAYER_REGEN_DISABLED"); assert(not R.shown)
      flush(); assert(R.strata == "MEDIUM" and not R.shown)''',
    "the text stays where it was put": r'''
      for _, p in ipairs({ ns.DEFAULTS.remindPoint, { "TOPLEFT", "UIParent", "TOPLEFT", 300, -200 }, { "RIGHT", "UIParent", "RIGHT", -50, 10 } }) do
        R:SetSize(260, 20); R:SetPoint(unpack(p)); local x, top = R:GetCenter(), R:GetTop()
        ns.db.remindPoint = p; ns.PlaceReminder()
        for _, i in ipairs({ 60000, false }) do
          imbue = i or nil; ns.UpdateReminders()
          assert(R:GetCenter() == x and R:GetTop() == top)
        end
      end
      -- a drag may leave any anchor behind
      R:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -100, 100); local x, top = R:GetCenter(), R:GetTop()
      R.scripts.OnDragStop(R); ns.PlaceReminder(); imbue = 60000; ns.UpdateReminders()
      assert(R:GetCenter() == x and R:GetTop() == top)''',
    "the drag label holds still": r'''
      tick(0.5); ns.unlocked = true; ns.UpdateReminders(); tick(0.3); assert(has("drag me") and still())
      ns.SampleReminder(); tick(0.3); assert(not still())''',
    "a failing effect stops after one report": r'''
      ns.REMIND_EFFECTS[2].run = function() error("boom") end
      ns.StyleReminder(); tick(0.1); tick(0.1); assert(errors == 1)''',
}


def runtime(locale="enUS"):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.globals()["LOCALE"] = locale
    lua.execute(STUBS)
    for name in ("Core.lua", "Tracker.lua"):
        lua.globals()["load_file"]((ROOT / name).read_text(encoding="utf-8"), "@" + name)
    lua.execute("setup()")
    return lua


failed = 0
for title, code in TESTS.items():
    try:
        runtime().execute(code)
        print("ok  ", title)
    except Exception as e:  # noqa: BLE001
        failed += 1
        print("FAIL", title, "-", e)
for locale, count in (("enUS", 4), ("ruRU", 4), ("koKR", 1), ("zhCN", 1)):
    n = runtime(locale).eval("#ns.FONTS")
    failed += n != count
    print("ok  " if n == count else "FAIL", "built-in fonts on", locale, n)
sys.exit(1 if failed else 0)
