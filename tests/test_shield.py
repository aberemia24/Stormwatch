"""Big shield number checks against stubbed WoW frames (matrix row E7).

Run from anywhere: python tests/test_shield.py
"""
import sys

from addon import addon
from stubs import run

# Records what the shield number's aura slot was given
HELP = r'''
slots = {}
local create = CreateFrame
function CreateFrame(kind, name, parent, template)
  local o = create(kind, name, parent, template)
  if kind == "AuraContainer" then
    local add = o.AddAuraSlot
    function o:AddAuraSlot(key, filter, opts)
      local init, slot = opts.initializeFrame, { container = self, filter = filter, opts = opts }
      slots[key] = slot
      -- deferInit: like the game, the button is made later (when the aura is first up)
      opts.initializeFrame = function(f)
        function f:SetApplicationCount(fs, o2) slot.fs, slot.formatter = fs, o2 and o2.formatter end
        slot.init = function() init(f) end
        if not deferInit then slot.init() end
      end
      return add(self, key, filter, opts)
    end
  end
  return o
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
  assert(list.controls.shieldNumber == nil and not text(list, "Shield number") and not p.number:IsShown())
  ns.ChangeSetting("tracker", false); assert(not W.nav.tracker.diamond.lit)
  SlashCmdList.STORMWATCH("status"); assert(said("not possible")); clean()
end
function number(n) return slots.shieldNumber.formatter:FormatNumber(n) end
'''

TESTS = {
    "3+ white, 2 yellow, 1 orange, also with the tracker off": r'''
      login({ shieldNumber = true, tracker = false, overlay = false }); clean()
      local host, slot = ns.shieldHost, slots.shieldNumber
      assert(host and ns.trackHost == nil and ns.overlayHost == nil and ns.shieldBuilt and host.colored == true)
      assert(number(3) == "|cffffffff3|r" and number(5) == "|cffffffff5|r")
      assert(number(2) == "|cffffd11a2|r" and number(1) == "|cffff73001|r")
      assert(slot.fs == host.count and slot.filter == "HELPFUL" and slot.opts.candidateFilters.includeSpellIDs[324])
      assert(ns.liveContainers[slot.container] == "player" and slot.container.parent == host.live)
      SlashCmdList.STORMWATCH("status"); assert(said("shield number: built") and not said("one color"))''',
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
      login({ shieldNumber = true, tracker = false }); local old = ns.shieldHost
      ns.trackKnown = "old"; fire("SPELLS_CHANGED"); flush()
      assert(ns.shieldHost ~= old and ns.shieldHost and not old:IsShown()); clean()''',
    "built after combat, never in it": r'''
      login(nil); fight(true); ns.ChangeSetting("shieldNumber", true); flush()
      assert(ns.shieldHost == nil); fight(false); assert(ns.shieldHost and ns.shieldBuilt); clean()''',
}


sys.exit(1 if run(TESTS, lambda: addon(HELP)) else 0)
