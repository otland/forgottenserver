-- Server side of the end-to-end tests (tests/e2e): runs the Lua the tests drop into /ctl. Never install it on a real
-- server. The tests write <n>.lua, this answers with <n>.json.
local CTL = os.getenv("E2E_CTL")
if not CTL then
	return
end

local function encode(value)
	local kind = type(value)
	if kind == "string" then
		return '"' .. value:gsub('[%c"\\\128-\255]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
	elseif kind == "number" or kind == "boolean" then
		return tostring(value)
	elseif kind == "table" then
		local parts = {}
		if #value > 0 then
			for _, entry in ipairs(value) do
				parts[#parts + 1] = encode(entry)
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		for key, entry in pairs(value) do
			parts[#parts + 1] = encode(tostring(key)) .. ":" .. encode(entry)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	elseif kind == "nil" then
		return "null"
	end
	return encode(tostring(value))
end

-- Helpers for the chunks the tests send ------------------------------------------------------------------------------
E2E = {}

-- A walled-off lawn far away from the real map; (x, y, z) is its centre.
function E2E.arena(x, y, z)
	for dx = -8, 8 do
		for dy = -6, 6 do
			local position = Position(x + dx, y + dy, z)
			if not Tile(position) then
				Game.createTile(position, true)
				Game.createItem(4526, 1, position) -- grass
				if math.abs(dx) == 8 or math.abs(dy) == 6 then
					Game.createItem(1026, 1, position) -- wall
				end
			end
		end
	end
	return Tile(Position(x, y, z)) ~= nil
end

local function describe(item)
	local result = {id = item:getId(), client = item:getType():getClientId(), name = item:getName(), count = item:getCount()}
	if item:isContainer() then
		result.items = {}
		for _, inner in ipairs(item:getItems()) do
			table.insert(result.items, describe(inner))
		end
	end
	return result
end

function E2E.player(name)
	local player = Player(name)
	if not player then
		return nil
	end
	local position = player:getPosition()
	local state = {id = player:getId(), position = {x = position.x, y = position.y, z = position.z},
		health = player:getHealth(), mana = player:getMana(), level = player:getLevel(), money = player:getMoney(),
		direction = player:getDirection(), capacity = player:getFreeCapacity(), balance = player:getBankBalance(),
		inventory = {}}
	for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
		local item = player:getSlotItem(slot)
		if item then
			state.inventory[("s%d"):format(slot)] = describe(item)
		end
	end
	return state
end

function E2E.ground(x, y, z)
	local result = {}
	local tile = Tile(Position(x, y, z))
	for _, item in ipairs(tile and tile:getItems() or {}) do
		result[#result + 1] = describe(item)
	end
	return result
end

local modal = CreatureEvent("E2EModal")
function modal.onModalWindow(player, window, button, choice)
	E2E.answer = {window, button, choice}
	return true
end
modal:register()

-- Tests set E2E.hooks.<event> to a function that runs inside the event.
E2E.hooks = {}
local health = CreatureEvent("E2EHealth")
function health.onHealthChange(creature, attacker, ...)
	if E2E.hooks.onHealthChange then
		E2E.hooks.onHealthChange(creature, attacker, ...)
	end
	return ...
end
health:register()

-- the death goes ahead unless the hook returns false
local prepareDeath = CreatureEvent("E2EPrepareDeath")
function prepareDeath.onPrepareDeath(creature, killer)
	if E2E.hooks.onPrepareDeath then
		return E2E.hooks.onPrepareDeath(creature, killer) ~= false
	end
	return true
end
prepareDeath:register()

local textEdit = CreatureEvent("E2ETextEdit")
function textEdit.onTextEdit(player, item, text, windowTextId)
	if E2E.hooks.onTextEdit then
		E2E.hooks.onTextEdit(player, item, text, windowTextId)
	end
	return true
end
textEdit:register()

for _, name in ipairs({"onJoin", "onLeave", "onDisband", "onInvite", "onRevokeInvitation", "onPassLeadership"}) do
	local event = Event()
	event[name] = function(...)
		if E2E.hooks[name] then
			return E2E.hooks[name](...)
		end
		return true
	end
	event:register()
end

local nextRequest = 1
local function poll()
	addEvent(poll, 50)
	local path = string.format("%s/%d", CTL, nextRequest)
	local file = io.open(path .. ".lua", "r")
	if not file then
		return
	end
	local source = file:read("*a")
	file:close()
	nextRequest = nextRequest + 1

	local ok, result
	local chunk, err = load(source, "=test")
	if chunk then
		ok, result = xpcall(chunk, function(message) return debug.traceback(tostring(message), 2) end)
	else
		ok, result = false, err
	end
	local output = io.open(path .. ".tmp", "w")
	output:write(encode({ok = ok, result = result}))
	output:close()
	os.rename(path .. ".tmp", path .. ".json")
end

local startup = GlobalEvent("E2EStartup")
function startup.onStartup()
	addEvent(poll, 50)
	print("E2E control active")
	return true
end
startup:register()
