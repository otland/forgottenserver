-- The client forgets its bestiary tracker when it connects, so it is sent again.
local function sendTracker(player)
	if #player:getTrackedBestiary() > 0 then
		player:sendBestiaryTracker()
	end
	return true
end

local login = CreatureEvent("BestiaryTrackerLogin")
login.onLogin = sendTracker
login:register()

local reconnect = CreatureEvent("BestiaryTrackerReconnect")
reconnect.onReconnect = sendTracker
reconnect:register()
