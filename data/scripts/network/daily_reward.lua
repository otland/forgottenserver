-- The reward wall's requests.
local open = PacketHandler(0xD8)

function open.onReceive(player, msg) DailyReward.open(player, false) end

open:register()

local history = PacketHandler(0xD9)

function history.onReceive(player, msg) DailyReward.sendHistory(player) end

history:register()

local collect = PacketHandler(0xDA)

function collect.onReceive(player, msg) DailyReward.collect(player, msg) end

collect:register()
