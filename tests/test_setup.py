"""First-time setup checks against stubbed WoW frames (A5, A6, E8, E9).

Run from anywhere: python tests/test_setup.py
"""
import sys

from addon import addon

HELP = r'''
function dump(v)
  if type(v) == "table" then
    local p = {}
    for k, x in pairs(v) do p[#p + 1] = "[" .. dump(k) .. "]=" .. dump(x) end
    return "{" .. table.concat(p, ",") .. "}"
  end
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end
function button(text)
  for _, f in ipairs(frames) do
    if rawget(f, "label") and f.label.txt == text and f:IsVisible() then return f end
  end
end
function moveDone()
  for _, f in ipairs(frames) do
    if rawget(f, "label") and f.label.txt == "Done" and f:IsVisible() and not (StormwatchWindow and f == StormwatchWindow.done) then
      return f
    end
  end
end
-- the game's order: the setup opens 1 s after the first loading screen
function login(saved)
  StormwatchDB = saved
  fire("ADDON_LOADED", "Stormwatch"); fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD"); flush()
end
-- move mode's key catcher (the setup has its own, for Esc only)
function keys() for _, f in ipairs(frames) do if f.scripts.OnKeyDown and not rawget(f, "escapeOnly") then return f end end end
function setupKey(key) S().scripts.OnKeyDown(S(), key); return not S().propagate end
function esc() local k = keys(); keysDown.ESCAPE = true; k.scripts.OnKeyDown(k, "ESCAPE"); keysDown.ESCAPE = nil end
function S() return StormwatchSetup end
function shown() return S() ~= nil and S():IsShown() end
function toggle(key) local c = S().steps[1].lists[1].controls[key] or S().steps[1].lists[2].controls[key]; click(c) end
function next() click(S().go) end
'''

# One session: the code runs after a fresh load of the addon
SINGLE = {
    "a new install opens the setup at login, on the first step, with the current values": r'''
      login(nil); clean()
      assert(shown() and S().step == 1 and ns.db.setupPending == true)
      assert(S().stage:IsShown() and S().stage.pages.setup:IsShown())
      local lists = S().steps[1].lists
      assert(lists[2].controls.shieldNumber ~= nil and lists[1].controls.overlay ~= nil)
      toggle("shieldNumber"); toggle("overlay")
      assert(ns.db.shieldNumber == true and ns.db.overlay == false)
      local p = S().stage.pages.setup
      assert(p.digits:IsShown() and not p.overlay:IsShown())
      flush(); assert(ns.shieldHost ~= nil and ns.overlayHost == nil); clean()''',
    "an update from older settings does not open it": r'''
      login({ glow = false }); flush(); assert(S() == nil and ns.db.setupPending == nil); clean()''',
    "Finish, Skip, X and Esc clear the flag and keep the settings": r'''
      login(nil); toggle("cc"); local before = copy(ns.db); before.setupPending = nil
      next(); assert(S().step == 2 and S().back:IsShown() and not S().stage:IsShown())
      click(S().back); assert(S().step == 1); next(); next(); assert(S().step == 3 and S().go.label.txt == "Finish")
      next(); assert(not shown() and ns.db.setupPending == nil and said("all set"))
      for k, v in pairs(before) do assert(same(v, ns.db[k]), k) end
      ns.db.setupPending = true; ns.OpenSetup(); click(button("Skip setup"))
      assert(not shown() and ns.db.setupPending == nil and said("setup skipped"))
      ns.db.setupPending = true; ns.OpenSetup(); click(S().close); assert(not shown() and ns.db.setupPending == nil)
      ns.db.setupPending = true; ns.OpenSetup()
      assert(not setupKey("W") and shown() and ns.db.setupPending == true)
      assert(setupKey("ESCAPE") and not shown() and ns.db.setupPending == nil)
      for _, name in ipairs(UISpecialFrames) do assert(name ~= "StormwatchSetup") end
      for k, v in pairs(before) do assert(same(v, ns.db[k]), k) end; clean()''',
    "a hide by the game (loading screen, death, Alt+Z) is not a close": r'''
      login(nil); S():Hide(); assert(ns.db.setupPending == true)
      ns.OpenSetup(); fire("PLAYER_ENTERING_WORLD"); flush(); assert(shown() and ns.db.setupPending == true); clean()''',
    "it waits for the first loading screen": r'''
      StormwatchDB = nil; fire("ADDON_LOADED", "Stormwatch"); fire("PLAYER_LOGIN"); flush(); assert(S() == nil)
      fire("PLAYER_ENTERING_WORLD"); assert(S() == nil); flush(); assert(shown())
      click(S().close); ns.db.setupPending = true; fire("PLAYER_ENTERING_WORLD"); flush(); assert(not shown()); clean()''',
    "it does not open over the settings window, and keeps the flag": r'''
      fight(true); login(nil); open(); fight(false)
      assert(W:IsShown() and not shown() and ns.db.setupPending == true); clean()''',
    "a window that fails to build leaves the setup open": r'''
      login(nil); assert(shown())
      ns.BuildPreview = function() error("window build failed") end
      ns.OpenOptions(); assert(StormwatchWindow == nil or not StormwatchWindow:IsShown())
      assert(shown() and ns.db.setupPending == true)''',
    "a fight closes it, keeps the choices and the flag": r'''
      login(nil); toggle("tracker"); assert(ns.db.tracker == false)
      fight(true); assert(not shown() and ns.db.setupPending == true and ns.db.tracker == false)
      assert(said("combat started: setup closed. It opens again at your next login."))
      ns.OpenSetup(); assert(not shown() and said("not in combat."))
      fight(false); assert(not shown()); clean()''',
    "a fight closes a setup opened by hand without promising the next login": r'''
      login({}); open(); local b = go("general").buttons["Open setup"]; assert(b.enabled)
      click(b); assert(shown() and not W:IsShown() and ns.db.setupPending == nil)
      fight(true); assert(not shown() and said("Open it again from General"))
      open(); assert(not go("general").buttons["Open setup"].enabled); clean()''',
    "it waits for the interface to come back (intro cinematic)": r'''
      UIParent:Hide(); login(nil); assert(not shown() and S() == nil)
      UIParent:Show(); flush(); assert(shown() and S().step == 1); clean()''',
    "a login in combat opens it when the fight ends": r'''
      fight(true); login(nil); assert(not shown())
      fight(false); assert(shown() and S().step == 1); clean()''',
    "placing opens move mode and Done or Esc comes back to step 3": r'''
      login(nil); next(); next(); click(button("Move frames"))
      assert(ns.unlocked and not shown() and ns.db.setupPending == true)
      click(button("Done")); assert(not ns.unlocked and shown() and S().step == 3)
      click(button("Move frames")); assert(ns.unlocked and not shown())
      esc(); assert(not ns.unlocked and shown() and S().step == 3)
      click(S().back); SlashCmdList.STORMWATCH("unlock"); assert(not shown())
      click(moveDone()); assert(shown() and S().step == 2)
      assert(StormwatchWindow == nil or not StormwatchWindow:IsShown()); clean()''',
    "a fight during placing ends both": r'''
      login(nil); next(); next(); click(button("Move frames")); prints = {}
      fight(true); assert(not ns.unlocked and not shown() and ns.db.setupPending == true)
      assert(said("combat started: move mode is over") and said("combat started: setup closed. It opens again"))
      fight(false); assert(not shown() and not ns.unlocked); clean()''',
    "locking during placing closes it and keeps the flag": r'''
      login(nil); next(); next(); click(button("Move frames")); ns.SetUnlocked(false)
      assert(not shown() and ns.db.setupPending == true and said("setup closed. It opens again")); clean()''',
    "the window and the setup are never open together": r'''
      login(nil); open(); assert(W:IsShown() and not shown() and ns.db.setupPending == true)
      click(go("general").buttons["Open setup"]); assert(shown() and not W:IsShown() and S().step == 1)
      next(); next(); click(button("Move frames")); open(); assert(W:IsShown() and ns.unlocked)
      click(moveDone()); assert(not shown() and not ns.unlocked and W:IsShown() and ns.db.setupPending == true)
      SlashCmdList.STORMWATCH("unlock"); ns.OpenSetup(); assert(shown() and not ns.unlocked and not W:IsShown())
      open(); click(W.test); ns.OpenSetup(); flush(); assert(shown() and not W:IsShown()); clean()''',
    "reset leaves the flag alone": r'''
      login(nil); click(S().close); ns.db.setupPending = true
      assert(ns.ResetSettings() and ns.db.setupPending == true); clean()''',
}

# Two sessions: the first one's saved settings are loaded into the second
RELOG = {
    "E8: a new install on another class opens the setup on the shaman": (r'''
      CLASS = "MAGE"; local n = #frames; login(nil); flush()
      assert(#frames == n and StormwatchSetup == nil and StormwatchDB.setupPending == true)
      SlashCmdList.STORMWATCH("")
      assert(StormwatchSetup == nil and #frames == n)''', r'''
      login(SAVED); assert(shown() and S().step == 1); clean()'''),
    "E9: after a reload with the setup half done it opens again, with the choices": (r'''
      login(nil); toggle("glow"); next(); choose(S().steps[2].lists[1].controls.alertSound, "bell")''', r'''
      login(SAVED); assert(shown() and S().step == 1 and ns.db.glow == false and ns.db.alertSound == "bell"); clean()'''),
    "E9: closed by a fight, it opens again at the next login": (r'''
      login(nil); fight(true); fight(false); assert(not shown())''', r'''
      login(SAVED); assert(shown()); clean()'''),
    "A5: after Finish it does not open again": (r'''
      login(nil); next(); next(); next()''', r'''
      login(SAVED); assert(S() == nil and ns.db.setupPending == nil); clean()'''),
    "A5: after Skip it does not open again": (r'''
      login(nil); click(button("Skip setup"))''', r'''
      login(SAVED); assert(S() == nil); clean()'''),
}


def main():
    failed = 0
    tests = [(t, (c,)) for t, c in SINGLE.items()] + list(RELOG.items())
    for title, codes in tests:
        try:
            lua = addon(HELP)
            lua.execute(codes[0])
            if len(codes) > 1:
                saved = lua.eval("dump(StormwatchDB)")
                lua = addon(HELP)
                lua.execute("SAVED = " + str(saved))
                lua.execute(codes[1])
            print("ok  ", title)
        except Exception as e:  # noqa: BLE001
            failed += 1
            print("FAIL", title, "-", e)
    return failed


sys.exit(1 if main() else 0)
