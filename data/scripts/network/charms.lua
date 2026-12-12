-- the charm window: unlock a charm (0), put it on a creature (1) or take it off (2)
local handler = PacketHandler(0xE4)

function handler.onReceive(player, msg)
	local id = msg:getByte()
	local action = msg:getByte()
	local raceId = msg:getU16()
	Charms.onAction(player, id, action, raceId)
end

handler:register()
