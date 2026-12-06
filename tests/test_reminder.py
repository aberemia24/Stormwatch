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
    "the sample shows until its timer ends, without rising above the window": r'''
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
    lua = load(["Core.lua", "Tracker.lua"], f'LOCALE = "{locale}"; ns.AddUnlocker = function() end')
    lua.execute(SETUP)
    lua.execute("setup()")
    return lua


failed = run(TESTS, runtime)
for locale, count in (("enUS", 4), ("ruRU", 4), ("koKR", 1), ("zhCN", 1)):
    n = runtime(locale).eval("#ns.FONTS")
    failed += n != count
    print("ok  " if n == count else "FAIL", "built-in fonts on", locale, n)
sys.exit(1 if failed else 0)
