"""Hunting tasks in the prey window: the task lists, choosing a creature, the kills, claiming the points, rerolls,
upgraded tasks and locked slots. The client has no buttons for them at 13.10, so the tests send its requests."""
from harness.server import quote

ACTIVE, COMPLETED, INACTIVE, SELECTION, LIST_SELECTION = 4, 5, 1, 2, 3
LIST_REROLL, RARITY_REROLL, LIST_ALL_CARDS, SELECT, CANCEL, CLAIM = 0, 1, 2, 3, 4, 5
TASK_HUNTING = 50  # the client's resource type of the points


def task(someone, slot):
    return someone.lua("return PreyTasks.getSlot(player, %d)" % slot)


def request(client, slot, action, race_id=0, upgrade=False):
    """Sends the prey window's hunting task request, as the client would."""
    client.lua("local m = OutputMessage.create() m:addU8(0xBA) m:addU8(%d) m:addU8(%d) m:addU8(%d) m:addU16(%d) "
               "g_game.getProtocolGame():send(m)" % (slot - 1, action, 1 if upgrade else 0, race_id))


def changed(someone, slot, check):
    someone.server.wait("local data = PreyTasks.getSlot(Player(%s), %d) return %s"
                        % (quote(someone.name), slot, check))
    return task(someone, slot)


def kill(someone, name, position):
    creature = someone.lua("local m = Game.createMonster(%s, Position(%d, %d, %d), false, true) "
                           "doTargetCombatHealth(player:getId(), m:getId(), COMBAT_PHYSICALDAMAGE, -100000, -100000, "
                           "CONST_ME_NONE) return m:getId()" % (quote(name), *position))
    someone.server.wait("return Creature(%d) == nil" % creature)


def test_tasks_at_login(player, server):
    client, someone = player
    for slot in (1, 2):
        data = task(someone, slot)
        assert data["state"] == SELECTION and len(data["list"]) == 9 and 1 <= data["rarity"] <= 5
    # the lists of the slots don't share creatures
    assert not set(task(someone, 1)["list"]) & set(task(someone, 2)["list"])

    mark = client.mark()
    someone.lua("PreyTasks.addPoints(player, 15)")
    client.event("onResourcesBalanceChange", lambda value, old, kind: kind == TASK_HUNTING and value == 15, since=mark)


def test_hunt_and_claim(player, server, arena):
    client, someone = player
    x, y, z = arena
    race_id = task(someone, 1)["list"][0]
    name = server.lua("return MonsterType(%d):getName()" % race_id)

    request(client, 1, SELECT, race_id)
    data = changed(someone, 1, "data.state == %d" % ACTIVE)
    assert data["raceId"] == race_id and data["kills"] == 0 and not data["upgrade"]
    required = someone.lua("return PreyTasks.getRequiredKills(PreyTasks.getSlot(player, 1))")
    assert required in (25, 100, 400)

    # not yet completed
    mark = client.mark()
    request(client, 1, CLAIM)
    client.message("Your hunting task is not completed yet.", mark)

    kill(someone, name, (x + 1, y, z))
    assert task(someone, 1)["kills"] == 1
    someone.lua("player:setStorageValue(PlayerStorageKeys.preyTaskBase + 20 + 4, %d)" % (required - 1))
    mark = client.mark()
    kill(someone, name, (x + 1, y, z))
    assert task(someone, 1)["state"] == COMPLETED
    client.message("You completed your hunting task of %s." % name, mark)

    points = someone.lua("local data = PreyTasks.getSlot(player, 1) return PreyTasks.getOption(data)[2]")
    mark = client.mark()
    request(client, 1, CLAIM)
    data = changed(someone, 1, "data.state == %d" % INACTIVE)
    earned = someone.lua("return PreyTasks.getPoints(player)")
    assert earned in (points, (points * 3 + 1) // 2, points * 2)
    client.event("onResourcesBalanceChange", lambda value, old, kind: kind == TASK_HUNTING and value == earned,
                 since=mark)

    # a new task only after a while
    mark = client.mark()
    request(client, 1, LIST_REROLL)
    client.message("You have to wait", mark)
    someone.lua("player:setStorageValue(PlayerStorageKeys.preyTaskBase + 20 + 6, os.time() - 1) PreyTasks.sendSlot(player, 1)")
    assert task(someone, 1)["state"] == SELECTION


def test_upgraded_task(player, server):
    client, someone = player
    race_id = task(someone, 1)["list"][0]
    mastery = server.lua("return MonsterType(%d):bestiaryInfo().mastery" % race_id)

    def reselect():
        someone.lua("local data = PreyTasks.getSlot(player, 1) data.state = 2 data.raceId = 0 data.list = {%d} "
                    "PreyTasks.saveSlot(player, 1, data)" % race_id)
        request(client, 1, SELECT, race_id, upgrade=True)
        return changed(someone, 1, "data.state == %d" % ACTIVE)

    # only with the creature's bestiary completed
    assert not reselect()["upgrade"]
    someone.lua("player:setBestiaryKills(%d, %d)" % (race_id, mastery))
    assert reselect()["upgrade"]
    option = someone.lua("return PreyTasks.getOption(PreyTasks.getSlot(player, 1))")
    assert someone.lua("return PreyTasks.getRequiredKills(PreyTasks.getSlot(player, 1))") == option[2] == 2 * option[0]


def test_rerolls_and_cancel(player, server):
    client, someone = player
    level = someone.lua("return player:getLevel()")
    someone.lua("player:setBankBalance(%d) player:setStorageValue(PlayerStorageKeys.preyWildcards, 6)" % (level * 200 * 2))
    before = task(someone, 1)

    # the first list reroll of the day costs gold
    request(client, 1, LIST_REROLL)
    data = changed(someone, 1, "data.list[1] ~= %d or data.list[2] ~= %d" % (before["list"][0], before["list"][1]))
    assert data["state"] == SELECTION and len(data["list"]) == 9
    assert someone.lua("return player:getBankBalance()") == level * 200

    # a new rarity for a wildcard, but not at the highest rarity
    someone.lua("local data = PreyTasks.getSlot(player, 1) data.rarity = 5 PreyTasks.saveSlot(player, 1, data)")
    mark = client.mark()
    request(client, 1, RARITY_REROLL)
    client.message("This hunting task already has the highest rarity.", mark)
    assert someone.lua("return Prey.getWildcards(player)") == 6
    someone.lua("local data = PreyTasks.getSlot(player, 1) data.rarity = 1 PreyTasks.saveSlot(player, 1, data)")
    request(client, 1, RARITY_REROLL)
    someone.server.wait("return Prey.getWildcards(Player(%s)) == 5" % quote(someone.name))

    # all creatures for five wildcards
    request(client, 1, LIST_ALL_CARDS)
    changed(someone, 1, "data.state == %d" % LIST_SELECTION)
    assert someone.lua("return Prey.getWildcards(player)") == 0
    race_id = server.lua("return Prey.getRaceIds()[1]")
    request(client, 1, SELECT, race_id)
    assert changed(someone, 1, "data.state == %d" % ACTIVE)["raceId"] == race_id

    # the same creature can't be in two tasks
    other = task(someone, 2)
    someone.lua("local data = PreyTasks.getSlot(player, 2) data.list[1] = %d PreyTasks.saveSlot(player, 2, data)" % race_id)
    mark = client.mark()
    request(client, 2, SELECT, race_id)
    client.message("This creature is already selected in another slot.", mark)
    assert task(someone, 2)["state"] == other["state"]

    # cancelling costs gold too
    request(client, 1, CANCEL)
    changed(someone, 1, "data.state == %d" % SELECTION)
    assert someone.lua("return player:getBankBalance()") == 0
    mark = client.mark()
    request(client, 1, SELECT, task(someone, 1)["list"][0])
    changed(someone, 1, "data.state == %d" % ACTIVE)
    request(client, 1, CANCEL)
    client.message("You do not have enough money to cancel your hunting task.", mark)


def test_locked_slot(player, server):
    client, someone = player
    mark = client.mark()
    request(client, 3, LIST_REROLL)
    client.message("This hunting task slot is locked.", mark)


def test_unlock_third_slot(player, server):
    client, someone = player
    # records the hunting task slots sent to the player while the third slot is unlocked
    sent = someone.lua("local sent, send = {}, PreyTasks.sendSlot "
                       "PreyTasks.sendSlot = function(p, s) sent[#sent + 1] = s return send(p, s) end "
                       "local ok, err = pcall(Prey.unlockThirdSlot, player) PreyTasks.sendSlot = send "
                       "assert(ok, err) return sent")
    assert sent == [3]
    request(client, 3, LIST_REROLL)
    changed(someone, 3, "data.freeRerollAt > os.time()")
