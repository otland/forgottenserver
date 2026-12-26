"""Last: everything the other tests left alive must still belong to the world, with someone online and without."""
import time

import pytest


def unreachable(server, *kinds):
    """Waits for the census to find nothing of these kinds out of reach, or returns the last census."""
    for _ in range(30):  # removed creatures go a moment later, and Lua lets go when it collects garbage
        census = server.lua("collectgarbage() collectgarbage() return Game.getCensus()")
        if all(census.get(kind, 0) == 0 for kind in kinds):
            return None
        time.sleep(1)
    return census


def test_online_player_owns_everything(server, player):
    if not server.lua("return Game.getCensus ~= nil"):
        pytest.skip("not a tree made by tests/load/prepare.sh")
    client, someone = player
    # saving gives the player a reward chest, which only the player holds
    someone.lua("assert(player:save())")
    census = unreachable(server, "unreachableItems", "danglingParents")
    assert census is None, "unreachable objects: %s" % census


def test_nothing_leaked(server, pool):
    if not server.lua("return Game.getCensus ~= nil"):
        pytest.skip("not a tree made by tests/load/prepare.sh")
    for client in pool:
        if client.process.poll() is None:
            client.logout()
    server.wait("return Game.getPlayerCount() == 0", 30)
    census = unreachable(server, "unreachableItems", "unreachableCreatures", "danglingParents")
    assert census is None, "unreachable objects: %s" % census
