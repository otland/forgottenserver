-- reward shrines open the reward wall, the daily reward is free there
local shrine = Action()

function shrine.onUse(player, item, fromPosition, target, toPosition, isHotkey)
	DailyReward.open(player, item:getPosition())
	return true
end

shrine:id(28376, 28377, 28378, 28379, 28458, 28459)
shrine:register()
