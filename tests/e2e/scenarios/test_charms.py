"""Charms: unlocked with the charm points of completed bestiary entries, put on a creature, with effects against it."""

import pytest

# the charm ids
WOUND, CRIPPLE, PARRY, DODGE, ADRENALINE, NUMB, CLEANSE, BLESS = 0, 6, 7, 8, 9, 10, 11, 12
GUT, LOW_BLOW, VAMPIRIC, VOIDS_CALL, SAVAGE_BLOW, FATAL_HOLD = 14, 15, 17, 18, 19, 20
VOID_INVERSION, CARNAGE, OVERPOWER = 21, 22, 23


@pytest.fixture(autouse=True)
def certain(server):
    """Every charm triggers every time, and players have 10000 charm points; put back afterwards."""
    server.lua("""
        E2E.charmValues, E2E.charmEarned = {}, Charms.getEarned
        for id, charm in pairs(Charms.list) do E2E.charmValues[id] = charm.values charm.values = {100, 100, 100} end
        Charms.getEarned = function() return 10000 end""")
    yield
    server.lua("""
        for id, values in pairs(E2E.charmValues) do Charms.list[id].values = values end
        Charms.getEarned = E2E.charmEarned""")


def race(server, name):
    return server.lua("return MonsterType('%s'):getBestiaryInfo().raceId" % name)


def complete(someone, raceId):
    someone.lua("player:setBestiaryKills(%d, MonsterType(%d):getBestiaryInfo().mastery)" % (raceId, raceId))


def put(someone, charm, raceId):
    """Unlocks a charm and puts it on the creature."""
    complete(someone, raceId)
    assert someone.lua("assert(Charms.upgrade(player, %d)) return Charms.assign(player, %d, %d)"
                       % (charm, charm, raceId)) is True


def monster(server, name, position, health=10000):
    """A creature that stays where it is; keep it away from the player, or it attacks."""
    return server.lua("local m = Game.createMonster('%s', Position(%d, %d, %d), false, true) m:setMaxHealth(%d) "
                      "m:setHealth(%d) m:changeSpeed(-1000) return m:getId()" % ((name,) + tuple(position) + (health, health)))


def player_id(someone):
    return someone.lua("return player:getId()")


def charm_window(client, mark):
    data = client.event("onUpdateBestiaryCharmsData", since=mark)[0]
    return data, {charm["id"]: charm for charm in data["charms"]}


def test_window_unlock_assign_remove(player, server):
    client, someone = player
    rat, dragon = race(server, "Rat"), race(server, "Dragon")
    complete(someone, rat)
    level = someone.lua("return player:getLevel()")

    mark = client.mark()
    client.lua("g_game.requestBestiary()")
    data, charms = charm_window(client, mark)
    assert data["points"] == 10000
    assert data["finishedMonsters"] == [rat]
    assert charms[WOUND]["name"] == "Wound" and charms[WOUND]["unlockPrice"] == 240
    assert not charms[WOUND]["unlocked"]
    assert sorted(charms) == list(range(25))

    mark = client.mark()
    client.lua("g_game.BuyCharmRune(%d, 0, 0)" % WOUND)
    data, charms = charm_window(client, mark)
    assert data["points"] == 10000 - 240
    assert charms[WOUND]["unlocked"] and not charms[WOUND]["asignedStatus"]

    # the window only unlocks: a second unlock does not raise the tier
    mark = client.mark()
    client.lua("g_game.BuyCharmRune(%d, 0, 0)" % WOUND)
    client.message("You have already unlocked this charm.", mark)
    data, _ = charm_window(client, mark)
    assert data["points"] == 10000 - 240
    assert someone.lua("return {Charms.getTier(player, %d), Charms.getSpent(player)}" % WOUND) == [1, 240]

    mark = client.mark()
    client.lua("g_game.BuyCharmRune(%d, 1, %d)" % (WOUND, rat))
    _, charms = charm_window(client, mark)
    assert charms[WOUND]["asignedStatus"] and charms[WOUND]["raceId"] == rat
    assert charms[WOUND]["removeRuneCost"] == level * 100

    # a creature holds one major charm and one minor; a charm only goes on completed creatures
    someone.lua("assert(Charms.upgrade(player, %d)) assert(Charms.upgrade(player, %d))" % (PARRY, CRIPPLE))
    mark = client.mark()
    client.lua("g_game.BuyCharmRune(%d, 1, %d)" % (PARRY, rat))
    client.message("This creature already has a major charm.", mark)
    client.lua("g_game.BuyCharmRune(%d, 1, %d)" % (PARRY, dragon))
    client.message("You have not completed the bestiary entry of this creature.", mark)
    client.lua("g_game.BuyCharmRune(%d, 1, %d)" % (CRIPPLE, rat))
    assert someone.lua("return Charms.getOn(player, %d)" % rat) == [WOUND, CRIPPLE]

    # taking a charm off costs gold
    client.lua("g_game.BuyCharmRune(%d, 2, 0)" % WOUND)
    client.message("You do not have enough gold.", mark)
    someone.lua("player:setBankBalance(%d)" % (level * 100))
    mark = client.mark()
    client.lua("g_game.BuyCharmRune(%d, 2, 0)" % WOUND)
    _, charms = charm_window(client, mark)
    assert not charms[WOUND]["asignedStatus"]
    assert someone.lua("return player:getBankBalance()") == 0

    # the bestiary entry shows the charm on the creature
    assert someone.lua("return Charms.getOn(player, %d)" % rat) == [CRIPPLE]

    # an id that is no charm does nothing; 100 would be the key of the spent charm points
    spent = someone.lua("return Charms.getSpent(player)")
    someone.lua("player:setBankBalance(%d)" % (level * 100))
    for action in (0, 1, 2):
        client.lua("g_game.BuyCharmRune(100, %d, %d)" % (action, rat))
    client.lua("g_game.BuyCharmRune(%d, 0, 0)" % NUMB)
    server.wait("return Charms.getTier(Player('%s'), %d) == 1" % (someone.name, NUMB))
    assert someone.lua("return {Charms.getSpent(player), player:getBankBalance()}") == [spent + 100, level * 100]


def test_monsters_from_startup(server):
    """The monsters the map's spawns created before the scripts' onStartup get the charm events too."""
    assert server.lua("""local count, missing = 0, {}
        for _, monster in ipairs(Game.getMonsters()) do
            if monster:getType():getBestiaryInfo().raceId ~= 0 then
                count = count + 1
                local events = {}
                for _, name in ipairs(monster:getEvents(CREATURE_EVENT_HEALTHCHANGE)) do events[name] = true end
                for _, name in ipairs(monster:getEvents(CREATURE_EVENT_DEATH)) do events[name] = true end
                if not events.CharmsMonsterHealth or not events.CharmsMonsterDeath then
                    missing[#missing + 1] = monster:getName()
                end
            end
        end
        return {count > 0, #missing}""") == [True, 0]


def test_offensive(player, server, arena):
    client, someone = player
    x, y, z = arena
    rat = race(server, "Rat")
    put(someone, WOUND, rat)
    target = monster(server, "Rat", (x + 3, y, z))
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)"
               % (player_id(someone), target))
    # the hit and 5% of the rat's health
    assert server.lua("return Creature(%d):getHealth()" % target) == 10000 - 100 - 500
    # conditions do not set off charms
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE, ORIGIN_CONDITION)"
               % (player_id(someone), target))
    assert server.lua("return Creature(%d):getHealth()" % target) == 10000 - 700

    someone.lua("assert(Charms.upgrade(player, %d))" % CRIPPLE)
    assert someone.lua("return Charms.assign(player, %d, %d)" % (CRIPPLE, rat)) is True
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)"
               % (player_id(someone), target))
    assert server.lua("return Creature(%d):hasCondition(CONDITION_PARALYZE)" % target) is True
    server.lua("Creature(%d):remove()" % target)


def test_overpower_and_carnage(player, server, arena):
    client, someone = player
    x, y, z = arena
    put(someone, OVERPOWER, race(server, "Rat"))
    target = monster(server, "Rat", (x + 3, y, z))
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)"
               % (player_id(someone), target))
    bonus = someone.lua("return math.floor(player:getMaxHealth() * 5 / 100)")
    assert server.lua("return Creature(%d):getHealth()" % target) == 10000 - 100 - bonus
    server.lua("Creature(%d):remove()" % target)

    put(someone, CARNAGE, race(server, "Cave Rat"))
    victim = monster(server, "Cave Rat", (x + 3, y, z), health=1000)
    neighbour = monster(server, "Rat", (x + 4, y, z))
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -5000, -5000, CONST_ME_NONE)"
               % (player_id(someone), victim))
    server.wait("return Creature(%d) == nil" % victim)
    # 15% of the cave rat's health, to the creatures next to it
    assert server.lua("return Creature(%d):getHealth()" % neighbour) == 10000 - 150
    server.lua("Creature(%d):remove()" % neighbour)


@pytest.mark.parametrize("charm", [DODGE, PARRY, ADRENALINE, NUMB, CLEANSE])
def test_defensive(player, server, arena, charm):
    client, someone = player
    x, y, z = arena
    put(someone, charm, race(server, "Rat"))
    attacker = monster(server, "Rat", (x + 3, y, z))
    someone.lua("player:setHealth(1000)")
    if charm == CLEANSE:
        someone.lua("local c = Condition(CONDITION_POISON) c:addDamage(10, 10000, -1) player:addCondition(c)")
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)"
               % (attacker, player_id(someone)))
    health = someone.lua("return player:getHealth()")
    if charm == DODGE:
        assert health == 1000
    else:
        assert health == 900
    if charm == PARRY:
        assert server.lua("return Creature(%d):getHealth()" % attacker) == 10000 - 100
    elif charm == ADRENALINE:
        assert someone.lua("return player:hasCondition(CONDITION_HASTE)") is True
    elif charm == NUMB:
        assert server.lua("return Creature(%d):hasCondition(CONDITION_PARALYZE)" % attacker) is True
    elif charm == CLEANSE:
        assert someone.lua("return player:hasCondition(CONDITION_POISON)") is False
    server.lua("Creature(%d):remove()" % attacker)


@pytest.mark.parametrize("charm", [DODGE, PARRY])
@pytest.mark.parametrize("mana", [1000, 30])
def test_defensive_with_magic_shield(player, server, arena, charm, mana):
    """A hit the magic shield takes, all of it or a part, sets off the charms once."""
    client, someone = player
    x, y, z = arena
    put(someone, charm, race(server, "Rat"))
    attacker = monster(server, "Rat", (x + 3, y, z))
    someone.lua("""player:setMaxMana(1000) player:addMana(-player:getMana() + %d) player:setHealth(1000)
        local c = Condition(CONDITION_MANASHIELD) c:setParameter(CONDITION_PARAM_TICKS, 60000) player:addCondition(c)"""
                % mana)
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)"
               % (attacker, player_id(someone)))
    after = someone.lua("return {player:getMana(), player:getHealth()}")
    if charm == DODGE:
        assert after == [mana, 1000]
    else:
        absorbed = min(mana, 100)
        assert after == [mana - absorbed, 1000 - (100 - absorbed)]
        # the whole hit, once
        assert server.lua("return Creature(%d):getHealth()" % attacker) == 10000 - 100
    someone.lua("player:removeCondition(CONDITION_MANASHIELD)")
    server.lua("Creature(%d):remove()" % attacker)


def test_void_inversion(player, server, arena):
    client, someone = player
    x, y, z = arena
    put(someone, VOID_INVERSION, race(server, "Rat"))
    attacker = monster(server, "Rat", (x + 3, y, z))
    mana = someone.lua("player:addMana(-50) return player:getMana()")
    server.lua("doTargetCombat(%d, %d, COMBAT_MANADRAIN, -30, -30, CONST_ME_NONE)" % (attacker, player_id(someone)))
    assert someone.lua("return player:getMana()") == mana + 30
    server.lua("Creature(%d):remove()" % attacker)


def test_bless(player, server, arena):
    client, someone = player
    x, y, z = arena
    put(someone, BLESS, race(server, "Rat"))
    experience = someone.lua("return player:getExperience()")
    attacker = monster(server, "Rat", (x + 3, y, z))
    mark = client.mark()
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100000, -100000, CONST_ME_NONE)"
               % (attacker, player_id(someone)))
    client.event("onDeath", since=mark)
    server.wait("return not Player('%s')" % someone.name)
    server.lua("local m = Creature(%d) if m then m:remove() end" % attacker)
    client.lua("g_game.forceLogout()")
    client.logout()
    client.login(someone)
    # Bless at 100% takes away the whole loss
    assert someone.lua("return player:getExperience()") == experience
    assert someone.lua("return player:getDeathLossReduction()") == 0


def test_bless_only_for_its_death(player, server, arena):
    """What Bless set up for a death does not stay when another event calls the death off."""
    client, someone = player
    x, y, z = arena
    put(someone, BLESS, race(server, "Rat"))
    server.lua("E2E.hooks.onPrepareDeath = function() return false end")
    attacker = monster(server, "Rat", (x + 3, y, z))
    someone.lua("player:registerEvent('E2EPrepareDeath')")
    try:
        server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100000, -100000, CONST_ME_NONE)"
                   % (attacker, player_id(someone)))
        assert someone.lua("return {player:getHealth() > 0, player:getDeathLossReduction()}") == [True, 0]
    finally:
        server.lua("E2E.hooks.onPrepareDeath = nil")
        someone.lua("player:unregisterEvent('E2EPrepareDeath')")
        server.lua("Creature(%d):remove()" % attacker)


def test_points_from_the_bestiary_and_tiers(player, server):
    client, someone = player
    server.lua("Charms.getEarned = E2E.charmEarned")
    rat, dragon = race(server, "Rat"), race(server, "Dragon")
    points = server.lua("return MonsterType('Rat'):getBestiaryInfo().charmPoints + "
                        "MonsterType('Dragon'):getBestiaryInfo().charmPoints")
    assert someone.lua("return Charms.getPoints(player)") == 0
    complete(someone, rat)
    complete(someone, dragon)
    assert someone.lua("return Charms.getPoints(player)") == points

    # each tier costs its own price, and there are three
    someone.lua("Charms.getEarned = function() return 10000 end")
    for tier, spent in [(1, 240), (2, 240 + 360), (3, 240 + 360 + 1200)]:
        assert someone.lua("return Charms.upgrade(player, %d)" % WOUND) is True
        assert someone.lua("return {Charms.getTier(player, %d), Charms.getSpent(player)}" % WOUND) == [tier, spent]
    assert someone.lua("return {Charms.upgrade(player, %d)}" % WOUND) == [False,
                                                                       "This charm is already at its highest tier."]


def hit_rat(server, someone, charm, arena, damage=100):
    """Puts the charm on rats and hits one; returns its health after."""
    x, y, z = arena
    put(someone, charm, race(server, "Rat"))
    target = monster(server, "Rat", (x + 3, y, z))
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -%d, -%d, CONST_ME_NONE)"
               % (player_id(someone), target, damage, damage))
    health = server.lua("return Creature(%d):getHealth()" % target)
    server.lua("Creature(%d):remove()" % target)
    return health


def test_low_blow_without_critical_equipment(player, server, arena):
    client, someone = player
    # a critical hit of 10% extra damage
    assert hit_rat(server, someone, LOW_BLOW, arena) == 10000 - 110


def test_savage_blow(player, server, arena):
    client, someone = player
    someone.lua("""local c = Condition(CONDITION_ATTRIBUTES)
        c:setParameter(CONDITION_PARAM_TICKS, 60000)
        c:setParameter(CONDITION_PARAM_SPECIALSKILL_CRITICALHITCHANCE, 100)
        c:setParameter(CONDITION_PARAM_SPECIALSKILL_CRITICALHITAMOUNT, 50)
        player:addCondition(c)""")
    # the critical hit makes 150 of 100, and Savage Blow at 100% doubles that
    assert hit_rat(server, someone, SAVAGE_BLOW, arena) == 10000 - 300


@pytest.mark.parametrize("charm", [VAMPIRIC, VOIDS_CALL])
def test_leech_without_equipment(player, server, arena, charm):
    client, someone = player
    someone.lua("player:addHealth(-500) player:addMana(-500)")
    before = someone.lua("return {player:getHealth(), player:getMana()}")
    hit_rat(server, someone, charm, arena)
    after = someone.lua("return {player:getHealth(), player:getMana()}")
    # 100% of the damage
    assert after == ([before[0] + 100, before[1]] if charm == VAMPIRIC else [before[0], before[1] + 100])


def test_fatal_hold(player, server, arena):
    client, someone = player
    mark = client.mark()
    hit_rat(server, someone, FATAL_HOLD, arena)
    client.message("Your enemy is not able to flee now for 30 seconds. (fatal hold charm)", mark)


def test_gut(player, server, arena):
    client, someone = player
    x, y, z = arena
    assert server.lua("return {Charms.isCreatureProduct(ItemType('wolf paw')), "
                      "Charms.isCreatureProduct(ItemType(ITEM_GOLD_COIN)), "
                      "Charms.isCreatureProduct(ItemType('plate armor'))}") == [True, False, False]
    put(someone, GUT, race(server, "Wolf"))
    server.lua("""E2E.loot = {}
        E2E.createLootItem = E2E.createLootItem or Container.createLootItem
        Container.createLootItem = function(self, item)
            E2E.loot[ItemType(item.itemId):getName()] = item.chance
            return E2E.createLootItem(self, item)
        end""")
    try:
        wolf = monster(server, "Wolf", (x + 3, y, z), health=100)
        server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -1000, -1000, CONST_ME_NONE)"
                   % (player_id(someone), wolf))
        server.wait("return Creature(%d) == nil and E2E.loot['wolf paw'] ~= nil" % wolf)
        # Gut at 100% doubles the chance of the creature products
        assert server.lua("return E2E.loot['wolf paw']") == 2000
    finally:
        server.lua("Container.createLootItem = E2E.createLootItem")
