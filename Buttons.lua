-- Which action buttons hold a spell (Blizzard bars, ElvUI, Bartender4, Dominos).
-- Scan out of combat. Stormstrike can recheck an existing button during combat.
local _, ns = ...

local BAR_PREFIXES = {
	{ "ActionButton", 12 },
	{ "MultiBarBottomLeftButton", 12 },
	{ "MultiBarBottomRightButton", 12 },
	{ "MultiBarRightButton", 12 },
	{ "MultiBarLeftButton", 12 },
	{ "MultiBar5Button", 12 },
	{ "MultiBar6Button", 12 },
	{ "MultiBar7Button", 12 },
	{ "BT4Button", 180 },
	{ "DominosActionButton", 180 },
}

local function ButtonAction(btn)
	-- LibActionButton (ElvUI): _state_action is an action slot only for type "action"
	local a = btn.action
	if btn._state_type == nil or btn._state_type == "action" then
		a = btn._state_action or a
	end
	if (type(a) ~= "number" or ns.Secret(a)) and btn.GetAttribute then
		a = ns.Get(btn.GetAttribute, btn, "action")
	end
	if ns.Secret(a) then
		return nil
	end
	return tonumber(a)
end

local function SpellName(id)
	if ns.Secret(id) or type(id) ~= "number" then
		return nil
	end
	return C_Spell and ns.Get(C_Spell.GetSpellName, id)
end

-- The spell on an action slot: a spell, or a macro that casts one
local function SlotSpellName(slot)
	if not slot or slot <= 0 then
		return nil
	end
	local ok, kind, id, subType = pcall(GetActionInfo, slot)
	if not ok or ns.Secret(kind) then
		return nil
	end
	if kind == "spell" or (kind == "macro" and not ns.Secret(subType) and subType == "spell") then
		return SpellName(id)
	end
end

function ns.ButtonHolds(btn, spell)
	local name = SlotSpellName(ButtonAction(btn))
	return name ~= nil and name == spell
end

-- All visible-capable buttons that currently hold the spell with this (localized) name
function ns.FindSpellButtons(spell)
	local list, seen = {}, {}
	if not spell then
		return list
	end
	local function Try(btn)
		if type(btn) == "table" and btn.GetObjectType and not seen[btn] and ns.ButtonHolds(btn, spell) then
			seen[btn] = true
			list[#list + 1] = btn
		end
	end
	for _, p in ipairs(BAR_PREFIXES) do
		for i = 1, p[2] do
			Try(_G[p[1] .. i])
		end
	end
	for bar = 1, 15 do
		for i = 1, 12 do
			Try(_G["ElvUI_Bar" .. bar .. "Button" .. i])
		end
	end
	return list
end

-- All buttons that hold Lightning Bolt
function ns.FindBoltButtons()
	ns.boltName = ns.boltName or SpellName(ns.BOLT_ID)
	return ns.FindSpellButtons(ns.boltName)
end

-- Bars changed: re-scan out of combat, at most once per 0.2 s
local queued = false
function ns.ButtonsChanged()
	ns.Run("invalidate stormstrike buttons", ns.InvalidateSSGlows)
	if queued then
		return
	end
	queued = true
	C_Timer.After(0.2, function()
		queued = false
		ns.AfterCombat("glows", ns.RefreshGlows)
	end)
end
