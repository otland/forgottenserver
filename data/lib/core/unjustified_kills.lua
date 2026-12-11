-- The rules for unjustified kills: how many within a time give a red or black skull, how long the skulls last, and
-- for how long a victim can take revenge. Player:onKillPlayer (data/scripts/events/player/default_onKillPlayer.lua)
-- applies them; change them here, or replace that event.
local DAY = 24 * 60 * 60

UnjustifiedKills = {
	-- from the hardest: the first skull whose limit is reached is given
	skulls = {
		{skull = SKULL_BLACK, duration = 45 * DAY, limits = {{time = DAY, kills = 6}, {time = 7 * DAY, kills = 10}, {time = 30 * DAY, kills = 20}}},
		{skull = SKULL_RED, duration = 30 * DAY, limits = {{time = DAY, kills = 3}, {time = 7 * DAY, kills = 5}, {time = 30 * DAY, kills = 10}}},
	},
	-- a victim can kill the one who killed it unjustified within this time, without it being unjustified
	revengeTime = 7 * DAY,
}

local function skullRank(skull)
	for rank, rule in ipairs(UnjustifiedKills.skulls) do
		if rule.skull == skull then
			return rank
		end
	end
	return #UnjustifiedKills.skulls + 1
end

-- the unjustified kills of the player within each limit of a rule
function Player.getUnjustifiedKills(self, rule)
	local now = os.time()
	local kills = {}
	for index, limit in ipairs(rule.limits) do
		kills[index] = 0
		local resultId = db.storeQuery(string.format(
			"SELECT COUNT(*) AS `kills` FROM `player_unjustified_kills` WHERE `player_id` = %d AND `time` > %d",
			self:getGuid(), now - limit.time))
		if resultId then
			kills[index] = result.getNumber(resultId, "kills")
			result.free(resultId)
		end
	end
	return kills
end

function Player.addUnjustifiedKill(self, target)
	db.query(string.format(
		"INSERT INTO `player_unjustified_kills` (`player_id`, `target_id`, `time`) VALUES (%d, %d, %d)",
		self:getGuid(), target:getGuid(), os.time()))

	-- the victim can take revenge
	target:setRevengeKills(self:getGuid(), target:getRevengeKills(self:getGuid()) + 1)

	for rank, rule in ipairs(UnjustifiedKills.skulls) do
		local kills = self:getUnjustifiedKills(rule)
		local reached = false
		for index, limit in ipairs(rule.limits) do
			if kills[index] >= limit.kills then
				reached = true
				break
			end
		end

		-- a skull lasts from the last unjustified kill, so another one starts it again
		local current = skullRank(self:getSkull())
		if reached and rank < current then
			self:setSkull(rule.skull)
			self:setSkullTime(rule.duration)
			break
		elseif current == rank then
			self:setSkullTime(rule.duration)
			break
		end
	end

	self:sendUnjustifiedPoints()
end

-- takes revenge on the killer for the oldest of its kills that is not avenged yet
function Player.takeRevenge(self, killer)
	db.query(string.format(
		"UPDATE `player_unjustified_kills` SET `avenged` = 1 WHERE `player_id` = %d AND `target_id` = %d AND "
			.. "`avenged` = 0 AND `time` > %d ORDER BY `time` LIMIT 1",
		killer:getGuid(), self:getGuid(), os.time() - UnjustifiedKills.revengeTime))
	self:setRevengeKills(killer:getGuid(), self:getRevengeKills(killer:getGuid()) - 1)
end

-- the kills the player can still take revenge for, after a login
function Player.loadRevengeKills(self)
	local resultId = db.storeQuery(string.format(
		"SELECT `player_id`, COUNT(*) AS `kills` FROM `player_unjustified_kills` WHERE `target_id` = %d AND "
			.. "`avenged` = 0 AND `time` > %d GROUP BY `player_id`",
		self:getGuid(), os.time() - UnjustifiedKills.revengeTime))
	if resultId then
		repeat
			self:setRevengeKills(result.getNumber(resultId, "player_id"), result.getNumber(resultId, "kills"))
		until not result.next(resultId)
		result.free(resultId)
	end
end

-- the rule the player is getting closer to: the red skull, or the black one with a red skull
function Player.getNextSkullRule(self)
	return UnjustifiedKills.skulls[math.max(1, skullRank(self:getSkull()) - 1)]
end

-- the unjustified points window of the client
function Player.sendUnjustifiedPoints(self)
	local rule = self:getNextSkullRule()
	local kills = self:getUnjustifiedKills(rule)

	local msg = NetworkMessage()
	msg:addByte(0xB7)
	-- the day, the week and the month: how full each is, and how many kills are left
	for index = 1, 3 do
		local limit = rule.limits[index]
		if limit then
			msg:addByte(math.min(100, math.floor(kills[index] * 100 / limit.kills)))
			msg:addByte(math.max(0, limit.kills - kills[index]))
		else
			msg:addByte(0)
			msg:addByte(0)
		end
	end

	local skull = self:getSkull()
	local days = 0
	if skull == SKULL_RED or skull == SKULL_BLACK then
		days = math.min(255, math.ceil(self:getSkullTime() / DAY))
	end
	msg:addByte(days)
	msg:sendToPlayer(self)
	msg:delete()
	return true
end
