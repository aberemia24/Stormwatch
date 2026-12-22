"""Probe checks: shaman-only, per character, cooldown records and talent trees.

Run from anywhere: python tests/test_probe.py
Loads the whole addon in the order of the .toc. A test that needs a /reload
or another character saves StormwatchDB as Lua text and boots a new runtime.
"""
import sys

from addon import addon
from stubs import run

PROBE = r'''
KEY = "Tester Testson"
SECRET = setmetatable({}, { __index = function() error("secret indexed") end, __lt = function() error("secret compared") end })
issecretvalue = function(v) return rawequal(v, SECRET) end
-- spells by ID: the name "s<id>" resolves back to that ID
C_Spell.GetSpellName = function(id) return "s" .. id end
C_Spell.GetSpellInfo = function(name) return { spellID = tonumber(name:sub(2)) } end
cds = {}
function setcd(id, active, gcd) cds[id] = { isActive = active, isOnGCD = gcd, startTime = 0, duration = 0 } end
C_Spell.GetSpellCooldown = function(id) return cds[id] or { isActive = false, isOnGCD = false, startTime = 0, duration = 0 } end
specRaw, points, specCount = 2, { 0, 31, 5 }, 3
C_SpecializationInfo = {
  GetSpecialization = function() return specRaw end,
  -- like the game: nilable returns in the middle, and a trailing nil
  GetSpecializationInfo = function(i)
    if i > 3 then return 0, nil, nil, nil, nil, nil, 0, nil end
    return 260 + i, "Tree" .. i, nil, nil, nil, nil, points[i], nil
  end,
  GetNumSpecializationsForClassID = function() return specCount end,
  IsSpecSelectionEnabled = function() return true end,
}
UnitClass = function() return "Shaman", CLASS, 7 end
function GetSpecializationSystem() return 1 end
function tick(dt)
  now = now + (dt or 0.2)
  for i = 1, #frames do local f = frames[i]; if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.2) end end
end
function cdEvent(id) fire("SPELL_UPDATE_COOLDOWN", id or 17364, nil) end
function dump(v)
  local t = type(v)
  if t == "string" then return string.format("%q", v) end
  if t ~= "table" then return tostring(v) end
  local out = {}
  for k, x in pairs(v) do out[#out + 1] = "[" .. dump(k) .. "]=" .. dump(x) end
  return "{" .. table.concat(out, ",") .. "}"
end
function reload(text) login(loadstring("return " .. text)()) end
function sessions() return StormwatchDB.probe.sessions[KEY] end
function lastFight() local s = sessions(); local f = s[#s].fights; return f[#f] end
function marked(f, mark)
  local out = {}
  for _, r in ipairs(f.records) do if r.mark == mark then out[#out + 1] = r end end
  return out
end
function ended(f, key)
  for _, r in ipairs(f.records) do for _, e in ipairs(r.runs or {}) do if e.key == key then return r, e end end end
end
'''


def boot(code):
    """A new runtime (a /reload or another character) that logs in with the given saved text."""
    lua = addon(PROBE)
    lua.globals().SAVED = code
    return lua


def chain(*steps):
    """Each step runs in its own runtime; the next one logs in with what the last one saved."""
    def test():
        saved = "nil"
        for code in steps:
            lua = boot(saved)
            lua.execute(code)
            saved = lua.eval("dump(StormwatchDB)")
    return test


TESTS = {
    "a fight is saved under the character, with enter, leave and the pre-fight records": r'''
      login({ probeOn = true }); now = 100; setcd(17364, true, false); cdEvent(); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 17364)
      fight(true); fight(false); fire("PLAYER_LOGOUT"); clean()
      local f = lastFight(); assert(#sessions() == 1 and #f.records == 3)
      local pre, enter, leave = f.records[1], marked(f, "enter")[1], marked(f, "leave")[1]
      assert(pre.spellID == "17364" and pre.baseSpellID == "nil" and pre.ss.isActive == "true" and pre.ss.isOnGCD == "false")
      assert(enter and leave and enter.lastCast.spellID == "17364" and enter.affecting == "true" and enter.lockdown == "false")
      assert(#enter.shocks == 3 and enter.shocks[2].id == 8050 and pre.ss.startTime == "0")
      assert(StormwatchDB.probe.session == nil and #StormwatchDB.probe.spec[KEY] == 1)''',
    "only the last 3 records before a fight are kept, at most 25 per fight, 12 fights per session": r'''
      login({ probeOn = true })
      for i = 1, 6 do now = now + 1; cdEvent(i) end
      fight(true); for i = 1, 40 do cdEvent(100 + i) end; fight(false)
      for _ = 1, 14 do fight(true); fight(false) end
      fire("PLAYER_LOGOUT"); clean()
      local s = sessions()[1]; assert(#s.fights == 12)
      assert(#s.fights[1].records == 2) -- enter and leave only
      fire("PLAYER_LOGOUT"); assert(#sessions() == 1)''',
    "the record cap, with the pre-fight records counted": r'''
      login({ probeOn = true })
      for i = 1, 6 do cdEvent(i) end
      fight(true); for i = 1, 40 do cdEvent(100 + i) end; fight(false); fire("PLAYER_LOGOUT")
      local f = sessions()[1].fights[1]
      assert(#f.records == 26 and f.records[1].spellID == "4" and f.records[26].mark == "leave" and f.dropped == 19)''',
    "an active run crossing the cap still gets its end record": r'''
      login({ probeOn = true }); fight(true)
      setcd(17364, true, false); cdEvent()
      setcd(17364, true, true); for i = 1, 40 do cdEvent() end
      setcd(17364, false, nil); tick(); fight(false); fire("PLAYER_LOGOUT"); clean()
      local f = lastFight(); local r, e = ended(f, "ss")
      assert(r and r.mark == "poll" and #f.records == 27 and f.dropped == 17, #f.records)
      assert(e.from == f.records[2].seq and e.src0 == "event" and e.gcd0 == "false" and e.ev0 == "17364" and e.took >= 0.2 and not f.incomplete)''',
    "a run that starts past the cap does not get past it": r'''
      login({ probeOn = true }); fight(true)
      for i = 1, 30 do cdEvent() end
      setcd(17364, true, nil); cdEvent(); setcd(17364, false, nil); tick(); fight(false); fire("PLAYER_LOGOUT"); clean()
      local f = lastFight(); assert(ended(f, "ss") == nil and #f.records == 26)''',
    "polling works with every alert off, and a shock ends while Stormstrike is ready": r'''
      login({ probeOn = true, ssAlert = false, ssSound = false, ssTrackGlow = false, sound = false, glow = false })
      fight(true); setcd(8042, true, false); setcd(8050, true, false); setcd(8056, true, false); cdEvent(8042)
      tick(); setcd(8042, false, nil); setcd(8050, false, nil); setcd(8056, false, nil); tick(); tick()
      fight(false); fire("PLAYER_LOGOUT"); clean()
      local f = lastFight(); local r, e = ended(f, "shock")
      assert(r.mark == "poll" and r.ss.isActive == "false" and e.ev0 == "8042" and e.src0 == "event" and ended(f, "ss") == nil)
      assert(#marked(f, "poll") == 1)''',
    "a run first seen by the poll or at combat entry says so": r'''
      login({ probeOn = true }); fight(true); setcd(17364, true, nil); tick(); setcd(17364, false, nil); tick()
      setcd(8042, true, nil); fight(false); fight(true); setcd(8042, false, nil); tick(); fight(false); fire("PLAYER_LOGOUT")
      local s = sessions()[1]; local _, e1 = ended(s.fights[1], "ss"); local _, e2 = ended(s.fights[2], "shock")
      assert(e1.src0 == "poll" and e1.from == nil and e1.ev0 == nil)
      assert(e2.src0 == "leave" and e2.carried, e2.src0); clean()''',
    "Stormstrike is read by the ID its name resolves to": r'''
      C_Spell.GetSpellInfo = function(name) return { spellID = name == "s17364" and 99999 or tonumber(name:sub(2)) } end
      login({ probeOn = true }); fight(true); setcd(99999, true, false); cdEvent(); fight(false); fire("PLAYER_LOGOUT")
      local r = lastFight().records[2]; assert(r.ss.id == 99999 and r.ss.isActive == "true"); clean()''',
    "an event that reads ready ends the run itself, no poll record": r'''
      login({ probeOn = true }); fight(true); setcd(17364, true, false); cdEvent()
      now = now + 6; setcd(17364, false, nil); cdEvent(); tick(); fight(false); fire("PLAYER_LOGOUT")
      local f = lastFight(); local r, e = ended(f, "ss"); assert(r.mark == nil and e.took == 6 and #marked(f, "poll") == 0)''',
    "the opener's run starts before the fight and ends in it": r'''
      login({ probeOn = true }); now = 100; setcd(17364, true, false); cdEvent()
      fight(true); now = 106; setcd(17364, false, nil); tick(0); fight(false); fire("PLAYER_LOGOUT")
      local f = lastFight(); local r, e = ended(f, "ss"); assert(r.mark == "poll" and e.from == f.records[1].seq)''',
    "a run still active when the fight ends is incomplete, and its later end is marked": r'''
      login({ probeOn = true }); fight(true); setcd(17364, true, false); cdEvent(); fight(false)
      setcd(17364, false, nil); tick(); fight(true); fight(false); fire("PLAYER_LOGOUT")
      local s = sessions()[1]; local first, second = s.fights[1], s.fights[2]
      assert(first.incomplete[1].key == "ss" and first.incomplete[1].from == first.records[2].seq)
      assert(ended(first, "ss") == nil)
      local r, e = ended(second, "ss"); assert(r and e.carried and e.from == nil)''',
    "a logout in a fight marks its open runs incomplete": r'''
      login({ probeOn = true }); fight(true); setcd(17364, true, false); cdEvent(); fire("PLAYER_LOGOUT")
      assert(lastFight().incomplete[1].key == "ss"); clean()''',
    "talent trees: different results kept, a repeat counted in place": r'''
      login({ probeOn = true }); assert(#StormwatchDB.probe.spec[KEY] == 1)
      local e = StormwatchDB.probe.spec[KEY][1]
      assert(e.raw == "2" and e.top == "2" and e.trees[2].points == "31" and e.trees[3].id == "263" and e.classID == "7" and e.selection == "true" and e.system == "1")
      assert(#e.trees == 4 and e.trees[4].empty and e.trees[4].id == "0" and e.count == "3")
      points = { 0, 32, 5 }; fire("PLAYER_TALENT_UPDATE"); assert(#StormwatchDB.probe.spec[KEY] == 1 and e.seen == 2 and e.trees[2].points == "32")
      specRaw, points = 1, { 31, 0, 5 }; fire("ACTIVE_TALENT_GROUP_CHANGED")
      local list = StormwatchDB.probe.spec[KEY]; assert(#list == 2 and list[2].raw == "1" and list[2].top == "1")
      fire("PLAYER_LOGOUT"); assert(#list == 2 and list[2].seen == 2 and StormwatchDB.probe.sessions == nil); clean()''',
    "talent trees: the same result on two trees, and nil, all kept without errors": r'''
      login({ probeOn = true }); specRaw, points = 2, { 31, 0, 0 }; fire("PLAYER_TALENT_UPDATE")
      specRaw, points = nil, { 31, 0, 0 }; fire("PLAYER_SPECIALIZATION_CHANGED", "player")
      points = { 0, 31, 0 }; fire("PLAYER_TALENT_UPDATE")
      points = { 0, 10, 10 }; fire("PLAYER_TALENT_UPDATE")
      specRaw = SECRET; points = { 0, SECRET, 1 }; fire("PLAYER_TALENT_UPDATE")
      local list, seen = StormwatchDB.probe.spec[KEY], {}
      for _, e in ipairs(list) do seen[#seen + 1] = e.raw .. "/" .. e.top end
      assert(table.concat(seen, " ") == "2/2 2/1 nil/1 nil/2 nil/tie SECRET/?", table.concat(seen, " "))
      for _, e in ipairs(list) do for k in pairs(e) do assert(type(k) == "string") end end
      C_SpecializationInfo.GetSpecializationInfo = function() error("no trees") end; fire("PLAYER_TALENT_UPDATE")
      C_SpecializationInfo = nil; fire("PLAYER_TALENT_UPDATE"); clean()''',
    "talent trees: a count of 0 still reads the trees": r'''
      specCount = 0; login({ probeOn = true }); local e = StormwatchDB.probe.spec[KEY][1]
      assert(e.count == "0" and #e.trees == 4 and e.top == "2" and e.trees[2].points == "31"); clean()''',
    "class unreadable at ADDON_LOADED: PLAYER_LOGIN starts the probe": r'''
      CLASS = nil; StormwatchDB = { probeOn = true }; fire("ADDON_LOADED", "Stormwatch")
      CLASS = "SHAMAN"; fire("PLAYER_LOGIN"); flush()
      fight(true); cdEvent(); fight(false); fire("PLAYER_LOGOUT")
      assert(#sessions() == 1 and #StormwatchDB.probe.spec[KEY] == 1); clean()''',
    "SPELLS_CHANGED: shocks learned later are recorded": r'''
      local known = false
      C_Spell.GetSpellInfo = function(name) local id = tonumber(name:sub(2)); if id == 17364 or known then return { spellID = id } end end
      C_SpellBook.IsSpellKnown = function(id) return id == 17364 or known end
      login({ probeOn = true }); cdEvent(); known = true; fire("SPELLS_CHANGED")
      fight(true); setcd(8042, true, false); cdEvent(8042); setcd(8042, false, nil); tick(); fight(false); fire("PLAYER_LOGOUT")
      local f = lastFight(); assert(#f.records[1].shocks == 0)
      local r, e = ended(f, "shock"); assert(r and e.ev0 == "8042"); clean()''',
    "started in combat: the fight is opened at once": r'''
      login({}); fight(true); combat = true; ns.RunProbe("on"); cdEvent(); fight(false); fire("PLAYER_LOGOUT")
      local f = lastFight(); assert(f.records[1].mark == "enter" and f.records[2].spellID == "17364"); clean()''',
    "probe on for another class says it only collects on a shaman": r'''
      CLASS = "MAGE"; login({}); ns.RunProbe("on")
      assert(said("only collects on a shaman") and not said("collecting until") and StormwatchDB.probeOn == true)
      fight(true); fight(false); fire("PLAYER_LOGOUT"); assert(StormwatchDB.probe == nil); clean()''',
    "talent events in combat take no snapshot": r'''
      login({ probeOn = true }); fight(true); specRaw = 3; fire("PLAYER_TALENT_UPDATE")
      assert(#StormwatchDB.probe.spec[KEY] == 1); clean()''',
    "a session without a fight is not saved": r'''
      login({ probeOn = true }); setcd(17364, true, false); cdEvent(); fire("PLAYER_LOGOUT")
      assert(StormwatchDB.probe.sessions == nil and #StormwatchDB.probe.spec[KEY] == 1); clean()''',
    "the character key: same first name with another surname, no surname, a secret name": r'''
      login({ probeOn = true }); assert(StormwatchDB.probe.spec["Tester Testson"])
      SURNAME = "Other"; fire("PLAYER_TALENT_UPDATE"); assert(StormwatchDB.probe.spec["Tester Other"])
      SURNAME = nil; fire("PLAYER_TALENT_UPDATE"); assert(StormwatchDB.probe.spec["Tester"])
      SURNAME = SECRET; fire("PLAYER_TALENT_UPDATE"); PLAYER_NAME = SECRET; fire("PLAYER_TALENT_UPDATE")
      local n = 0; for _ in pairs(StormwatchDB.probe.spec) do n = n + 1 end; assert(n == 3, n); clean()''',
    "no character key: nothing saved, no error": r'''
      UnitName = function() return nil end
      login({ probeOn = true }); fight(true); cdEvent(); fight(false); fire("PLAYER_LOGOUT")
      assert(StormwatchDB.probe == nil); clean()''',
    "probe off stops the poll and deletes the data": r'''
      login({ probeOn = true }); fight(true); fight(false); fire("PLAYER_LOGOUT")
      local n = 0; for _, f in ipairs(frames) do if f.scripts.OnUpdate and next(f.events) == nil and f.parent == nil then n = n + 1 end end
      SlashCmdList.STORMWATCH("probe off"); assert(StormwatchDB.probe == nil and StormwatchDB.probeOn == nil)
      local m = 0; for _, f in ipairs(frames) do if f.scripts.OnUpdate and next(f.events) == nil and f.parent == nil then m = m + 1 end end
      assert(m == n - 1, n .. " " .. m); fire("PLAYER_LOGOUT"); assert(StormwatchDB.probe == nil); clean()''',
    "a 1.6.0 single session is dropped at the first logout": r'''
      login({ probeOn = true, probe = { session = { counters = { old = 1 } }, snapshot = { taken = "x" } } })
      fire("PLAYER_LOGOUT"); assert(StormwatchDB.probe.session == nil and StormwatchDB.probe.snapshot.taken == "x"); clean()''',
    "P1: an alt logs in with the probe on: the shaman's data stays as it was": chain(
        r'''CLASS = "SHAMAN"; reload(SAVED); ns.RunProbe("on"); fight(true); cdEvent(); fight(false); fire("PLAYER_LOGOUT")
            assert(#sessions() == 1); clean()''',
        r'''CLASS = "WARLOCK"; PLAYER_NAME = "Alt"; local before = SAVED
            reload(SAVED); fight(true); setcd(17364, true, nil); cdEvent(); tick(); fight(false)
            fire("PLAYER_TALENT_UPDATE"); fire("PLAYER_LOGOUT"); clean()
            local was = loadstring("return " .. before)()
            assert(same(was.probe, StormwatchDB.probe) and StormwatchDB.probeOn == true)''',
    ),
    "a quit after a /reload keeps the session saved by the /reload": chain(
        r'''reload(SAVED); ns.RunProbe("on"); fight(true); fight(false); fire("PLAYER_LOGOUT")''',
        r'''reload(SAVED); fire("PLAYER_LOGOUT"); assert(#sessions() == 1 and #sessions()[1].fights == 1); clean()''',
        r'''reload(SAVED); assert(#sessions() == 1); fight(true); fight(false); fire("PLAYER_LOGOUT"); assert(#sessions() == 2)''',
    ),
    "only the newest 5 sessions per character, others untouched": chain(
        r'''reload(SAVED); ns.RunProbe("on"); fight(true); fight(false); fire("PLAYER_LOGOUT")''',
        *[r'''reload(SAVED); fight(true); StormwatchDB.n = (StormwatchDB.n or 0) + 1; ns.ProbeNote("n", StormwatchDB.n); fight(false); fire("PLAYER_LOGOUT")'''] * 6,
        r'''PLAYER_NAME = "Second"; reload(SAVED); fight(true); fight(false); fire("PLAYER_LOGOUT")
            local all = StormwatchDB.probe.sessions
            assert(#all[KEY] == 5 and #all["Second Testson"] == 1 and all[KEY][1].notes.n == 2 and all[KEY][5].notes.n == 6); clean()''',
    ),
}


def make():
    return addon(PROBE)


failed = 0
for title, test in TESTS.items():
    if callable(test):
        try:
            test()
            print("ok  ", title)
        except Exception as e:  # noqa: BLE001
            failed += 1
            print("FAIL", title, "-", e)
    else:
        failed += run({title: test}, make)
sys.exit(1 if failed else 0)
