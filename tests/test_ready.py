"""The ready alerts (Ready.lua): Stormstrike and the shocks side by side.

Run from anywhere: python tests/test_ready.py
Stormstrike's own rules (opener, GCD, tracker glow) are in test_settings.py.
"""
import sys

from addon import addon
from stubs import run

HELP = r'''
NAMES = { [17364] = "Stormstrike", [8042] = "Earth Shock", [8050] = "Flame Shock", [8056] = "Frost Shock",
  [10412] = "Earth Shock", [403] = "Lightning Bolt" }
C_Spell.GetSpellName = function(id) return NAMES[id] or "Spell " .. tostring(id) end
-- the spellbook finds a known spell by name and answers with its known rank
book = { Stormstrike = 17364, ["Earth Shock"] = 10412, ["Flame Shock"] = 8050 }
C_Spell.GetSpellInfo = function(name) return book[name] and { spellID = book[name] } end
C_SpellBook.IsSpellKnown = function() return false end
SECRET = {}
issecretvalue = function(v) return rawequal(v, SECRET) end
READY = { isActive = false, startTime = SECRET, duration = SECRET }
CD = { isActive = true, isOnGCD = false, startTime = SECRET, duration = SECRET }
GCD = { isActive = true, isOnGCD = true, startTime = SECRET, duration = SECRET }
flags, reads = { [17364] = READY, [10412] = READY }, {}
C_Spell.GetSpellCooldown = function(id) reads[id] = (reads[id] or 0) + 1; return flags[id] end
bars = { 17364, 10412, 8050, 8056, 403 }
GetActionInfo = function(slot) return "spell", bars[slot] end
for i = 1, #bars do
  local b = CreateFrame("Button"); b.action = i; b.GetObjectType = function() return "Button" end
  _G["ActionButton" .. i] = b
end
function start(saved)
  login(saved); flush(); STRIKE, SHOCK = ns.READY[1], ns.READY[2]
  local n = 0
  for _, f in ipairs(frames) do if f.events.SPELL_UPDATE_COOLDOWN and f.scripts.OnUpdate then poll = f; n = n + 1 end end
  assert(n == 1, "poll frames: " .. n)
  played = {}
end
function cooldown(ss, shock) flags[17364], flags[10412] = ss, shock; now = now + 2; fire("SPELL_UPDATE_COOLDOWN") end
function tick() now = now + 0.2; poll.scripts.OnUpdate(poll, 0.2) end
function lit(a) local n = 0; for _, g in pairs(a.glows) do if g:IsShown() then n = n + 1 end end return n end
function heard(name) local n = 0; for _, f in ipairs(played) do if tostring(f):find(name, 1, true) then n = n + 1 end end return n end
function said(s) for _, m in ipairs(prints) do if m:find(s, 1, true) then return true end end return false end
function clean() assert(errors == 0, errors .. " errors") end
'''

TESTS = {
    "every shock button glows while the shared cooldown is ready, silent by default": r'''
      start({}); assert(SHOCK.count == 3 and STRIKE.count == 1 and lit(SHOCK) == 0)
      assert(SHOCK.glows[ActionButton2] and SHOCK.glows[ActionButton3] and SHOCK.glows[ActionButton4] and not SHOCK.glows[ActionButton1])
      fight(true); assert(lit(SHOCK) == 3 and lit(STRIKE) == 1)
      cooldown(READY, CD); assert(lit(SHOCK) == 0 and lit(STRIKE) == 1)
      flags[10412] = READY; tick(); assert(lit(SHOCK) == 3 and #played == 0)
      assert(reads[10412] and not reads[8042] and not reads[8050]) -- the known rank of the first known shock
      fight(false); assert(lit(SHOCK) == 0 and lit(STRIKE) == 0); clean()''',
    "the shock sound plays once per real cooldown when turned on": r'''
      start({ shockSound = true, ssSound = false }); fight(true); assert(#played == 0)
      cooldown(READY, GCD); assert(lit(SHOCK) == 3); cooldown(READY, READY); assert(#played == 0)
      cooldown(READY, CD); cooldown(READY, GCD); assert(lit(SHOCK) == 0)
      flags[10412] = READY; tick(); tick(); assert(#played == 1 and heard("bell") == 1); clean()''',
    "Stormstrike and the shocks ready together: both glow and both sound": r'''
      start({ shockSound = true }); fight(true); cooldown(CD, CD); assert(lit(SHOCK) == 0 and lit(STRIKE) == 0)
      flags[17364], flags[10412] = READY, READY; tick()
      assert(lit(SHOCK) == 3 and lit(STRIKE) == 1 and #played == 2 and heard("bell") == 1 and heard("strike") == 1); clean()''',
    "a failure in one alert leaves the other working": r'''
      start({ shockSound = true }); fight(true); cooldown(CD, CD)
      local play = ns.PlaySoundEntry
      ns.PlaySoundEntry = function(key) if key == "strike" then error("no sound") end return play(key) end
      flags[17364], flags[10412] = READY, READY; tick()
      assert(errors == 1 and heard("bell") == 1 and lit(SHOCK) == 3)''',
    "no shock known: nothing glows, sounds or fails, and status says so": r'''
      book = { Stormstrike = 17364 }; bars = { 17364, 403, 403, 403, 403 }
      start({ shockSound = true }); fight(true); cooldown(CD, CD); cooldown(READY, READY); tick()
      assert(lit(SHOCK) == 0 and lit(STRIKE) == 1 and heard("bell") == 0 and heard("strike") == 1)
      assert(not reads[8042] and not reads[10412]); fight(false)
      SlashCmdList.STORMWATCH("status")
      assert(said("Shock buttons that glow when ready: 0 (glow on, sound off, not known)") == false)
      assert(said("Shock buttons that glow when ready: 0 (glow on, sound on, not known)"))
      assert(said("Stormstrike buttons that glow when ready: 1 (glow on, sound on)")); clean()''',
    "an update keeps the Stormstrike glow off and adds the shock glow without its sound": r'''
      start({ ssAlert = false, ssSound = false })
      assert(ns.db.ssAlert == false and ns.db.ssTrackGlow == false and ns.db.shockAlert == true and ns.db.shockSound == false)
      fight(true); assert(lit(STRIKE) == 0 and lit(SHOCK) == 3)
      cooldown(CD, CD); cooldown(READY, READY); assert(#played == 0 and lit(STRIKE) == 0 and lit(SHOCK) == 3); clean()''',
    "a fight opened with a shock sounds when its cooldown ends": r'''
      start({ shockSound = true, ssSound = false })
      flags[10412] = { isActive = true, isOnGCD = false, startTime = now, duration = 6 }
      fire("SPELL_UPDATE_COOLDOWN"); fight(true); assert(lit(SHOCK) == 0)
      flags[10412] = READY; now = now + 6; tick(); tick(); assert(#played == 1 and lit(SHOCK) == 3); clean()''',
    "ignoring the global cooldown is separate for each alert": r'''
      local asked = {}
      C_Spell.GetSpellCooldownDuration = function(id, skip)
        assert(skip == true); asked[id] = true; return { IsZero = function() return true end }
      end
      start({ shockIgnoreGCD = true }); fight(true); cooldown(CD, CD)
      assert(lit(SHOCK) == 3 and lit(STRIKE) == 0 and asked[10412] and not asked[17364])
      -- a bar change in the fight: only a button that still holds a shock stays lit
      bars[3] = 403; fire("ACTIONBAR_SLOT_CHANGED", 3); tick()
      assert(SHOCK.glows[ActionButton2]:IsShown() and not SHOCK.glows[ActionButton3]:IsShown()); clean()''',
    "a bar change hides the glows until the scan after the fight": r'''
      start({}); fight(true); assert(lit(SHOCK) == 3)
      bars[4] = 403; fire("ACTIONBAR_SLOT_CHANGED", 4); assert(lit(SHOCK) == 0 and lit(STRIKE) == 0)
      flush(); fight(false); flush(); assert(SHOCK.count == 2 and not SHOCK.glows[ActionButton4])
      fight(true); assert(lit(SHOCK) == 2); clean()''',
    "switched off: the glows go and the cooldown is not read": r'''
      start({ shockAlert = false }); assert(SHOCK.count == 0 and next(SHOCK.glows) == nil)
      reads = {}; fight(true); cooldown(CD, CD); tick(); assert(not reads[10412] and reads[17364]); fight(false)
      ns.ChangeSetting("shockAlert", true); flush(); assert(SHOCK.count == 3); clean()''',
    "the on-screen test shows the shock glows": r'''
      start({}); SlashCmdList.STORMWATCH("test"); assert(lit(SHOCK) == 3 and lit(STRIKE) == 1)
      flush(); assert(lit(SHOCK) == 0 and lit(STRIKE) == 0); clean()''',
}


sys.exit(1 if run(TESTS, lambda: addon(HELP)) else 0)
