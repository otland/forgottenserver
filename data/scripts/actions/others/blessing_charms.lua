local items = {
	[11260] = {text = "The Spiritual Shielding protects you.", id = BLESSING_SPIRITUAL_SHIELDING, effect = CONST_ME_LOSEENERGY},
	[11259] = {text = "The Embrace of Tibia surrounds you.", id = BLESSING_EMBRACE_OF_TIBIA, effect = CONST_ME_MAGIC_BLUE},
	[11261] = {text = "The Fire of the Suns engulfs you.", id = BLESSING_FIRE_OF_THE_SUNS, effect = CONST_ME_MAGIC_RED},
	[11262] = {text = "The Wisdom of Solitude inspires you.", id = BLESSING_WISDOM_OF_SOLITUDE, effect = CONST_ME_MAGIC_GREEN},
	[11258] = {text = "The Spark of the Phoenix emblazes you.", id = BLESSING_SPARK_OF_THE_PHOENIX, effect = CONST_ME_FIREATTACK},
	[28016] = {text = "The Heart of the Mountain strengthens you.", id = BLESSING_HEART_OF_THE_MOUNTAIN, effect = CONST_ME_MAGIC_GREEN},
	[28017] = {text = "The Blood of the Mountain flows through you.", id = BLESSING_BLOOD_OF_THE_MOUNTAIN, effect = CONST_ME_MAGIC_RED}
}

local blessingCharms = Action()

function blessingCharms.onUse(player, item, fromPosition, target, toPosition, isHotkey)
	local blessItem = items[item.itemid]
	if blessItem then
		if player:getBlessingCharges(blessItem.id) >= Blessings.maxCharges then
			player:say("You cannot hold more charges of this blessing.", TALKTYPE_MONSTER_SAY)
			return true
		end
		player:addBlessing(blessItem.id)
		player:addBlessingHistory(string.format("Received %s from a charm.", Blessings.getName(blessItem.id)))
		player:say(blessItem.text, TALKTYPE_MONSTER_SAY)
		player:getPosition():sendMagicEffect(blessItem.effect)
		player:sendSupplyUsed(item)
		item:remove(1)
	end
	return true
end

for k, v in pairs(items) do
	blessingCharms:id(k)
end
blessingCharms:register()
