-- The store window's requests.
local open = PacketHandler(0xFA)

function open.onReceive(player, msg) Store.open(player) end

open:register()

local requestOffers = PacketHandler(0xFB)

function requestOffers.onReceive(player, msg) Store.requestOffers(player, msg) end

requestOffers:register()

local buy = PacketHandler(0xFC)

function buy.onReceive(player, msg) Store.buy(player, msg:getU32()) end

buy:register()

local openHistory = PacketHandler(0xFD)

function openHistory.onReceive(player, msg) Store.sendHistory(player, 0, msg:getByte()) end

openHistory:register()

local requestHistory = PacketHandler(0xFE)

function requestHistory.onReceive(player, msg) Store.sendHistory(player, msg:getU32()) end

requestHistory:register()

local transfer = PacketHandler(0xEF)

function transfer.onReceive(player, msg)
	local receiver = msg:getString()
	Store.transfer(player, receiver, msg:getU32())
end

transfer:register()
