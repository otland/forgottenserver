"""Quick loot: containers assigned to loot categories, looting corpses into them, the loot list and the fallback."""

SWORDS, GOLD, UNASSIGNED = 20, 30, 31

# Records the loot containers the server sends (0xC0) in the client.
WATCH = """
T.lootContainers = nil
connect(g_game, {onQuickLootContainers = function(fallback, list)
  local containers = {}
  for _, entry in ipairs(list) do containers[tostring(entry[1])] = entry[2] end
  T.lootContainers = {fallback = fallback, containers = containers}
end})
"""


def set_filter(client, accepted, client_ids):
    """Sets the loot list in the client's quick loot window, which sends it again whenever the server sends the loot
    containers."""
    client.lua("local QuickLoot = modules.game_quickloot.QuickLoot QuickLoot.data.filter = %d QuickLoot.data.loots[%d] = {%s} "
               "g_game.requestQuickLootBlackWhiteList(%d, %d, QuickLoot.data.loots[%d])"
               % ((2, 2, ", ".join(map(str, client_ids)), 1, len(client_ids), 2) if accepted
                  else (1, 1, ", ".join(map(str, client_ids)), 0, len(client_ids), 1)))


def carry_bags(client, someone):
    """A backpack holding a bag; the client has both open, and loots everything. Returns the client ids of the backpack
    and the bag."""
    set_filter(client, False, [])
    backpack = someone.give("backpack", slot=3)
    bag = someone.lua("local bag = player:getSlotItem(CONST_SLOT_BACKPACK):addItem(ItemType('bag'):getId(), 1) "
                      "return ItemType(bag:getId()):getClientId()")
    client.lua(WATCH)
    client.wait("return T.state().inventory.s3")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("return T.state().containers.c0 and #T.state().containers.c0.items == 1")
    return backpack, bag


def assign(client, category, item):
    """Assigns a category to the backpack in slot 3 (item 'backpack') or the bag in it ('bag')."""
    where = ("g_game.getLocalPlayer():getInventoryItem(3)" if item == "backpack"
             else "g_game.getContainers()[0]:getItem(0)")
    client.lua("local item = %s g_game.openContainerQuickLoot(0, %d, item:getPosition(), item:getId(), "
               "item:getStackPos())" % (where, category))


def server_containers(someone):
    return someone.lua("local list = {} for category, container in pairs(QuickLoot.getContainers(player)) do "
                       "list[tostring(category)] = container:getName() end return list")


def corpse(someone, position, items, owner="player:getId()"):
    """A dead rat holding the items, owned by the player unless another owner is given. Returns its client id."""
    adds = " ".join("assert(c:addItem(ItemType(%r):getId(), %d))" % (name, count) for name, count in items)
    return someone.lua("local c = assert(Game.createItem(ItemType('dead rat'):getId(), 1, Position(%d, %d, %d))) "
                       "c:setAttribute(ITEM_ATTRIBUTE_CORPSEOWNER, %s) %s return ItemType(c:getId()):getClientId()"
                       % (*position, owner, adds))


def quick_loot(client, position, client_id):
    client.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                "return true end end" % (*position, client_id))
    client.lua("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
               "g_game.sendQuickLoot(1, i) end end" % (*position, client_id))


def contents(someone, where):
    container = ("player:getSlotItem(CONST_SLOT_BACKPACK)" if where == "backpack"
                 else "(function() for _, i in ipairs(player:getSlotItem(CONST_SLOT_BACKPACK):getItems()) do "
                      "if i:getName() == 'bag' then return i end end end)()")
    return someone.lua("local names = {} for _, i in ipairs(%s:getItems()) do names[#names + 1] = i:getName() .. "
                       "' x' .. i:getCount() end table.sort(names) return names" % container)


def test_assign_and_loot(player, arena):
    client, someone = player
    x, y, z = arena
    backpack, bag = carry_bags(client, someone)

    assign(client, SWORDS, "bag")
    client.wait("return T.lootContainers and T.lootContainers.containers['%d'] == %d" % (SWORDS, bag))
    assign(client, UNASSIGNED, "backpack")
    client.wait("return T.lootContainers.containers['%d'] == %d" % (UNASSIGNED, backpack))
    assert server_containers(someone) == {str(SWORDS): "bag", str(UNASSIGNED): "backpack"}

    mark = client.mark()
    rat = corpse(someone, (x + 1, y, z), [("sword", 1), ("ham", 2), ("gold coin", 30)])
    quick_loot(client, (x + 1, y, z), rat)
    client.message("You looted 3 items.", mark)
    assert contents(someone, "bag") == ["sword x1"]
    # gold has no container of its own here, so it goes with the unassigned loot
    assert contents(someone, "backpack") == ["bag x1", "gold coin x30", "ham x2"]

    # moving the sword container to the other category
    assign(client, SWORDS, "backpack")
    client.wait("return T.lootContainers.containers['%d'] == %d" % (SWORDS, backpack))
    assert server_containers(someone) == {str(SWORDS): "backpack", str(UNASSIGNED): "backpack"}

    client.lua("g_game.openContainerQuickLoot(1, %d, {x = 0, y = 0, z = 0}, 0, 0, false)" % UNASSIGNED)
    client.wait("return T.lootContainers.containers['%d'] == nil" % UNASSIGNED)
    assert server_containers(someone) == {str(SWORDS): "backpack"}


def test_kept_after_logout(player):
    client, someone = player
    backpack, bag = carry_bags(client, someone)
    assign(client, GOLD, "bag")
    client.wait("return T.lootContainers and T.lootContainers.containers['%d'] == %d" % (GOLD, bag))
    client.lua("g_game.openContainerQuickLoot(3, 0, {x = 0, y = 0, z = 0}, 0, 0, true)")
    client.wait("return T.lootContainers.fallback == true")

    client.logout()
    someone.server.wait("return not Player('%s')" % someone.name)
    client.lua(WATCH)
    client.login(someone)
    client.wait("return T.lootContainers and T.lootContainers.fallback == true and "
                "T.lootContainers.containers['%d'] == %d" % (GOLD, bag))


def test_fallback_and_skipped_loot(player, arena):
    client, someone = player
    x, y, z = arena
    carry_bags(client, someone)
    ham = someone.lua("return ItemType('ham'):getClientId()")

    # nothing assigned and no fallback: nothing can be looted
    mark = client.mark()
    rat = corpse(someone, (x + 1, y, z), [("sword", 1), ("ham", 1)])
    quick_loot(client, (x + 1, y, z), rat)
    client.message("You looted none of the 2 items.", mark)

    client.lua("g_game.openContainerQuickLoot(3, 0, {x = 0, y = 0, z = 0}, 0, 0, true)")
    client.wait("return T.lootContainers and T.lootContainers.fallback == true")
    set_filter(client, False, [ham])
    someone.server.wait("local f = QuickLoot.filters[Player(%r):getGuid()] return f and f.items[%d]"
                        % (someone.name, ham))

    mark = client.mark()
    quick_loot(client, (x + 1, y, z), rat)
    client.message("You looted 1 item.", mark)
    assert contents(someone, "backpack") == ["bag x1", "sword x1"]

    # only the accepted loot
    set_filter(client, True, [ham])
    someone.server.wait("local f = QuickLoot.filters[Player(%r):getGuid()] return f and f.type == 1"
                        % someone.name)
    mark = client.mark()
    rat = corpse(someone, (x, y + 1, z), [("sword", 1), ("ham", 1)])
    quick_loot(client, (x, y + 1, z), rat)
    client.message("You looted 1 item.", mark)
    assert contents(someone, "backpack") == ["bag x1", "ham x1", "sword x1"]


def test_single_item_from_open_corpse(player, arena):
    client, someone = player
    x, y, z = arena
    carry_bags(client, someone)
    client.lua("g_game.openContainerQuickLoot(3, 0, {x = 0, y = 0, z = 0}, 0, 0, true)")
    client.wait("return T.lootContainers and T.lootContainers.fallback == true")

    rat = corpse(someone, (x + 1, y, z), [("sword", 1), ("ham", 1)])
    client.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                "return true end end" % (x + 1, y, z, rat))
    client.lua("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
               "g_game.open(i) end end" % (x + 1, y, z, rat))
    client.wait("return T.state().containers.c1 and #T.state().containers.c1.items == 2")
    mark = client.mark()
    # the corpse lists the ham first: items added last are on top
    client.lua("g_game.sendQuickLoot(1, g_game.getContainers()[1]:getItem(0))")
    client.message("You looted 1 item.", mark)
    assert contents(someone, "backpack") == ["bag x1", "ham x1"]
    client.wait("return #T.state().containers.c1.items == 1")


def test_corpse_of_someone_else(player, arena):
    client, someone = player
    x, y, z = arena
    carry_bags(client, someone)
    client.lua("g_game.openContainerQuickLoot(3, 0, {x = 0, y = 0, z = 0}, 0, 0, true)")
    client.wait("return T.lootContainers and T.lootContainers.fallback == true")
    mark = client.mark()
    rat = corpse(someone, (x + 1, y, z), [("sword", 1)], owner="0x10000001")
    quick_loot(client, (x + 1, y, z), rat)
    client.message("You are not the owner.", mark)
    assert contents(someone, "backpack") == ["bag x1"]


def test_too_far(player, arena):
    client, someone = player
    x, y, z = arena
    carry_bags(client, someone)
    client.lua("g_game.openContainerQuickLoot(3, 0, {x = 0, y = 0, z = 0}, 0, 0, true)")
    client.wait("return T.lootContainers and T.lootContainers.fallback == true")
    mark = client.mark()
    rat = corpse(someone, (x + 3, y, z), [("sword", 1)])
    quick_loot(client, (x + 3, y, z), rat)
    client.message("You are too far away.", mark)
    assert contents(someone, "backpack") == ["bag x1"]


def test_only_carried_containers(player, server, arena):
    """A container on the ground can not be assigned."""
    client, someone = player
    x, y, z = arena
    carry_bags(client, someone)
    chest = server.item("bag", 1, x + 1, y, z)
    client.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                "return true end end" % (x + 1, y, z, chest))
    mark = client.mark()
    client.lua("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
               "g_game.openContainerQuickLoot(0, %d, i:getPosition(), i:getId(), i:getStackPos()) end end"
               % (x + 1, y, z, chest, SWORDS))
    client.message("You can only select containers you carry in your inventory.", mark)
    assert server_containers(someone) == {}
