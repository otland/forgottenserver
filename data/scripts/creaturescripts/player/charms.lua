local health = CreatureEvent("CharmsPlayerHealth")

function health.onHealthChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if attacker and attacker:isMonster() and primaryType ~= COMBAT_HEALING and Charms.isAttack(origin) then
		return Charms.onCreatureAttack(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType)
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

health:register()

local mana = CreatureEvent("CharmsPlayerMana")

function mana.onManaChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if attacker and attacker:isMonster() and primaryType == COMBAT_MANADRAIN and
			Charms.onManaDrain(creature, attacker, math.abs(primaryDamage + secondaryDamage)) then
		return 0, primaryType, 0, secondaryType
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

mana:register()

local prepareDeath = CreatureEvent("CharmsPlayerPrepareDeath")

function prepareDeath.onPrepareDeath(creature, killer)
	if killer and killer:isMonster() then
		Charms.onKilledBy(creature, killer)
	end
	return true
end

prepareDeath:register()

local login = CreatureEvent("CharmsLogin")

function login.onLogin(player)
	player:registerEvent("CharmsPlayerHealth")
	player:registerEvent("CharmsPlayerMana")
	player:registerEvent("CharmsPlayerPrepareDeath")
	return true
end

login:register()

local logout = CreatureEvent("CharmsLogout")

function logout.onLogout(player)
	Charms.forget(player)
	return true
end

logout:register()
