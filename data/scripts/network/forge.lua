local exhausted = {}

local function isExhausted(player)
	local now = os.mtime()
	local guid = player:getGuid()
	if exhausted[guid] and exhausted[guid] > now then
		return true
	end
	exhausted[guid] = now + 500
	return false
end

local enter = PacketHandler(0xBF)

function enter.onReceive(player, msg)
	if isExhausted(player) or not Forge.isAtForge(player) then
		return
	end

	local action = msg:getByte()
	if action == Forge.ACTION_FUSION or action == Forge.ACTION_TRANSFER then
		local convergence = msg:getByte() ~= 0
		local firstClientId = msg:getU16()
		local firstTier = msg:getByte()
		local secondClientId = msg:getU16()
		local improveChance = msg:getByte() ~= 0
		local reduceTierLoss = msg:getByte() ~= 0
		if convergence then
			return
		end

		if action == Forge.ACTION_FUSION then
			if firstClientId == secondClientId then
				Forge.fuse(player, firstClientId, firstTier, improveChance, reduceTierLoss)
			end
		else
			Forge.transfer(player, firstClientId, firstTier, secondClientId)
		end
		return
	end

	Forge.convert(player, action)
end

enter:register()

local history = PacketHandler(0xC0)

function history.onReceive(player, msg)
	if isExhausted(player) or not Forge.isAtForge(player) then
		return
	end
	Forge.sendHistory(player, msg:getByte())
end

history:register()
