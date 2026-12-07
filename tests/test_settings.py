"""Settings, window and preview checks against stubbed WoW frames.

Run from anywhere: python tests/test_settings.py
Loads the whole addon in the order of the .toc and logs in as a shaman.
"""
import sys

from stubs import ROOT, load, run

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

# 1.3.0's Options.lua, written down by hand: key -> range or choices
OLD = r'''
local ON = "toggle"
local SOUNDS = "surge strike bell alarm raidWarning readyCheck alarmClock mapPing powerAura"
OLD = {
  minimapIcon = ON, glow = ON, pulse = ON, showCount = ON, durationBar = ON, hideOOC = ON, sound = ON, cc = ON,
  ssAlert = ON, ssSound = ON, expireAlert = ON, reminders = ON,
  trackFlameShock = ON, trackStormstrike = ON, trackShield = ON, trackFarseer = ON, trackFlurry = ON,
  trackImpStormstrike = ON, trackFree_flameShock = ON, trackFree_stormstrike = ON, trackFree_shield = ON,
  trackFree_farseer = ON, trackFree_flurry = ON, trackFree_impStormstrike = ON,
  showFrom = { 1, 5, 1 }, scale = { 0.5, 2, 0.05 }, alpha = { 0.2, 1, 0.05 }, ccScale = { 0.5, 2, 0.05 },
  iconSize = { 24, 64, 2 }, imbueWarn = { 1, 15, 1 }, remindSize = { 12, 64, 1 }, remindSpeed = { 0.25, 2, 0.25 },
  glowStyle = "proc ring", alertSound = SOUNDS, ssSoundName = SOUNDS, trackLayout = "horizontal vertical separate",
  remindFont = "default arial morpheus skurri lsm:Expressway lsm:Broken", remindOutline = "NONE OUTLINE THICKOUTLINE",
  remindEffect = "none fade grow bounce blink color", remindColor = "color", remindWarnColor = "color",
}
-- what 1.3.0 saved, with every kind of value changed, and some between two steps
V13 = {
  point = { "TOPLEFT", "UIParent", "TOPLEFT", 12.5, -80 }, width = 300, height = 140, scale = 1.03, alpha = 0.77,
  showFrom = 3, pulse = false, showCount = true, durationBar = false, hideOOC = true, glow = false, glowStyle = "ring",
  sound = false, alertSound = "bell", cc = false, ccScale = 1.21, ccPoint = { "LEFT", "UIParent", "LEFT", 5, 6 },
  trackFlameShock = false, trackStormstrike = false, trackShield = true, trackFarseer = false, trackFlurry = false,
  trackImpStormstrike = false, iconSize = 37, trackPoint = { "TOPLEFT", "UIParent", "BOTTOMLEFT", 400, 300 },
  trackLayout = "separate", trackBarLayout = "vertical", trackFree_flameShock = true, trackFree_stormstrike = false,
  trackFree_shield = true, trackFree_farseer = false, trackFree_flurry = true, trackFree_impStormstrike = false,
  trackPoints = { shield = { "CENTER", "UIParent", "BOTTOMLEFT", 700, 500 } }, ssAlert = false, ssSound = false,
  ssSoundName = "mapPing", reminders = false, imbueWarn = 9, remindPoint = { "TOP", "UIParent", "BOTTOMLEFT", 900, 800 },
  remindSize = 31, remindFont = "lsm:Gone", remindOutline = "NONE", remindColor = "ff010203", remindWarnColor = "FF0A0B0C",
  remindEffect = "bounce", remindSpeed = 0.6, expireAlert = false, minimapIcon = false, minimap = { hide = true, minimapPos = 10 },
  learnedIds = { [99] = true }, farseerCD = 120,
}
'''

TESTS = {
    "every 1.3.0 setting keeps its range and choices": r'''
      for key, old in pairs(OLD) do
        local s = assert(ns.SETTINGS[key], key)
        assert(not ns.NO_ROW[key], key)
        if type(old) == "table" then
          assert(s.kind == "slider" and s.lo == old[1] and s.hi == old[2] and s.step == old[3], key)
        elseif old == "toggle" or old == "color" then
          assert(s.kind == old, key)
        else
          local keys = {}
          login({}); for i, c in ipairs(ns.Choices(s)) do keys[i] = c[1] end
          assert(table.concat(keys, " ") == old, key .. ": " .. table.concat(keys, " "))
        end
      end''',
    "every default is a setting, on one page or without a row": r'''
      login(nil)
      local on = {}
      for _, p in ipairs(ns.PAGES) do for _, r in ipairs(p.rows) do if type(r) == "string" then
        assert(not on[r] and ns.DEFAULTS[r] ~= nil, r); on[r] = true
      end end end
      for key, v in pairs(ns.DEFAULTS) do
        local s = assert(ns.SETTINGS[key], key)
        assert((on[key] or false) ~= (ns.NO_ROW[key] or false), key)
        assert(not ns.PRIVATE[key] and s.label and same(s.check(v), v), key)
      end
      for key in pairs(ns.SETTINGS) do assert(ns.DEFAULTS[key] ~= nil, key) end''',
    "odd values are refused or clamped": r'''
      login(nil)
      local S, inf = ns.SETTINGS, math.huge
      for _, v in ipairs({ "x", {}, true, inf, -inf, inf - inf }) do assert(S.scale.check(v) == nil) end
      assert(S.scale.check(9) == 2 and S.scale.check(0) == 0.5 and S.glow.check(1) == nil and S.glow.check(false) == false)
      assert(S.glowStyle.check("no") == nil and S.remindColor.check("ff00zz00") == nil)
      assert(S.remindFont.check("lsm:Gone") == "lsm:Gone" and S.remindFont.check("gone") == nil and S.remindFont.check(3) == nil)
      assert(S.point.check({ "CENTER", "UIParent", "MIDDLE", 0, 0 }) == nil and S.point.check({ "TOP", "Minimap", "TOP", 1, 2 })[2] == "UIParent")
      assert(same(S.trackPoints.check({ shield = { "TOP", nil, "TOP", 1, 2 }, other = { "TOP", nil, "TOP", 1, 2 } }), { shield = { "TOP", "UIParent", "TOP", 1, 2 } }))''',
    "an update from 1.3.0 changes nothing, also after opening every page": r'''
      local saved, db = copy(V13), copy(V13)
      login(db); open()
      for _, p in ipairs(ns.PAGES) do go(p.key) end
      flush(); clean()
      for k, v in pairs(saved) do assert(same(v, ns.db[k]), k) end
      assert(ns.db == db and db.overlay == true and db.tracker == true and db.setupPending == nil)''',
    "an update from 1.0 keeps its settings and its sound": r'''
      local saved = { point = { "CENTER", "UIParent", "CENTER", 3, 4 }, width = 256, height = 128, scale = 1.5, alpha = 0.5,
        showFrom = 2, pulse = false, showCount = true, durationBar = true, hideOOC = true, glow = true, glowStyle = "ring",
        sound = true, soundKit = 12889, cc = true, ccScale = 1, ccPoint = { "CENTER", "UIParent", "CENTER", 0, 9 },
        trackFlameShock = false, trackStormstrike = true, trackShield = true, trackFarseer = true, iconSize = 40,
        trackPoint = { "CENTER", "UIParent", "CENTER", 0, 70 }, reminders = true, imbueWarn = 5,
        remindPoint = { "CENTER", "UIParent", "CENTER", 0, 250 }, expireAlert = true, minimapIcon = true }
      login(copy(saved)); open(); clean()
      for k, v in pairs(saved) do assert(same(v, ns.db[k]), k) end
      assert(ns.db.alertSound == "alarmClock" and ns.db.overlay and ns.db.tracker)
      for k in pairs(ns.DEFAULTS) do assert(ns.db[k] ~= nil, k) end''',
    "every way in opens the window": r'''
      login(nil)
      assert(StormwatchWindow == nil and #menuButtons == 1 and menuButtons[1].text == "Open Stormwatch")
      for _, way in ipairs({
        function() SlashCmdList.STORMWATCH("") end, Stormwatch_OnAddonCompartmentClick,
        function() minimapObj.OnClick(nil, "LeftButton") end, menuButtons[1].click,
      }) do
        way(); assert(StormwatchWindow:IsShown()); StormwatchWindow:Hide()
      end
      assert(UISpecialFrames[1] == "StormwatchWindow" and #UISpecialFrames == 1 and not SettingsPanel:IsShown() and SettingsPanel.closedWith == true)
      SettingsPanel:Show(); SettingsPanel.closedWith, SettingsPanel.unapplied = nil, true; menuButtons[1].click()
      assert(not SettingsPanel.asked and SettingsPanel.closedWith == nil and SettingsPanel.unapplied)
      assert(SettingsPanel:IsShown() and StormwatchWindow:IsShown())
      StormwatchWindow:Hide(); SettingsPanel.unapplied = false; fight(true); menuButtons[1].click()
      assert(SettingsPanel.closedWith == nil and StormwatchWindow:IsShown()); clean()''',
    "other classes get no window": r'''
      CLASS = "MAGE"; local n = #frames; login(nil)
      SlashCmdList.STORMWATCH(""); Stormwatch_OnAddonCompartmentClick(); ns.OpenOptions(); flush()
      assert(StormwatchWindow == nil and #frames == n and #menuButtons == 0)''',
    "every row works, in and out of combat": r'''
      login(nil); fight(true); open()
      for _, c in ipairs({ true, false }) do
        if combat ~= c then fight(c) end
        for n = 1, 2 do for _, p in ipairs(ns.PAGES) do
          local list = go(p.key)
          for _, key in ipairs(p.rows) do if type(key) == "string" then
            local s, ctl, v = ns.SETTINGS[key], list.controls[key], value(key, n)
            if s.kind == "toggle" then click(ctl)
            elseif s.kind == "slider" then ctl.slider:SetValue(v)
            elseif s.kind == "color" then
              local r, g, b = ns.HexRGB(v)
              click(ctl); ColorPickerFrame:Pick(r / 255, g / 255, b / 255); ColorPickerFrame:Hide()
            else choose(ctl, v) end
            assert(ns.db[key] == v, key .. " " .. tostring(ns.db[key])); clean()
          end end
        end end
        flush(); clean()
      end''',
    "slider steppers move to the next value and stop at either bound": r'''
      login({ scale = 1.027 }); open(); local box = go("maelstrom").controls.scale
      assert(ns.db.scale == 1.027)
      click(box.plus); assert(ns.db.scale == 1.05)
      click(box.minus); assert(ns.db.scale == 1)
      box.slider:SetValue(0.5); assert(not box.minus.enabled and box.plus.enabled)
      click(box.minus); click(box.plus); assert(ns.db.scale == 0.55 and box.minus.enabled)
      box.slider:SetValue(2); assert(box.minus.enabled and not box.plus.enabled)
      click(box.plus); click(box.minus); assert(ns.db.scale == 1.95 and box.plus.enabled); clean()''',
    "the mouse wheel and scrollbar reach the last tracker setting": r'''
      login(nil); open(); local list = go("tracker")
      local scroll, last = W.scroll, list.controls.trackFree_impStormstrike:GetParent()
      local rowTop = -last.point[3]
      assert(scroll:GetScrollChild() == list and scroll:GetVerticalScroll() == 0 and rowTop > scroll.height)
      for _ = 1, 24 do scroll.scripts.OnMouseWheel(scroll, -1) end
      local offset = scroll:GetVerticalScroll()
      assert(offset == list.height - scroll.height and scroll.bar.value == offset)
      assert(rowTop >= offset and rowTop + last:GetHeight() <= offset + scroll.height)
      scroll.bar:SetValue(0); assert(scroll:GetVerticalScroll() == 0)
      scroll.bar:SetValue(offset); assert(scroll:GetVerticalScroll() == offset)
      go("general"); assert(scroll:GetVerticalScroll() == 0 and not scroll.bar:IsShown()); clean()''',
    "a change in combat builds its frames after it": r'''
      login(nil); open(); fight(true); local old = ns.overlayHost
      ns.ChangeSetting("scale", 2); flush(); assert(ns.overlayHost == old)
      fight(false); assert(ns.overlayHost ~= old and ns.overlayHost:GetScale() == 2)''',
    "the preview follows the settings at once": r'''
      login(nil); local n = #frames; open(); local _, p = go("maelstrom")
      assert(p.overlay:IsShown() and p.flash:IsShown() and p.bolt.glows.proc:IsShown() and not p.count:IsShown())
      ns.ChangeSetting("glowStyle", "ring"); assert(p.bolt.glows.ring:IsShown() and not p.bolt.glows.proc:IsShown())
      ns.ChangeSetting("showFrom", 3); click(p.steps[2]); assert(not p.overlay:IsShown() and not p.bolt.glows.ring:IsShown())
      assert(p.steps[2].diamond.lit and not p.steps[3].diamond.lit)
      click(p.steps[3]); assert(p.overlay:IsShown() and not p.flash:IsShown())
      ns.ChangeSetting("hideOOC", true)
      assert(p.overlay:IsShown() and W.stage.caption.txt:find("Only show in combat", 1, true))
      local s = p.overlay:GetScale(); ns.ChangeSetting("scale", 2); assert(math.abs(p.overlay:GetScale() - 2 * s) < 1e-9)
      ns.ChangeSetting("overlay", false); assert(not p.overlay:IsShown())
      _, p = go("stormstrike"); assert(p.icon.glows.ring:IsShown()); ns.ChangeSetting("ssAlert", false); assert(not p.icon.glows.ring:IsShown())
      _, p = go("tracker"); assert(p.icons.shield:IsShown()); ns.ChangeSetting("trackShield", false); assert(not p.icons.shield:IsShown())
      ns.ChangeSetting("tracker", false); for _, i in pairs(p.icons) do assert(not i:IsShown()) end
      _, p = go("clearcasting")
      assert(p.host:IsShown() and W.stage.caption.txt:find("Only show in combat", 1, true))
      ns.ChangeSetting("hideOOC", false); assert(W.stage.caption.txt == "Preview")
      ns.ChangeSetting("cc", false); assert(not p.host:IsShown())
      _, p = go("reminders"); ns.ChangeSetting("remindColor", "ff112233"); assert(p.text.txt:find("|cff112233", 1, true))
      ns.ChangeSetting("remindEffect", "color"); now = now + 0.5; p.holder.scripts.OnUpdate(p.holder)
      assert(p.text.txt:find("missing") and not p.text.txt:find("|cff112233", 1, true))
      ns.ChangeSetting("remindSize", 40); assert(p.text.font[2] == 40)
      p.text.GetStringWidth = function() return 900 end
      ns.ChangeSetting("remindEffect", "grow")
      now = now + 0.5; p.holder.scripts.OnUpdate(p.holder)
      assert(p.text.scale == 1.25 and math.abs(p.holder:GetScale() * 900 * p.text.scale - 730) < 1e-9)
      for i = n + 1, #frames do assert(frames[i].kind ~= "AuraContainer") end; clean()''',
    "the tracker layout choice immediately rearranges preview icons": r'''
      login(nil); open(); local list, p = go("tracker")
      local first, second = p.icons.flameShock, p.icons.stormstrike
      local _, _, _, x1, y1 = first:GetPoint()
      local _, _, _, x2, y2 = second:GetPoint()
      assert(x1 < x2 and y1 == y2)
      choose(list.controls.trackLayout, "vertical")
      _, _, _, x1, y1 = first:GetPoint()
      _, _, _, x2, y2 = second:GetPoint()
      assert(x1 == x2 and y1 - y2 == ns.db.iconSize + 4); clean()''',
    "diamonds are lit while a page can show or play something": r'''
      login(nil); open()
      local function lit(k) return W.nav[k].diamond.lit end
      for _, p in ipairs(ns.PAGES) do
        assert(W.nav[p.key].diamond:IsShown() == (p.key ~= "general"))
        if p.onKeys then
          assert(lit(p.key), p.key)
          for i, key in ipairs(p.onKeys) do ns.ChangeSetting(key, false); assert(lit(p.key) == (i < #p.onKeys), key) end
          ns.ChangeSetting(p.onKeys[1], true); assert(lit(p.key))
        end
      end
      ns.ChangeSetting("overlay", false); ns.ChangeSetting("glow", false); ns.ChangeSetting("sound", true)
      assert(lit("maelstrom"))
      ns.ChangeSetting("sound", false); assert(not lit("maelstrom"))
      ns.ChangeSetting("ssAlert", false); ns.ChangeSetting("ssSound", true)
      assert(lit("stormstrike"))
      ns.ChangeSetting("ssSound", false); assert(not lit("stormstrike"))
      ns.ChangeSetting("tracker", false); assert(not lit("tracker"))''',
    "overlay off: Clearcasting still follows Only show in combat": r'''
      login({ overlay = false, hideOOC = true })
      assert(ns.overlayHost == nil and ns.ccHost.alpha == 0 and next(ns.glowHosts) == nil)
      fight(true); assert(ns.ccHost.alpha == 1); fight(false); assert(ns.ccHost.alpha == 0)
      SlashCmdList.STORMWATCH("status"); assert(said("overlay: off") and not said("not built"))
      ns.ChangeSetting("overlay", true); flush(); assert(ns.overlayHost.alpha == 0 and ns.overlayBuilt)
      local old = ns.overlayHost; ns.ChangeSetting("overlay", false); flush()
      assert(not old:IsShown() and ns.overlayHost == nil and not ns.overlayBuilt)
      for c in pairs(ns.liveContainers) do assert(c.parent ~= old) end
      ns.SetUnlocked(true); ns.SetUnlocked(false); ns.Preview(5); flush(); clean()''',
    "overlay off: the Lightning Bolt glow and the 5-stack sound still work": r'''
      local atMax = false
      C_SpellActivationOverlay = { IsSpellOverlayed = function() return atMax end }
      GetActionInfo = function() return "spell", ns.BOLT_ID end
      ActionButton1 = CreateFrame("Button"); ActionButton1.action = 1; ActionButton1.GetObjectType = function() return "Button" end
      login({ overlay = false, glow = true, sound = true, alertSound = "mapPing", ssAlert = false, ssSound = false })
      ns.Rebuild(); flush(); clean()
      local host = ns.glowHosts[ActionButton1]; assert(ns.overlayHost == nil and host and host:IsShown())
      local live = false; for c in pairs(ns.liveContainers) do live = live or c.parent == host end; assert(live)
      local function tick() for i = 1, #frames do local f = frames[i]; if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.3) end end end
      now = now + 10; fight(true); played = {}; tick(); assert(#played == 0)
      atMax = true; tick(); tick(); assert(#played == 1 and played[1] == 3175); clean()''',
    "tracker off: no icons, and a new spell is not a reason to rebuild": r'''
      login(nil); local old = ns.trackHost; assert(#ns.trackIcons == 6)
      ns.ChangeSetting("tracker", false); flush()
      assert(not old:IsShown() and ns.trackHost == nil and #ns.trackIcons == 0 and ns.trackKnown == ns.TrackerKnownKey())
      fire("SPELLS_CHANGED"); flush(); ns.SetUnlocked(true); ns.SetUnlocked(false)
      local overlay = ns.overlayHost
      ns.trackKnown = "old"; fire("SPELLS_CHANGED"); flush()
      assert(ns.trackKnown == ns.TrackerKnownKey() and ns.overlayHost == overlay)
      ns.ChangeSetting("tracker", true); flush(); overlay = ns.overlayHost
      ns.trackKnown = "old"; fire("SPELLS_CHANGED"); flush()
      assert(ns.trackKnown == ns.TrackerKnownKey() and ns.overlayHost ~= overlay)
      ns.ChangeSetting("tracker", false); flush()
      SlashCmdList.STORMWATCH("status"); assert(said("tracker icons: off")); clean()''',
    "Move frames clears the window and reopening offers Lock frames": r'''
      login(nil); open(); click(W.move)
      assert(ns.unlocked and not W:IsShown())
      open(); assert(W.move.label.txt == "Lock frames")
      click(W.move); assert(not ns.unlocked and W:IsShown()); clean()''',
    "a failed destination page leaves the previous page usable": r'''
      login(nil); open(); local old = W.lists.maelstrom
      local setting = ns.SETTINGS.minimapIcon
      local kind = setting.kind; setting.kind = "missing control"
      click(W.nav.general)
      assert(W.page.key == "maelstrom" and old:IsShown() and W.scroll:GetScrollChild() == old)
      assert(W.lists.general == nil and errors == 1)
      setting.kind = kind
      assert(go("general"):IsShown() and not old:IsShown() and errors == 1)''',
    "a failed preview build can be retried": r'''
      login(nil); open()
      local clearcastingArt = ns.ClearcastingArt
      ns.ClearcastingArt = function() error("preview build failed") end
      go("clearcasting")
      assert(W.stage.pages.clearcasting == nil and W.stage.caption.txt == "Preview unavailable" and errors == 1)
      ns.ClearcastingArt = clearcastingArt
      ns.RefreshWindow()
      assert(W.stage.pages.clearcasting.host:IsVisible() and W.stage.caption.txt == "Preview" and errors == 1)''',
    "combat: a line says so and the buttons wait": r'''
      login(nil); open(); local list = go("general"); local reset = list.buttons.Reset
      assert(W.move.enabled and W.test.enabled and reset.enabled and not W.combatLine:IsShown())
      click(reset); assert(W.ask:IsShown()); fight(true)
      assert(not (W.move.enabled or W.test.enabled or reset.enabled or W.ask:IsShown()) and W.combatLine:IsShown() and W:IsShown())
      fight(false); assert(W.move.enabled and W.test.enabled and reset.enabled and not W.combatLine:IsShown())
      W:Hide(); fight(true); open(); assert(not W.test.enabled)''',
    "a page first opened in combat has its buttons off": r'''
      login(nil); fight(true); open(); local list = go("general"); assert(not list.buttons.Reset.enabled)
      fight(false); assert(list.buttons.Reset.enabled)''',
    "reset asks, then keeps only what is not a setting": r'''
      local db = copy(V13); db.importUndo, db.probe, db.probeOn, db.setupPending, db.soundKit = {}, {}, true, true, 5
      db.windowPoint = { "CENTER", "UIParent", "CENTER", 7, 7 }
      login(db); local minimap = db.minimap; open(); local reset = go("general").buttons.Reset
      ns.Count("beforeReset"); ns.ProbeNote("beforeReset", "old")
      click(reset); click(W.ask.no); assert(db.width == 300 and not W.ask:IsShown())
      click(reset); click(W.ask.yes); flush(); clean()
      assert(ns.db == db and StormwatchDB == db)
      for k, v in pairs(ns.DEFAULTS) do if k ~= "trackPoints" then assert(same(db[k], v), k) end end
      assert(db.minimap == minimap and minimap == minimapTable and minimap.hide == false and db.learnedIds[99] and db.setupPending and db.windowPoint[4] == 7)
      fire("PLAYER_LOGOUT")
      for _, k in ipairs({ "importUndo", "probe", "probeOn", "farseerCD", "soundKit" }) do assert(db[k] == nil, k) end
      ns.RunProbe("on"); ns.Count("afterReset"); fire("PLAYER_LOGOUT")
      local probe = db.probe.session
      assert(probe.counters.beforeReset == nil and probe.notes.beforeReset == nil and probe.counters.afterReset == 1)
      db.point[4] = 50; assert(ns.DEFAULTS.point[4] == 0)
      fight(true); SlashCmdList.STORMWATCH("reset"); assert(db.point[4] == 50)''',
    "the test hides the window and brings it back": r'''
      login(nil); open(); click(W.test); assert(not W:IsShown() and ns.previewing); flush(); assert(W:IsShown() and not ns.previewing)
      W:Hide(); SlashCmdList.STORMWATCH("test"); flush(); assert(not W:IsShown())
      open(); click(W.test); fight(true); flush(); assert(not W:IsShown()); fight(false); assert(W:IsShown())
      click(W.test); open(); W:Hide(); flush(); assert(not W:IsShown()); clean()''',
    "a failed on-screen test restores the window and leaves no active preview": r'''
      login(nil); open()
      local findBoltButtons = ns.FindBoltButtons
      ns.FindBoltButtons = function() error("test start failed") end
      click(W.test); flush()
      assert(W:IsShown() and not ns.previewing and not ns.previewToken and not ns.overlayHost.preview:IsShown())
      assert(errors == 1)
      ns.FindBoltButtons = findBoltButtons
      click(W.test); assert(not W:IsShown() and ns.previewing)
      flush(); assert(W:IsShown() and not ns.previewing and errors == 1)''',
    "the timed reminder sample sits below the window and stops on disable": r'''
      login(nil); open(); go("reminders")
      local reminder = reminderFrame()
      local strata = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
      ns.ChangeSetting("remindSize", 40)
      assert(reminder:IsVisible() and W:IsVisible())
      assert(strata[reminder:GetFrameStrata()] < strata[W:GetFrameStrata()])
      ns.ChangeSetting("reminders", false); assert(not reminder:IsShown())
      ns.ChangeSetting("remindSize", 42); assert(reminder:IsShown())
      flush(); assert(not reminder:IsShown()); clean()''',
    "canceling the color picker restores the old color": r'''
      login({ remindColor = "FF0a0B0c" }); open(); local swatch = go("reminders").controls.remindColor
      click(swatch); assert(ns.db.remindColor == "FF0a0B0c")
      ColorPickerFrame:Pick(1, 0, 0); assert(ns.db.remindColor == "ffff0000")
      ColorPickerFrame.cancelFunc({}); ColorPickerFrame:Hide(); assert(ns.db.remindColor == "FF0a0B0c")
      click(swatch); ColorPickerFrame:Pick(0, 1, 0); ColorPickerFrame:Hide(); W:Hide(); assert(ns.db.remindColor == "ff00ff00")
      open(); click(swatch); ColorPickerFrame:Pick(0, 0, 1); W:Hide(); assert(ns.db.remindColor == "ff00ff00" and not ColorPickerFrame:IsShown())
      open(); click(swatch); ColorPickerFrame:Pick(0, 0, 1); ns.ResetSettings()
      assert(ns.db.remindColor == ns.DEFAULTS.remindColor and not ColorPickerFrame:IsShown())''',
    "the window remembers its place": r'''
      login(nil); open(); W.top.scripts.OnDragStart(W.top); W:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 30, -40); W.top.scripts.OnDragStop(W.top)
      assert(same(ns.db.windowPoint, { "TOPLEFT", "UIParent", "TOPLEFT", 30, -40 })); W:Hide(); W:SetPoint("CENTER"); open()
      assert(W.point[1] == "TOPLEFT" and W.point[4] == 30)''',
    "picking a sound plays it, except in combat": r'''
      login(nil); played = {}; ns.ChangeSetting("alertSound", "mapPing"); assert(#played == 1 and played[1] == 3175)
      fight(true); played = {}; ns.ChangeSetting("ssSoundName", "bell"); assert(#played == 0 and ns.db.ssSoundName == "bell")''',
}


def addon():
    toc = (ROOT / "Stormwatch.toc").read_text(encoding="utf-8").splitlines()
    files = [f.strip() for f in toc if f.strip().endswith(".lua") and not f.startswith("Libs")]
    lua = load(files, BEFORE)
    lua.execute(HELPERS)
    lua.execute(OLD)
    return lua


sys.exit(1 if run(TESTS, addon) else 0)
