-- Loyalty: an account earns a point for every day it has premium time. Points give a title, shown when
-- someone looks at the player, and a bonus on skills and magic level.
Loyalty = {
	-- "of <server name>" is added to the title
	titles = {
		{points = 50, name = "Scout"},
		{points = 100, name = "Sentinel"},
		{points = 200, name = "Steward"},
		{points = 400, name = "Warden"},
		{points = 1000, name = "Squire"},
		{points = 2000, name = "Warrior"},
		{points = 3000, name = "Keeper"},
		{points = 4000, name = "Guardian"},
		{points = 5000, name = "Sage"},
		{points = 6000, name = "Savant"},
		{points = 7000, name = "Enlightened"}
	},

	-- the bonus is a percentage of the skill tries and mana spent, counted once more towards the levels
	bonuses = {
		{points = 360, percent = 5},
		{points = 720, percent = 10},
		{points = 1080, percent = 15},
		{points = 1440, percent = 20},
		{points = 1800, percent = 25},
		{points = 2160, percent = 30},
		{points = 2520, percent = 35},
		{points = 2880, percent = 40},
		{points = 3240, percent = 45},
		{points = 3600, percent = 50}
	},

	-- points are added for each UTC day; server_config keeps the last day that was counted
	configKey = "loyalty_day"
}

function Loyalty.getTitle(points)
	local title
	for _, entry in ipairs(Loyalty.titles) do
		if points >= entry.points then
			title = entry.name
		end
	end
	return title and string.format("%s of %s", title, configManager.getString(configKeys.SERVER_NAME)) or ""
end

function Loyalty.getBonus(points)
	local bonus = 0
	for _, entry in ipairs(Loyalty.bonuses) do
		if points >= entry.points then
			bonus = entry.percent
		end
	end
	return bonus
end

-- sets the title and the bonus that go with the player's points
function Loyalty.apply(player)
	local points = player:getLoyaltyPoints()
	player:setLoyaltyTitle(Loyalty.getTitle(points))
	player:setLoyaltyBonus(Loyalty.getBonus(points))
end

local function today() return math.floor(os.time() / 86400) end

-- Adds the points for every day since the last count to the accounts that had premium time on that day,
-- then refreshes the players online. Running it again on the same day adds nothing.
function Loyalty.update()
	local day = today()
	local transaction = DBTransaction()
	if not transaction:begin() then
		return false
	end

	-- the lock keeps two servers on one database from counting the same days
	local last
	local resultId = db.storeQuery("SELECT `value` FROM `server_config` WHERE `config` = " .. db.escapeString(Loyalty.configKey) .. " FOR UPDATE")
	if resultId then
		last = tonumber(result.getString(resultId, "value"))
		result.free(resultId)
	end

	if not last then
		-- the first run starts counting from today
		db.query(string.format("INSERT INTO `server_config` (`config`, `value`) VALUES (%s, '%d') ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)", db.escapeString(Loyalty.configKey), day))
		return transaction:commit()
	end

	if day <= last then
		transaction:rollback()
		return true
	end

	local query
	if configManager.getBoolean(configKeys.FREE_PREMIUM) then
		query = string.format("UPDATE `accounts` SET `loyalty_points` = `loyalty_points` + %d", day - last)
	else
		-- day d counts when the account was premium at its start, so up to the day before premium ran out
		query = string.format(
			"UPDATE `accounts` SET `loyalty_points` = `loyalty_points` + LEAST(%d, FLOOR((`premium_ends_at` - 1) / 86400)) - %d WHERE `premium_ends_at` > %d",
			day, last, (last + 1) * 86400)
	end

	if not db.query(query) or not db.query(string.format("UPDATE `server_config` SET `value` = '%d' WHERE `config` = %s", day, db.escapeString(Loyalty.configKey))) then
		transaction:rollback()
		return false
	end

	if not transaction:commit() then
		return false
	end

	Loyalty.refresh()
	return true
end

-- reads the points of the players online again, after the accounts changed
function Loyalty.refresh()
	local players = {}
	for _, player in ipairs(Game.getPlayers()) do
		local accountId = player:getAccountId()
		players[accountId] = players[accountId] or {}
		table.insert(players[accountId], player)
	end

	local accounts = {}
	for accountId in pairs(players) do
		accounts[#accounts + 1] = accountId
	end
	if #accounts == 0 then
		return
	end

	local resultId = db.storeQuery("SELECT `id`, `loyalty_points` FROM `accounts` WHERE `id` IN (" .. table.concat(accounts, ",") .. ")")
	if not resultId then
		return
	end

	repeat
		local points = result.getNumber(resultId, "loyalty_points")
		for _, player in ipairs(players[result.getNumber(resultId, "id")]) do
			player:setLoyaltyPoints(points)
			Loyalty.apply(player)
		end
	until not result.next(resultId)
	result.free(resultId)
end
