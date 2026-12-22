-- Diagnostics for things we can't see from the source (how this client
-- behaves). Off by default: "/swatch probe on" starts collecting (saved, so
-- it survives /reload), "/swatch probe off" stops and deletes the data.
-- "/swatch probe" alone takes a snapshot of buffs and spell detection.
-- Everything lands in StormwatchDB.probe, written on /reload or logout:
--   sessions[<Name Surname>]  the newest 5 sessions that recorded a fight
--   spec[<Name Surname>]      one entry per distinct talent tree reading
-- Shamans only: on any other class the probe does nothing, so an alt never
-- touches the shaman's data.
--
-- Cooldown records (one per SPELL_UPDATE_COOLDOWN, in or out of combat, and
-- one marked "enter"/"leave" at combat start/end) hold the flags of
-- Stormstrike and every known shock. A "run" (key "ss" or "shock") is a
-- cooldown from its first active read to the first ready read after it. The
-- record with that ready read ends the run: an event record when the event
-- read it, otherwise the probe's 0.1 s poll adds a record marked "poll".
-- Each record that ends runs lists them in runs = { { key, from (seq of the
-- record that saw it first), src0 ("event", "enter", "leave" or "poll"),
-- t0, gcd0 (isOnGCD at the first read), ev0 (that event's spellID), took
-- (seconds), carried } }. A run still active at combat exit or logout is
-- listed in the fight's incomplete, and its later end is marked carried.
-- When the data is read for a gate, runs without an end record, incomplete
-- or carried, are left out, never counted as a pass.
local _, ns = ...

local MAX_SESSIONS = 5 -- per character
local MAX_FIGHTS = 12 -- per session, the newest kept
local MAX_RECORDS = 25 -- per fight; "leave" and run ends of the fight's own runs go past it
local PRE_RECORDS = 3 -- out of combat, copied into the next fight
local SHOCKS = { 8042, 8050, 8056 } -- Earth, Flame, Frost Shock (one shared cooldown)

local function NewSession()
	return { counters = {}, notes = {}, fights = {} }
end

local session = NewSession()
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

-- "Name Surname", or nil when the name can't be read (then nothing is saved).
-- Forever has no realm names (GetRealmName() is ""): UnitName's second result
-- is the surname, and one player's characters can share the first name.
local function CharKey()
	local ok, name, surname = pcall(UnitName, "player")
	if not ok or ns.Secret(name) or ns.Secret(surname) or type(name) ~= "string" or name == "" then
		return nil
	end
	if type(surname) == "string" and surname ~= "" then
		return name .. " " .. surname
	end
	return name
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
	8042, -- Earth Shock
	8050, -- Flame Shock
	8056, -- Frost Shock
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

--------------------------------------------------
-- Talent trees
--------------------------------------------------

-- pcall with every result kept by position, nils included (ns.Get keeps
-- only the first, and # is not reliable over a table with nil holes)
local function Pack(ok, ...)
	local r = { ok = ok, n = select("#", ...), ... }
	if not ok then
		r.err = tostring(r[1])
	end
	return r
end

local function Call(fn, ...)
	if type(fn) ~= "function" then
		return { ok = false, n = 0, err = "missing" }
	end
	return Pack(pcall(fn, ...))
end

local function Spec(t)
	return C_SpecializationInfo and C_SpecializationInfo[t]
end

local function SpecSnapshot(event)
	local class = Call(UnitClass, "player")
	local classID = class.ok and not ns.Secret(class[3]) and class[3] or nil
	local spec = Call(Spec("GetSpecialization"))
	local snap = {
		at = event,
		class = class.ok and Secrecy(class[2]) or class.err,
		classID = class.ok and Secrecy(class[3]) or class.err,
		raw = spec.ok and Secrecy(spec[1]) or ("error: " .. spec.err),
		system = Secrecy(ns.Get(GetSpecializationSystem)),
		trees = {},
	}
	if type(classID) == "number" then
		snap.selection = Secrecy(ns.Get(Spec("IsSpecSelectionEnabled"), classID))
		snap.count = Secrecy(ns.Get(Spec("GetNumSpecializationsForClassID"), classID))
	end
	-- the count is only recorded: indices 1..4 (or more if it says so) are always read
	local count = math.max(tonumber(snap.count) or 0, 4)
	-- the tree with the most points: its index, "tie", 0 (no points) or "?"
	-- (a point count secret or missing)
	local best, top = -1, 0
	for i = 1, math.min(count, 6) do
		local r = Call(Spec("GetSpecializationInfo"), i)
		if r.ok then
			local id, points = r[1], r[7]
			snap.trees[#snap.trees + 1] =
				{ index = i, id = Secrecy(id), name = Secrecy(r[2]), points = Secrecy(points) }
			-- a slot past the class's trees (ID 0 or nil) has no say in the top tree
			local real = ns.Secret(id) or (type(id) == "number" and id > 0)
			if not real then
				snap.trees[#snap.trees].empty = true
			elseif ns.Secret(points) or type(points) ~= "number" then
				top = "?"
			elseif top ~= "?" and points > 0 then
				if points > best then
					best, top = points, i
				elseif points == best then
					top = "tie"
				end
			end
		else
			snap.trees[#snap.trees + 1] = { index = i, error = r.err }
		end
	end
	snap.top = tostring(top)
	return snap
end

-- One entry per distinct (raw result, top tree); a repeat updates it in place.
-- Written straight into the saved table: it needs no fight.
local function RecordSpec(event)
	local key = CharKey()
	if not (collecting and key and ns.db) then
		return
	end
	local snap = SpecSnapshot(event)
	local now = date("%Y-%m-%d %H:%M:%S")
	ns.db.probe = ns.db.probe or {}
	ns.db.probe.spec = ns.db.probe.spec or {}
	local list = ns.db.probe.spec[key] or {}
	ns.db.probe.spec[key] = list
	for _, e in ipairs(list) do
		if e.raw == snap.raw and e.top == snap.top then
			e.trees, e.seen, e.last, e.at = snap.trees, (e.seen or 1) + 1, now, event
			return
		end
	end
	snap.seen, snap.first, snap.last = 1, now, now
	list[#list + 1] = snap
end

--------------------------------------------------
-- Cooldown records
--------------------------------------------------

-- Stormstrike as the alert reads it: the ID its name resolves to, else the base ID
local ssId = nil
local function StormstrikeId()
	if not ssId then
		local name = C_Spell and ns.Get(C_Spell.GetSpellName, ns.SS_ID)
		local info = name and ns.Get(C_Spell.GetSpellInfo, name)
		local id = type(info) == "table" and not ns.Secret(info.spellID) and info.spellID or nil
		ssId = type(id) == "number" and id or ns.SS_ID
	end
	return ssId
end

-- The shocks this character knows: the ID the name resolves to, or the
-- base ID when the spellbook says it is known
local shockIds = nil
local function KnownShocks()
	if shockIds then
		return shockIds
	end
	shockIds = {}
	for _, base in ipairs(SHOCKS) do
		local name = C_Spell and ns.Get(C_Spell.GetSpellName, base)
		local info = name and ns.Get(C_Spell.GetSpellInfo, name)
		local id = type(info) == "table" and not ns.Secret(info.spellID) and info.spellID or nil
		if type(id) ~= "number" and C_SpellBook and ns.Get(C_SpellBook.IsSpellKnown, base) == true then
			id = base
		end
		if type(id) == "number" then
			shockIds[#shockIds + 1] = id
		end
	end
	return shockIds
end

-- One spell's cooldown flags; active is the raw isActive (true/false/nil)
local function ReadCooldown(id)
	if not (C_Spell and C_Spell.GetSpellCooldown) then
		return { result = "no API" }
	end
	local ok, cd = pcall(C_Spell.GetSpellCooldown, id)
	if not ok then
		return { error = tostring(cd) }
	elseif cd == nil then
		return { result = "nil" }
	elseif ns.Secret(cd) then
		return { result = "SECRET table" }
	elseif type(cd) ~= "table" then
		return { result = type(cd) }
	end
	local active = cd.isActive
	local read = {
		id = id,
		isActive = Secrecy(active),
		isOnGCD = Secrecy(cd.isOnGCD),
		startTime = Secrecy(cd.startTime),
		duration = Secrecy(cd.duration),
	}
	if ns.Secret(active) or type(active) ~= "boolean" then
		return read, nil
	end
	return read, active
end

local inFight = false -- from PLAYER_REGEN_DISABLED to PLAYER_REGEN_ENABLED
local fight = nil -- the current fight's record table
local fightSeqs = {} -- seq -> true for every record in the current fight
local pre = {} -- the last PRE_RECORDS records out of combat
local seq = 0
local lastCast = nil
-- open cooldown runs: key -> { from = seq or nil, t0, gcd0, ev0 }
local runs = {}

local function Store(rec, endsOwnRun)
	if inFight and fight then
		if rec.mark == "leave" or #fight.records < MAX_RECORDS or endsOwnRun then
			fight.records[#fight.records + 1] = rec
			fightSeqs[rec.seq] = true
		else
			fight.dropped = (fight.dropped or 0) + 1
		end
	else
		pre[#pre + 1] = rec
		if #pre > PRE_RECORDS then
			table.remove(pre, 1)
		end
	end
end

-- Track the runs from one set of reads. rec is the record the reads belong
-- to (nil for a poll read, which makes a record only when it ends a run).
local function Track(key, active, read, rec, evId)
	local run = runs[key]
	if active == true and not run then
		runs[key] = {
			from = rec and rec.seq or nil,
			-- what saw it first: "event" (isOnGCD trustworthy), "enter", "leave" or "poll"
			src0 = rec and (rec.mark or "event") or "poll",
			t0 = GetTime(),
			gcd0 = read.isOnGCD,
			ev0 = evId,
		}
	elseif active == false and run then
		runs[key] = nil
		return {
			key = key,
			from = run.from,
			t0 = run.t0,
			gcd0 = run.gcd0,
			ev0 = run.ev0,
			src0 = run.src0,
			took = GetTime() - run.t0,
			carried = run.carried,
		}
	end
end

local function ReadAll()
	local ss, ssActive = ReadCooldown(StormstrikeId())
	local shocks, shockActive = {}, nil
	for _, id in ipairs(KnownShocks()) do
		local r, a = ReadCooldown(id)
		shocks[#shocks + 1] = r
		if shockActive == nil then
			shockActive = a -- one shared cooldown: the first known shock speaks for it
		end
	end
	return ss, ssActive, shocks, shockActive
end

local function Record(mark, spellID, baseSpellID)
	seq = seq + 1
	local ss, ssActive, shocks, shockActive = ReadAll()
	local rec = {
		seq = seq,
		t = GetTime(),
		mark = mark,
		spellID = Secrecy(spellID),
		baseSpellID = Secrecy(baseSpellID),
		lockdown = Secrecy(InCombatLockdown()),
		affecting = Secrecy(UnitAffectingCombat("player")),
		ss = ss,
		shocks = shocks,
		lastCast = lastCast,
	}
	local evId = rec.spellID
	local ends, own = {}, false
	for _, e in pairs({
		ss = Track("ss", ssActive, ss, rec, evId),
		shock = Track("shock", shockActive, shocks[1] or {}, rec, evId),
	}) do
		ends[#ends + 1] = e
		own = own or (e.from ~= nil and fightSeqs[e.from] == true)
	end
	if #ends > 0 then
		rec.runs = ends
	end
	Store(rec, own)
end

-- The probe's own poll: the first ready read after an active one ends a run.
-- Runs on a frame with no events, only while collecting.
local function Poll()
	local ss, ssActive, shocks, shockActive = ReadAll()
	for _, item in ipairs({ { "ss", ssActive, ss }, { "shock", shockActive, shocks[1] or {} } }) do
		local e = Track(item[1], item[2], item[3], nil, nil)
		if e then
			seq = seq + 1
			local rec = {
				seq = seq,
				t = GetTime(),
				mark = "poll",
				lockdown = Secrecy(InCombatLockdown()),
				affecting = Secrecy(UnitAffectingCombat("player")),
				ss = ss,
				shocks = shocks,
				lastCast = lastCast,
				runs = { e },
			}
			Store(rec, e.from ~= nil and fightSeqs[e.from] == true)
		end
	end
end

-- Runs still active when the fight ends (or at logout) never count: listed
-- as incomplete, and whatever ends them later is marked carried
local function CloseRuns()
	if not fight then
		return
	end
	for key, run in pairs(runs) do
		if not run.carried then
			fight.incomplete = fight.incomplete or {}
			fight.incomplete[#fight.incomplete + 1] = { key = key, from = run.from, t0 = run.t0 }
		end
		run.carried, run.from = true, nil
	end
end

local function FightStart()
	inFight = true
	fight = { started = date("%H:%M:%S"), t = GetTime(), records = {} }
	wipe(fightSeqs)
	for _, rec in ipairs(pre) do
		fight.records[#fight.records + 1] = rec
		fightSeqs[rec.seq] = true
	end
	wipe(pre)
	local fights = session.fights
	fights[#fights + 1] = fight
	while #fights > MAX_FIGHTS do
		table.remove(fights, 1)
	end
	Record("enter")
end

local function FightEnd()
	if inFight then
		Record("leave")
		CloseRuns()
	end
	inFight, fight = false, nil
	wipe(fightSeqs)
end

--------------------------------------------------
-- Collecting
--------------------------------------------------

local ev = CreateFrame("Frame")
local poller = CreateFrame("Frame") -- no events: the poll only
poller.t = 0

local function OnPoll(self, elapsed)
	self.t = self.t + elapsed
	if self.t < 0.1 then
		return
	end
	self.t = 0
	ns.Run("probe", Poll)
end

ev:SetScript("OnEvent", function(_, event, a1, a2, a3)
	if event == "PLAYER_REGEN_DISABLED" then
		Count("combats")
		ns.Run("probe", FightStart)
	elseif event == "PLAYER_REGEN_ENABLED" then
		ns.Run("probe", FightEnd)
		pcall(RecordBuffs)
	elseif event == "SPELL_UPDATE_COOLDOWN" then
		ns.Run("probe", Record, nil, a1, a2)
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		lastCast = { spellID = Secrecy(a3), t = GetTime() }
	elseif event == "SPELLS_CHANGED" then
		shockIds, ssId = nil, nil
	elseif event == "UNIT_AURA" then
		pcall(RecordBuffs)
	elseif not InCombatLockdown() then -- talent and spec events
		ns.Run("probe", RecordSpec, event)
	end
end)

local function Start()
	if collecting or not ns.IsShaman() then
		return
	end
	collecting = true
	session.started = date("%Y-%m-%d %H:%M:%S")
	ns.Count, ns.ProbeNote = Count, Note
	ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
	ev:RegisterEvent("PLAYER_REGEN_DISABLED")
	ev:RegisterEvent("PLAYER_REGEN_ENABLED")
	ev:RegisterEvent("SPELLS_CHANGED")
	ev:RegisterEvent("PLAYER_TALENT_UPDATE")
	ev:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
	ev:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
	ev:RegisterUnitEvent("UNIT_AURA", "player")
	ev:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	poller.t = 0
	poller:SetScript("OnUpdate", OnPoll)
	-- started in a fight (/reload or "probe on" in combat): open it now
	if InCombatLockdown() then
		ns.Run("probe", FightStart)
	end
end

local function Stop()
	collecting = false
	ns.Count, ns.ProbeNote = function() end, function() end
	ev:UnregisterAllEvents()
	poller:SetScript("OnUpdate", nil)
	session = NewSession()
	inFight, fight, lastCast, shockIds, ssId, seq = false, nil, nil, nil, nil, 0
	wipe(fightSeqs)
	wipe(pre)
	wipe(runs)
	wipe(seenBuffs)
end

ns.StopProbe = Stop

function ns.RunProbe(arg)
	if arg == "on" then
		ns.db.probeOn = true
		Start()
		if not collecting then
			ns.Print("probe on, but it only collects on a shaman.")
			return
		end
		ns.Run("probe", RecordSpec, "probe on")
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

-- PLAYER_LOGOUT (also /reload): this login's session joins the character's
-- list, only when it recorded a fight. The 1.6.0 single session goes.
local function Save()
	local key = CharKey()
	if not (collecting and key and ns.db and ns.IsShaman()) then
		return
	end
	if inFight then
		CloseRuns()
	end
	RecordSpec("PLAYER_LOGOUT")
	local probe = ns.db.probe or {}
	ns.db.probe = probe
	probe.session = nil
	if #session.fights == 0 then
		return
	end
	probe.sessions = probe.sessions or {}
	local list = probe.sessions[key] or {}
	probe.sessions[key] = list
	session.seenBuffs = seenBuffs
	for _, s in ipairs(list) do
		if s == session then
			return -- already saved by an earlier logout of this same login
		end
	end
	list[#list + 1] = session
	while #list > MAX_SESSIONS do
		table.remove(list, 1)
	end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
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
	elseif event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		if ns.db and ns.db.probeOn then
			Start() -- in case the class could not be read earlier
			if collecting and not InCombatLockdown() then
				ns.Run("probe", RecordSpec, "PLAYER_LOGIN")
			end
		end
		return
	end
	ns.Run("probe save", Save)
end)
