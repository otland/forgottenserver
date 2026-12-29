-- The Cyclopedia's bosstiary and boss slots.
local info = PacketHandler(0xAE)

function info.onReceive(player, msg) Bosstiary.sendInfo(player) end

info:register()

local slots = PacketHandler(0xAF)

function slots.onReceive(player, msg) Bosstiary.sendSlots(player) end

slots:register()

local slotAction = PacketHandler(0xB0)

function slotAction.onReceive(player, msg)
	local slot = msg:getByte()
	Bosstiary.setSlot(player, slot, msg:getU32())
end

slotAction:register()
