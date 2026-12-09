"""Using a tool or a weapon on something in the world."""
import pytest


def use_on(client, someone, tool, target, position, also=None):
    """Puts `tool` in a backpack and `target` (a server id) on the tile, and uses one on the other with a hotkey."""
    x, y, z = position
    someone.give("backpack", slot=3)
    tool = someone.lua("local t = ItemType('%s') assert(player:getSlotItem(CONST_SLOT_BACKPACK):addItem(t:getId(), 1)) "
                       "return t:getClientId()" % tool)
    if also:
        someone.lua("assert(player:getSlotItem(CONST_SLOT_BACKPACK):addItem(%d, 1))" % also)
    target = someone.server.lua("assert(Game.createItem(%d, 1, Position(%d, %d, %d))) return ItemType(%d):getClientId()"
                                % (target, x, y, z, target))
    client.wait("return T.state().inventory.s3")
    thing = "g_map.getTile({x = %d, y = %d, z = %d}):getTopUseThing()" % (x, y, z)
    client.wait("local t = %s return t and t:getId() == %d" % (thing, target))
    client.lua("g_game.useInventoryItemWith(%d, %s)" % (tool, thing))


def there(x, y, z, item):
    return "return Tile(Position(%d, %d, %d)):getItemById(%d) ~= nil" % (x, y, z, item)


@pytest.mark.parametrize("tool, target, result", [
    ("machete", 2782, 2781),  # jungle grass
    ("scythe", 2739, 2737),  # wheat
    ("shovel", 7932, 7933),  # large hole
])
def test_tool_transforms(player, server, arena, tool, target, result):
    client, someone = player
    x, y, z = arena
    use_on(client, someone, tool, target, (x + 1, y, z))
    server.wait(there(x + 1, y, z, result), 5)


def test_pick(player, server, arena):
    client, someone = player
    x, y, z = arena
    use_on(client, someone, "pick", 11227, (x + 1, y, z))  # a shiny stone, always worth something
    server.wait("return not Tile(Position(%d, %d, %d)):getItemById(11227)" % (x + 1, y, z), 5)


def test_kitchen_knife(player, server, arena):
    client, someone = player
    x, y, z = arena
    use_on(client, someone, "kitchen knife", 2674, (x + 1, y, z), also=6278)  # red apple, and a cake to decorate
    server.wait("return Player('%s'):getItemCount(6279) == 1" % someone.name, 5)


def test_rope(player, server, arena):
    client, someone = player
    x, y, z = arena
    server.lua("local p = Position(%d, %d, %d) Game.createTile(p, true) Game.createItem(4526, 1, p)" % (x + 1, y + 1, z - 1))
    use_on(client, someone, "rope", 384, (x + 1, y, z))
    server.wait("return Player('%s'):getPosition() == Position(%d, %d, %d)" % (someone.name, x + 1, y + 1, z - 1), 5)


@pytest.mark.parametrize("tool", ["sword", "crowbar"])
def test_destroy(player, server, arena, tool):
    client, someone = player
    x, y, z = arena
    server.lua("E2E.random = math.random math.random = function() return 1 end")  # it takes a one in seven chance
    try:
        use_on(client, someone, tool, 1739, (x + 1, y, z))  # crate
        server.wait(there(x + 1, y, z, 2250), 5)
    finally:
        server.lua("math.random = E2E.random")
