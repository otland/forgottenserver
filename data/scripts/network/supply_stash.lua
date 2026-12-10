local function readItem(player, msg)
	local position = msg:getPosition()
	local clientId = msg:getU16()
	msg:getByte() -- stack position

	-- only items the player carries or has open in a container
	if position.x ~= 0xFFFF then
		return nil
	end

	local item
	if bit.band(position.y, 0x40) ~= 0 then
		local container = player:getContainerById(bit.band(position.y, 0x0F))
		item = container and container:getItem(position.z)
	else
		item = player:getSlotItem(position.y)
	end

	if not item or ItemType(item:getId()):getClientId() ~= clientId then
		return nil
	end
	return item
end

local handler = PacketHandler(0x28)

function handler.onReceive(player, msg)
	local action = msg:getByte()
	if action == SUPPLY_STASH_ACTION_WITHDRAW then
		local itemId = SupplyStash.getItemIdByClientId(msg:getU16())
		local count = msg:getU32()
		if itemId then
			SupplyStash.withdraw(player, itemId, count)
		end
		return
	end

	if action > SUPPLY_STASH_ACTION_STOW_STACK then
		return
	end

	local item = readItem(player, msg)
	-- the count is one byte in 13.10, some clients send four; it is never above 100, so the first byte is the count
	local count = action == SUPPLY_STASH_ACTION_STOW_ITEM and msg:getByte() or 0
	if item then
		SupplyStash.stow(player, item, action, count)
	end
end

handler:register()
