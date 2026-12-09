"""Settings as text: export, import and undo (E1-E4, E10) against stubbed WoW frames.

Run from anywhere: python tests/test_share.py
C_EncodingUtil is a stand-in: Base64 as the game's, and a plain tagged format
instead of CBOR, so the round trip and the failures can be checked here.
"""
import sys

from addon import addon

ENCODER = r'''
local ABC = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local INDEX = {}
for i = 1, 64 do INDEX[ABC:sub(i, i)] = i - 1 end
local function enc64(s)
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local q = { math.floor(n / 262144) % 64, math.floor(n / 4096) % 64, math.floor(n / 64) % 64, n % 64 }
    out[#out + 1] = ABC:sub(q[1] + 1, q[1] + 1) .. ABC:sub(q[2] + 1, q[2] + 1)
      .. (b and ABC:sub(q[3] + 1, q[3] + 1) or "=") .. (c and ABC:sub(q[4] + 1, q[4] + 1) or "=")
  end
  return table.concat(out)
end
-- like the game's: nothing back for text that is not Base64
local function dec64(s)
  if #s % 4 ~= 0 or s:find("[^%w+/=]") then return end
  local out = {}
  for i = 1, #s, 4 do
    local c = { s:byte(i, i + 3) }
    local v = {}
    for j = 1, 4 do v[j] = INDEX[string.char(c[j])] end
    if not (v[1] and v[2]) then return end
    local n = v[1] * 262144 + v[2] * 4096 + (v[3] or 0) * 64 + (v[4] or 0)
    out[#out + 1] = string.char(math.floor(n / 65536) % 256)
    if v[3] then out[#out + 1] = string.char(math.floor(n / 256) % 256) end
    if v[4] then out[#out + 1] = string.char(n % 256) end
  end
  return table.concat(out)
end
local function ser(v, out)
  local t = type(v)
  if t == "boolean" then out[#out + 1] = v and "T" or "F"
  elseif t == "number" then
    local s = v ~= v and "nan" or v == math.huge and "inf" or v == -math.huge and "-inf" or ("%.17g"):format(v)
    out[#out + 1] = "n" .. #s .. ":" .. s
  elseif t == "string" then out[#out + 1] = "s" .. #v .. ":" .. v
  elseif t == "table" then
    local n = 0
    for _ in pairs(v) do n = n + 1 end
    out[#out + 1] = "t" .. n .. ":"
    for k, x in pairs(v) do ser(k, out); ser(x, out) end
  else error("cannot serialize " .. t) end
end
local function des(s, i)
  local tag, len, at = s:match("^([nst])(%d+):()", i)
  if not tag then
    local c = s:sub(i, i)
    if c == "T" then return true, i + 1 elseif c == "F" then return false, i + 1 end
    error("bad CBOR")
  end
  len = tonumber(len)
  if tag == "s" or tag == "n" then
    if at + len - 1 > #s then error("bad CBOR") end
    local body = s:sub(at, at + len - 1)
    if tag == "s" then return body, at + len end
    local n = body == "nan" and 0 / 0 or body == "inf" and math.huge or body == "-inf" and -math.huge or tonumber(body)
    if n == nil then error("bad CBOR") end
    return n, at + len
  end
  local t = {}
  i = at
  for _ = 1, len do
    local k, x
    k, i = des(s, i); x, i = des(s, i)
    t[k] = x
  end
  return t, i
end
C_EncodingUtil = {
  EncodeBase64 = function(s) return enc64(s) end,
  DecodeBase64 = function(s) return dec64(s) end,
  SerializeCBOR = function(v) local out = {}; ser(v, out); return table.concat(out) end,
  DeserializeCBOR = function(s) local v, i = des(s, 1); if i ~= #s + 1 then error("bad CBOR") end; return v end,
}
-- the text for a payload, as another player's export would be
function text(payload) return "SW1:" .. C_EncodingUtil.EncodeBase64(C_EncodingUtil.SerializeCBOR(payload)) end
function exported() local t = assert(ns.ExportSettings()); return t end
function decoded(t) return C_EncodingUtil.DeserializeCBOR(C_EncodingUtil.DecodeBase64(t:sub(5))) end
function dump(v)
  if type(v) == "table" then
    local p = {}
    for k, x in pairs(v) do p[#p + 1] = "[" .. dump(k) .. "]=" .. dump(x) end
    return "{" .. table.concat(p, ",") .. "}"
  end
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end
-- every setting changed: rows through value(), positions by hand (two at a screen edge)
function changeAll()
  for _, p in ipairs(ns.PAGES) do for _, key in ipairs(p.rows) do
    if type(key) == "string" then
      local v = value(key, 1)
      if same(v, ns.db[key]) then v = value(key, 2) end
      ns.ChangeSetting(key, v)
    end
  end end
  local db = ns.db
  db.point = { "CENTER", "UIParent", "BOTTOMLEFT", 700.5, 300 }
  db.ccPoint = { "CENTER", "UIParent", "CENTER", -40, 25 }
  db.trackPoint = { "TOPLEFT", "UIParent", "BOTTOMLEFT", 0, 1080 } -- flush with the top left corner
  db.trackPoints = { shield = { "CENTER", "UIParent", "BOTTOMLEFT", 1920, 0 }, flurry = { "CENTER", "UIParent", "BOTTOMLEFT", 10, 20 } }
  db.remindPoint = { "TOP", "UIParent", "BOTTOMLEFT", 960, 900 }
  db.shieldPoint = { "CENTER", "UIParent", "BOTTOMLEFT", 500, 500 }
  db.width, db.height, db.trackBarLayout = 300, 150, "vertical"
  flush()
end
function settings()
  local t = {}
  for k in pairs(ns.DEFAULTS) do t[k] = copy(ns.db[k]) end
  return t
end
function share() return W.share end
function typeText(t)
  local e = share().edit
  assert(e:IsVisible() and e:HasFocus() and e.enabled)
  e:SetText(t)
  e.scripts.OnTextChanged(e, true)
end
function paste(t) share().edit:SetText(t) end
function overlayAt(x, y)
  local host = assert(ns.overlayHost)
  local cx, cy = host:GetCenter()
  local s = host:GetScale()
  assert(math.abs(cx * s - x) < 0.01 and math.abs(cy * s - y) < 0.01)
end
'''

SINGLE = {
    "E1: export then import gives the same settings and positions": r'''
      login({}); changeAll(); local want = settings()
      for k, v in pairs(want) do assert(not same(v, ns.DEFAULTS[k]), k) end
      open(); click(go("general").buttons.Export)
      local t = share().edit.txt
      assert(share():IsShown() and t:find("^SW1:") and #t < 16000 and share().hint.txt:find("Ctrl+C", 1, true))
      assert(not share().import:IsShown() and not share().undo:IsShown())
      typeText("changed"); assert(share().edit.txt == t)
      local data = decoded(t)
      assert(data.w == 1920 and data.h == 1080)
      for k in pairs(ns.PRIVATE) do assert(data.s[k] == nil, k) end
      click(share().close); ns.ResetSettings(); flush()
      assert(not same(settings(), want))
      click(go("general").buttons.Import); assert(share().edit.txt == "" and share().import:IsShown())
      paste(t); click(share().import); flush()
      assert(share().message.txt == "Settings imported.", share().message.txt)
      assert(share().edit.txt == "")
      for k, v in pairs(want) do assert(same(ns.db[k], v), k .. " " .. dump(ns.db[k])) end
      assert(ns.trackHost == nil and ns.overlayHost == nil) -- both switched off in the text
      clean()''',
    "E1: a position outside the screen is kept on a same-size round trip": r'''
      local p = { "CENTER", "UIParent", "LEFT", -12, 30 }
      login({ ccPoint = p }); local t = exported()
      assert(ns.ImportSettings(t)); flush()
      assert(same(ns.db.ccPoint, p))
      local x, y = ns.ccHost:GetCenter()
      assert(x == -12 and y == 570); clean()''',
    "E1: whitespace and line breaks in the pasted text are ignored": r'''
      login({}); ns.ChangeSetting("glow", false); local t = exported(); ns.ResetSettings()
      local broken = "  " .. t:sub(1, 30) .. "\n" .. t:sub(31, 60) .. " \r\n\t" .. t:sub(61) .. "\n"
      assert(ns.ImportSettings(broken) and ns.db.glow == false); clean()''',
    "E2: a bad text changes nothing and keeps the pasted text": r'''
      login({ glow = false }); local good = exported(); local body = good:sub(5)
      local undo = { glow = true }
      ns.db.importUndo = undo; ns.db.setupPending = true
      local before = copy(ns.db)
      open(); click(go("general").buttons.Import)
      local bad = {
        [""] = "Paste the settings text first.",
        ["  \n "] = "Paste the settings text first.",
        [good:sub(1, #good - 6)] = "cut off",
        [good:sub(1, #good - 4)] = "cut off",
        ["SW1:" .. ("A"):rep(20000)] = "too long",
        [good .. (" "):rep(40000)] = "too long",
        [text({ v = 1, s = {} })] = "no usable settings",
        [text({ v = 1, s = { madeUp = true, glow = "yes", trackPoints = { totem = false } } })] = "no usable settings",
        ["hello there"] = "not Stormwatch",
        ["!WA:2!abcdef"] = "not Stormwatch",
        ["SW0:" .. body] = "not Stormwatch",
        ["SW2:" .. body] = "newer Stormwatch",
        ["SW1:" .. C_EncodingUtil.EncodeBase64("garbage!")] = "cut off",
        ["SW1:" .. body:sub(1, 20) .. "*" .. body:sub(22)] = "cut off",
        [text({ v = 2, s = { glow = true } })] = "newer Stormwatch",
        [text({ v = 1, s = "glow" })] = "not Stormwatch",
        [text({ s = { glow = true } })] = "not Stormwatch",
        [text("just a string")] = "cut off",
      }
      for t, msg in pairs(bad) do
        paste(t); click(share().import)
        assert(share().message.txt:find(msg, 1, true), msg .. " / " .. share().message.txt)
        assert(share().edit.txt == t and share():IsShown())
        assert(same(ns.db, before) and ns.db.importUndo == undo, msg)
      end
      flush(); clean()''',
    "E2: a decoder that returns nothing or raises is a bad text, not an error": r'''
      login({}); local t = exported(); local before = copy(ns.db)
      C_EncodingUtil.DecodeBase64 = function() end
      local ok, msg = ns.ImportSettings(t); assert(not ok and msg:find("cut off"))
      C_EncodingUtil.DecodeBase64 = function() error("decode failed") end
      ok, msg = ns.ImportSettings(t); assert(not ok and msg:find("cut off"))
      assert(same(ns.db, before) and errors == 0 and ns.lastError == nil)''',
    "an empty position map can clear detached icons": r'''
      local detached = { shield = { "CENTER", "UIParent", "BOTTOMLEFT", 100, 100 } }
      login({ trackPoints = detached })
      assert(ns.ImportSettings(text({ v = 1, s = { trackPoints = {} } })))
      assert(next(ns.db.trackPoints) == nil and same(ns.db.importUndo.trackPoints, detached))
      assert(ns.UndoImport() and same(ns.db.trackPoints, detached)); clean()''',
    "E3: odd values are skipped or clamped, and the message counts them": r'''
      login({}); local nan, inf = 0 / 0, math.huge
      local t = text({ v = 1, w = 1920, h = 1080, s = {
        glow = false,                       -- good
        scale = 9,                          -- clamped to 2, not skipped
        alpha = nan,                        -- skipped
        ccScale = inf,                      -- skipped
        iconSize = "big",                   -- skipped
        pulse = 1,                          -- skipped
        glowStyle = "sparkles",             -- skipped
        remindColor = "ff00zz00",           -- skipped
        remindFont = "lsm:NotHere",         -- a shared font missing here: kept
        point = { "MIDDLE", "UIParent", "CENTER", 0, 0 }, -- skipped
        ccPoint = { "TOP", "Minimap", "TOP", 3, -inf },   -- skipped
        remindPoint = { "TOP", "Minimap", "BOTTOMLEFT", 900, 800 }, -- kept, on UIParent
        -- 2 skipped; the relative frame is always UIParent
        trackPoints = { shield = { "CENTER", "x", "BOTTOMLEFT", 100, 100 }, flameShock = { "CENTER", "UIParent", "NOWHERE", 1, 1 }, totem = { "CENTER", "UIParent", "CENTER", 0, 0 } },
        madeUp = true,                      -- skipped
        [5] = true,                         -- skipped
        minimap = { hide = true },          -- private: skipped
        setupPending = true,                -- private: skipped
        learnedIds = { [1] = true },        -- private: skipped
      } })
      local minimap = ns.db.minimap
      open(); click(go("general").buttons.Import)
      paste(t); click(share().import); flush()
      local msg = share().message.txt
      assert(msg == "Settings imported. 15 values were skipped.", msg)
      local db = ns.db
      assert(db.glow == false and db.scale == 2 and db.alpha == ns.DEFAULTS.alpha and db.ccScale == 1 and db.iconSize == 36)
      assert(db.pulse == true and db.glowStyle == "proc" and db.remindColor == ns.DEFAULTS.remindColor and db.remindFont == "lsm:NotHere")
      assert(same(db.point, ns.DEFAULTS.point) and same(db.ccPoint, ns.DEFAULTS.ccPoint))
      assert(same(db.remindPoint, { "TOP", "UIParent", "BOTTOMLEFT", 900, 800 }))
      assert(same(db.trackPoints, { shield = { "CENTER", "UIParent", "BOTTOMLEFT", 100, 100 } }))
      assert(db.madeUp == nil and db[5] == nil and db.minimap == minimap and db.setupPending == nil and db.learnedIds == nil)
      paste(text({ v = 1, s = { glow = true, madeUp = 1 } })); click(share().import)
      assert(share().message.txt == "Settings imported. 1 value was skipped."); clean()''',
    "E3: Show from keeps the overlay on whole stack stages": r'''
      login({})
      assert(ns.ImportSettings(text({ v = 1, s = { showFrom = 2.5 } }))); flush()
      local container = ns.overlayHost.kids[#ns.overlayHost.kids]
      assert(ns.db.showFrom == 3 and ns.overlayBuilt)
      assert(container.kind == "AuraContainer")
      assert(container.slots.stage2 == nil and container.slots.stage3 and container.slots.stage4)
      clean()''',
    "E3: a missing shared font is kept and its label shows literal text": r'''
      login({})
      local name = "lsm:Missing |cffffffffFont|r"
      assert(ns.ImportSettings(text({ v = 1, s = { remindFont = name } })))
      open(); local list = go("reminders")
      local label
      for _, child in ipairs(list.controls.remindFont.kids) do
        if child.txt then label = child end
      end
      assert(ns.db.remindFont == name and label.txt == "Missing ||cffffffffFont||r"); clean()''',
    "E10: from a 16:9 to a 21:9 screen centered frames stay centered": r'''
      login({}); local db = ns.db
      db.point = { "CENTER", "UIParent", "BOTTOMLEFT", 960, 700 }
      db.trackPoint = { "TOPLEFT", "UIParent", "BOTTOMLEFT", 842, 618 }
      db.ccPoint = { "CENTER", "UIParent", "CENTER", 0, 0 }
      db.remindPoint = { "TOP", "UIParent", "BOTTOMLEFT", 1900, 800 }
      db.shieldPoint = { "CENTER", "UIParent", "TOPRIGHT", -100, -50 }
      db.trackPoints = { shield = { "CENTER", "UIParent", "BOTTOMLEFT", 1000, 20 } }
      local t = exported()
      UIParent:SetSize(2560, 1080); assert(ns.ImportSettings(t))
      flush(); overlayAt(1280, 700)
      assert(db.point[4] == 1280 and db.point[5] == 700 and db.trackPoint[4] == 1162)
      assert(db.ccPoint[4] == 0 and db.ccPoint[5] == 0 and db.remindPoint[4] == 2220)
      -- the same distance from the middle, so 320 further from the right edge
      assert(db.shieldPoint[4] == -420 and db.shieldPoint[5] == -50 and db.trackPoints.shield[4] == 1320)
      UIParent:SetSize(1280, 720); assert(ns.ImportSettings(t))
      flush(); overlayAt(640, 520)
      assert(db.point[4] == 640 and db.point[5] == 520 and db.trackPoint[4] == 522 and db.trackPoint[5] == 438)
      assert(db.remindPoint[4] == 1280 and db.remindPoint[5] == 620 and db.trackPoints.shield[5] == 0)
      assert(db.shieldPoint[4] == 0 and db.shieldPoint[5] == 0) -- off the smaller screen: kept in its corner
      flush(); clean()''',
    "E10: without the sender's size frames are only kept on screen": r'''
      login({})
      local t = text({ v = 1, s = {
        point = { "CENTER", "UIParent", "BOTTOMLEFT", 5000, -30 },
        ccPoint = { "CENTER", "UIParent", "CENTER", 100, 50 },
        remindPoint = { "TOP", "UIParent", "TOPRIGHT", 40, 10 },
      } })
      assert(ns.ImportSettings(t)); local db = ns.db
      assert(db.point[4] == 1920 and db.point[5] == 0 and db.ccPoint[4] == 100 and db.ccPoint[5] == 50)
      assert(db.remindPoint[4] == 0 and db.remindPoint[5] == 0)
      assert(ns.ImportSettings(text({ v = 1, w = "wide", h = -1, s = { ccPoint = { "CENTER", "UIParent", "CENTER", 100, 50 } } })))
      assert(db.ccPoint[4] == 100 and db.ccPoint[5] == 50); clean()''',
    "E4: undo asks, brings back the settings from before, then has nothing to undo": r'''
      login({ glow = false, scale = 1.027 }); open(); local list = go("general")
      local undo = list.buttons["Undo import"]
      assert(not undo.enabled and list.buttons.Import.enabled and list.buttons.Export.enabled)
      local t = text({ v = 1, s = { glow = true, scale = 1.5 } })
      assert(ns.ImportSettings(t)); assert(ns.db.glow and ns.db.scale == 1.5 and undo.enabled)
      assert(ns.ImportSettings(text({ v = 1, s = { glow = true, scale = 0.5 } })))
      assert(ns.db.importUndo.scale == 1.5) -- the next import replaces the undo copy
      click(undo); assert(W.ask:IsShown()); click(W.ask.no); assert(ns.db.scale == 0.5)
      click(undo); click(W.ask.yes); flush()
      assert(ns.db.scale == 1.5 and ns.db.importUndo == nil and not undo.enabled)
      assert(not ns.UndoImport()); clean()''',
    "E4: a second Import click can't replace the undo copy with the imported settings": r'''
      login({ glow = false, scale = 1.027 }); open(); click(go("general").buttons.Import)
      paste(text({ v = 1, s = { glow = true, scale = 1.5 } })); click(share().import)
      assert(ns.db.glow and share().edit.txt == "" and share().message.txt == "Settings imported.")
      click(share().import)
      assert(share().message.txt:find("Paste the settings text first.", 1, true) and ns.db.importUndo.glow == false)
      click(share().undo); click(W.ask.yes)
      assert(ns.db.glow == false and ns.db.scale == 1.027); clean()''',
    "the export text is selected again on focus and on a click": r'''
      login({}); open(); click(go("general").buttons.Export)
      local e = share().edit; local n = 0
      e.HighlightText = function() n = n + 1 end
      e.scripts.OnEditFocusGained(e); e.scripts.OnMouseUp(e, "LeftButton"); assert(n == 2)
      click(share().close); click(go("general").buttons.Import)
      e.scripts.OnEditFocusGained(e); e.scripts.OnMouseUp(e, "LeftButton"); assert(n == 2); clean()''',
    "E4: the import box offers Undo beside Import, and says it worked": r'''
      login({ glow = false }); open(); click(go("general").buttons.Import)
      assert(share().undo:IsShown() and not share().undo.enabled)
      paste(text({ v = 1, s = { glow = true } })); click(share().import)
      assert(ns.db.glow and share().undo.enabled)
      click(share().undo); click(W.ask.yes)
      assert(ns.db.glow == false and not share().undo.enabled and share().message.txt:find("are back", 1, true)); clean()''',
    "import and undo leave a pending setup pending": r'''
      login({ setupPending = true })
      assert(ns.ImportSettings(text({ v = 1, s = { glow = false, setupPending = false } })))
      assert(ns.db.setupPending == true and ns.UndoImport() and ns.db.setupPending == true); clean()''',
    "import and undo do not start a finished setup again": r'''
      login({})
      assert(ns.ImportSettings(text({ v = 1, s = { glow = false, setupPending = true } })))
      assert(ns.db.setupPending == nil and ns.UndoImport() and ns.db.setupPending == nil); clean()''',
    "reset clears the undo copy": r'''
      login({}); assert(ns.ImportSettings(text({ v = 1, s = { glow = false } })))
      ns.ResetSettings(); assert(ns.db.importUndo == nil and not ns.UndoImport()); clean()''',
    "import ends move mode first and keeps a dragged position in the undo copy": r'''
      login({}); ns.SetUnlocked(true); assert(ns.unlocked)
      local h
      for _, f in ipairs(frames) do if rawget(f, "mover") and f.mover.key == "overlay" and f:IsVisible() then h = f end end
      h.scripts.OnMouseDown(h, "LeftButton"); h.scripts.OnDragStart(h, "LeftButton")
      h:SetPoint("CENTER", UIParent, "BOTTOMLEFT", 700, 300) -- still held when the import comes
      assert(ns.ImportSettings(text({ v = 1, s = { glow = false } })))
      local p = ns.db.importUndo.point
      assert(not ns.unlocked and p[1] == "CENTER" and p[3] == "BOTTOMLEFT" and math.abs(p[4] - 700) < 0.01 and math.abs(p[5] - 300) < 0.01)
      assert(ns.db.importUndo.glow == true and ns.db.glow == false and same(ns.db.point, ns.DEFAULTS.point)); flush(); clean()''',
    "E10: a frame held by its edge keeps part of itself on the screen": r'''
      login({ trackLayout = "horizontal" })
      assert(ns.ImportSettings(text({ v = 1, s = {
        trackPoint = { "TOPLEFT", "UIParent", "BOTTOMLEFT", 5000, 500 },
        remindPoint = { "TOP", "UIParent", "BOTTOMLEFT", 900, -500 },
        shieldPoint = { "BOTTOMRIGHT", "UIParent", "BOTTOMLEFT", -300, 2000 },
      } })))
      local db = ns.db; flush()
      assert(db.trackPoint[4] == 1904 and db.trackPoint[5] == 500 and db.remindPoint[5] == 16)
      assert(db.shieldPoint[4] == 16 and db.shieldPoint[5] == 1064)
      assert(ns.trackHost:GetLeft() < 1920); clean()''',
    "combat: Import and Undo wait, Export does not": r'''
      login({}); assert(ns.ImportSettings(text({ v = 1, s = { glow = false } })))
      open(); local list = go("general")
      assert(not rawget(W, "share"))
      fight(true); click(list.buttons.Export)
      assert(share():IsVisible() and share().edit.txt:find("^SW1:") and share().edit:HasFocus())
      click(share().close); fight(false)
      click(list.buttons.Import)
      local draft = text({ v = 1, s = { glow = true } })
      typeText(draft)
      fight(true)
      assert(list.buttons.Export.enabled and not list.buttons.Import.enabled and not list.buttons["Undo import"].enabled)
      assert(not share().import.enabled and not share().undo.enabled)
      assert(share():IsVisible() and share().edit.txt == draft and not share().edit:HasFocus())
      share().edit:SetFocus(); assert(not share().edit:HasFocus())
      local before = copy(ns.db)
      local ok, msg = ns.ImportSettings(draft); assert(not ok and msg:find("Not in combat"))
      assert(not ns.UndoImport() and same(ns.db, before))
      fight(false)
      assert(list.buttons.Import.enabled and list.buttons["Undo import"].enabled and share().edit.txt == draft)
      share().edit:SetFocus(); assert(share().edit:HasFocus())
      fight(true); click(share().close)
      click(list.buttons.Export); assert(share().edit.txt:find("^SW1:"))
      assert(share().edit:HasFocus()); fight(false); clean()''',
    "no encoder in this client: Export and Import are off with a note": r'''
      C_EncodingUtil = nil; login({ importUndo = { glow = false } }); open(); local list = go("general")
      assert(not list.buttons.Export.enabled and not list.buttons.Import.enabled and list.buttons["Undo import"].enabled)
      local notes = 0
      local function count(f) if f.txt == "Not possible in this game client" then notes = notes + 1 end for _, k in ipairs(f.kids) do count(k) end end
      count(list)
      assert(notes == 2 and ns.ExportSettings() == nil and not ns.ImportSettings("SW1:AAAA"))
      fight(true); fight(false); assert(not list.buttons.Export.enabled)
      click(list.buttons["Undo import"]); click(W.ask.yes); assert(ns.db.glow == false); clean()''',
    "one missing encoder function is enough to turn sharing off": r'''
      C_EncodingUtil.DeserializeCBOR = nil; login({}); open(); local list = go("general")
      assert(not ns.CanShare() and not list.buttons.Import.enabled and not list.buttons.Export.enabled); clean()''',
    "a failing serializer gives a message, not an error": r'''
      login({}); C_EncodingUtil.SerializeCBOR = function() error("no") end
      open(); click(go("general").buttons.Export)
      assert(share().edit.txt == "" and share().message.txt:find("could not")); clean()''',
    "an oversized export shows an error instead of uncopiable settings": r'''
      local name = "lsm:" .. ("a"):rep(20000)
      login({ remindFont = name }); open(); click(go("general").buttons.Export)
      assert(share().edit.txt == "" and share().message.txt:find("too long"))
      assert(ns.db.remindFont == name); clean()''',
    "closing the window puts the box away": r'''
      login({}); open(); click(go("general").buttons.Export); W:Hide(); open()
      assert(not share():IsShown()); clean()''',
}

# Two sessions: the first one's saved settings are loaded into the second
RELOG = {
    "E4: undo works after a reload": (r'''
      login({ glow = false, scale = 1.027, setupPending = true, point = { "CENTER", "UIParent", "BOTTOMLEFT", 720, 410 } })
      overlayAt(720, 410)
      assert(ns.ImportSettings(text({ v = 1, s = { glow = true, point = { "CENTER", "UIParent", "BOTTOMLEFT", 1000, 660 } } })))''', r'''
      login(SAVED); assert(ns.db.glow == true and ns.db.importUndo); open()
      overlayAt(1000, 660)
      local undo = go("general").buttons["Undo import"]; assert(undo.enabled)
      click(undo); click(W.ask.yes); flush()
      overlayAt(720, 410)
      assert(ns.db.glow == false and ns.db.scale == 1.027 and ns.db.setupPending == true and not undo.enabled); clean()'''),
}


def main():
    failed = 0
    tests = [(t, (c,)) for t, c in SINGLE.items()] + list(RELOG.items())
    for title, codes in tests:
        try:
            lua = addon(ENCODER)
            lua.execute(codes[0])
            if len(codes) > 1:
                saved = lua.eval("dump(StormwatchDB)")
                lua = addon(ENCODER)
                lua.execute("SAVED = " + str(saved))
                lua.execute(codes[1])
            print("ok  ", title)
        except Exception as e:  # noqa: BLE001
            failed += 1
            print("FAIL", title, "-", e)
    return failed


sys.exit(1 if main() else 0)
