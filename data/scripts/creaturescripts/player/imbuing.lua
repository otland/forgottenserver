-- The imbuements' effects: on the players' health and mana changes, while the player is logged in, and each second.
local health = CreatureEvent("ImbuingHealth")
health.onHealthChange = Imbuing.onHealthChange
health:register()

local mana = CreatureEvent("ImbuingMana")
mana.onManaChange = Imbuing.onManaChange
mana:register()

local login = CreatureEvent("ImbuingLogin")

function login.onLogin(player)
	player:registerEvent("ImbuingHealth")
	player:registerEvent("ImbuingMana")
	player:registerEvent("ImbuingLogout")
	Imbuing.forget(player)
	Imbuing.update(player)
	return true
end

login:register()

local logout = CreatureEvent("ImbuingLogout")

function logout.onLogout(player)
	Imbuing.forget(player, true)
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
