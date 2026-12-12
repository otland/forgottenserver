-- The XP boost from the store: more experience from monsters for an hour of hunting time. The time is spent like
-- stamina, a minute for every minute in which the player gains experience from monsters, and it pauses while the
-- stamina is in the orange or red bar.
XpBoost = {
	percent = 50, -- more experience from monsters
	duration = 60 * 60, -- seconds of hunting time
	prices = {30, 45, 90, 180, 360}, -- the price of the first, second, ... purchase of a day
	minStamina = 14 * 60, -- the boost pauses at this many minutes of stamina and below
}

local nextSpend = {}

function XpBoost.getTime(player) return math.max(0, player:getStorageValue(PlayerStorageKeys.xpBoostTime)) end

local function setTime(player, seconds)
	seconds = math.max(0, math.min(seconds, 0xFFFF))
	player:setStorageValue(PlayerStorageKeys.xpBoostTime, seconds)
	player:setXpBoostTime(seconds)
end

local function today() return tonumber(os.date("%Y%m%d")) end

-- the purchases of today, kept as the date and the count in one storage value
function XpBoost.getPurchases(player)
	local value = player:getStorageValue(PlayerStorageKeys.xpBoostPurchases)
	if value <= 0 or math.floor(value / 10) ~= today() then
		return 0
	end
	return value % 10
end

-- the price of the next purchase, or nil if the player can't buy more today
function XpBoost.getPrice(player) return XpBoost.prices[XpBoost.getPurchases(player) + 1] end

function XpBoost.add(player, seconds)
	setTime(player, XpBoost.getTime(player) + (seconds or XpBoost.duration))
	return true
end

function XpBoost.buy(player)
	player:setStorageValue(PlayerStorageKeys.xpBoostPurchases, today() * 10 + XpBoost.getPurchases(player) + 1)
	return XpBoost.add(player)
end

-- the experience multiplier of the boost for experience from a monster, spending its time
function XpBoost.onHunt(player)
	local seconds = XpBoost.getTime(player)
	if seconds == 0 then
		return 1
	end

	if configManager.getBoolean(configKeys.STAMINA_SYSTEM) and player:getStamina() <= XpBoost.minStamina then
		return 1
	end

	local now = os.time()
	local id = player:getId()
	if (nextSpend[id] or 0) <= now then
		nextSpend[id] = now + 60
		setTime(player, seconds - 60)
	end
	return 1 + XpBoost.percent / 100
end

function XpBoost.login(player)
	player:setXpBoostPercent(XpBoost.percent)
	player:setXpBoostTime(XpBoost.getTime(player))
end

function XpBoost.logout(player) nextSpend[player:getId()] = nil end
