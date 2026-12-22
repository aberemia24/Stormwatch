"""Big shield number checks against stubbed WoW frames (matrix row E7).

Run from anywhere: python tests/test_shield.py
"""
import sys

from addon import addon
from stubs import run

# Records what the shield number's aura slot was given
HELP = r'''
slots = {}
shieldAuras = {}
local create = CreateFrame
function CreateFrame(kind, name, parent, template)
  local o = create(kind, name, parent, template)
  if kind == "Frame" and failShieldSample then
    local createFont = o.CreateFontString
    function o:CreateFontString(...)
      if self.formatter then failedShieldHost = self; error("cannot create shield sample") end
      return createFont(self, ...)
    end
  end
  if kind == "AuraContainer" then
    local add = o.AddAuraSlot
    function o:SetUnit(unit) self.unit = unit end
    function o:UpdateAllAuras()
      local group = self.groups and self.groups.shieldWarning
      if group then
        local aura = shieldAuras[self.unit]
        local up = aura and group.filter == "HELPFUL" and group.opts.candidateFilters.includeSpellIDs[aura.id]
        self.w = up and group.opts.layout.elementWidth or 1
      end
      local slot = self.shieldSlot
      if not (slot and slot.fs) then return end
      local aura = shieldAuras[self.unit]
      local matches = aura and slot.filter == "HELPFUL" and slot.opts.candidateFilters.includeSpellIDs[aura.id]
      slot.fs:SetText(matches and slot.formatter:FormatNumber(aura.charges) or "")
    end
    function o:AddAuraSlot(key, filter, opts)
      local init, slot = opts.initializeFrame, { container = self, filter = filter, opts = opts }
      slots[key] = slot
      if key == "shieldNumber" then
        self.shieldSlot = slot
        if failShieldSlot then return nil end
      end
      opts.initializeFrame = function(f)
        function f:SetApplicationCount(fs, o2)
          if key == "shieldNumber" and failShieldBinding then error("cannot bind shield count") end
          slot.fs, slot.formatter = fs, o2 and o2.formatter
        end
        -- Allow the test to run the initializer separately from slot registration.
        slot.init = function() init(f) end
        if not deferInit then slot.init() end
      end
      return add(self, key, filter, opts)
    end
  end
  return o
end
-- the combat shield warning: its frame, its container, and whether the text is on screen
function warning()
  for _, f in ipairs(frames) do if rawget(f, "slider") then return f end end
end
function driver()
  for c in pairs(ns.liveContainers) do if c.groups and c.groups.shieldWarning then return c end end
end
function warns()
  local w, d = warning(), driver()
  if not (w and d and w:IsVisible()) then return false end
  assert(w.slider.template == "DisableUntrustedLayoutScriptsTemplate" and w.label.parent == w.slider)
  local p, to, edge, x = unpack(w.slider.point)
  assert(p == "CENTER" and to == d and edge == "RIGHT" and d.point[1] == "LEFT" and d.point[2] == w)
  local off = d.w + x
  assert(off == 0 or off > 5000, off)
  return off == 0 and w.label.txt:find("Shield missing") ~= nil
end
function handle(key)
  for _, f in ipairs(frames) do
    if rawget(f, "mover") and f.mover.key == key and f:IsVisible() then return f end
  end
end
function text(list, s)
  for _, k in ipairs(list.kids) do if k.txt == s then return k end end
end
function button(s)
  for _, f in ipairs(frames) do
    if rawget(f, "label") and f.label.txt == s and f:IsVisible() then return f end
  end
end
function noFormatter()
  login({ shieldNumber = true }); clean()
  assert(ns.shieldHost == nil and slots.shieldNumber == nil and not ns.HasCountFormatter())
  open(); local list, p = go("tracker")
  assert(list.controls.shieldNumber == nil and list.controls.shieldSize == nil)
  assert(not text(list, "Shield number") and not p.number:IsShown())
  ns.ChangeSetting("tracker", false); assert(not W.nav.tracker.diamond.lit)
  SlashCmdList.STORMWATCH("status"); assert(said("not possible")); clean()
end
function number(n) return slots.shieldNumber.formatter:FormatNumber(n) end
function simulateRank(baseID, name, rank)
  local spellName, spellInfo = C_Spell.GetSpellName, C_Spell.GetSpellInfo
  C_Spell.GetSpellName = function(id) if id == baseID then return name end; return spellName(id) end
  C_Spell.GetSpellInfo = function(query) if query == name then return { spellID = rank } end; return spellInfo(query) end
  return function(newRank) rank = newRank end
end
'''

TESTS = {
    "combat warning blinks until a shield is cast and resumes after its last charge": r'''
      login({ tracker = false, shieldNumber = false, remindCombatOnly = true,
        remindShieldContinuous = true, remindAfterCombat = true, remindEffect = "blink", remindSpeed = 1 })
      local d = assert(driver()); assert(d.unit == "player" and d:IsVisible() and not warns())
      -- in combat the game hides auras and refuses any call on a built aura slot
      aurasSecret = true
      C_Secrets = { ShouldSpellAuraBeSecret = function() return true end }
      C_UnitAuras.GetPlayerAuraBySpellID = function() error("restricted") end
      fire("UNIT_AURA", "player"); fight(true); flush()
      local w = warning(); assert(warns())
      local function tick(dt) now = now + dt; w.scripts.OnUpdate(w) end
      tick(0.5); assert(w.label.alpha == 0.1); tick(0.5); assert(w.label.alpha == 1)
      for _ = 1, 30 do tick(2); ns.UpdateReminders(); assert(warns()) end
      shieldAuras.player = { id = 52127, charges = 1 }; fire("UNIT_AURA", "player"); tick(1)
      assert(not warns() and reminderFrame():IsVisible() and reminderFrame().text.txt:find("imbue missing"))
      shieldAuras.player = nil; fire("UNIT_AURA", "player"); tick(1); assert(warns())
      tick(0.5); assert(w.label.alpha == 0.1); tick(0.5); assert(w.label.alpha == 1)
      C_UnitAuras.GetPlayerAuraBySpellID = function() end; aurasSecret = false
      fight(false); assert(not w:IsShown() and reminderFrame().text.txt:find("Shield missing"))
      now = now + 10; flush(); assert(not reminderFrame():IsShown()); clean()''',
    "native shield warning follows player aura changes with no imbue warning": r'''
      imbue = 3600000; login({ tracker = false }); assert(not driver())
      assert(ns.db.remindShieldContinuous == false)
      ns.ChangeSetting("remindShieldContinuous", true); flush(); assert(not driver())
      ns.ChangeSetting("remindCombatOnly", true); flush()
      local d = assert(driver())
      shieldAuras.player = { id = 324, charges = 1 }; fire("UNIT_AURA", "player"); fight(true)
      assert(warning():IsVisible() and not warns() and not reminderFrame():IsShown())
      shieldAuras.player = nil; fire("UNIT_AURA", "player"); assert(warns())
      shieldAuras.player = { id = 52127, charges = 3 }; fire("UNIT_AURA", "player"); assert(not warns())
      fight(false); ns.ChangeSetting("remindCombatOnly", false); flush()
      assert(not warning():IsShown() and not ns.liveContainers[d]); clean()''',
    "existing combat profiles keep the old shield check until the separate switch is on": r'''
      login({ reminders = true, remindCombatOnly = true, remindAfterCombat = true })
      assert(ns.db.remindShieldContinuous == false and not driver())
      open(); local list = go("reminders"); assert(list.controls.remindShieldContinuous); W:Hide()
      ns.ChangeSetting("remindShieldContinuous", true); flush()
      local d = assert(driver())
      ns.ChangeSetting("remindShieldContinuous", false); flush()
      assert(not ns.liveContainers[d] and ns.db.remindCombatOnly and ns.db.remindAfterCombat)
      fight(true); assert(reminderFrame().text.txt:find("Shield missing")); fight(false); clean()''',
    "the combat warning turned on in a fight waits for its end, and a new shield rank rebuilds it": r'''
      local setRank = simulateRank(324, "Lightning Shield", 900001)
      login({ remindCombatOnly = true }); fight(true)
      ns.ChangeSetting("remindShieldContinuous", true); flush(); assert(not driver()); fight(false)
      local d = assert(driver()); setRank(900002); fire("SPELLS_CHANGED"); flush()
      assert(driver() ~= d and driver().groups.shieldWarning.opts.candidateFilters.includeSpellIDs[900002])
      fight(true); assert(warns()); fight(false); clean()''',
    "3+ white, 2 yellow, 1 orange, also with the tracker off": r'''
      login({ shieldNumber = true, tracker = false, overlay = false }); clean()
      local host, slot = ns.shieldHost, slots.shieldNumber
      assert(host and ns.trackHost == nil and ns.overlayHost == nil and ns.shieldBuilt and host.colored == true)
      assert(number(3) == "|cffffffff3|r" and number(5) == "|cffffffff5|r")
      assert(number(2) == "|cffffd11a2|r" and number(1) == "|cffff73001|r")
      assert(slot.fs == host.count and slot.filter == "HELPFUL" and slot.opts.candidateFilters.includeSpellIDs[324])
      assert(ns.liveContainers[slot.container] == "player" and slot.container.parent == host.live)
      SlashCmdList.STORMWATCH("status"); assert(said("shield number: built") and not said("one color"))''',
    "player aura changes show and clear Water Shield even with a shield on the target": r'''
      login({ shieldNumber = true, tracker = false })
      local slot = slots.shieldNumber
      assert(slot.container.unit == "player")
      shieldAuras.target = { id = 324, charges = 5 }
      fire("UNIT_AURA", "player"); assert(slot.fs.txt == "")
      shieldAuras.player = { id = 52127, charges = 2 }
      fire("UNIT_AURA", "player"); assert(slot.fs.txt == "|cffffd11a2|r")
      shieldAuras.player.charges = 1
      fire("UNIT_AURA", "player"); assert(slot.fs.txt == "|cffff73001|r")
      shieldAuras.player = nil
      fire("UNIT_AURA", "player"); assert(slot.fs.txt == ""); clean()''',
    "status knows about refused colors before the slot's button exists": r'''
      deferInit, formatterRejectsColors = true, true
      login({ shieldNumber = true }); clean()
      local host, slot = ns.shieldHost, slots.shieldNumber
      assert(slot.fs == nil and host.colored == false and host.formatter:FormatNumber(1) == "1")
      SlashCmdList.STORMWATCH("status"); assert(said("built (one color)"))
      open(); local _, p = go("tracker"); assert(p.number:IsShown() and p.digits.txt == "2")
      slot.init(); assert(slot.fs == host.count and slot.formatter == host.formatter); clean()''',
    "a formatter that comes back nil: no row, nothing built": r'''
      C_StringUtil.CreateNumericRuleFormatter = function() return nil end; noFormatter()''',
    "a formatter that fails to be made: no row, nothing built": r'''
      C_StringUtil.CreateNumericRuleFormatter = function() error("no formatter") end; noFormatter()''',
    "rejection of both rule sets leaves the number unavailable": r'''
      local create = C_StringUtil.CreateNumericRuleFormatter
      local tried = 0
      C_StringUtil.CreateNumericRuleFormatter = function()
        local f = create()
        f.SetBreakpoints = function() tried = tried + 1; error("format rules rejected") end
        return f
      end
      noFormatter(); assert(tried == 2)''',
    "the preview never makes a formatter, also in combat": r'''
      login({ shieldNumber = true }); local made = 0
      local create = C_StringUtil.CreateNumericRuleFormatter
      C_StringUtil.CreateNumericRuleFormatter = function() made = made + 1; return create() end
      fight(true); open(); local _, p = go("tracker"); ns.ChangeSetting("shieldSize", 60)
      assert(made == 0 and p.digits.txt == "|cffffd11a2|r"); fight(false); clean()''',
    "the overlay's stack number keeps its plain formatter": r'''
      login({ shieldNumber = true, showCount = true }); clean()
      local f = slots.count.formatter
      assert(f ~= slots.shieldNumber.formatter and f:FormatNumber(1) == "1" and f:FormatNumber(5) == "5")
      assert(slots.shield and slots.shield.fs and slots.shield.formatter == nil)''',
    "a fight during the test brings the real number back": r'''
      login({ shieldNumber = true }); local host = ns.shieldHost
      ns.Preview(5); assert(host.sample:IsShown() and host.live.alpha == 0)
      fight(true); assert(not host.sample:IsShown() and host.live.alpha == 1)
      ns.SetUnlocked(false); ns.UpdateSamples(); assert(not host.sample:IsShown() and host.live.alpha == 1)
      flush(); assert(not host.sample:IsShown() and host.live.alpha == 1); fight(false); clean()''',
    "refused colors: one color with the plain rules": r'''
      formatterRejectsColors = true
      login({ shieldNumber = true }); clean()
      assert(ns.shieldHost.colored == false and number(1) == "1" and number(2) == "2" and number(3) == "3")
      SlashCmdList.STORMWATCH("status"); assert(said("built (one color)"))
      open(); local _, p = go("tracker"); assert(p.number:IsShown() and p.digits.txt == "2"); clean()''',
    "enabling the number previews white immediately when colored rules are refused": r'''
      formatterRejectsColors = true; login(nil); open(); local list, page = go("tracker")
      click(list.controls.shieldNumber)
      assert(ns.shieldHost == nil and page.number:IsShown() and page.digits.txt == "2")
      flush(); assert(ns.shieldHost.colored == false and number(2) == page.digits.txt); clean()''',
    "a failed slot leaves no active host, container or move handle": r'''
      failShieldSlot = true; login({ shieldNumber = true })
      local container = slots.shieldNumber.container
      assert(not ns.shieldHost and not ns.shieldBuilt and ns.liveContainers[container] == nil)
      assert(not container:IsVisible() and said("unavailable"))
      ns.SetUnlocked(true); assert(handle("overlay") and not handle("shield")); ns.SetUnlocked(false)
      failShieldSlot = false; ns.Rebuild(); flush(); assert(ns.shieldHost and ns.shieldBuilt)''',
    "failure while creating the sample leaves Move and Test available": r'''
      failShieldSample = true; login({ shieldNumber = true }); open()
      assert(not ns.shieldHost and failedShieldHost and not failedShieldHost:IsShown())
      click(W.move); assert(ns.unlocked and handle("overlay") and not handle("shield")); click(button("Done"))
      click(W.test); assert(ns.previewing and ns.overlayHost.preview:IsShown()); flush(); assert(W:IsShown())
      assert(said("cannot create shield sample"))''',
    "a failed count binding never reports a built shield number": r'''
      deferInit, failShieldBinding = true, true; login({ shieldNumber = true })
      assert(ns.shieldHost and ns.shieldBuilt)
      slots.shieldNumber.init(); assert(ns.initErrors.shieldNumber)
      prints = {}; SlashCmdList.STORMWATCH("status")
      assert(said("not built") and said("cannot bind shield count") and not said("shield number: built"))
      ns.SetUnlocked(true); assert(not handle("shield") and not ns.shieldHost.sample:IsShown()); ns.SetUnlocked(false)
      deferInit, failShieldBinding = false, false; ns.Rebuild(); flush()
      prints = {}; SlashCmdList.STORMWATCH("status")
      assert(said("shield number: built") and not ns.initErrors.shieldNumber)''',
    "a synchronous count binding failure retires the partial frame": r'''
      failShieldBinding = true; login({ shieldNumber = true })
      local container = slots.shieldNumber.container
      assert(not ns.shieldHost and not ns.shieldBuilt and not container:IsVisible())
      assert(ns.liveContainers[container] == nil and ns.initErrors.shieldNumber)
      SlashCmdList.STORMWATCH("status")
      assert(said("not built") and said("cannot bind shield count") and not said("shield number: built"))''',
    "no formatter: the option is not offered and nothing is built": r'''
      C_StringUtil = nil
      login({ shieldNumber = true }); clean()
      assert(ns.shieldHost == nil and slots.shieldNumber == nil)
      open(); local list, p = go("tracker")
      assert(list.controls.shieldNumber == nil and list.controls.shieldSize == nil and not text(list, "Shield number"))
      assert(list.controls.trackFree_impStormstrike and not p.number:IsShown())
      ns.ChangeSetting("tracker", false); assert(not W.nav.tracker.diamond.lit)
      SlashCmdList.STORMWATCH("status"); assert(said("not possible")); clean()''',
    "the row is there with a formatter, and the preview follows it": r'''
      login(nil); open(); local list, p = go("tracker")
      assert(list.controls.shieldNumber and list.controls.shieldSize and text(list, "Shield number") and not p.number:IsShown())
      click(list.controls.shieldNumber); assert(ns.db.shieldNumber and p.number:IsShown() and p.digits.txt == "|cffffd11a2|r")
      list.controls.shieldSize.slider:SetValue(80); assert(ns.db.shieldSize == 80 and p.digits.font[2] == 60)
      flush(); assert(ns.shieldHost.sample.font[2] == 80 and ns.shieldHost.w == 120)
      assert(slots.shieldNumber.fs.font[2] == 80)
      ns.ChangeSetting("tracker", false)
      assert(W.nav.tracker.diamond.lit and p.number:IsShown() and W.stage.caption.txt:find("shield number", 1, true))
      ns.ChangeSetting("shieldNumber", false); assert(not W.nav.tracker.diamond.lit and not p.number:IsShown())
      flush(); assert(ns.shieldHost == nil); clean()''',
    "switched off: the old frame is retired": r'''
      login({ shieldNumber = true }); local old, c = ns.shieldHost, slots.shieldNumber.container
      ns.ChangeSetting("shieldNumber", false); flush()
      assert(ns.shieldHost == nil and not old:IsShown() and ns.liveContainers[c] == nil)
      SlashCmdList.STORMWATCH("status"); assert(said("shield number: off")); clean()''',
    "an update from 1.3 settings shows nothing new": r'''
      login({ trackShield = true, point = { "CENTER", "UIParent", "CENTER", 0, 160 } })
      assert(ns.db.shieldNumber == false and ns.shieldHost == nil and slots.shieldNumber == nil)
      ns.SetUnlocked(true); assert(handle("overlay") and handle("shield") == nil); ns.SetUnlocked(false); clean()''',
    "move mode and the test show a sample, gone when a fight starts": r'''
      login({ shieldNumber = true }); local host = ns.shieldHost
      assert(not host.sample:IsShown() and host.live.alpha == 1)
      ns.SetUnlocked(true); local h = handle("shield")
      assert(h and host.sample:IsShown() and host.sample.txt == "3" and host.live.alpha == 0)
      fight(true); assert(not ns.unlocked and not host.sample:IsShown() and host.live.alpha == 1); fight(false)
      ns.Preview(5); assert(host.sample:IsShown()); flush(); assert(not host.sample:IsShown() and host.live.alpha == 1)
      ns.SetUnlocked(true); ns.ChangeSetting("shieldSize", 60); flush()
      assert(ns.shieldHost ~= host and ns.shieldHost.sample:IsShown() and handle("shield").w == 90)
      ns.SetUnlocked(false); assert(not ns.shieldHost.sample:IsShown()); clean()''',
    "its position is saved where move mode puts it, and Reset puts it back": r'''
      login({ shieldNumber = true }); ns.SetUnlocked(true)
      local h = handle("shield"); h.scripts.OnMouseDown(h, "LeftButton"); h.scripts.OnDragStart(h, "LeftButton")
      h:SetPoint("CENTER", UIParent, "BOTTOMLEFT", 300, 400); h.scripts.OnDragStop(h)
      local p = ns.db.shieldPoint
      assert(p[1] == "CENTER" and p[3] == "BOTTOMLEFT" and p[4] == 300 and p[5] == 400)
      local x, y = ns.shieldHost:GetCenter(); assert(x == 300 and y == 400)
      click(button("Reset position")); assert(same(ns.db.shieldPoint, ns.DEFAULTS.shieldPoint))
      x, y = ns.shieldHost:GetCenter(); assert(x == 960 - 190 and y == 540 + 160)
      ns.SetUnlocked(false); clean()''',
    "a new shield rank rebuilds it with the tracker off": r'''
      local setRank = simulateRank(324, "Ranked Shield", 900001)
      login({ shieldNumber = true, tracker = false }); local old = ns.shieldHost
      assert(slots.shieldNumber.opts.candidateFilters.includeSpellIDs[900001])
      setRank(900002); fire("SPELLS_CHANGED"); flush()
      local ids = slots.shieldNumber.opts.candidateFilters.includeSpellIDs
      assert(ids[900002] and not ids[900001])
      assert(ns.shieldHost ~= old and ns.shieldHost and not old:IsShown()); clean()''',
    "an unrelated tracker rank cannot rebuild the shield-only setup": r'''
      local setRank = simulateRank(8050, "Ranked Flame Shock", 900001)
      login({ shieldNumber = true, tracker = false })
      local old, known, quiet = ns.shieldHost, ns.trackKnown, ns.soundQuietUntil
      now = now + 10; setRank(900002); fire("SPELLS_CHANGED"); flush()
      assert(ns.trackKnown ~= known and ns.shieldHost == old and ns.soundQuietUntil == quiet); clean()''',
    "hidden while dead or traveling, except in move mode": r'''
      UnitIsDeadOrGhost = function() return true end
      login({ shieldNumber = true }); local host = ns.shieldHost
      assert(host.alpha == 0)
      ns.SetUnlocked(true); assert(host.alpha == 1)
      ns.SetUnlocked(false); assert(host.alpha == 0)
      UnitIsDeadOrGhost = function() return false end
      ns.UpdateStripAlpha(); assert(host.alpha == 1)
      UnitOnTaxi = function() return true end
      ns.UpdateStripAlpha(); assert(host.alpha == 0); clean()''',
    "built after combat, never in it": r'''
      login(nil); fight(true); ns.ChangeSetting("shieldNumber", true); flush()
      assert(ns.shieldHost == nil); fight(false); assert(ns.shieldHost and ns.shieldBuilt); clean()''',
}


sys.exit(1 if run(TESTS, lambda: addon(HELP)) else 0)
