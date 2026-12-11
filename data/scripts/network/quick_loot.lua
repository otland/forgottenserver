local function readThing(player, msg)
	local position = msg:getPosition()
	local clientId = msg:getU16()
	local stackpos = msg:getByte()

	local thing
	if position.x == 0xFFFF then
		if bit.band(position.y, 0x40) ~= 0 then
			local container = player:getContainerById(bit.band(position.y, 0x0F))
			thing = container and container:getItem(position.z)
		else
			thing = player:getSlotItem(position.y)
		end
	else
		local tile = Tile(position)
		thing = tile and tile:getThing(stackpos)
		if not (thing and thing:isItem() and ItemType(thing:getId()):getClientId() == clientId) and tile then
			thing = nil
			for _, item in ipairs(tile:getItems() or {}) do
				if ItemType(item:getId()):getClientId() == clientId then
					thing = item
					break
				end
			end
		end
	end

	if not thing or not thing:isItem() or ItemType(thing:getId()):getClientId() ~= clientId then
		return nil
	end
	return thing
end

local quickLoot = PacketHandler(0x8F)

function quickLoot.onReceive(player, msg)
	local item = readThing(player, msg)
	if not item then
		return
	end

	if item:isContainer() and ItemType(item:getId()):isCorpse() then
		QuickLoot.lootCorpse(player, item)
		return
	end

	-- a single item in a corpse the player opened
	local corpse = item:getParent()
	if corpse and corpse.isContainer and corpse:isContainer() and ItemType(corpse:getId()):isCorpse() then
		QuickLoot.lootCorpse(player, corpse, item)
	end
end

quickLoot:register()

local lootContainer = PacketHandler(0x90)

function lootContainer.onReceive(player, msg)
	local action = msg:getByte()
	if action == 0 then
		local category = msg:getByte()
		local container = readThing(player, msg)
		if container then
			QuickLoot.assign(player, category, container)
		end
	elseif action == 1 then
		QuickLoot.clear(player, msg:getByte())
	elseif action == 2 then
		local container = QuickLoot.getContainers(player)[msg:getByte()]
		if container then
			player:openContainer(container)
		end
	elseif action == 3 then
		QuickLoot.setFallback(player, msg:getByte() == 1)
	else
		return
	end
	QuickLoot.sendContainers(player)
end

lootContainer:register()

local filter = PacketHandler(0x91)

function filter.onReceive(player, msg)
	local filterType = msg:getByte()
	local items = {}
	for i = 1, msg:getU16() do
		items[i] = msg:getU16()
	end
	QuickLoot.setFilter(player, filterType, items)
end

filter:register()
