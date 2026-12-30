"""Containers that were open at logout."""
import time


def open_bag_and_leave(client, someone):
    someone.give("backpack", slot=3)
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(ItemType('bag'):getId(), 1)")
    client.wait("return T.state().inventory.s3")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("return T.state().containers.c0 and #T.state().containers.c0.items == 1")
    client.lua("local c = g_game.getContainers()[0] g_game.open(c:getItem(0), nil)")
    client.wait("return T.state().containers.c1")
    client.logout()
    someone.server.wait("return not Player('%s')" % someone.name)


def test_reopened_at_login(player):
    client, someone = player
    open_bag_and_leave(client, someone)
    client.login(someone)
    client.wait("return T.state().containers.c0 and T.state().containers.c1")


def test_parent_is_gone(player):
    """The bag's row points to a backpack that does not exist any more."""
    client, someone = player
    open_bag_and_leave(client, someone)
    someone.server.lua("assert(db.query(\"DELETE FROM player_items WHERE pid = 3 AND player_id = "
                       "(SELECT id FROM players WHERE name = '%s')\"))" % someone.name)
    client.login(someone)
    time.sleep(3)  # released items are freed within a second
    assert someone.lua("local bag = player:getContainerById(1) return bag and bag:getSize()") is None
    assert someone.state["inventory"] == {}
    assert not client.state["containers"]
