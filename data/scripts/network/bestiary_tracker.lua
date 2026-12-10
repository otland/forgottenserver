-- The checkbox "Track Kills" of a creature in the bestiary.
local handler = PacketHandler(0x2A)

function handler.onReceive(player, msg)
	local raceId = msg:getU16()
	local tracked = msg:getByte() ~= 0
	player:setBestiaryTracked(raceId, tracked)
end

handler:register()
