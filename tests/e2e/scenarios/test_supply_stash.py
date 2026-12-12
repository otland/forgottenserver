"""The supply stash: stowing items at the depot, the stash window, withdrawing, and the limits."""

STOW_ITEM, STOW_CONTAINER, STOW_STACK, WITHDRAW = 0, 1, 2, 3

# Records the stash the server sends (0x29) in the client.
WATCH = """
T.stash = nil
connect(g_game, {onSupplyStashEnter = function(items)
  local stash = {}
  for _, entry in ipairs(items) do stash[tostring(entry[1])] = entry[2] end
  T.stash = stash
end})
"""


def at_depot(client, someone, server, arena):
    """A backpack holding 30 health potions, 20 more in a bag in it, and a sword, next to a locker that the client has
    open. Returns the client ids of the potion and the sword."""
    x, y, z = arena
    someone.give("backpack", slot=3)
    ids = someone.lua("""
        local backpack = player:getSlotItem(CONST_SLOT_BACKPACK)
        local bag = backpack:addItem(ItemType('bag'):getId(), 1)
        bag:addItem(ItemType('health potion'):getId(), 20)
        backpack:addItem(ItemType('sword'):getId(), 1)
        backpack:addItem(ItemType('health potion'):getId(), 30)
        return {ItemType('health potion'):getClientId(), ItemType('sword'):getClientId()}""")
    locker = server.lua("return ItemType(assert(Game.createItem(2589, 1, Position(%d, %d, %d))):getId()):getClientId()"
                        % (x + 1, y, z))
    client.lua(WATCH)
    client.wait("return T.state().inventory.s3")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("return T.state().containers.c0 and #T.state().containers.c0.items == 3")
    client.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                "return true end end" % (x + 1, y, z, locker))
    client.lua("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
               "g_game.use(i) end end" % (x + 1, y, z, locker))
    client.wait("return g_game.getLocalPlayer():isSupplyStashAvailable()")
    return ids


def item_in_backpack(name):
    """Client Lua that finds the backpack item of this client id."""
    return ("local item for _, i in ipairs(g_game.getContainers()[0]:getItems()) do if i:getId() == %d then item = i "
            "end end" % name)


def stow(client, client_id, action, count=0):
    client.lua(item_in_backpack(client_id) +
               " g_game.stashStowItem(item:getPosition(), item:getId(), %d, item:getStackPos(), %d)" % (count, action))


def stash(someone, name):
    return someone.lua("return SupplyStash.getCount(player, ItemType(%r):getId())" % name)


def carried(someone, name):
    return someone.lua("return player:getItemCount(ItemType(%r):getId())" % name)


def open_stash(client, server):
    stash_item = server.lua("return ItemType(31406):getClientId()")
    client.lua("for _, c in pairs(g_game.getContainers()) do for _, i in ipairs(c:getItems()) do "
               "if i:getId() == %d then g_game.use(i) end end end" % stash_item)


def test_stow_and_withdraw(player, server, arena):
    client, someone = player
    potion, sword = at_depot(client, someone, server, arena)

    mark = client.mark()
    stow(client, potion, STOW_ITEM, 10)
    client.message("Stowed 10 objects.", mark)
    assert stash(someone, "health potion") == 10 and carried(someone, "health potion") == 40

    # every potion the player carries, the ones in the bag too
    mark = client.mark()
    stow(client, potion, STOW_STACK)
    client.message("Stowed 40 objects.", mark)
    assert stash(someone, "health potion") == 50 and carried(someone, "health potion") == 0
    # kept with the player, and saved with it into player_stash as Canary keeps it
    assert someone.lua("""
        assert(player:save())
        local r = db.storeQuery(('SELECT `item_count` FROM `player_stash` WHERE `player_id` = %d AND `item_id` = %d')
            :format(player:getGuid(), ItemType('health potion'):getId()))
        local n = result.getNumber(r, 'item_count') result.free(r) return n""") == 50

    mark = client.mark()
    stow(client, sword, STOW_ITEM, 1)
    client.message("Stowed 1 object.", mark)

    # the stash item in the locker opens the stash window
    client.wait("return T.state().containers.c1")
    open_stash(client, server)
    client.wait("return T.stash and T.stash['%d'] == 50 and T.stash['%d'] == 1" % (potion, sword))

    client.lua("g_game.stashWithdraw(%d, 25, 1)" % potion)
    client.wait("return T.stash['%d'] == 25" % potion)
    assert stash(someone, "health potion") == 25 and carried(someone, "health potion") == 25
    client.lua("g_game.stashWithdraw(%d, 5, 1)" % sword)
    client.wait("return T.stash['%d'] == nil" % sword)
    assert stash(someone, "sword") == 0 and carried(someone, "sword") == 1


def test_stow_container(player, server, arena):
    client, someone = player
    at_depot(client, someone, server, arena)
    bag = someone.lua("return ItemType('bag'):getClientId()")
    mark = client.mark()
    stow(client, bag, STOW_CONTAINER)
    client.message("Stowed 20 objects.", mark)
    assert stash(someone, "health potion") == 20 and carried(someone, "health potion") == 30
    assert carried(someone, "bag") == 1


def test_kept_after_logout(player, server, arena):
    client, someone = player
    potion, _ = at_depot(client, someone, server, arena)
    mark = client.mark()
    stow(client, potion, STOW_STACK)
    client.message("Stowed 50 objects.", mark)
    client.logout()
    someone.server.wait("return not Player('%s')" % someone.name)
    client.login(someone)
    assert stash(someone, "health potion") == 50


def test_not_stowable(player, server, arena):
    client, someone = player
    at_depot(client, someone, server, arena)
    bag = someone.lua("return ItemType('bag'):getClientId()")
    mark = client.mark()
    stow(client, bag, STOW_ITEM, 1)
    client.message("This item cannot be stowed here.", mark)
    assert carried(someone, "bag") == 1


def test_only_at_the_depot(player, server, arena):
    client, someone = player
    potion, _ = at_depot(client, someone, server, arena)
    # closing the locker takes the stash away
    client.lua("for id, c in pairs(g_game.getContainers()) do if c:getContainerItem():getId() == %d then "
               "g_game.close(c) end end" % server.lua("return ItemType(2589):getClientId()"))
    client.wait("return not g_game.getLocalPlayer():isSupplyStashAvailable()")
    mark = client.mark()
    stow(client, potion, STOW_ITEM, 5)
    client.message("You can only use the supply stash at your depot.", mark)
    assert stash(someone, "health potion") == 0


def test_full(player, server, arena):
    client, someone = player
    potion, _ = at_depot(client, someone, server, arena)
    # no free slot left
    someone.lua("SupplyStash.slots = SupplyStash.getUsedSlots(player)")
    try:
        mark = client.mark()
        stow(client, potion, STOW_ITEM, 10)
        client.message("Your supply stash is full.", mark)
        assert stash(someone, "health potion") == 0
    finally:
        someone.lua("SupplyStash.slots = 5000")
