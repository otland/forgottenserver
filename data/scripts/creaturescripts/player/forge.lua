-- The prices of the forge, which the client needs when it connects.
local function sendClasses(player)
	Forge.sendClasses(player)
	return true
end

local login = CreatureEvent("ForgeLogin")
login.onLogin = sendClasses
login:register()

local reconnect = CreatureEvent("ForgeReconnect")
reconnect.onReconnect = sendClasses
reconnect:register()

local logout = CreatureEvent("ForgeLogout")

function logout.onLogout(player)
	Forge.users[player:getId()] = nil
	return true
end

logout:register()
