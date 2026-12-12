-- Server side of the load test (tests/load). Does nothing unless the server runs with LOADTEST=1.
--
-- It answers the bots' state query (a custom packet, so the bots do not have to parse the map protocol), spreads
-- the bots over the map, hands out a starter kit, stirs the world on timers, and prints one LOADSTAT line per
-- interval for the runner to collect.
if os.getenv("LOADTEST") ~= "1" then
	return
end

local function envNumber(name, default)
	return tonumber(os.getenv(name) or "") or default
end

local BOT_PREFIX = "Loadbot "
local ORACLE_OPCODE = 0x3C
local KIT_STORAGE = 59001
local TOWN_SHARE = envNumber("LOADTEST_TOWN_SHARE", 0.2) -- share of the bots that stay in town
local CHAOS = os.getenv("LOADTEST_CHAOS") ~= "0"
local STAT_INTERVAL = envNumber("LOADTEST_STAT_INTERVAL", 5)
local SAVE_INTERVAL = envNumber("LOADTEST_SAVE_INTERVAL", 120)
local CLEAN_INTERVAL = envNumber("LOADTEST_CLEAN_INTERVAL", 180)
local CENSUS_INTERVAL = envNumber("LOADTEST_CENSUS_INTERVAL", 30)
local RAID_MONSTERS = {"Rat", "Wolf", "Orc", "Troll", "Cyclops", "Minotaur", "Dragon"}
local RAID_LIFETIME = 120
local MONSTERS = envNumber("LOADTEST_MONSTERS", 0) -- keep at least this many alive, next to the bots

local function isBot(player)
	return player:getName():sub(1, #BOT_PREFIX) == BOT_PREFIX
end

local function bots()
	local result = {}
	for _, player in ipairs(Game.getPlayers()) do
		if isBot(player) then
			result[#result + 1] = player
		end
	end
	return result
end

local function itemId(name)
	local id = ItemType(name):getId()
	if id == 0 then
		print("LOADTEST unknown item: " .. name)
	end
	return id
end

-- Hubs: where the monsters stand when the first bot arrives.
local hubs
local species = {} -- what lives on the map
local function getHubs()
	if not hubs then
		hubs = {}
		for _, monster in ipairs(Game.getMonsters()) do
			local position = monster:getPosition()
			local tile = Tile(position)
			if tile and not tile:hasFlag(TILESTATE_PROTECTIONZONE) then
				hubs[#hubs + 1] = position
				species[#species + 1] = monster:getName()
			end
		end
		print(string.format("LOADTEST %d hubs", #hubs))
	end
	return hubs
end

local function sendToHub(player)
	local list = getHubs()
	if #list > 0 then
		player:teleportTo(list[math.random(#list)])
	end
end

local function giveKit(player)
	if player:getStorageValue(KIT_STORAGE) == 1 then
		return
	end
	player:setStorageValue(KIT_STORAGE, 1)

	local backpack = player:addItem(itemId("backpack"), 1)
	if backpack then
		backpack:addItem(itemId("gold coin"), 100)
		backpack:addItem(itemId("gold coin"), 37)
		backpack:addItem(itemId("meat"), 10)
		backpack:addItem(itemId("rope"), 1)
		backpack:addItem(itemId("shovel"), 1)
		backpack:addItem(itemId("torch"), 1)
		local bag = backpack:addItem(itemId("bag"), 1)
		if bag then
			bag:addItem(itemId("gold coin"), 5)
			bag:addItem(itemId("meat"), 2)
		end
	end
	player:addItem(itemId("sword"), 1)
	player:addItem(itemId("leather armor"), 1)

	local depot = player:getDepotChest(1, true)
	if depot then
		depot:addItem(itemId("gold coin"), 50)
	end
	local inbox = player:getInbox()
	if inbox then
		inbox:addItem(itemId("meat"), 3)
	end
end

-- Runes and potions for run.sh --recorded, topped up at every login.
local function giveSupplies(player)
	local backpack = player:getSlotItem(CONST_SLOT_BACKPACK)
	if not backpack or not backpack:isContainer() then
		backpack = player:addItem(itemId("backpack"), 1)
	end
	if backpack and backpack:isContainer() then
		for _, name in ipairs({"sudden death rune", "ultimate healing rune", "mana potion"}) do
			if player:getItemCount(itemId(name)) < 50 then
				backpack:addItem(itemId(name), 100)
			end
		end
	end
end

local deaths = 0
local death = CreatureEvent("LoadtestDeath")
function death.onDeath(player)
	deaths = deaths + 1
	return true
end
death:register()

local login = CreatureEvent("LoadtestLogin")
function login.onLogin(player)
	if isBot(player) then
		player:registerEvent("LoadtestDeath")
		giveKit(player)
		if os.getenv("LOADTEST_SUPPLIES") == "1" then
			giveSupplies(player)
		end
		local tile = Tile(player:getPosition())
		if tile and tile:hasFlag(TILESTATE_PROTECTIONZONE) and math.random() > TOWN_SHARE then
			sendToHub(player)
		end
	end
	return true
end
login:register()

-- State query --------------------------------------------------------------------------------------------------------
-- Reply, as one text message: <<LTS|id|x,y,z|hp|pz|slot:sprite:count,..|index:sprite:count:container,..|
--                               id:kind:dx:dy:name;..|x,y,z,sprite,stackpos,count,pickupable;..>>
local queries = 0
local queryTime = 0 -- CPU seconds, to tell the harness's own work from the game's

local function describeInventory(player)
	local parts = {}
	for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
		local item = player:getSlotItem(slot)
		if item then
			parts[#parts + 1] = string.format("%d:%d:%d", slot, item:getType():getClientId(), item:getCount())
		end
	end
	return table.concat(parts, ",")
end

local function describeBackpack(player)
	local parts = {}
	local backpack = player:getSlotItem(CONST_SLOT_BACKPACK)
	if backpack and backpack:isContainer() then
		for index, item in ipairs(backpack:getItems()) do
			if index > 10 then
				break
			end
			parts[#parts + 1] = string.format("%d:%d:%d:%d", index - 1, item:getType():getClientId(), item:getCount(),
				item:isContainer() and 1 or 0)
		end
	end
	return table.concat(parts, ",")
end

local function describeCreatures(player, position)
	local parts = {}
	local self = player:getId()
	for _, creature in ipairs(Game.getSpectators(position, false, false, 7, 7, 5, 5)) do
		local id = creature:getId()
		if id ~= self and #parts < 12 then
			local kind = creature:isPlayer() and "p" or (creature:isMonster() and "m" or "n")
			local other = creature:getPosition()
			parts[#parts + 1] = string.format("%d:%s:%d:%d:%s", id, kind, other.x - position.x, other.y - position.y,
				creature:getName())
		end
	end
	return table.concat(parts, ";")
end

local function describeGround(position)
	local parts = {}
	for dx = -1, 1 do
		for dy = -1, 1 do
			local tile = Tile(position.x + dx, position.y + dy, position.z)
			local item = tile and tile:getTopDownItem()
			if item then
				local itemType = item:getType()
				if itemType:isMovable() then
					parts[#parts + 1] = string.format("%d,%d,%d,%d,%d,%d,%d", position.x + dx, position.y + dy,
						position.z, itemType:getClientId(), tile:getThingIndex(item), item:getCount(),
						itemType:isPickupable() and 1 or 0)
				end
			end
		end
	end
	return table.concat(parts, ";")
end

local oracle = PacketHandler(ORACLE_OPCODE)
function oracle.onReceive(player)
	queries = queries + 1
	local before = os.clock()
	local position = player:getPosition()
	local tile = Tile(position)
	local reply = string.format("<<LTS|%d|%d,%d,%d|%d|%d|%s|%s|%s|%s>>", player:getId(), position.x, position.y,
		position.z, player:getHealth(), (tile and tile:hasFlag(TILESTATE_PROTECTIONZONE)) and 1 or 0,
		describeInventory(player), describeBackpack(player), describeCreatures(player, position),
		describeGround(position))
	player:sendTextMessage(MESSAGE_STATUS_CONSOLE_BLUE, reply)
	queryTime = queryTime + os.clock() - before
end
oracle:register()

local spawned = 0

-- Statistics ---------------------------------------------------------------------------------------------------------
local started = os.time()
local lastTick = os.mtime()
local maxLag = 0
local ticks = 0

local function printStats()
	local liveItems, liveCreatures = "-", "-"
	if Game.getLiveObjects then -- only in builds made by instrument.py
		liveItems, liveCreatures = Game.getLiveObjects()
	end
	print(string.format(
		"LOADSTAT t=%d players=%d monsters=%d npcs=%d live_items=%s live_creatures=%s lua_kb=%d lag_ms=%d queries=%d query_ms=%d deaths=%d spawned=%d",
		os.time() - started, Game.getPlayerCount(), Game.getMonsterCount(), Game.getNpcCount(), tostring(liveItems),
		tostring(liveCreatures), math.floor(collectgarbage("count")), maxLag, queries,
		math.floor(queryTime * 1000), deaths, spawned))
	maxLag = 0
end

-- Compares what is alive with what the world can reach (builds made by instrument.py only). An unreachable object
-- is a leak; the server prints what it is in CENSUS lines.
local function printCensus()
	if not Game.getCensus then
		return
	end
	local before = os.mtime()
	local census = Game.getCensus()
	print(string.format(
		"LOADCENSUS t=%d live_items=%d reachable_items=%d pending_items=%d unreachable_items=%d live_creatures=%d held_creatures=%d pending_creatures=%d unreachable_creatures=%d ms=%d",
		os.time() - started, census.liveItems, census.reachableItems, census.pendingItems, census.unreachableItems,
		census.liveCreatures, census.heldCreatures, census.pendingCreatures, census.unreachableCreatures, os.mtime() - before))
	lastTick = os.mtime() -- the census is not load, keep it out of the lag figure
end

-- Chaos --------------------------------------------------------------------------------------------------------------
local raiders = {} -- monster id -> time of creation

local function randomBots(count)
	local list = bots()
	local result = {}
	for _ = 1, math.min(count, #list) do
		result[#result + 1] = table.remove(list, math.random(#list))
	end
	return result
end

local function raid()
	local now = os.time()
	for id, created in pairs(raiders) do
		if now - created > RAID_LIFETIME then
			local monster = Monster(id)
			if monster then
				monster:remove()
			end
			raiders[id] = nil
		end
	end

	for _, player in ipairs(randomBots(3)) do
		if not Tile(player:getPosition()):hasFlag(TILESTATE_PROTECTIONZONE) then
			for _ = 1, 2 do
				local monster = Game.createMonster(RAID_MONSTERS[math.random(#RAID_MONSTERS)], player:getPosition(),
					true, false)
				if monster then
					raiders[monster:getId()] = now
				end
			end
		end
	end
end

-- A thousand hunters empty the map faster than it respawns.
local function repopulate()
	local missing = math.min(100, MONSTERS - Game.getMonsterCount())
	if missing <= 0 or #species == 0 then
		return
	end
	local list = bots()
	for _ = 1, #list > 0 and missing or 0 do
		local position = list[math.random(#list)]:getPosition()
		local tile = Tile(position)
		if tile and not tile:hasFlag(TILESTATE_PROTECTIONZONE) then
			if Game.createMonster(species[math.random(#species)], position, true, false) then
				spawned = spawned + 1
			end
		end
	end
end

local function itemRain()
	local gold, meat, bag = itemId("gold coin"), itemId("meat"), itemId("bag")
	for _, player in ipairs(randomBots(10)) do
		local position = player:getPosition()
		position.x = position.x + math.random(-1, 1)
		position.y = position.y + math.random(-1, 1)
		if Tile(position) then
			local roll = math.random(3)
			if roll == 1 then
				Game.createItem(gold, math.random(1, 100), position)
			elseif roll == 2 then
				Game.createItem(meat, math.random(1, 5), position)
			else
				local container = Game.createItem(bag, 1, position)
				if container then
					container:addItem(gold, math.random(1, 100))
					container:addItem(meat, 1)
				end
			end
		end
	end
end

local function kill()
	for _, player in ipairs(randomBots(1)) do
		player:addHealth(-player:getHealth())
	end
end

local function scatter()
	for _, player in ipairs(randomBots(10)) do
		sendToHub(player)
	end
end

local chaos = { -- {interval in seconds, action}
	{15, raid}, {20, kill}, {30, itemRain}, {60, scatter},
	{SAVE_INTERVAL, function() saveServer() end},
	{CLEAN_INTERVAL, function() cleanMap() end},
}

local tick = GlobalEvent("LoadtestTick")
function tick.onThink()
	local now = os.mtime()
	maxLag = math.max(maxLag, now - lastTick - 1000)
	lastTick = now
	ticks = ticks + 1

	if ticks % STAT_INTERVAL == 0 then
		printStats()
	end
	if CENSUS_INTERVAL > 0 and ticks % CENSUS_INTERVAL == 0 then
		printCensus()
	end

	repopulate()
	if CHAOS then
		for _, entry in ipairs(chaos) do
			if entry[1] > 0 and ticks % entry[1] == 0 then
				local ok, err = pcall(entry[2])
				if not ok then
					print("LOADTEST chaos error: " .. tostring(err))
				end
			end
		end
	end
	return true
end
tick:interval(1000)
tick:register()

print("LOADTEST script active")
