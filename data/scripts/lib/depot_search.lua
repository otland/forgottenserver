-- The depot search of the depot locker: what the player keeps in their depot, inbox and supply stash, where it is,
-- and taking it out.
--
-- It can be used while the player has their depot locker, or a container in it, open. Items are found in the depot boxes
-- and the inbox of that locker, also inside containers there, and in the supply stash.

DepotSearch = {
	LOCATION_DEPOT = 0x20,
	LOCATION_INBOX = 0x21,

	depotChestId = 2594,
	lockerId = 2589,
	maxListed = 255, -- items of one kind listed for each place
}

-- the depot boxes in the depot chest of the player's locker
local function getDepotBoxes(player)
	local boxes = {}
	for depotId = 0, ItemType(DepotSearch.depotChestId):getCapacity() do
		local box = player:getDepotChest(depotId)
		if box then
			boxes[#boxes + 1] = box
		end
	end
	return boxes
end

-- whether a container is the player's depot locker or in it
local function isInLocker(player, container)
	-- the parent of the inbox, the depot chest and the depot boxes is the tile of the locker
	while true do
		local id = container:getId()
		if id == DepotSearch.lockerId or id == DepotSearch.depotChestId or container == player:getInbox() then
			return true
		end
		local parent = container:getParent()
		if not parent or not parent:isContainer() then
			break
		end
		container = parent
	end

	for _, box in ipairs(getDepotBoxes(player)) do
		if container == box then
			return true
		end
	end
	return false
end

-- whether the player has their depot locker, or a container in it, open
function DepotSearch.isAvailable(player)
	for id = 0, 15 do
		local container = player:getContainerById(id)
		if container and isInLocker(player, container) then
			return true
		end
	end
	return false
end

local function isClassified(itemType)
	return itemType:getClassification() > 0
end

-- Calls callback(item, inInbox) for the items in the depot boxes and the inbox, when the player has their locker open.
local function forEachItem(player, callback)
	if not DepotSearch.isAvailable(player) then
		return false
	end

	for _, item in ipairs(player:getInbox():getItems(true)) do
		callback(item, true)
	end
	for _, box in ipairs(getDepotBoxes(player)) do
		for _, item in ipairs(box:getItems(true)) do
			callback(item, false)
		end
	end
	return true
end

local function addItemKind(msg, itemType, tier)
	msg:addU16(itemType:getClientId())
	if isClassified(itemType) then
		msg:addByte(tier)
	end
end

local function sameKind(item, itemType, tier)
	return ItemType(item:getId()):getClientId() == itemType:getClientId() and item:getTier() == tier
end

-- what the player has, by kind
function DepotSearch.sendItems(player)
	local kinds, order = {}, {}
	local function add(itemType, tier, count)
		local key = itemType:getClientId() .. ":" .. tier
		if not kinds[key] then
			kinds[key] = {itemType = itemType, tier = tier, count = 0}
			order[#order + 1] = kinds[key]
		end
		kinds[key].count = kinds[key].count + count
	end

	local found = forEachItem(player, function(item)
		add(ItemType(item:getId()), item:getTier(), item:getCount())
	end)
	if not found then
		return
	end

	for _, entry in ipairs(SupplyStash.getItems(player)) do
		add(ItemType(entry[1]), 0, entry[2])
	end

	local msg = NetworkMessage()
	msg:addByte(0x94)
	msg:addU16(#order)
	for _, kind in ipairs(order) do
		addItemKind(msg, kind.itemType, kind.tier)
		msg:addU16(math.min(kind.count, 0xFFFF))
	end
	msg:sendToPlayer(player)
end

local function findItems(player, itemType, tier)
	local depot, inbox = {}, {}
	forEachItem(player, function(item, inInbox)
		if sameKind(item, itemType, tier) then
			table.insert(inInbox and inbox or depot, item)
		end
	end)
	return depot, inbox
end

local function countItems(items)
	local count = 0
	for _, item in ipairs(items) do
		count = count + item:getCount()
	end
	return count
end

-- where the player keeps one kind of item
function DepotSearch.sendItem(player, itemType, tier)
	local depot, inbox = findItems(player, itemType, tier)
	local stash = tier == 0 and player:getStashItemCount(itemType:getId()) or 0

	local msg = NetworkMessage()
	msg:addByte(0x99)
	addItemKind(msg, itemType, tier)
	for _, items in ipairs({depot, inbox}) do
		msg:addU32(countItems(items))
		local listed = math.min(#items, DepotSearch.maxListed)
		msg:addByte(listed)
		for i = 1, listed do
			msg:addItem(items[i])
		end
	end

	msg:addByte(stash > 0 and 0x01 or 0x00)
	if stash > 0 then
		msg:addU16(itemType:getClientId())
		msg:addU32(stash)
	end
	msg:sendToPlayer(player)
end

function DepotSearch.close(player)
	local msg = NetworkMessage()
	msg:addByte(0x9A)
	msg:sendToPlayer(player)
end

-- Moves an item into the player's inventory, or of a stack as much as their capacity allows. Returns nothing when all
-- of it was moved, otherwise why not.
local function carry(player, item)
	local weight, free = item:getWeight(), player:getFreeCapacity()
	local count = item:getCount()
	if weight <= free then
		if item:moveTo(player, 0) then
			return nil
		end
		-- part of a stack may have gone onto a stack the player has, the rest onto another one
		if item:getCount() < count then
			return carry(player, item)
		end
		return RETURNVALUE_NOTENOUGHROOM
	end

	local fits = ItemType(item:getId()):isStackable() and math.floor(free / (weight / count)) or 0
	if fits > 0 then
		-- the part that fits stays where it is, so that as much of it moves as there is room for
		local parent = item:getParent()
		local rest = item:split(count - fits)
		if not item:moveTo(player, 0) then
			local moved = item:getCount() < fits
			item:transform(item:getId(), item:getCount() + rest:getCount())
			-- part of it may have gone onto a stack the player has, the rest may go onto another one
			if moved then
				return carry(player, item)
			end
			return RETURNVALUE_NOTENOUGHROOM
		end
		rest:moveTo(parent)
	end
	return RETURNVALUE_NOTENOUGHCAPACITY
end

-- Moves the items of a kind from the depot or the inbox into the player's inventory, as far as they can carry them.
function DepotSearch.retrieve(player, itemType, tier, fromDepot)
	local depot, inbox = findItems(player, itemType, tier)
	local problem
	for _, item in ipairs(fromDepot and depot or inbox) do
		if item:isStoreItem() then
			-- store items may be kept in the depot but not carried, so they are passed over rather than taken for a
			-- lack of room
			problem = problem or RETURNVALUE_ITEMCANNOTBEMOVEDTHERE
		else
			local ret = carry(player, item)
			if ret then
				problem = ret
				-- a lighter item of the kind, such as an emptier container, may still fit
				if ret == RETURNVALUE_NOTENOUGHROOM or itemType:isStackable() then
					break
				end
			end
		end
	end
	if problem then
		player:sendCancelMessage(problem)
	end
	DepotSearch.sendItem(player, itemType, tier)
end

-- Opens the container that holds an item of the detail list: the index-th of the kind in the depot or the inbox.
function DepotSearch.openParent(player, itemType, tier, location, index)
	local depot, inbox = findItems(player, itemType, tier)
	local item = (location == DepotSearch.LOCATION_INBOX and inbox or depot)[index + 1]
	local parent = item and item:getParent()
	if not parent or not parent:isContainer() then
		player:sendCancelMessage(RETURNVALUE_NOTPOSSIBLE)
		return
	end
	player:openContainer(parent)
end
