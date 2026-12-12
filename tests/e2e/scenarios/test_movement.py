"""Walking, and the client and server agreeing on where everyone is."""
import pytest


def at(x, y, z):
    return {"x": x, "y": y, "z": z}


def arrive(client, someone, x, y, z):
    client.wait("local p = g_game.getLocalPlayer():getPosition() return p.x == %d and p.y == %d and p.z == %d" % (x, y, z))
    client.server_wait_position(someone, at(x, y, z))


@pytest.mark.parametrize("key,dx,dy", [("Up", 0, -1), ("Right", 1, 0), ("Down", 0, 1), ("Left", -1, 0)])
def test_arrow_keys(player, arena, key, dx, dy):
    client, someone = player
    x, y, z = arena
    client.screen.key(key)
    arrive(client, someone, x + dx, y + dy, z)


def test_click_to_walk(player, arena):
    client, someone = player
    x, y, z = arena
    client.click_tile(x + 4, y + 3, z)
    arrive(client, someone, x + 4, y + 3, z)


def test_wall_blocks(player, arena):
    client, someone = player
    x, y, z = arena
    someone.lua("player:teleportTo(Position(%d, %d, %d))" % (x + 7, y, z))
    arrive(client, someone, x + 7, y, z)
    for _ in range(3):
        client.screen.key("Right")
    client.screen.key("Left")  # proves the earlier steps were answered
    arrive(client, someone, x + 6, y, z)


def test_ladder_changes_floor(player, server, arena):
    client, someone = player
    x, y, z = arena
    assert server.call("E2E.arena", x, y, z - 1)
    server.lua("assert(Game.createItem(1386, 1, Position(%d, %d, %d)))" % (x + 1, y, z))  # ladder
    thing = "g_map.getTile({x = %d, y = %d, z = %d})" % (x + 1, y, z)
    client.wait("return %s:getTopUseThing():getId() ~= %s:getGround():getId()" % (thing, thing))
    client.lua("g_game.use(%s:getTopUseThing())" % thing)
    client.server_wait(someone, "player:getPosition().z == %d" % (z - 1))
    client.wait("return g_game.getLocalPlayer():getPosition().z == %d" % (z - 1))
    assert client.state["position"] == someone.state["position"]


def test_players_see_each_other_walk(two_players, arena):
    (one, first), (two, second) = two_players
    x, y, z = arena
    one.screen.key("Left")
    arrive(one, first, x - 1, y, z)
    two.wait("local t = T.tile(%d, %d, %d) return #t.creatures == 1 and t.creatures[1].name == '%s'"
             % (x - 1, y, z, first.name))
