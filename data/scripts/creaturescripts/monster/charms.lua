-- Charms work through events on every creature with a bestiary entry.
local health = CreatureEvent("CharmsMonsterHealth")

function health.onHealthChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin,
		critical)
	if attacker and attacker:isPlayer() and primaryType ~= COMBAT_HEALING and Charms.isAttack(origin) then
		return Charms.onPlayerAttack(attacker, creature, primaryDamage, primaryType, secondaryDamage, secondaryType,
			critical)
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

health:register()

local death = CreatureEvent("CharmsMonsterDeath")

function death.onDeath(creature, corpse, killer, mostDamageKiller)
	if killer and killer:isPlayer() then
		Charms.onKill(killer, creature)
	end
	return true
end

death:register()

-- The monster types are loaded after the scripts at startup, and again before them on a reload.
local function registerMonsters()
	for _, monsterType in pairs(Game.getMonsterTypes()) do
		if monsterType:getBestiaryInfo().raceId ~= 0 then
			monsterType:registerEvent("CharmsMonsterHealth")
			monsterType:registerEvent("CharmsMonsterDeath")
		end
	end
end

local startup = GlobalEvent("CharmsMonsters")

function startup.onStartup()
	registerMonsters()
	return true
end

startup:register()

if next(Game.getMonsterTypes()) then
	registerMonsters()
end
