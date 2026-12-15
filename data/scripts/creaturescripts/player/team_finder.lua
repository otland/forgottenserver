local logout = CreatureEvent("TeamFinderLogout")

function logout.onLogout(player)
	TeamFinder.logout(player)
	return true
end

logout:register()
