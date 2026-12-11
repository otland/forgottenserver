-- Who may find a player with the Find Person spell, as chosen in the client's exiva options.
-- The choices are a bit set in a storage value; the whitelisted players and guilds are in `player_exiva_whitelist`.
ExivaRestrictions = {
	ALLOW_ALL = 1,
	ALLOW_OWN_GUILD = 2,
	ALLOW_OWN_PARTY = 4,
	ALLOW_VIP_LIST = 8,
	ALLOW_PLAYER_WHITELIST = 16,
	ALLOW_GUILD_WHITELIST = 32,

	maxWhitelist = 100, -- names in each whitelist
	maxNamesPerUpdate = 200 -- names read from one packet; more are ignored
}

local options = {"ALLOW_ALL", "ALLOW_OWN_GUILD", "ALLOW_OWN_PARTY", "ALLOW_VIP_LIST", "ALLOW_PLAYER_WHITELIST",
	"ALLOW_GUILD_WHITELIST"}

function ExivaRestrictions.isEnabled()
	return configManager.getBoolean(configKeys.EXIVA_RESTRICTIONS)
end

function ExivaRestrictions.getFlags(player)
	local flags = player:getStorageValue(PlayerStorageKeys.exivaRestrictions)
	if not flags or flags < 0 then
		return ExivaRestrictions.ALLOW_ALL
	end
	return flags
end

local function hasFlag(flags, flag)
	return bit.band(flags, flag) ~= 0
end

local function isWhitelisted(player, guild, targetId)
	local resultId = db.storeQuery(("SELECT 1 FROM `player_exiva_whitelist` WHERE `player_id` = %d AND `guild` = %d AND `target_id` = %d"):format(player:getGuid(), guild and 1 or 0, targetId))
	if not resultId then
		return false
	end
	result.free(resultId)
	return true
end

local function isOnVipList(player, guid)
	local resultId = db.storeQuery(("SELECT 1 FROM `account_viplist` WHERE `account_id` = %d AND `player_id` = %d"):format(player:getAccountId(), guid))
	if not resultId then
		return false
	end
	result.free(resultId)
	return true
end

local function getPartyLeaderId(player)
	local party = player:getParty()
	return party and party:getLeader():getId()
end

-- Whether `caster` may find `target`.
function ExivaRestrictions.canFind(caster, target)
	if not ExivaRestrictions.isEnabled() or caster:getGroup():getAccess() or caster:getId() == target:getId() then
		return true
	end

	local flags = ExivaRestrictions.getFlags(target)
	if hasFlag(flags, ExivaRestrictions.ALLOW_ALL) then
		return true
	end

	-- during a guild war the members of both guilds can always find each other
	if isInWar(caster:getId(), target:getId()) then
		return true
	end

	local casterGuild, targetGuild = caster:getGuild(), target:getGuild()
	if hasFlag(flags, ExivaRestrictions.ALLOW_OWN_GUILD) and casterGuild and targetGuild and casterGuild:getId() == targetGuild:getId() then
		return true
	end

	local leaderId = getPartyLeaderId(caster)
	if hasFlag(flags, ExivaRestrictions.ALLOW_OWN_PARTY) and leaderId and leaderId == getPartyLeaderId(target) then
		return true
	end

	if hasFlag(flags, ExivaRestrictions.ALLOW_VIP_LIST) and isOnVipList(target, caster:getGuid()) then
		return true
	end

	if hasFlag(flags, ExivaRestrictions.ALLOW_PLAYER_WHITELIST) and isWhitelisted(target, false, caster:getGuid()) then
		return true
	end

	return hasFlag(flags, ExivaRestrictions.ALLOW_GUILD_WHITELIST) and casterGuild ~= nil and isWhitelisted(target, true, casterGuild:getId())
end

local function getWhitelist(player, guild)
	local query
	if guild then
		query = "SELECT `g`.`name` FROM `player_exiva_whitelist` `w` JOIN `guilds` `g` ON `g`.`id` = `w`.`target_id` WHERE `w`.`player_id` = %d AND `w`.`guild` = 1 ORDER BY `g`.`name`"
	else
		query = "SELECT `p`.`name` FROM `player_exiva_whitelist` `w` JOIN `players` `p` ON `p`.`id` = `w`.`target_id` WHERE `w`.`player_id` = %d AND `w`.`guild` = 0 ORDER BY `p`.`name`"
	end

	local names = {}
	local resultId = db.storeQuery(query:format(player:getGuid()))
	if resultId then
		repeat
			names[#names + 1] = result.getString(resultId, "name")
		until not result.next(resultId)
		result.free(resultId)
	end
	return names
end

local function countWhitelist(player, guild)
	local resultId = db.storeQuery(("SELECT COUNT(*) AS `count` FROM `player_exiva_whitelist` WHERE `player_id` = %d AND `guild` = %d"):format(player:getGuid(), guild and 1 or 0))
	local count = result.getNumber(resultId, "count")
	result.free(resultId)
	return count
end

local function findId(name, guild)
	local query = guild and "SELECT `id`, `name` FROM `guilds` WHERE `name` = %s" or "SELECT `id`, `name` FROM `players` WHERE `name` = %s AND `deletion` = 0"
	local resultId = db.storeQuery(query:format(db.escapeString(name)))
	if not resultId then
		return nil
	end
	local id, realName = result.getNumber(resultId, "id"), result.getString(resultId, "name")
	result.free(resultId)
	return id, realName
end

-- Adds and removes names of one whitelist; returns the names that were added and removed.
local function updateWhitelist(player, guild, add, remove)
	local added, removed = {}, {}
	for _, name in ipairs(remove) do
		local id, realName = findId(name, guild)
		if id and isWhitelisted(player, guild, id) then
			db.query(("DELETE FROM `player_exiva_whitelist` WHERE `player_id` = %d AND `guild` = %d AND `target_id` = %d"):format(player:getGuid(), guild and 1 or 0, id))
			removed[#removed + 1] = realName
		end
	end

	local count = countWhitelist(player, guild)
	for _, name in ipairs(add) do
		if count >= ExivaRestrictions.maxWhitelist then
			break
		end

		local id, realName = findId(name, guild)
		if id and not (not guild and id == player:getGuid()) and not isWhitelisted(player, guild, id) then
			db.query(("INSERT INTO `player_exiva_whitelist` (`player_id`, `guild`, `target_id`) VALUES (%d, %d, %d)"):format(player:getGuid(), guild and 1 or 0, id))
			added[#added + 1] = realName
			count = count + 1
		end
	end
	return added, removed
end

local function addNames(msg, names)
	msg:addU16(#names)
	for _, name in ipairs(names) do
		msg:addString(name)
	end
end

-- Sends the options with the whitelisted names, and after a change the names that were removed.
function ExivaRestrictions.send(player, playersAdded, playersRemoved, guildsAdded, guildsRemoved)
	if not playersAdded then
		playersAdded, playersRemoved = getWhitelist(player, false), {}
		guildsAdded, guildsRemoved = getWhitelist(player, true), {}
	end

	local flags = ExivaRestrictions.getFlags(player)
	local msg = NetworkMessage()
	msg:addByte(0xCA)
	for _, option in ipairs(options) do
		msg:addByte(hasFlag(flags, ExivaRestrictions[option]) and 1 or 0)
	end
	addNames(msg, playersAdded)
	addNames(msg, playersRemoved)
	addNames(msg, guildsAdded)
	addNames(msg, guildsRemoved)
	msg:sendToPlayer(player)
	msg:delete()
end

local function readNames(msg, budget)
	local names = {}
	for _ = 1, msg:getU16() do
		local name = msg:getString()
		if budget.left > 0 then
			budget.left = budget.left - 1
			names[#names + 1] = name
		end
	end
	return names
end

function ExivaRestrictions.receive(player, msg)
	local flags = 0
	for _, option in ipairs(options) do
		if msg:getByte() ~= 0 then
			flags = bit.bor(flags, ExivaRestrictions[option])
		end
	end

	local budget = {left = ExivaRestrictions.maxNamesPerUpdate}
	local playersAdded, playersRemoved = readNames(msg, budget), readNames(msg, budget)
	local guildsAdded, guildsRemoved = readNames(msg, budget), readNames(msg, budget)

	player:setStorageValue(PlayerStorageKeys.exivaRestrictions, flags)
	local _, playersRemoved = updateWhitelist(player, false, playersAdded, playersRemoved)
	local _, guildsRemoved = updateWhitelist(player, true, guildsAdded, guildsRemoved)
	-- the reply lists every whitelisted name, not only the new ones: OTClient takes the list as the whole whitelist,
	-- and a client that adds the names to its list already has the others
	ExivaRestrictions.send(player, getWhitelist(player, false), playersRemoved, getWhitelist(player, true), guildsRemoved)
end
