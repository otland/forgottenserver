local checkBless = Action()

function checkBless.onUse(player, item, fromPosition, target, toPosition, isHotkey)
	local message = {}
	if player:hasAdventurersBlessing() then
		message[#message + 1] = "You are protected by the Adventurer's Blessing."
	end

	local names = {}
	for _, blessing in ipairs(Blessings.clientOrder) do
		local charges = player:getBlessingCharges(blessing)
		if charges > 0 then
			names[#names + 1] = string.format("%s (%d)", Blessings.getName(blessing), charges)
		end
	end

	if #names > 0 then
		message[#message + 1] = "Received blessings:"
		message[#message + 1] = table.concat(names, "\n")
	elseif #message == 0 then
		message[#message + 1] = "No blessings received."
	end
	player:sendTextMessage(MESSAGE_EVENT_ADVANCE, table.concat(message, "\n"))
	return true
end

checkBless:id(12424, 6561)
checkBless:register()
