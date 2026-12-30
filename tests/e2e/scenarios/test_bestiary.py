"""The bestiary tracker."""


def watch_tracker(client):
    client.lua("E2ETracker = nil connect(g_game, {onParseCyclopediaTracker = function(kind, data) E2ETracker = data end})")


def tracker(client):
    """The creatures in the tracker as the client got them last: race id -> (kills, completed)."""
    data = client.wait("return E2ETracker")
    return {entry[0]: (entry[1], entry[5]) for entry in (data if isinstance(data, list) else [])}


def test_tracker(player, server, arena):
    client, someone = player
    x, y, z = arena
    race = someone.lua("return MonsterType('Rat'):getBestiaryInfo().raceId")
    assert race

    watch_tracker(client)
    client.lua("g_game.sendStatusTrackerBestiary(%d, true)" % race)
    assert tracker(client) == {race: (0, 0)}

    # killing one updates the tracker
    watch_tracker(client)
    rat = server.monster("Rat", x + 1, y, z, still=True)
    someone.lua("doTargetCombatHealth(player:getId(), Monster(%d), COMBAT_PHYSICALDAMAGE, -1000, -1000, CONST_ME_NONE)"
                % rat)
    assert tracker(client) == {race: (1, 0)}

    # it is kept over a new login
    client.logout()
    watch_tracker(client)
    client.login(someone)
    assert tracker(client) == {race: (1, 0)}

    watch_tracker(client)
    client.lua("g_game.sendStatusTrackerBestiary(%d, false)" % race)
    client.wait("return E2ETracker and #E2ETracker == 0")


def test_shared_kill_counts_once(two_players, server, arena):
    (_, a), (_, b) = two_players
    x, y, z = arena
    ids = [someone.lua("return player:getId()") for someone in (a, b)]
    raceId = server.lua("return MonsterType('Rat'):getBestiaryInfo().raceId")
    before = [someone.lua("return player:getBestiaryKills(%d)" % raceId) for someone in (a, b)]
    rat = server.lua("local m = Game.createMonster('Rat', Position(%d, %d, %d), false, true) m:setMaxHealth(1000) "
                     "m:setHealth(1000) return m:getId()" % (x + 2, y, z))
    # a does the most damage, b the last hit: the death runs onKill for both
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -900, -900, CONST_ME_NONE)" % (ids[0], rat))
    server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -500, -500, CONST_ME_NONE)" % (ids[1], rat))
    server.wait("return Creature(%d) == nil" % rat)
    after = [someone.lua("return player:getBestiaryKills(%d)" % raceId) for someone in (a, b)]
    assert [n - m for n, m in zip(after, before)] == [1, 1]
