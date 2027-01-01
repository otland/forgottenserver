-- Remote control for the end-to-end tests (tests/e2e in forgottenserver). It is copied into the test copy of the
-- client only, and does nothing unless OTC_TESTCTL names a WebSocket on this machine.
--
-- In:  {id, lua}                  run a chunk, answer {id, ok, result}
--      {id, lua, wait = <ms>}     run it on every tick until it returns something true, answer that
-- Out: {event, args}              what the game reports, as it happens
TestCtl = {}

local socket
local TICK = 20

local function plain(value, depth)
  depth = depth or 0
  local kind = type(value)
  if kind == 'string' then
    return (value:gsub('[\128-\255]', '?')) -- game text is latin-1, JSON is not
  elseif kind == 'number' then
    return (value ~= value or value == math.huge or value == -math.huge) and tostring(value) or value
  elseif kind == 'boolean' then
    return value
  elseif kind == 'table' and depth < 8 then
    local result, length = {}, #value
    local count = 0
    for _ in pairs(value) do count = count + 1 end
    for key, entry in pairs(value) do
      result[count == length and key or tostring(key)] = plain(entry, depth + 1)
    end
    return result
  elseif kind == 'userdata' and value.getId then
    local ok, id = pcall(value.getId, value)
    return ok and id or tostring(value)
  end
  return value ~= nil and tostring(value) or nil
end

local function send(message)
  if socket then
    socket.send(json.encode(message))
  end
end

local function run(chunk)
  return xpcall(chunk, function(err) return debug.traceback(tostring(err), 2) end)
end

local function onRequest(text)
  local request = json.decode(text)
  local chunk, err = loadstring(request.lua, '=test')
  if not chunk then
    return send({id = request.id, ok = false, result = err})
  end
  if not request.wait then
    local ok, result = run(chunk)
    return send({id = request.id, ok = ok, result = plain(result)})
  end
  local deadline = g_clock.millis() + request.wait
  local function poll()
    local ok, result = run(chunk)
    if not ok then
      send({id = request.id, ok = false, result = plain(result)})
    elseif result then
      send({id = request.id, ok = true, result = plain(result)})
    elseif g_clock.millis() >= deadline then
      send({id = request.id, ok = false, timeout = true, result = 'timed out'})
    else
      scheduleEvent(poll, TICK)
    end
  end
  poll()
end

local EVENTS = {
  'onGameStart', 'onGameEnd', 'onLogin', 'onLoginError', 'onConnectionError', 'onSessionEnd', 'onDeath', 'onTalk',
  'onTextMessage', 'onOpenChannel', 'onChannelList', 'onOpenNpcTrade', 'onCloseNpcTrade', 'onPlayerGoods', 'onOwnTrade',
  'onCounterTrade', 'onCloseTrade', 'onModalDialog', 'onEditText', 'onEditList', 'onQuestLog', 'onQuestLine',
  'onAddVip', 'onVipStateChange', 'onOpenOutfitWindow', 'onMarketEnter', 'onMarketLeave', 'onMarketBrowse',
  'onSpellCooldown', 'onSpellGroupCooldown', 'onReceiveExivaOptions', 'onParseItemDetail',
  'onParseCyclopediaCharacterInspection', 'onPreyLocked', 'onPreyInactive', 'onPreyActive', 'onPreySelection',
  'onPreySelectionChangeMonster', 'onPreyListSelection', 'onPreyTimeLeft', 'onPreyRerollPrice', 'onUpdateBestiaryCharmsData',
  'onImbuementItem', 'onCloseImbuementWindow', 'onParseStoreGetCategories',
  'onParseStoreCreateProducts', 'onParseStoreCreateHome', 'onParseStoreGetCoin', 'onParseStoreGetPurchaseStatus',
  'onParseStoreError', 'onParseStoreGetHistory', 'onResourcesBalanceChange',
  'onOpenRewardWall', 'onDailyReward', 'onRewardHistory', 'onRestingAreaState', 'onDailyRewardCollectionState',
  'onServerError', 'onParseSendBosstiary', 'onParseBosstiarySlots',
  'onLootStats', 'onKillTracker', 'onPartyAnalyzer', 'onSupplyTracker',
  'forgeData', 'onOpenForge', 'forgeResultData', 'onBrowseForgeHistory', 'onCloseForgeCloseWindows',
  'onDepotSearchResults', 'onDepotSearchDetail', 'onCloseDepotSearch', 'onContainerSearchIcon',
}

-- Helpers for the chunks the tests send ------------------------------------------------------------------------------
T = {}

function T.item(item)
  return item and {id = item:getId(), count = item:getCount(), container = item:isContainer()} or nil
end

function T.state()
  local state = {online = g_game.isOnline(), dead = g_game.isDead()}
  local player = g_game.getLocalPlayer()
  if not state.online or not player then
    return state
  end
  state.id, state.name, state.position = player:getId(), player:getName(), player:getPosition()
  state.health, state.maxHealth, state.mana = player:getHealth(), player:getMaxHealth(), player:getMana()
  state.level, state.magicLevel = player:getLevel(), player:getMagicLevel()
  state.capacity, state.soul, state.direction = player:getFreeCapacity(), player:getSoul(), player:getDirection()
  state.inventory, state.containers = {}, {}
  for slot = 1, 10 do
    state.inventory['s' .. slot] = T.item(player:getInventoryItem(slot))
  end
  for id, container in pairs(g_game.getContainers()) do
    local items = {}
    for _, item in ipairs(container:getItems()) do
      items[#items + 1] = T.item(item)
    end
    state.containers['c' .. id] = {name = container:getName(), capacity = container:getCapacity(), items = items}
  end
  return state
end

function T.tile(x, y, z)
  local tile = g_map.getTile({x = x, y = y, z = z})
  if not tile then
    return nil
  end
  local result = {items = {}, creatures = {}}
  for _, thing in ipairs(tile:getThings()) do
    if thing:isCreature() then
      table.insert(result.creatures, {id = thing:getId(), name = thing:getName(), health = thing:getHealthPercent()})
    else
      table.insert(result.items, T.item(thing))
    end
  end
  return result
end

-- The visible widget with this id; a path narrows the search: 'window/button'.
function T.find(path)
  local widget = g_ui.getRootWidget()
  for id in path:gmatch('[^/]+') do
    local function search(parent)
      for _, child in ipairs(parent:getChildren()) do
        if child:isVisible() then
          if child:getId() == id then
            return child
          end
          local found = search(child)
          if found then
            return found
          end
        end
      end
    end
    widget = search(widget)
    if not widget then
      return nil
    end
  end
  return widget
end

function T.findText(text, parent)
  for _, child in ipairs((parent or g_ui.getRootWidget()):getChildren()) do
    if child:isVisible() then
      if child:getText() == text then
        return child
      end
      local found = T.findText(text, child)
      if found then
        return found
      end
    end
  end
end

-- Centre of a widget or map tile on the X display. 'covered' names what a click there would really hit.
function T.point(widget)
  if not widget then
    return nil
  end
  local rect, window = widget:getRect(), g_window.getPosition()
  local x, y = rect.x + math.floor(rect.width / 2), rect.y + math.floor(rect.height / 2)
  local hit = g_ui.getRootWidget():recursiveGetChildByPos({x = x, y = y}, false)
  local inside = hit
  while inside and inside ~= widget do
    inside = inside:getParent()
  end
  return {x = x + window.x, y = y + window.y, covered = not inside and (hit and hit:getId() or 'nothing') or nil}
end

function T.tilePoint(x, y, z)
  local map, window = modules.game_interface.getMapPanel(), g_window.getPosition()
  local rect = map:getTileRect({x = x, y = y, z = z})
  if not rect or rect.width <= 0 then
    return nil
  end
  return {x = rect.x + math.floor(rect.width / 2) + window.x, y = rect.y + math.floor(rect.height / 2) + window.y}
end

-- Every visible widget that has text or a given id, for writing tests and for failure reports.
function T.dump()
  local lines = {}
  local function walk(widget, depth)
    for _, child in ipairs(widget:getChildren()) do
      if child:isVisible() then
        local text = child:getText()
        lines[#lines + 1] = string.rep(' ', depth) .. child:getId() .. (text ~= '' and (' "' .. text:sub(1, 60) .. '"') or '')
        walk(child, depth + 1)
      end
    end
  end
  walk(g_ui.getRootWidget(), 0)
  return table.concat(lines, '\n')
end

function TestCtl.init()
  local url = os.getenv('OTC_TESTCTL')
  if not url or not url:find('^ws://127%.0%.0%.1:%d+/') then
    return
  end
  local handlers = {}
  for _, name in ipairs(EVENTS) do
    handlers[name] = function(...)
      local args = {}
      for index = 1, select('#', ...) do
        args[index] = plain((select(index, ...)))
        if args[index] == nil then
          args[index] = false
        end
      end
      send({event = name, args = args})
    end
  end
  connect(g_game, handlers)
  scheduleEvent(function()
    local opening
    opening = HTTP.webSocket(url, {
      onOpen = function()
        socket = opening
        send({event = 'ready', args = {}})
      end,
      onMessage = function(message)
        local ok, err = pcall(onRequest, message)
        if not ok then
          g_logger.error('testctl: ' .. tostring(err))
        end
      end,
      onClose = function() socket = nil; g_app.exit() end,
      onError = function(message) g_logger.error('testctl: ' .. tostring(message)) end,
    }, 3600)
  end, 500)
end

function TestCtl.terminate()
  if socket then
    socket.close()
    socket = nil
  end
end
