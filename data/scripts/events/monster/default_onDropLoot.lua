local event = Event()

event.onDropLoot = function(self, corpse)
	if configManager.getNumber(configKeys.RATE_LOOT) == 0 then
		return
	end

	-- a reward boss gives each participant their own loot instead (data/scripts/lib/reward_chest.lua)
	if Reward.isRewardBoss(self) then
		return
	end

	local player = Player(corpse:getCorpseOwner())
	local mType = self:getType()
	local doCreateLoot = false

	if not player or player:getStamina() > 840 or not configManager.getBoolean(configKeys.STAMINA_SYSTEM) then
		doCreateLoot = true
	end

	if doCreateLoot then
		-- the bosstiary's loot bonus gives more rolls, and a prey loot bonus is the chance of one more
		local rolls = Bosstiary.getLootRolls(player, mType)
		if player and Prey.isEnabled() and math.random(100) <= Prey.getBonus(player, self, PREY_BONUS_LOOT) then
			rolls = rolls + 1
		end

		local monsterLoot = mType:getLoot()
		-- the Gut charm makes creature products likelier
		local gut = player and Charms.getGutBonus(player, self) or 0
		if gut > 0 then
			for _, loot in ipairs(monsterLoot) do
				if Charms.isCreatureProduct(ItemType(loot.itemId)) then
					loot.chance = math.min(MAX_LOOTCHANCE, math.floor(loot.chance * (1 + gut / 100)))
				end
			end
		end

		for _ = 1, rolls do
			for i = 1, #monsterLoot do
				local item = corpse:createLootItem(monsterLoot[i])
				if not item then
					print("[Warning] DropLoot: Could not add loot item to corpse.")
				end
			end
		end
	end

	if player then
		local text
		if doCreateLoot then
			text = ("Loot of %s: %s."):format(mType:getNameDescription(), corpse:getContentDescription())
		else
			text = ("Loot of %s: nothing (due to low stamina)."):format(mType:getNameDescription())
		end
		local party = player:getParty()
		if party then
			party:broadcastPartyLoot(text)
		else
			player:sendTextMessage(MESSAGE_LOOT, text)
		end
	end
end

event:register()
