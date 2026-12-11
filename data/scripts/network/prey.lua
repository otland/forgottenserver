-- A request from the prey window (data/scripts/lib/prey.lua).
local handler = PacketHandler(0xEB)

function handler.onReceive(player, msg)
	local slot = msg:getByte() + 1
	local action = msg:getByte()
	local value = 0
	if action == Prey.ACTION_MONSTER_SELECTION or action == Prey.ACTION_OPTION then
		value = msg:getByte()
	elseif action == Prey.ACTION_LIST_ALL_SELECTION then
		value = msg:getU16()
	end
	Prey.onAction(player, slot, action, value)
end

handler:register()
