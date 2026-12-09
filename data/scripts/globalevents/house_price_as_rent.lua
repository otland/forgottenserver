local event = GlobalEvent("HousePriceAsRent")

-- Maps often leave the rent of their houses at 0. With housePriceAsRent, such a house pays its price as rent. This runs
-- before the server collects the rent at startup.
function event.onStartup()
	if not configManager.getBoolean(configKeys.HOUSE_PRICE_AS_RENT) then
		return true
	end

	local pricePerTile = configManager.getNumber(configKeys.HOUSE_PRICE)
	if pricePerTile <= 0 then
		return true
	end

	for _, house in ipairs(Game.getHouses()) do
		if house:getRent() == 0 then
			house:setRent(house:getTileCount() * pricePerTile)
		end
	end
	return true
end

event:register()
