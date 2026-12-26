-- Charms: a player puts a charm on a creature whose bestiary entry they completed, and gets its effect against
-- that creature. Charms are paid for with the charm points of the completed bestiary entries.
--
-- The charms and their values follow Tibia's current charms: a charm has three tiers, unlocking it buys the first
-- and each further tier costs its own price; a creature can hold one major and one minor charm. The 13.10 client
-- shows one charm point balance, so major and minor charms are both paid for with charm points, and its window
-- can only unlock charms: Charms.upgrade raises a charm's tier, for scripts to offer.
--
-- Low Blow, Vampiric Embrace and Void's Call work without critical hit or leech equipment.

CHARM_MAJOR = 1
CHARM_MINOR = 2

Charms = {
	-- the gold it costs to take a charm off a creature, for each of the player's levels
	removeCostPerLevel = 100,
	-- how far Carnage reaches from the creature that died
	carnageRadius = 1,
	-- how long Cripple, Numb and Adrenaline Burst last
	conditionTime = 10000,
	-- how long Fatal Hold keeps a creature from fleeing
	fatalHoldTime = 30000,
	-- the extra damage of a Low Blow critical hit, in percent, for players without critical hit damage of their own
	criticalDamage = 10,

	-- charm id (the client's): name, category, the effect's value for each tier and the price of each tier
	list = {
		[0] = {name = "Wound", category = CHARM_MAJOR, combat = COMBAT_PHYSICALDAMAGE, percent = 5,
			effect = CONST_ME_HITAREA, values = {5, 10, 11}, prices = {240, 360, 1200}},
		[1] = {name = "Enflame", category = CHARM_MAJOR, combat = COMBAT_FIREDAMAGE, percent = 5,
			effect = CONST_ME_HITBYFIRE, values = {5, 10, 11}, prices = {400, 600, 2000}},
		[2] = {name = "Poison", category = CHARM_MAJOR, combat = COMBAT_EARTHDAMAGE, percent = 5,
			effect = CONST_ME_GREEN_RINGS, values = {5, 10, 11}, prices = {240, 360, 1200}},
		[3] = {name = "Freeze", category = CHARM_MAJOR, combat = COMBAT_ICEDAMAGE, percent = 5,
			effect = CONST_ME_ICEATTACK, values = {5, 10, 11}, prices = {320, 480, 1600}},
		[4] = {name = "Zap", category = CHARM_MAJOR, combat = COMBAT_ENERGYDAMAGE, percent = 5,
			effect = CONST_ME_ENERGYHIT, values = {5, 10, 11}, prices = {320, 480, 1600}},
		[5] = {name = "Curse", category = CHARM_MAJOR, combat = COMBAT_DEATHDAMAGE, percent = 5,
			effect = CONST_ME_SMALLCLOUDS, values = {5, 10, 11}, prices = {360, 540, 1800}},
		[6] = {name = "Cripple", category = CHARM_MINOR, values = {6, 9, 12}, prices = {100, 150, 225},
			message = "You crippled a monster. (cripple charm)"},
		[7] = {name = "Parry", category = CHARM_MAJOR, values = {5, 10, 11}, prices = {400, 600, 2000},
			message = "You parried an attack. (parry charm)"},
		[8] = {name = "Dodge", category = CHARM_MAJOR, values = {5, 10, 11}, prices = {240, 360, 1200},
			message = "You dodged an attack. (dodge charm)"},
		[9] = {name = "Adrenaline Burst", category = CHARM_MINOR, values = {6, 9, 12}, prices = {100, 150, 225},
			message = "Your movements were bursted. (adrenaline burst charm)"},
		[10] = {name = "Numb", category = CHARM_MINOR, values = {6, 9, 12}, prices = {100, 150, 225},
			message = "You numbed a monster. (numb charm)"},
		[11] = {name = "Cleanse", category = CHARM_MINOR, values = {6, 9, 12}, prices = {100, 150, 225},
			message = "You purified an attack. (cleanse charm)"},
		[12] = {name = "Bless", category = CHARM_MINOR, values = {6, 9, 12}, prices = {100, 150, 225}},
		[13] = {name = "Scavenge", category = CHARM_MINOR, values = {60, 90, 120}, prices = {100, 150, 225}},
		[14] = {name = "Gut", category = CHARM_MINOR, values = {6, 9, 12}, prices = {100, 150, 225}},
		[15] = {name = "Low Blow", category = CHARM_MAJOR, values = {4, 8, 9}, prices = {800, 1200, 4000}},
		[16] = {name = "Divine Wrath", category = CHARM_MAJOR, combat = COMBAT_HOLYDAMAGE, percent = 5,
			effect = CONST_ME_HOLYDAMAGE, values = {5, 10, 11}, prices = {600, 900, 3000}},
		[17] = {name = "Vampiric Embrace", category = CHARM_MINOR, values = {1.6, 2.4, 3.2}, prices = {100, 150, 225}},
		[18] = {name = "Void's Call", category = CHARM_MINOR, values = {0.8, 1.2, 1.6}, prices = {100, 150, 225}},
		[19] = {name = "Savage Blow", category = CHARM_MAJOR, values = {20, 40, 44}, prices = {800, 1200, 4000}},
		[20] = {name = "Fatal Hold", category = CHARM_MINOR, values = {30, 45, 60}, prices = {100, 150, 225},
			message = "Your enemy is not able to flee now for 30 seconds. (fatal hold charm)"},
		[21] = {name = "Void Inversion", category = CHARM_MINOR, values = {20, 30, 40}, prices = {100, 150, 225}},
		[22] = {name = "Carnage", category = CHARM_MAJOR, percent = 15, values = {10, 20, 22},
			prices = {600, 900, 3000}},
		[23] = {name = "Overpower", category = CHARM_MAJOR, percent = 5, values = {5, 10, 11},
			prices = {600, 900, 3000}},
		[24] = {name = "Overflux", category = CHARM_MAJOR, percent = 2.5, values = {5, 10, 11},
			prices = {600, 900, 3000}},
	},
}

-- the client's charm ids, in order
Charms.ids = {}
for id in pairs(Charms.list) do
	Charms.ids[#Charms.ids + 1] = id
end
table.sort(Charms.ids)

CHARM_WOUND, CHARM_ENFLAME, CHARM_POISON, CHARM_FREEZE, CHARM_ZAP, CHARM_CURSE = 0, 1, 2, 3, 4, 5
CHARM_CRIPPLE, CHARM_PARRY, CHARM_DODGE, CHARM_ADRENALINE, CHARM_NUMB, CHARM_CLEANSE = 6, 7, 8, 9, 10, 11
CHARM_BLESS, CHARM_SCAVENGE, CHARM_GUT, CHARM_LOWBLOW, CHARM_DIVINE, CHARM_VAMPIRIC = 12, 13, 14, 15, 16, 17
CHARM_VOIDSCALL, CHARM_SAVAGE, CHARM_FATALHOLD, CHARM_VOIDINVERSION, CHARM_CARNAGE = 18, 19, 20, 21, 22
CHARM_OVERPOWER, CHARM_OVERFLUX = 23, 24

local function tierKey(id) return PlayerStorageKeys.charmsBase + id end
local function raceKey(id) return PlayerStorageKeys.charmsBase + 100 + id end
local spentKey = PlayerStorageKeys.charmsBase + 200

-- what each player's charms are on: player id -> race id -> {charm id, ...}; rebuilt when a charm changes
local assigned = {}

function Charms.getTier(player, id) return math.max(0, player:getStorageValue(tierKey(id))) end

function Charms.getRace(player, id) return math.max(0, player:getStorageValue(raceKey(id))) end

-- the effect's value at the player's tier, or 0 when the charm is locked
function Charms.getValue(player, id)
	local tier = Charms.getTier(player, id)
	return tier > 0 and Charms.list[id].values[tier] or 0
end

function Charms.isCompleted(player, raceId)
	local monsterType = MonsterType(raceId)
	if not monsterType then
		return false
	end
	local info = monsterType:getBestiaryInfo()
	return info.raceId ~= 0 and player:getBestiaryKills(raceId) >= info.mastery
end

-- the race ids of the creatures whose bestiary entry the player completed
function Charms.getCompleted(player)
	local completed = {}
	for _, class in pairs(Game.getBestiary()) do
		for _, monsterType in pairs(class.monsterTypes) do
			local info = monsterType:getBestiaryInfo()
			if info.raceId ~= 0 and player:getBestiaryKills(info.raceId) >= info.mastery then
				completed[#completed + 1] = info.raceId
			end
		end
	end
	table.sort(completed)
	return completed
end

function Charms.getEarned(player)
	local earned = 0
	for _, raceId in ipairs(Charms.getCompleted(player)) do
		earned = earned + MonsterType(raceId):getBestiaryInfo().charmPoints
	end
	return earned
end

function Charms.getSpent(player) return math.max(0, player:getStorageValue(spentKey)) end

function Charms.getPoints(player) return Charms.getEarned(player) - Charms.getSpent(player) end

function Charms.getRemoveCost(player) return player:getLevel() * Charms.removeCostPerLevel end

-- the charms on a creature, for the player
function Charms.getOn(player, raceId)
	local playerId = player:getId()
	if not assigned[playerId] then
		local races = {}
		for _, id in ipairs(Charms.ids) do
			local race = Charms.getRace(player, id)
			if race ~= 0 and Charms.getTier(player, id) > 0 then
				races[race] = races[race] or {}
				table.insert(races[race], id)
			end
		end
		assigned[playerId] = races
	end
	return assigned[playerId][raceId] or {}
end

-- the player's tier of a charm on the creature, or 0
function Charms.getValueOn(player, raceId, id)
	for _, charmId in ipairs(Charms.getOn(player, raceId)) do
		if charmId == id then
			return Charms.getValue(player, id)
		end
	end
	return 0
end

function Charms.forget(player) assigned[player:getId()] = nil end

local function spend(player, points)
	player:setStorageValue(spentKey, Charms.getSpent(player) + points)
end

-- unlocks a charm, or raises it a tier; false and the reason when the player can't
function Charms.upgrade(player, id)
	local charm = Charms.list[id]
	if not charm then
		return false, "This charm does not exist."
	end

	local tier = Charms.getTier(player, id)
	local price = charm.prices[tier + 1]
	if not price then
		return false, "This charm is already at its highest tier."
	elseif Charms.getPoints(player) < price then
		return false, "You do not have enough charm points."
	end

	spend(player, price)
	player:setStorageValue(tierKey(id), tier + 1)
	Charms.forget(player)
	return true
end

function Charms.assign(player, id, raceId)
	local charm = Charms.list[id]
	if not charm or Charms.getTier(player, id) == 0 then
		return false, "You have not unlocked this charm."
	elseif not Charms.isCompleted(player, raceId) then
		return false, "You have not completed the bestiary entry of this creature."
	elseif Charms.getRace(player, id) ~= 0 then
		return false, "This charm is already on a creature."
	end

	for _, charmId in ipairs(Charms.getOn(player, raceId)) do
		if Charms.list[charmId].category == charm.category then
			return false, string.format("This creature already has a %s charm.",
				charm.category == CHARM_MAJOR and "major" or "minor")
		end
	end

	player:setStorageValue(raceKey(id), raceId)
	Charms.forget(player)
	return true
end

function Charms.remove(player, id)
	if not Charms.list[id] or Charms.getRace(player, id) == 0 then
		return false, "This charm is not on a creature."
	end

	local cost = Charms.getRemoveCost(player)
	if not player:removeTotalMoney(cost) then
		return false, "You do not have enough gold."
	end

	player:setStorageValue(raceKey(id), -1)
	Charms.forget(player)
	return true
end

local function describe(charm)
	local values = {}
	for tier, value in ipairs(charm.values) do
		values[tier] = tostring(value) .. "%"
	end
	local category = charm.category == CHARM_MAJOR and "Major" or "Minor"
	return string.format("%s charm. Tiers: %s.", category, table.concat(values, " / "))
end

-- the charm window, in the 13.10 client's layout
function Charms.send(player)
	local msg = NetworkMessage()
	msg:addByte(0xD8)
	msg:addU32(math.max(0, Charms.getPoints(player)))
	msg:addByte(#Charms.ids)
	local removeCost = Charms.getRemoveCost(player)
	for _, id in ipairs(Charms.ids) do
		local charm = Charms.list[id]
		local tier = Charms.getTier(player, id)
		msg:addByte(id)
		msg:addString(charm.name)
		msg:addString(describe(charm))
		msg:addByte(0)
		msg:addU16(charm.prices[1])
		msg:addByte(tier > 0 and 1 or 0)
		if tier > 0 then
			local raceId = Charms.getRace(player, id)
			msg:addByte(raceId ~= 0 and 1 or 0)
			if raceId ~= 0 then
				msg:addU16(raceId)
				msg:addU32(removeCost)
			end
		else
			msg:addByte(0)
		end
	end
	msg:addByte(0)

	local completed = Charms.getCompleted(player)
	msg:addU16(#completed)
	for _, raceId in ipairs(completed) do
		msg:addU16(raceId)
	end
	msg:sendToPlayer(player)
	msg:delete()
end

-- 0xE4 from the charm window: unlock (0), put on a creature (1) or take off (2)
function Charms.onAction(player, id, action, raceId)
	if not Charms.list[id] then
		return
	end

	local done, reason
	if action == 0 then
		if Charms.getTier(player, id) > 0 then
			done, reason = false, "You have already unlocked this charm."
		else
			done, reason = Charms.upgrade(player, id)
		end
	elseif action == 1 then
		done, reason = Charms.assign(player, id, raceId)
	elseif action == 2 then
		done, reason = Charms.remove(player, id)
	else
		return
	end

	if not done then
		player:sendTextMessage(MESSAGE_STATUS_SMALL, reason)
	end
	Charms.send(player)
end

-- the effects; the damage charms deal has no origin, so it does not set off charms (or other events) again

local attackOrigins = {[ORIGIN_MELEE] = true, [ORIGIN_RANGED] = true, [ORIGIN_WAND] = true, [ORIGIN_SPELL] = true}

function Charms.isAttack(origin) return attackOrigins[origin] == true end

local function roll(percent) return percent > 0 and math.random() * 100 < percent end

function Charms.paralyze(creature)
	local condition = Condition(CONDITION_PARALYZE)
	condition:setParameter(CONDITION_PARAM_TICKS, Charms.conditionTime)
	condition:setFormula(-1, 81, -1, 81)
	creature:addCondition(condition)
end

function Charms.haste(player)
	local condition = Condition(CONDITION_HASTE)
	condition:setParameter(CONDITION_PARAM_TICKS, Charms.conditionTime)
	condition:setFormula(0.3, -24, 0.3, -24)
	player:addCondition(condition)
end

local negativeConditions = {CONDITION_POISON, CONDITION_FIRE, CONDITION_ENERGY, CONDITION_BLEEDING,
	CONDITION_PARALYZE, CONDITION_DROWN, CONDITION_FREEZING, CONDITION_DAZZLED, CONDITION_CURSED}

-- a player hits a creature with an attack: returns the changed damage
function Charms.onPlayerAttack(player, monster, primaryDamage, primaryType, secondaryDamage, secondaryType, critical)
	local raceId = monster:getType():getBestiaryInfo().raceId
	for _, id in ipairs(Charms.getOn(player, raceId)) do
		local charm = Charms.list[id]
		local value = Charms.getValue(player, id)
		local damage = primaryDamage + secondaryDamage
		if charm.combat then
			if roll(value) then
				local amount = math.floor(monster:getMaxHealth() * charm.percent / 100)
				doTargetCombatHealth(player, monster, charm.combat, -amount, -amount, charm.effect, ORIGIN_NONE)
			end
		elseif id == CHARM_OVERPOWER or id == CHARM_OVERFLUX then
			if roll(value) then
				local base = id == CHARM_OVERPOWER and player:getMaxHealth() or player:getMaxMana()
				local amount = math.floor(base * charm.percent / 100)
				doTargetCombatHealth(player, monster, COMBAT_PHYSICALDAMAGE, -amount, -amount, CONST_ME_HITAREA,
					ORIGIN_NONE)
			end
		elseif id == CHARM_CRIPPLE then
			if roll(value) then
				Charms.paralyze(monster)
				player:sendTextMessage(MESSAGE_STATUS_SMALL, charm.message)
			end
		elseif id == CHARM_LOWBLOW then
			-- a critical hit of its own, unless the attack already was one
			if not critical and roll(value) then
				local amount = player:getSpecialSkill(SPECIALSKILL_CRITICALHITAMOUNT)
				if amount <= 0 then
					amount = Charms.criticalDamage
				end
				primaryDamage = primaryDamage + math.floor(primaryDamage * amount / 100)
				secondaryDamage = secondaryDamage + math.floor(secondaryDamage * amount / 100)
				monster:getPosition():sendMagicEffect(CONST_ME_CRITICAL_DAMAGE)
			end
		elseif id == CHARM_SAVAGE then
			if critical then
				primaryDamage = primaryDamage + math.floor(primaryDamage * value / 100)
				secondaryDamage = secondaryDamage + math.floor(secondaryDamage * value / 100)
			end
		elseif id == CHARM_FATALHOLD then
			if roll(value) then
				monster:preventFleeing(Charms.fatalHoldTime)
				player:sendTextMessage(MESSAGE_STATUS_SMALL, charm.message)
			end
		elseif id == CHARM_VAMPIRIC then
			player:addHealth(math.floor(damage * value / 100))
		elseif id == CHARM_VOIDSCALL then
			player:addMana(math.floor(damage * value / 100))
		end
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

-- a creature hits a player with an attack: returns the changed damage
function Charms.onCreatureAttack(player, monster, primaryDamage, primaryType, secondaryDamage, secondaryType)
	local raceId = monster:getType():getBestiaryInfo().raceId
	for _, id in ipairs(Charms.getOn(player, raceId)) do
		local charm = Charms.list[id]
		if roll(Charms.getValue(player, id)) then
			if id == CHARM_DODGE then
				player:getPosition():sendMagicEffect(CONST_ME_POFF)
				player:sendTextMessage(MESSAGE_STATUS_SMALL, charm.message)
				return 0, primaryType, 0, secondaryType
			elseif id == CHARM_PARRY then
				local amount = primaryDamage + secondaryDamage
				doTargetCombatHealth(player, monster, COMBAT_PHYSICALDAMAGE, -amount, -amount, CONST_ME_HITAREA,
					ORIGIN_NONE)
				player:sendTextMessage(MESSAGE_STATUS_SMALL, charm.message)
			elseif id == CHARM_ADRENALINE then
				Charms.haste(player)
				player:sendTextMessage(MESSAGE_STATUS_SMALL, charm.message)
			elseif id == CHARM_NUMB then
				Charms.paralyze(monster)
				player:sendTextMessage(MESSAGE_STATUS_SMALL, charm.message)
			elseif id == CHARM_CLEANSE then
				for _, conditionType in ipairs(negativeConditions) do
					if player:hasCondition(conditionType) then
						player:removeCondition(conditionType)
						player:sendTextMessage(MESSAGE_STATUS_SMALL, charm.message)
						break
					end
				end
			end
		end
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

-- a creature drains a player's mana: Void Inversion gives it instead
function Charms.onManaDrain(player, monster, amount)
	local raceId = monster:getType():getBestiaryInfo().raceId
	if roll(Charms.getValueOn(player, raceId, CHARM_VOIDINVERSION)) then
		player:addMana(amount)
		return true
	end
	return false
end

-- a player kills a creature: Carnage hurts the creatures around it
function Charms.onKill(player, monster)
	local raceId = monster:getType():getBestiaryInfo().raceId
	if not roll(Charms.getValueOn(player, raceId, CHARM_CARNAGE)) then
		return
	end

	local amount = math.floor(monster:getMaxHealth() * Charms.list[CHARM_CARNAGE].percent / 100)
	local radius = Charms.carnageRadius
	local position = monster:getPosition()
	position:sendMagicEffect(CONST_ME_DRAWBLOOD)
	for _, creature in ipairs(Game.getSpectators(position, false, false, radius, radius, radius, radius)) do
		if creature:isMonster() and creature ~= monster and not creature:getMaster() then
			doTargetCombatHealth(player, creature, COMBAT_PHYSICALDAMAGE, -amount, -amount, CONST_ME_NONE,
				ORIGIN_NONE)
		end
	end
end

-- Bless: the player is about to die; they lose less experience, skills and magic level to a charmed creature
function Charms.onKilledBy(player, killer)
	local value = 0
	if killer and killer:isMonster() then
		value = Charms.getValueOn(player, killer:getType():getBestiaryInfo().raceId, CHARM_BLESS)
	end
	player:setDeathLossReduction(math.floor(value))
end

-- Gut: an item the creature drops that is a creature product, not equipment, a weapon, a tool or money; the server
-- has no market categories, so this is a guess from what the item is
local notProducts = SLOTP_HEAD + SLOTP_NECKLACE + SLOTP_BACKPACK + SLOTP_ARMOR + SLOTP_LEGS + SLOTP_FEET + SLOTP_RING +
	SLOTP_AMMO + SLOTP_TWO_HAND

function Charms.isCreatureProduct(itemType)
	return itemType:isPickupable() and not itemType:isContainer() and not itemType:isFluidContainer() and
		not itemType:isRune() and not itemType:isUseable() and itemType:getWorth() == 0 and
		itemType:getWeaponType() == WEAPON_NONE and bit.band(itemType:getSlotPosition(), notProducts) == 0
end

-- how much likelier the creature drops its creature products for the player, in percent
function Charms.getGutBonus(player, monster)
	return Charms.getValueOn(player, monster:getType():getBestiaryInfo().raceId, CHARM_GUT)
end

-- the creature types whose corpse this is
local corpses

-- Scavenge: how much likelier skinning or dusting this corpse is, in percent
function Charms.getScavengeBonus(player, corpseId)
	if not corpses then
		corpses = {}
		for _, monsterType in pairs(Game.getMonsterTypes()) do
			local raceId = monsterType:getBestiaryInfo().raceId
			if raceId ~= 0 then
				corpses[monsterType:corpseId()] = raceId
			end
		end
	end

	local raceId = corpses[corpseId]
	return raceId and Charms.getValueOn(player, raceId, CHARM_SCAVENGE) or 0
end
