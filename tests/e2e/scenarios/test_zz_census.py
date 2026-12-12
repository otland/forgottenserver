"""Last, with nobody online: everything the other tests left alive must still belong to the world."""
import time

import pytest


def test_nothing_leaked(server, pool):
    if not server.lua("return Game.getCensus ~= nil"):
        pytest.skip("not a tree made by tests/load/prepare.sh")
    for client in pool:
        if client.process.poll() is None:
            client.logout()
    server.wait("return Game.getPlayerCount() == 0", 30)
    for _ in range(30):  # removed creatures go a moment later, and Lua lets go when it collects garbage
        census = server.lua("collectgarbage() collectgarbage() return Game.getCensus()")
        if census["unreachableItems"] == census["unreachableCreatures"] == census.get("danglingParents", 0) == 0:
            return
        time.sleep(1)
    pytest.fail("unreachable objects: %s" % census)
