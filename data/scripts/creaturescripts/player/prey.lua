local login = CreatureEvent("PreyLogin")

function login.onLogin(player)
	if Prey.isEnabled() then
		Prey.login(player)
	end
	return true
end

login:register()

local logout = CreatureEvent("PreyLogout")

function logout.onLogout(player)
	Prey.logout(player)
	return true
end

logout:register()
