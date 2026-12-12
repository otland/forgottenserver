"""The tabs of the character page of the Cyclopedia."""
import pytest

from harness.server import quote

# CyclopediaCharacterInfoTypes of the client
RECENT_DEATHS, RECENT_PVP_KILLS, ITEM_SUMMARY, APPEARANCES, STORE_SUMMARY, TITLES = 3, 4, 6, 7, 8, 11


@pytest.fixture
def cyclopedia(player):
    """The client with its Cyclopedia open on the character page, which the client needs to show the tabs."""
    client, someone = player
    client.lua("modules.game_cyclopedia.show('character')")
    yield client, someone
    client.lua("modules.game_cyclopedia.hide()")


def request(client, kind, callback, *args):
    """Asks for a tab and returns what the client parsed, as its callback got it."""
    client.lua("E2ECyclopedia = nil connect(g_game, {%s = function(...) E2ECyclopedia = {...} end})" % callback)
    client.lua("g_game.requestCharacterInfo(0, %d%s)" % (kind, "".join(", %d" % arg for arg in args)))
    return client.wait("return E2ECyclopedia")


def add_death(server, victim, time, killer, is_player=0, most_damage="", most_damage_is_player=0, unjustified=0):
    server.lua("assert(db.query(%s))" % quote(
        "INSERT INTO `player_deaths` (`player_id`, `time`, `level`, `killed_by`, `is_player`, `mostdamage_by`, "
        "`mostdamage_is_player`, `unjustified`) SELECT `id`, %d, 100, '%s', %d, '%s', %d, %d FROM `players` "
        "WHERE `name` = '%s'" % (time, killer, is_player, most_damage, most_damage_is_player, unjustified, victim)))


def test_recent_deaths(cyclopedia, server):
    client, someone = cyclopedia
    add_death(server, someone.name, 1000, "Dragon")
    add_death(server, someone.name, 2000, "Dragon Lord", most_damage="Tester Zz", most_damage_is_player=1)
    deaths = request(client, RECENT_DEATHS, "onCyclopediaCharacterRecentDeaths", 23, 1)[0]
    assert [(death["timestamp"], death["cause"]) for death in deaths] == [
        (2000, "Died at Level 100 by a dragon lord and Tester Zz."),
        (1000, "Died at Level 100 by a dragon."),
    ]
    # one entry a page: the second page has the older death
    deaths = request(client, RECENT_DEATHS, "onCyclopediaCharacterRecentDeaths", 1, 2)[0]
    assert [death["timestamp"] for death in deaths] == [1000]


def test_recent_pvp_kills(cyclopedia, character, server):
    client, someone = cyclopedia
    victim = character(5, 5)
    add_death(server, victim.name, 3000, someone.name, is_player=1, unjustified=1)
    add_death(server, victim.name, 4000, "Rat", most_damage=someone.name, most_damage_is_player=1)
    kills = request(client, RECENT_PVP_KILLS, "onCyclopediaCharacterRecentKills", 23, 1)[0]
    # unjustified, then only assisted
    assert [(kill["timestamp"], kill["description"], kill["status"]) for kill in kills] == [
        (4000, "Killed %s at Level 100." % victim.name, 3),
        (3000, "Killed %s at Level 100." % victim.name, 1),
    ]


def test_item_summary(cyclopedia):
    client, someone = cyclopedia
    backpack = someone.give("backpack", slot=3)
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(ItemType('gold coin'):getId(), 37)")
    coin = someone.lua("return ItemType('gold coin'):getClientId()")
    someone.lua("assert(player:getInbox():addItem(ItemType('gold coin'):getId(), 5, INDEX_WHEREEVER, FLAG_NOLIMIT))")
    summary = request(client, ITEM_SUMMARY, "onUpdateCyclopediaCharacterItemSummary")[0]
    inventory = {item["itemId"]: item["amount"] for item in summary["inventory"]}
    assert inventory == {backpack: 1, coin: 37}
    assert {item["itemId"]: item["amount"] for item in summary["inbox"]} == {coin: 5}


def test_appearances(cyclopedia):
    client, someone = cyclopedia
    _, outfits, mounts, _ = request(client, APPEARANCES, "onParseCyclopediaCharacterAppearances")
    current = [outfit for outfit in outfits if outfit["isCurrent"] == 1000]
    assert [outfit["lookType"] for outfit in current] == [128]
    assert mounts == [] or mounts == {}


@pytest.mark.parametrize("kind", [STORE_SUMMARY, TITLES])
def test_tabs_without_content(cyclopedia, kind):
    client, _ = cyclopedia
    if kind == STORE_SUMMARY:
        assert request(client, kind, "onParseCyclopediaStoreSummary")
    else:
        # the client parses the titles without telling anybody, the test only sees that nothing went wrong
        client.lua("g_game.requestCharacterInfo(0, %d)" % kind)
        client.lua("return true")
