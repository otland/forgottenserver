local handler = PacketHandler(0xCA)

function handler.onReceive(player, msg)
	if ExivaRestrictions.isEnabled() then
		ExivaRestrictions.receive(player, msg)
	end
end

handler:register()
