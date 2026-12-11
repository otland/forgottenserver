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
