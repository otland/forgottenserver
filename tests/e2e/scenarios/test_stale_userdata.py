"""Scripts that keep a creature or an item after it is gone."""


def test_items(server, arena):
    x, y, z = arena
    server.lua("E2E.old = {} for i = 1, 200 do E2E.old[i] = Game.createItem(ItemType('bag'):getId(), 1, Position(%d, %d, %d)) end "
               "E2E.same = Tile(Position(%d, %d, %d)):getTopDownItem()" % (x, y, z, x, y, z))
    assert server.lua("local n = 0 for _, item in ipairs(E2E.old) do if item == E2E.same then n = n + 1 end end return n") == 1
    server.lua("for _, item in ipairs(E2E.old) do item:remove() end E2E.gone = os.mtime() + 2000")
    server.wait("return os.mtime() > E2E.gone")
    assert server.lua("local n = 0 for _, item in ipairs(E2E.old) do if item:getId() then n = n + 1 end end return n") == 0
    # new items take the memory and the slots of the old ones
    server.lua("E2E.new = {} for i = 1, 200 do E2E.new[i] = Game.createItem(ItemType('bag'):getId(), 1, Position(%d, %d, %d)) end" % (x, y, z))
    assert server.lua("local n = 0 for _, old in ipairs(E2E.old) do if old:getId() then n = n + 1 end "
                      "for _, new in ipairs(E2E.new) do if old == new then n = n + 1 end end end return n") == 0
    assert server.lua("local n = 0 for _, item in ipairs(E2E.new) do if item:getId() then n = n + 1 end item:remove() end return n") == 200
    server.lua("E2E.old, E2E.new, E2E.same = nil")


def test_creatures(server, arena):
    x, y, z = arena
    server.lua("E2E.old = Game.createMonster('Rat', Position(%d, %d, %d), true, true) E2E.other = Monster(E2E.old:getId())" % (x, y, z))
    assert server.lua("return E2E.old == E2E.other and E2E.other:getName()") == "Rat"
    server.lua("E2E.old:remove() E2E.gone = os.mtime() + 2000")
    server.wait("return os.mtime() > E2E.gone")
    assert server.lua("return E2E.other:getName() == nil") is True
    server.lua("E2E.old, E2E.other = nil")
