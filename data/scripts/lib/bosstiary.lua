-- The bosstiary: the kills of the bosses (bosstiary_bosses.lua) by every player who fought them, boss points for the
-- prowess, expertise and mastery of a boss, and boss slots, which give a loot bonus for their boss. One boss of the
-- archfoe class is boosted each day, with more kills and loot.
Bosstiary = Bosstiary or {}

-- the kills for prowess, expertise and mastery and the points they give, by class
Bosstiary.classes = {
	bane = {id = 0, kills = {25, 100, 300}, points = {5, 15, 30}},
	archfoe = {id = 1, kills = {5, 20, 60}, points = {10, 30, 60}},
	nemesis = {id = 2, kills = {1, 3, 5}, points = {10, 30, 60}},
}

Bosstiary.resetHour = 10 -- the hour (server time) when the next day begins, the server save
Bosstiary.secondSlotPoints = 1500 -- the boss points for the second slot
Bosstiary.masteryLootBonus = 25 -- more loot bonus in a slot for a boss with mastery
Bosstiary.boostedLootBonus = 250 -- the loot bonus of the boosted boss, in percent
Bosstiary.boostedKills = 3 -- a kill of the boosted boss counts this many times

local SERVER_DATA = 0x61
local SERVER_SLOTS = 0x62
local SERVER_INFO = 0x73

local SLOT_KEYS = {"bosstiarySlotOne", "bosstiarySlotTwo"}

local races, byName

-- [race id] = {raceId, class, name}, the first boss of each race
function Bosstiary.getRaces()
	if not races then
		races, byName = {}, {}
		local names = {}
		for name in pairs(Bosstiary.bosses) do
			names[#names + 1] = name
		end
		table.sort(names)
		for _, name in ipairs(names) do
			local boss = Bosstiary.bosses[name]
			local monsterType = MonsterType(name)
			if monsterType then
				-- monster names are case-insensitive, the lookup by name too
				byName[monsterType:getName():lower()] = boss
				if not races[boss.raceId] then
					races[boss.raceId] = {raceId = boss.raceId, class = boss.class, name = name}
				end
			end
		end
	end
	return races
end

function Bosstiary.getBoss(monsterType)
	local all = Bosstiary.getRaces()
	local boss = byName[monsterType:getName():lower()]
	return boss and all[boss.raceId]
end

-- days counted from the reset hour, the same number for the whole day
function Bosstiary.getDay(time)
	local t = os.date("*t", time or os.time())
	local day = math.floor(os.time({year = t.year, month = t.month, day = t.day, hour = 12}) / 86400)
	return t.hour < Bosstiary.resetHour and day - 1 or day
end

-- the boosted boss of the day, an archfoe, the same all day
function Bosstiary.getBoostedRace()
	local archfoes = {}
	for raceId, race in pairs(Bosstiary.getRaces()) do
		if race.class == "archfoe" then
			archfoes[#archfoes + 1] = raceId
		end
	end
	if #archfoes == 0 then
		return 0
	end
	table.sort(archfoes)
	return archfoes[Bosstiary.getDay() * 7919 % #archfoes + 1]
end

-- kills and levels

function Bosstiary.getKills(player, raceId)
	return math.max(0, player:getStorageValue(PlayerStorageKeys.bosstiaryKillsBase + raceId))
end

-- 0 to 3 for none, prowess, expertise and mastery
function Bosstiary.getLevel(player, raceId, kills)
	local race = Bosstiary.getRaces()[raceId]
	if not race then
		return 0
	end

	kills = kills or Bosstiary.getKills(player, raceId)
	local level = 0
	for _, needed in ipairs(Bosstiary.classes[race.class].kills) do
		if kills >= needed then
			level = level + 1
		end
	end
	return level
end

function Bosstiary.getPoints(player) return math.max(0, player:getStorageValue(PlayerStorageKeys.bosstiaryPoints)) end

function Bosstiary.addKills(player, raceId, count)
	local race = Bosstiary.getRaces()[raceId]
	if not race then
		return
	end

	local kills = Bosstiary.getKills(player, raceId)
	local before = Bosstiary.getLevel(player, raceId, kills)
	player:setStorageValue(PlayerStorageKeys.bosstiaryKillsBase + raceId, kills + count)

	local after = Bosstiary.getLevel(player, raceId, kills + count)
	local points = 0
	for level = before + 1, after do
		points = points + Bosstiary.classes[race.class].points[level]
	end
	if points > 0 then
		player:setStorageValue(PlayerStorageKeys.bosstiaryPoints, Bosstiary.getPoints(player) + points)
		player:sendTextMessage(MESSAGE_EVENT_ADVANCE, string.format(
			"You unlocked a new level of %s in the bosstiary and got %d boss points.", race.name, points))
	end
end

-- the races the player has at least prowess for
function Bosstiary.getUnlocked(player)
	local unlocked = {}
	for raceId in pairs(Bosstiary.getRaces()) do
		if Bosstiary.getLevel(player, raceId) > 0 then
			unlocked[#unlocked + 1] = raceId
		end
	end
	table.sort(unlocked)
	return unlocked
end

-- the loot bonus of the boss points, in percent
function Bosstiary.getLootBonus(points)
	if points <= 250 then
		return 25 + math.floor(points / 10)
	elseif points < 1250 then
		return math.floor(37.5 + points / 20)
	end
	return math.floor(100 + 0.5 * (math.sqrt(8 * math.floor((points - 1250) / 5) + 81) - 9))
end

-- the boss points for a loot bonus
function Bosstiary.getPointsForBonus(bonus)
	if bonus <= 25 then
		return 0
	elseif bonus <= 50 then
		return 10 * bonus - 250
	elseif bonus <= 100 then
		return 20 * bonus - 750
	end
	return math.floor(2.5 * bonus * bonus - 477.5 * bonus + 24000)
end

-- slots

function Bosstiary.getSlot(player, slot) return math.max(0, player:getStorageValue(PlayerStorageKeys[SLOT_KEYS[slot]])) end

function Bosstiary.isSlotUnlocked(player, slot)
	if slot == 1 then
		return #Bosstiary.getUnlocked(player) > 0
	end
	return Bosstiary.getPoints(player) >= Bosstiary.secondSlotPoints
end

local function getRemovals(player)
	local value = player:getStorageValue(PlayerStorageKeys.bosstiaryRemovals)
	if value <= 0 or math.floor(value / 100) ~= Bosstiary.getDay() then
		return 0
	end
	return value % 100
end

-- the gold to take a boss out of a slot: the first two of a day are free
function Bosstiary.getRemovePrice(player)
	local removals = getRemovals(player)
	return removals < 2 and 0 or 300000 * removals - 500000
end

-- the loot bonus of a slot's boss, or of the boosted boss
function Bosstiary.getSlotLootBonus(player, raceId)
	local bonus = Bosstiary.getLootBonus(Bosstiary.getPoints(player))
	if Bosstiary.getLevel(player, raceId) >= 3 then
		bonus = bonus + Bosstiary.masteryLootBonus
	end
	return bonus
end

-- the loot rolls of the player for a boss, in the reward chest or in the corpse: more for the bosses in their slots
-- and the boosted boss
function Bosstiary.getLootRolls(player, monsterType)
	local race = player and Bosstiary.getBoss(monsterType)
	if not race then
		return 1
	end

	local bonus = 0
	if race.raceId == Bosstiary.getBoostedRace() then
		bonus = Bosstiary.boostedLootBonus
	else
		for slot = 1, #SLOT_KEYS do
			if Bosstiary.getSlot(player, slot) == race.raceId then
				bonus = Bosstiary.getSlotLootBonus(player, race.raceId)
			end
		end
	end

	local rolls = 1 + bonus / 100
	local whole = math.floor(rolls)
	return math.random() < rolls - whole and whole + 1 or whole
end

-- packets

local function sendData(player)
	local msg = NetworkMessage()
	msg:addByte(SERVER_DATA)
	for _, key in ipairs({"kills", "points"}) do
		for _, class in ipairs({"bane", "archfoe", "nemesis"}) do
			for _, value in ipairs(Bosstiary.classes[class][key]) do
				msg:addU16(value)
			end
		end
	end
	msg:sendToPlayer(player)
end

function Bosstiary.sendInfo(player)
	sendData(player)

	local list = {}
	for raceId, race in pairs(Bosstiary.getRaces()) do
		list[#list + 1] = race
	end
	table.sort(list, function(a, b) return a.raceId < b.raceId end)

	local msg = NetworkMessage()
	msg:addByte(SERVER_INFO)
	msg:addU16(#list)
	for _, race in ipairs(list) do
		msg:addU32(race.raceId)
		msg:addByte(Bosstiary.classes[race.class].id)
		msg:addU32(Bosstiary.getKills(player, race.raceId))
		msg:addByte(0)
	end
	msg:sendToPlayer(player)
end

local function addSlotDetails(msg, player, raceId, lootBonus, killBonus, inactive)
	local class = Bosstiary.classes[Bosstiary.getRaces()[raceId].class].id
	msg:addByte(class)
	msg:addU32(Bosstiary.getKills(player, raceId))
	msg:addU16(lootBonus)
	msg:addByte(killBonus)
	msg:addByte(class)
	msg:addU32(inactive and 0 or Bosstiary.getRemovePrice(player))
	msg:addByte(inactive and 1 or 0)
end

function Bosstiary.sendSlots(player)
	sendData(player)

	local points = Bosstiary.getPoints(player)
	local bonus = Bosstiary.getLootBonus(points)
	local boosted = Bosstiary.getBoostedRace()

	local msg = NetworkMessage()
	msg:addByte(SERVER_SLOTS)
	msg:addU32(points)
	msg:addU32(Bosstiary.getPointsForBonus(bonus + 1))
	msg:addU16(bonus)
	msg:addU16(bonus + 1)

	local inSlots = {}
	for slot = 1, #SLOT_KEYS do
		local unlocked = Bosstiary.isSlotUnlocked(player, slot)
		local raceId = Bosstiary.getSlot(player, slot)
		if not Bosstiary.getRaces()[raceId] then
			raceId = 0
		end
		msg:addByte(unlocked and 1 or 0)
		if unlocked then
			msg:addU32(raceId)
			if raceId ~= 0 then
				inSlots[raceId] = true
				addSlotDetails(msg, player, raceId, Bosstiary.getSlotLootBonus(player, raceId), 0, raceId == boosted)
			end
		else
			-- the boss points it needs
			msg:addU32(slot == 1 and 0 or Bosstiary.secondSlotPoints)
		end
	end

	msg:addByte(boosted ~= 0 and 1 or 0)
	msg:addU32(boosted)
	if boosted ~= 0 then
		addSlotDetails(msg, player, boosted, Bosstiary.boostedLootBonus, Bosstiary.boostedKills, false)
	end

	local choices = {}
	for _, raceId in ipairs(Bosstiary.getUnlocked(player)) do
		if raceId ~= boosted and not inSlots[raceId] then
			choices[#choices + 1] = raceId
		end
	end
	msg:addByte(#choices > 0 and 1 or 0)
	if #choices > 0 then
		msg:addU16(#choices)
		for _, raceId in ipairs(choices) do
			msg:addU32(raceId)
			msg:addByte(Bosstiary.classes[Bosstiary.getRaces()[raceId].class].id)
		end
	end
	msg:sendToPlayer(player)
	player:sendResourceBalance(RESOURCE_BANK_BALANCE, player:getBankBalance())
	player:sendResourceBalance(RESOURCE_GOLD_EQUIPPED, player:getMoney())
end

-- puts a boss into a slot, or takes it out with race id 0; taking a boss out costs gold
function Bosstiary.setSlot(player, slot, raceId)
	if not SLOT_KEYS[slot] or not Bosstiary.isSlotUnlocked(player, slot) then
		player:sendCancelMessage("This slot is locked.")
		return false
	end

	if raceId ~= 0 then
		if Bosstiary.getLevel(player, raceId) == 0 then
			player:sendCancelMessage("You have to unlock this boss first.")
			return false
		end
		for other = 1, #SLOT_KEYS do
			if other ~= slot and Bosstiary.getSlot(player, other) == raceId then
				player:sendCancelMessage("This boss is already in a slot.")
				return false
			end
		end
	end

	local current = Bosstiary.getSlot(player, slot)
	if current ~= 0 and current ~= raceId and current ~= Bosstiary.getBoostedRace() then
		local price = Bosstiary.getRemovePrice(player)
		if price > 0 and not player:removeTotalMoney(price) then
			player:sendCancelMessage("You don't have enough money.")
			return false
		end
		player:setStorageValue(PlayerStorageKeys.bosstiaryRemovals, Bosstiary.getDay() * 100 + getRemovals(player) + 1)
	end

	player:setStorageValue(PlayerStorageKeys[SLOT_KEYS[slot]], raceId)
	Bosstiary.sendSlots(player)
	return true
end

-- kills: everyone who damaged the boss gets a kill, the boosted boss counts more

function Bosstiary.onBossDeath(monster)
	local race = Bosstiary.getBoss(monster:getType())
	if not race or monster:getMaster() then
		return
	end

	local count = race.raceId == Bosstiary.getBoostedRace() and Bosstiary.boostedKills or 1
	local counted = {}
	for _, creature in ipairs(monster:getKillers(false)) do
		local master = creature:getMaster()
		local player = master and master:getPlayer() or creature:getPlayer()
		if player and not counted[player:getId()] then
			counted[player:getId()] = true
			Bosstiary.addKills(player, race.raceId, count)
		end
	end
end

-- the bosses get the death event through their monster types, which are loaded after the scripts at startup
function Bosstiary.registerEvents()
	races = nil
	for name in pairs(Bosstiary.bosses) do
		local monsterType = MonsterType(name)
		if monsterType then
			monsterType:registerEvent("BosstiaryKill")
		end
	end
end
