-- The loyalty points come with the account when the player loads; the title and bonus follow from them.
local login = CreatureEvent("LoyaltyLogin")

function login.onLogin(player)
	Loyalty.apply(player)

	local bonus = player:getLoyaltyBonus()
	if bonus > 0 then
		player:sendTextMessage(MESSAGE_STATUS_DEFAULT, string.format(
			"Due to your long-term loyalty to %s, you currently benefit from a %d%% bonus on all of your skills.",
			configManager.getString(configKeys.SERVER_NAME), bonus))
	end
	return true
end

login:register()
