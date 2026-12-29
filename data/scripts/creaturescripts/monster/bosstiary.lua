-- A boss's death counts for the bosstiary of everyone who fought it.
local death = CreatureEvent("BosstiaryKill")

function death.onDeath(creature, corpse)
	local monster = creature:getMonster()
	if monster then
		Bosstiary.onBossDeath(monster)
	end
	return true
end

death:register()

local startup = GlobalEvent("BosstiaryBosses")

function startup.onStartup()
	Bosstiary.registerEvents()
	return true
end

startup:register()

-- on a reload the monster types are already there
if next(Game.getMonsterTypes()) then
	Bosstiary.registerEvents()
end
