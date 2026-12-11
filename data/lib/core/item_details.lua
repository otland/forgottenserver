-- The details the client shows when an item is inspected: a list of {name, value} pairs.
-- ItemType:getDetails() describes the kind of item, Item:getDetails() the item itself (charges, its own attack, ...).

local weaponTypeNames = {
	[WEAPON_SWORD] = "sword",
	[WEAPON_CLUB] = "club",
	[WEAPON_AXE] = "axe",
	[WEAPON_SHIELD] = "shield",
	[WEAPON_DISTANCE] = "distance",
	[WEAPON_WAND] = "wand",
	[WEAPON_AMMO] = "ammunition",
	[WEAPON_QUIVER] = "quiver"
}

local bodyPositions = {
	{SLOTP_HEAD, "head"},
	{SLOTP_NECKLACE, "neck"},
	{SLOTP_ARMOR, "body"},
	{SLOTP_LEGS, "legs"},
	{SLOTP_FEET, "feet"},
	{SLOTP_RING, "finger"},
	{SLOTP_AMMO, "extra slot"},
	{SLOTP_BACKPACK, "container"}
}

local effects = {
	{CONDITION_DRUNK, "hard drinking"},
	{CONDITION_POISON, "poison immunity"},
	{CONDITION_FIRE, "fire immunity"},
	{CONDITION_ENERGY, "energy immunity"},
	{CONDITION_BLEEDING, "bleeding immunity"},
	{CONDITION_PARALYZE, "paralysis immunity"},
	{CONDITION_DROWN, "water breathing"},
	{CONDITION_FREEZING, "freezing immunity"},
	{CONDITION_DAZZLED, "dazzle immunity"},
	{CONDITION_CURSED, "curse immunity"}
}

local function capitalize(text)
	return (text:gsub("^%l", string.upper))
end

local function formatWeight(weight)
	return string.format("%0.2f oz", weight / 100)
end

local function formatDuration(milliseconds)
	local minutes = math.ceil(milliseconds / 60000)
	if minutes >= 60 then
		return string.format("%d:%02dh", math.floor(minutes / 60), minutes % 60)
	end
	return string.format("%d min", minutes)
end

local function addAttack(details, itemType, obj)
	local attack = obj:getAttack() or 0
	if itemType:isBow() then
		-- bows and crossbows
		local parts = {}
		if attack ~= 0 then
			parts[#parts + 1] = string.format("attack %+d", attack)
		end
		local hitChance = obj:getHitChance() or 0
		if hitChance ~= 0 then
			parts[#parts + 1] = string.format("chance to hit %+d%%", hitChance)
		end
		parts[#parts + 1] = string.format("%d fields", obj:getShootRange() or itemType:getShootRange())
		details[#details + 1] = {"Attack", table.concat(parts, ", ")}
		return
	end

	local elementDamage = itemType:getElementDamage()
	if elementDamage ~= 0 and itemType:getElementType() ~= COMBAT_NONE then
		local element = string.format("%d %s", elementDamage, getCombatName(itemType:getElementType()))
		details[#details + 1] = {"Attack", attack ~= 0 and string.format("%d physical + %s", attack, element) or element}
	elseif attack ~= 0 then
		details[#details + 1] = {"Attack", tostring(attack)}
	end
end

local function addDefense(details, itemType, obj)
	local defense, extraDefense = obj:getDefense() or 0, obj:getExtraDefense() or 0
	if defense ~= 0 or extraDefense ~= 0 then
		details[#details + 1] = {"Defence", extraDefense ~= 0 and string.format("%d %+d", defense, extraDefense) or tostring(defense)}
	end

	local armor = obj:getArmor() or 0
	if armor ~= 0 then
		details[#details + 1] = {"Armor", tostring(armor)}
	end
end

local function addAbilities(details, itemType)
	local abilities = itemType:getAbilities()

	local protections = {}
	for index, value in ipairs(abilities.absorbPercent) do
		if value ~= 0 then
			protections[#protections + 1] = string.format("%s %+d%%", getCombatName(2 ^ (index - 1)), value)
		end
	end
	if #protections > 0 then
		details[#details + 1] = {"Protection", table.concat(protections, ", ")}
	end

	local boosts = {}
	if abilities.speed ~= 0 then
		boosts[#boosts + 1] = string.format("speed %+d", math.floor(abilities.speed / 2))
	end
	for index, value in ipairs(abilities.skills) do
		if value ~= 0 then
			boosts[#boosts + 1] = string.format("%s %+d", getSkillName(index - 1), value)
		end
	end
	for index, value in ipairs(abilities.stats) do
		if value ~= 0 then
			boosts[#boosts + 1] = string.format("%s %+d", getStatName(index - 1), value)
		end
	end
	for index, value in ipairs(abilities.statsPercent) do
		if value ~= 0 then
			boosts[#boosts + 1] = string.format("%s %d%%", getStatName(index - 1), value)
		end
	end
	for index, value in ipairs(abilities.specialSkills) do
		if value ~= 0 then
			local skill = index - 1
			if skill == SPECIALSKILL_CRITICALHITCHANCE or skill == SPECIALSKILL_LIFELEECHCHANCE or skill == SPECIALSKILL_MANALEECHCHANCE then
				boosts[#boosts + 1] = string.format("%s %d%%", getSpecialSkillName(skill), value)
			else
				boosts[#boosts + 1] = string.format("%s %+d%%", getSpecialSkillName(skill), value)
			end
		end
	end
	if #boosts > 0 then
		details[#details + 1] = {"Skill Boost", table.concat(boosts, ", ")}
	end

	for index, value in ipairs(abilities.specialMagicLevel) do
		if value ~= 0 then
			details[#details + 1] = {capitalize(getCombatName(2 ^ (index - 1))) .. " Magic Level", string.format("%+d", value)}
		end
	end

	local itemEffects = {}
	if abilities.manaShield then
		itemEffects[#itemEffects + 1] = "magic shield"
	end
	if abilities.invisible then
		itemEffects[#itemEffects + 1] = "invisibility"
	end
	if abilities.regeneration or abilities.healthGain > 0 or abilities.manaGain > 0 then
		itemEffects[#itemEffects + 1] = "faster regeneration"
	end
	for _, effect in ipairs(effects) do
		if bit.band(abilities.conditionSuppressions, effect[1]) ~= 0 then
			itemEffects[#itemEffects + 1] = effect[2]
		end
	end
	if #itemEffects > 0 then
		details[#details + 1] = {"Effect", table.concat(itemEffects, ", ")}
	end
end

local function addRequirements(details, itemType)
	local wieldInfo = itemType:getWieldInfo()
	if bit.band(wieldInfo, WIELDINFO_PREMIUM) ~= 0 then
		details[#details + 1] = {"Required", "Premium"}
	end
	if bit.band(wieldInfo, WIELDINFO_LEVEL) ~= 0 then
		details[#details + 1] = {"Required Level", tostring(itemType:getMinReqLevel())}
	end
	if bit.band(wieldInfo, WIELDINFO_MAGLV) ~= 0 then
		details[#details + 1] = {"Required Magic Level", tostring(itemType:getMinReqMagicLevel())}
	end
	local vocations = itemType:getVocationString()
	if vocations ~= "" then
		details[#details + 1] = {"Professions", vocations}
	end
end

local function addSlot(details, itemType)
	local weaponType = itemType:getWeaponType()
	local twoHanded = bit.band(itemType:getSlotPosition(), SLOTP_TWO_HAND) ~= 0
	local weaponName = weaponTypeNames[weaponType]
	if weaponName and weaponType ~= WEAPON_SHIELD then
		details[#details + 1] = {"Weapon Type", twoHanded and weaponName .. ", two-handed" or weaponName}
	end

	if weaponType == WEAPON_SHIELD or weaponType == WEAPON_QUIVER then
		details[#details + 1] = {"Body Position", "shield hand"}
		return
	elseif weaponType ~= WEAPON_NONE and weaponType ~= WEAPON_AMMO then
		details[#details + 1] = {"Body Position", twoHanded and "both hands" or "weapon hand"}
		return
	end

	local slots = itemType:getSlotPosition()
	for _, slot in ipairs(bodyPositions) do
		if bit.band(slots, slot[1]) ~= 0 then
			details[#details + 1] = {"Body Position", slot[2]}
			return
		end
	end
end

local function getDetails(itemType, item)
	local details = {}
	-- attack, defense and the like of the item itself, else of its type
	local obj = item or itemType

	local description = item and item:getSpecialDescription() or ""
	if description == "" then
		description = itemType:getDescription()
	end
	if description ~= "" then
		details[#details + 1] = {"Description", description}
	end

	if itemType:isContainer() then
		details[#details + 1] = {"Capacity", tostring(itemType:getCapacity())}
	end

	if itemType:hasShowCharges() then
		local charges = item and item:getCharges() or itemType:getCharges()
		if charges > 0 then
			details[#details + 1] = {"Charges", tostring(charges)}
		end
	end

	addAttack(details, itemType, obj)
	addDefense(details, itemType, obj)
	addAbilities(details, itemType)

	local classification = itemType:getClassification()
	if classification > 0 then
		details[#details + 1] = {"Classification", tostring(classification)}
	end

	local runeSpellName = itemType:getRuneSpellName()
	if runeSpellName then
		details[#details + 1] = {"Rune Spell Name", runeSpellName}
	end

	if item and itemType:isKey() then
		details[#details + 1] = {"Key", string.format("%04d", item:getActionId())}
	end

	if itemType:hasShowDuration() then
		local duration = item and item:getDuration() or itemType:getDurationMax() * 1000
		if duration and duration > 0 then
			details[#details + 1] = {"Expires", formatDuration(duration)}
		end
	end

	if itemType:isPickupable() then
		local weight = item and item:getWeight() or itemType:getWeight()
		details[#details + 1] = {itemType:isContainer() and item and "Total Weight" or "Weight", formatWeight(weight)}
	end

	addRequirements(details, itemType)
	addSlot(details, itemType)
	return details
end

function ItemType:getDetails()
	return getDetails(self)
end

function Item:getDetails()
	return getDetails(self:getType(), self)
end
