"""Settings, window and preview checks against stubbed WoW frames.

Run from anywhere: python tests/test_settings.py
Loads the whole addon in the order of the .toc and logs in as a shaman.
"""
import sys

from addon import addon
from stubs import run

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

SS_HELPERS = r'''
-- a secret value: any arithmetic, comparison or indexing on it raises
SECRET = setmetatable({}, {
  __index = function() error("secret indexed") end, __add = function() error("secret arithmetic") end,
  __sub = function() error("secret arithmetic") end, __lt = function() error("secret compared") end,
  __le = function() error("secret compared") end, __concat = function() error("secret concatenated") end,
})
issecretvalue = function(v) return rawequal(v, SECRET) end
cd = { isActive = false, isOnGCD = false, startTime = 0, duration = 0 }
C_Spell.GetSpellCooldown = function() return cd end
function unknownStormstrike()
  C_Spell.GetSpellInfo = function() return nil end
  C_SpellBook.IsSpellKnown = function() return false end
end
function ssLogin(saved)
  login(saved or {})
  ssPlayed = 0
  ns.Count = function(k) if k == "ssSoundPlayed" then ssPlayed = ssPlayed + 1 end end
  for _, f in ipairs(frames) do if f.events.SPELL_UPDATE_COOLDOWN and f.scripts.OnUpdate then poll = f end end
  assert(poll)
end
function tick(dt) now = now + (dt or 0.2); poll.scripts.OnUpdate(poll, 0.2) end
-- the pull is Stormstrike: its cooldown event comes out of combat, readable
function opener(t, dur)
  now = t or 100
  cd = { isActive = true, isOnGCD = false, startTime = now, duration = dur or 6 }
  fire("SPELL_UPDATE_COOLDOWN", 17364)
end
-- in combat start and duration are secret
function hidden(active, gcd) cd = { isActive = active, isOnGCD = gcd, startTime = SECRET, duration = SECRET } end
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
      assert(ns.db == db and db.overlay == true and db.tracker == true and db.setupPending == nil)
      assert(db.shieldNumber == false and ns.shieldHost == nil)''',
    "a legacy centered tracker bar keeps its screen position with a detached icon": r'''
      local bar = { "CENTER", "UIParent", "CENTER", 0, 60 }
      local shield = { "CENTER", "UIParent", "BOTTOMLEFT", 700, 500 }
      login({ trackPoint = bar, trackFree_shield = true, trackPoints = { shield = shield } })
      assert(ns.trackHost.barCount == 5 and ns.trackHost:GetWidth() == 196)
      assert(ns.trackHost:GetLeft() == 842 and ns.trackHost:GetTop() == 618)
      local detached
      for _, icon in ipairs(ns.trackIcons) do
        if icon.def.key == "shield" then detached = icon end
      end
      local x, y = assert(detached):GetCenter(); assert(x == 700 and y == 500)
      assert(same(ns.db.trackPoint, bar) and same(ns.db.trackPoints.shield, shield)); clean()''',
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
      login({})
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
      go("clearcasting"); assert(scroll:GetVerticalScroll() == 0 and not scroll.bar:IsShown()); clean()''',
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
      _, p = go("stormstrike"); assert(p.icon.glows.ring:IsShown()); ns.ChangeSetting("ssAlert", false); assert(p.icon.glows.ring:IsShown())
      assert(W.stage.caption.txt:find("tracker icon only", 1, true)); ns.ChangeSetting("ssTrackGlow", false); assert(not p.icon.glows.ring:IsShown())
      assert(p.shock.glows.ring:IsShown() and W.stage.caption.txt:find("shocks are ready", 1, true))
      ns.ChangeSetting("shockAlert", false); assert(not p.shock.glows.ring:IsShown() and W.stage.caption.txt:find("glows are off", 1, true))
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
    "the tracker's Stormstrike icon glows while Stormstrike is ready, apart from the buttons": r'''
      cdActive = false
      C_Spell.GetSpellCooldown = function() return { isActive = cdActive, isOnGCD = false } end
      login({ ssAlert = false, ssSound = false, ssTrackGlow = true })
      local holder
      for _, h in ipairs(ns.trackIcons) do if h.def.key == "stormstrike" then holder = h end end
      local g = assert(ns.ssTrackGlow); assert(holder and g.parent == holder and not g:IsShown())
      local poll
      for _, f in ipairs(frames) do if f.events.SPELL_UPDATE_COOLDOWN and f.scripts.OnUpdate then poll = f end end
      -- only the tracker glow on: the cooldown is still read, by the event and by the poll
      fight(true); fire("SPELL_UPDATE_COOLDOWN"); assert(g:IsShown())
      cdActive = true; fire("SPELL_UPDATE_COOLDOWN"); assert(not g:IsShown())
      cdActive = false; poll.scripts.OnUpdate(poll, 0.2); assert(g:IsShown())
      -- the bars changing in a fight do not touch it
      ns.ButtonsChanged(); assert(g:IsShown())
      -- switched off in the fight: gone at once, rebuilt without it after
      ns.ChangeSetting("ssTrackGlow", false); assert(not g:IsShown())
      fight(false); flush(); assert(ns.ssTrackGlow == nil and not g:IsShown()); clean()''',
    "the tracker's Stormstrike glow: preview, style, rebuilds and its icon off": r'''
      login(nil); local g = assert(ns.ssTrackGlow); assert(g.style == "proc")
      open(); click(W.test); assert(g:IsShown()); flush(); assert(not g:IsShown())
      ns.ChangeSetting("glowStyle", "ring"); flush()
      local g2 = assert(ns.ssTrackGlow); assert(g2 ~= g and g2.style == "ring" and not g:IsShown())
      ns.ChangeSetting("iconSize", 50); flush()
      local n = 0
      for _, f in ipairs(frames) do if f.style and f.parent and f.parent.def and f:IsShown() ~= nil and f.parent:IsShown() and f.parent.def.key == "stormstrike" and f.parent:GetParent() == ns.trackHost then n = n + 1 end end
      assert(n == 1, n)
      ns.ChangeSetting("trackStormstrike", false); flush(); assert(ns.ssTrackGlow == nil)
      ns.ChangeSetting("tracker", false); flush(); assert(ns.ssTrackGlow == nil); clean()''',
    "who switched the Stormstrike glow off does not get the tracker glow": r'''
      login({ ssAlert = false }); assert(ns.db.ssTrackGlow == false and ns.ssTrackGlow == nil)
      ns.ReplaceSettings({ ssAlert = true }); assert(ns.db.ssTrackGlow == true)
      ns.ReplaceSettings({ ssAlert = false }); assert(ns.db.ssTrackGlow == false)
      ns.ReplaceSettings({ ssAlert = false, ssTrackGlow = true }); assert(ns.db.ssTrackGlow == true); flush(); clean()''',
    "a new or 1.5 profile with the Stormstrike glow on gets the tracker glow": r'''
      login({ ssAlert = true }); assert(ns.db.ssTrackGlow == true and ns.ssTrackGlow); clean()''',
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
          for _, key in ipairs(p.onKeys) do ns.ChangeSetting(key, true) end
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
      click(W.move); assert(not ns.unlocked and W:IsShown() and W.move.label.txt == "Move frames"); clean()''',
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
      ns.RunProbe("on"); ns.Count("afterReset"); fight(true); fight(false); fire("PLAYER_LOGOUT")
      local probe = db.probe.sessions["Tester Testson"][1]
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
    "a caught sample-show failure restores the window immediately": r'''
      login({ shieldNumber = true }); open()
      local sample = ns.overlayHost.preview
      local setShown = sample.SetShown
      sample.SetShown = function(self, on)
        if on then error("cannot show test sample") end
        setShown(self, on)
      end
      click(W.test)
      assert(W:IsShown() and not ns.previewing and not ns.previewToken and said("cannot show test sample"))
      assert(not sample:IsShown() and not ns.ccHost.preview[1]:IsShown() and not ns.shieldHost.sample:IsShown())
      assert(ns.shieldHost.live.alpha == 1)
      sample.SetShown = setShown; click(W.test); assert(ns.previewing and not W:IsShown())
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
    "combat options are opt-in for existing profiles": r'''
      login({ ssAlert = true, reminders = true })
      assert(ns.db.ssIgnoreGCD == false and ns.db.remindCombatOnly == false and ns.db.remindAfterCombat == false)
      open(); assert(go("stormstrike").controls.ssIgnoreGCD)
      local r = go("reminders").controls; assert(r.remindCombatOnly and r.remindAfterCombat); clean()''',
    "Stormstrike button follows its own cooldown through a GCD without a tracker or reset": r'''
      ActionButton1 = CreateFrame("Button"); ActionButton1.action = 1
      ActionButton1.GetObjectType = function() return "Button" end
      GetActionInfo = function() return "spell", ns.SS_ID end
      local zero, ignore = false
      C_Spell.GetSpellCooldownDuration = function(id, skip)
        ignore = skip; return { IsZero = function() return zero end }
      end
      ssLogin({ tracker = false, ssTrackGlow = false, ssSound = false, ssIgnoreGCD = true })
      local g = assert(ns.ssGlows[ActionButton1]); assert(not g:IsShown())
      opener(100, 8); hidden(true, false); fight(true); assert(ignore and g.alpha == 0)
      hidden(true, true); fire("SPELL_UPDATE_COOLDOWN"); zero = true; tick(8)
      assert(g:IsShown() and g.alpha == 1 and ssPlayed == 0)
      fire("ACTIONBAR_SLOT_CHANGED", 2); assert(g:IsShown())
      GetActionInfo = function() return "item", 42 end; tick(); assert(not g:IsShown())
      GetActionInfo = function() return "spell", ns.SS_ID end; tick(); assert(g:IsShown())
      zero = SECRET; C_CurveUtil = { EvaluateColorValueFromBoolean = function(v, a, b)
        if rawequal(v, SECRET) and a == 1 and b == 0 then return SECRET end end }
      tick(); assert(rawequal(g.alpha, SECRET))
      fight(false); assert(not g:IsShown() and g.alpha == 1); clean()''',
    "Stormstrike: a real cooldown (isOnGCD false) sounds once when it ends": r'''
      ssLogin(); fight(true); hidden(true, false); fire("SPELL_UPDATE_COOLDOWN", 17364)
      now = now + 6; hidden(false, false); fire("SPELL_UPDATE_COOLDOWN"); assert(ssPlayed == 1)
      tick(2); tick(); assert(ssPlayed == 1); clean()''',
    "Stormstrike: an active read with isOnGCD nil stays unknown and ends silently": r'''
      ssLogin(); fight(true); hidden(true, nil); fire("SPELL_UPDATE_COOLDOWN", 17364)
      now = now + 6; hidden(false, nil); fire("SPELL_UPDATE_COOLDOWN"); tick(2); assert(ssPlayed == 0); clean()''',
    "Stormstrike: a GCD read (isOnGCD true) changes nothing": r'''
      ssLogin({ ssTrackGlow = true }); fight(true); hidden(false, false); fire("SPELL_UPDATE_COOLDOWN")
      assert(ns.ssTrackGlow:IsShown())
      hidden(true, true); fire("SPELL_UPDATE_COOLDOWN"); assert(ns.ssTrackGlow:IsShown())
      hidden(true, false); fire("SPELL_UPDATE_COOLDOWN"); assert(not ns.ssTrackGlow:IsShown())
      hidden(true, true); fire("SPELL_UPDATE_COOLDOWN"); now = now + 6; hidden(false, false); tick()
      assert(ssPlayed == 1 and ns.ssTrackGlow:IsShown()); clean()''',
    "Stormstrike opener: the cooldown event before the fight, ended by an event: one sound": r'''
      ssLogin(); opener(100, 6); fight(true); hidden(true, true); fire("SPELL_UPDATE_COOLDOWN")
      tick(); assert(ssPlayed == 0)
      now = 106.1; hidden(false, nil); fire("SPELL_UPDATE_COOLDOWN"); assert(ssPlayed == 1)
      tick(2); tick(2); assert(ssPlayed == 1); clean()''',
    "Stormstrike opener: nothing else cast, the poll finds it ready: one sound": r'''
      ssLogin(); opener(100, 6); fight(true); hidden(true, nil)
      for _ = 1, 20 do tick(0.2) end; assert(ssPlayed == 0)
      now = 106.1; hidden(false, nil); tick(0); assert(ssPlayed == 1)
      for _ = 1, 10 do tick(1.5) end; assert(ssPlayed == 1); clean()''',
    "Stormstrike opener: as the first cooldown event of the session": r'''
      ssLogin(); opener(100, 6)
      fight(true); hidden(true, nil); now = 106.1; hidden(false, nil); tick(0); assert(ssPlayed == 1); clean()''',
    "Stormstrike opener: after SPELLS_CHANGED": r'''
      ssLogin(); fire("SPELLS_CHANGED"); opener(100, 6); fire("SPELLS_CHANGED")
      fight(true); hidden(true, nil); now = 106.1; hidden(false, nil); tick(0); assert(ssPlayed == 1); clean()''',
    "Stormstrike opener: secret values at combat entry keep the stored end": r'''
      ssLogin(); opener(100, 6); hidden(true, nil); fight(true)
      now = 106.1; hidden(false, nil); tick(0); assert(ssPlayed == 1); clean()''',
    "Stormstrike opener: a second pull during the same cooldown still counts": r'''
      ssLogin(); fight(true); now = 100; hidden(true, false); fire("SPELL_UPDATE_COOLDOWN", 17364)
      now = 101; fight(false)
      cd = { isActive = true, isOnGCD = false, startTime = 100, duration = 6 }; fire("PLAYER_REGEN_ENABLED")
      now = 103; hidden(true, nil); fight(true); tick(0.2); assert(ssPlayed == 0)
      now = 106.1; hidden(false, nil); tick(0); assert(ssPlayed == 1)
      tick(2); assert(ssPlayed == 1); clean()''',
    "Stormstrike opener: back-to-back pulls, the fight ends on cooldown, one sound": r'''
      ssLogin(); fight(true); now = 100; hidden(true, false); fire("SPELL_UPDATE_COOLDOWN", 17364)
      -- combat ends: start and duration readable again
      combat = false; fighting = false; cd = { isActive = true, isOnGCD = false, startTime = 100, duration = 6 }
      now = 101; fire("PLAYER_REGEN_ENABLED")
      now = 102; hidden(true, nil); fight(true); assert(ssPlayed == 0)
      now = 106.1; hidden(false, nil); tick(0); assert(ssPlayed == 1)
      tick(2); tick(2); assert(ssPlayed == 1); clean()''',
    "Stormstrike opener: no cooldown event before the fight, nothing played": r'''
      ssLogin(); now = 100; fight(true); hidden(false, nil); tick(); tick(2); assert(ssPlayed == 0); clean()''',
    "Stormstrike opener: a readable zero or GCD-only duration is not an opener": r'''
      ssLogin(); now = 100; cd = { isActive = false, isOnGCD = false, startTime = 0, duration = 0 }
      fire("SPELL_UPDATE_COOLDOWN"); fight(true); hidden(false, nil); tick(); tick(2); assert(ssPlayed == 0)
      fight(false); now = 200; cd = { isActive = true, isOnGCD = true, startTime = 200, duration = 1.5 }
      fire("SPELL_UPDATE_COOLDOWN"); fight(true); hidden(true, nil); tick(0.5)
      now = 201.6; hidden(false, nil); tick(); tick(2); assert(ssPlayed == 0); clean()''',
    "Stormstrike opener: a GCD-only read before the pull keeps the stored end": r'''
      ssLogin(); opener(100, 6)
      now = 105; cd = { isActive = true, isOnGCD = true, startTime = 105, duration = 1.5 }; fire("SPELL_UPDATE_COOLDOWN")
      hidden(true, nil); fight(true); now = 106.1; hidden(false, nil); tick(0); assert(ssPlayed == 1)
      fight(false); now = 200; cd = { isActive = false, isOnGCD = false, startTime = 0, duration = 0 }; fire("SPELL_UPDATE_COOLDOWN")
      now = 201; cd = { isActive = true, isOnGCD = true, startTime = 201, duration = 1.5 }; fire("SPELL_UPDATE_COOLDOWN")
      hidden(true, nil); fight(true); now = 203; hidden(false, nil); tick(0); tick(2); assert(ssPlayed == 1); clean()''',
    "Stormstrike opener: a stored end already past at the next pull plays nothing": r'''
      ssLogin(); opener(100, 6); now = 300; hidden(true, nil); fight(true); tick()
      now = 306.1; hidden(false, nil); tick(0); tick(2); assert(ssPlayed == 0); clean()''',
    "Stormstrike opener: an unknown spell reads nothing and plays nothing": r'''
      unknownStormstrike(); local reads = 0
      C_Spell.GetSpellCooldown = function(id) if id == 17364 then reads = reads + 1 end return cd end
      ssLogin(); opener(100, 6); fight(true); hidden(true, nil); now = 106.1; hidden(false, nil); tick(); tick(2)
      assert(ssPlayed == 0 and reads == 0, reads); clean()''',
    "Stormstrike opener: a secret read and no stored end: no error, no sound": r'''
      ssLogin(); now = 100; hidden(true, nil); fire("SPELL_UPDATE_COOLDOWN", 17364)
      fight(true); tick(); now = 106.1; hidden(false, nil); tick(); tick(2); assert(ssPlayed == 0); clean()
      C_Spell.GetSpellCooldown = function() error("API failed") end
      fight(false); fire("SPELL_UPDATE_COOLDOWN"); fight(true); tick(); assert(ssPlayed == 0)
      C_Spell.GetSpellCooldown = function() return SECRET end
      fight(false); fire("SPELL_UPDATE_COOLDOWN"); fight(true); tick(); assert(ssPlayed == 0); clean()''',
    "Stormstrike opener: with every Stormstrike alert off, a sound turned on mid-fight stays quiet": r'''
      ssLogin({ ssAlert = false, ssSound = false, ssTrackGlow = false }); opener(100, 6); fight(true)
      ns.ChangeSetting("ssSound", true); hidden(true, nil); tick()
      now = 106.1; hidden(false, nil); tick(); tick(2); assert(ssPlayed == 0); clean()''',
    "Stormstrike opener: a different Stormstrike ID forgets the stored end": r'''
      ssLogin(); opener(100, 6)
      C_Spell.GetSpellInfo = function() return { spellID = 2 } end; fire("SPELLS_CHANGED")
      cd = { isActive = true, isOnGCD = false, startTime = SECRET, duration = SECRET }
      fight(true); now = 106.1; hidden(false, nil); tick(0); tick(2); assert(ssPlayed == 0); clean()''',
}


sys.exit(1 if run(TESTS, lambda: addon(OLD + SS_HELPERS)) else 0)
