"""Depot, doors, writable items, houses, market, quest log, dialogs."""
from harness.server import quote


def use_tile(client, x, y, z, client_id):
    client.wait("for _, item in ipairs(g_map.getTile({x=%d,y=%d,z=%d}):getItems()) do if item:getId() == %d then "
                "g_game.use(item) return true end end" % (x, y, z, client_id))


def test_depot(player, server, arena):
    client, someone = player
    x, y, z = arena
    someone.lua("player:getDepotChest(1, true):addItem(ItemType('gold coin'):getId(), 42)")
    locker = server.lua("return assert(Game.createItem(2589, 1, Position(%d, %d, %d))):getType():getClientId()" % (x + 1, y, z))
    use_tile(client, x + 1, y, z, locker)
    client.wait("local c = T.state().containers.c0 return c and #c.items > 0")


def test_door(player, server, arena):
    client, _ = player
    x, y, z = arena
    door = server.lua("return assert(Game.createItem(1210, 1, Position(%d, %d, %d))):getType():getClientId()" % (x + 1, y, z))
    use_tile(client, x + 1, y, z, door)
    opened = server.wait("for _, i in ipairs(E2E.ground(%d, %d, %d)) do if i.id ~= 1210 then return i end end" % (x + 1, y, z))
    client.wait("return T.tile(%d, %d, %d).items[2].id == %d" % (x + 1, y, z, opened["client"]))
    client.screen.key("Right")  # and now there is a way through
    client.wait("return g_game.getLocalPlayer():getPosition().x == %d" % (x + 1))


def test_write_on_paper(player, server, arena):
    client, someone = player
    x, y, z = arena
    paper = server.lua("return assert(Game.createItem(1949, 1, Position(%d, %d, %d))):getType():getClientId()" % (x + 1, y, z))
    use_tile(client, x + 1, y, z, paper)
    client.fill("textWindow/text", "gone fishing")
    client.click("textWindow/okButton")
    server.wait("return Tile(Position(%d, %d, %d)):getItemById(1949):getAttribute('text') == 'gone fishing'" % (x + 1, y, z))


def test_buy_house(player, server):
    client, someone = player
    someone.lua("player:setBankBalance(100000000)")
    house = server.lua("""for _, house in ipairs(Game.getHouses()) do
        if house:getOwnerGuid() == 0 and house:getDoorCount() > 0 then
            local door, exit = house:getDoors()[1]:getPosition(), house:getExitPosition()
            for direction, step in pairs({[0] = {0, 1}, [1] = {-1, 0}, [2] = {0, -1}, [3] = {1, 0}}) do
                local from = Position(door.x + step[1], door.y + step[2], door.z)
                if from == exit then
                    return {id = house:getId(), x = exit.x, y = exit.y, z = exit.z, direction = direction}
                end
            end
        end
    end""")
    someone.lua("player:teleportTo(Position(%(x)d, %(y)d, %(z)d)) player:setDirection(%(direction)d)" % house)
    client.wait("return g_game.getLocalPlayer():getPosition().x == %d" % house["x"])
    client.say("!buyhouse")
    server.wait("return House(%d):getOwnerName() == %s" % (house["id"], quote(someone.name)))
    server.lua("House(%d):setOwnerGuid(0)" % house["id"])


def test_market(player, server):
    client, someone = player
    someone.lua("player:setBankBalance(1000000) player:getDepotChest(1, true):addItem(ItemType('sword'):getId(), 1)")
    mark = client.mark()
    someone.lua("player:sendEnterMarket()")
    client.event("onMarketEnter", since=mark)
    sword = server.lua("return ItemType('sword'):getClientId()")
    client.lua("g_game.createMarketOffer(0, %d, 0, 1, 77, 0)" % sword)  # offer to buy one for 77 gold
    server.wait("local r = db.storeQuery('SELECT price FROM market_offers WHERE price = 77') "
                "if r then result.free(r) return true end")
    mark = client.mark()
    client.lua("g_game.browseMarket(3, %d, 0)" % sword)
    client.event("onMarketBrowse", since=mark)
    client.lua("g_game.leaveMarket()")


def test_quest_log(player):
    client, _ = player
    mark = client.mark()
    client.lua("g_game.requestQuestLog()")
    client.event("onQuestLog", since=mark)


def test_modal_window(player, server):
    client, someone = player
    someone.lua("""
        player:registerEvent("E2EModal")
        local window = ModalWindow(77, "Question", "Tea or coffee?")
        window:addButton(1, "Choose") window:addButton(2, "Leave") window:setDefaultEnterButton(1) window:setDefaultEscapeButton(2)
        window:addChoice(5, "Tea") window:addChoice(6, "Coffee") window:sendToPlayer(player)""")
    client.event("onModalDialog", lambda number, *rest: number == 77)
    client.click_text("Coffee")
    client.click_text("Choose")
    assert [int(value) for value in server.wait("return E2E.answer")] == [77, 1, 6]


def test_sell_house_and_leave(two_players, server):
    (one, first), (two, second) = two_players
    house = server.lua("for _, house in ipairs(Game.getHouses()) do "
                       "if house:getOwnerGuid() == 0 then return house:getId() end end")
    server.lua("House(%d):setOwnerGuid(Player(%s):getGuid())" % (house, quote(first.name)))
    for someone in (first, second):
        someone.give("backpack", slot=3)
    shield = second.give("wooden shield", slot=5)
    two.wait("return T.state().inventory.s5")
    marks = one.mark(), two.mark()
    assert server.lua("return House(%d):startTrade(Player(%s), Player(%s))"
                      % (house, quote(first.name), quote(second.name))) == 0
    two.message("wants to trade with you", marks[1])
    two.lua("g_game.requestTrade(g_game.getLocalPlayer():getInventoryItem(5), g_map.getCreatureById(%d))"
            % first.state["id"])
    one.event("onCounterTrade", since=marks[0])
    two.event("onCounterTrade", since=marks[1])
    one.lua("g_game.acceptTrade()")
    two.lua("g_game.acceptTrade()")
    one.event("onCloseTrade", since=marks[0])
    assert server.lua("return House(%d):getOwnerName()" % house) == second.name, (one.events[marks[0]:], two.events[marks[1]:])
    assert shield in [item["client"] for item in first.state["inventory"].values()]

    # the seller leaves; nothing may point at them afterwards
    one.logout()
    server.wait("return not Player(%s)" % quote(first.name))
    server.lua("E2E.gone = os.mtime() + 2000")
    server.wait("return os.mtime() > E2E.gone")
    if server.lua("return Game.getCensus ~= nil"):
        assert server.lua("return Game.getCensus().danglingParents") == 0
    server.lua("House(%d):setOwnerGuid(0)" % house)
