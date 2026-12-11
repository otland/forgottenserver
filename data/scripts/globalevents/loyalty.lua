-- Loyalty points are added once a day, and at startup for the days the server was down.
local startup = GlobalEvent("LoyaltyStartup")

function startup.onStartup()
	if not Loyalty.update() then
		print("[Warning - Loyalty] Could not add the loyalty points.")
	end
	return true
end

startup:register()

local daily = GlobalEvent("LoyaltyDaily")

function daily.onThink(interval)
	if not Loyalty.update() then
		print("[Warning - Loyalty] Could not add the loyalty points.")
	end
	return true
end

daily:interval(10 * 60 * 1000)
daily:register()
