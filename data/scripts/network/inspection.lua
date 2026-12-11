local handler = PacketHandler(0xCD)

function handler.onReceive(player, msg)
	local inspectionType = msg:getByte()
	if inspectionType == Inspection.NORMAL_OBJECT then
		local item = Inspection.getItem(player, msg:getPosition())
		if not item then
			player:sendCancelMessage(RETURNVALUE_NOTPOSSIBLE)
			return
		end
		Inspection.sendItem(player, inspectionType, item, item:getType())
	elseif inspectionType == Inspection.NPC_TRADE or inspectionType == Inspection.CYCLOPEDIA then
		local itemType = Game.getItemTypeByClientId(msg:getU16())
		local count = msg:getByte()
		if not itemType or itemType:getId() == 0 then
			return
		end
		Inspection.sendItem(player, inspectionType, nil, itemType, math.max(count, 1))
	end
end

handler:register()
