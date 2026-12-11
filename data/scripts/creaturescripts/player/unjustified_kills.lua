-- Who the player can take revenge on, and the unjustified points window, when it connects.
local login = CreatureEvent("UnjustifiedKillsLogin")

function login.onLogin(player)
	player:loadRevengeKills()
	player:sendUnjustifiedPoints()
	return true
end

login:register()

local reconnect = CreatureEvent("UnjustifiedKillsReconnect")

function reconnect.onReconnect(player)
	player:sendUnjustifiedPoints()
end

reconnect:register()
