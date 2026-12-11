-- Damage taken from a boss and healing given count towards a player's share of the boss's loot.
local health = CreatureEvent("RewardChestPlayerHealth")

function health.onHealthChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if attacker then
		if primaryType == COMBAT_HEALING then
			Reward.addHealing(attacker, creature, primaryDamage)
		elseif Reward.fights[attacker:getId()] or Reward.isRewardBoss(attacker) then
			Reward.addDamageIn(attacker, creature, primaryDamage + secondaryDamage)
		end
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

health:register()

local login = CreatureEvent("RewardChestLogin")

function login.onLogin(player)
	player:registerEvent("RewardChestPlayerHealth")
	Reward.clean(player)
	return true
end

login:register()
