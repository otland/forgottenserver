"""Casts every spell and uses every rune, next to a target. Wrong damage is not noticed here, script errors are: the
no_errors fixture fails the test that logged one."""
import time

GAMEMASTER = 6  # no mana, level, vocation or cooldown limits


def target(server, x, y, z):
    return server.lua("local m = assert(Game.createMonster('Dragon', Position(%d, %d, %d), false, true)) "
                      "m:setMaxHealth(1000000) m:addHealth(1000000) m:changeSpeed(-1000) return m:getId()" % (x, y, z))


def test_every_spell(clients, character, server, arena):
    caster, friend = character(group_id=GAMEMASTER), character(2, 0)
    client, other = clients(2)
    client.login(caster)
    other.login(friend)
    dragon = target(server, arena[0], arena[1] + 1, arena[2])
    client.wait("return g_map.getCreatureById(%d)" % dragon)
    client.lua("g_game.attack(g_map.getCreatureById(%d))" % dragon)
    caster.give("sword", slot=6)
    spells = caster.lua("local r = {} for _, s in ipairs(player:getInstantSpells()) do "
                        "if s.words:sub(1, 3) ~= '###' then r[#r + 1] = {words = s.words, params = s.params} end end "
                        "return r")  # ### are monster spells
    assert len(spells) > 100
    for spell in spells:
        words = spell["words"] + (' "%s"' % friend.name if spell["params"] else "")
        client.lua("g_game.talk([==[%s]==])" % words)
        time.sleep(0.06)
    client.lua("g_game.talk('finished')")
    client.heard("finished")
    server.lua("local m = Monster(%d) if m then m:remove() end" % dragon)


def test_every_rune(clients, character, server, arena):
    caster = character(group_id=GAMEMASTER)
    client = clients(1)[0]
    client.login(caster)
    dragon = target(server, arena[0], arena[1] + 2, arena[2])
    client.wait("return g_map.getCreatureById(%d)" % dragon)
    caster.give("backpack", slot=3)
    client.wait("return T.state().inventory.s3")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("return T.state().containers.c0")
    runes = server.lua("local r = {} for id = 2000, 40000 do if ItemType(id):isRune() then r[#r + 1] = id end end return r")
    assert len(runes) > 30
    used = 0
    for rune in runes:
        sprite = caster.lua("local b = player:getSlotItem(3) while b:getSize() > 0 do b:getItem(0):remove() end "
                            "b:addItem(%d, 5) return ItemType(%d):getClientId()" % (rune, rune))
        client.wait("local i = T.state().containers.c0.items return #i == 1 and i[1].id == %d" % sprite)
        client.lua("g_game.useWith(g_game.getContainers()[0]:getItem(0), g_map.getCreatureById(%d))" % dragon)
        time.sleep(1.05)  # the server allows one a second
        left = caster.lua("local i = player:getSlotItem(3):getItem(0) return i and i:getCount() or 0")
        used += left < 5
    assert used >= 25, "only %d of %d runes were used up" % (used, len(runes))
    server.lua("local m = Monster(%d) if m then m:remove() end" % dragon)
