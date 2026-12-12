-- The imbuements' effects: on every creature's health changes, while the player is logged in, and each second.
local health = CreatureEvent("ImbuingHealth")
health.onHealthChange = Imbuing.onHealthChange
health:register()

local login = CreatureEvent("ImbuingLogin")

function login.onLogin(player)
	player:registerEvent("ImbuingHealth")
	player:registerEvent("ImbuingLogout")
	Imbuing.update(player)
	return true
end

login:register()

local logout = CreatureEvent("ImbuingLogout")

function logout.onLogout(player)
	Imbuing.forget(player)
	return true
end

logout:register()

local think = GlobalEvent("Imbuing")

function think.onThink(interval)
	for _, player in ipairs(Game.getPlayers()) do
		Imbuing.onThink(player)
	end
	return true
end

think:interval(1000)
think:register()

-- equipping or taking off an item changes the effects at once
local moved = Event()

moved.onItemMoved = function(self, item, count, fromPosition, toPosition, fromCylinder, toCylinder)
	if fromPosition.x == CONTAINER_POSITION or toPosition.x == CONTAINER_POSITION then
		Imbuing.update(self)
	end
end

moved:register()

-- The monster types are loaded after the scripts at startup, and again before them on a reload.
local function registerMonsters()
	for _, monsterType in pairs(Game.getMonsterTypes()) do
		monsterType:registerEvent("ImbuingHealth")
	end
end

local startup = GlobalEvent("ImbuingMonsters")

function startup.onStartup()
	registerMonsters()
	return true
end

startup:register()

if next(Game.getMonsterTypes()) then
	registerMonsters()
end
