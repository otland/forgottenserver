-- The imbuing shrine: used on an item, it opens the imbuing window for it.
local shrine = Action()

function shrine.onUse(player, item, fromPosition, target, toPosition, isHotkey)
	if not target or type(target) ~= "userdata" or not target:isItem() then
		player:sendCancelMessage("Use the shrine on the item you want to imbue.")
		return true
	end

	Imbuing.open(player, target, item)
	return true
end

for _, id in ipairs(Imbuing.shrines) do
	shrine:id(id)
end
shrine:register()
