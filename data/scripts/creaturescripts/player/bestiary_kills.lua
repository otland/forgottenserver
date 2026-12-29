local BESTIARY_PARTY_KILL_SHARING = true

local function getKillersForBestiary(monster)
	if not BESTIARY_PARTY_KILL_SHARING then
		return monster:getKillers(true)
	end

	local killers = {}
	for _, killer in pairs(monster:getKillers(true)) do
		local party = killer:getParty()
		if party then
			for _, member in pairs({party:getLeader(), unpack(party:getMembers())}) do
				if party:isMemberSharingExp(member) then
					killers[member:getId()] = member
				end
			end
		else
			killers[killer:getId()] = killer
		end
	end
	return killers
end

-- onKill runs for the last hit and again for the most damage when someone else did it; each death counts once
local counted = {}

local creatureEvent = CreatureEvent("BestiaryKills")

function creatureEvent.onKill(player, target)
	local monster = target:getMonster()
	if not monster or monster:getMaster() then
		return true
	end

	local raceId = monster:getType():getBestiaryInfo().raceId
	if raceId == 0 then
		return true
	end

	local monsterId = monster:getId()
	if counted[monsterId] then
		return true
	end
	counted[monsterId] = true
	addEvent(function() counted[monsterId] = nil end, 0)

	for _, killer in pairs(getKillersForBestiary(monster)) do
		killer:addBestiaryKills(raceId)
		if killer:isBestiaryTracked(raceId) then
			killer:sendBestiaryTracker()
		end
		PreyTasks.onKill(killer, raceId)
	end
	return true
end

creatureEvent:register()
