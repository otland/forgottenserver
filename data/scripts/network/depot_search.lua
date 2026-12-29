-- the kind of item each player last looked up, as the client opens the containers of the results by position only
local searched = {}

local exhausted = {}

local function canSearch(player)
	if not DepotSearch.isAvailable(player) then
		return false
	end

	local now = os.mtime()
	local guid = player:getGuid()
	if exhausted[guid] and exhausted[guid] > now then
		player:sendCancelMessage(RETURNVALUE_YOUAREEXHAUSTED)
		return false
	end
	exhausted[guid] = now + 500
	return true
end

local function readItemKind(msg)
	local itemType = Game.getItemTypeByClientId(msg:getU16())
	if not itemType or itemType:getId() == 0 then
		return nil
	end
	return itemType, itemType:getClassification() > 0 and msg:getByte() or 0
end

local open = PacketHandler(0x92)

function open.onReceive(player, msg)
	if canSearch(player) then
		DepotSearch.sendItems(player)
	end
end

open:register()

local close = PacketHandler(0x93)

function close.onReceive(player, msg)
	searched[player:getGuid()] = nil
	DepotSearch.close(player)
end

close:register()

local item = PacketHandler(0x94)

function item.onReceive(player, msg)
	local itemType, tier = readItemKind(msg)
	if itemType and canSearch(player) then
		searched[player:getGuid()] = {itemType = itemType, tier = tier}
		DepotSearch.sendItem(player, itemType, tier)
	end
end

item:register()

local parent = PacketHandler(0x95)

function parent.onReceive(player, msg)
	local position = msg:getPosition()
	local kind = searched[player:getGuid()]
	if kind and position.x == 0xFFFF and canSearch(player) then
		DepotSearch.openParent(player, kind.itemType, kind.tier, position.y, position.z)
	end
end

parent:register()

local retrieve = PacketHandler(0x29)

function retrieve.onReceive(player, msg)
	local itemType, tier = readItemKind(msg)
	local fromDepot = msg:getByte() == 1
	if itemType and canSearch(player) then
		DepotSearch.retrieve(player, itemType, tier, fromDepot)
	end
end

retrieve:register()

local logout = CreatureEvent("DepotSearchLogout")

function logout.onLogout(player)
	searched[player:getGuid()] = nil
	exhausted[player:getGuid()] = nil
	return true
end

logout:register()
