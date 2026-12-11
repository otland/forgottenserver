SUPPLY_STASH_ACTION_STOW_ITEM = 0
SUPPLY_STASH_ACTION_STOW_CONTAINER = 1
SUPPLY_STASH_ACTION_STOW_STACK = 2
SUPPLY_STASH_ACTION_WITHDRAW = 3

SupplyStash = {
	-- a slot holds up to this many of one item
	slotSize = 100,
	-- how many slots the stash has
	slots = 5000,
}

-- The counts are in `player_stash`, with the same columns as in Canary. A change is written at once, and the player
-- is saved with it, so that the stash and the items the player carries stay in step if the server stops.
function SupplyStash.getCount(player, itemId)
	local resultId = db.storeQuery(("SELECT `item_count` FROM `player_stash` WHERE `player_id` = %d AND `item_id` = %d"):format(player:getGuid(), itemId))
	if not resultId then
		return 0
	end
	local count = result.getNumber(resultId, "item_count")
	result.free(resultId)
	return count
end

local function setCount(player, itemId, count)
	if count > 0 then
		db.query(("INSERT INTO `player_stash` (`player_id`, `item_id`, `item_count`) VALUES (%d, %d, %d) ON DUPLICATE KEY UPDATE `item_count` = VALUES(`item_count`)"):format(player:getGuid(), itemId, count))
	else
		db.query(("DELETE FROM `player_stash` WHERE `player_id` = %d AND `item_id` = %d"):format(player:getGuid(), itemId))
	end
end

-- Items that can be stowed: market items that are not containers.
local stowableIds
local function getStowableIds()
	if not stowableIds then
		stowableIds = {}
		for id = 100, 0xFFFF do
			local itemType = ItemType(id)
			if itemType:getId() ~= 0 and itemType:getWareId() ~= 0 and itemType:getWareId() == itemType:getClientId() and
				not itemType:isContainer() then
				stowableIds[#stowableIds + 1] = id
			end
		end
	end
	return stowableIds
end

-- The stowable item with this client id, as the client names items by those.
local byClientId
function SupplyStash.getItemIdByClientId(clientId)
	if not byClientId then
		byClientId = {}
		for _, id in ipairs(getStowableIds()) do
			byClientId[ItemType(id):getClientId()] = byClientId[ItemType(id):getClientId()] or id
		end
	end
	return byClientId[clientId]
end

function SupplyStash.isStowable(item)
	local itemType = ItemType(item:getId())
	return itemType:getWareId() ~= 0 and itemType:getWareId() == itemType:getClientId() and not item:isContainer() and
		       not item:isStoreItem() and item:hasMarketAttributes()
end

-- The items in the stash, as {itemId, count} lists.
function SupplyStash.getItems(player)
	local items = {}
	local resultId = db.storeQuery(("SELECT `item_id`, `item_count` FROM `player_stash` WHERE `player_id` = %d ORDER BY `item_id`"):format(player:getGuid()))
	if resultId then
		repeat
			items[#items + 1] = {result.getNumber(resultId, "item_id"), result.getNumber(resultId, "item_count")}
		until not result.next(resultId)
		result.free(resultId)
	end
	return items
end

function SupplyStash.getUsedSlots(player)
	local used = 0
	for _, entry in ipairs(SupplyStash.getItems(player)) do
		used = used + math.ceil(entry[2] / SupplyStash.slotSize)
	end
	return used
end

-- The stash can only be used while the player has their depot locker open.
local depotLocker = 2589
function SupplyStash.isAvailable(player)
	for id = 0, 15 do
		local container = player:getContainerById(id)
		if container and container:getId() == depotLocker then
			return true
		end
	end
	return false
end

function SupplyStash.send(player)
	local items = SupplyStash.getItems(player)
	local msg = NetworkMessage()
	msg:addByte(0x29)
	msg:addU16(#items)
	local used = 0
	for _, entry in ipairs(items) do
		msg:addU16(ItemType(entry[1]):getClientId())
		msg:addU32(entry[2])
		used = used + math.ceil(entry[2] / SupplyStash.slotSize)
	end
	msg:addU16(math.max(0, SupplyStash.slots - used))
	msg:sendToPlayer(player)
	msg:delete()
end

-- Moves the given counts of the items into the stash, as far as it has room. Returns how many objects were stowed.
local function stow(player, list)
	local free = SupplyStash.slots - SupplyStash.getUsedSlots(player)
	local stowed = 0
	for _, entry in ipairs(list) do
		local item, count = entry[1], entry[2]
		local id = item:getId()
		local current = SupplyStash.getCount(player, id)
		local needed = math.ceil((current + count) / SupplyStash.slotSize) - math.ceil(current / SupplyStash.slotSize)
		if needed <= free and item:remove(count) then
			free = free - needed
			setCount(player, id, current + count)
			stowed = stowed + count
		end
	end
	return stowed
end

local function collect(container, id, list)
	for _, item in ipairs(container:getItems(true)) do
		if (not id or item:getId() == id) and SupplyStash.isStowable(item) then
			list[#list + 1] = {item, item:getCount()}
		end
	end
	return list
end

function SupplyStash.stow(player, item, action, count)
	if not SupplyStash.isAvailable(player) then
		player:sendCancelMessage("You can only use the supply stash at your depot.")
		return
	end

	local list = {}
	if action == SUPPLY_STASH_ACTION_STOW_CONTAINER then
		if not item:isContainer() then
			return
		end
		collect(item, nil, list)
	elseif not SupplyStash.isStowable(item) then
		player:sendCancelMessage("This item cannot be stowed here.")
		return
	elseif action == SUPPLY_STASH_ACTION_STOW_STACK then
		-- every item of this kind the player carries
		local backpack = player:getSlotItem(CONST_SLOT_BACKPACK)
		if backpack and backpack:isContainer() then
			collect(backpack, item:getId(), list)
		end
		local found = false
		for _, entry in ipairs(list) do
			found = found or entry[1] == item
		end
		if not found then
			table.insert(list, 1, {item, item:getCount()})
		end
	else
		list[1] = {item, math.max(1, math.min(count, item:getCount()))}
	end

	if #list == 0 then
		player:sendCancelMessage("There is nothing to stow.")
		return
	end

	local stowed = stow(player, list)
	player:save()
	if stowed == 0 then
		player:sendCancelMessage("Your supply stash is full.")
		return
	end
	player:sendTextMessage(MESSAGE_STATUS_SMALL, string.format("Stowed %d object%s.", stowed, stowed == 1 and "" or "s"))
end

function SupplyStash.withdraw(player, itemId, count)
	if not SupplyStash.isAvailable(player) then
		player:sendCancelMessage("You can only use the supply stash at your depot.")
		return
	end

	local stashed = SupplyStash.getCount(player, itemId)
	count = math.min(count, stashed)
	if count <= 0 then
		return
	end

	local itemType = ItemType(itemId)
	if player:getFreeCapacity() < itemType:getWeight(count) then
		player:sendCancelMessage(RETURNVALUE_NOTENOUGHCAPACITY)
		return
	end

	local backpack = player:getSlotItem(CONST_SLOT_BACKPACK)
	if not backpack or not backpack:isContainer() then
		player:sendCancelMessage(RETURNVALUE_NOTENOUGHROOM)
		return
	end

	-- one item at a time for items that do not stack
	local withdrawn = 0
	local stackSize = itemType:isStackable() and 100 or 1
	while withdrawn < count do
		local amount = math.min(stackSize, count - withdrawn)
		if not backpack:addItem(itemId, amount, INDEX_WHEREEVER, 0) then
			break
		end
		withdrawn = withdrawn + amount
	end

	if withdrawn == 0 then
		player:sendCancelMessage(RETURNVALUE_NOTENOUGHROOM)
		return
	end
	setCount(player, itemId, stashed - withdrawn)
	player:save()
	SupplyStash.send(player)
end
