-- The blessing dialog, opened with the button above the amulet slot.

local HISTORY_ENTRIES = 50

-- like Player::isPromoted: the vocation has no further promotion
local function isPromoted(player)
	local vocation = player:getVocation()
	return vocation:getId() ~= VOCATION_NONE and not vocation:getPromotion()
end

-- how much less XP a PvP death can cost at most when the fight was unfair
local function getMaxPvpReduction(blessings, promoted)
	local reduction = 80 + 2 * blessings - math.floor(blessings / 3)
	if blessings == 5 then
		reduction = reduction - 1
	end
	return reduction + (promoted and 6 or 0)
end

local function addHistory(player, msg)
	local entries = {}
	local resultId = db.storeQuery(string.format(
		"SELECT `time`, `loss`, `message` FROM `player_blessings_history` WHERE `player_id` = %d ORDER BY `time` DESC, `id` DESC LIMIT %d",
		player:getGuid(), HISTORY_ENTRIES))
	if resultId then
		repeat
			entries[#entries + 1] = {
				time = result.getNumber(resultId, "time"),
				loss = result.getNumber(resultId, "loss") ~= 0,
				message = result.getString(resultId, "message"),
			}
		until not result.next(resultId)
		result.free(resultId)
	end

	msg:addByte(#entries)
	for _, entry in ipairs(entries) do
		msg:addU32(entry.time)
		msg:addByte(entry.loss and 1 or 0) -- shown in red
		msg:addString(entry.message)
	end
end

local handler = PacketHandler(0xCF)

function handler.onReceive(player)
	local msg = NetworkMessage()
	msg:addByte(0x9B)

	msg:addByte(#Blessings.clientOrder)
	for _, blessing in ipairs(Blessings.clientOrder) do
		msg:addU16(Blessings.list[blessing].clientFlag)
		msg:addByte(player:getBlessingCharges(blessing))
		msg:addByte(0) -- charges bought in the store
	end

	local promoted = isPromoted(player)
	local blessings = player:getProtectingBlessings()
	local reduction = blessings * 8 + (promoted and 30 or 0)
	msg:addByte(player:isPremium() and 1 or 0)
	msg:addByte(promoted and 30 or 0) -- the reduction of the death penalty for being promoted
	msg:addByte(reduction) -- less XP lost on a PvP death, at least
	msg:addByte(getMaxPvpReduction(blessings, promoted)) -- and at most, in an unfair fight
	msg:addByte(reduction) -- less XP lost on a PvE death

	local marked = table.contains({SKULL_RED, SKULL_BLACK}, player:getSkull())
	local amulet = player:getSlotItem(CONST_SLOT_NECKLACE)
	local amuletOfLoss = amulet and amulet:getId() == ITEM_AMULETOFLOSS
	local containerLoss = player:getLossPercent()
	if marked then
		containerLoss = 100
	elseif amuletOfLoss then
		containerLoss = 0
	end
	msg:addByte(containerLoss) -- chance to lose the equipped container
	msg:addByte(marked and 100 or math.floor(containerLoss / 10)) -- and every other item
	msg:addByte(marked and 1 or 0)
	msg:addByte(amuletOfLoss and 1 or 0)

	addHistory(player, msg)
	msg:sendToPlayer(player)
	msg:delete()
end

handler:register()
