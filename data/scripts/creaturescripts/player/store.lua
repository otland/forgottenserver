local login = CreatureEvent("StoreLogin")

function login.onLogin(player)
	Store.sendBalance(player)
	return true
end

login:register()

local logout = CreatureEvent("StoreLogout")

function logout.onLogout(player)
	Store.forget(player)
	return true
end

logout:register()
