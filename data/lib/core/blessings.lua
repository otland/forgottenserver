Blessings = {
	-- how many charges of a blessing a player can hold; NPCs only sell the first one
	maxCharges = 5,
	-- the price of buying all missing regular blessings at once, compared to buying them one by one
	allPriceMultiplier = 1.1,
}

BLESSING_TYPE_REGULAR = 1
BLESSING_TYPE_ENHANCED = 2
BLESSING_TYPE_PVP = 3

-- clientFlag is the bit of the blessing in the packets to the client
Blessings.list = {
	[BLESSING_SPIRITUAL_SHIELDING] = {name = "Spiritual Shielding", type = BLESSING_TYPE_REGULAR, clientFlag = 0x20},
	[BLESSING_EMBRACE_OF_TIBIA] = {name = "Embrace of Tibia", type = BLESSING_TYPE_REGULAR, clientFlag = 0x40},
	[BLESSING_FIRE_OF_THE_SUNS] = {name = "Fire of the Suns", type = BLESSING_TYPE_REGULAR, clientFlag = 0x10},
	[BLESSING_SPARK_OF_THE_PHOENIX] = {name = "Spark of the Phoenix", type = BLESSING_TYPE_REGULAR, clientFlag = 0x08},
	[BLESSING_WISDOM_OF_SOLITUDE] = {name = "Wisdom of Solitude", type = BLESSING_TYPE_REGULAR, clientFlag = 0x04},
	[BLESSING_TWIST_OF_FATE] = {name = "Twist of Fate", type = BLESSING_TYPE_PVP, clientFlag = 0x02},
	[BLESSING_HEART_OF_THE_MOUNTAIN] = {name = "Heart of the Mountain", type = BLESSING_TYPE_ENHANCED, clientFlag = 0x80},
	[BLESSING_BLOOD_OF_THE_MOUNTAIN] = {name = "Blood of the Mountain", type = BLESSING_TYPE_ENHANCED, clientFlag = 0x100},
}

-- the order of the blessings in the blessing dialog of the client
Blessings.clientOrder = {
	BLESSING_TWIST_OF_FATE,
	BLESSING_WISDOM_OF_SOLITUDE,
	BLESSING_SPARK_OF_THE_PHOENIX,
	BLESSING_FIRE_OF_THE_SUNS,
	BLESSING_SPIRITUAL_SHIELDING,
	BLESSING_EMBRACE_OF_TIBIA,
	BLESSING_HEART_OF_THE_MOUNTAIN,
	BLESSING_BLOOD_OF_THE_MOUNTAIN,
}

-- chance in percent to lose an equipped container on death, by the number of protecting blessings; other items are
-- lost at a tenth of it
Blessings.containerLossPercent = {[0] = 100, 70, 45, 25, 10, 0}

function Blessings.getName(blessing)
	local info = Blessings.list[blessing]
	return info and info.name
end

-- price of a regular (or enhanced) blessing for a character of this level
function Blessings.getPrice(level, enhanced)
	if level <= 30 then
		return 2000
	elseif level >= 120 then
		return enhanced and 26000 + 100 * (level - 120) or 20000 + 75 * (level - 120)
	end
	return (enhanced and 260 or 200) * (level - 20)
end

-- price of Twist of Fate for a character of this level
function Blessings.getPvpPrice(level)
	if level <= 30 then
		return 2000
	elseif level >= 270 then
		return 50000
	end
	return 200 * (level - 20)
end

function Blessings.getBlessingPrice(blessing, level)
	local info = Blessings.list[blessing]
	if not info then
		return nil
	elseif info.type == BLESSING_TYPE_PVP then
		return Blessings.getPvpPrice(level)
	end
	return Blessings.getPrice(level, info.type == BLESSING_TYPE_ENHANCED)
end

-- the regular blessings the player is missing and their total price when bought at once
function Blessings.getMissingRegular(player)
	local missing = {}
	for blessing, info in pairs(Blessings.list) do
		if info.type == BLESSING_TYPE_REGULAR and not player:hasBlessing(blessing) then
			missing[#missing + 1] = blessing
		end
	end
	table.sort(missing)
	return missing, math.floor(#missing * Blessings.getPrice(player:getLevel()) * Blessings.allPriceMultiplier)
end

function Player.getLossPercent(self)
	if self:hasAdventurersBlessing() then
		return 0
	end
	return Blessings.containerLossPercent[math.min(self:getProtectingBlessings(), 5)]
end

-- the blessings of the player as their names
function Player.getBlessingNames(self)
	local names = {}
	for _, blessing in ipairs(Blessings.clientOrder) do
		if self:hasBlessing(blessing) then
			names[#names + 1] = Blessings.getName(blessing)
		end
	end
	return names
end
