"""Prey: slots with a creature to get a bonus against, the prey window's actions, and the bonuses."""

from harness.server import quote

# bonus types
DAMAGE, DEFENSE, EXPERIENCE, LOOT = 0, 1, 2, 3


def race(server, name):
    return server.lua("return MonsterType(%s):bestiaryInfo().raceId" % quote(name))


def activate(someone, slot, name, bonus, percent=25, time=7200, option=0, rarity=5):
    """Puts a creature into a slot with a given bonus, as if the player picked it."""
    someone.lua("""
        local data = Prey.getSlot(player, %d)
        data.state, data.raceId = Prey.STATE_ACTIVE, MonsterType(%s):bestiaryInfo().raceId
        data.bonus, data.percent, data.rarity, data.timeLeft, data.option, data.list = %d, %d, %d, %d, %d, {}
        Prey.saveSlot(player, %d, data)
        Prey.refresh(player, %d)""" % (slot, quote(name), bonus, percent, rarity, time, option, slot, slot))


def slot(someone, number):
    return someone.lua("return Prey.getSlot(player, %d)" % number)


def wildcards(someone):
    return someone.lua("return Prey.getWildcards(player)")


def kill(someone, name, position):
    """Has the player kill a new creature, and waits until it has died."""
    creature = someone.lua("local m = Game.createMonster(%s, Position(%d, %d, %d), false, true) "
                           "doTargetCombatHealth(player:getId(), m:getId(), COMBAT_PHYSICALDAMAGE, -100000, -100000, "
                           "CONST_ME_NONE) return m:getId()" % (quote(name), *position))
    someone.server.wait("return Creature(%d) == nil" % creature)


def relogin(client, someone):
    client.logout()
    mark = client.mark()
    client.login(someone)
    return mark


def test_slots_at_login(player, character, server):
    client, someone = player
    level = someone.lua("return player:getLevel()")
    mark = relogin(client, someone)
    names = client.event("onPreySelection", lambda s, *_: s == 0, since=mark)[1]
    assert len(names) == 9 and len(set(names)) == 9
    client.event("onPreySelection", lambda s, *_: s == 1, since=mark)  # premium account
    assert client.event("onPreyLocked", lambda s, *_: s == 2, since=mark)[1] == 1  # unlocked in the store
    assert client.event("onPreyRerollPrice", since=mark)[0] == level * 200

    # the lists of the slots do not share creatures
    lists = [slot(someone, n)["list"] for n in (1, 2)]
    assert not set(lists[0]) & set(lists[1])

    # without premium, the second slot is locked too
    free = character(1, 0)
    server.lua("assert(db.query('UPDATE accounts SET premium_ends_at = 0 WHERE id = (SELECT account_id FROM players "
               "WHERE name = ' .. db.escapeString(%s) .. ')'))" % quote(free.name))
    client.logout()
    mark = client.mark()
    client.login(free)
    assert client.event("onPreyLocked", lambda s, *_: s == 1, since=mark)[1] == 0


def test_pick_from_list(player):
    client, someone = player
    expected = someone.lua("return MonsterType(Prey.getSlot(player, 1).list[4]):getName()")
    mark = client.mark()
    client.lua("g_game.preyAction(0, 2, 3)")
    active = client.event("onPreyActive", lambda s, *_: s == 0, since=mark)
    _, name, _, bonus, percent, rarity, time_left = active[:7]
    assert name == expected and time_left == 7200

    data = slot(someone, 1)
    assert data["state"] == 2 and data["bonus"] == bonus and data["percent"] == percent
    assert someone.lua("return Prey.getBonusPercent(%d, %d)" % (bonus, rarity)) == percent
    assert someone.lua("return {player:getPreyBonus(%d)}" % data["raceId"]) == [bonus, percent]


def test_damage_and_defense(player, server, arena):
    client, someone = player
    x, y, z = arena
    # two tiles away and unable to move, so that it can't bite between the scripted hits
    rat = server.lua("local m = Game.createMonster('Rat', Position(%d, %d, %d), false, true) m:setMaxHealth(10000) "
                     "m:setHealth(10000) m:changeSpeed(-1000) return m:getId()" % (x + 2, y, z))
    pid = someone.lua("return player:getId()")

    activate(someone, 1, "Rat", DAMAGE, 25)
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)" % (pid, rat))
    assert server.lua("return Creature(%d):getHealth()" % rat) == 10000 - 125

    activate(someone, 1, "Rat", DEFENSE, 30)
    health = someone.lua("player:setHealth(1000) return player:getHealth()")
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)" % (rat, pid))
    assert someone.lua("return player:getHealth()") == health - 70

    # a damage bonus does not protect, and the bonus is only against its creature
    activate(someone, 1, "Rat", DAMAGE, 25)
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)" % (rat, pid))
    assert someone.lua("return player:getHealth()") == health - 170
    server.lua("Creature(%d):remove()" % rat)


def test_experience_bonus(player, server, arena):
    client, someone = player
    x, y, z = arena

    def kill_dragon():
        before = someone.lua("return player:getExperience()")
        kill(someone, "Dragon", (x + 1, y, z))
        return someone.lua("return player:getExperience()") - before

    plain = kill_dragon()
    assert plain > 0
    activate(someone, 1, "Dragon", EXPERIENCE, 40)
    assert abs(kill_dragon() - plain * 1.4) <= 1


def test_loot_bonus(player, server, arena):
    client, someone = player
    x, y, z = arena
    server.lua("""
        E2E.createLootItem = E2E.createLootItem or Container.createLootItem
        Container.createLootItem = function(self, item)
            E2E.lootRolls = (E2E.lootRolls or 0) + 1
            return E2E.createLootItem(self, item)
        end""")
    try:
        def rolls():
            server.lua("E2E.lootRolls = 0")
            kill(someone, "Rat", (x + 1, y, z))
            return server.lua("return E2E.lootRolls")

        entries = server.lua("return #MonsterType('Rat'):getLoot()")
        assert rolls() == entries
        # a loot bonus is the chance of a second roll; 100% makes it certain
        someone.lua("player:setPreyBonus(%d, PREY_BONUS_LOOT, 100)" % race(server, "Rat"))
        assert rolls() == 2 * entries
    finally:
        server.lua("Container.createLootItem = E2E.createLootItem")


def test_time_runs_out(player):
    client, someone = player
    rat = race(someone.server, "Rat")
    activate(someone, 1, "Rat", DAMAGE, time=90)

    mark = client.mark()
    someone.lua("Prey.spendTime(player, 60)")
    assert client.event("onPreyTimeLeft", since=mark) == [0, 30]

    mark = client.mark()
    someone.lua("Prey.spendTime(player, 60)")
    client.event("onPreySelection", lambda s, *_: s == 0, since=mark)
    client.message("Your prey bonus has run out.", mark)
    assert someone.lua("return player:getPreyBonus(%d)" % rat) is None
    assert slot(someone, 1)["state"] == 3

    # kept for wildcards: the same creature and bonus
    activate(someone, 1, "Rat", DAMAGE, percent=21, time=30, option=2)
    someone.lua("Prey.setWildcards(player, 5)")
    someone.lua("Prey.spendTime(player, 60)")
    data = slot(someone, 1)
    assert (data["state"], data["raceId"], data["percent"], data["timeLeft"]) == (2, rat, 21, 7200)
    assert wildcards(someone) == 0
    client.wait("return g_game.getLocalPlayer():getResourceBalance(10) == 0")

    # automatic reroll for a wildcard: a new bonus with a higher rarity
    activate(someone, 1, "Rat", DAMAGE, time=30, option=1, rarity=3)
    someone.lua("Prey.setWildcards(player, 1)")
    someone.lua("Prey.spendTime(player, 60)")
    data = slot(someone, 1)
    assert data["state"] == 2 and data["rarity"] > 3 and data["timeLeft"] == 7200 and wildcards(someone) == 0

    # without wildcards, the slot empties after all
    someone.lua("Prey.spendTime(player, 7200)")
    assert slot(someone, 1)["state"] == 3


def test_list_reroll(player):
    client, someone = player
    level = someone.lua("return player:getLevel()")
    someone.lua("player:setBankBalance(%d)" % (level * 200))
    before = slot(someone, 1)["list"]

    mark = client.mark()
    client.lua("g_game.preyAction(0, 0, 0)")
    client.event("onPreySelection", lambda s, *_: s == 0, since=mark)
    assert someone.lua("return player:getBankBalance()") == 0
    assert slot(someone, 1)["list"] != before

    mark = client.mark()
    client.lua("g_game.preyAction(0, 0, 0)")
    client.message("You do not have enough money to reroll the list.", mark)

    # once the free reroll is due it costs nothing, and the next one is due in 20 hours
    someone.lua("local data = Prey.getSlot(player, 1) data.freeRerollAt = 0 Prey.saveSlot(player, 1, data)")
    mark = client.mark()
    client.lua("g_game.preyAction(0, 0, 0)")
    selection = client.event("onPreySelection", lambda s, *_: s == 0, since=mark)
    assert abs(selection[3] - 20 * 60 * 60) <= 2


def test_wildcards(player, server):
    client, someone = player
    rat = race(server, "Rat")
    someone.lua("Prey.setWildcards(player, 5)")

    # any creature, for 5 wildcards
    mark = client.mark()
    client.lua("g_game.preyAction(0, 3, 0)")
    race_ids = client.event("onPreyListSelection", lambda s, *_: s == 0, since=mark)[1]
    assert len(race_ids) == someone.lua("return #Prey.getRaceIds()") and rat in race_ids
    assert wildcards(someone) == 0
    mark = client.mark()
    client.lua("g_game.preyAction(0, 4, %d)" % rat)
    assert client.event("onPreyActive", lambda s, *_: s == 0, since=mark)[1] == "Rat"

    # not the same creature in two slots
    someone.lua("Prey.setWildcards(player, 5)")
    client.lua("g_game.preyAction(1, 3, 0)")
    mark = client.mark()
    client.lua("g_game.preyAction(1, 4, %d)" % rat)
    client.message("This creature is already selected in another slot.", mark)
    assert slot(someone, 2)["state"] == 5

    # a new bonus for a wildcard, with a higher rarity
    rarity = slot(someone, 1)["rarity"]
    someone.lua("Prey.setWildcards(player, 1)")
    mark = client.mark()
    client.lua("g_game.preyAction(0, 1, 0)")
    client.event("onPreyActive", lambda s, *_: s == 0, since=mark)
    assert slot(someone, 1)["rarity"] > rarity or rarity == 10
    assert wildcards(someone) == 0

    # the options need the wildcards they would use
    mark = client.mark()
    client.lua("g_game.preyAction(0, 5, 2)")
    client.message("You do not have enough prey wildcards.", mark)
    someone.lua("Prey.setWildcards(player, 5)")
    client.lua("g_game.preyAction(0, 5, 2)")
    someone.server.wait("return Prey.getSlot(Player(%s), 1).option == 2" % quote(someone.name))


def test_kept_after_logout(player):
    client, someone = player
    mark = client.mark()
    client.lua("g_game.preyAction(0, 2, 0)")
    _, name, _, bonus, percent = client.event("onPreyActive", lambda s, *_: s == 0, since=mark)[:5]
    raceid = slot(someone, 1)["raceId"]

    mark = relogin(client, someone)
    assert client.event("onPreyActive", lambda s, *_: s == 0, since=mark)[1:5:2] == [name, bonus]
    assert someone.lua("return {player:getPreyBonus(%d)}" % raceid) == [bonus, percent]
