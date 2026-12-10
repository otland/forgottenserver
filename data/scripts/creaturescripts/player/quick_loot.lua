local function sendContainers(player)
	QuickLoot.sendContainers(player)
	return true
end

local login = CreatureEvent("QuickLootLogin")
login.onLogin = sendContainers
login:register()

local reconnect = CreatureEvent("QuickLootReconnect")
reconnect.onReconnect = sendContainers
reconnect:register()

-- the client sends its loot list again when it connects
local logout = CreatureEvent("QuickLootLogout")
function logout.onLogout(player)
	QuickLoot.filters[player:getGuid()] = nil
	return true
end
logout:register()
