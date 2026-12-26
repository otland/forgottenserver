-- The depot search of the depot locker: what the player keeps in their depot, inbox and supply stash, where it is,
-- and taking it out.
--
-- It can be used while the player has their depot locker open. Items are found in the depot chest and the inbox of
-- that locker, also inside containers there, and in the supply stash.

DepotSearch = {
	LOCATION_DEPOT = 0x20,
	LOCATION_INBOX = 0x21,

	inboxId = 14404,
	depotChestId = 2594,
	lockerId = 2589,
	maxListed = 255, -- items of one kind listed for each place
}

-- the depot locker the player has open
local function getLocker(player)
	for id = 0, 15 do
		local container = player:getContainerById(id)
		if container and container:getId() == DepotSearch.lockerId then
			return container
		end
	end
	return nil
end

function DepotSearch.isAvailable(player)
	return getLocker(player) ~= nil
end

local function isClassified(itemType)
	return itemType:getClassification() > 0
end

-- Calls callback(item, inInbox) for the items in the depot chest and inbox of the open locker.
local function forEachItem(player, callback)
	local locker = getLocker(player)
	if not locker then
		return false
	end

	for _, part in ipairs(locker:getItems()) do
		if part:getId() == DepotSearch.inboxId then
			for _, item in ipairs(part:getItems(true)) do
				callback(item, true)
			end
		elseif part:getId() == DepotSearch.depotChestId then
			-- the depot chest holds the depot boxes, which hold the items
			for _, box in ipairs(part:getItems()) do
				if box:isContainer() then
					for _, item in ipairs(box:getItems(true)) do
						callback(item, false)
					end
				end
			end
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
		if not item:isContainer() or #item:getItems() == 0 then
			add(ItemType(item:getId()), item:getTier(), item:getCount())
		end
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
		local part = item:split(fits)
		if not part:moveTo(player, 0) then
			item:transform(item:getId(), item:getCount() + fits)
			return RETURNVALUE_NOTENOUGHROOM
		end
	end
	return RETURNVALUE_NOTENOUGHCAPACITY
end

-- Moves the items of a kind from the depot or the inbox into the player's inventory, as far as they can carry them.
function DepotSearch.retrieve(player, itemType, tier, fromDepot)
	local depot, inbox = findItems(player, itemType, tier)
	local problem
	for _, item in ipairs(fromDepot and depot or inbox) do
		local ret = carry(player, item)
		if ret then
			problem = ret
			-- a lighter item of the kind, such as an emptier container, may still fit
			if ret == RETURNVALUE_NOTENOUGHROOM or itemType:isStackable() then
				break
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
