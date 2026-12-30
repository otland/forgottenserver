local function sendBasicInfo(self, msg)
	msg:addString(self:getName())
	msg:addString(self:getVocation():getName())
	msg:addU16(self:getLevel())

	local outfit = self:getOutfit()
	if outfit.lookType ~= 0 then
		msg:addU16(outfit.lookType)
		msg:addByte(outfit.lookHead)
		msg:addByte(outfit.lookBody)
		msg:addByte(outfit.lookLegs)
		msg:addByte(outfit.lookFeet)
		msg:addByte(outfit.lookAddons)
	else
		msg:addU16(outfit.lookTypeEx)
	end

	msg:addByte(0) -- hide stamina
	msg:addByte(1) -- enable store summary & character titles
	msg:addString("") -- character title

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local function sendCombatStats(self, msg)
	for skillId = SPECIALSKILL_CRITICALHITCHANCE, SPECIALSKILL_MANALEECHAMOUNT do
		msg:addU16(self:getSpecialSkill(skillId))
		msg:addU16(0) -- base special skill
	end

	-- fatal, dodge, momentum
	for i = 1, 3 do
		msg:addU16(0)
		msg:addU16(0)
	end

	msg:addU16(0) -- cleave (bonus percent damage to nearby enemies)
	msg:addU16(0) -- bonus magic shield capacity (flat)
	msg:addU16(0) -- bonus magic shield capacity (percent)

	-- perfect shot flat damage bonus at 1-5 range
	for i = 1, 5 do
		msg:addU16(0)
	end

	msg:addU16(0) -- damage reflection (flat, one value for all combat types)
	msg:addByte(self:getProtectingBlessings())
	msg:addByte(BLESSING_LAST - 1) -- the blessings that count, all but Twist of Fate

	-- weapon
	msg:addU16(0) -- base max damage
	msg:addByte(0) -- base element type
	msg:addByte(0) -- percent damage conversion
	msg:addByte(0) -- conversion element type

	msg:addU16(self:getTotalArmor())
	msg:addU16(self:getTotalDefense())

	msg:addDouble(0) -- damage mitigation (in %)

	-- element resistances count
	msg:addByte(0)
	-- structure:
	-- u8 clientcombat
	-- u8 value

	-- active potions count
	msg:addByte(0)
	-- structure:
	-- item clientId
	-- u16 duration

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local clientSkillsId = {
	[0] = CYCLOPEDIA_SKILL_FIST,
	[1] = CYCLOPEDIA_SKILL_CLUB,
	[2] = CYCLOPEDIA_SKILL_SWORD,
	[3] = CYCLOPEDIA_SKILL_AXE,
	[4] = CYCLOPEDIA_SKILL_DISTANCE,
	[5] = CYCLOPEDIA_SKILL_SHIELDING,
	[6] = CYCLOPEDIA_SKILL_FISHING
}

local function sendGeneralStats(self, msg)
	msg:addU64(self:getExperience())
	msg:addU16(self:getLevel())
	msg:addByte(self:getLevelPercent())

	msg:addU16(self:getClientExpDisplay())
	msg:addU32(0) -- tournament exp (deprecated)
	msg:addU16(self:getClientLowLevelBonusDisplay())
	local xpBoostTime = self:getXpBoostTime()
	msg:addU16(xpBoostTime > 0 and self:getXpBoostPercent() or 0) -- store exp bonus
	msg:addU16(self:getClientStaminaBonusDisplay())
	msg:addU16(xpBoostTime) -- exp boost remaining time
	msg:addByte(xpBoostTime > 0 and 0 or 1) -- enable exp boost store button

	msg:addU32(self:getHealth())
	msg:addU32(self:getMaxHealth())
	msg:addU32(self:getMana())
	msg:addU32(self:getMaxMana())
	msg:addByte(self:getSoul())
	msg:addU16(self:getStamina())

	local foodTime = 0
	local condition = self:getCondition(CONDITION_REGENERATION, CONDITIONID_DEFAULT)
	if condition then
		foodTime = condition:getTicks() / 1000
	end

	msg:addU16(foodTime)
	msg:addU16(self:getOfflineTrainingTime() / 60 / 1000)
	msg:addU16(self:getSpeed() / 2)
	msg:addU16(self:getBaseSpeed() / 2)

	local infiniteCapacity = self:hasFlag(PlayerFlag_HasInfiniteCapacity) and 1000000
	msg:addU32(infiniteCapacity or self:getCapacity()) -- base + bonus capacity
	msg:addU32(infiniteCapacity or self:getBaseCapacity())
	msg:addU32(infiniteCapacity or self:getFreeCapacity())

	msg:addByte(CYCLOPEDIA_SKILL_AMOUNT)

	msg:addByte(CYCLOPEDIA_SKILL_MAGIC)
	msg:addU16(self:getMagicLevel())
	msg:addU16(self:getBaseMagicLevel())
	msg:addU16(self:getLoyaltyMagicLevel()) -- base + loyalty bonus
	msg:addU16(self:getMagicLevelPercent() * 100)

	for i = SKILL_FIST, SKILL_FISHING, 1 do
		msg:addByte(clientSkillsId[i])
		msg:addU16(self:getEffectiveSkillLevel(i))
		msg:addU16(self:getSkillLevel(i))

		-- base + loyalty bonus
		msg:addU16(self:getLoyaltySkill(i))
		msg:addU16(self:getSkillPercent(i) * 100)
	end

	msg:addByte(0) -- magic boost (element and value)

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local function sendAchievements(self, msg)
	local achievementIds = self:getAchievements()
	msg:addU16(self:getAchievementPoints())
	msg:addU16(#getSecretAchievements())
	msg:addU16(#achievementIds)

	for _, id in pairs(achievementIds) do
		local achievement = achievements[id]
		local secret = achievement.secret
		msg:addU16(achievement.clientId)
		msg:addU32(self:getStorageValue(PlayerStorageKeys.achievementsBase + id))
		msg:addByte(secret and 0x01 or 0x00)

		if secret then
			msg:addString(achievement.name)
			msg:addString(achievement.description)
			msg:addByte(achievement.grade)
		end
	end

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local function sendBadges(self, msg)
	msg:addByte(0x01) -- show account info
	msg:addByte(0x01) -- account online
	msg:addByte(self:isPremium() and 1 or 0)
	msg:addString(self:getLoyaltyTitle())

	msg:addByte(0) -- badges count
	-- structure:
	-- u32 badge id
	-- string badge name

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local function describeKiller(name, isPlayer)
	if isPlayer then
		return name
	end
	name = name:lower()
	return (name:find("^[aeiou]") and "an " or "a ") .. name
end

-- runs the query for a page of its rows: returns the result, the page and the number of pages
local function queryPage(query, countQuery, entriesPerPage, page)
	local entries, pages = 0, 1
	local resultId = db.storeQuery(countQuery)
	if resultId then
		entries = result.getNumber(resultId, "entries")
		result.free(resultId)
	end
	if entriesPerPage == 0 then
		entriesPerPage = 1
	end
	pages = math.max(1, math.ceil(entries / entriesPerPage))
	page = math.max(1, math.min(page, pages))

	resultId = db.storeQuery(string.format("%s LIMIT %d, %d", query, (page - 1) * entriesPerPage, entriesPerPage))
	return resultId, page, pages
end

local function sendRecentDeaths(self, msg, entriesPerPage, page)
	local where = string.format("FROM `player_deaths` WHERE `player_id` = %d", self:getGuid())
	local deaths, pages = {}, 1
	local resultId
	resultId, page, pages = queryPage("SELECT `time`, `level`, `killed_by`, `is_player`, `mostdamage_by`, "
		.. "`mostdamage_is_player` " .. where .. " ORDER BY `time` DESC",
		"SELECT COUNT(*) AS `entries` " .. where, entriesPerPage, page)
	if resultId then
		repeat
			local killers = {describeKiller(result.getString(resultId, "killed_by"),
				result.getNumber(resultId, "is_player") ~= 0)}
			local mostDamage = result.getString(resultId, "mostdamage_by")
			if mostDamage ~= "" and mostDamage ~= result.getString(resultId, "killed_by") then
				killers[2] = describeKiller(mostDamage, result.getNumber(resultId, "mostdamage_is_player") ~= 0)
			end
			deaths[#deaths + 1] = {
				time = result.getNumber(resultId, "time"),
				cause = string.format("Died at Level %d by %s.", result.getNumber(resultId, "level"),
					table.concat(killers, " and "))
			}
		until not result.next(resultId)
		result.free(resultId)
	end

	msg:addU16(page)
	msg:addU16(pages)
	msg:addU16(#deaths)
	for _, death in ipairs(deaths) do
		msg:addU32(death.time)
		msg:addString(death.cause)
	end

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local KILL_JUSTIFIED = 0
local KILL_UNJUSTIFIED = 1
local KILL_ASSISTED = 3

local function sendRecentPvpKills(self, msg, entriesPerPage, page)
	local name = db.escapeString(self:getName())
	local where = string.format("FROM `player_deaths` d JOIN `players` p ON p.`id` = d.`player_id` "
		.. "WHERE (d.`killed_by` = %s AND d.`is_player` = 1) OR (d.`mostdamage_by` = %s AND d.`mostdamage_is_player` = 1)",
		name, name)
	local kills, pages = {}, 1
	local resultId
	resultId, page, pages = queryPage("SELECT d.`time`, d.`level`, p.`name`, d.`killed_by`, d.`unjustified`, "
		.. "d.`mostdamage_unjustified` " .. where .. " ORDER BY d.`time` DESC",
		"SELECT COUNT(*) AS `entries` " .. where, entriesPerPage, page)
	if resultId then
		repeat
			local lastHit = result.getString(resultId, "killed_by") == self:getName()
			local status = KILL_ASSISTED
			if lastHit then
				status = result.getNumber(resultId, "unjustified") ~= 0 and KILL_UNJUSTIFIED or KILL_JUSTIFIED
			end
			kills[#kills + 1] = {
				time = result.getNumber(resultId, "time"),
				description = string.format("Killed %s at Level %d.", result.getString(resultId, "name"),
					result.getNumber(resultId, "level")),
				status = status
			}
		until not result.next(resultId)
		result.free(resultId)
	end

	msg:addU16(page)
	msg:addU16(pages)
	msg:addU16(#kills)
	for _, kill in ipairs(kills) do
		msg:addU32(kill.time)
		msg:addString(kill.description)
		msg:addByte(kill.status)
	end

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

-- counts the items by client id, including those in containers
local function countItems(counts, item)
	local itemType = ItemType(item:getId())
	local clientId = itemType:getClientId()
	if clientId ~= 0 then
		local entry = counts[clientId]
		if not entry then
			entry = {count = 0, classified = itemType:getClassification() > 0}
			counts[clientId] = entry
		end
		entry.count = entry.count + item:getCount()
	end
	if itemType:isContainer() then
		-- containers come with the methods of Container
		for _, inner in ipairs(item:getItems()) do
			countItems(counts, inner)
		end
	end
end

local function countContents(counts, container)
	if container then
		for _, item in ipairs(container:getItems()) do
			countItems(counts, item)
		end
	end
	return counts
end

local function addItemCounts(msg, counts)
	local ids = {}
	for clientId in pairs(counts) do
		ids[#ids + 1] = clientId
	end
	table.sort(ids)

	msg:addU16(#ids)
	for _, clientId in ipairs(ids) do
		local entry = counts[clientId]
		msg:addU16(clientId)
		if entry.classified then
			msg:addByte(0) -- tier
		end
		msg:addU32(entry.count)
	end
end

local function sendItemSummary(self, msg)
	local inventory = {}
	for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
		local item = self:getSlotItem(slot)
		if item then
			countItems(inventory, item)
		end
	end

	local depot = {}
	for _, town in ipairs(Game.getTowns()) do
		countContents(depot, self:getDepotChest(town:getId()))
	end

	addItemCounts(msg, inventory)
	addItemCounts(msg, countContents({}, self:getStoreInbox()))
	addItemCounts(msg, {}) -- supply stash
	addItemCounts(msg, depot)
	addItemCounts(msg, countContents({}, self:getInbox()))

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local APPEARANCE_NONE = 0
local APPEARANCE_QUEST = 1

local function sendAppearances(self, msg)
	local current = self:getOutfit()

	local outfits = {}
	for _, outfit in ipairs(Game.getOutfits(self:getSex())) do
		if self:hasOutfit(outfit.lookType) then
			local addons = 0
			for addon = 1, 2 do
				if self:hasOutfit(outfit.lookType, addon) then
					addons = addons + addon
				end
			end
			outfits[#outfits + 1] = {outfit = outfit, addons = addons}
		end
	end

	msg:addU16(#outfits)
	for _, entry in ipairs(outfits) do
		msg:addU16(entry.outfit.lookType)
		msg:addString(entry.outfit.name)
		msg:addByte(entry.addons)
		-- outfits that are not unlocked for everybody come from quests
		msg:addByte(entry.outfit.unlocked and APPEARANCE_NONE or APPEARANCE_QUEST)
		msg:addU32(entry.outfit.lookType == current.lookType and 1000 or 0)
	end
	if #outfits > 0 then
		msg:addByte(current.lookHead)
		msg:addByte(current.lookBody)
		msg:addByte(current.lookLegs)
		msg:addByte(current.lookFeet)
	end

	local mounts = {}
	for _, mount in ipairs(Game.getMounts()) do
		if self:hasMount(mount.id) then
			mounts[#mounts + 1] = mount
		end
	end

	msg:addU16(#mounts)
	for _, mount in ipairs(mounts) do
		msg:addU16(mount.clientId)
		msg:addString(mount.name)
		msg:addByte(APPEARANCE_NONE)
		msg:addU32(mount.clientId == current.lookMount and 1000 or 0)
	end
	if #mounts > 0 then
		msg:addByte(current.lookMountHead)
		msg:addByte(current.lookMountBody)
		msg:addByte(current.lookMountLegs)
		msg:addByte(current.lookMountFeet)
	end

	msg:addU16(0) -- familiars

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

-- what the character got from the store
local function sendStoreSummary(self, msg)
	msg:addU32(self:getXpBoostTime()) -- XP boost time
	msg:addU32(0) -- daily reward XP boost time
	msg:addByte(0) -- blessings
	msg:addByte(0) -- prey slots
	msg:addByte(0) -- prey wildcards
	msg:addByte(math.min(DailyReward.getInstantAccess(self), 0xFF)) -- instant reward accesses
	msg:addByte(0) -- charm expansion
	msg:addByte(0) -- hirelings
	msg:addByte(0) -- hireling jobs
	msg:addByte(0) -- hireling outfits
	msg:addU16(0) -- house items

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local function sendInspection(self, msg)
	local items = {}
	for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
		local item = self:getSlotItem(slot)
		if item then
			items[#items + 1] = {slot = slot, item = item}
		end
	end

	msg:addByte(#items)
	for _, entry in ipairs(items) do
		msg:addByte(entry.slot)
		Inspection.addItem(msg, entry.item:getName(), entry.item)
	end

	msg:addString(self:getName())
	local outfit = self:getOutfit()
	if outfit.lookType ~= 0 then
		msg:addU16(outfit.lookType)
		msg:addByte(outfit.lookHead)
		msg:addByte(outfit.lookBody)
		msg:addByte(outfit.lookLegs)
		msg:addByte(outfit.lookFeet)
		msg:addByte(outfit.lookAddons)
	else
		msg:addU16(outfit.lookTypeEx)
	end

	local outfitName = "unknown"
	for _, entry in ipairs(Game.getOutfits(self:getSex())) do
		if entry.lookType == outfit.lookType then
			outfitName = entry.name
			break
		end
	end

	msg:addByte(3)
	msg:addString("Level")
	msg:addString(tostring(self:getLevel()))
	msg:addString("Vocation")
	msg:addString(self:getVocation():getName())
	msg:addString("Outfit")
	msg:addString(outfitName)

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local function sendTitles(self, msg)
	msg:addByte(0) -- current title
	msg:addByte(0) -- titles

	msg:sendToPlayer(self)
	msg:delete()
	return true
end

local BASIC_INFO = 0x00
local GENERAL_STATS = 0x01
local COMBAT_STATS = 0x02
local RECENT_DEATHS = 0x03
local RECENT_PVP_KILLS = 0x04
local ACHIEVEMENTS = 0x05
local ITEM_SUMMARY = 0x06
local APPEARANCES = 0x07
local STORE = 0x08
local INSPECTION = 0x09
local BADGES = 0x0A
local TITLES = 0x0B

local handlers = {
	[BASIC_INFO] = sendBasicInfo,
	[GENERAL_STATS] = sendGeneralStats,
	[COMBAT_STATS] = sendCombatStats,
	[RECENT_DEATHS] = sendRecentDeaths,
	[RECENT_PVP_KILLS] = sendRecentPvpKills,
	[ACHIEVEMENTS] = sendAchievements,
	[ITEM_SUMMARY] = sendItemSummary,
	[APPEARANCES] = sendAppearances,
	[STORE] = sendStoreSummary,
	[BADGES] = sendBadges,
	[INSPECTION] = sendInspection,
	[TITLES] = sendTitles,
}

local handler = PacketHandler(0xE5)

function handler.onReceive(player, msg)
	msg:skipBytes(4)
	local type = msg:getByte()
	local method = handlers[type]
	if method then
		local entriesPerPage, page = 0, 0
		if type == RECENT_DEATHS or type == RECENT_PVP_KILLS then
			entriesPerPage, page = msg:getU16(), msg:getU16()
		end

		local response = NetworkMessage()
		response:addByte(0xDA)
		response:addByte(type)
		response:addByte(0x00)
		method(player, response, entriesPerPage, page)
	end
end

handler:register()
