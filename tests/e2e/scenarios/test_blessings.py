"""Blessings: their charges, the status the client shows, the blessing dialog and what a death uses up."""

# the bits of the blessings in the packets to the client
ADVENTURER, TWIST_OF_FATE, SPIRITUAL_SHIELDING, HEART_OF_THE_MOUNTAIN = 1, 2, 32, 128

REGULAR = range(1, 6)  # BLESSING_SPIRITUAL_SHIELDING .. BLESSING_WISDOM_OF_SOLITUDE


def charges(server, someone):
    """The saved charges of a character that is offline, by blessing."""
    return server.lua("""
        local charges = {}
        local resultId = db.storeQuery("SELECT `blessing`, `charges` FROM `player_blessings` b JOIN `players` p "
            .. "ON p.`id` = b.`player_id` WHERE p.`name` = " .. db.escapeString(%r))
        if resultId then
            repeat
                charges[tostring(result.getNumber(resultId, "blessing"))] = result.getNumber(resultId, "charges")
            until not result.next(resultId)
            result.free(resultId)
        end
        return charges""" % someone.name) or {}


def history(server, someone):
    return server.lua("""
        local messages = {}
        local resultId = db.storeQuery("SELECT `message` FROM `player_blessings_history` h JOIN `players` p "
            .. "ON p.`id` = h.`player_id` WHERE p.`name` = " .. db.escapeString(%r) .. " ORDER BY h.`id`")
        if resultId then
            repeat messages[#messages + 1] = result.getString(resultId, "message") until not result.next(resultId)
            result.free(resultId)
        end
        return messages""" % someone.name) or []


def die(client, server, someone, killer=None):
    mark = client.mark()
    if killer:
        someone.lua("doTargetCombatHealth(Player(%r):getId(), player, COMBAT_PHYSICALDAMAGE, -100000, -100000, "
                    "CONST_ME_NONE)" % killer.name)
    else:
        someone.lua("player:addHealth(-player:getHealth())")
    client.event("onDeath", since=mark)
    server.wait("return not Player(%r)" % someone.name)
    client.lua("g_game.forceLogout()")
    client.logout()


def test_status_follows_the_charges(player):
    client, someone = player
    client.wait("return g_game.getLocalPlayer():getBlessings() == 0")
    someone.lua("player:addBlessing(BLESSING_SPIRITUAL_SHIELDING) player:addBlessing(BLESSING_HEART_OF_THE_MOUNTAIN, 2)")
    client.wait("return g_game.getLocalPlayer():getBlessings() == %d" % (SPIRITUAL_SHIELDING | HEART_OF_THE_MOUNTAIN))
    assert someone.lua("return {player:getBlessingCharges(BLESSING_HEART_OF_THE_MOUNTAIN), "
                       "player:getProtectingBlessings()}") == [2, 2]
    assert someone.lua("return player:removeBlessing(BLESSING_HEART_OF_THE_MOUNTAIN, 1)")
    assert someone.lua("return player:getBlessingCharges(BLESSING_HEART_OF_THE_MOUNTAIN)") == 1
    someone.lua("player:removeBlessing(BLESSING_HEART_OF_THE_MOUNTAIN)")
    client.wait("return g_game.getLocalPlayer():getBlessings() == %d" % SPIRITUAL_SHIELDING)
    assert not someone.lua("return player:addBlessing(9)")


def test_dialog(player, server):
    client, someone = player
    for blessing in REGULAR:
        someone.lua("player:addBlessing(%d)" % blessing)
    someone.lua("player:addBlessing(BLESSING_TWIST_OF_FATE, 3) player:addBlessingHistory('Test entry.')")
    server.wait("local r = db.storeQuery('SELECT 1 FROM `player_blessings_history` WHERE `player_id` = ' "
                ".. Player(%r):getGuid()) if r then result.free(r) return true end" % someone.name)
    client.lua("E2EBless = nil connect(g_game, {onUpdateBlessDialog = function(data) E2EBless = data end})")
    client.lua("modules.game_blessing.show()")  # as the button above the amulet slot does; it asks the server
    dialog = client.wait("return E2EBless")
    client.lua("modules.game_blessing.hide()")
    assert dialog["totalBless"] == 8
    assert [bless["playerBlessCount"] for bless in dialog["blesses"]] == [3, 1, 1, 1, 1, 1, 0, 0]
    # five blessings and no promotion: 5 * 8 less XP lost, and none of the equipment is lost
    assert (dialog["promotion"], dialog["pveExpLoss"], dialog["equipPvpLoss"], dialog["equipPveLoss"]) == (0, 40, 0, 0)
    assert [log["historyMessage"] for log in dialog["logs"]] == ["Test entry."]


def test_pve_death_uses_a_charge_of_each(player, server):
    client, someone = player
    for blessing in REGULAR:
        someone.lua("player:addBlessing(%d, 2)" % blessing)
    someone.lua("player:addBlessing(BLESSING_TWIST_OF_FATE)")
    die(client, server, someone)
    assert charges(server, someone) == {**{str(blessing): 1 for blessing in REGULAR}, "6": 1}
    assert any("Died and used a charge of" in message and "Twist of Fate" not in message
               for message in _wait_history(server, someone))


def _wait_history(server, someone):
    server.wait("local r = db.storeQuery('SELECT 1 FROM `player_blessings_history` h JOIN `players` p ON "
                "p.`id` = h.`player_id` WHERE p.`name` = ' .. db.escapeString(%r)) "
                "if r then result.free(r) return true end" % someone.name)
    return history(server, someone)


def test_pvp_death_uses_twist_of_fate(two_players, server):
    (client, victim), (_, killer) = two_players
    for blessing in REGULAR:
        victim.lua("player:addBlessing(%d)" % blessing)
    victim.lua("player:addBlessing(BLESSING_TWIST_OF_FATE)")
    die(client, server, victim, killer=killer)
    assert charges(server, victim) == {str(blessing): 1 for blessing in REGULAR}
    assert _wait_history(server, victim) == ["Died and used a charge of Twist of Fate."]


def test_adventurers_blessing(clients, character, server):
    someone = character(level=8, experience=4200)
    client = clients(1)[0]
    client.login(someone)
    client.wait("return g_game.getLocalPlayer():getBlessings() == %d" % ADVENTURER)
    assert someone.lua("return {player:hasAdventurersBlessing(), player:getProtectingBlessings(), "
                       "player:getLossPercent()}") == [True, 7, 0]
    someone.lua("player:addBlessing(BLESSING_SPIRITUAL_SHIELDING)")
    die(client, server, someone)
    assert charges(server, someone) == {"1": 1}


def test_prices(server):
    assert server.lua("return {Blessings.getPrice(20), Blessings.getPrice(100), Blessings.getPrice(200), "
                      "Blessings.getPrice(100, true), Blessings.getPvpPrice(300)}") == [2000, 16000, 26000, 20800, 50000]


def test_npc_sells_the_missing_regular_blessings(player, server, arena):
    client, someone = player
    x, y, z = arena
    someone.lua("player:setBankBalance(1000000) player:addBlessing(BLESSING_SPIRITUAL_SHIELDING)")
    npc = server.npc("Alice", x + 2, y, z)
    client.wait("return g_map.getCreatureById(%d)" % npc)
    mark = client.mark()
    client.say("hi")
    client.heard(someone.name, mark)
    # four missing at level 100: 4 * 16000 * 1.1
    mark = client.mark()
    client.lua("g_game.talkChannel(MessageModes.NpcTo, 0, 'all blessings')")
    client.heard("70400 gold", mark)
    mark = client.mark()
    client.lua("g_game.talkChannel(MessageModes.NpcTo, 0, 'yes')")
    client.heard("blessed", mark)
    assert someone.lua("return {player:getProtectingBlessings(), player:getBlessingCharges(1), "
                       "player:getBankBalance()}") == [5, 1, 1000000 - 70400]
