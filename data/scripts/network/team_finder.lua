-- Requests from the Team Finder window (data/scripts/lib/team_finder.lua).
local leader = PacketHandler(0x2C)

function leader.onReceive(player, msg) TeamFinder.onLeaderAction(player, msg) end

leader:register()

local member = PacketHandler(0x2D)

function member.onReceive(player, msg) TeamFinder.onMemberAction(player, msg) end

member:register()
