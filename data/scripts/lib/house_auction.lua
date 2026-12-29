-- House auctions, moving out and house transfers from the Cyclopedia.
--
-- The auction uses the bid columns that websites use too: `highest_bidder` and `bid`, their highest bid, are the
-- maximum the bidder is willing to pay, and `last_bid` is what the house costs at the moment. A house goes for one
-- gold coin more than the second highest maximum. Nothing is taken from the bank before the auction ends; the
-- winner then pays from it, and the house stays free if the money is not there.

HouseAuction = {
	duration = 7 * 24 * 60 * 60,
	maxBid = 0x7FFFFFFF, -- the bid columns are signed 32-bit integers

	STATE_AVAILABLE = 0,
	STATE_RENTED = 2,
	STATE_TRANSFER = 3,
	STATE_MOVE_OUT = 4,

	ACTION_LIST = 0,
	ACTION_BID = 1,
	ACTION_MOVE_OUT = 2,
	ACTION_TRANSFER = 3,
	ACTION_CANCEL_MOVE_OUT = 4,
	ACTION_CANCEL_TRANSFER = 5,
	ACTION_ACCEPT_TRANSFER = 6,
	ACTION_REJECT_TRANSFER = 7,

	-- results of a bid
	BID_SUCCESS = 0,
	BID_LOWER = 1, -- someone else's maximum is higher
	BID_NO_VOCATION = 3,
	BID_PREMIUM = 5,
	BID_ONLY_ONE = 7,
	BID_NOT_ENOUGH_MONEY = 17,
	BID_INTERNAL = 24,

	-- results of moving out, transfers and cancelling them
	TRANSFER_SUCCESS = 0,
	TRANSFER_NOT_OWNER = 2,
	TRANSFER_NO_CHARACTER = 4,
	TRANSFER_PREMIUM = 7,
	TRANSFER_NO_VOCATION = 16,
	TRANSFER_ALREADY_OWNER = 19,
	TRANSFER_ONLY_ONE = 25,
	TRANSFER_INTERNAL = 32,

	-- results of accepting a transfer
	ACCEPT_SUCCESS = 0,
	ACCEPT_NOT_NEW_OWNER = 2,
	ACCEPT_ALREADY_BID = 3,
	ACCEPT_ALREADY_ACCEPTED = 7,
	ACCEPT_NO_VOCATION = 8,
	ACCEPT_PREMIUM = 9,
	ACCEPT_NOT_ENOUGH_MONEY = 15,
	ACCEPT_INTERNAL = 19,
}

local COLUMNS = {"id", "owner", "bid", "bid_end", "last_bid", "highest_bidder", "move_out", "transfer_to",
	"transfer_price", "transfer_end", "transfer_accepted"}
local SELECT = "SELECT `h`.`" .. table.concat(COLUMNS, "`, `h`.`") .. "` FROM `houses` `h`"
-- the same with the names of the owner, the highest bidder and the new owner of a transfer
local SELECT_NAMES = "SELECT `h`.`" .. table.concat(COLUMNS, "`, `h`.`") .. "`, `o`.`name` AS `owner_name`, " ..
	"`b`.`name` AS `bidder_name`, `t`.`name` AS `transfer_name` FROM `houses` `h` " ..
	"LEFT JOIN `players` `o` ON `o`.`id` = `h`.`owner` LEFT JOIN `players` `b` ON `b`.`id` = `h`.`highest_bidder` " ..
	"LEFT JOIN `players` `t` ON `t`.`id` = `h`.`transfer_to`"

local function queryRows(where, withNames)
	local rows = {}
	local resultId = db.storeQuery((withNames and SELECT_NAMES or SELECT) .. " WHERE " .. where)
	if resultId then
		repeat
			local row = {}
			for _, column in ipairs(COLUMNS) do
				row[column] = result.getNumber(resultId, column)
			end
			if withNames then
				row.owner_name = result.getString(resultId, "owner_name")
				row.bidder_name = result.getString(resultId, "bidder_name")
				row.transfer_name = result.getString(resultId, "transfer_name")
			end
			rows[#rows + 1] = row
		until not result.next(resultId)
		result.free(resultId)
	end
	return rows
end

local function getRow(houseId)
	return queryRows("`h`.`id` = " .. houseId)[1]
end

local function getHouseByClientId(clientId)
	for _, house in ipairs(Game.getHouses()) do
		if house:getClientId() == clientId then
			return house
		end
	end
	return nil
end

function HouseAuction.getState(row)
	if row.owner == 0 then
		return HouseAuction.STATE_AVAILABLE
	elseif row.transfer_to ~= 0 then
		return HouseAuction.STATE_TRANSFER
	elseif row.move_out ~= 0 then
		return HouseAuction.STATE_MOVE_OUT
	end
	return HouseAuction.STATE_RENTED
end

local function holds(row, guid)
	return row.owner == guid or row.highest_bidder == guid or (row.transfer_to == guid and row.transfer_accepted ~= 0)
end

-- whether a character may own one more house: with a vocation, premium, and no house, highest bid or accepted transfer;
-- held, if given, are the ids of the houses the character holds
local function checkNewOwner(guid, hasVocation, isPremium, houseId, held)
	if not hasVocation then
		return "vocation"
	elseif not isPremium then
		return "premium"
	end

	if not held then
		held = {}
		for _, row in ipairs(queryRows(string.format(
				"`owner` = %d OR `highest_bidder` = %d OR (`transfer_to` = %d AND `transfer_accepted` = 1)", guid, guid,
				guid))) do
			held[#held + 1] = row.id
		end
	end
	for _, id in ipairs(held) do
		if id ~= houseId then
			return "house"
		end
	end
	return nil
end

local function playerCheck(player, houseId, held)
	return checkNewOwner(player:getGuid(), player:getVocation():getId() ~= VOCATION_NONE, player:isPremium(), houseId,
		held)
end

local function offlineCheck(guid, houseId)
	local resultId = db.storeQuery("SELECT `p`.`vocation`, `a`.`premium_ends_at` FROM `players` `p` INNER JOIN " ..
		"`accounts` `a` ON `a`.`id` = `p`.`account_id` WHERE `p`.`id` = " .. guid)
	if not resultId then
		return "character"
	end

	local vocation = result.getNumber(resultId, "vocation")
	local premium = result.getNumber(resultId, "premium_ends_at") > os.time() or
		configManager.getBoolean(configKeys.FREE_PREMIUM)
	result.free(resultId)
	return checkNewOwner(guid, vocation ~= VOCATION_NONE, premium, houseId)
end

local bidErrors = {
	vocation = HouseAuction.BID_NO_VOCATION,
	premium = HouseAuction.BID_PREMIUM,
	house = HouseAuction.BID_ONLY_ONE,
}

local function bidError(player, row, held)
	if row.highest_bidder == player:getGuid() then
		return HouseAuction.BID_SUCCESS
	end

	local problem = playerCheck(player, row.id, held)
	return problem and bidErrors[problem] or HouseAuction.BID_SUCCESS
end

-- sending

local function sendResult(player, house, action, code)
	local msg = NetworkMessage()
	msg:addByte(0xC3)
	msg:addU32(house:getClientId())
	msg:addByte(action)
	if action == HouseAuction.ACTION_BID then
		msg:addByte(0x00)
	end
	msg:addByte(code)
	msg:sendToPlayer(player)
end

local function addHouse(msg, player, house, row, held)
	local guid = player:getGuid()
	local state = HouseAuction.getState(row)
	msg:addU32(house:getClientId())
	msg:addByte(0x01) -- not under renovation
	msg:addByte(state)

	if state == HouseAuction.STATE_AVAILABLE then
		local isBidder = row.highest_bidder == guid and row.highest_bidder ~= 0
		local bidderName = row.highest_bidder ~= 0 and row.bidder_name or ""
		msg:addString(bidderName)
		msg:addByte(isBidder and 0x01 or 0x00)
		msg:addByte(bidError(player, row, held))
		if bidderName ~= "" then
			msg:addU32(row.bid_end)
			msg:addU64(row.last_bid)
			if isBidder then
				msg:addU64(row.bid)
			end
		end
		return
	end

	local isOwner = row.owner == guid
	msg:addString(row.owner_name)
	msg:addU32(house:getPaidUntil())
	msg:addByte(isOwner and 0x01 or 0x00)

	if state == HouseAuction.STATE_RENTED then
		if isOwner then
			msg:addByte(0x00) -- can move out
			msg:addByte(0x00) -- can transfer
		end
	elseif state == HouseAuction.STATE_TRANSFER then
		if isOwner then
			msg:addByte(0x00)
			msg:addByte(0x00)
		end
		local isNewOwner = row.transfer_to == guid
		msg:addU32(row.transfer_end)
		msg:addString(row.transfer_name)
		msg:addByte(0x00)
		msg:addU64(row.transfer_price)
		msg:addByte(isNewOwner and 0x01 or 0x00)
		if isNewOwner then
			msg:addByte(row.transfer_accepted ~= 0 and HouseAuction.ACCEPT_ALREADY_ACCEPTED or HouseAuction.ACCEPT_SUCCESS)
			msg:addByte(0x00) -- can reject
		end
		if isOwner then
			msg:addByte(0x00) -- can cancel
		end
	elseif state == HouseAuction.STATE_MOVE_OUT then
		if isOwner then
			msg:addByte(0x00)
			msg:addByte(0x00)
			msg:addU32(row.move_out)
			msg:addByte(0x00) -- can cancel
		else
			msg:addU32(row.move_out)
		end
	end
end

-- The houses of a town, or with an empty town name the houses the player owns, bids on or is to take over. Both
-- come from one query, whose rows also tell which houses the player holds.
function HouseAuction.sendList(player, townName)
	local guid = player:getGuid()
	local houses = {}
	local rows
	if townName == "" then
		rows = queryRows(string.format("`h`.`owner` = %d OR `h`.`highest_bidder` = %d OR `h`.`transfer_to` = %d", guid,
			guid, guid), true)
		for _, row in ipairs(rows) do
			local house = House(row.id)
			if house then
				houses[#houses + 1] = {house, row}
			end
		end
	else
		rows = queryRows("1", true)
		local byId = {}
		for _, row in ipairs(rows) do
			byId[row.id] = row
		end
		for _, house in ipairs(Game.getHouses()) do
			local row = byId[house:getId()]
			local town = house:getTown()
			if row and town and town:getName() == townName then
				houses[#houses + 1] = {house, row}
			end
		end
	end

	local held = {}
	for _, row in ipairs(rows) do
		if holds(row, guid) then
			held[#held + 1] = row.id
		end
	end

	local msg = NetworkMessage()
	msg:addByte(0xC7)
	msg:addU16(#houses)
	for _, entry in ipairs(houses) do
		addHouse(msg, player, entry[1], entry[2], held)
	end
	msg:sendToPlayer(player)
end

-- actions; each returns the result code

function HouseAuction.bid(player, house, amount)
	local row = getRow(house:getId())
	if not row or row.owner ~= 0 or (row.highest_bidder ~= 0 and row.bid_end ~= 0 and row.bid_end <= os.time()) then
		return HouseAuction.BID_INTERNAL
	end

	local problem = bidError(player, row)
	if problem ~= HouseAuction.BID_SUCCESS then
		return problem
	end

	amount = math.min(amount, HouseAuction.maxBid)
	if player:getBankBalance() < amount + house:getRent() then
		return HouseAuction.BID_NOT_ENOUGH_MONEY
	end

	local guid = player:getGuid()
	if row.highest_bidder == 0 then
		db.query(string.format(
			"UPDATE `houses` SET `highest_bidder` = %d, `bid` = %d, `last_bid` = 0, `bid_end` = %d WHERE `id` = %d",
			guid, amount, os.time() + HouseAuction.duration, row.id))
		return HouseAuction.BID_SUCCESS
	end

	if amount <= row.last_bid then
		return HouseAuction.BID_LOWER
	end

	if row.highest_bidder == guid then
		db.query(string.format("UPDATE `houses` SET `bid` = %d WHERE `id` = %d", amount, row.id))
		return HouseAuction.BID_SUCCESS
	end

	if amount <= row.bid then
		db.query(string.format("UPDATE `houses` SET `last_bid` = %d WHERE `id` = %d", amount, row.id))
		return HouseAuction.BID_LOWER
	end

	db.query(string.format("UPDATE `houses` SET `highest_bidder` = %d, `bid` = %d, `last_bid` = %d WHERE `id` = %d",
		guid, amount, row.bid + 1, row.id))
	return HouseAuction.BID_SUCCESS
end

local function ownedRow(player, house)
	local row = getRow(house:getId())
	if not row or row.owner == 0 or row.owner ~= player:getGuid() then
		return nil
	end
	return row
end

function HouseAuction.moveOut(player, house, timestamp)
	local row = ownedRow(player, house)
	if not row then
		return HouseAuction.TRANSFER_NOT_OWNER
	elseif HouseAuction.getState(row) ~= HouseAuction.STATE_RENTED then
		return HouseAuction.TRANSFER_INTERNAL
	end

	db.query(string.format("UPDATE `houses` SET `move_out` = %d WHERE `id` = %d", math.max(timestamp, os.time()), row.id))
	return HouseAuction.TRANSFER_SUCCESS
end

function HouseAuction.cancelMoveOut(player, house)
	local row = ownedRow(player, house)
	if not row then
		return HouseAuction.TRANSFER_NOT_OWNER
	elseif HouseAuction.getState(row) ~= HouseAuction.STATE_MOVE_OUT then
		return HouseAuction.TRANSFER_INTERNAL
	end

	db.query("UPDATE `houses` SET `move_out` = 0 WHERE `id` = " .. row.id)
	return HouseAuction.TRANSFER_SUCCESS
end

local transferErrors = {
	character = HouseAuction.TRANSFER_NO_CHARACTER,
	vocation = HouseAuction.TRANSFER_NO_VOCATION,
	premium = HouseAuction.TRANSFER_PREMIUM,
	house = HouseAuction.TRANSFER_ONLY_ONE,
}

function HouseAuction.transfer(player, house, timestamp, newOwnerName, price)
	local row = ownedRow(player, house)
	if not row then
		return HouseAuction.TRANSFER_NOT_OWNER
	elseif HouseAuction.getState(row) ~= HouseAuction.STATE_RENTED then
		return HouseAuction.TRANSFER_INTERNAL
	end

	local guid = getPlayerGUIDByName(newOwnerName)
	if not guid or guid == 0 then
		return HouseAuction.TRANSFER_NO_CHARACTER
	elseif guid == row.owner then
		return HouseAuction.TRANSFER_ALREADY_OWNER
	end

	local problem = offlineCheck(guid, row.id)
	if problem then
		return transferErrors[problem]
	end

	db.query(string.format(
		"UPDATE `houses` SET `transfer_to` = %d, `transfer_price` = %d, `transfer_end` = %d, `transfer_accepted` = 0 WHERE `id` = %d",
		guid, math.min(price, HouseAuction.maxBid), math.max(timestamp, os.time()), row.id))
	return HouseAuction.TRANSFER_SUCCESS
end

local function clearTransfer(houseId)
	db.query("UPDATE `houses` SET `transfer_to` = 0, `transfer_price` = 0, `transfer_end` = 0, `transfer_accepted` = 0 " ..
		"WHERE `id` = " .. houseId)
end

function HouseAuction.cancelTransfer(player, house)
	local row = ownedRow(player, house)
	if not row then
		return HouseAuction.TRANSFER_NOT_OWNER
	elseif HouseAuction.getState(row) ~= HouseAuction.STATE_TRANSFER then
		return HouseAuction.TRANSFER_INTERNAL
	end

	clearTransfer(row.id)
	return HouseAuction.TRANSFER_SUCCESS
end

local acceptErrors = {
	vocation = HouseAuction.ACCEPT_NO_VOCATION,
	premium = HouseAuction.ACCEPT_PREMIUM,
	house = HouseAuction.ACCEPT_ALREADY_BID,
}

function HouseAuction.acceptTransfer(player, house)
	local row = getRow(house:getId())
	if not row or row.transfer_to == 0 or row.transfer_to ~= player:getGuid() then
		return HouseAuction.ACCEPT_NOT_NEW_OWNER
	elseif row.transfer_accepted ~= 0 then
		return HouseAuction.ACCEPT_ALREADY_ACCEPTED
	end

	local problem = playerCheck(player, row.id)
	if problem then
		return acceptErrors[problem]
	elseif player:getBankBalance() < row.transfer_price then
		return HouseAuction.ACCEPT_NOT_ENOUGH_MONEY
	end

	db.query("UPDATE `houses` SET `transfer_accepted` = 1 WHERE `id` = " .. row.id)
	return HouseAuction.ACCEPT_SUCCESS
end

function HouseAuction.rejectTransfer(player, house)
	local row = getRow(house:getId())
	if not row or row.transfer_to == 0 or row.transfer_to ~= player:getGuid() then
		return HouseAuction.TRANSFER_NOT_OWNER
	end

	clearTransfer(row.id)
	return HouseAuction.TRANSFER_SUCCESS
end

-- Takes amount from the bank of a character, online or not. Returns whether they had it.
local function pay(guid, amount)
	local paid = false
	Game.withPlayer(guid, function(player)
		if player:getBankBalance() < amount then
			return false
		end
		player:setBankBalance(player:getBankBalance() - amount)
		paid = true
	end)
	return paid
end

local function receive(guid, amount)
	Game.withPlayer(guid, function(player)
		player:setBankBalance(player:getBankBalance() + amount)
	end)
end

-- The server writes the rows of houses only when it saves; until then a new map has none to bid on.
function HouseAuction.addMissingHouses()
	local known = {}
	local resultId = db.storeQuery("SELECT `id` FROM `houses`")
	if resultId then
		repeat
			known[result.getNumber(resultId, "id")] = true
		until not result.next(resultId)
		result.free(resultId)
	end

	for _, house in ipairs(Game.getHouses()) do
		if not known[house:getId()] then
			local town = house:getTown()
			db.query(string.format(
				"INSERT INTO `houses` (`id`, `owner`, `name`, `town_id`, `rent`, `size`, `beds`) VALUES (%d, %d, %s, %d, %d, %d, %d)",
				house:getId(), house:getOwnerGuid(), db.escapeString(house:getName()), town and town:getId() or 0,
				house:getRent(), house:getTileCount(), house:getBedCount()))
		end
	end
end

-- Ends the auctions, moves and transfers whose time has come.
function HouseAuction.process()
	local now = os.time()

	for _, row in ipairs(queryRows("`owner` = 0 AND `highest_bidder` != 0 AND `bid_end` != 0 AND `bid_end` <= " .. now)) do
		local house = House(row.id)
		if house then
			-- the bidder may have got another house since, or lost premium
			if not offlineCheck(row.highest_bidder, row.id) and pay(row.highest_bidder, row.last_bid) then
				house:setOwnerGuid(row.highest_bidder)
			end
			db.query("UPDATE `houses` SET `last_bid` = 0, `bid_end` = 0, `highest_bidder` = 0, `bid` = 0 WHERE `id` = " .. row.id)
		end
	end

	for _, row in ipairs(queryRows("`owner` != 0 AND `move_out` != 0 AND `move_out` <= " .. now)) do
		local house = House(row.id)
		if house then
			house:setOwnerGuid(0)
			db.query("UPDATE `houses` SET `move_out` = 0 WHERE `id` = " .. row.id)
		end
	end

	for _, row in ipairs(queryRows("`owner` != 0 AND `transfer_to` != 0 AND `transfer_end` <= " .. now)) do
		local house = House(row.id)
		if house then
			if row.transfer_accepted ~= 0 and not offlineCheck(row.transfer_to, row.id) and
					pay(row.transfer_to, row.transfer_price) then
				receive(row.owner, row.transfer_price)
				house:setOwnerGuid(row.transfer_to)
			end
			clearTransfer(row.id)
		end
	end
end

local actions = {
	[HouseAuction.ACTION_MOVE_OUT] = function(player, house, msg)
		return HouseAuction.moveOut(player, house, msg:getU32())
	end,
	[HouseAuction.ACTION_TRANSFER] = function(player, house, msg)
		local timestamp = msg:getU32()
		local name = msg:getString()
		return HouseAuction.transfer(player, house, timestamp, name, msg:getU64())
	end,
	[HouseAuction.ACTION_CANCEL_MOVE_OUT] = HouseAuction.cancelMoveOut,
	[HouseAuction.ACTION_CANCEL_TRANSFER] = HouseAuction.cancelTransfer,
	[HouseAuction.ACTION_ACCEPT_TRANSFER] = HouseAuction.acceptTransfer,
	[HouseAuction.ACTION_REJECT_TRANSFER] = HouseAuction.rejectTransfer,
}

function HouseAuction.onRequest(player, msg)
	local action = msg:getByte()
	if action == HouseAuction.ACTION_LIST then
		HouseAuction.sendList(player, msg:getString())
		return
	end

	local house = getHouseByClientId(msg:getU32())
	if not house then
		return
	end

	if action == HouseAuction.ACTION_BID then
		local code = HouseAuction.bid(player, house, msg:getU64())
		sendResult(player, house, action, code)
		local town = house:getTown()
		HouseAuction.sendList(player, town and town:getName() or "")
		return
	end

	local handler = actions[action]
	if handler then
		local code = handler(player, house, msg)
		sendResult(player, house, action, code)
		HouseAuction.sendList(player, "")
	end
end
