local login = CreatureEvent("DailyRewardLogin")

function login.onLogin(player)
	DailyReward.login(player)
	player:registerEvent("DailyRewardThink")
	return true
end

login:register()

local think = CreatureEvent("DailyRewardThink")

function think.onThink(creature, interval)
	local player = creature:getPlayer()
	if player then
		DailyReward.onThink(player, interval)
	end
	return true
end

think:register()

local logout = CreatureEvent("DailyRewardLogout")

function logout.onLogout(player)
	DailyReward.logout(player)
	return true
end

logout:register()
