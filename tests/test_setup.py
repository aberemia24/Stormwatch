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
function beginLogin(saved)
  StormwatchDB = saved
  fire("ADDON_LOADED", "Stormwatch"); fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
end
function login(saved) beginLogin(saved); flush() end
-- move mode's key catcher (the setup has its own, for Esc only)
function keys() for _, f in ipairs(frames) do if f.scripts.OnKeyDown and not rawget(f, "escapeOnly") then return f end end end
function setupKey(key, script)
  local setup = S()
  assert(setup.keyboard and setup:IsVisible())
  local handler = setup.scripts[script or "OnKeyDown"]
  if handler then handler(setup, key) end
  return not setup.propagate
end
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
    "false saved data still loads defaults without treating it as a new install": r'''
      login(false)
      assert(ns.db == StormwatchDB and ns.db.glow == ns.DEFAULTS.glow and ns.db.setupPending == nil)
      assert(ns.active and S() == nil); clean()''',
    "the setup hides the shield control when formatting is unavailable": r'''
      C_StringUtil = nil; login(nil)
      assert(shown() and S().steps[1].lists[2].controls.shieldNumber == nil)
      assert(not S().stage.pages.setup.digits:IsShown()); clean()''',
    "the shield sample is plain white when the client refuses colors": r'''
      formatterRejectsColors = true; login(nil); toggle("shieldNumber")
      local digits = S().stage.pages.setup.digits
      assert(digits:IsShown() and digits.txt == "2" and same(digits.rgb, { 1, 1, 1 }))
      flush(); assert(ns.shieldHost.colored == false); clean()''',
    "each setup switch changes its own remaining preview sample immediately": r'''
      login(nil); local p = S().stage.pages.setup
      for key, sample in pairs({ glow = p.bolt.glows.proc, ssAlert = p.strike.glows.proc, shockAlert = p.shock.glows.proc,
          tracker = p.icons[1], cc = p.cc, reminders = p.reminder }) do
        assert(sample:IsShown(), key)
        toggle(key); assert(not sample:IsShown(), key)
        if key == "tracker" then assert(not p.icons[2]:IsShown()) end
        if key == "ssAlert" then assert(p.bolt.glows.proc:IsShown()) end
        toggle(key); assert(sample:IsShown(), key)
      end
      flush(); clean()''',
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
    "loading screens and death put setup away without completing it": r'''
      login(nil); toggle("glow")
      for _, event in ipairs({ "PLAYER_LEAVING_WORLD", "PLAYER_ENTERING_WORLD", "PLAYER_DEAD" }) do
        assert(shown()); fire(event); flush()
        assert(not shown() and ns.db.setupPending == true and ns.db.glow == false, event)
        ns.OpenSetup()
      end
      UIParent:Hide(); assert(not S():IsVisible() and ns.db.setupPending == true)
      UIParent:Show(); assert(S():IsVisible()); clean()''',
    "it waits for the first loading screen": r'''
      StormwatchDB = nil; fire("ADDON_LOADED", "Stormwatch"); fire("PLAYER_LOGIN"); flush(); assert(S() == nil)
      fire("PLAYER_ENTERING_WORLD"); assert(S() == nil); flush(); assert(shown())
      click(S().close); ns.db.setupPending = true; fire("PLAYER_ENTERING_WORLD"); flush(); assert(not shown()); clean()''',
    "it does not open over the settings window, and keeps the flag": r'''
      fight(true); login(nil); open(); fight(false)
      assert(W:IsShown() and not shown() and ns.db.setupPending == true); clean()''',
    "the login timer leaves a manually opened setup on its current step": r'''
      beginLogin(nil); open(); click(go("general").buttons["Open setup"]); next()
      assert(shown() and S().step == 2)
      flush(); assert(shown() and S().step == 2 and ns.db.setupPending == true); clean()''',
    "the login timer does not interrupt an active mover": r'''
      local after = C_Timer.After
      local setupDue
      C_Timer.After = function(delay, f)
        if delay == 1 then setupDue = f else after(delay, f) end
      end
      beginLogin(nil); flush(); C_Timer.After = after
      assert(ns.overlayHost and setupDue and not shown())
      SlashCmdList.STORMWATCH("unlock"); assert(ns.unlocked)
      setupDue(); flush(); assert(ns.unlocked and not shown() and ns.db.setupPending == true)
      click(moveDone()); assert(not shown()); clean()''',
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
    "Escape closes the open sound menu first and preserves keyboard propagation": r'''
      login(nil); next(); assert(not setupKey("W"))
      local controls = S().steps[2].lists[1].controls
      for _, key in ipairs({ "alertSound", "ssSoundName", "shockSoundName" }) do
        local dropdown = controls[key] or S().steps[2].lists[2].controls[key]; dropdown:SetMenuOpen(true)
        assert(setupKey("ESCAPE") and not dropdown:IsMenuOpen())
        assert(shown() and S().step == 2 and ns.db.setupPending == true)
        assert(not setupKey("W", "OnKeyUp"))
      end
      assert(setupKey("ESCAPE") and not shown() and ns.db.setupPending == nil)
      ns.OpenSetup(); assert(shown() and S().propagate); clean()''',
    "both saved sounds in setup can be auditioned without changing settings": r'''
      login(nil); next(); played = {}; local before = copy(ns.db)
      local controls = S().steps[2].lists[1].controls
      choose(controls.alertSound, before.alertSound); assert(#played == 1)
      choose(controls.ssSoundName, before.ssSoundName); assert(#played == 2 and same(before, ns.db))
      choose(controls.alertSound, "bell"); assert(#played == 3 and ns.db.alertSound == "bell"); clean()''',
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
    "leaving the world during placement ends the setup handoff": r'''
      login(nil); next(); next(); click(button("Move frames"))
      assert(ns.unlocked and not shown())
      fire("PLAYER_LEAVING_WORLD"); fire("PLAYER_ENTERING_WORLD"); flush()
      assert(not shown() and not ns.unlocked and ns.db.setupPending == true); clean()''',
    "a mover startup error restores setup to step three for retry": r'''
      login(nil); next(); next()
      local sample = ns.overlayHost.preview
      local setShown = sample.SetShown
      sample.SetShown = function(self, on)
        if on then error("cannot show placement sample") end
        setShown(self, on)
      end
      click(button("Move frames"))
      assert(shown() and S().step == 3 and not ns.unlocked and not keys():IsVisible())
      assert(ns.db.setupPending == true and said("move mode could not start"))
      sample.SetShown = setShown; click(button("Move frames")); assert(ns.unlocked and not shown())
      click(moveDone()); assert(shown() and S().step == 3 and ns.db.setupPending == true)''',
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
    "reset refreshes the open setup, leaves the flag alone and rebuilds the overlay": r'''
      login(nil); toggle("overlay"); flush()
      local control, preview = S().steps[1].lists[1].controls.overlay, S().stage.pages.setup.overlay
      assert(control.edgeColor == ns.UI.COLORS.edge and not preview:IsShown() and ns.overlayHost == nil)
      SlashCmdList.STORMWATCH("reset")
      assert(shown() and S().step == 1 and ns.db.setupPending == true)
      assert(ns.db.overlay and control.edgeColor == ns.UI.COLORS.sky and preview:IsShown())
      flush(); assert(ns.overlayHost); clean()''',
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
