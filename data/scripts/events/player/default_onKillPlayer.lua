-- Counts an unjustified kill against the killer, or takes revenge for one. The rules are in
-- data/lib/core/unjustified_kills.lua.
local event = Event()

function event.onKillPlayer(player, target, unjustified)
	if unjustified then
		player:addUnjustifiedKill(target)
	elseif player:getRevengeKills(target:getGuid()) > 0 then
		player:takeRevenge(target)
	end
end

event:register()
