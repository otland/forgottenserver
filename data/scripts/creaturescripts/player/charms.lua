-- A hit on a player with a magic shield goes through onManaChange first, and through onHealthChange for what the
-- shield did not absorb: the charms roll in onManaChange then, once for the whole hit. player id -> the attacker's id
-- of the hit the charms rolled for, until its onHealthChange (or the end of the dispatcher task).
local rolled = {}

local function isCreatureAttack(attacker, primaryType, origin)
	return attacker and attacker:isMonster() and primaryType ~= COMBAT_HEALING and Charms.isAttack(origin)
end

local health = CreatureEvent("CharmsPlayerHealth")

function health.onHealthChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if isCreatureAttack(attacker, primaryType, origin) then
		local playerId = creature:getId()
		if rolled[playerId] == attacker:getId() then
			rolled[playerId] = nil
		else
			return Charms.onCreatureAttack(creature, attacker, primaryDamage, primaryType, secondaryDamage,
				secondaryType)
		end
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

health:register()

local mana = CreatureEvent("CharmsPlayerMana")

function mana.onManaChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if not attacker or not attacker:isMonster() then
		return primaryDamage, primaryType, secondaryDamage, secondaryType
	end

	if primaryType == COMBAT_MANADRAIN then
		if Charms.onManaDrain(creature, attacker, math.abs(primaryDamage + secondaryDamage)) then
			return 0, primaryType, 0, secondaryType
		end
	elseif isCreatureAttack(attacker, primaryType, origin) then
		-- a hit the magic shield takes
		primaryDamage, primaryType, secondaryDamage, secondaryType = Charms.onCreatureAttack(creature, attacker,
			primaryDamage, primaryType, secondaryDamage, secondaryType)
		if primaryDamage + secondaryDamage ~= 0 then
			local playerId, attackerId = creature:getId(), attacker:getId()
			rolled[playerId] = attackerId
			addEvent(function()
				if rolled[playerId] == attackerId then
					rolled[playerId] = nil
				end
			end, 0)
		end
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

mana:register()

local prepareDeath = CreatureEvent("CharmsPlayerPrepareDeath")

function prepareDeath.onPrepareDeath(creature, killer)
	Charms.onKilledBy(creature, killer)
	return true
end

prepareDeath:register()

local login = CreatureEvent("CharmsLogin")

function login.onLogin(player)
	player:registerEvent("CharmsPlayerHealth")
	player:registerEvent("CharmsPlayerMana")
	player:registerEvent("CharmsPlayerPrepareDeath")
	return true
end

login:register()

local logout = CreatureEvent("CharmsLogout")

function logout.onLogout(player)
	Charms.forget(player)
	return true
end

logout:register()
