-- Team Finder: premium players list a team for a boss, a hunt or a quest, with a level range, the vocations they want
-- and the free slots left. Other players browse the open teams and apply; the leader accepts, invites or declines
-- them. Teams live in memory and end when the leader removes them or logs out. A team is not a party: players still
-- form a party to share experience and loot.

-- [leaderGuid] = team; kept across a script reload
local teams = TeamFinder and TeamFinder.teams or {}

TeamFinder = {
	premiumOnly = true, -- only premium players assemble or join teams, as on official servers

	-- what the leader asks for (0x2C)
	LEADER_ACTION_VIEW = 0,
	LEADER_ACTION_REMOVE = 1,
	LEADER_ACTION_MEMBER_STATUS = 2,
	LEADER_ACTION_ASSEMBLE = 3,

	-- what a player looking for a team asks for (0x2D)
	MEMBER_ACTION_LIST = 0,
	MEMBER_ACTION_APPLY = 1,
	MEMBER_ACTION_WITHDRAW = 2,

	-- activities, each followed by its own ids in the packets
	TYPE_NONE = 0,
	TYPE_BOSS = 1, -- boss id
	TYPE_HUNT = 2, -- hunt type and hunt area
	TYPE_QUEST = 3, -- quest id

	-- a player's status in a team, as the client shows it
	STATUS_NONE = 0,
	STATUS_APPLIED = 1,
	STATUS_INVITED = 2,
	STATUS_ACCEPTED = 3,
	STATUS_DECLINED = 4,
}
TeamFinder.teams = teams

local function message(player, text) player:sendTextMessage(MESSAGE_STATUS_SMALL, text) end

local function notify(player, text) player:sendTextMessage(MESSAGE_STATUS_DEFAULT, text) end

local function canUse(player)
	if TeamFinder.premiumOnly and not player:isPremium() then
		message(player, "You need a premium account to use the Team Finder.")
		return false
	end
	return true
end

function TeamFinder.getTeam(leaderGuid) return teams[leaderGuid] end

-- Leader guids in a stable order, so the list does not reshuffle between requests.
local function sortedLeaders()
	local leaders = {}
	for leaderGuid in pairs(teams) do
		leaders[#leaders + 1] = leaderGuid
	end
	table.sort(leaders)
	return leaders
end

-- Occupied slots, the leader included.
local function occupiedSlots(team) return team.teamSlots - team.freeSlots end

local function addActivity(msg, team)
	msg:addByte(team.teamType)
	if team.teamType == TeamFinder.TYPE_BOSS then
		msg:addU16(team.bossId)
	elseif team.teamType == TeamFinder.TYPE_HUNT then
		msg:addU16(team.huntType)
		msg:addU16(team.huntArea)
	elseif team.teamType == TeamFinder.TYPE_QUEST then
		msg:addU16(team.questId)
	end
end

local function addMember(msg, player, status)
	msg:addU32(player:getGuid())
	msg:addString(player:getName())
	msg:addU16(math.min(player:getLevel(), 0xFFFF))
	msg:addByte(player:getVocation():getClientId())
	msg:addByte(status)
end

-- The leader's window (0x2C): the team settings and its members. Nothing is sent when the player leads no team:
-- the 13.10 client answers the "up to date" flag (0x01) with a new request at once, which floods the server.
function TeamFinder.sendLeaderWindow(player)
	local team = teams[player:getGuid()]
	if not team then
		return
	end

	local msg = NetworkMessage()
	msg:addByte(0x2C)
	msg:addByte(0x00)
	msg:addU16(team.minLevel)
	msg:addU16(team.maxLevel)
	msg:addByte(team.vocations)
	msg:addU16(team.teamSlots)
	msg:addU16(team.freeSlots)
	msg:addU32(team.startTime)
	addActivity(msg, team)

	local members = {}
	for memberGuid, status in pairs(team.members) do
		local member = Player(memberGuid)
		if member then
			members[#members + 1] = {member = member, status = status}
		end
	end
	table.sort(members, function(a, b) return a.member:getGuid() < b.member:getGuid() end)

	msg:addU16(#members + 1)
	addMember(msg, player, TeamFinder.STATUS_ACCEPTED)
	for _, entry in ipairs(members) do
		addMember(msg, entry.member, entry.status)
	end
	msg:sendToPlayer(player)
	msg:delete()
end

-- The list of open teams (0x2D), with the status of the player in each.
function TeamFinder.sendTeamList(player)
	local guid = player:getGuid()
	local entries = {}
	for _, leaderGuid in ipairs(sortedLeaders()) do
		local leader = Player(leaderGuid)
		if leader then
			entries[#entries + 1] = {leader = leader, team = teams[leaderGuid]}
		end
	end

	local msg = NetworkMessage()
	msg:addByte(0x2D)
	msg:addByte(0x00) -- the client was not sending requests too fast
	msg:addU16(#entries)
	for _, entry in ipairs(entries) do
		local team = entry.team
		msg:addU32(entry.leader:getGuid())
		msg:addString(entry.leader:getName())
		msg:addU16(team.minLevel)
		msg:addU16(team.maxLevel)
		msg:addByte(team.vocations)
		msg:addU16(team.teamSlots)
		msg:addU16(occupiedSlots(team))
		msg:addU32(team.startTime)
		addActivity(msg, team)
		msg:addByte(team.members[guid] or TeamFinder.STATUS_NONE)
	end
	msg:sendToPlayer(player)
	msg:delete()
end

-- Removes a player from a team they applied to or joined; an accepted member frees their slot.
local function removeMember(team, memberGuid)
	if team.members[memberGuid] == TeamFinder.STATUS_ACCEPTED then
		team.freeSlots = math.min(team.teamSlots, team.freeSlots + 1)
	end
	team.members[memberGuid] = nil
end

-- Reads the team settings the leader sent and lists the team, or updates it if it is already listed.
local function assemble(player, msg)
	local minLevel = msg:getU16()
	local maxLevel = msg:getU16()
	local vocations = msg:getByte()
	local teamSlots = msg:getU16()
	local freeSlots = msg:getU16()
	local withParty = msg:getByte() == 1
	local startTime = msg:getU32()
	local teamType = msg:getByte()

	local bossId, huntType, huntArea, questId = 0, 0, 0, 0
	if teamType == TeamFinder.TYPE_BOSS then
		bossId = msg:getU16()
	elseif teamType == TeamFinder.TYPE_HUNT then
		huntType = msg:getU16()
		huntArea = msg:getU16()
	elseif teamType == TeamFinder.TYPE_QUEST then
		questId = msg:getU16()
	elseif teamType ~= TeamFinder.TYPE_NONE then
		return
	end

	if not canUse(player) then
		return
	end

	if teamSlots < 2 or freeSlots >= teamSlots or (maxLevel ~= 0 and maxLevel < minLevel) then
		message(player, "These team settings are not valid.")
		return
	end

	local guid = player:getGuid()
	local team = teams[guid]
	if not team then
		team = {members = {}}
		teams[guid] = team
	end

	team.minLevel = minLevel
	team.maxLevel = maxLevel
	team.vocations = vocations
	team.teamSlots = teamSlots
	team.freeSlots = freeSlots
	team.startTime = startTime
	team.teamType = teamType
	team.bossId = bossId
	team.huntType = huntType
	team.huntArea = huntArea
	team.questId = questId

	-- the party joins the team; the free slots the client sent already leave room for it
	local party = player:getParty()
	if withParty and party then
		local partyPlayers = party:getMembers()
		partyPlayers[#partyPlayers + 1] = party:getLeader()
		for _, member in ipairs(partyPlayers) do
			local memberGuid = member:getGuid()
			if memberGuid ~= guid then
				team.members[memberGuid] = TeamFinder.STATUS_ACCEPTED
			end
		end
	end
end

local function setMemberStatus(player, memberGuid, status)
	local team = teams[player:getGuid()]
	if not team then
		return
	end

	local current = team.members[memberGuid]
	local member = Player(memberGuid)
	if not current or not member or current == status then
		return
	end

	if status == TeamFinder.STATUS_ACCEPTED then
		if team.freeSlots == 0 then
			message(player, "Your team has no free slots left.")
			return
		end
		team.freeSlots = team.freeSlots - 1
		team.members[memberGuid] = status
		notify(member, string.format("%s accepted you into their team.", player:getName()))
	elseif status == TeamFinder.STATUS_INVITED or status == TeamFinder.STATUS_DECLINED then
		removeMember(team, memberGuid)
		team.members[memberGuid] = status
		if status == TeamFinder.STATUS_INVITED then
			notify(member, string.format("%s invited you to their team.", player:getName()))
		else
			notify(member, string.format("%s declined your team finder request.", player:getName()))
		end
	end
end

local function apply(player, leaderGuid)
	local guid = player:getGuid()
	local team = teams[leaderGuid]
	local leader = Player(leaderGuid)
	if not team or not leader or leaderGuid == guid or team.members[guid] then
		return
	end

	if not canUse(player) then
		return
	end

	if teams[guid] then
		message(player, "You cannot join a team while you lead one.")
		return
	end

	local level = player:getLevel()
	if level < team.minLevel or (team.maxLevel ~= 0 and level > team.maxLevel) then
		message(player, "Your level does not match the level range of this team.")
		return
	end

	if team.freeSlots == 0 then
		message(player, "This team has no free slots left.")
		return
	end

	team.members[guid] = TeamFinder.STATUS_APPLIED
	notify(leader, string.format("%s wants to join your team.", player:getName()))
	-- the leader's window has no refresh button, so it is sent again whenever the applicants change
	TeamFinder.sendLeaderWindow(leader)
end

local function withdraw(player, leaderGuid)
	local team = teams[leaderGuid]
	local guid = player:getGuid()
	if not team or not team.members[guid] then
		return
	end

	local accepted = team.members[guid] == TeamFinder.STATUS_ACCEPTED
	removeMember(team, guid)
	local leader = Player(leaderGuid)
	if leader then
		notify(leader, string.format(accepted and "%s left your team." or "%s withdrew their request to join your team.",
			player:getName()))
		TeamFinder.sendLeaderWindow(leader)
	end
end

function TeamFinder.onLeaderAction(player, msg)
	local action = msg:getByte()
	if action == TeamFinder.LEADER_ACTION_REMOVE then
		teams[player:getGuid()] = nil
	elseif action == TeamFinder.LEADER_ACTION_MEMBER_STATUS then
		local memberGuid = msg:getU32()
		setMemberStatus(player, memberGuid, msg:getByte())
	elseif action == TeamFinder.LEADER_ACTION_ASSEMBLE then
		assemble(player, msg)
	elseif action ~= TeamFinder.LEADER_ACTION_VIEW then
		return
	end
	TeamFinder.sendLeaderWindow(player)
end

function TeamFinder.onMemberAction(player, msg)
	local action = msg:getByte()
	if action == TeamFinder.MEMBER_ACTION_APPLY then
		apply(player, msg:getU32())
	elseif action == TeamFinder.MEMBER_ACTION_WITHDRAW then
		withdraw(player, msg:getU32())
	elseif action ~= TeamFinder.MEMBER_ACTION_LIST then
		return
	end
	TeamFinder.sendTeamList(player)
end

-- A leader who logs out removes the team; anyone else leaves every team they applied to or joined.
function TeamFinder.logout(player)
	local guid = player:getGuid()
	teams[guid] = nil
	for leaderGuid, team in pairs(teams) do
		if team.members[guid] then
			removeMember(team, guid)
			local leader = Player(leaderGuid)
			if leader then
				TeamFinder.sendLeaderWindow(leader)
			end
		end
	end
end
