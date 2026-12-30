QUICKLOOT_FILTER_SKIPPED = 0
QUICKLOOT_FILTER_ACCEPTED = 1

QuickLoot = {
	-- the skipped or accepted loot list each player's client sent, by player guid
	filters = {},
}

-- the categories the 13.10 client lets players assign a container to
local validCategories = {
	[LOOT_CATEGORY_GOLD] = true,
	[LOOT_CATEGORY_UNASSIGNED] = true,
	[LOOT_CATEGORY_CREATURE_PRODUCTS] = true,
	[LOOT_CATEGORY_QUIVERS] = true,
}
for category = LOOT_CATEGORY_ARMORS, LOOT_CATEGORY_WANDS do
	validCategories[category] = true
end

function QuickLoot.isValidCategory(category)
	return validCategories[category] == true
end

-- A container keeps its categories and the player they belong to, so they are saved with it and show only to that
-- player.
local function getCategories(container, player)
	if container:getCustomAttribute("quickLootOwner") ~= player:getGuid() then
		return 0
	end
	return container:getCustomAttribute("quickLootCategories") or 0
end

local function setCategories(container, player, categories)
	if categories == 0 then
		container:removeCustomAttribute("quickLootOwner")
		container:removeCustomAttribute("quickLootCategories")
	else
		container:setCustomAttribute("quickLootOwner", player:getGuid())
		container:setCustomAttribute("quickLootCategories", categories)
	end
	container:refresh()
end

local function isCarriedBy(item, player)
	local holder = item:getTopParent()
	return holder and holder.isPlayer and holder:isPlayer() and holder:getGuid() == player:getGuid()
end

-- The containers the player carries, by the categories assigned to them.
function QuickLoot.getContainers(player)
	local containers = {}
	for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
		local item = player:getSlotItem(slot)
		if item and item:isContainer() then
			local list = item:getItems(true)
			table.insert(list, 1, item)
			for _, container in ipairs(list) do
				if container:isContainer() then
					local categories = getCategories(container, player)
					for category in pairs(validCategories) do
						if bit.band(categories, bit.lshift(1, category)) ~= 0 and not containers[category] then
							containers[category] = container
						end
					end
				end
			end
		end
	end
	return containers
end

function QuickLoot.sendContainers(player)
	local containers = QuickLoot.getContainers(player)
	local msg = NetworkMessage()
	msg:addByte(0xC0)
	msg:addByte(QuickLoot.hasFallback(player) and 1 or 0)

	local categories = {}
	for category in pairs(containers) do
		categories[#categories + 1] = category
	end
	table.sort(categories)

	msg:addByte(#categories)
	for _, category in ipairs(categories) do
		msg:addByte(category)
		msg:addU16(ItemType(containers[category]:getId()):getClientId())
	end
	msg:sendToPlayer(player)
	msg:delete()
end

function QuickLoot.assign(player, category, container)
	if not QuickLoot.isValidCategory(category) or not container:isContainer() or not isCarriedBy(container, player) then
		player:sendCancelMessage("You can only select containers you carry in your inventory.")
		return false
	end

	local flag = bit.lshift(1, category)
	local current = QuickLoot.getContainers(player)[category]
	if current then
		if current == container then
			return true
		end
		setCategories(current, player, bit.band(getCategories(current, player), bit.bnot(flag)))
	end

	setCategories(container, player, bit.bor(getCategories(container, player), flag))
	return true
end

function QuickLoot.clear(player, category)
	local container = QuickLoot.getContainers(player)[category]
	if container then
		local flag = bit.lshift(1, category)
		setCategories(container, player, bit.band(getCategories(container, player), bit.bnot(flag)))
	end
end

function QuickLoot.hasFallback(player)
	return player:getStorageValue(PlayerStorageKeys.quickLootFallback) == 1
end

function QuickLoot.setFallback(player, fallback)
	player:setStorageValue(PlayerStorageKeys.quickLootFallback, fallback and 1 or -1)
end

function QuickLoot.setFilter(player, filterType, clientIds)
	local items = {}
	for _, clientId in ipairs(clientIds) do
		items[clientId] = true
	end
	QuickLoot.filters[player:getGuid()] = {type = filterType, items = items}
end

local function isFiltered(player, item)
	local filter = QuickLoot.filters[player:getGuid()]
	if not filter then
		return false
	end

	local listed = filter.items[ItemType(item:getId()):getClientId()] == true
	if filter.type == QUICKLOOT_FILTER_ACCEPTED then
		return not listed
	end
	return listed
end

-- Moves the items into the containers assigned to their categories, the unassigned loot container or, if the player
-- wants it, the main backpack. Returns how many items could be moved and how many there were.
function QuickLoot.lootItems(player, items)
	local containers = QuickLoot.getContainers(player)
	local fallback = QuickLoot.hasFallback(player) and player:getSlotItem(CONST_SLOT_BACKPACK)
	if fallback and not fallback:isContainer() then
		fallback = nil
	end

	local looted, total = 0, 0
	for _, item in ipairs(items) do
		if ItemType(item:getId()):isPickupable() and not isFiltered(player, item) then
			total = total + 1
			local category = ItemType(item:getId()):getLootCategory()
			local destination = containers[category] or containers[LOOT_CATEGORY_UNASSIGNED]
			-- the item may be merged into a stack when it's moved
			local itemId, count = item:getId(), item:getCount()
			if (destination and item:moveTo(destination, 0)) or (fallback and item:moveTo(fallback, 0)) then
				looted = looted + 1
				player:sendLootStats(itemId, count)
			end
		end
	end
	return looted, total
end

function QuickLoot.lootCorpse(player, corpse, item)
	local owner = corpse:getCorpseOwner()
	if owner ~= 0 and not player:canOpenCorpse(owner) then
		player:sendCancelMessage(RETURNVALUE_YOUARENOTTHEOWNER)
		return
	end

	local position, playerPosition = corpse:getPosition(), player:getPosition()
	if position.z ~= playerPosition.z or playerPosition:getDistance(position) > 1 then
		player:sendCancelMessage(RETURNVALUE_TOOFARAWAY)
		return
	end

	local looted, total = QuickLoot.lootItems(player, item and {item} or corpse:getItems())
	if total == 0 then
		player:sendTextMessage(MESSAGE_LOOT, "No loot.")
	elseif looted == total then
		player:sendTextMessage(MESSAGE_LOOT, string.format("You looted %d item%s.", looted, looted == 1 and "" or "s"))
	elseif looted == 0 then
		player:sendTextMessage(MESSAGE_LOOT, string.format("You looted none of the %d item%s.", total,
		                                                   total == 1 and "" or "s"))
	else
		player:sendTextMessage(MESSAGE_LOOT, string.format("You looted %d of %d items.", looted, total))
	end
end
