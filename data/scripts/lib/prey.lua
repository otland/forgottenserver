-- Prey: three slots, each holding a creature the player gets a bonus against (more damage, less damage taken, more
-- experience or a second loot roll) for two hours of hunting. Players pick the creature from a list of nine, or from
-- all creatures for prey wildcards. Turned on with preySystem in config.lua.
Prey = {
	slots = 3,
	bonusTime = 2 * 60 * 60, -- seconds of hunting a bonus lasts
	freeRerollTime = 20 * 60 * 60, -- seconds between free list rerolls
	rerollPricePerLevel = 200, -- gold for a list reroll before the free one, per character level
	bonusRerollPrice = 1, -- wildcards to reroll the bonus, and for automatic bonus reroll when the time runs out
	selectListPrice = 5, -- wildcards to choose from all creatures, and to keep creature and bonus when the time runs out
	maxWildcards = 50,
	listSize = 9,

	-- slot states, as the client knows them
	STATE_LOCKED = 0,
	STATE_INACTIVE = 1,
	STATE_ACTIVE = 2,
	STATE_SELECTION = 3,
	STATE_SELECTION_CHANGE_MONSTER = 4,
	STATE_LIST_SELECTION = 5,

	-- what the client asks for
	ACTION_LIST_REROLL = 0,
	ACTION_BONUS_REROLL = 1,
	ACTION_MONSTER_SELECTION = 2,
	ACTION_LIST_ALL_CARDS = 3,
	ACTION_LIST_ALL_SELECTION = 4,
	ACTION_OPTION = 5,

	OPTION_NONE = 0,
	OPTION_AUTOMATIC_REROLL = 1,
	OPTION_LOCKED = 2,

	-- why a slot is locked, as the client shows it
	UNLOCK_PREMIUM_OR_STORE = 0,
	UNLOCK_STORE = 1,
}

-- slot keys: PlayerStorageKeys.preyBase + slot * 20 + one of these; the list takes listSize keys from KEY_LIST
local KEY_STATE, KEY_RACE, KEY_BONUS, KEY_RARITY, KEY_PERCENT, KEY_TIME, KEY_FREE_REROLL, KEY_OPTION, KEY_LIST = 0, 1,
	2, 3, 4, 5, 6, 7, 10

function Prey.isEnabled() return configManager.getBoolean(configKeys.PREY_SYSTEM) end

-- Slot 1 is free, slot 2 needs a premium account, slot 3 has to be unlocked (Prey.unlockThirdSlot), for example by a
-- store offer.
function Prey.isUnlocked(player, slot)
	if slot == 1 then
		return true
	elseif slot == 2 then
		return player:isPremium()
	end
	return player:getStorageValue(PlayerStorageKeys.preyThirdSlot) == 1
end

function Prey.unlockThirdSlot(player)
	player:setStorageValue(PlayerStorageKeys.preyThirdSlot, 1)
	Prey.refresh(player, 3)
	if Prey.isEnabled() then
		PreyTasks.sendSlot(player, 3)
	end
end

-- The bonus for a rarity from 1 to 10 stars.
function Prey.getBonusPercent(bonusType, rarity)
	if bonusType == PREY_BONUS_DAMAGE then
		return 2 * rarity + 5
	elseif bonusType == PREY_BONUS_DEFENSE then
		return 2 * rarity + 10
	end
	return 3 * rarity + 10
end

local function key(slot, field) return PlayerStorageKeys.preyBase + slot * 20 + field end

local function get(player, slot, field) return player:getStorageValue(key(slot, field)) end

local function set(player, slot, field, value) player:setStorageValue(key(slot, field), value) end

function Prey.getWildcards(player) return math.max(0, player:getStorageValue(PlayerStorageKeys.preyWildcards)) end

function Prey.setWildcards(player, count)
	count = math.max(0, math.min(Prey.maxWildcards, count))
	player:setStorageValue(PlayerStorageKeys.preyWildcards, count)
	player:sendResourceBalance(RESOURCE_PREY_WILDCARDS, count)
end

function Prey.addWildcards(player, count) Prey.setWildcards(player, Prey.getWildcards(player) + count) end

function Prey.useWildcards(player, count)
	local wildcards = Prey.getWildcards(player)
	if wildcards < count then
		return false
	end
	Prey.setWildcards(player, wildcards - count)
	return true
end

-- A slot as a table: state, raceId, bonus, rarity, percent, timeLeft, freeRerollAt, option and list.
function Prey.getSlot(player, slot)
	local data = {
		state = get(player, slot, KEY_STATE),
		raceId = math.max(0, get(player, slot, KEY_RACE)),
		bonus = get(player, slot, KEY_BONUS),
		rarity = math.max(1, get(player, slot, KEY_RARITY)),
		percent = math.max(0, get(player, slot, KEY_PERCENT)),
		timeLeft = math.max(0, get(player, slot, KEY_TIME)),
		freeRerollAt = math.max(0, get(player, slot, KEY_FREE_REROLL)),
		option = math.max(0, get(player, slot, KEY_OPTION)),
		list = {},
	}
	if data.bonus < 0 then
		data.bonus = PREY_BONUS_NONE
	end
	for i = 1, Prey.listSize do
		local raceId = get(player, slot, KEY_LIST + i - 1)
		if raceId > 0 then
			data.list[#data.list + 1] = raceId
		end
	end
	return data
end

local function saveSlot(player, slot, data)
	set(player, slot, KEY_STATE, data.state)
	set(player, slot, KEY_RACE, data.raceId)
	set(player, slot, KEY_BONUS, data.bonus)
	set(player, slot, KEY_RARITY, data.rarity)
	set(player, slot, KEY_PERCENT, data.percent)
	set(player, slot, KEY_TIME, data.timeLeft)
	set(player, slot, KEY_FREE_REROLL, data.freeRerollAt)
	set(player, slot, KEY_OPTION, data.option)
	for i = 1, Prey.listSize do
		set(player, slot, KEY_LIST + i - 1, data.list[i] or 0)
	end
end

Prey.saveSlot = saveSlot

-- The creatures prey can be on: those in the bestiary that give experience, by race id, with their difficulty.
local pool
local function getPool()
	if not pool then
		pool = {}
		for _, class in ipairs(Game.getBestiary()) do
			for _, monsterType in ipairs(class.monsterTypes) do
				local info = monsterType:bestiaryInfo()
				if info.raceId > 0 and monsterType:experience() > 0 then
					pool[#pool + 1] = {raceId = info.raceId, stars = info.difficulty}
				end
			end
		end
		table.sort(pool, function(a, b) return a.raceId < b.raceId end)
	end
	return pool
end

-- the difficulty (bestiary stars) of a race id in the pool, nil if it's not in it
function Prey.getStars(raceId)
	for _, entry in ipairs(getPool()) do
		if entry.raceId == raceId then
			return entry.stars
		end
	end
	return nil
end

function Prey.getRaceIds()
	local raceIds = {}
	for _, entry in ipairs(getPool()) do
		raceIds[#raceIds + 1] = entry.raceId
	end
	return raceIds
end

-- How many creatures of each difficulty (up to 1 star, 2, 3, 4 or more) a list holds, by character level.
local function getStages(level)
	if level < 100 then
		return {3, 3, 2, 1}
	elseif level < 300 then
		return {1, 3, 3, 2}
	elseif level < 500 then
		return {1, 2, 3, 3}
	end
	return {1, 1, 3, 4}
end

-- the creatures already in other slots, as a set of race ids
local function getTaken(player, exceptSlot)
	local taken = {}
	for slot = 1, Prey.slots do
		if slot ~= exceptSlot then
			local data = Prey.getSlot(player, slot)
			if data.raceId > 0 then
				taken[data.raceId] = true
			end
			for _, raceId in ipairs(data.list) do
				taken[raceId] = true
			end
		end
	end
	return taken
end

-- A new list of creatures for a slot, none of them in another slot (or in taken, a set of race ids), by the
-- player's level.
function Prey.generateList(player, slot, taken)
	taken = taken or getTaken(player, slot)
	local candidates = {}
	for _, entry in ipairs(getPool()) do
		if not taken[entry.raceId] then
			candidates[#candidates + 1] = entry
		end
	end

	local stages = getStages(player:getLevel())
	local list, rest = {}, {}
	for i = #candidates, 2, -1 do
		local j = math.random(i)
		candidates[i], candidates[j] = candidates[j], candidates[i]
	end
	for _, entry in ipairs(candidates) do
		local stage = math.max(1, math.min(4, entry.stars))
		if #list < Prey.listSize and stages[stage] > 0 then
			stages[stage] = stages[stage] - 1
			list[#list + 1] = entry.raceId
		else
			rest[#rest + 1] = entry.raceId
		end
	end
	-- not enough of some difficulty: fill up with any
	for _, raceId in ipairs(rest) do
		if #list >= Prey.listSize then
			break
		end
		list[#list + 1] = raceId
	end
	return list
end

-- a new bonus: a random type (another one if the rarity is at most), and a higher rarity
local function rollBonus(data)
	local bonus = math.random(PREY_BONUS_DAMAGE, PREY_BONUS_LOOT)
	if data.rarity >= 10 and data.bonus ~= PREY_BONUS_NONE then
		while bonus == data.bonus do
			bonus = math.random(PREY_BONUS_DAMAGE, PREY_BONUS_LOOT)
		end
	end
	data.bonus = bonus
	if data.rarity >= 9 then
		data.rarity = 10
	else
		data.rarity = math.random(math.min(10, data.rarity + 1), 10)
	end
	data.percent = Prey.getBonusPercent(data.bonus, data.rarity)
end

-- The state a slot is in, setting up a new slot with a list.
local function load(player, slot)
	local data = Prey.getSlot(player, slot)
	if data.state < 0 then
		data.state = Prey.STATE_SELECTION
		data.bonus = PREY_BONUS_NONE
		data.rarity = 1
		data.freeRerollAt = os.time() + Prey.freeRerollTime
		data.list = Prey.generateList(player, slot)
		saveSlot(player, slot, data)
	end
	return data
end

-- the bonus the player has in C++ for the damage and defense bonuses, and for the others to read
local function applyBonus(player, slot, data, active)
	if active and data.raceId > 0 and data.timeLeft > 0 and Prey.isUnlocked(player, slot) then
		player:setPreyBonus(data.raceId, data.bonus, data.percent)
	elseif data.raceId > 0 then
		player:removePreyBonus(data.raceId)
	end
end

local function addOutfit(msg, monsterType)
	local outfit = monsterType:outfit()
	msg:addU16(outfit.lookType)
	if outfit.lookType == 0 then
		msg:addU16(outfit.lookTypeEx)
	else
		msg:addByte(outfit.lookHead)
		msg:addByte(outfit.lookBody)
		msg:addByte(outfit.lookLegs)
		msg:addByte(outfit.lookFeet)
		msg:addByte(outfit.lookAddons)
	end
end

local function addMonsters(msg, list)
	local monsterTypes = {}
	for _, raceId in ipairs(list) do
		monsterTypes[#monsterTypes + 1] = MonsterType(raceId)
	end
	msg:addByte(#monsterTypes)
	for _, monsterType in ipairs(monsterTypes) do
		msg:addString(monsterType:getName())
		addOutfit(msg, monsterType)
	end
end

function Prey.sendSlot(player, slot)
	local data = load(player, slot)
	local msg = NetworkMessage()
	msg:addByte(0xE8)
	msg:addByte(slot - 1)

	local monsterType = data.raceId > 0 and MonsterType(data.raceId)
	if not Prey.isUnlocked(player, slot) then
		msg:addByte(Prey.STATE_LOCKED)
		msg:addByte(slot == 2 and Prey.UNLOCK_PREMIUM_OR_STORE or Prey.UNLOCK_STORE)
	elseif data.state == Prey.STATE_ACTIVE and monsterType then
		msg:addByte(Prey.STATE_ACTIVE)
		msg:addString(monsterType:getName())
		addOutfit(msg, monsterType)
		msg:addByte(data.bonus)
		msg:addU16(data.percent)
		msg:addByte(data.rarity)
		msg:addU16(data.timeLeft)
	elseif data.state == Prey.STATE_SELECTION_CHANGE_MONSTER then
		msg:addByte(data.state)
		msg:addByte(data.bonus)
		msg:addU16(data.percent)
		msg:addByte(data.rarity)
		addMonsters(msg, data.list)
	elseif data.state == Prey.STATE_LIST_SELECTION then
		msg:addByte(data.state)
		local raceIds = Prey.getRaceIds()
		msg:addU16(#raceIds)
		for _, raceId in ipairs(raceIds) do
			msg:addU16(raceId)
		end
	else
		msg:addByte(Prey.STATE_SELECTION)
		addMonsters(msg, data.list)
	end

	msg:addU32(math.max(0, data.freeRerollAt - os.time()))
	msg:addByte(data.option)
	msg:sendToPlayer(player)
	msg:delete()
end

function Prey.sendPrices(player)
	local msg = NetworkMessage()
	msg:addByte(0xE9)
	msg:addU32(player:getLevel() * Prey.rerollPricePerLevel)
	msg:addByte(Prey.bonusRerollPrice)
	msg:addByte(Prey.selectListPrice)
	-- hunting tasks (data/scripts/lib/prey_tasks.lua)
	msg:addU32(player:getLevel() * PreyTasks.rerollPricePerLevel)
	msg:addU32(player:getLevel() * PreyTasks.rerollPricePerLevel)
	msg:addByte(PreyTasks.selectListPrice)
	msg:addByte(PreyTasks.rarityRerollPrice)
	msg:sendToPlayer(player)
	msg:delete()
end

local function sendTimeLeft(player, slot, timeLeft)
	local msg = NetworkMessage()
	msg:addByte(0xE7)
	msg:addByte(slot - 1)
	msg:addU16(timeLeft)
	msg:sendToPlayer(player)
	msg:delete()
end

-- Applies the bonus of a slot and sends it to the client.
function Prey.refresh(player, slot)
	local data = load(player, slot)
	applyBonus(player, slot, data, data.state == Prey.STATE_ACTIVE)
	Prey.sendSlot(player, slot)
end

-- At login: the bonuses, the slots, the prices and the wildcards.
function Prey.login(player)
	for slot = 1, Prey.slots do
		local data = load(player, slot)
		applyBonus(player, slot, data, data.state == Prey.STATE_ACTIVE)
		Prey.sendSlot(player, slot)
	end
	Prey.sendPrices(player)
	player:sendResourceBalance(RESOURCE_PREY_WILDCARDS, Prey.getWildcards(player))
	PreyTasks.login(player)
end

local function fail(player, text)
	player:sendTextMessage(MESSAGE_STATUS_SMALL, text)
	return false
end

local function select(player, slot, data, raceId)
	for other = 1, Prey.slots do
		if other ~= slot and Prey.getSlot(player, other).raceId == raceId then
			return fail(player, "This creature is already selected in another slot.")
		end
	end
	if data.bonus == PREY_BONUS_NONE then
		rollBonus(data)
	end
	data.state = Prey.STATE_ACTIVE
	data.raceId = raceId
	data.timeLeft = Prey.bonusTime
	data.list = {}
	return true
end

-- Handles a request from the prey window. Returns whether it changed the slot.
function Prey.onAction(player, slot, action, value)
	if not Prey.isEnabled() or slot < 1 or slot > Prey.slots then
		return false
	end
	if not Prey.isUnlocked(player, slot) then
		return fail(player, "This prey slot is locked.")
	end

	local data = load(player, slot)
	local active = data.state == Prey.STATE_ACTIVE and data.raceId > 0
	if action == Prey.ACTION_LIST_REROLL then
		if data.freeRerollAt > os.time() then
			if not player:removeTotalMoney(player:getLevel() * Prey.rerollPricePerLevel) then
				return fail(player, "You do not have enough money to reroll the list.")
			end
		else
			data.freeRerollAt = os.time() + Prey.freeRerollTime
		end
		applyBonus(player, slot, data, false)
		-- a bonus that is left keeps for the next creature
		data.state = data.bonus ~= PREY_BONUS_NONE and Prey.STATE_SELECTION_CHANGE_MONSTER or Prey.STATE_SELECTION
		data.raceId = 0
		data.timeLeft = 0
		data.option = Prey.OPTION_NONE
		data.list = Prey.generateList(player, slot)
	elseif action == Prey.ACTION_BONUS_REROLL then
		if not active then
			return fail(player, "There is no creature in this prey slot.")
		elseif not Prey.useWildcards(player, Prey.bonusRerollPrice) then
			return fail(player, "You do not have enough prey wildcards.")
		end
		applyBonus(player, slot, data, false)
		rollBonus(data)
		data.timeLeft = Prey.bonusTime
	elseif action == Prey.ACTION_MONSTER_SELECTION then
		local raceId = data.list[value + 1]
		if active or not raceId or
			(data.state ~= Prey.STATE_SELECTION and data.state ~= Prey.STATE_SELECTION_CHANGE_MONSTER) then
			return fail(player, "Please reopen the prey window and try again.")
		elseif not select(player, slot, data, raceId) then
			return false
		end
	elseif action == Prey.ACTION_LIST_ALL_CARDS then
		if not Prey.useWildcards(player, Prey.selectListPrice) then
			return fail(player, "You do not have enough prey wildcards.")
		end
		applyBonus(player, slot, data, false)
		data.state = Prey.STATE_LIST_SELECTION
		data.raceId = 0
		data.timeLeft = 0
	elseif action == Prey.ACTION_LIST_ALL_SELECTION then
		if active or data.state ~= Prey.STATE_LIST_SELECTION or not table.contains(Prey.getRaceIds(), value) then
			return fail(player, "Please reopen the prey window and try again.")
		elseif not select(player, slot, data, value) then
			return false
		end
	elseif action == Prey.ACTION_OPTION then
		if value == Prey.OPTION_AUTOMATIC_REROLL and Prey.getWildcards(player) < Prey.bonusRerollPrice or value ==
			Prey.OPTION_LOCKED and Prey.getWildcards(player) < Prey.selectListPrice then
			return fail(player, "You do not have enough prey wildcards.")
		elseif value ~= Prey.OPTION_NONE and value ~= Prey.OPTION_AUTOMATIC_REROLL and value ~= Prey.OPTION_LOCKED then
			return false
		end
		data.option = value
	else
		return false
	end

	saveSlot(player, slot, data)
	Prey.refresh(player, slot)
	return true
end

-- The bonus of a type the player has against a creature, in percent.
function Prey.getBonus(player, creature, bonusType)
	if not creature or not creature:isMonster() then
		return 0
	end
	local bonus, percent = player:getPreyBonus(creature:getType():bestiaryInfo().raceId)
	return bonus == bonusType and percent or 0
end

-- what happens when a slot's time runs out: a new bonus or the same one for wildcards, if chosen, or an empty slot
local function expire(player, slot, data)
	if data.option == Prey.OPTION_AUTOMATIC_REROLL and Prey.useWildcards(player, Prey.bonusRerollPrice) then
		applyBonus(player, slot, data, false)
		rollBonus(data)
		data.timeLeft = Prey.bonusTime
		player:sendTextMessage(MESSAGE_STATUS_DEFAULT, "Your prey bonus was rerolled and its time renewed.")
	elseif data.option == Prey.OPTION_LOCKED and Prey.useWildcards(player, Prey.selectListPrice) then
		data.timeLeft = Prey.bonusTime
		player:sendTextMessage(MESSAGE_STATUS_DEFAULT, "Your prey creature and bonus were kept and their time renewed.")
	else
		applyBonus(player, slot, data, false)
		player:sendTextMessage(MESSAGE_STATUS_DEFAULT, "Your prey bonus has run out.")
		data.state = Prey.STATE_SELECTION
		data.raceId = 0
		data.bonus = PREY_BONUS_NONE
		data.rarity = 1
		data.percent = 0
		data.timeLeft = 0
		data.option = Prey.OPTION_NONE
		data.list = Prey.generateList(player, slot)
	end
	saveSlot(player, slot, data)
	Prey.refresh(player, slot)
end

-- Spends hunting time on the active slots.
function Prey.spendTime(player, seconds)
	for slot = 1, Prey.slots do
		local data = Prey.getSlot(player, slot)
		if data.state == Prey.STATE_ACTIVE and data.raceId > 0 and data.timeLeft > 0 and Prey.isUnlocked(player, slot) then
			if data.timeLeft <= seconds then
				data.timeLeft = 0
				expire(player, slot, data)
			else
				data.timeLeft = data.timeLeft - seconds
				set(player, slot, KEY_TIME, data.timeLeft)
				sendTimeLeft(player, slot, data.timeLeft)
			end
		end
	end
end

-- Spends a minute each minute the player gains experience from creatures.
local nextSpend = {}
function Prey.onHunt(player)
	local now = os.time()
	local id = player:getId()
	if (nextSpend[id] or 0) <= now then
		nextSpend[id] = now + 60
		Prey.spendTime(player, 60)
	end
end

function Prey.logout(player) nextSpend[player:getId()] = nil end
