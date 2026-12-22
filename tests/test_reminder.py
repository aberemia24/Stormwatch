"""Reminder text checks against stubbed WoW frames.

Run from anywhere: python tests/test_reminder.py
"""
import sys

from stubs import load, run

SETUP = r'''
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
    "combat-only reminders start at the event and end immediately by default": r'''
      ns.db.remindCombatOnly = true; ns.UpdateReminders(); assert(not R.shown)
      EV.scripts.OnEvent(EV, "PLAYER_REGEN_DISABLED")
      assert(R.shown and has("Shield missing") and has("weapon imbue missing"))
      combat = true; shield = {}; imbue = 3600000; ns.UpdateReminders(); assert(not R.shown)
      shield = nil; ns.UpdateReminders(); assert(R.shown)
      combat = false; EV.scripts.OnEvent(EV, "PLAYER_REGEN_ENABLED"); assert(not R.shown)''',
    "post-combat reminders expire ten seconds after the most recent fight": r'''
      ns.db.remindCombatOnly, ns.db.remindAfterCombat = true, true
      local function fight(on)
        combat = on; EV.scripts.OnEvent(EV, on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
      end
      fight(true); fight(false); assert(R.shown); local first = table.remove(timers)
      now = 105; fight(true); fight(false); now = 110; first(); assert(R.shown)
      now = 114.9; ns.UpdateReminders(); assert(R.shown)
      now = 115; flush(); assert(not R.shown)
      ns.db.remindCombatOnly = false; ns.UpdateReminders(); assert(R.shown); fight(true); assert(not R.shown)''',
    "unreadable shields do not trigger missing warnings or hide readable imbues": r'''
      ns.db.remindCombatOnly = true; combat = true
      C_Secrets = { ShouldSpellAuraBeSecret = function() return true end }
      ns.UpdateReminders(); assert(R.shown and not has("Shield missing") and has("weapon imbue missing"))
      C_Secrets = nil
      C_UnitAuras.GetPlayerAuraBySpellID = function() error("restricted") end
      ns.UpdateReminders(); assert(R.shown and not has("Shield missing") and has("weapon imbue missing"))
      C_Item.GetWeaponEnchantInfo = function() error("restricted") end
      ns.UpdateReminders(); assert(not R.shown)''',
    "a short enchant next to a fresh imbue is not an imbue running out": r'''
      shield = {}; local list = { { hasEnchant = true, timeLeft = 280000 }, { hasEnchant = true, timeLeft = 1700000 } }
      C_Item.GetWeaponEnchantInfo = function() return list end
      ns.UpdateReminders(); assert(not R.shown)
      list[1], list[2] = list[2], list[1]; ns.UpdateReminders(); assert(not R.shown)
      list[1].timeLeft = 285000; ns.UpdateReminders(); assert(R.shown and has("imbue 4:45 left"), T.txt)
      list = { { hasEnchant = false, timeLeft = 0 } }; ns.UpdateReminders(); assert(has("weapon imbue missing"))
      list = { { hasEnchant = true, timeLeft = 90000, enchantID = 283, enchantType = 3 } }
      assert(ns.EnchantStatus():find("main hand ID 283 type 3 (1:30 left)", 1, true), ns.EnchantStatus())
      C_Item.GetWeaponEnchantInfo = function() error("restricted") end; assert(ns.EnchantStatus() == "none")''',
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
      ns.SampleReminder(); assert(R.shown and has("ffd100"))
      combat = true; EV.scripts.OnEvent(EV, "PLAYER_REGEN_DISABLED"); assert(not R.shown)
      flush(); assert(not R.shown)''',
    "the sample shows until its timer ends": r'''
      shield = {}; imbue = 3600000; ns.UpdateReminders(); assert(not R.shown)
      ns.SampleReminder(); assert(R.shown and has("missing") and R.strata == nil)
      flush(); assert(not R.shown and R.strata == nil)''',
    "the text stays where it was put": r'''
      for _, p in ipairs({ ns.DEFAULTS.remindPoint, { "TOPLEFT", "UIParent", "TOPLEFT", 300, -200 }, { "RIGHT", "UIParent", "RIGHT", -50, 10 } }) do
        R:SetSize(260, 20); R:SetPoint(unpack(p)); local x, top = R:GetCenter(), R:GetTop()
        ns.db.remindPoint = p; ns.PlaceReminder()
        for _, i in ipairs({ 60000, false }) do
          imbue = i or nil; ns.UpdateReminders()
          assert(R:GetCenter() == x and R:GetTop() == top)
        end
      end
      -- as move mode saves it
      ns.db.remindPoint = { "TOP", "UIParent", "BOTTOMLEFT", 60, 500 }; ns.PlaceReminder(); imbue = 60000; ns.UpdateReminders()
      assert(R:GetCenter() == 60 and R:GetTop() == 500)''',
    "the drag label holds still": r'''
      tick(0.5); ns.unlocked = true; ns.UpdateReminders(); tick(0.3); assert(has("drag me") and still())
      ns.SampleReminder(); tick(0.3); assert(not still())''',
    "a failing effect stops after one report": r'''
      ns.REMIND_EFFECTS[2].run = function() error("boom") end
      ns.StyleReminder(); tick(0.1); tick(0.1); assert(errors == 1)''',
}


def runtime(locale="enUS"):
    lua = load(["Core.lua", "Mover.lua", "Tracker.lua"], f'LOCALE = "{locale}"')
    lua.execute(SETUP)
    lua.execute("setup()")
    return lua


failed = run(TESTS, runtime)
for locale, count in (("enUS", 4), ("ruRU", 4), ("koKR", 1), ("zhCN", 1)):
    n = runtime(locale).eval("#ns.FONTS")
    failed += n != count
    print("ok  " if n == count else "FAIL", "built-in fonts on", locale, n)
sys.exit(1 if failed else 0)
