local periods = {"day", "week", "month"}

function onSay(player, words, param)
	local rule = player:getNextSkullRule()
	local kills = player:getUnjustifiedKills(rule)
	local skullName = rule.skull == SKULL_BLACK and "black" or "red"

	local lines = {}
	for index, limit in ipairs(rule.limits) do
		lines[#lines + 1] = string.format("Last %s: %d unjustified kill%s, %d more for a %s skull.",
			periods[index] or (limit.time .. " seconds"), kills[index], kills[index] ~= 1 and "s" or "",
			math.max(0, limit.kills - kills[index]), skullName)
	end

	local skull = player:getSkull()
	if skull == SKULL_RED or skull == SKULL_BLACK then
		local hours = math.ceil(player:getSkullTime() / 3600)
		lines[#lines + 1] = string.format("Your %s skull ends in %d hour%s.", skull == SKULL_BLACK and "black" or "red",
			hours, hours ~= 1 and "s" or "")
	end

	player:sendTextMessage(MESSAGE_INFO_DESCR, table.concat(lines, "\n"))
	player:sendUnjustifiedPoints()
	return false
end
