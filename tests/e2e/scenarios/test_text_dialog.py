"""Text windows opened by Player:showTextDialog: with an item that already lies somewhere and with a new one; an
editable one saves what the player writes, a read-only one ignores edits that a modified client sends anyway."""
from harness.server import quote


def send_edit(client, window_id, text):
    """The client's edit of a text window, sent even if the window doesn't allow it."""
    client.lua("local m = OutputMessage.create() m:addU8(0x89) m:addU32(%d) m:addString(%r) "
               "g_game.getProtocolGame():send(m)" % (window_id, text))


def book(server, position, text):
    server.lua("Game.createItem(1955, 1, Position(%d, %d, %d)):setAttribute(ITEM_ATTRIBUTE_TEXT, %r)"
               % (*position, text))


def text_at(server, position):
    return server.lua("return Tile(Position(%d, %d, %d)):getItemById(1955):getAttribute(ITEM_ATTRIBUTE_TEXT)"
                      % position)


def show(someone, position, can_write):
    return someone.lua("local b = Tile(Position(%d, %d, %d)):getItemById(1955) "
                       "return player:showTextDialog(b, b:getAttribute(ITEM_ATTRIBUTE_TEXT), %s, 100)"
                       % (*position, "true" if can_write else "false"))


def written(client, someone, position, text):
    """Edits a book in an editable window and waits until the server saved it. Edits are handled in order, so any
    sent before have been handled too."""
    send_edit(client, show(someone, position, True), text)
    someone.server.wait("return Tile(Position(%d, %d, %d)):getItemById(1955):getAttribute(ITEM_ATTRIBUTE_TEXT) == %r"
                        % (*position, text))


def test_read_only_book(player, server, arena):
    client, someone = player
    x, y, z = arena
    shown, other = (x + 1, y, z), (x - 1, y, z)
    book(server, shown, "Text of the book")
    book(server, other, "Another book")

    send_edit(client, show(someone, shown, False), "edited")
    written(client, someone, other, "written")
    assert text_at(server, shown) == "Text of the book"

    # an empty edit would clear the text
    send_edit(client, show(someone, shown, False), "")
    written(client, someone, other, "written again")
    assert text_at(server, shown) == "Text of the book"


def test_read_only_text_window(player, server, arena):
    client, someone = player
    x, y, z = arena
    other = (x - 1, y, z)
    book(server, other, "Another book")

    window_id = someone.lua(
        "E2E_edited = nil local window = TextWindow({itemId = 1955, text = 'Read only', canWrite = false, length = 100}) "
        "window:setCallback(function(player, item, text) E2E_edited = text return true end) "
        "return window:sendToPlayer(player)")
    send_edit(client, window_id, "sneaky")
    written(client, someone, other, "written")
    assert server.lua("return E2E_edited") is None

    # an editable one still gets the text
    window_id = someone.lua(
        "local window = TextWindow({itemId = 1955, text = 'Write here', canWrite = true, length = 100}) "
        "window:setCallback(function(player, item, text) E2E_edited = text return true end) "
        "return window:sendToPlayer(player)")
    send_edit(client, window_id, "hello")
    server.wait("return E2E_edited == 'hello'")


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