-- The daily reward: once a day a player collects a reward at a reward shrine, or anywhere with an instant reward
-- access from the store. The rewards follow a week of seven rewards, and the days in a row with a reward (the streak)
-- give bonuses in resting areas, the protection zones. A day without a reward ends the streak, unless a joker is used
-- for it; players get a joker every month, up to three.
DailyReward = {
	resetHour = 10, -- the hour (server time) when the next day begins, the server save
	maxJokers = 3,
	historySize = 15,

	-- the rewards of the week: count is for free and premium accounts, of the items to choose from, of the prey
	-- wildcards, or of the minutes of XP boost
	rewards = {
		{type = "items", count = {5, 10}},
		{type = "items", count = {5, 10}},
		{type = "wildcards", count = {1, 2}},
		{type = "items", count = {10, 20}},
		{type = "wildcards", count = {1, 2}},
		{type = "items", count = {10, 20}},
		{type = "xpboost", count = {10, 30}},
	},

	-- the bonuses in resting areas, from a streak of that many days
	bonuses = {
		{streak = 2, name = "Hit Point Regeneration"},
		{streak = 3, name = "Mana Regeneration"},
		{streak = 4, name = "Stamina Regeneration"},
		{streak = 5, name = "Double Hit Point Regeneration"},
		{streak = 6, name = "Double Mana Regeneration"},
		{streak = 7, name = "Soul Points Regeneration"},
	},
	staminaRegeneration = {3, 6}, -- minutes for a minute of stamina, below and above 39 hours of stamina
}

local RUNES = {
	2316, 2274, 2291, 2266, 2310, 2262, 2277, 2313, 2305, 2301, 2303, 2302, 2304, 2271, 2265, 2293, 2286, 2289,
	2308, 2288, 2268, 2315,
}

local function withRunes(potions, extra)
	local items = {}
	for _, list in ipairs({potions, RUNES, extra or {}}) do
		for _, id in ipairs(list) do
			items[#items + 1] = id
		end
	end
	return items
end

-- the items to choose from, by the client id of the base vocation
DailyReward.items = {
	[0] = {7618, 7620},
	[1] = withRunes({7618, 7588, 7591, 8473, 26031, 7620}), -- knight
	[2] = withRunes({7618, 7588, 7620, 7589, 8472, 26030}), -- paladin
	[3] = withRunes({7618, 7620, 7589, 7590, 26029}), -- sorcerer
	[4] = withRunes({7618, 7620, 7589, 7590, 26029}, {2269}), -- druid
}

local SERVER_RESTING_AREA = 0xA9
local SERVER_COLLECTION_STATE = 0xDE
local SERVER_REWARD_WALL = 0xE2
local SERVER_REWARDS = 0xE4
local SERVER_HISTORY = 0xE5
local SERVER_ERROR = 0xED

local COLLECTION_STATE_COLLECTED = 0
local COLLECTION_STATE_NOT_COLLECTED = 1

local REWARD_CHOICE = 1
local REWARD_BUNDLE = 2
local BUNDLE_WILDCARDS = 2
local BUNDLE_XP_BOOST = 3

local atShrine = {}
local resting = {}

local function storage(player, key) return math.max(0, player:getStorageValue(PlayerStorageKeys[key])) end

local function setStorage(player, key, value) player:setStorageValue(PlayerStorageKeys[key], value) end

-- days since 1970-01-01 by the local calendar date, counted from the reset hour, the same number for the whole day
function DailyReward.getDay(time)
	local t = os.date("*t", time or os.time())
	local year = t.month <= 2 and t.year - 1 or t.year
	local era = math.floor(year / 400)
	local yearOfEra = year - era * 400
	local dayOfYear = math.floor((153 * ((t.month + 9) % 12) + 2) / 5) + t.day - 1
	local day = era * 146097 + yearOfEra * 365 + math.floor(yearOfEra / 4) - math.floor(yearOfEra / 100) + dayOfYear - 719468
	return t.hour < DailyReward.resetHour and day - 1 or day
end

-- the time when the next day begins
function DailyReward.getNextDayTime()
	local now = os.time()
	local t = os.date("*t", now)
	local reset = os.time({year = t.year, month = t.month, day = t.day, hour = DailyReward.resetHour})
	if reset <= now then
		reset = os.time({year = t.year, month = t.month, day = t.day + 1, hour = DailyReward.resetHour})
	end
	return reset
end

function DailyReward.getStreak(player) return storage(player, "dailyRewardStreak") end

function DailyReward.getJokers(player) return storage(player, "dailyRewardJokers") end

function DailyReward.getInstantAccess(player) return storage(player, "dailyRewardInstantAccess") end

function DailyReward.isCollected(player)
	return player:getStorageValue(PlayerStorageKeys.dailyRewardLastClaim) == DailyReward.getDay()
end

function DailyReward.getReward(player)
	local reward = DailyReward.rewards[storage(player, "dailyRewardDay") % #DailyReward.rewards + 1]
	return reward, reward.count[player:isPremium() and 2 or 1]
end

local function sendResources(player)
	player:sendResourceBalance(RESOURCE_DAILYREWARD_STREAK, DailyReward.getInstantAccess(player))
	player:sendResourceBalance(RESOURCE_DAILYREWARD_JOKERS, DailyReward.getJokers(player))
end

function DailyReward.addInstantAccess(player, count)
	setStorage(player, "dailyRewardInstantAccess", DailyReward.getInstantAccess(player) + count)
	sendResources(player)
	return true
end

local function sendError(player, message)
	local msg = NetworkMessage()
	msg:addByte(SERVER_ERROR)
	msg:addByte(0)
	msg:addString(message)
	msg:sendToPlayer(player)
end

local function sendCollectionState(player)
	local msg = NetworkMessage()
	msg:addByte(SERVER_COLLECTION_STATE)
	msg:addByte(DailyReward.isCollected(player) and COLLECTION_STATE_COLLECTED or COLLECTION_STATE_NOT_COLLECTED)
	msg:sendToPlayer(player)
end

-- a joker every month, and the jokers or the end of the streak for the days without a reward
function DailyReward.settle(player)
	local month = tonumber(os.date("%Y%m"))
	if player:getStorageValue(PlayerStorageKeys.dailyRewardJokerMonth) ~= month then
		setStorage(player, "dailyRewardJokerMonth", month)
		setStorage(player, "dailyRewardJokers", math.min(DailyReward.maxJokers, DailyReward.getJokers(player) + 1))
	end

	local lastClaim = player:getStorageValue(PlayerStorageKeys.dailyRewardLastClaim)
	local today = DailyReward.getDay()
	local missed = lastClaim > 0 and today - lastClaim - 1 or 0
	if missed <= 0 then
		return
	end

	local jokers = DailyReward.getJokers(player)
	local streak = DailyReward.getStreak(player)
	if streak > 0 and jokers >= missed then
		setStorage(player, "dailyRewardJokers", jokers - missed)
		player:sendTextMessage(MESSAGE_STATUS_DEFAULT, string.format("You used %d %s to keep your daily reward streak.", missed,
		                                                    missed == 1 and "joker" or "jokers"))
	elseif streak > 0 then
		setStorage(player, "dailyRewardStreak", 0)
		player:sendTextMessage(MESSAGE_STATUS_DEFAULT, "You lost your daily reward streak.")
	end
	-- the missed days are settled, yesterday counts as a day with a reward
	setStorage(player, "dailyRewardLastClaim", today - 1)
end

local function addRewardDay(msg, player, reward, count)
	if reward.type == "items" then
		local items = DailyReward.items[player:getVocation():getClientId() % 10] or DailyReward.items[0]
		msg:addByte(REWARD_CHOICE)
		msg:addByte(count)
		msg:addByte(#items)
		for _, id in ipairs(items) do
			local itemType = ItemType(id)
			msg:addU16(itemType:getClientId())
			msg:addString(itemType:getName())
			msg:addU32(itemType:getWeight())
		end
	else
		msg:addByte(REWARD_BUNDLE)
		msg:addByte(1)
		if reward.type == "wildcards" then
			msg:addByte(BUNDLE_WILDCARDS)
			msg:addByte(count)
		else
			msg:addByte(BUNDLE_XP_BOOST)
			msg:addU16(count)
		end
	end
end

local function sendRewards(player)
	local msg = NetworkMessage()
	msg:addByte(SERVER_REWARDS)
	msg:addByte(#DailyReward.rewards)
	for _, reward in ipairs(DailyReward.rewards) do
		addRewardDay(msg, player, reward, reward.count[1])
		addRewardDay(msg, player, reward, reward.count[2])
	end

	msg:addByte(#DailyReward.bonuses)
	for _, bonus in ipairs(DailyReward.bonuses) do
		msg:addString(bonus.name)
		msg:addByte(bonus.streak)
	end
	msg:addByte(#DailyReward.bonuses) -- bonuses of free accounts
	msg:sendToPlayer(player)
end

-- the shrine the player opened the reward wall at, while the player is still next to it
local function shrineOf(player)
	local id = player:getId()
	local shrine = atShrine[id]
	if not shrine then
		return nil
	end

	local position = player:getPosition()
	if position.z ~= shrine.z or math.max(math.abs(position.x - shrine.x), math.abs(position.y - shrine.y)) > 1 then
		atShrine[id] = nil
		return nil
	end
	return shrine
end

local function sendWall(player)
	local collected = DailyReward.isCollected(player)
	local jokers = DailyReward.getJokers(player)
	local msg = NetworkMessage()
	msg:addByte(SERVER_REWARD_WALL)
	msg:addByte(shrineOf(player) and 1 or 0)
	msg:addU32(collected and DailyReward.getNextDayTime() or 0)
	msg:addByte(storage(player, "dailyRewardDay") % #DailyReward.rewards)
	if collected then
		msg:addByte(1)
		msg:addString("You have already collected your daily reward.")
		msg:addByte(jokers > 0 and 1 or 0)
		if jokers > 0 then
			msg:addU16(jokers)
		end
	else
		msg:addByte(0)
		msg:addByte(2) -- the reward can be collected
		msg:addU32(DailyReward.getNextDayTime()) -- until the streak is kept
		msg:addU16(jokers)
	end
	msg:addU16(DailyReward.getStreak(player))
	msg:sendToPlayer(player)
end

-- opens the reward wall, at a reward shrine (the position of the shrine) collecting is free
function DailyReward.open(player, shrine)
	atShrine[player:getId()] = shrine and Position(shrine.x, shrine.y, shrine.z) or nil
	DailyReward.settle(player)
	sendResources(player)
	sendRewards(player)
	sendWall(player)
	sendCollectionState(player)
end

local function deliverItems(player, picks)
	local inbox = player:getStoreInbox()
	if not inbox then
		return false
	end

	local added = {}
	local function rollback()
		for _, item in ipairs(added) do
			item:remove()
		end
		return false
	end

	for _, pick in ipairs(picks) do
		local itemType = ItemType(pick.id)
		local count = pick.count
		while count > 0 do
			local amount = itemType:isStackable() and math.min(count, ITEM_STACK_SIZE) or 1
			local item = Game.createItem(pick.id, amount)
			if not item then
				return rollback()
			end
			if inbox:addItemEx(item, INDEX_WHEREEVER, FLAG_NOLIMIT) ~= RETURNVALUE_NOERROR then
				item:remove()
				return rollback()
			end
			added[#added + 1] = item
			count = count - amount
		end
	end
	return true
end

-- the picked items of the message: a list of {id, count}, or nil and why not
local function readPicks(player, msg, limit)
	local allowed = {}
	for _, id in ipairs(DailyReward.items[player:getVocation():getClientId() % 10] or DailyReward.items[0]) do
		allowed[ItemType(id):getClientId()] = id
	end

	local picks, byId, total = {}, {}, 0
	for _ = 1, msg:getByte() do
		local clientId, count = msg:getU16(), msg:getByte()
		if count > 0 then
			local id = allowed[clientId]
			if not id then
				return nil, "You can't choose this item."
			end
			if not byId[id] then
				byId[id] = {id = id, count = 0}
				picks[#picks + 1] = byId[id]
			end
			byId[id].count = byId[id].count + count
			total = total + count
		end
	end

	if total == 0 then
		return nil, "You have to choose at least one item."
	elseif total > limit then
		return nil, string.format("You can choose at most %d items.", limit)
	end
	return picks
end

-- collects the reward of the day, at a shrine or with an instant reward access
function DailyReward.collect(player, msg)
	DailyReward.settle(player)
	if DailyReward.isCollected(player) then
		sendError(player, "You have already collected your daily reward.")
		return false
	end

	local useAccess = msg:getByte() ~= 0
	if not useAccess and not shrineOf(player) then
		sendError(player, "You can collect your daily reward for free only at a reward shrine.")
		return false
	elseif useAccess and DailyReward.getInstantAccess(player) < 1 then
		sendError(player, "You don't have an instant reward access.")
		return false
	end

	local reward, count = DailyReward.getReward(player)
	local description
	if reward.type == "items" then
		local picks, err = readPicks(player, msg, count)
		if not picks then
			sendError(player, err)
			return false
		end
		if not deliverItems(player, picks) then
			sendError(player, "Your daily reward could not be delivered to your store inbox.")
			return false
		end

		local names = {}
		for _, pick in ipairs(picks) do
			names[#names + 1] = string.format("%dx %s", pick.count, ItemType(pick.id):getName())
		end
		description = table.concat(names, ", ")
	elseif reward.type == "wildcards" then
		Prey.addWildcards(player, count)
		description = string.format("%d %s", count, count == 1 and "prey wildcard" or "prey wildcards")
	else
		XpBoost.add(player, count * 60)
		description = string.format("%d minutes of XP boost", count)
	end

	if useAccess then
		setStorage(player, "dailyRewardInstantAccess", DailyReward.getInstantAccess(player) - 1)
	end
	local day = storage(player, "dailyRewardDay")
	local streak = DailyReward.getStreak(player) + 1
	setStorage(player, "dailyRewardDay", (day + 1) % #DailyReward.rewards)
	setStorage(player, "dailyRewardStreak", streak)
	setStorage(player, "dailyRewardLastClaim", DailyReward.getDay())

	db.asyncQuery(string.format(
		"INSERT INTO `daily_reward_history` (`player_id`, `streak`, `description`, `time`) VALUES (%d, %d, %s, %d)",
		player:getGuid(), streak, db.escapeString(string.format("Claimed reward no. %d: %s.", day + 1, description)),
		os.time()))

	player:getPosition():sendMagicEffect(CONST_ME_FIREWORK_YELLOW)
	player:sendTextMessage(MESSAGE_EVENT_ADVANCE, string.format("You collected your daily reward: %s.", description))
	DailyReward.open(player, shrineOf(player))
	DailyReward.updateResting(player, true)
	return true
end

function DailyReward.sendHistory(player)
	local entries = {}
	local resultId = db.storeQuery(string.format(
		"SELECT `streak`, `description`, `time` FROM `daily_reward_history` WHERE `player_id` = %d ORDER BY `id` DESC LIMIT %d",
		player:getGuid(), DailyReward.historySize))
	if resultId then
		repeat
			entries[#entries + 1] = {
				streak = result.getNumber(resultId, "streak"),
				description = result.getString(resultId, "description"),
				time = result.getNumber(resultId, "time"),
			}
		until not result.next(resultId)
		result.free(resultId)
	end

	if #entries == 0 then
		sendError(player, "You don't have any entries yet.")
		return
	end

	local msg = NetworkMessage()
	msg:addByte(SERVER_HISTORY)
	msg:addByte(#entries)
	for _, entry in ipairs(entries) do
		msg:addU32(entry.time)
		msg:addByte(0) -- premium
		msg:addString(entry.description)
		msg:addU16(entry.streak)
	end
	msg:sendToPlayer(player)
end

-- resting areas

function DailyReward.getBonuses(player)
	local streak, bonuses = DailyReward.getStreak(player), {}
	for _, bonus in ipairs(DailyReward.bonuses) do
		if streak >= bonus.streak then
			bonuses[bonus.name] = true
		end
	end
	return bonuses
end

local function sendRestingArea(player, inside, bonuses)
	local names = {}
	for _, bonus in ipairs(DailyReward.bonuses) do
		if bonuses[bonus.name] then
			names[#names + 1] = bonus.name
		end
	end

	local msg = NetworkMessage()
	msg:addByte(SERVER_RESTING_AREA)
	msg:addByte(inside and 1 or 0)
	msg:addByte(#names > 0 and 1 or 0)
	msg:addString(#names > 0 and "Active Resting Area Bonuses:\n" .. table.concat(names, ",\n") .. "." or
		              "Resting Area (no active bonus)")
	msg:sendToPlayer(player)
end

-- the bonuses of the streak where the player is, and the resting area state for the client
function DailyReward.updateResting(player, force)
	local id = player:getId()
	local state = resting[id]
	if not state then
		state = {stamina = 0, soul = 0}
		resting[id] = state
	end

	local inside = player:getZone() == ZONE_PROTECTION
	local streak = DailyReward.getStreak(player)
	if not force and state.inside == inside and state.streak == streak then
		return state
	end

	state.inside, state.streak, state.stamina, state.soul = inside, streak, 0, 0
	state.bonuses = DailyReward.getBonuses(player)
	local b = state.bonuses
	player:setRestingRegeneration(b["Double Hit Point Regeneration"] and 2 or b["Hit Point Regeneration"] and 1 or 0,
	                              b["Double Mana Regeneration"] and 2 or b["Mana Regeneration"] and 1 or 0)
	sendRestingArea(player, inside, state.bonuses)
	return state
end

-- stamina and soul points in a resting area
function DailyReward.onThink(player, interval)
	local state = DailyReward.updateResting(player)
	if not state.inside then
		return
	end

	if state.bonuses["Stamina Regeneration"] then
		local stamina = player:getStamina()
		if stamina < 2520 then
			state.stamina = state.stamina + interval
			local delay = DailyReward.staminaRegeneration[stamina >= 2340 and 2 or 1] * 60 * 1000
			if state.stamina >= delay then
				state.stamina = 0
				player:setStamina(stamina + 1)
			end
		end
	end

	if state.bonuses["Soul Points Regeneration"] then
		local vocation = player:getVocation()
		if player:getSoul() < vocation:getMaxSoul() then
			state.soul = state.soul + interval
			if state.soul >= vocation:getSoulGainTicks() * 1000 then
				state.soul = 0
				player:addSoul(1)
			end
		end
	end
end

function DailyReward.login(player)
	DailyReward.settle(player)
	sendResources(player)
	sendCollectionState(player)
	DailyReward.updateResting(player, true)
end

function DailyReward.logout(player)
	atShrine[player:getId()] = nil
	resting[player:getId()] = nil
end
