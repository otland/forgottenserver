-- The imbuing window's requests.
local apply = PacketHandler(0xD5)

function apply.onReceive(player, msg)
	local slot = msg:getByte() + 1
	local id = msg:getU32()
	local protection = msg:getByte() == 1
	Imbuing.apply(player, slot, id, protection)
end

apply:register()

local clear = PacketHandler(0xD6)

function clear.onReceive(player, msg)
	Imbuing.remove(player, msg:getByte() + 1)
end

clear:register()

local close = PacketHandler(0xD7)

function close.onReceive(player, msg)
	Imbuing.close(player)
end

close:register()
