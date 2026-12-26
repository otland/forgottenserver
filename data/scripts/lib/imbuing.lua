-- Imbuing: imbuements on an item's slots (data/items/items.xml, "imbuementSlots"), the imbuing shrine window and
-- the imbuements' effects. The imbuements themselves are in imbuements.lua.
--
-- An item keeps each slot's imbuement and its time left (in seconds) in custom attributes. The time runs while
-- the item is worn outside protection zones.

-- what is kept for each player survives a reload of this file, as the players keep the effects already applied
local state = Imbuing and Imbuing.state or {active = {}, windows = {}, deflected = {}, shielded = {}}

Imbuing = {
	state = state,
	-- the attributes condition that holds the skills, critical hit and leech of the worn imbuements
	conditionSubId = 0x494D,
	-- the shrine's item ids
	shrines = {27716, 27717, 27759, 27760, 27830, 27831, 27858},
}

-- the type names items.xml uses for each category
local categoryTypes = {
	[0] = "elemental damage",
	[1] = "life leech",
	[2] = "mana leech",
	[3] = "critical hit",
	[4] = "elemental protection death",
	[5] = "elemental protection earth",
	[6] = "elemental protection fire",
	[7] = "elemental protection ice",
	[8] = "elemental protection energy",
	[9] = "elemental protection holy",
	[10] = "increase speed",
	[11] = "skillboost axe",
	[12] = "skillboost sword",
	[13] = "skillboost club",
	[14] = "skillboost shielding",
	[15] = "skillboost distance",
	[16] = "skillboost magic level",
	[17] = "increase capacity",
	[18] = "skillboost fist",
	[19] = "paralysis deflection",
}

local skillParameters = {
	[SKILL_FIST] = CONDITION_PARAM_SKILL_FIST,
	[SKILL_CLUB] = CONDITION_PARAM_SKILL_CLUB,
	[SKILL_SWORD] = CONDITION_PARAM_SKILL_SWORD,
	[SKILL_AXE] = CONDITION_PARAM_SKILL_AXE,
	[SKILL_DISTANCE] = CONDITION_PARAM_SKILL_DISTANCE,
	[SKILL_SHIELD] = CONDITION_PARAM_SKILL_SHIELD,
	[SKILL_MAGLEVEL] = CONDITION_PARAM_STAT_MAGICPOINTS,
}

-- Slots

function Imbuing.get(item, slot)
	local id = item:getCustomAttribute("imbuement" .. slot)
	if not id or not Imbuements.list[id] then
		return nil
	end
	return id, item:getCustomAttribute("imbuementTime" .. slot) or 0
end

function Imbuing.set(item, slot, id, seconds)
	item:setCustomAttribute("imbuement" .. slot, id)
	item:setCustomAttribute("imbuementTime" .. slot, seconds)
end

function Imbuing.clear(item, slot)
	item:removeCustomAttribute("imbuement" .. slot)
	item:removeCustomAttribute("imbuementTime" .. slot)
end

function Imbuing.getName(id)
	local imbuement = Imbuements.list[id]
	return Imbuements.tiers[imbuement.tier].name .. " " .. imbuement.name
end

-- whether the item's slots take the imbuement
function Imbuing.fits(itemType, id)
	local imbuement = Imbuements.list[id]
	local tier = itemType:getImbuementTypes()[categoryTypes[imbuement.category]]
	return tier ~= nil and imbuement.tier <= tier
end

-- the imbuements the player can put on the item
function Imbuing.getAvailable(player, item)
	local available = {}
	local itemType = item:getType()
	for id, imbuement in ipairs(Imbuements.list) do
		if Imbuing.fits(itemType, id) and (not imbuement.premium or player:isPremium()) then
			available[#available + 1] = id
		end
	end
	return available
end

-- "Imbuements: (Basic Strike 2:30h, Empty Slot)." for an item's description
function Imbuing.getDescription(item)
	local slots = item:getType():getImbuementSlots()
	if slots == 0 then
		return nil
	end

	local list = {}
	for slot = 1, slots do
		local id, seconds = Imbuing.get(item, slot)
		if id then
			list[slot] = string.format("%s %d:%02dh", Imbuing.getName(id), math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
		else
			list[slot] = "Empty Slot"
		end
	end
	return string.format("Imbuements: (%s).", table.concat(list, ", "))
end

-- The shrine window. It remembers where the item is (its equipment slot and the places in the containers it is
-- in), so the item can be found again when the player picks an imbuement.

local windows = state.windows

local function findPath(container, item, path)
	for index = 0, container:getSize() - 1 do
		local inside = container:getItem(index)
		if inside == item then
			path[#path + 1] = index
			return true
		end
		if inside:isContainer() then
			path[#path + 1] = index
			if findPath(inside, item, path) then
				return true
			end
			path[#path] = nil
		end
	end
	return false
end

local function getPath(player, item)
	for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
		local inside = player:getSlotItem(slot)
		if inside then
			local path = {slot}
			if inside == item or (inside:isContainer() and findPath(inside, item, path)) then
				return path
			end
		end
	end
	return nil
end

local function followPath(player, path)
	local item = player:getSlotItem(path[1])
	for i = 2, #path do
		if not item or not item:isContainer() then
			return nil
		end
		item = item:getItem(path[i])
	end
	return item
end

local function getWindowItem(player)
	local window = windows[player:getId()]
	if not window then
		return nil
	end

	-- the player stays next to the shrine
	local shrine = window.shrine
	if shrine then
		local tile = Tile(shrine.position)
		if not tile or not tile:getItemById(shrine.id) or player:getPosition():getDistance(shrine.position) > 1 then
			return nil, "You are not at the shrine."
		end
	end

	local item = followPath(player, window.path)
	if not item or item:getId() ~= window.itemId then
		return nil, "The item is not where it was."
	end
	return item
end

local function addImbuement(msg, id)
	local imbuement = Imbuements.list[id]
	local tier = Imbuements.tiers[imbuement.tier]
	msg:addU32(id)
	msg:addString(Imbuing.getName(id))
	msg:addString(imbuement.description)
	msg:addString(imbuement.group)
	msg:addU16(imbuement.icon)
	msg:addU32(tier.duration)
	msg:addByte(imbuement.premium and 1 or 0)
	msg:addByte(#imbuement.items)
	for _, material in ipairs(imbuement.items) do
		msg:addItemId(material[1])
		msg:addString(ItemType(material[1]):getName())
		msg:addU16(material[2])
	end
	msg:addU32(tier.price)
	msg:addByte(tier.successRate)
	msg:addU32(tier.protectionPrice)
end

function Imbuing.sendWindow(player, item)
	local itemType = item:getType()
	local msg = NetworkMessage()
	msg:addByte(0xEB)
	msg:addItemId(item:getId())
	if itemType:getClassification() > 0 then
		msg:addByte(0) -- tier
	end

	local slots = itemType:getImbuementSlots()
	msg:addByte(slots)
	for slot = 1, slots do
		local id, seconds = Imbuing.get(item, slot)
		if id then
			msg:addByte(1)
			addImbuement(msg, id)
			msg:addU32(seconds)
			msg:addU32(Imbuements.tiers[Imbuements.list[id].tier].removeCost)
		else
			msg:addByte(0)
		end
	end

	local available = Imbuing.getAvailable(player, item)
	msg:addU16(#available)
	local materials, order = {}, {}
	for _, id in ipairs(available) do
		addImbuement(msg, id)
		for _, material in ipairs(Imbuements.list[id].items) do
			if not materials[material[1]] then
				materials[material[1]] = true
				order[#order + 1] = material[1]
			end
		end
	end

	-- how many of each material the player has
	msg:addU32(#order)
	for _, itemId in ipairs(order) do
		msg:addItemId(itemId)
		msg:addU16(math.min(0xFFFF, player:getItemCount(itemId)))
	end
	msg:sendToPlayer(player)
	msg:delete()
end

-- Opens the window for the item; with a shrine, its requests are only taken while the player is next to the shrine.
function Imbuing.open(player, item, shrine)
	if item:getType():getImbuementSlots() == 0 then
		player:sendCancelMessage("This item is not imbuable.")
		return false
	end

	local path = getPath(player, item)
	if not path then
		player:sendCancelMessage("You can only imbue items you carry.")
		return false
	end

	windows[player:getId()] = {
		path = path,
		itemId = item:getId(),
		shrine = shrine and {position = shrine:getPosition(), id = shrine:getId()},
	}
	Imbuing.sendWindow(player, item)
	return true
end

function Imbuing.close(player)
	windows[player:getId()] = nil
end

local function closeWindow(player, message)
	Imbuing.close(player)
	local msg = NetworkMessage()
	msg:addByte(0xEC)
	msg:sendToPlayer(player)
	msg:delete()
	if message then
		player:sendTextMessage(MESSAGE_EVENT_ADVANCE, message)
	end
end

-- After the money and materials are taken: they may have been before the item in its container, so its place changed.
local function resendWindow(player, item)
	local path = getPath(player, item)
	if not path then
		closeWindow(player)
		return
	end
	windows[player:getId()].path = path
	Imbuing.sendWindow(player, item)
end

function Imbuing.apply(player, slot, id, protection)
	local item, reason = getWindowItem(player)
	if not item then
		closeWindow(player, reason)
		return false
	end

	local imbuement = Imbuements.list[id]
	local itemType = item:getType()
	if not imbuement or slot < 1 or slot > itemType:getImbuementSlots() or not Imbuing.fits(itemType, id) then
		return false
	end

	if imbuement.premium and not player:isPremium() then
		player:sendCancelMessage("You need a premium account to use this imbuement.")
		return false
	end

	if Imbuing.get(item, slot) then
		player:sendCancelMessage("This slot is already imbued.")
		return false
	end

	-- one imbuement of each category on an item
	for other = 1, itemType:getImbuementSlots() do
		local otherId = Imbuing.get(item, other)
		if otherId and Imbuements.list[otherId].category == imbuement.category then
			player:sendCancelMessage("The item already has an imbuement of this kind.")
			return false
		end
	end

	for _, material in ipairs(imbuement.items) do
		if player:getItemCount(material[1]) < material[2] then
			player:sendCancelMessage("You do not have all the materials.")
			return false
		end
	end

	local tier = Imbuements.tiers[imbuement.tier]
	local price = tier.price + (protection and tier.protectionPrice or 0)
	if not player:removeTotalMoney(price) then
		player:sendCancelMessage("You do not have enough money.")
		return false
	end

	for _, material in ipairs(imbuement.items) do
		player:removeItem(material[1], material[2])
	end

	if not protection and math.random(100) > tier.successRate then
		closeWindow(player, "The imbuement failed. You lost the materials and the gold.")
		return false
	end

	Imbuing.set(item, slot, id, tier.duration)
	Imbuing.update(player)
	player:sendTextMessage(MESSAGE_EVENT_ADVANCE, string.format("You imbued your %s with %s.", item:getName(), Imbuing.getName(id)))
	resendWindow(player, item)
	return true
end

function Imbuing.remove(player, slot)
	local item, reason = getWindowItem(player)
	if not item then
		closeWindow(player, reason)
		return false
	end

	local id = Imbuing.get(item, slot)
	if not id then
		return false
	end

	if not player:removeTotalMoney(Imbuements.tiers[Imbuements.list[id].tier].removeCost) then
		player:sendCancelMessage("You do not have enough money.")
		return false
	end

	Imbuing.clear(item, slot)
	Imbuing.update(player)
	resendWindow(player, item)
	return true
end

-- Effects

-- Whether the item is worn where it works: in its own equipment slot, or in a hand for weapons and shields.
local function isWorn(item, slot)
	local itemType = item:getType()
	if slot == CONST_SLOT_LEFT or slot == CONST_SLOT_RIGHT then
		-- every item type has the hand slot bits, so only weapons and shields count here
		return itemType:getWeaponType() ~= WEAPON_NONE
	end
	return bit.band(itemType:getSlotPosition(), bit.lshift(1, slot - 1)) ~= 0
end

-- the player's worn items with imbuements: {item, slot} for each
local function getWorn(player)
	local worn = {}
	for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
		local item = player:getSlotItem(slot)
		if item and item:getType():getImbuementSlots() > 0 and isWorn(item, slot) then
			worn[#worn + 1] = item
		end
	end
	return worn
end

-- each player's worn imbuement effects
local active = state.active

function Imbuing.getActive(player)
	return active[player:getId()]
end

-- Applies the effects of the player's worn imbuements; call after they change.
function Imbuing.update(player)
	local effects = {damage = nil, protection = {}, skills = {}, speed = 0, capacity = 0, paralysis = 0, ids = {}}
	for _, item in ipairs(getWorn(player)) do
		for slot = 1, item:getType():getImbuementSlots() do
			local id = Imbuing.get(item, slot)
			if id then
				effects.ids[#effects.ids + 1] = id
				local effect = Imbuements.list[id].effect
				if effect.type == "damage" then
					effects.damage = effect
				elseif effect.type == "reduction" then
					effects.protection[effect.combat] = (effects.protection[effect.combat] or 0) + effect.value
				elseif effect.type == "skill" then
					local parameter = skillParameters[effect.skill]
					effects.skills[parameter] = (effects.skills[parameter] or 0) + effect.value
				elseif effect.type == "critical" then
					local skills = effects.skills
					skills[CONDITION_PARAM_SPECIALSKILL_CRITICALHITCHANCE] = (skills[CONDITION_PARAM_SPECIALSKILL_CRITICALHITCHANCE] or 0) + effect.chance
					skills[CONDITION_PARAM_SPECIALSKILL_CRITICALHITAMOUNT] = (skills[CONDITION_PARAM_SPECIALSKILL_CRITICALHITAMOUNT] or 0) + effect.amount
				elseif effect.type == "lifeleech" or effect.type == "manaleech" then
					local chance = effect.type == "lifeleech" and CONDITION_PARAM_SPECIALSKILL_LIFELEECHCHANCE or CONDITION_PARAM_SPECIALSKILL_MANALEECHCHANCE
					local amount = effect.type == "lifeleech" and CONDITION_PARAM_SPECIALSKILL_LIFELEECHAMOUNT or CONDITION_PARAM_SPECIALSKILL_MANALEECHAMOUNT
					effects.skills[chance] = math.max(effects.skills[chance] or 0, effect.chance)
					effects.skills[amount] = (effects.skills[amount] or 0) + effect.amount
				elseif effect.type == "speed" then
					effects.speed = effects.speed + effect.value
				elseif effect.type == "capacity" then
					effects.capacity = effects.capacity + effect.value
				elseif effect.type == "paralysis" then
					effects.paralysis = math.max(effects.paralysis, effect.chance)
				end
			end
		end
	end

	local playerId = player:getId()
	local previous = active[playerId]
	table.sort(effects.ids)
	effects.key = table.concat(effects.ids, ",")
	if previous and previous.key == effects.key then
		return
	end
	active[playerId] = effects

	player:removeCondition(CONDITION_ATTRIBUTES, CONDITIONID_DEFAULT, Imbuing.conditionSubId)
	if next(effects.skills) then
		local condition = Condition(CONDITION_ATTRIBUTES, CONDITIONID_DEFAULT)
		condition:setParameter(CONDITION_PARAM_SUBID, Imbuing.conditionSubId)
		condition:setParameter(CONDITION_PARAM_TICKS, -1)
		for parameter, value in pairs(effects.skills) do
			condition:setParameter(parameter, value)
		end
		player:addCondition(condition)
	end

	-- the imbuements give speed in the units Tibia shows, which are half the server's
	local speed = effects.speed * 2 - (previous and previous.speed * 2 or 0)
	if speed ~= 0 then
		player:changeSpeed(speed)
	end

	if player:getCapacityBonus() ~= effects.capacity then
		player:setCapacityBonus(effects.capacity)
	end

	-- the elemental damage is split from the weapon hit before it is blocked, so each part meets its own defences
	local damage = effects.damage
	player:setWeaponConversion(damage and damage.combat or COMBAT_NONE, damage and damage.value or 0)
end

-- paralysis already rolled for each player, by its end time
local deflected = state.deflected

-- Drops what is kept for the player; on login too, as a player who died or was kicked has not logged out and gets
-- the same id again. On logout it also takes the speed away, in case the player stays (a script cancels the logout).
function Imbuing.forget(player, loggingOut)
	local playerId = player:getId()
	local effects = active[playerId]
	if loggingOut and effects and effects.speed ~= 0 then
		player:changeSpeed(-effects.speed * 2)
	end
	active[playerId] = nil
	windows[playerId] = nil
	deflected[playerId] = nil
end

-- the time a hit taken by magic shield was reduced, so the rest of it that reaches the health is not reduced again
local shielded = state.shielded

local function protect(creature, primaryDamage, primaryType, secondaryDamage, secondaryType)
	local defending = active[creature:getId()]
	if not defending then
		return false, primaryDamage, secondaryDamage
	end

	local protection = defending.protection
	local changed = false
	if protection[primaryType] then
		primaryDamage = math.floor(primaryDamage * math.max(0, 100 - protection[primaryType]) / 100)
		changed = true
	end
	if protection[secondaryType] then
		secondaryDamage = math.floor(secondaryDamage * math.max(0, 100 - protection[secondaryType]) / 100)
		changed = true
	end
	return changed, primaryDamage, secondaryDamage
end

-- The target's elemental protection on a hit to its health.
function Imbuing.onHealthChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if primaryType == COMBAT_HEALING or not creature:isPlayer() then
		return primaryDamage, primaryType, secondaryDamage, secondaryType
	end

	local playerId = creature:getId()
	local time = shielded[playerId]
	shielded[playerId] = nil
	if time and os.mtime() - time <= 1 then
		return primaryDamage, primaryType, secondaryDamage, secondaryType
	end

	local _
	_, primaryDamage, secondaryDamage = protect(creature, primaryDamage, primaryType, secondaryDamage, secondaryType)
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

-- The same on a hit taken by magic shield, which comes before the health change of what is left of it.
function Imbuing.onManaChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if primaryType == COMBAT_HEALING or primaryType == COMBAT_MANADRAIN or not creature:isPlayer() or
			not (creature:getCondition(CONDITION_MANASHIELD) or creature:getCondition(CONDITION_MANASHIELD_BREAKABLE)) then
		return primaryDamage, primaryType, secondaryDamage, secondaryType
	end

	local changed
	changed, primaryDamage, secondaryDamage = protect(creature, primaryDamage, primaryType, secondaryDamage, secondaryType)
	shielded[creature:getId()] = changed and os.mtime() or nil
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

-- Runs every second: the time of the worn imbuements outside protection zones, the effects (an item can come or go
-- without being moved by the player, such as in a trade or by a script) and paralysis deflection.
function Imbuing.onThink(player)
	local tile = player:getTile()
	if tile and not tile:hasFlag(TILESTATE_PROTECTIONZONE) then
		for _, item in ipairs(getWorn(player)) do
			for slot = 1, item:getType():getImbuementSlots() do
				local id, seconds = Imbuing.get(item, slot)
				if id then
					if seconds <= 1 then
						Imbuing.clear(item, slot)
						player:sendTextMessage(MESSAGE_STATUS_SMALL, string.format("Your %s imbuement on your %s has run out.", Imbuing.getName(id), item:getName()))
					else
						item:setCustomAttribute("imbuementTime" .. slot, seconds - 1)
					end
				end
			end
		end
	end
	Imbuing.update(player)

	local effects = active[player:getId()]
	local paralysis = player:getCondition(CONDITION_PARALYZE)
	if effects and effects.paralysis > 0 and paralysis then
		local endTime = paralysis:getEndTime()
		if deflected[player:getId()] ~= endTime then
			deflected[player:getId()] = endTime
			if math.random(100) <= effects.paralysis then
				player:removeCondition(CONDITION_PARALYZE)
				player:getPosition():sendMagicEffect(CONST_ME_MAGIC_GREEN)
			end
		end
	end
end
