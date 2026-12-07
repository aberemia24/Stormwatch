-- Minimap button (LibDBIcon): left click = settings, right click = move mode on/off
-- luacheck: read globals LibStub
local _, ns = ...

function ns.BuildMinimap()
	local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
	local Icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if not (LDB and Icon) then
		return
	end
	local obj = LDB:NewDataObject("Stormwatch", {
		type = "launcher",
		text = "Stormwatch",
		icon = "Interface\\Icons\\Spell_Shaman_MaelstromWeapon",
		OnClick = function(_, button)
			if button == "RightButton" then
				ns.SetUnlocked(not ns.unlocked)
			elseif IsShiftKeyDown() then
				ns.Preview(5)
			else
				ns.OpenOptions()
			end
		end,
		OnTooltipShow = function(tt)
			tt:AddLine("|cff3fa9ffStormwatch|r")
			tt:AddLine("Left click: settings", 1, 1, 1)
			tt:AddLine("Right click: " .. (ns.unlocked and "lock frames" or "move frames"), 1, 1, 1)
			tt:AddLine("Shift + left click: test", 1, 1, 1)
		end,
	})
	ns.db.minimap = ns.db.minimap or { hide = not ns.db.minimapIcon }
	Icon:Register("Stormwatch", obj, ns.db.minimap)
	ns.minimapIcon = Icon
end

function ns.UpdateMinimap()
	local Icon = ns.minimapIcon
	if not Icon then
		return
	end
	ns.db.minimap = ns.db.minimap or {}
	ns.db.minimap.hide = not ns.db.minimapIcon
	if ns.db.minimapIcon then
		Icon:Show("Stormwatch")
	else
		Icon:Hide("Stormwatch")
	end
end
