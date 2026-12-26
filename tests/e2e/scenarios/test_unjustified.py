"""Unjustified kills: the red skull by day, week and month, the unjustified points window, and revenge."""
import pytest

from harness.server import quote

SKULL_WHITE, SKULL_RED, SKULL_ORANGE = 3, 4, 6


@pytest.fixture(autouse=True)
def kick_killers(server):
    """A killer stays in the game while its fight lasts, after its client has left: kick it, so later tests find
    nobody online."""
    yield
    server.lua("for _, player in ipairs(Game.getPlayers()) do player:remove() end")
    server.wait("return Game.getPlayerCount() == 0")


def add_old_kills(server, killer, target, count, seconds_ago=3600):
    for _ in range(count):
        server.lua("assert(db.query(%s))" % quote(
            "INSERT INTO `player_unjustified_kills` (`player_id`, `target_id`, `time`) SELECT k.`id`, t.`id`, "
            "UNIX_TIMESTAMP() - %d FROM `players` k, `players` t WHERE k.`name` = '%s' AND t.`name` = '%s'"
            % (seconds_ago, killer, target)))


def kill(server, killer, victim, victim_client):
    """The killer attacks the victim and kills it, as a player would."""
    mark = victim_client.mark()
    victim.lua("doTargetCombatHealth(Player(%s):getId(), player, COMBAT_PHYSICALDAMAGE, -10, -10, CONST_ME_NONE)"
               % quote(killer.name))
    victim.lua("doTargetCombatHealth(Player(%s):getId(), player, COMBAT_PHYSICALDAMAGE, -100000, -100000, "
               "CONST_ME_NONE)" % quote(killer.name))
    victim_client.event("onDeath", since=mark)
    server.wait("return not Player(%s)" % quote(victim.name))
    victim_client.lua("g_game.forceLogout()")
    victim_client.logout()


def unjustified_rows(server, killer):
    return server.lua("local r = db.storeQuery(%s) local n = result.getNumber(r, 'n') result.free(r) return n" % quote(
        "SELECT COUNT(*) AS n FROM `player_unjustified_kills` k JOIN `players` p ON p.`id` = k.`player_id` "
        "WHERE p.`name` = '%s' AND k.`avenged` = 0" % killer.name))


def test_red_skull_and_window(two_players, server):
    (killer_client, killer), (victim_client, victim) = two_players
    # two kills earlier today: the third gives the red skull
    add_old_kills(server, killer.name, victim.name, 2)
    kill(server, killer, victim, victim_client)

    assert unjustified_rows(server, killer) == 3
    skull, seconds = killer.lua("return {player:getSkull(), player:getSkullTime()}")
    assert skull == SKULL_RED and 30 * 24 * 60 * 60 - 5 <= seconds <= 30 * 24 * 60 * 60  # it counts down each second
    # with a red skull the window counts towards the black one: 6 a day, 10 a week, 20 a month
    points = killer_client.wait("local p = g_game.getUnjustifiedPoints() return p.skullTime > 0 and p")
    assert (points["killsDay"], points["killsDayRemaining"], points["killsWeekRemaining"],
            points["killsMonthRemaining"], points["skullTime"]) == (50, 3, 7, 17, 30)


def test_revenge(two_players, server):
    (killer_client, killer), (victim_client, victim) = two_players
    kill(server, killer, victim, victim_client)
    assert killer.lua("return player:getSkull()") == SKULL_WHITE

    # the victim sees its killer with an orange skull, and can kill it without it being unjustified
    victim_client.login(victim)
    victim.lua("local p = Player(%s):getPosition() player:teleportTo(Position(p.x + 1, p.y, p.z))" % quote(killer.name))
    # the fight of the killer ends: it loses the white skull, and attacking it would make the victim the aggressor
    killer.lua("player:removeCondition(CONDITION_INFIGHT, CONDITIONID_DEFAULT, 0, true)")
    assert killer.lua("return player:getSkull()") == 0
    killer_id = killer.lua("return player:getId()")
    victim_client.wait("local c = g_map.getCreatureById(%d) return c and c:getSkull() == %d" % (killer_id, SKULL_ORANGE))

    mark = killer_client.mark()
    killer.lua("doTargetCombatHealth(Player(%s):getId(), player, COMBAT_PHYSICALDAMAGE, -10, -10, CONST_ME_NONE)"
               % quote(victim.name))
    assert victim.lua("return player:getSkull()") != SKULL_WHITE
    killer.lua("doTargetCombatHealth(Player(%s):getId(), player, COMBAT_PHYSICALDAMAGE, -100000, -100000, "
               "CONST_ME_NONE)" % quote(victim.name))
    killer_client.event("onDeath", since=mark)
    server.wait("return not Player(%s)" % quote(killer.name))

    assert unjustified_rows(server, victim) == 0
    assert unjustified_rows(server, killer) == 0  # the kill is avenged
    assert victim.lua("return player:getRevengeKills(%d)" % server.lua(
        "local r = db.storeQuery(%s) local id = result.getNumber(r, 'id') result.free(r) return id"
        % quote("SELECT `id` FROM `players` WHERE `name` = '%s'" % killer.name))) == 0
    killer_client.lua("g_game.forceLogout()")
