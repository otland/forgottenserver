"""Moving items with the mouse: ground, inventory, containers, stacks."""


def client_ground(x, y, z, client_id, count=None):
    test = "item.id == %d" % client_id + ("" if count is None else " and item.count == %d" % count)
    return "for _, item in ipairs(T.tile(%d, %d, %d).items) do if %s then return true end end" % (x, y, z, test)


def test_pick_up_and_drop(player, server, arena):
    client, someone = player
    x, y, z = arena
    sword = server.item("sword", 1, x + 1, y, z)
    client.wait(client_ground(x + 1, y, z, sword))
    client.screen.drag(client.tile_point(x + 1, y, z), client.slot_point(6))
    client.wait("local i = T.state().inventory.s6 return i and i.id == %d" % sword)
    assert someone.state["inventory"]["s6"]["client"] == sword
    client.screen.drag(client.slot_point(6), client.tile_point(x - 1, y, z))
    client.wait(client_ground(x - 1, y, z, sword))
    assert "s6" not in someone.state["inventory"] and "s6" not in client.state["inventory"]


def test_split_and_merge_stack(player, server, arena):
    client, someone = player
    x, y, z = arena
    gold = server.item("gold coin", 50, x + 1, y, z)
    client.wait(client_ground(x + 1, y, z, gold, 50))
    # Shift moves one coin without asking, Control moves the stack
    client.screen.drag(client.tile_point(x + 1, y, z), client.tile_point(x - 1, y, z), hold=["Shift_L"])
    client.wait(client_ground(x - 1, y, z, gold, 1))
    client.wait(client_ground(x + 1, y, z, gold, 49))
    client.screen.drag(client.tile_point(x + 1, y, z), client.tile_point(x - 1, y, z), hold=["Control_L"])
    client.wait(client_ground(x - 1, y, z, gold, 50))
    assert [item["count"] for item in server.ground(x - 1, y, z)] == [50]
    assert server.ground(x + 1, y, z) == []


def test_container(player, server, arena):
    client, someone = player
    x, y, z = arena
    someone.give("backpack", slot=3)
    gold = server.item("gold coin", 7, x + 1, y, z)
    client.wait("return T.state().inventory.s3")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("return T.state().containers.c0")
    client.wait(client_ground(x + 1, y, z, gold, 7))
    client.screen.drag(client.tile_point(x + 1, y, z), client.point("container0/item3"), hold=["Control_L"])
    client.wait("local i = T.state().containers.c0.items[1] return i and i.id == %d and i.count == 7" % gold)
    assert [(i["client"], i["count"]) for i in someone.state["inventory"]["s3"]["items"]] == [(gold, 7)]


def test_nested_container(player):
    client, someone = player
    someone.give("backpack", slot=3)
    someone.lua("local bag = player:getSlotItem(CONST_SLOT_BACKPACK):addItem(ItemType('bag'):getId(), 1) "
                "bag:addItem(ItemType('meat'):getId(), 3)")
    client.wait("return T.state().inventory.s3")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("return T.state().containers.c0 and #T.state().containers.c0.items == 1")
    client.lua("local c = g_game.getContainers()[0] g_game.open(c:getItem(0), c)")
    client.wait("local c = T.state().containers.c0 return c and c.name:lower() == 'bag' and c.items[1].count == 3")
    client.lua("g_game.openParent(g_game.getContainers()[0])")
    client.wait("local c = T.state().containers.c0 return c and c.name:lower() == 'backpack'")


def test_full_capacity_is_refused(player, server, arena):
    client, someone = player
    x, y, z = arena
    someone.lua("player:setCapacity(0)")
    sword = server.item("sword", 1, x + 1, y, z)
    client.wait(client_ground(x + 1, y, z, sword))
    mark = client.mark()
    client.screen.drag(client.tile_point(x + 1, y, z), client.slot_point(6))
    client.message("too heavy", mark)
    assert someone.state["inventory"] == {} and len(server.ground(x + 1, y, z)) == 1


def test_look(player, server, arena):
    client, _ = player
    x, y, z = arena
    sword = server.item("sword", 1, x + 1, y, z)
    client.wait(client_ground(x + 1, y, z, sword))
    mark = client.mark()
    client.click_tile(x + 1, y, z, hold=["Shift_L"])
    assert "You see a sword" in client.message("You see", mark)


def test_items_survive_relogin(player):
    client, someone = player
    someone.give("backpack", slot=3)
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(ItemType('meat'):getId(), 5)")
    before = someone.state["inventory"]
    client.logout()
    someone.server.wait("return not Player('%s')" % someone.name)
    client.login(someone)
    assert someone.state["inventory"] == before
    client.wait("return T.state().inventory.s3")
