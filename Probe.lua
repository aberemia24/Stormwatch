-- Diagnostics for things we can't see from the source (how this client
-- behaves). Off by default: "/swatch probe on" starts collecting (saved, so
-- it survives /reload), "/swatch probe off" stops and deletes the data.
-- "/swatch probe" alone takes a snapshot of buffs and spell detection.
-- Everything lands in StormwatchDB.probe, written on /reload or logout.
local _, ns = ...

local session = { counters = {}, notes = {} }
local collecting = false

local function Count(key)
	session.counters[key] = (session.counters[key] or 0) + 1
end

local function Note(key, value)
	session.notes[key] = value
end

local function Secrecy(v)
	if v == nil then
		return "nil"
	end
	if ns.Secret(v) then
		return "SECRET"
	end
	return tostring(v)
end

-- Spells whose detection we want to see: talents and buffs
local CHECK = {
	408498, -- Maelstrom Weapon (talent)
	408505, -- Maelstrom Weapon (buff)
	408501, -- Maelstrom Ready!
	16256, -- Flurry (talent, rank 1)
	16257, -- Flurry (buff, rank 1)
	1223031, -- Improved Stormstrike (talent)
	1238931, -- Improved Stormstrike (buff)
	1223030, -- Shamanistic Focus
	17364, -- Stormstrike
	425336, -- Rage of the Farseer
	16166, -- Lightning Mastery
	16188, -- Nature's Swiftness
	408521, -- Riptide
	408510, -- Water Shield
	974, -- Earth Shield
	408514, -- Earth Shield (Season of Discovery ID)
}

local function SpellChecks()
	local out = {}
	for _, id in ipairs(CHECK) do
		local name = C_Spell and ns.Get(C_Spell.GetSpellName, id)
		local info = name and ns.Get(C_Spell.GetSpellInfo, name)
		local r = {
			id = id,
			name = name,
			byName = type(info) == "table" and info.spellID or false,
		}
		if C_SpellBook and C_SpellBook.IsSpellKnown then
			r.isSpellKnown = Secrecy(ns.Get(C_SpellBook.IsSpellKnown, id))
		end
		if C_SpellBook and C_SpellBook.IsSpellInSpellBook then
			r.inSpellBook = Secrecy(ns.Get(C_SpellBook.IsSpellInSpellBook, id))
		end
		out[#out + 1] = r
	end
	return out
end

local function Buffs()
	local out = {}
	for i = 1, 40 do
		local a = ns.Get(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
		if type(a) ~= "table" then
			break
		end
		out[#out + 1] = {
			name = Secrecy(a.name),
			id = Secrecy(a.spellId),
			stacks = Secrecy(a.applications),
			duration = Secrecy(a.duration),
		}
	end
	return out
end

-- Every player buff seen out of combat (readable then), with its spell ID
local seenBuffs = {}
local function RecordBuffs()
	if InCombatLockdown() then
		return
	end
	for _, b in ipairs(Buffs()) do
		if b.id ~= "SECRET" and b.id ~= "nil" and not seenBuffs[b.id] then
			seenBuffs[b.id] = b.name .. " (dur " .. b.duration .. ")"
		end
	end
end

-- Stormstrike cooldown flags, sampled in combat (are they readable?)
local samples = {}
local function SampleCooldown()
	if not InCombatLockdown() or #samples >= 30 or not (C_Spell and C_Spell.GetSpellCooldown) then
		return
	end
	local ok, cd = pcall(C_Spell.GetSpellCooldown, 17364)
	if not ok then
		samples[#samples + 1] = { error = tostring(cd) }
	elseif cd == nil then
		samples[#samples + 1] = { result = "nil" }
	elseif ns.Secret(cd) then
		samples[#samples + 1] = { result = "SECRET table" }
	else
		samples[#samples + 1] = {
			isActive = Secrecy(cd.isActive),
			isOnGCD = Secrecy(cd.isOnGCD),
			startTime = Secrecy(cd.startTime),
			duration = Secrecy(cd.duration),
		}
	end
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		Count("combats")
	elseif event == "SPELL_UPDATE_COOLDOWN" then
		SampleCooldown()
	else -- PLAYER_REGEN_ENABLED, UNIT_AURA
		pcall(RecordBuffs)
	end
end)

local function Start()
	if collecting then
		return
	end
	collecting = true
	session.started = date("%Y-%m-%d %H:%M:%S")
	ns.Count, ns.ProbeNote = Count, Note
	ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
	ev:RegisterEvent("PLAYER_REGEN_DISABLED")
	ev:RegisterEvent("PLAYER_REGEN_ENABLED")
	ev:RegisterUnitEvent("UNIT_AURA", "player")
end

local function Stop()
	collecting = false
	ns.Count, ns.ProbeNote = function() end, function() end
	ev:UnregisterAllEvents()
	session = { counters = {}, notes = {} }
	wipe(samples)
	wipe(seenBuffs)
end

ns.StopProbe = Stop

function ns.RunProbe(arg)
	if arg == "on" then
		ns.db.probeOn = true
		Start()
		ns.Print("probe on: collecting until /swatch probe off. Some counters start only after a /reload.")
		return
	elseif arg == "off" then
		ns.db.probeOn = nil
		ns.db.probe = nil
		Stop()
		ns.Print("probe off, its data deleted.")
		return
	end
	ns.db.probe = ns.db.probe or {}
	ns.db.probe.snapshot = {
		taken = date("%Y-%m-%d %H:%M:%S"),
		inCombat = InCombatLockdown(),
		spells = SpellChecks(),
		buffs = Buffs(),
	}
	ns.Print("probe saved. /reload to write it to disk.")
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGOUT")
boot:SetScript("OnEvent", function(self, event)
	if event == "ADDON_LOADED" then
		-- early, so counters from the first build of the frames are kept
		if ns.db and ns.db.probeOn then
			Start()
		end
		if ns.db then
			self:UnregisterEvent("ADDON_LOADED")
		end
		return
	end
	-- PLAYER_LOGOUT (also /reload): session data into the saved table
	if collecting and ns.db then
		ns.db.probe = ns.db.probe or {}
		session.ssCooldownSamples = samples
		session.seenBuffs = seenBuffs
		ns.db.probe.session = session
	end
end)
