local handler = PacketHandler(0xAD)

function handler.onReceive(player, msg)
	HouseAuction.onRequest(player, msg)
end

handler:register()
