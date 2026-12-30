-- The in-game store: offers from StoreCatalogue (store_catalogue.lua) bought with the coins of the account (the coins
-- column of the accounts table), a history of the account's purchases and transfers, and coin transfers to other
-- accounts.
Store = {
	exhaust = 1000, -- milliseconds between two purchases or transfers of a player
	defaultPageSize = 26, -- history entries per page until the client asks for another size
}

local SERVER_COIN_BALANCE = 0xDF
local SERVER_STORE_ERROR = 0xE0
local SERVER_OFFER_DESCRIPTION = 0xEA
local SERVER_COIN_BALANCE_UPDATING = 0xF2
local SERVER_OPEN_STORE = 0xFB
local SERVER_STORE_OFFERS = 0xFC
local SERVER_TRANSACTION_HISTORY = 0xFD
local SERVER_PURCHASE_COMPLETED = 0xFE

STORE_ERROR_PURCHASE = 0
STORE_ERROR_NETWORK = 1
STORE_ERROR_HISTORY = 2
STORE_ERROR_TRANSFER = 3
STORE_ERROR_INFORMATION = 4

STORE_HISTORY_NORMAL = 0
STORE_HISTORY_GIFT = 1
STORE_HISTORY_REFUND = 2

local OFFER_STATE_NONE = 0
local OFFER_STATE_NEW = 1

local DISPLAY_ICON = 0
local DISPLAY_MOUNT = 1
local DISPLAY_OUTFIT = 2
local DISPLAY_ITEM = 3

local REQUEST_HOME = 0
local REQUEST_PREMIUM_BOOST = 1
local REQUEST_CATEGORY = 2
local REQUEST_USEFUL_THINGS = 3
local REQUEST_OFFER = 4
local REQUEST_SEARCH = 5

local SEARCH_RESULTS = 100

local lastAction = {}
local pageSizes = {}

-- coins

function Store.getCoins(accountId)
	local resultId = db.storeQuery(string.format("SELECT `coins` FROM `accounts` WHERE `id` = %d", accountId))
	if not resultId then
		return 0
	end

	local coins = result.getNumber(resultId, "coins")
	result.free(resultId)
	return coins
end

function Store.addCoins(accountId, amount)
	return db.query(string.format("UPDATE `accounts` SET `coins` = `coins` + %d WHERE `id` = %d", amount, accountId))
end

function Store.removeCoins(accountId, amount)
	if Store.getCoins(accountId) < amount then
		return false
	end
	return db.query(string.format("UPDATE `accounts` SET `coins` = `coins` - %d WHERE `id` = %d AND `coins` >= %d",
	                              amount, accountId, amount))
end

function Store.addHistory(accountId, mode, description, amount)
	db.asyncQuery(string.format(
		              "INSERT INTO `store_history` (`account_id`, `mode`, `description`, `coin_amount`, `time`) VALUES (%d, %d, %s, %d, %d)",
		              accountId, mode, db.escapeString(description), amount, os.time()))
end

function Player.getCoins(self) return Store.getCoins(self:getAccountId()) end

function Player.addCoins(self, amount)
	Store.addCoins(self:getAccountId(), amount)
	Store.sendBalance(self)
	return true
end

function Player.removeCoins(self, amount)
	if not Store.removeCoins(self:getAccountId(), amount) then
		return false
	end
	Store.sendBalance(self)
	return true
end

-- the catalogue

local index

local function buildIndex()
	index = {categories = {}, offers = {}, children = {}, mounts = {}}
	for _, category in ipairs(StoreCatalogue) do
		index.categories[category.name] = category
		if category.parent then
			local children = index.children[category.parent] or {}
			children[#children + 1] = category
			index.children[category.parent] = children
		end

		-- offers with the same name are one offer with a choice between them
		category.groups = {}
		local groups = {}
		for _, offer in ipairs(category.offers or {}) do
			local group = groups[offer.name]
			if not group then
				group = {name = offer.name, offers = {}}
				groups[offer.name] = group
				category.groups[#category.groups + 1] = group
			end
			group.offers[#group.offers + 1] = offer
			if index.offers[offer.id] then
				print(string.format("[Warning - Store] Offer id %d is not unique.", offer.id))
			end
			index.offers[offer.id] = {offer = offer, category = category}
		end
	end

	for _, mount in ipairs(Game.getMounts()) do
		index.mounts[mount.id] = mount
	end
end

function Store.getCategory(name)
	if not index then
		buildIndex()
	end
	return index.categories[name]
end

function Store.getOffer(id)
	if not index then
		buildIndex()
	end
	local entry = index.offers[id]
	if entry then
		return entry.offer, entry.category
	end
end

-- the groups of a category, or of its subcategories when it has no offers of its own
local function getGroups(category)
	if #category.groups > 0 then
		return category.groups
	end

	local groups = {}
	for _, child in ipairs(index.children[category.name] or {}) do
		for _, group in ipairs(child.groups) do
			groups[#groups + 1] = group
		end
	end
	return groups
end

local function getHomeGroups()
	local groups = {}
	for _, category in ipairs(StoreCatalogue) do
		for _, group in ipairs(category.groups) do
			for _, offer in ipairs(group.offers) do
				if offer.home then
					groups[#groups + 1] = group
					break
				end
			end
		end
	end
	return groups
end

local function getOutfitLookType(player, offer)
	return player:getSex() == PLAYERSEX_FEMALE and offer.outfit.female or offer.outfit.male
end

-- the price of the offer for the player
function Store.getPrice(player, offer)
	if offer.type == "xpboost" then
		-- after the last purchase of the day, the price of the last one
		return XpBoost.getPrice(player) or XpBoost.prices[#XpBoost.prices]
	end
	return offer.price
end

-- why the player can't buy the offer, or nil if they can
function Store.getDisabledReason(player, offer)
	local t = offer.type
	if t == "mount" then
		if not index then
			buildIndex()
		end
		-- a premium mount is never owned without premium time, so it can't be told apart from one not bought yet
		local mount = index.mounts[offer.mount]
		if mount and mount.premium and not player:isPremium() then
			return "You need a premium account to buy this mount."
		elseif player:hasMount(offer.mount) then
			return "You already have this mount."
		end
	elseif t == "outfit" then
		if player:hasOutfit(getOutfitLookType(player, offer), offer.addons or 0) then
			return "You already have this outfit."
		end
	elseif t == "blessing" then
		if player:getBlessingCharges(offer.blessing) + (offer.count or 1) > Blessings.maxCharges then
			return string.format("You can't have more than %d charges of a blessing.", Blessings.maxCharges)
		end
	elseif t == "blessings" then
		for blessing, info in pairs(Blessings.list) do
			if info.type == BLESSING_TYPE_REGULAR and player:getBlessingCharges(blessing) + (offer.count or 1) >
				Blessings.maxCharges then
				return string.format("You can't have more than %d charges of a blessing.", Blessings.maxCharges)
			end
		end
	elseif t == "xpboost" then
		if XpBoost.getTime(player) > 0 then
			return "You already have an active XP boost."
		elseif not XpBoost.getPrice(player) then
			return "You can't buy more XP boosts today."
		end
	elseif t == "wildcards" then
		if not Prey.isEnabled() then
			return "The prey system is not available."
		elseif Prey.getWildcards(player) + offer.count > Prey.maxWildcards then
			return string.format("You can't have more than %d prey wildcards.", Prey.maxWildcards)
		end
	end
	return nil
end

local function deliverItems(player, offer)
	local inbox = player:getStoreInbox()
	if not inbox then
		return false
	end

	local itemType = ItemType(offer.item)
	local count = offer.count or 1
	while count > 0 do
		local amount = itemType:isStackable() and math.min(count, ITEM_STACK_SIZE) or 1
		local item = Game.createItem(offer.item, amount)
		if not item then
			return false
		end

		if offer.storeItem then
			item:setStoreItem(true)
		end
		if inbox:addItemEx(item, INDEX_WHEREEVER, FLAG_NOLIMIT) ~= RETURNVALUE_NOERROR then
			item:remove()
			return false
		end
		count = count - amount
	end
	return true
end

function Store.changeSex(player)
	local oldSex = player:getSex()
	local newSex = oldSex == PLAYERSEX_FEMALE and PLAYERSEX_MALE or PLAYERSEX_FEMALE
	local outfit = player:getOutfit()

	local name
	for _, o in ipairs(Game.getOutfits(oldSex)) do
		if o.lookType == outfit.lookType then
			name = o.name
			break
		end
	end

	player:setSex(newSex)

	-- the same outfit for the other sex if they can wear it, otherwise the first one they can
	local lookType
	for _, o in ipairs(Game.getOutfits(newSex)) do
		if player:canWearOutfit(o.lookType, 0) then
			if o.name == name then
				lookType = o.lookType
				break
			end
			lookType = lookType or o.lookType
		end
	end

	if lookType then
		outfit.lookType = lookType
		if not player:canWearOutfit(lookType, outfit.lookAddons) then
			outfit.lookAddons = 0
		end
		player:setOutfit(outfit)
	end
	return true
end

local function deliver(player, offer)
	local t = offer.type
	if t == "premium" then
		player:addPremiumDays(offer.days)
	elseif t == "item" then
		return deliverItems(player, offer)
	elseif t == "mount" then
		return player:addMount(offer.mount)
	elseif t == "outfit" then
		for _, lookType in pairs(offer.outfit) do
			player:addOutfit(lookType)
			if (offer.addons or 0) > 0 then
				player:addOutfitAddon(lookType, offer.addons)
			end
		end
	elseif t == "blessing" then
		player:addBlessing(offer.blessing, offer.count or 1)
	elseif t == "blessings" then
		for blessing, info in pairs(Blessings.list) do
			if info.type == BLESSING_TYPE_REGULAR then
				player:addBlessing(blessing, offer.count or 1)
			end
		end
	elseif t == "wildcards" then
		Prey.addWildcards(player, offer.count)
	elseif t == "sexchange" then
		return Store.changeSex(player)
	elseif t == "xpboost" then
		return XpBoost.buy(player)
	elseif t == "instantaccess" then
		return DailyReward.addInstantAccess(player, offer.count)
	else
		return false
	end
	return true
end

-- packets to the client

function Store.sendError(player, errorType, message)
	local msg = NetworkMessage()
	msg:addByte(SERVER_STORE_ERROR)
	msg:addByte(errorType)
	msg:addString(message)
	msg:sendToPlayer(player)
end

function Store.sendBalance(player)
	local coins = player:getCoins()
	local msg = NetworkMessage()
	msg:addByte(SERVER_COIN_BALANCE_UPDATING)
	msg:addByte(0x01)

	msg:addByte(SERVER_COIN_BALANCE)
	msg:addByte(0x01)
	msg:addU32(coins) -- coins for purchases
	msg:addU32(coins) -- transferable coins
	msg:addU32(0) -- reserved for character auctions
	msg:addU32(0) -- tournament coins
	msg:sendToPlayer(player)
end

local function sendPurchaseCompleted(player, message)
	local msg = NetworkMessage()
	msg:addByte(SERVER_PURCHASE_COMPLETED)
	msg:addByte(0x00)
	msg:addString(message)
	msg:sendToPlayer(player)
	Store.sendBalance(player)
end

function Store.open(player)
	if not index then
		buildIndex()
	end

	local msg = NetworkMessage()
	msg:addByte(SERVER_OPEN_STORE)
	msg:addU16(#StoreCatalogue)
	for _, category in ipairs(StoreCatalogue) do
		msg:addString(category.name)
		msg:addByte(OFFER_STATE_NONE)
		if category.icon then
			msg:addByte(1)
			msg:addString(category.icon)
		else
			msg:addByte(0)
		end
		msg:addString(category.parent or "")
	end
	msg:sendToPlayer(player)
	Store.sendBalance(player)
end

local function addDisplay(msg, player, offer)
	local t = offer.type
	if t == "mount" then
		msg:addByte(DISPLAY_MOUNT)
		local mount = index.mounts[offer.mount]
		msg:addU16(mount and mount.clientId or 0)
	elseif t == "outfit" then
		local outfit = player:getOutfit()
		msg:addByte(DISPLAY_OUTFIT)
		msg:addU16(getOutfitLookType(player, offer))
		msg:addByte(outfit.lookHead)
		msg:addByte(outfit.lookBody)
		msg:addByte(outfit.lookLegs)
		msg:addByte(outfit.lookFeet)
	elseif t == "item" and not offer.icon then
		msg:addByte(DISPLAY_ITEM)
		msg:addU16(ItemType(offer.item):getClientId())
	else
		msg:addByte(DISPLAY_ICON)
		msg:addString(offer.icon or "")
	end
end

local function addTrailer(msg, offer)
	msg:addByte((offer.type == "mount" or offer.type == "outfit") and 1 or 0) -- can be tried on
	msg:addU16(0) -- collection
	msg:addU16(0) -- popularity
	msg:addU32(0) -- new until
	msg:addByte(0) -- needs configuration
	msg:addU16(0) -- products
end

local function addPrice(msg, player, offer, reasonIndex)
	msg:addU32(offer.id)
	msg:addU16(offer.count or 1)
	msg:addU32(Store.getPrice(player, offer))
	msg:addByte(0) -- coin type: any coins
	if reasonIndex then
		msg:addByte(1)
		msg:addByte(1)
		msg:addU16(reasonIndex)
	else
		msg:addByte(0)
	end
	msg:addByte(offer.new and OFFER_STATE_NEW or OFFER_STATE_NONE)
end

local function sendOffers(player, name, groups, redirectId, kind)
	-- the reasons why offers can't be bought are listed once, the offers refer to them
	local reasons, reasonIndexes, offerReasons = {}, {}, {}
	for _, group in ipairs(groups) do
		for _, offer in ipairs(group.offers) do
			local reason = Store.getDisabledReason(player, offer)
			if reason then
				if not reasonIndexes[reason] then
					reasons[#reasons + 1] = reason
					reasonIndexes[reason] = #reasons - 1
				end
				offerReasons[offer.id] = reasonIndexes[reason]
			end

			if offer.description then
				local msg = NetworkMessage()
				msg:addByte(SERVER_OFFER_DESCRIPTION)
				msg:addU32(offer.id)
				msg:addString(offer.description)
				msg:sendToPlayer(player)
			end
		end
	end

	local msg = NetworkMessage()
	msg:addByte(SERVER_STORE_OFFERS)
	msg:addString(name)
	msg:addU32(redirectId or 0)
	msg:addByte(0) -- sorting
	msg:addByte(0) -- filters
	msg:addU16(0) -- shown filters

	msg:addU16(#reasons)
	for _, reason in ipairs(reasons) do
		msg:addString(reason)
	end

	if kind == "home" then
		-- the home page shows single offers
		local offers = {}
		for _, group in ipairs(groups) do
			for _, offer in ipairs(group.offers) do
				if offer.home then
					offers[#offers + 1] = offer
				end
			end
		end

		msg:addU16(#offers)
		for _, offer in ipairs(offers) do
			msg:addString(offer.name)
			msg:addByte(1)
			addPrice(msg, player, offer, offerReasons[offer.id])
			addDisplay(msg, player, offer)
			addTrailer(msg, offer)
		end
		msg:addByte(0) -- banners
		msg:addByte(0) -- banner delay
		msg:sendToPlayer(player)
		return
	end

	msg:addU16(#groups)
	for _, group in ipairs(groups) do
		msg:addString(group.name)
		msg:addByte(#group.offers)
		for _, offer in ipairs(group.offers) do
			addPrice(msg, player, offer, offerReasons[offer.id])
		end
		addDisplay(msg, player, group.offers[1])
		addTrailer(msg, group.offers[1])
	end

	if kind == "search" then
		msg:addByte(0) -- too many results
	end
	msg:sendToPlayer(player)
end

function Store.sendCategory(player, name, redirectId)
	local category = Store.getCategory(name)
	if category then
		sendOffers(player, category.name, getGroups(category), redirectId)
	end
end

function Store.requestOffers(player, msg)
	if not index then
		buildIndex()
	end

	local request = msg:getByte()
	if request == REQUEST_HOME then
		sendOffers(player, "Home", getHomeGroups(), nil, "home")
	elseif request == REQUEST_PREMIUM_BOOST then
		Store.sendCategory(player, msg:getByte() == 1 and "Boosts" or "Premium Time")
	elseif request == REQUEST_CATEGORY then
		Store.sendCategory(player, msg:getString())
	elseif request == REQUEST_USEFUL_THINGS then
		Store.sendCategory(player, "Useful Things")
	elseif request == REQUEST_OFFER then
		local id = msg:getU32()
		local _, category = Store.getOffer(id)
		if category then
			sendOffers(player, category.name, getGroups(category), id)
		end
	elseif request == REQUEST_SEARCH then
		Store.search(player, msg:getString())
	end
end

function Store.search(player, text)
	text = text:lower()
	local groups = {}
	for _, category in ipairs(StoreCatalogue) do
		for _, group in ipairs(category.groups) do
			if #groups < SEARCH_RESULTS and group.name:lower():find(text, 1, true) then
				groups[#groups + 1] = group
			end
		end
	end
	sendOffers(player, "Search", groups, nil, "search")
end

local function isExhausted(player)
	local now = os.mtime()
	local last = lastAction[player:getGuid()]
	if last and now - last < Store.exhaust then
		return true
	end
	lastAction[player:getGuid()] = now
	return false
end

function Store.buy(player, offerId)
	if isExhausted(player) then
		Store.sendError(player, STORE_ERROR_PURCHASE, "You are exhausted.")
		return false
	end

	local offer = Store.getOffer(offerId)
	if not offer then
		Store.sendError(player, STORE_ERROR_INFORMATION, "This offer is not available.")
		return false
	end

	local reason = Store.getDisabledReason(player, offer)
	if reason then
		Store.sendError(player, STORE_ERROR_PURCHASE, reason)
		return false
	end

	local accountId = player:getAccountId()
	local price = Store.getPrice(player, offer)
	if not Store.removeCoins(accountId, price) then
		Store.sendError(player, STORE_ERROR_PURCHASE, "You don't have enough coins.")
		return false
	end

	local ok, delivered = pcall(deliver, player, offer)
	if not ok or not delivered then
		if not ok then
			print(string.format("[Error - Store] Delivering offer %d to %s failed: %s", offer.id, player:getName(),
			                    tostring(delivered)))
		end
		Store.addCoins(accountId, price)
		Store.sendError(player, STORE_ERROR_PURCHASE, "Your purchase could not be delivered, you have not been charged.")
		Store.sendBalance(player)
		return false
	end

	local name = offer.name
	if offer.type == "item" and (offer.count or 1) > 1 then
		name = string.format("%dx %s", offer.count, offer.name)
	end
	Store.addHistory(accountId, STORE_HISTORY_NORMAL, name, -price)
	sendPurchaseCompleted(player, string.format("You have purchased %s for %d coins.", name, price))
	return true
end

function Store.transfer(player, receiverName, amount)
	if isExhausted(player) then
		Store.sendError(player, STORE_ERROR_TRANSFER, "You are exhausted.")
		return false
	end

	if amount <= 0 then
		Store.sendError(player, STORE_ERROR_TRANSFER, "You have to transfer at least one coin.")
		return false
	end

	local resultId = db.storeQuery(string.format("SELECT `name`, `account_id` FROM `players` WHERE `name` = %s",
	                                             db.escapeString(receiverName)))
	if not resultId then
		Store.sendError(player, STORE_ERROR_TRANSFER, "There is no character with this name.")
		return false
	end

	local name = result.getString(resultId, "name")
	local receiverAccountId = result.getNumber(resultId, "account_id")
	result.free(resultId)

	local accountId = player:getAccountId()
	if receiverAccountId == accountId then
		Store.sendError(player, STORE_ERROR_TRANSFER, "You can't transfer coins to a character of your own account.")
		return false
	end

	if not Store.removeCoins(accountId, amount) then
		Store.sendError(player, STORE_ERROR_TRANSFER, "You don't have this amount of coins.")
		return false
	end

	Store.addCoins(receiverAccountId, amount)
	Store.addHistory(accountId, STORE_HISTORY_NORMAL, string.format("Transferred to %s", name), -amount)
	Store.addHistory(receiverAccountId, STORE_HISTORY_GIFT, string.format("Transferred from %s", player:getName()),
	                 amount)

	local receiver = Player(name)
	if receiver then
		Store.sendBalance(receiver)
	end
	sendPurchaseCompleted(player, string.format("You have transferred %d coins to %s.", amount, name))
	return true
end

function Store.sendHistory(player, page, pageSize)
	pageSize = math.max(1, pageSize or pageSizes[player:getGuid()] or Store.defaultPageSize)
	pageSizes[player:getGuid()] = pageSize

	local accountId = player:getAccountId()
	local total = 0
	local resultId = db.storeQuery(string.format("SELECT COUNT(*) AS `total` FROM `store_history` WHERE `account_id` = %d",
	                                             accountId))
	if resultId then
		total = result.getNumber(resultId, "total")
		result.free(resultId)
	end

	if total == 0 then
		Store.sendError(player, STORE_ERROR_HISTORY, "You don't have any entries yet.")
		return
	end

	local pages = math.ceil(total / pageSize)
	page = math.max(0, math.min(page, pages - 1))

	local entries = {}
	resultId = db.storeQuery(string.format(
		                         "SELECT `mode`, `description`, `coin_amount`, `time` FROM `store_history` WHERE `account_id` = %d ORDER BY `id` DESC LIMIT %d OFFSET %d",
		                         accountId, pageSize, page * pageSize))
	if resultId then
		repeat
			entries[#entries + 1] = {
				mode = result.getNumber(resultId, "mode"),
				description = result.getString(resultId, "description"),
				amount = result.getNumber(resultId, "coin_amount"),
				time = result.getNumber(resultId, "time"),
			}
		until not result.next(resultId)
		result.free(resultId)
	end

	local msg = NetworkMessage()
	msg:addByte(SERVER_TRANSACTION_HISTORY)
	msg:addU32(page)
	msg:addU32(pages)
	msg:addByte(#entries)
	for _, entry in ipairs(entries) do
		msg:addU32(0) -- transaction id
		msg:addU32(entry.time)
		msg:addByte(entry.mode)
		msg:addU32(entry.amount < 0 and entry.amount + 2 ^ 32 or entry.amount)
		msg:addByte(0) -- coin type
		msg:addString(entry.description)
		msg:addByte(0) -- details
	end
	msg:sendToPlayer(player)
end

function Store.forget(player)
	lastAction[player:getGuid()] = nil
	pageSizes[player:getGuid()] = nil
end
