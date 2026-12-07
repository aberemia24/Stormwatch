"""Move mode checks against stubbed WoW frames.

Run from anywhere: python tests/test_mover.py
"""
import sys

from addon import addon
from stubs import run

HELP = r'''
function handle(key)
  for _, f in ipairs(frames) do
    if rawget(f, "mover") and f.mover.key == key and f:IsVisible() then return f end
  end
end
function button(text)
  for _, f in ipairs(frames) do
    if rawget(f, "label") and f.label.txt == text and f:IsVisible() then return f end
  end
end
function keys() for _, f in ipairs(frames) do if f.scripts.OnKeyDown then return f end end end
function down(key) keysDown[key] = true; local k = keys(); k.scripts.OnKeyDown(k, key); return not k.propagate end
function up(key) keysDown[key] = nil; local k = keys(); k.scripts.OnKeyUp(k, key); return not k.propagate end
function tick(s) now = now + (s or 0.01); local k = keys(); if k:IsVisible() then k.scripts.OnUpdate(k, s) end end
function grab(h) h.scripts.OnMouseDown(h); h.scripts.OnDragStart(h) end
-- the game leaves any anchor behind; this one has the center at x, y
function carry(h, x, y) h:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x - h.w / 2, y + h.h / 2); tick() end
function drop(h) h.scripts.OnDragStop(h) end
function drag(h, x, y) grab(h); carry(h, x, y); drop(h) end
function near(a, b) return math.abs(a - b) < 0.01 end
-- is the frame's center at x, y on the screen?
function at(f, x, y) local s, cx, cy = f:GetScale(), f:GetCenter(); return near(cx * s, x) and near(cy * s, y) end
function point(p, a, x, y) return p[1] == a and p[2] == "UIParent" and p[3] == "BOTTOMLEFT" and near(p[4], x) and near(p[5], y) end
function holder(key) for _, h in ipairs(ns.trackIcons) do if h.def.key == key then return h end end end
'''

TESTS = {
    "opening and closing move mode saves nothing and moves nothing": r'''
      login({ scale = 1.5, ccPoint = { "LEFT", "UIParent", "LEFT", -350, 9 }, trackFree_shield = true })
      local saved, x, y = copy(ns.db), ns.ccHost:GetCenter()
      ns.SetUnlocked(true); tick(); grab(handle("overlay")); drop(handle("overlay"))
      assert(at(handle("clearcasting"), x, y) and not handle("clearcasting"):IsClampedToScreen())
      click(button("Done")); flush()
      assert(same(saved, ns.db) and at(ns.ccHost, x, y) and not ns.ccHost:IsClampedToScreen()); clean()''',
    "no frames before move mode is used": r'''
      login(nil); local n = #frames; fight(true); fight(false); assert(keys() == nil and #frames == n)''',
    "no frames on another class": r'''
      CLASS = "MAGE"; local n = #frames; login(nil)
      SlashCmdList.STORMWATCH("move"); ns.SetUnlocked(true); flush(); fight(true)
      assert(#frames == n and not ns.unlocked); clean()''',
    "every frame follows its handle and keeps the shape its position is saved in": r'''
      login({ scale = 1.5, ccScale = 0.5, trackFree_shield = true }); ns.SetUnlocked(true)
      local h = handle("overlay"); assert(h.w == 384 and at(h, 960, 700))
      grab(h); carry(h, 500, 600); assert(at(ns.overlayHost, 500, 600) and ns.db.point[1] == "CENTER" and ns.db.point[5] == 160)
      drop(h); assert(point(ns.db.point, "CENTER", 500, 600) and at(ns.overlayHost, 500, 600) and at(h, 500, 600))
      drag(handle("clearcasting"), 400, 300); assert(point(ns.db.ccPoint, "CENTER", 400, 300) and at(ns.ccHost, 400, 300))
      h = handle("tracker"); assert(h.w == 5 * 40 - 4 and h.h == 36)
      drag(h, 600, 400); assert(point(ns.db.trackPoint, "TOPLEFT", 600 - h.w / 2, 418) and at(ns.trackHost, 600, 400))
      drag(handle("icon shield"), 300, 200); assert(point(ns.db.trackPoints.shield, "CENTER", 300, 200) and at(holder("shield"), 300, 200))
      h = handle("reminders"); drag(h, 700, 900); assert(point(ns.db.remindPoint, "TOP", 700, 900 + h.h / 2) and at(reminderFrame(), 700, 900))
      -- and a rebuild puts them all in the same places
      ns.Rebuild(); flush()
      assert(at(ns.overlayHost, 500, 600) and at(ns.ccHost, 400, 300) and at(ns.trackHost, 600, 400) and at(holder("shield"), 300, 200) and at(reminderFrame(), 700, 900))
      clean()''',
    "E6: a drop near the center line snaps to it, unless snap is off": r'''
      login(nil); ns.SetUnlocked(true); local h = handle("overlay")
      drag(h, 972, 500); assert(ns.db.point[4] == 960 and at(ns.overlayHost, 960, 500) and at(h, 960, 500))
      drag(h, 973, 500); assert(ns.db.point[4] == 973)
      drag(h, 948, 480); assert(ns.db.point[4] == 960 and ns.db.point[5] == 480)
      drag(h, 965, 480); assert(at(h, 960, 480) and at(ns.overlayHost, 960, 480))
      click(button("Snap: on")); drag(h, 965, 480); assert(ns.db.point[4] == 965 and button("Snap: off"))
      click(button("Snap: off")); grab(h); drop(h); assert(ns.db.point[4] == 965); clean()''',
    "E5: combat ends a drag, keeps the position and takes the sample art away": r'''
      for _, key in ipairs({ "overlay", "icon shield" }) do
        login({ trackFree_shield = true }); ns.SetUnlocked(true); prints = {}
        assert(ns.overlayHost.preview:IsShown() and ns.ccHost.preview[1]:IsShown() and reminderFrame().text.txt:find("drag me"))
        local h, real = handle(key), key == "overlay" and ns.overlayHost or holder("shield")
        grab(h); carry(h, 965, 300); h:SetPoint("CENTER", UIParent, "BOTTOMLEFT", 966, 301); fight(true)
        assert(not ns.unlocked and not h:IsVisible() and not keys():IsVisible() and said("combat started"))
        assert(point(key == "overlay" and ns.db.point or ns.db.trackPoints.shield, "CENTER", 966, 301) and at(real, 966, 301))
        assert(not ns.overlayHost.preview:IsShown() and not ns.ccHost.preview[1]:IsShown())
        assert(not reminderFrame():IsShown() or not reminderFrame().text.txt:find("drag me"))
        local p = copy(ns.db); drop(h); flush(); assert(same(p, ns.db))
        ns.SetUnlocked(true); assert(not ns.unlocked); fight(false); assert(not ns.unlocked); clean()
      end''',
    "E5: already locked down, the real frame is placed after the fight": r'''
      login(nil); ns.SetUnlocked(true); local h, old = handle("overlay"), ns.overlayHost
      grab(h); carry(h, 500, 600); h:SetPoint("CENTER", UIParent, "BOTTOMLEFT", 510, 610); combat = true
      tick(); assert(not ns.unlocked and point(ns.db.point, "CENTER", 510, 610) and at(old, 500, 600))
      fight(false); assert(at(old, 510, 610)); clean()''',
    "E5: combat while an arrow key is held lets go of the keyboard": r'''
      login(nil); ns.SetUnlocked(true); local h = handle("overlay"); h.scripts.OnMouseDown(h)
      assert(down("LEFT") and ns.db.point[4] == 959); tick(0.1); assert(ns.db.point[4] == 959)
      tick(0.4); tick(0.05); assert(ns.db.point[4] == 957)
      fight(true); tick(1); assert(ns.db.point[4] == 957 and at(ns.overlayHost, 957, 700) and not keys():IsVisible())
      keys().scripts.OnKeyDown(keys(), "LEFT"); keys().scripts.OnKeyUp(keys(), "LEFT"); assert(ns.db.point[4] == 957)
      fight(false); ns.SetUnlocked(true); tick(1); assert(ns.db.point[4] == 957); clean()''',
    "only the arrow keys and Esc are taken": r'''
      login(nil); ns.SetUnlocked(true); local h = handle("tracker"); h.scripts.OnMouseDown(h); local x, y = h.x, h.y
      assert(not down("W") and down("UP") and not up("W") and up("UP"))
      assert(down("RIGHT") and up("RIGHT") and not up("LEFT"))
      assert(h.x == x + 1 and h.y == y + 1 and point(ns.db.trackPoint, "TOPLEFT", x + 1 - h.w / 2, y + 1 + h.h / 2))
      -- released while the game was in the background
      down("DOWN"); keysDown.DOWN = nil; tick(1); tick(1); assert(h.y == y)
      assert(down("ESCAPE") and not ns.unlocked); clean()''',
    "arrow keys stop at the edge of the screen": r'''
      login(nil); ns.SetUnlocked(true); local h = handle("overlay"); drag(h, 129, 600)
      for _ = 1, 3 do down("LEFT"); up("LEFT") end; assert(ns.db.point[4] == 128)
      h = handle("clearcasting"); drag(h, -20, 300); assert(ns.db.ccPoint[4] == -20)
      down("LEFT"); up("LEFT"); assert(ns.db.ccPoint[4] == -20); down("RIGHT"); up("RIGHT"); assert(ns.db.ccPoint[4] == -19); clean()''',
    "Center and Reset position work on the selected frame": r'''
      login({ trackFree_shield = true }); ns.SetUnlocked(true)
      local free, bar = copy(ns.db.trackPoints.shield), { ns.trackHost:GetCenter() }
      for _, key in ipairs({ "overlay", "clearcasting", "tracker", "icon shield", "reminders" }) do
        local h = handle(key); local x, y = h.x, h.y
        drag(h, 400, 350); click(button("Center")); assert(h.x == 960 and h.y == 350, key)
        click(button("Reset position")); assert(near(h.x, x) and near(h.y, y), key)
      end
      for _, k in ipairs({ "point", "ccPoint", "trackPoint", "remindPoint" }) do
        assert(same(ns.db[k], ns.DEFAULTS[k]) and ns.db[k] ~= ns.DEFAULTS[k], k)
      end
      assert(same(ns.db.trackPoints.shield, free) and at(ns.trackHost, bar[1], bar[2])); clean()''',
    "a feature that is off has no handle": r'''
      login({ overlay = false, cc = false, reminders = false, trackLayout = "separate", trackFlurry = false }); ns.SetUnlocked(true)
      assert(not (handle("overlay") or handle("clearcasting") or handle("reminders") or handle("tracker") or handle("icon flurry")))
      assert(handle("icon shield") and not reminderFrame().text.txt)
      ns.ChangeSetting("reminders", true); assert(handle("reminders")); ns.ChangeSetting("reminders", false); assert(not handle("reminders"))
      ns.ChangeSetting("tracker", false); flush(); assert(not handle("icon shield") and not button("Center").enabled and button("Done"))
      assert(not down("LEFT"))
      ns.ChangeSetting("cc", true); flush(); assert(handle("clearcasting") and button("Center").enabled and ns.ccHost.preview[1]:IsShown()); clean()''',
    "a rebuild refreshes every handle but the one being dragged": r'''
      login(nil); ns.SetUnlocked(true); local h, old = handle("overlay"), ns.overlayHost
      grab(h); carry(h, 500, 600); ns.ChangeSetting("iconSize", 64); ns.ChangeSetting("ccScale", 2); flush()
      assert(ns.overlayHost ~= old and ns.overlayHost.preview:IsShown() and at(h, 500, 600))
      assert(handle("tracker").h == 64 and handle("clearcasting").w == 800)
      tick(); assert(at(ns.overlayHost, 500, 600)); drop(h); assert(point(ns.db.point, "CENTER", 500, 600)); clean()''',
    "a frame that changes size during a drag is dropped with its new size": r'''
      login(nil); ns.SetUnlocked(true); local h = handle("tracker")
      local function grow(size) ns.ChangeSetting("iconSize", size); flush() end
      -- starts centered: the snap ends at the same center, but needs a new corner
      local w = h.w; assert(h.x == 960)
      grab(h); carry(h, 966, h.y); grow(64); assert(h.w == w); drop(h)
      assert(h.w == 6 * 68 - 4 and h.h == 64 and h.x == 960 and at(ns.trackHost, 960, h.y))
      assert(point(ns.db.trackPoint, "TOPLEFT", 960 - h.w / 2, h.y + 32))
      ns.Rebuild(); flush(); assert(at(ns.trackHost, 960, h.y))
      -- fewer icons, then Center
      grab(h); carry(h, 600, 400); ns.ChangeSetting("trackFlurry", false); flush(); drop(h)
      assert(h.w == 5 * 68 - 4 and at(h, 600, 400) and at(ns.trackHost, 600, 400))
      click(button("Center")); assert(at(ns.trackHost, 960, 400))
      -- the limits use the new size too
      grow(24); drag(h, h.w / 2, 400); grab(h); carry(h, h.w / 2 + 2, 400); grow(64); drop(h)
      assert(ns.db.trackPoint[4] == 0 and at(ns.trackHost, h.w / 2, 400))
      -- not moved: the saved corner stays and the handle fits the new bar
      local saved = copy(ns.db.trackPoint); grab(h); grow(40); drop(h)
      assert(same(saved, ns.db.trackPoint) and h.h == 40 and at(h, ns.trackHost:GetCenter())); clean()''',
    "move mode that can't start says so and brings the window back": r'''
      login(nil); open(); prints = {}; local refresh = ns.RefreshMovers
      ns.RefreshMovers = function() error("boom") end; click(W.move)
      assert(not ns.unlocked and W:IsShown() and not keys():IsVisible() and not ns.overlayHost.preview:IsShown())
      assert(said("move mode could not start") and not said("frames locked"))
      W:Hide(); ns.SetUnlocked(true); assert(not ns.unlocked and not W:IsShown()) -- it was closed before
      ns.RefreshMovers = refresh; ns.SetUnlocked(true); assert(ns.unlocked and handle("overlay"))''',
    "move mode that can't be built says so and can be tried again": r'''
      login(nil); open(); local box = ns.UI.Box; prints = {}
      ns.UI.Box = function() error("boom") end; click(W.move); ns.UI.Box = box
      assert(not ns.unlocked and W:IsShown() and said("move mode could not start"))
      click(W.move); assert(ns.unlocked and not W:IsShown() and button("Done"))''',
    "small handles lie above large ones": r'''
      login(nil); ns.SetUnlocked(true)
      assert(handle("clearcasting").level < handle("overlay").level and handle("overlay").level < handle("tracker").level); clean()''',
    "the window comes back after Done and Esc only": r'''
      login(nil)
      for _, way in ipairs({ function() click(button("Done")) end, function() down("ESCAPE") end }) do
        open(); click(W.move); assert(not W:IsShown()); way(); assert(W:IsShown() and not ns.unlocked)
      end
      for _, way in ipairs({ function() SlashCmdList.STORMWATCH("lock") end, function() minimapObj.OnClick(nil, "RightButton") end,
        function() fight(true); fight(false) end }) do
        open(); SlashCmdList.STORMWATCH("unlock"); assert(ns.unlocked and not W:IsShown()); way(); assert(not W:IsShown() and not ns.unlocked)
      end
      minimapObj.OnClick(nil, "RightButton"); assert(ns.unlocked); click(button("Done")); assert(not W:IsShown()); clean()''',
    "a test and move mode at once: the last one to end brings the window back": r'''
      login(nil); open(); click(W.test); ns.SetUnlocked(true); flush()
      assert(not W:IsShown() and ns.overlayHost.preview:IsShown()); click(button("Done")); assert(W:IsShown())
      click(W.move); ns.Preview(5); click(button("Done")); assert(not W:IsShown() and ns.overlayHost.preview:IsShown())
      flush(); assert(W:IsShown() and not ns.overlayHost.preview:IsShown()); clean()''',
    "a reset ends move mode and drops the drag": r'''
      login(nil); ns.SetUnlocked(true); local h = handle("overlay"); grab(h); carry(h, 500, 600)
      SlashCmdList.STORMWATCH("reset"); flush()
      assert(not ns.unlocked and same(ns.db.point, ns.DEFAULTS.point) and at(ns.overlayHost, 960, 700)); clean()''',
    "one frame that fails does not take the others along": r'''
      login(nil); ns.overlayHost.GetCenter = function() error("boom") end; ns.SetUnlocked(true)
      assert(errors == 1 and said("Maelstrom overlay") and not handle("overlay") and handle("tracker"))
      click(button("Done")); assert(not ns.unlocked)''',
}

sys.exit(1 if run(TESTS, lambda: addon(HELP)) else 0)
