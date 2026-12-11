-- Inspection: the details of an item, and of a character's equipment, as the client's inspection window shows them.
Inspection = {
	NORMAL_OBJECT = 0, -- an item on the map or carried, by position
	NPC_TRADE = 1, -- an item offered by an NPC, by client id
	CYCLOPEDIA = 3 -- an item looked up in the cyclopedia, by client id
}

-- Writes one item: its name, the item, its imbuements (none) and its details.
function Inspection.addItem(msg, name, item, itemType, count)
	msg:addString(name)
	if item then
		msg:addItem(item)
	else
		msg:addItem(itemType:getId(), count)
	end
	msg:addByte(0) -- imbuements

	local details = item and item:getDetails() or itemType:getDetails()
	msg:addByte(math.min(#details, 255))
	for i = 1, math.min(#details, 255) do
		msg:addString(details[i][1])
		msg:addString(details[i][2])
	end
end

function Inspection.sendItem(player, inspectionType, item, itemType, count)
	local msg = NetworkMessage()
	msg:addByte(0x76)
	msg:addByte(0) -- an item, not a character
	msg:addByte(inspectionType)
	msg:addU32(player:getId())
	msg:addByte(1) -- one item
	Inspection.addItem(msg, item and item:getName() or itemType:getName(), item, itemType, count)
	msg:sendToPlayer(player)
	msg:delete()
end

-- The item a client position points at: an equipped item, an item in an open container, or the top item of a tile.
function Inspection.getItem(player, position)
	if position.x == 0xFFFF then
		if bit.band(position.y, 0x40) ~= 0 then
			local container = player:getContainerById(bit.band(position.y, 0x0F))
			return container and container:getItem(position.z)
		end
		return player:getSlotItem(position.y)
	end

	if not player:canSee(position) then
		return nil
	end

	local tile = Tile(position)
	return tile and (tile:getTopDownItem() or tile:getTopTopItem() or tile:getGround())
end
