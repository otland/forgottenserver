local forge = Action()

function forge.onUse(player, item, fromPosition, target, toPosition, isHotkey)
	Forge.use(player, item:getPosition())
	return true
end

local registered = false
for _, clientId in ipairs(Forge.forgeClientIds) do
	local itemType = Game.getItemTypeByClientId(clientId)
	if itemType and itemType:getId() ~= 0 then
		forge:id(itemType:getId())
		registered = true
	end
end

if registered then
	forge:register()
end
