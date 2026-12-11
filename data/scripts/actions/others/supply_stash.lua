local supplyStash = Action()

function supplyStash.onUse(player, item, fromPosition, target, toPosition, isHotkey)
	if not SupplyStash.isAvailable(player) then
		return false
	end
	SupplyStash.send(player)
	return true
end

supplyStash:id(31406)
supplyStash:register()
