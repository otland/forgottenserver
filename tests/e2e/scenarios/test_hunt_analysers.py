"""The hunt analysers: loot taken from corpses, killed monsters, and the party hunt analyser with each member's loot,
supplies, damage and healing."""
from harness.server import quote
from scenarios.test_quick_loot import carry_bags, corpse, quick_loot

MARKET, LEADER = 0, 1
RESET, PRICE_TYPE, PRICE_VALUE = 0, 1, 3


def client_id(server, name):
    return server.lua("return ItemType(%r):getClientId()" % name)


def analyser_action(client, action, prices=()):
    """The leader's party hunt analyser request, with prices of items by client id."""
    chunk = "local m = OutputMessage.create() m:addU8(0x2B) m:addU8(%d) " % action
    if action == PRICE_VALUE:
        chunk += "m:addU16(%d) " % len(prices)
        chunk += " ".join("m:addU16(%d) m:addU64(%d)" % entry for entry in prices)
    client.lua(chunk + " g_game.getProtocolGame():send(m)")


def analysed(client, check, since=0):
    """Waits for a party hunt analyser update that passes check(members by id, price type)."""
    def match(start, leader, price_type, members, names):
        return check({entry["memberID"]: entry for entry in members}, price_type)
    try:
        return client.event("onPartyAnalyzer", match, since=since)
    except Exception:
        raise AssertionError("party hunt analyser updates: %s"
                             % [args for event, args in client.events[since:] if event == "onPartyAnalyzer"])


def test_loot_from_corpse(player, server, arena):
    client, someone = player
    x, y, z = arena
    backpack, bag = carry_bags(client, someone)
    someone.lua("QuickLoot.setFallback(player, true)")
    coin = client_id(server, "gold coin")

    # moved by hand from the open corpse into the backpack
    dead_rat = corpse(someone, (x + 1, y, z), [("gold coin", 7)])
    find = ("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
            % (x + 1, y, z, dead_rat))
    client.wait(find + "return true end end")
    client.lua(find + "g_game.open(i) end end")
    client.wait("return T.state().containers.c1 and #T.state().containers.c1.items == 1")
    mark = client.mark()
    client.lua("g_game.move(g_game.getContainers()[1]:getItem(0), {x=65535, y=3, z=0}, 7)")
    event = client.event("onLootStats", lambda item, name: item == coin, since=mark)
    assert event[1] == "gold coins"

    # with quick loot
    dead_rat = corpse(someone, (x - 1, y, z), [("sword", 1)])
    mark = client.mark()
    quick_loot(client, (x - 1, y, z), dead_rat)
    client.event("onLootStats", lambda item, name: name == "sword", since=mark)

    # within the inventory it is no loot
    mark = client.mark()
    client.lua("g_game.move(g_game.getContainers()[0]:getItem(0), {x=65535, y=3, z=0}, 1)")
    dead_rat = corpse(someone, (x + 1, y + 1, z), [("mace", 1)])
    quick_loot(client, (x + 1, y + 1, z), dead_rat)
    first = client.event("onLootStats", since=mark)
    assert first[1] == "mace"



def test_no_loot_from_carried_corpse(player, server, arena):
    client, someone = player
    x, y, z = arena
    carry_bags(client, someone)
    someone.lua("QuickLoot.setFallback(player, true)")
    # only classic equipment slots let a corpse be held in a hand
    someone.lua("local c = Game.createItem(ItemType('dead rat'):getId(), 1) "
                "assert(c:addItem(ItemType('gold coin'):getId(), 4)) "
                "assert(player:addItemEx(c, false, CONST_SLOT_LEFT, FLAG_CHILDISOWNER) == RETURNVALUE_NOERROR)")
    client.wait("return T.state().inventory.s6")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(6))")
    client.wait("for _, c in pairs(g_game.getContainers()) do if c:getItemsCount() == 1 "
                "and c:getItem(0):getCount() == 4 then return true end end")

    # a corpse in the player's hand is no loot, so the first loot is the one from the map
    mark = client.mark()
    client.lua("for _, c in pairs(g_game.getContainers()) do if c:getItemsCount() == 1 "
               "and c:getItem(0):getCount() == 4 then g_game.move(c:getItem(0), {x=65535, y=3, z=0}, 4) end end")
    server.wait("local player = Player(%s) for _, i in ipairs(player:getSlotItem(CONST_SLOT_BACKPACK):getItems()) do "
                "if i:getName() == 'gold coin' then return true end end" % quote(someone.name))
    dead_rat = corpse(someone, (x + 1, y, z), [("mace", 1)])
    quick_loot(client, (x + 1, y, z), dead_rat)
    first = client.event("onLootStats", since=mark)
    assert first[1] == "mace"


def test_kill_tracker(player, server, arena):
    client, someone = player
    x, y, z = arena
    mark = client.mark()
    someone.lua("local m = Game.createMonster('rat', Position(%d, %d, %d), false, true) "
                "doTargetCombatHealth(player:getId(), m:getId(), COMBAT_PHYSICALDAMAGE, -1000, -1000, CONST_ME_NONE)"
                % (x + 1, y, z))
    name, outfit, items = client.event("onKillTracker", lambda name, outfit, items: name == "Rat", since=mark)
    assert server.lua("return MonsterType('rat'):outfit().lookType") in outfit.values()

    # a monster that looks like an item
    mark = client.mark()
    someone.lua("local m = Game.createMonster('pillar', Position(%d, %d, %d), false, true) "
                "local corpse = Game.createItem(ItemType('dead rat'):getId(), 1, Position(%d, %d, %d)) "
                "corpse:addItem(ItemType('gold coin'):getId(), 5) player:updateKillTracker(m, corpse)"
                % (x - 1, y, z, x - 1, y + 1, z))
    name, outfit, items = client.event("onKillTracker", lambda name, outfit, items: name == "Pillar", since=mark)
    assert items == [server.lua("return ItemType('gold coin'):getClientId()")]


def test_party_hunt_analyser(two_players, server, arena):
    (one, leader), (two, member) = two_players
    x, y, z = arena
    names = quote(leader.name), quote(member.name)
    ids = leader.lua("return player:getId()"), member.lua("return player:getId()")
    marks = one.mark(), two.mark()
    server.lua("E2E.party = Party(Player(%s)) assert(E2E.party:addMember(Player(%s)))" % names)
    try:
        for client, mark in zip((one, two), marks):
            event = analysed(client, lambda members, price_type: set(members) == set(ids), since=mark)
            assert event[1] == ids[0] and event[2] == MARKET

        # damage to a monster, and healing of the member
        mark = two.mark()
        lost = leader.lua("local m = Game.createMonster('troll', Position(%d, %d, %d), false, true) "
                          "doTargetCombatHealth(player:getId(), m:getId(), COMBAT_PHYSICALDAMAGE, -20, -20, "
                          "CONST_ME_NONE) return m:getMaxHealth() - m:getHealth()" % (x + 2, y, z))
        assert lost > 0
        member.lua("player:addHealth(-50)")
        leader.lua("doTargetCombatHealth(player:getId(), Player(%s):getId(), COMBAT_HEALING, 30, 30, CONST_ME_NONE)"
                   % names[1])
        analysed(two, lambda members, _: members[ids[0]]["damage"] == lost and members[ids[0]]["healing"] == 30,
                 since=mark)

        # loot by the worth of the coins, supplies by the leader's prices
        potion = client_id(server, "mana potion")
        mark = one.mark()
        analyser_action(one, PRICE_TYPE)
        analysed(one, lambda _, price_type: price_type == LEADER, since=mark)
        analyser_action(one, PRICE_VALUE, [(potion, 55)])
        member.lua("player:sendLootStats(ItemType('platinum coin'):getId(), 3) "
                   "player:sendSupplyUsed(Game.createItem(ItemType('mana potion'):getId(), 1))")
        analysed(one, lambda members, _: members[ids[1]]["loot"] == 300 and members[ids[1]]["supply"] == 55,
                 since=mark)

        # by market prices, which this server has none of
        mark = one.mark()
        analyser_action(one, PRICE_TYPE)
        analysed(one, lambda members, price_type: price_type == MARKET and members[ids[1]]["supply"] == 0
                 and members[ids[1]]["loot"] == 300, since=mark)

        # only the leader resets it
        mark = one.mark()
        analyser_action(two, RESET)
        analyser_action(one, PRICE_TYPE)
        analysed(one, lambda members, price_type: price_type == LEADER and members[ids[1]]["loot"] == 300, since=mark)
        mark = two.mark()
        analyser_action(one, RESET)
        analysed(two, lambda members, _: all(m["loot"] == m["damage"] == m["healing"] == 0 for m in members.values()),
                 since=mark)

        # a sword taken by hand counts once, however much room the backpack has
        sword = client_id(server, "sword")
        analyser_action(one, PRICE_VALUE, [(sword, 10)])
        carry_bags(two, member)
        dead_rat = corpse(member, (x - 1, y, z), [("sword", 1)])
        find = ("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                % (x - 1, y, z, dead_rat))
        two.wait(find + "return true end end")
        two.lua(find + "g_game.open(i) end end")
        two.wait("return T.state().containers.c1 and #T.state().containers.c1.items == 1")
        mark = one.mark()
        two.lua("g_game.move(g_game.getContainers()[1]:getItem(0), {x=65535, y=3, z=0}, 1)")
        analysed(one, lambda members, _: members[ids[1]]["loot"] == 10, since=mark)

        # the analyser window shows it
        two.wait("return modules.game_analyser.PartyHuntAnalyser.leaderID == %d" % ids[0])
    finally:
        server.lua("if E2E.party then E2E.party:disband() end E2E.party = nil")
