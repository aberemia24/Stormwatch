-- Settings as text, to share them: "SW1:" and the settings in CBOR, in Base64.
-- The text holds every saved setting except the private keys (Options.lua),
-- plus the size of the sender's screen, so frames can be put back at the same
-- distance from the middle of a screen of another size. Reading it never runs
-- code from it: the game's decoder gives plain values, and every value goes
-- through its setting's check before anything is written.
local _, ns = ...

local PREFIX = "SW1:"
local VERSION = 1
local MAX_TEXT = 16000 -- far above a typical export (about 2500 characters)
local MAX_PASTE = 2 * MAX_TEXT -- room for wrapping and extra whitespace

local FUNCTIONS = { "SerializeCBOR", "DeserializeCBOR", "EncodeBase64", "DecodeBase64" }

-- Can this client turn settings into text and back?
function ns.CanShare()
	local E = C_EncodingUtil
	if type(E) ~= "table" then
		return false
	end
	for _, name in ipairs(FUNCTIONS) do
		if type(E[name]) ~= "function" then
			return false
		end
	end
	return true
end

local function Finite(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- How far across (x) and up (y) the screen a relative point is
local FX = { LEFT = 0, TOPLEFT = 0, BOTTOMLEFT = 0, RIGHT = 1, TOPRIGHT = 1, BOTTOMRIGHT = 1 }
local FY = { BOTTOM = 0, BOTTOMLEFT = 0, BOTTOMRIGHT = 0, TOP = 1, TOPLEFT = 1, TOPRIGHT = 1 }

local EDGE = 16 -- what stays on the screen of a frame that hangs off its side

-- One offset on this screen: the same distance from the middle as on the
-- sender's (when its size is known), and never off the screen. fraction is
-- where the point sits on the screen, own where it sits on the frame: a frame
-- held by its left edge must keep that edge EDGE away from the right one.
local function Fit(offset, fraction, own, from, here)
	if from then
		offset = offset + (fraction - 0.5) * (from - here)
	end
	local low = own == 1 and math.min(EDGE, here / 2) or 0
	local high = own == 0 and math.max(here - EDGE, here / 2) or here
	local at = fraction * here + offset
	if at < low then
		return low - fraction * here
	elseif at > high then
		return high - fraction * here
	end
	return offset
end

local function FitPoint(p, fromW, fromH)
	local w, h = UIParent:GetSize()
	if fromW == w and fromH == h then
		return p -- same screen size: keep the saved position exactly
	end
	local x = Fit(p[4], FX[p[3]] or 0.5, FX[p[1]] or 0.5, fromW, w)
	local y = Fit(p[5], FY[p[3]] or 0.5, FY[p[1]] or 0.5, fromH, h)
	return { p[1], "UIParent", p[3], x, y }
end

local function ScreenSize(v)
	if Finite(v) and v > 0 then
		return v
	end
end

-- Every setting of the text through its check, into a new table.
-- Returns the table and how many values were left out.
local function CheckSettings(src, fromW, fromH)
	local out, skipped = {}, 0
	for key, v in pairs(src) do
		local s = type(key) == "string" and not ns.PRIVATE[key] and ns.DEFAULTS[key] ~= nil and ns.SETTINGS[key]
		local ok, good = false, nil
		if s then
			ok, good = pcall(s.check, v)
		end
		if not ok or good == nil then
			skipped = skipped + 1
		elseif s.kind == "point" then
			out[key] = FitPoint(good, fromW, fromH)
		elseif s.kind == "points" then
			for k in pairs(v) do
				if good[k] == nil then
					skipped = skipped + 1 -- not one of our icons, or a bad point
				else
					good[k] = FitPoint(good[k], fromW, fromH)
				end
			end
			-- An empty map clears detached icons. A map of bad points is skipped.
			if next(v) == nil or next(good) ~= nil then
				out[key] = good
			end
		elseif key == "showFrom" then
			out[key] = math.floor(good + 0.5) -- the overlay has one stage per whole stack
		else
			out[key] = good
		end
	end
	return out, skipped
end

-- The text for the settings as they are now, or nil and a message
function ns.ExportSettings()
	if not ns.CanShare() then
		return nil, "This game client can't turn settings into text."
	end
	local settings = {}
	for key in pairs(ns.DEFAULTS) do
		if not ns.PRIVATE[key] then
			settings[key] = ns.Copy(ns.db[key])
		end
	end
	local w, h = UIParent:GetSize()
	local data = { v = VERSION, w = ScreenSize(w), h = ScreenSize(h), s = settings }
	local cbor = ns.Get(C_EncodingUtil.SerializeCBOR, data)
	local text = type(cbor) == "string" and ns.Get(C_EncodingUtil.EncodeBase64, cbor)
	if type(text) ~= "string" or text == "" then
		return nil, "The settings could not be turned into text."
	end
	if #PREFIX + #text > MAX_TEXT then
		return nil, "These settings are too long to export."
	end
	return PREFIX .. text
end

local CUT = "This text is cut off or changed. Copy it again, all of it."
local NOT_OURS = "This is not Stormwatch settings text."
local TOO_LONG = "This text is too long to be Stormwatch settings."

-- Read a text into a new table of checked settings.
-- Returns the table and the number of skipped values, or nil and a message.
function ns.DecodeSettings(text)
	if not ns.CanShare() then
		return nil, "This game client can't read settings text."
	end
	if type(text) ~= "string" then
		return nil, "Paste the settings text first."
	end
	if #text > MAX_PASTE then
		return nil, TOO_LONG
	end
	text = text:gsub("%s+", "") -- chat and web pages add line breaks
	if text == "" then
		return nil, "Paste the settings text first."
	end
	if #text > MAX_TEXT then
		return nil, TOO_LONG
	end
	local version, body = text:match("^SW(%d+):(.*)$")
	version = tonumber(version)
	if not version then
		return nil, NOT_OURS
	end
	if version > VERSION then
		return nil, "These settings come from a newer Stormwatch. Update the addon first."
	end
	if version < VERSION or body == "" or #body % 4 ~= 0 or not body:find("^[%w+/]+=?=?$") then
		return nil, version < VERSION and NOT_OURS or CUT
	end
	local raw = ns.Get(C_EncodingUtil.DecodeBase64, body)
	local data = type(raw) == "string" and raw ~= "" and ns.Get(C_EncodingUtil.DeserializeCBOR, raw)
	if type(data) ~= "table" then
		return nil, CUT
	end
	if Finite(data.v) and data.v > VERSION then
		return nil, "These settings come from a newer Stormwatch. Update the addon first."
	end
	if data.v ~= VERSION or type(data.s) ~= "table" then
		return nil, NOT_OURS
	end
	local settings, skipped = CheckSettings(data.s, ScreenSize(data.w), ScreenSize(data.h))
	if next(settings) == nil then
		return nil, "This text has no usable settings."
	end
	return settings, skipped
end

-- Put the settings of a text in place. Out of combat only, like Reset.
-- Returns true or false and a message for the window.
function ns.ImportSettings(text)
	if InCombatLockdown() then
		return false, "Not in combat. Try again when the fight ends."
	end
	local t, skipped = ns.DecodeSettings(text)
	if not t then
		return false, skipped
	end
	ns.EndMove("replace") -- first: a frame being dragged saves its position now
	local undo = {}
	for key in pairs(ns.DEFAULTS) do
		undo[key] = ns.Copy(ns.db[key])
	end
	ns.db.importUndo = undo -- private: kept by ReplaceSettings and through /reload
	ns.ReplaceSettings(t)
	ns.Print("settings imported.")
	if skipped == 0 then
		return true, "Settings imported."
	end
	return true, ("Settings imported. %d %s skipped."):format(skipped, skipped == 1 and "value was" or "values were")
end

function ns.CanUndoImport()
	return type(ns.db.importUndo) == "table"
end

-- Back to the settings from just before the last import. Out of combat only.
function ns.UndoImport()
	if InCombatLockdown() then
		ns.Print("not in combat.")
		return false
	end
	local undo = ns.db.importUndo
	if type(undo) ~= "table" then
		return false
	end
	ns.db.importUndo = nil
	ns.ReplaceSettings(undo) -- as it was saved: values from older versions come back exactly
	ns.Print("import undone.")
	return true
end
