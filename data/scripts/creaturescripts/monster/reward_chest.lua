-- A boss records the damage players deal to it, and shares its loot among them when it dies.
local health = CreatureEvent("RewardChestBossHealth")

function health.onHealthChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if primaryType ~= COMBAT_HEALING and Reward.isRewardBoss(creature) then
		Reward.addDamageOut(creature, attacker, primaryDamage + secondaryDamage)
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

health:register()

local death = CreatureEvent("RewardChestBossDeath")

function death.onDeath(creature, corpse)
	if Reward.isRewardBoss(creature) then
		Reward.share(creature, corpse)
	end
	return true
end

death:register()

-- The bosses get the events through their monster types. Those are loaded after the scripts at startup, and
-- again before them on a reload.
local function registerBosses()
	if not Reward.isEnabled() then
		return
	end

	for _, monsterType in pairs(Game.getMonsterTypes()) do
		if monsterType:isBoss() then
			monsterType:registerEvent("RewardChestBossHealth")
			monsterType:registerEvent("RewardChestBossDeath")
		end
	end
end

local startup = GlobalEvent("RewardChestBosses")

function startup.onStartup()
	registerBosses()
	return true
end

startup:register()

if next(Game.getMonsterTypes()) then
	registerBosses()
end
