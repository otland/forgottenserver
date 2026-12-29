"""Player:showTextDialog with an item that already lies somewhere, and with a new one."""
from harness.server import quote


def test_item_on_the_floor_outlives_the_reader(player, server, arena):
    client, someone = player
    x, y, z = arena
    server.lua("E2E.book = Game.createItem(ItemType('book'):getId(), 1, Position(%d, %d, %d))" % (x + 2, y, z))
    assert someone.lua("return player:showTextDialog(E2E.book, 'hello')")

    client.logout()
    server.wait("return not Player(%s)" % quote(someone.name))
    server.lua("E2E.gone = os.mtime() + 2000")
    server.wait("return os.mtime() > E2E.gone")
    # the reader is freed by now; moving the book reads its parent
    assert server.lua("return E2E.book:moveTo(Position(%d, %d, %d))" % (x + 3, y, z)) is True
    assert server.lua("return E2E.book:getPosition().x") == x + 3
    # the floor holds the book, and is its parent
    assert server.lua("return E2E.book:getParent().getGround ~= nil") is True
    server.lua("E2E.book:remove() E2E.book = nil")


def test_new_item_can_be_written(player, server):
    client, someone = player
    window = someone.lua("player:registerEvent('E2ETextEdit') "
                         "return player:showTextDialog(ItemType('book'):getId(), 'hello', true, 100)")
    assert window
    server.lua("E2E.edited = nil E2E.hooks.onTextEdit = function(player, item, text) E2E.edited = text end")
    client.lua("g_game.editText(%d, 'written')" % window)
    server.wait("return E2E.edited == 'written'")
    server.lua("E2E.hooks.onTextEdit = nil")
