-- The exaltation forge: fusing two items of the same tier into one of the next tier, transferring the tier of one item
-- onto another, and converting dust into slivers and slivers into exalted cores.
--
-- Dust is kept on the character, up to their dust limit. Slivers and exalted cores are items. Items of the forge are
-- found anywhere in the player's inventory, and the results are put in an exaltation chest.

Forge = {
	defaultDustLimit = 100,
	maxDustLimit = 225,
	fusionDust = 100,
	transferDust = 100,
	dustPerSliver = 20,
	sliversPerConversion = 3,
	sliversPerCore = 50,
	dustLimitCostOffset = 75, -- raising the dust limit costs the limit minus this in dust
	successRate = 50,
	improvedSuccessRate = 15, -- with an exalted core
	tierLossChance = 50, -- with an exalted core, of losing the tier of the second item when a fusion fails
	historyPageSize = 9,

	ACTION_FUSION = 0,
	ACTION_TRANSFER = 1,
	ACTION_DUST_TO_SLIVERS = 2,
	ACTION_SLIVERS_TO_CORE = 3,
	ACTION_INCREASE_DUST_LIMIT = 4,

	-- what a fusion leaves the player with besides its result
	BONUS_NONE = 0,
	BONUS_DUST_KEPT = 1,
	BONUS_CORES_KEPT = 2,
	BONUS_GOLD_KEPT = 3,
	BONUS_SECOND_ITEM_LOWER = 4, -- the second item is kept with one tier less
	BONUS_SECOND_ITEM_KEPT = 5,
	BONUS_SECOND_ITEM_HIGHER = 6, -- the second item is kept with one tier more
	BONUS_TWO_TIERS = 7, -- the result gains two tiers
	BONUS_SECOND_ITEM_UNCHANGED = 8, -- a failed fusion did not cost the second item its tier

	-- by classification, the price of reaching each tier: gold and exalted cores (cores are paid for transfers)
	prices = {
		[1] = {{25000, 1}},
		[2] = {{750000, 1}, {5000000, 1}},
		[3] = {{4000000, 1}, {10000000, 2}, {20000000, 3}},
		[4] = {
			{8000000, 1}, {20000000, 2}, {40000000, 5}, {65000000, 10}, {100000000, 15}, {250000000, 25},
			{750000000, 35}, {2500000000, 50}, {8000000000, 60}, {15000000000, 85},
		},
	},

	-- client ids
	sliverClientId = 37109,
	coreClientId = 37110,
	chestClientId = 37561,
	forgeClientIds = {37122, 37128, 37129, 37131, 37132, 37133, 37153, 37157},
}

local function serverId(clientId)
	local itemType = Game.getItemTypeByClientId(clientId)
	return itemType and itemType:getId() or 0
end

function Forge.getSliverId() return serverId(Forge.sliverClientId) end

function Forge.getCoreId() return serverId(Forge.coreClientId) end

function Forge.getMaxTier(classification)
	local prices = Forge.prices[classification]
	return prices and #prices or 0
end

-- resources

function Forge.getDust(player)
	return math.max(0, player:getStorageValue(PlayerStorageKeys.forgeDust))
end

function Forge.getDustLimit(player)
	local limit = player:getStorageValue(PlayerStorageKeys.forgeDustLimit)
	return limit > 0 and limit or Forge.defaultDustLimit
end

function Forge.setDust(player, amount)
	player:setStorageValue(PlayerStorageKeys.forgeDust, math.max(0, math.min(amount, Forge.getDustLimit(player))))
	player:sendResourceBalance(RESOURCE_FORGE_DUST, Forge.getDust(player))
end

-- Adds dust up to the dust limit, and returns how much was added.
function Forge.addDust(player, amount)
	local before = Forge.getDust(player)
	Forge.setDust(player, before + amount)
	return Forge.getDust(player) - before
end

local function countItem(player, itemId)
	return player:getItemCount(itemId) + player:getStashItemCount(itemId)
end

local function removeItem(player, itemId, count)
	if countItem(player, itemId) < count then
		return false
	end

	local carried = math.min(count, player:getItemCount(itemId))
	if carried > 0 then
		player:removeItem(itemId, carried)
	end
	if count > carried then
		player:setStashItemCount(itemId, player:getStashItemCount(itemId) - (count - carried))
	end
	return true
end

function Forge.getSlivers(player) return countItem(player, Forge.getSliverId()) end

function Forge.getCores(player) return countItem(player, Forge.getCoreId()) end

function Forge.sendBalances(player)
	player:sendResourceBalance(RESOURCE_BANK_BALANCE, player:getBankBalance())
	player:sendResourceBalance(RESOURCE_GOLD_EQUIPPED, player:getMoney())
	player:sendResourceBalance(RESOURCE_FORGE_DUST, Forge.getDust(player))
	player:sendResourceBalance(RESOURCE_FORGE_SLIVERS, Forge.getSlivers(player))
	player:sendResourceBalance(RESOURCE_FORGE_CORES, Forge.getCores(player))
end

-- items

-- the items the player carries, inside containers too
local function carriedItems(player)
	local items = {}
	for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
		local item = player:getSlotItem(slot)
		if item then
			items[#items + 1] = item
			if item:isContainer() then
				for _, inside in ipairs(item:getItems(true)) do
					items[#items + 1] = inside
				end
			end
		end
	end
	return items
end

local function classificationOf(item)
	return ItemType(item:getId()):getClassification()
end

local function clientIdOf(item)
	return ItemType(item:getId()):getClientId()
end

-- items of a classification, grouped by client id and tier in the order they were found
local function groupItems(player, accept)
	local groups, order = {}, {}
	for _, item in ipairs(carriedItems(player)) do
		if classificationOf(item) > 0 and accept(item) then
			local key = clientIdOf(item) .. ":" .. item:getTier()
			if not groups[key] then
				groups[key] = {clientId = clientIdOf(item), tier = item:getTier(), classification = classificationOf(item), items = {}}
				order[#order + 1] = groups[key]
			end
			table.insert(groups[key].items, item)
		end
	end
	return order
end

local function findItems(player, clientId, tier, count)
	local found = {}
	for _, item in ipairs(carriedItems(player)) do
		if clientIdOf(item) == clientId and item:getTier() == tier and classificationOf(item) > 0 then
			found[#found + 1] = item
			if #found == count then
				return found
			end
		end
	end
	return nil
end

-- packets

function Forge.sendClasses(player)
	local msg = NetworkMessage()
	msg:addByte(0x86)
	msg:addByte(#Forge.prices)
	for classification, prices in ipairs(Forge.prices) do
		msg:addByte(classification)
		msg:addByte(#prices)
		for tier, price in ipairs(prices) do
			msg:addByte(tier - 1) -- the price of fusing an item of this tier
			msg:addU64(price[1])
		end
	end

	msg:addByte(Forge.dustPerSliver)
	msg:addByte(Forge.sliversPerConversion)
	msg:addByte(Forge.sliversPerCore)
	msg:addByte(Forge.dustLimitCostOffset)
	msg:addByte(Forge.getDustLimit(player))
	msg:addByte(Forge.maxDustLimit)
	msg:addByte(Forge.fusionDust)
	msg:addByte(Forge.transferDust)
	msg:addByte(Forge.successRate)
	msg:addByte(Forge.improvedSuccessRate)
	msg:addByte(Forge.tierLossChance)
	msg:sendToPlayer(player)
end

function Forge.open(player)
	local fusions = groupItems(player, function(item)
		return item:getTier() < Forge.getMaxTier(classificationOf(item))
	end)

	local msg = NetworkMessage()
	msg:addByte(0x87)

	local fusable = {}
	for _, group in ipairs(fusions) do
		if #group.items >= 2 then
			fusable[#fusable + 1] = group
		end
	end
	msg:addU16(#fusable)
	for _, group in ipairs(fusable) do
		msg:addByte(0x01)
		msg:addU16(group.clientId)
		msg:addByte(group.tier)
		msg:addU16(#group.items)
	end
	msg:addU16(0) -- convergence fusions

	-- for each kind of donor, its tiers and the untiered items of its classification that can receive one
	local donors = groupItems(player, function(item) return item:getTier() > 1 end)
	local receivers = groupItems(player, function(item) return item:getTier() == 0 end)
	local transfers, byClientId = {}, {}
	for _, group in ipairs(donors) do
		local transfer = byClientId[group.clientId]
		if not transfer then
			transfer = {classification = group.classification, donors = {}, receivers = {}}
			for _, receiver in ipairs(receivers) do
				if receiver.classification == group.classification then
					table.insert(transfer.receivers, receiver)
				end
			end
			byClientId[group.clientId] = transfer
			if #transfer.receivers > 0 then
				transfers[#transfers + 1] = transfer
			end
		end
		table.insert(transfer.donors, group)
	end

	msg:addByte(#transfers)
	for _, transfer in ipairs(transfers) do
		msg:addU16(#transfer.donors)
		for _, group in ipairs(transfer.donors) do
			msg:addU16(group.clientId)
			msg:addByte(group.tier)
			msg:addU16(#group.items)
		end
		msg:addU16(#transfer.receivers)
		for _, group in ipairs(transfer.receivers) do
			msg:addU16(group.clientId)
			msg:addU16(#group.items)
		end
	end
	msg:addByte(0) -- convergence transfers
	msg:addU16(Forge.getDustLimit(player))
	msg:sendToPlayer(player)

	Forge.sendClasses(player)
	Forge.sendBalances(player)
end

local function close(player, message)
	if message then
		player:sendTextMessage(MESSAGE_STATUS_SMALL, message)
	end
	local msg = NetworkMessage()
	msg:addByte(0x89)
	msg:sendToPlayer(player)
end

-- by player id, the position of the forge object a player used; requests are only taken from a player next to it
Forge.users = {}

function Forge.use(player, position)
	Forge.users[player:getId()] = position
	Forge.open(player)
end

function Forge.isAtForge(player)
	local position = Forge.users[player:getId()]
	if position then
		local here = player:getPosition()
		if here.z == position.z and math.abs(here.x - position.x) <= 1 and math.abs(here.y - position.y) <= 1 then
			return true
		end
		Forge.users[player:getId()] = nil
	end
	close(player)
	return false
end

local function sendResult(player, action, success, left, leftTier, right, rightTier, bonus, extra)
	local msg = NetworkMessage()
	msg:addByte(0x8A)
	msg:addByte(action)
	msg:addByte(0x00) -- convergence
	msg:addByte(success and 0x01 or 0x00)
	msg:addU16(left)
	msg:addByte(leftTier)
	msg:addU16(right)
	msg:addByte(rightTier)
	msg:addByte(bonus)
	if action ~= Forge.ACTION_TRANSFER then
		if bonus == Forge.BONUS_CORES_KEPT then
			msg:addByte(extra.cores)
		elseif bonus >= Forge.BONUS_SECOND_ITEM_LOWER and bonus <= Forge.BONUS_SECOND_ITEM_UNCHANGED then
			msg:addU16(extra.clientId)
			msg:addByte(extra.tier)
		end
	end
	msg:sendToPlayer(player)
end

-- history

local function addHistory(player, action, description, success, bonus)
	db.query(string.format(
		"INSERT INTO `forge_history` (`player_id`, `action`, `description`, `success`, `bonus`, `done_at`) VALUES (%d, %d, %s, %d, %d, %d)",
		player:getGuid(), action, db.escapeString(description), success and 1 or 0, bonus, os.time()))
end

function Forge.sendHistory(player, page)
	local guid = player:getGuid()
	local total = 0
	local resultId = db.storeQuery("SELECT COUNT(*) AS `count` FROM `forge_history` WHERE `player_id` = " .. guid)
	if resultId then
		total = result.getNumber(resultId, "count")
		result.free(resultId)
	end

	local lastPage = math.max(1, math.ceil(total / Forge.historyPageSize))
	page = math.max(0, math.min(page, lastPage - 1))

	local entries = {}
	resultId = db.storeQuery(string.format(
		"SELECT `action`, `description`, `bonus`, `done_at` FROM `forge_history` WHERE `player_id` = %d ORDER BY `id` DESC LIMIT %d OFFSET %d",
		guid, Forge.historyPageSize, page * Forge.historyPageSize))
	if resultId then
		repeat
			entries[#entries + 1] = {
				action = result.getNumber(resultId, "action"),
				description = result.getString(resultId, "description"),
				bonus = result.getNumber(resultId, "bonus"),
				time = result.getNumber(resultId, "done_at"),
			}
		until not result.next(resultId)
		result.free(resultId)
	end

	local msg = NetworkMessage()
	msg:addByte(0x88)
	msg:addU16(page)
	msg:addU16(lastPage)
	msg:addByte(#entries)
	for _, entry in ipairs(entries) do
		msg:addU32(entry.time)
		msg:addByte(entry.action)
		msg:addString(entry.description)
		msg:addByte((entry.bonus >= 1 and entry.bonus < Forge.BONUS_SECOND_ITEM_UNCHANGED) and 0x01 or 0x00)
	end
	msg:sendToPlayer(player)
end

-- actions

local function addChest(player)
	local chestId = serverId(Forge.chestClientId)
	if chestId == 0 then
		return nil
	end
	return player:addItem(chestId, 1, false)
end

local function describeItem(clientId, tier)
	local itemType = Game.getItemTypeByClientId(clientId)
	return string.format("%s (tier %d)", itemType and itemType:getName() or "item", tier)
end

local function invested(cores, dust, gold)
	return string.format("Invested: %d exalted cores, %d dust, %d gold.", cores, dust, gold)
end

-- for tests and scripts: the rolls of a fusion, or nil for random ones
Forge.rolls = nil

local function roll(kind, low, high)
	if Forge.rolls and Forge.rolls[kind] then
		return Forge.rolls[kind]
	end
	return math.random(low, high)
end

local function rollBonus()
	local value = roll("bonus", 0, 10000)
	if value < 7400 then
		return Forge.BONUS_NONE
	elseif value < 9000 then
		return Forge.BONUS_DUST_KEPT
	elseif value < 9500 then
		return Forge.BONUS_CORES_KEPT
	elseif value < 9525 then
		return Forge.BONUS_GOLD_KEPT
	elseif value < 9550 then
		return Forge.BONUS_SECOND_ITEM_LOWER
	elseif value < 9950 then
		return Forge.BONUS_SECOND_ITEM_KEPT
	elseif value < 9975 then
		return Forge.BONUS_SECOND_ITEM_HIGHER
	end
	return Forge.BONUS_TWO_TIERS
end

function Forge.fuse(player, clientId, tier, improveChance, reduceTierLoss)
	local items = findItems(player, clientId, tier, 2)
	if not items then
		return close(player, "You do not have two of these items.")
	end

	local classification = classificationOf(items[1])
	local maxTier = Forge.getMaxTier(classification)
	if tier >= maxTier then
		return close(player, "This item cannot reach a higher tier.")
	end

	local gold = Forge.prices[classification][tier + 1][1]
	local cores = (improveChance and 1 or 0) + (reduceTierLoss and 1 or 0)
	if Forge.getDust(player) < Forge.fusionDust then
		return close(player, "You do not have enough dust.")
	elseif Forge.getCores(player) < cores then
		return close(player, "You do not have enough exalted cores.")
	elseif player:getTotalMoney() < gold then
		return close(player, "You do not have enough money.")
	end

	local chest = addChest(player)
	if not chest then
		return close(player, "You need a free slot in your backpack for the exaltation chest.")
	end

	local first, second = items[1], items[2]
	local rate = Forge.successRate + (improveChance and Forge.improvedSuccessRate or 0)
	local success = roll("success", 1, 100) <= rate
	local bonus = Forge.BONUS_NONE
	local resultTier = tier
	local secondTier = nil -- nil when the second item is used up

	if success then
		bonus = rollBonus()
		resultTier = tier + 1
		if bonus == Forge.BONUS_TWO_TIERS then
			if tier + 2 <= maxTier then
				resultTier = tier + 2
			else
				bonus = Forge.BONUS_NONE
			end
		elseif bonus == Forge.BONUS_SECOND_ITEM_LOWER then
			secondTier = math.max(0, tier - 1)
		elseif bonus == Forge.BONUS_SECOND_ITEM_KEPT then
			secondTier = tier
		elseif bonus == Forge.BONUS_SECOND_ITEM_HIGHER then
			secondTier = math.min(maxTier, tier + 1)
		end
	else
		local lossChance = reduceTierLoss and Forge.tierLossChance or 100
		if roll("tierLoss", 1, 100) <= lossChance then
			if tier > 0 then
				secondTier = tier - 1
			end
		else
			bonus = Forge.BONUS_SECOND_ITEM_UNCHANGED
			secondTier = tier
		end
	end

	local paidDust = bonus == Forge.BONUS_DUST_KEPT and 0 or Forge.fusionDust
	local paidCores = bonus == Forge.BONUS_CORES_KEPT and 0 or cores
	local paidGold = bonus == Forge.BONUS_GOLD_KEPT and 0 or gold
	Forge.setDust(player, Forge.getDust(player) - paidDust)
	removeItem(player, Forge.getCoreId(), paidCores)
	if paidGold > 0 then
		player:removeTotalMoney(paidGold)
	end

	first:setTier(resultTier)
	first:moveTo(chest)
	if secondTier then
		second:setTier(secondTier)
		second:moveTo(chest)
	else
		second:remove()
	end

	sendResult(player, Forge.ACTION_FUSION, success, clientId, tier, clientId, resultTier, bonus,
		{cores = cores, clientId = clientId, tier = secondTier or 0})

	local description
	if success then
		description = string.format("Successful fusion of two %s into %s. %s", describeItem(clientId, tier),
			describeItem(clientId, resultTier), invested(paidCores, paidDust, paidGold))
	else
		description = string.format("Unsuccessful fusion of two %s. %s", describeItem(clientId, tier),
			invested(paidCores, paidDust, paidGold))
	end
	addHistory(player, Forge.ACTION_FUSION, description, success, bonus)
	Forge.open(player)
end

function Forge.transfer(player, donorClientId, donorTier, receiverClientId)
	if donorTier < 2 then
		return close(player, "Only items of tier 2 or higher can give their tier.")
	end

	local donors = findItems(player, donorClientId, donorTier, 1)
	local receivers = findItems(player, receiverClientId, 0, 1)
	if not donors or not receivers or donors[1] == receivers[1] then
		return close(player, "You do not have these items.")
	end

	local donor, receiver = donors[1], receivers[1]
	local classification = classificationOf(donor)
	if classificationOf(receiver) ~= classification or donorTier > Forge.getMaxTier(classification) then
		return close(player, "The tier cannot be transferred to this item.")
	end

	local gold = Forge.prices[classification][donorTier][1]
	local cores = Forge.prices[classification][donorTier - 1][2]
	if Forge.getDust(player) < Forge.transferDust then
		return close(player, "You do not have enough dust.")
	elseif Forge.getCores(player) < cores then
		return close(player, "You do not have enough exalted cores.")
	elseif player:getTotalMoney() < gold then
		return close(player, "You do not have enough money.")
	end

	local chest = addChest(player)
	if not chest then
		return close(player, "You need a free slot in your backpack for the exaltation chest.")
	end

	Forge.setDust(player, Forge.getDust(player) - Forge.transferDust)
	removeItem(player, Forge.getCoreId(), cores)
	player:removeTotalMoney(gold)

	donor:remove()
	receiver:setTier(donorTier - 1)
	receiver:moveTo(chest)

	sendResult(player, Forge.ACTION_TRANSFER, true, donorClientId, donorTier, receiverClientId, donorTier - 1,
		Forge.BONUS_NONE)
	addHistory(player, Forge.ACTION_TRANSFER, string.format("Transferred the tier of %s to %s. %s",
		describeItem(donorClientId, donorTier), describeItem(receiverClientId, donorTier - 1),
		invested(cores, Forge.transferDust, gold)), true, Forge.BONUS_NONE)
	Forge.open(player)
end

function Forge.convert(player, action)
	local description
	if action == Forge.ACTION_DUST_TO_SLIVERS then
		local cost = Forge.dustPerSliver * Forge.sliversPerConversion
		if Forge.getDust(player) < cost then
			return close(player, "You do not have enough dust.")
		elseif not player:addItem(Forge.getSliverId(), Forge.sliversPerConversion, false) then
			return close(player, "You do not have enough room for the slivers.")
		end
		Forge.setDust(player, Forge.getDust(player) - cost)
		description = string.format("Converted %d dust to %d slivers.", cost, Forge.sliversPerConversion)
	elseif action == Forge.ACTION_SLIVERS_TO_CORE then
		if Forge.getSlivers(player) < Forge.sliversPerCore then
			return close(player, "You do not have enough slivers.")
		elseif not player:addItem(Forge.getCoreId(), 1, false) then
			return close(player, "You do not have enough room for the exalted core.")
		end
		removeItem(player, Forge.getSliverId(), Forge.sliversPerCore)
		description = string.format("Converted %d slivers to 1 exalted core.", Forge.sliversPerCore)
	elseif action == Forge.ACTION_INCREASE_DUST_LIMIT then
		local limit = Forge.getDustLimit(player)
		local cost = limit - Forge.dustLimitCostOffset
		if limit >= Forge.maxDustLimit then
			return close(player, "Your dust limit is already at its maximum.")
		elseif Forge.getDust(player) < cost then
			return close(player, "You do not have enough dust.")
		end
		Forge.setDust(player, Forge.getDust(player) - cost)
		player:setStorageValue(PlayerStorageKeys.forgeDustLimit, limit + 1)
		description = string.format("Spent %d dust to increase the dust limit to %d.", cost, limit + 1)
	else
		return
	end

	addHistory(player, Forge.ACTION_DUST_TO_SLIVERS, description, true, Forge.BONUS_NONE)
	Forge.sendClasses(player)
	Forge.sendBalances(player)
end
