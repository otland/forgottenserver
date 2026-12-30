-- A request from the prey window's hunting tasks (data/scripts/lib/prey_tasks.lua).
local handler = PacketHandler(0xBA)

function handler.onReceive(player, msg)
	local slot = msg:getByte() + 1
	local action = msg:getByte()
	local upgrade = msg:getByte() ~= 0
	PreyTasks.onAction(player, slot, action, upgrade, msg:getU16())
end

handler:register()
