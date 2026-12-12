local login = CreatureEvent("XpBoostLogin")

function login.onLogin(player)
	XpBoost.login(player)
	return true
end

login:register()

local logout = CreatureEvent("XpBoostLogout")

function logout.onLogout(player)
	XpBoost.logout(player)
	return true
end

logout:register()
