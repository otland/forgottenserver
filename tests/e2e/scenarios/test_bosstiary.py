"""The bosstiary: the kills of bosses, boss points for their levels, the boss slots and their loot bonus, and the
boosted boss."""
from harness.server import quote

NEMESIS = 2


def race(server, name):
    return server.lua("return Bosstiary.bosses[%s].raceId" % quote(name))


def bosses(client):
    mark = client.mark()
    client.lua("g_game.requestBosstiaryInfo()")
    return {boss["raceId"]: boss for boss in client.event("onParseSendBosstiary", since=mark)[0]}


def slots(client):
    mark = client.mark()
    client.lua("g_game.requestBossSlootInfo()")
    return client.event("onParseBosstiarySlots", since=mark)[0]


def set_slot(client, slot, race_id):
    mark = client.mark()
    client.lua("g_game.requestBossSlotAction(%d, %d)" % (slot, race_id))
    return client.event("onParseBosstiarySlots", since=mark)[0]


def kill(server, attackers, name, position):
    """Every attacker hits a new boss, and the last one kills it."""
    boss = server.lua("return Game.createMonster(%s, Position(%d, %d, %d), false, true):getId()" % (quote(name), *position))
    for attacker in attackers:
        server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -1, -1, CONST_ME_NONE)"
                   % (attacker.lua("return player:getId()"), boss))
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -100000000, -100000000, CONST_ME_NONE)"
               % (attackers[-1].lua("return player:getId()"), boss))
    server.wait("return Creature(%d) == nil" % boss)


def test_bosstiary_list(player, server):
    client, someone = player
    trolliver = race(server, "Big Boss Trolliver")
    listed = bosses(client)
    assert listed[trolliver]["category"] == NEMESIS and listed[trolliver]["kills"] == 0
    assert len(listed) == server.lua("local n = 0 for _ in pairs(Bosstiary.getRaces()) do n = n + 1 end return n")
    someone.lua("player:setStorageValue(PlayerStorageKeys.bosstiaryKillsBase + %d, 4)" % trolliver)
    assert bosses(client)[trolliver]["kills"] == 4


def test_kills_and_points(two_players, server, arena):
    (client, someone), (_, other) = two_players
    x, y, z = arena
    trolliver = race(server, "Big Boss Trolliver")

    # everyone who fought the boss gets the kill; a nemesis reaches prowess with the first kill
    mark = client.mark()
    kill(server, [other, someone], "Big Boss Trolliver", (x + 2, y + 2, z))
    for fighter in (someone, other):
        assert fighter.lua("return Bosstiary.getKills(player, %d)" % trolliver) == 1
        assert fighter.lua("return Bosstiary.getPoints(player)") == 10
    client.message("You unlocked a new level of Big Boss Trolliver in the bosstiary and got 10 boss points.", mark)

    # expertise at 3 kills, mastery at 5
    for _ in range(4):
        kill(server, [someone], "Big Boss Trolliver", (x + 2, y + 2, z))
    assert someone.lua("return Bosstiary.getLevel(player, %d)" % trolliver) == 3
    assert someone.lua("return Bosstiary.getPoints(player)") == 10 + 30 + 60
    assert bosses(client)[trolliver]["kills"] == 5


def test_slots(player, server):
    client, someone = player
    trolliver, queen = race(server, "Big Boss Trolliver"), race(server, "Rotworm Queen")
    boosted = server.lua("return Bosstiary.getBoostedRace()")

    # the first slot opens with the first boss at prowess, the second with 1500 boss points
    data = slots(client)
    assert not data["isSlotOneUnlocked"] and not data["isSlotTwoUnlocked"] and data["bossIdSlotTwo"] == 1500
    someone.lua("Bosstiary.addKills(player, %d, 1) Bosstiary.addKills(player, %d, 1)" % (trolliver, queen))
    data = slots(client)
    assert data["isSlotOneUnlocked"] and data["bossIdSlotOne"] == 0 and not data["isSlotTwoUnlocked"]
    assert data["playerPoints"] == 20 and data["currentBonus"] == 27 and data["totalPointsNextBonus"] == 30
    assert {boss["bossId"] for boss in data["bossesUnlockedData"]} == {trolliver, queen}

    # the boosted boss of the day
    assert data["boostedBossId"] == boosted
    assert data["todaySlotData"]["lootBonus"] == 250 and data["todaySlotData"]["killBonus"] == 3

    data = set_slot(client, 1, trolliver)
    assert data["bossIdSlotOne"] == trolliver and data["slotOneData"]["lootBonus"] == 27
    assert [boss["bossId"] for boss in data["bossesUnlockedData"]] == [queen]
    assert someone.lua("return Bosstiary.getSlot(player, 1)") == trolliver

    # a locked slot and a boss without prowess can't be used
    mark = client.mark()
    client.lua("g_game.requestBossSlotAction(2, %d)" % queen)
    client.message("This slot is locked.", mark)
    someone.lua("player:setStorageValue(PlayerStorageKeys.bosstiaryPoints, 1500)")
    mark = client.mark()
    client.lua("g_game.requestBossSlotAction(2, %d)" % race(server, "Dracola"))
    client.message("You have to unlock this boss first.", mark)
    assert set_slot(client, 2, queen)["bossIdSlotTwo"] == queen

    # taking a boss out is free twice a day, then costs gold
    assert set_slot(client, 2, 0)["bossIdSlotTwo"] == 0
    data = set_slot(client, 1, 0)
    assert data["bossIdSlotOne"] == 0
    data = set_slot(client, 1, trolliver)
    assert data["slotOneData"]["removePrice"] == 100000
    someone.lua("player:setBankBalance(0)")
    mark = client.mark()
    client.lua("g_game.requestBossSlotAction(1, 0)")
    client.message("You don't have enough money.", mark)
    assert someone.lua("return Bosstiary.getSlot(player, 1)") == trolliver
    someone.lua("player:setBankBalance(150000)")
    assert set_slot(client, 1, 0)["bossIdSlotOne"] == 0
    assert someone.lua("return player:getBankBalance()") == 50000


def test_loot_bonus(player, server):
    client, someone = player
    trolliver, queen = race(server, "Big Boss Trolliver"), race(server, "Rotworm Queen")
    boosted = server.lua("return Bosstiary.getRaces()[Bosstiary.getBoostedRace()].name")

    def rolls(name):
        return {someone.lua("return Bosstiary.getLootRolls(player, MonsterType(%s))" % quote(name)) for _ in range(30)}

    # 1250 points are a loot bonus of 100%, twice the loot, and mastery adds 25%
    someone.lua("Bosstiary.addKills(player, %d, 1) player:setStorageValue(PlayerStorageKeys.bosstiaryPoints, 1250) "
                "player:setStorageValue(PlayerStorageKeys.bosstiarySlotOne, %d)" % (trolliver, trolliver))
    assert someone.lua("return Bosstiary.getLootBonus(1250)") == 100
    assert rolls("Big Boss Trolliver") == {2}
    assert rolls("Rotworm Queen") == {1}
    someone.lua("Bosstiary.addKills(player, %d, 4) player:setStorageValue(PlayerStorageKeys.bosstiaryPoints, 1250)"
                % trolliver)
    assert someone.lua("return Bosstiary.getSlotLootBonus(player, %d)" % trolliver) == 125
    assert rolls("Big Boss Trolliver") <= {2, 3}
    # the boosted boss: 250%
    assert rolls(boosted) <= {3, 4}
    # bosses that aren't in the bosstiary and offline players get the normal loot
    assert someone.lua("return Bosstiary.getLootRolls(nil, MonsterType('Big Boss Trolliver'))") == 1


def test_names_in_any_case(player, server, arena):
    """The monster's own name may be spelled with other capitals than the list's, like "mad mage" for Mad Mage."""
    client, someone = player
    x, y, z = arena
    assert server.lua("for name in pairs(Bosstiary.bosses) do local monsterType = MonsterType(name) "
                      "if not monsterType or not Bosstiary.getBoss(monsterType) then return name end end "
                      "return true") is True
    mad_mage = race(server, "Mad Mage")
    assert server.lua("return MonsterType('Mad Mage'):getName()") == "mad mage"
    kill(server, [someone], "Mad Mage", (x + 2, y + 2, z))
    assert someone.lua("return Bosstiary.getKills(player, %d)" % mad_mage) == 1


def test_loot_bonus_in_corpse(player, server, arena):
    """A boss without the reward chest gets the loot bonus in its corpse."""
    client, someone = player
    x, y, z = arena
    knight = race(server, "Black Knight")
    assert server.lua("return MonsterType('Black Knight'):isBoss()") is False
    someone.lua("Bosstiary.addKills(player, %d, 25) player:setStorageValue(PlayerStorageKeys.bosstiaryPoints, 1250) "
                "player:setStorageValue(PlayerStorageKeys.bosstiarySlotOne, %d)" % (knight, knight))
    server.lua("E2E_lootRolls = {} local getLootRolls = Bosstiary.getLootRolls "
               "E2E_getLootRolls = getLootRolls "
               "Bosstiary.getLootRolls = function(player, monsterType) "
               "local rolls = getLootRolls(player, monsterType) "
               "E2E_lootRolls[#E2E_lootRolls + 1] = {player and player:getName(), monsterType:getName(), rolls} "
               "return rolls end")
    try:
        kill(server, [someone], "Black Knight", (x + 2, y + 2, z))
        rolls = server.lua("local r = E2E_lootRolls[#E2E_lootRolls] return r and table.concat({r[1], r[2], r[3]}, ',')")
    finally:
        server.lua("Bosstiary.getLootRolls = E2E_getLootRolls")
    assert rolls == "%s,Black Knight,2" % someone.lua("return player:getName()")
