-- The client is told its exiva options when it connects.
local function sendOptions(player)
	if ExivaRestrictions.isEnabled() then
		ExivaRestrictions.send(player)
	end
	return true
end

local login = CreatureEvent("ExivaRestrictionsLogin")
login.onLogin = sendOptions
login:register()

local reconnect = CreatureEvent("ExivaRestrictionsReconnect")
reconnect.onReconnect = sendOptions
reconnect:register()
