-- Hunting tasks, the prey window's other half: each prey slot also holds a task to kill a creature some number of times
-- for hunting task points. The kills and points grow with the creature's difficulty and the task's rarity (1 to 5
-- stars); creatures with a completed bestiary entry can be hunted twice as long for twice the points.
PreyTasks = {
	rerollPricePerLevel = 200, -- gold for a list reroll before the free one, and to cancel a task, per character level
	freeRerollTime = 20 * 60 * 60, -- seconds between free list rerolls
	selectListPrice = 5, -- prey wildcards to choose from all creatures
	rarityRerollPrice = 1, -- prey wildcards to reroll the rarity of the reward
	claimExhaust = 20 * 60 * 60, -- seconds until a slot can take a new task after a claimed one
	firstKills = 25, -- kills of an easy task; each harder difficulty needs four times as many
	maxRarity = 5,

	-- slot states, as the client knows them
	STATE_LOCKED = 0,
	STATE_INACTIVE = 1,
	STATE_SELECTION = 2,
	STATE_LIST_SELECTION = 3,
	STATE_ACTIVE = 4,
	STATE_COMPLETED = 5,

	-- what the client asks for
	ACTION_LIST_REROLL = 0,
	ACTION_RARITY_REROLL = 1,
	ACTION_LIST_ALL_CARDS = 2,
	ACTION_SELECT = 3,
	ACTION_CANCEL = 4,
	ACTION_CLAIM = 5,
}

local SERVER_BASE_DATA = 0xBA
local SERVER_SLOT = 0xBB

-- slot keys: PlayerStorageKeys.preyTaskBase + slot * 20 + one of these; the list takes Prey.listSize keys from KEY_LIST
local KEY_STATE, KEY_RACE, KEY_UPGRADE, KEY_RARITY, KEY_KILLS, KEY_FREE_REROLL, KEY_DISABLED_UNTIL, KEY_LIST = 0, 1, 2,
	3, 4, 5, 6, 10

local function key(slot, field) return PlayerStorageKeys.preyTaskBase + slot * 20 + field end

local function get(player, slot, field) return player:getStorageValue(key(slot, field)) end

local function set(player, slot, field, value) player:setStorageValue(key(slot, field), value) end

function PreyTasks.getPoints(player) return math.max(0, player:getStorageValue(PlayerStorageKeys.preyTaskPoints)) end

function PreyTasks.addPoints(player, points)
	player:setStorageValue(PlayerStorageKeys.preyTaskPoints, PreyTasks.getPoints(player) + points)
	player:sendResourceBalance(RESOURCE_TASK_HUNTING, PreyTasks.getPoints(player))
end

function PreyTasks.getSlot(player, slot)
	local data = {
		state = get(player, slot, KEY_STATE),
		raceId = math.max(0, get(player, slot, KEY_RACE)),
		upgrade = get(player, slot, KEY_UPGRADE) == 1,
		rarity = math.max(1, get(player, slot, KEY_RARITY)),
		kills = math.max(0, get(player, slot, KEY_KILLS)),
		freeRerollAt = math.max(0, get(player, slot, KEY_FREE_REROLL)),
		disabledUntil = math.max(0, get(player, slot, KEY_DISABLED_UNTIL)),
		list = {},
	}
	for i = 1, Prey.listSize do
		local raceId = get(player, slot, KEY_LIST + i - 1)
		if raceId > 0 then
			data.list[#data.list + 1] = raceId
		end
	end
	return data
end

function PreyTasks.saveSlot(player, slot, data)
	set(player, slot, KEY_STATE, data.state)
	set(player, slot, KEY_RACE, data.raceId)
	set(player, slot, KEY_UPGRADE, data.upgrade and 1 or 0)
	set(player, slot, KEY_RARITY, data.rarity)
	set(player, slot, KEY_KILLS, data.kills)
	set(player, slot, KEY_FREE_REROLL, data.freeRerollAt)
	set(player, slot, KEY_DISABLED_UNTIL, data.disabledUntil)
	for i = 1, Prey.listSize do
		set(player, slot, KEY_LIST + i - 1, data.list[i] or 0)
	end
end

-- 1 to 3 for easy, medium and hard creatures, by their bestiary stars
function PreyTasks.getDifficulty(raceId)
	local stars = Prey.getStars(raceId) or 0
	if stars <= 1 then
		return 1
	elseif stars <= 3 then
		return 2
	end
	return 3
end

-- the kills and points of a task by difficulty and rarity: {kills, points, upgraded kills, upgraded points}
local options
function PreyTasks.getOptions()
	if not options then
		options = {}
		local kills = PreyTasks.firstKills
		for difficulty = 1, 3 do
			options[difficulty] = {}
			local points = math.floor(10 * kills / PreyTasks.firstKills + 0.5)
			for rarity = 1, PreyTasks.maxRarity do
				options[difficulty][rarity] = {kills, points, kills * 2, points * 2}
				points = math.floor(points * (115 + difficulty * PreyTasks.maxRarity) / 100 + 0.5)
			end
			kills = kills * 4
		end
	end
	return options
end

function PreyTasks.getOption(data)
	return PreyTasks.getOptions()[PreyTasks.getDifficulty(data.raceId)][data.rarity]
end

function PreyTasks.getRequiredKills(data)
	local option = PreyTasks.getOption(data)
	return data.upgrade and option[3] or option[1]
end

-- creatures with a completed bestiary entry can be hunted for the upgraded task
function PreyTasks.isUpgradable(player, raceId)
	local monsterType = MonsterType(raceId)
	local mastery = monsterType and monsterType:bestiaryInfo().mastery or 0
	return mastery > 0 and player:getBestiaryKills(raceId) >= mastery
end

-- a new rarity: a better one is less likely the higher the rarity already is, and 4 stars become 5
local function rollRarity(data)
	if data.rarity >= 4 then
		data.rarity = PreyTasks.maxRarity
		return
	end

	local chance = math.random(0, ({[0] = 100, 70, 45, 20})[data.rarity] or 100)
	if chance <= 5 then
		data.rarity = 5
	elseif chance <= 20 then
		data.rarity = 4
	elseif chance <= 45 then
		data.rarity = 3
	elseif chance <= 70 then
		data.rarity = 2
	else
		data.rarity = 1
	end
end

-- the creatures in the lists and tasks of the other slots
local function getTaken(player, exceptSlot)
	local taken = {}
	for slot = 1, Prey.slots do
		if slot ~= exceptSlot then
			local data = PreyTasks.getSlot(player, slot)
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

local function newList(player, slot, data)
	data.state = PreyTasks.STATE_SELECTION
	data.raceId = 0
	data.upgrade = false
	data.kills = 0
	data.rarity = 0
	rollRarity(data)
	data.list = Prey.generateList(player, slot, getTaken(player, slot))
end

local function load(player, slot)
	local data = PreyTasks.getSlot(player, slot)
	if data.state < 0 then
		newList(player, slot, data)
		data.freeRerollAt = os.time() + PreyTasks.freeRerollTime
		PreyTasks.saveSlot(player, slot, data)
	elseif data.state == PreyTasks.STATE_INACTIVE and data.disabledUntil <= os.time() then
		-- the wait after a claimed task is over: the list made at the claim is up for selection
		data.state = PreyTasks.STATE_SELECTION
		PreyTasks.saveSlot(player, slot, data)
	end
	return data
end

-- the creatures, difficulties and task options, once at login
function PreyTasks.sendBaseData(player)
	local msg = NetworkMessage()
	msg:addByte(SERVER_BASE_DATA)
	local raceIds = Prey.getRaceIds()
	msg:addU16(#raceIds)
	for _, raceId in ipairs(raceIds) do
		msg:addU16(raceId)
		msg:addByte(PreyTasks.getDifficulty(raceId))
	end

	msg:addByte(3 * PreyTasks.maxRarity)
	for difficulty, rarities in ipairs(PreyTasks.getOptions()) do
		for rarity, option in ipairs(rarities) do
			msg:addByte(difficulty)
			msg:addByte(rarity)
			for _, value in ipairs(option) do
				msg:addU16(value)
			end
		end
	end
	msg:sendToPlayer(player)
	msg:delete()
end

local function addCreatures(msg, player, raceIds)
	msg:addU16(#raceIds)
	for _, raceId in ipairs(raceIds) do
		msg:addU16(raceId)
		msg:addByte(PreyTasks.isUpgradable(player, raceId) and 1 or 0)
	end
end

function PreyTasks.sendSlot(player, slot)
	local data = load(player, slot)
	local msg = NetworkMessage()
	msg:addByte(SERVER_SLOT)
	msg:addByte(slot - 1)
	if not Prey.isUnlocked(player, slot) then
		msg:addByte(PreyTasks.STATE_LOCKED)
		msg:addByte(slot == 2 and Prey.UNLOCK_PREMIUM_OR_STORE or Prey.UNLOCK_STORE)
	elseif data.state == PreyTasks.STATE_ACTIVE or data.state == PreyTasks.STATE_COMPLETED then
		local required = PreyTasks.getRequiredKills(data)
		msg:addByte(data.state)
		msg:addU16(data.raceId)
		msg:addByte(data.upgrade and 1 or 0)
		msg:addU16(required)
		msg:addU16(math.min(data.kills, required))
		msg:addByte(data.rarity)
	elseif data.state == PreyTasks.STATE_LIST_SELECTION then
		msg:addByte(data.state)
		addCreatures(msg, player, Prey.getRaceIds())
	elseif data.state == PreyTasks.STATE_INACTIVE then
		msg:addByte(data.state)
	else
		msg:addByte(PreyTasks.STATE_SELECTION)
		addCreatures(msg, player, data.list)
	end
	msg:addU32(math.max(0, data.freeRerollAt - os.time()))
	msg:sendToPlayer(player)
	msg:delete()
end

function PreyTasks.login(player)
	PreyTasks.sendBaseData(player)
	for slot = 1, Prey.slots do
		PreyTasks.sendSlot(player, slot)
	end
	player:sendResourceBalance(RESOURCE_TASK_HUNTING, PreyTasks.getPoints(player))
end

local function fail(player, text)
	player:sendTextMessage(MESSAGE_STATUS_SMALL, text)
	return false
end

local function waitText(data)
	return string.format("You have to wait %d more minutes to start a new hunting task in this slot.",
	                     math.ceil((data.disabledUntil - os.time()) / 60))
end

local function pay(player)
	return player:removeTotalMoney(player:getLevel() * PreyTasks.rerollPricePerLevel)
end

-- Handles a request from the prey window's hunting tasks. Returns whether it changed the slot.
function PreyTasks.onAction(player, slot, action, upgrade, raceId)
	if not Prey.isEnabled() or slot < 1 or slot > Prey.slots then
		return false
	elseif not Prey.isUnlocked(player, slot) then
		return fail(player, "This hunting task slot is locked.")
	end

	local data = load(player, slot)
	local waiting = data.disabledUntil > os.time()
	local occupied = data.state == PreyTasks.STATE_ACTIVE or data.state == PreyTasks.STATE_COMPLETED
	if action == PreyTasks.ACTION_LIST_REROLL then
		if waiting then
			return fail(player, waitText(data))
		elseif occupied then
			return fail(player, "You have to cancel your hunting task first.")
		elseif data.freeRerollAt > os.time() then
			if not pay(player) then
				return fail(player, "You do not have enough money to reroll the list.")
			end
		else
			data.freeRerollAt = os.time() + PreyTasks.freeRerollTime
		end
		newList(player, slot, data)
	elseif action == PreyTasks.ACTION_RARITY_REROLL then
		if data.state == PreyTasks.STATE_COMPLETED or data.state == PreyTasks.STATE_INACTIVE then
			return fail(player, "Please reopen the prey window and try again.")
		elseif data.rarity >= PreyTasks.maxRarity then
			return fail(player, "This hunting task already has the highest rarity.")
		elseif not Prey.useWildcards(player, PreyTasks.rarityRerollPrice) then
			return fail(player, "You do not have enough prey wildcards.")
		end
		rollRarity(data)
	elseif action == PreyTasks.ACTION_LIST_ALL_CARDS then
		if waiting then
			return fail(player, waitText(data))
		elseif occupied then
			return fail(player, "You have to cancel your hunting task first.")
		elseif not Prey.useWildcards(player, PreyTasks.selectListPrice) then
			return fail(player, "You do not have enough prey wildcards.")
		end
		data.state = PreyTasks.STATE_LIST_SELECTION
	elseif action == PreyTasks.ACTION_SELECT then
		local listed = data.state == PreyTasks.STATE_SELECTION and table.contains(data.list, raceId) or
			               data.state == PreyTasks.STATE_LIST_SELECTION and table.contains(Prey.getRaceIds(), raceId)
		if waiting then
			return fail(player, waitText(data))
		elseif not listed then
			return fail(player, "Please reopen the prey window and try again.")
		end
		for other = 1, Prey.slots do
			if other ~= slot and PreyTasks.getSlot(player, other).raceId == raceId then
				return fail(player, "This creature is already selected in another slot.")
			end
		end
		data.state = PreyTasks.STATE_ACTIVE
		data.raceId = raceId
		data.upgrade = upgrade and PreyTasks.isUpgradable(player, raceId)
		data.kills = 0
		data.list = {}
	elseif action == PreyTasks.ACTION_CANCEL then
		if not occupied then
			return fail(player, "There is no hunting task in this slot.")
		elseif not pay(player) then
			return fail(player, "You do not have enough money to cancel your hunting task.")
		end
		newList(player, slot, data)
	elseif action == PreyTasks.ACTION_CLAIM then
		if data.state ~= PreyTasks.STATE_COMPLETED then
			return fail(player, "Your hunting task is not completed yet.")
		end

		local option = PreyTasks.getOption(data)
		local points = data.upgrade and option[4] or option[2]
		-- tasks of 4 and 5 stars may give 50% or 100% more
		local bonus = 0
		local roll = math.random(0, 100)
		if data.rarity >= 4 and roll <= 5 then
			bonus = 100
		elseif data.rarity >= 4 and roll <= 10 then
			bonus = 50
		end
		points = math.ceil(points * (100 + bonus) / 100)
		PreyTasks.addPoints(player, points)
		player:sendTextMessage(MESSAGE_EVENT_ADVANCE, string.format("You earned %d hunting task points%s.", points,
		                                                            bonus > 0 and
			                                                            string.format(" including a %d%% bonus", bonus) or
			                                                            ""))

		newList(player, slot, data)
		data.state = PreyTasks.STATE_INACTIVE
		data.disabledUntil = os.time() + PreyTasks.claimExhaust
	else
		return false
	end

	PreyTasks.saveSlot(player, slot, data)
	PreyTasks.sendSlot(player, slot)
	return true
end

-- A kill counts for the task on its creature; the task is completed with enough kills.
function PreyTasks.onKill(player, raceId)
	if not Prey.isEnabled() then
		return
	end

	for slot = 1, Prey.slots do
		local data = PreyTasks.getSlot(player, slot)
		if data.state == PreyTasks.STATE_ACTIVE and data.raceId == raceId and Prey.isUnlocked(player, slot) then
			data.kills = data.kills + 1
			if data.kills >= PreyTasks.getRequiredKills(data) then
				data.state = PreyTasks.STATE_COMPLETED
				player:sendTextMessage(MESSAGE_EVENT_ADVANCE, string.format(
					"You completed your hunting task of %s. Claim your reward in the prey window.",
					MonsterType(raceId):getName()))
			end
			PreyTasks.saveSlot(player, slot, data)
			PreyTasks.sendSlot(player, slot)
		end
	end
end
