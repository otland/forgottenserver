-- Reward chest: when a boss dies, everyone who fought it gets their own loot in a reward container, by how much
-- they did in the fight. They take it from the boss's corpse, or later from a reward chest in a depot.
Reward = {
	-- how long rewards stay in the reward chest
	keepTime = 7 * 24 * 60 * 60,

	-- [boss creature id] = {[player guid] = {damageOut = n, damageIn = n, healing = n}}
	fights = {}
}

local lastRewardId = 0

function Reward.isEnabled() return configManager.getBoolean(configKeys.REWARD_CHEST) end

-- Which monsters share their loot this way. By default every boss, but not summons.
function Reward.isRewardBoss(monster)
	return Reward.isEnabled() and monster:isMonster() and monster:getType():isBoss() and not monster:getMaster()
end

-- The share of the loot chances a participant gets: the normal chances for at least an equal share of the fight,
-- and less for a smaller part. A score is the average of the shares of damage dealt, damage taken and healing.
function Reward.getLootFactor(score, participants) return math.min(1, score * participants) end

local function getStats(bossId, guid)
	local fight = Reward.fights[bossId]
	if not fight then
		fight = {}
		Reward.fights[bossId] = fight
	end

	local stats = fight[guid]
	if not stats then
		stats = {damageOut = 0, damageIn = 0, healing = 0}
		fight[guid] = stats
	end
	return stats
end

-- the player behind an attacker, for summons their master
local function getPlayer(creature)
	if not creature then
		return nil
	end
	if creature:isPlayer() then
		return creature
	end
	local master = creature:getMaster()
	return master and master:isPlayer() and master or nil
end

function Reward.addDamageOut(boss, attacker, amount)
	local player = getPlayer(attacker)
	if player and amount > 0 then
		local stats = getStats(boss:getId(), player:getGuid())
		stats.damageOut = stats.damageOut + amount
	end
end

function Reward.addDamageIn(boss, player, amount)
	if amount > 0 then
		local stats = getStats(boss:getId(), player:getGuid())
		stats.damageIn = stats.damageIn + amount
	end
end

-- healing counts for the fights the healed player takes part in
function Reward.addHealing(healer, target, amount)
	local player = getPlayer(healer)
	if not player or amount <= 0 then
		return
	end

	local targetGuid = target:getGuid()
	for bossId, fight in pairs(Reward.fights) do
		if not Creature(bossId) then
			Reward.fights[bossId] = nil
		elseif fight[targetGuid] then
			local stats = getStats(bossId, player:getGuid())
			stats.healing = stats.healing + amount
		end
	end
end

-- the scores of the participants, from 0 to 1, by player guid
function Reward.getScores(bossId)
	local fight = Reward.fights[bossId] or {}
	local totals = {damageOut = 0, damageIn = 0, healing = 0}
	for _, stats in pairs(fight) do
		for key in pairs(totals) do
			totals[key] = totals[key] + stats[key]
		end
	end

	local parts = 0
	for _, total in pairs(totals) do
		if total > 0 then
			parts = parts + 1
		end
	end

	local scores = {}
	for guid, stats in pairs(fight) do
		local score = 0
		for key, total in pairs(totals) do
			if total > 0 then
				score = score + stats[key] / total
			end
		end
		if score > 0 then
			scores[guid] = score / parts
		end
	end
	return scores
end

-- The loot a boss shares, in the form of MonsterType:getLoot().
function Reward.getLoot(monsterType) return monsterType:getLoot() end

local function createLoot(container, monsterType, factor)
	for _, entry in ipairs(Reward.getLoot(monsterType)) do
		local scaled = setmetatable({chance = math.floor(entry.chance * factor)}, {__index = entry})
		container:createLootItem(scaled)
	end
end

local function nextRewardId()
	-- the time of the kill, kept unique for bosses that die in the same second
	lastRewardId = math.max(os.time(), lastRewardId + 1)
	return lastRewardId
end

-- Gives each participant their loot and marks the corpse, so that opening it shows a participant their own.
function Reward.share(boss, corpse)
	local bossId = boss:getId()
	local scores = Reward.getScores(bossId)
	Reward.fights[bossId] = nil

	local participants = 0
	for _ in pairs(scores) do
		participants = participants + 1
	end
	if participants == 0 then
		return
	end

	local rewardId = nextRewardId()
	if corpse and corpse:isContainer() then
		corpse:setCustomAttribute("rewardId", rewardId)
	end

	local monsterType = boss:getType()
	local staminaSystem = configManager.getBoolean(configKeys.STAMINA_SYSTEM)
	for guid, score in pairs(scores) do
		local reward = Game.createItem(ITEM_REWARD_CONTAINER, 1)
		reward:setAttribute(ITEM_ATTRIBUTE_DATE, rewardId)

		local player = Player(guid)
		-- as with other loot, players without stamina left get none
		if not player or not staminaSystem or player:getStamina() > 840 then
			-- the bosstiary's loot bonus gives more rolls
			for _ = 1, Bosstiary.getLootRolls(player, monsterType) do
				createLoot(reward, monsterType, Reward.getLootFactor(score, participants))
			end
		end

		local text = reward:getSize() > 0 and reward:getContentDescription() or "nothing"
		Game.withPlayer(guid, function(p)
			p:getRewardChest():addItemEx(reward, INDEX_WHEREEVER, FLAG_NOLIMIT)
		end)

		if player then
			player:sendTextMessage(MESSAGE_LOOT, string.format(
				"The following items dropped by %s are available in your reward chest: %s.",
				monsterType:getNameDescription(), text))
		end
	end
end

-- Removes rewards that are empty or older than keepTime.
function Reward.clean(player)
	local chest = player:getRewardChest()
	local oldest = os.time() - Reward.keepTime
	for index = chest:getSize() - 1, 0, -1 do
		local reward = chest:getItem(index)
		if reward and (reward:getSize() == 0 or reward:getAttribute(ITEM_ATTRIBUTE_DATE) < oldest) then
			reward:remove()
		end
	end
end
