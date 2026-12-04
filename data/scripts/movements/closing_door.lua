local closingDoor = MoveEvent()

function closingDoor.onStepOut(creature, item, position, fromPosition)
	local tile = Tile(position)
	if tile:getCreatureCount() > 0 then
		return true
	end

	-- Push the items on the door east or south, to the first of the two that takes them, or else onto the tile the
	-- creature stepped to. An item that fits nowhere stays on the door.
	local candidates = {Position(position.x + 1, position.y, position.z), Position(position.x, position.y + 1, position.z)}
	local toPosition = creature:getPosition()
	if toPosition.z == position.z and position:getDistance(toPosition) == 1 then
		candidates[#candidates + 1] = toPosition
	end

	local targets = {}
	for _, candidate in ipairs(candidates) do
		targets[#targets + 1] = Tile(candidate)
	end

	for i = tile:getThingCount() - 1, 0, -1 do
		local thing = tile:getThing(i)
		if thing and thing:isItem() and thing:getUniqueId() ~= item.uid and thing:getType():isMovable() then
			for _, target in ipairs(targets) do
				if target:queryAdd(thing) == RETURNVALUE_NOERROR and thing:moveTo(target:getPosition()) then
					break
				end
			end
		end
	end

	item:transform(item.itemid - 1)
	return true
end

for _, i in ipairs(openLevelDoors) do
	closingDoor:id(i)
end
for _, i in ipairs(openQuestDoors) do
	closingDoor:id(i)
end
closingDoor:register()
