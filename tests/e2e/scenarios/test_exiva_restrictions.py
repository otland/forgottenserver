"""Exiva restrictions: who may find a player with the Find Person spell, as chosen in the client's exiva options."""
import time

from harness.server import quote

PROTECTED = "currently protected from your spell"
# allow all, own guild, own party, VIP list, player whitelist, guild whitelist
ONLY = [False] * 6


def options(client, flags, players=(), removed_players=(), guilds=(), removed_guilds=()):
    """Sends the options as the client's dialog does, and returns the server's reply."""
    mark = client.mark()
    client.lua("g_game.sendExivaOptions(%s, %s, %s, %s, %s)" % (
        ", ".join("true" if flag else "false" for flag in flags),
        *("{%s}" % ", ".join(quote(name) for name in names)
          for names in (players, removed_players, guilds, removed_guilds))))
    return client.event("onReceiveExivaOptions", since=mark)


def exiva(client, target):
    """Casts Find Person on the target; returns the message it gives."""
    time.sleep(2.1)  # the spell's cooldown
    mark = client.mark()
    client.say('exiva "%s"' % target.name)
    return client.event("onTextMessage", lambda mode, message: target.name in message or PROTECTED in message,
                        since=mark)[1]


def test_button_and_options_on_login(two_players):
    (client, someone), _ = two_players
    assert client.lua("return g_game.canExivaOptions()")
    # nothing chosen yet: everyone may find the player
    assert someone.lua("return ExivaRestrictions.getFlags(player)") == 1


def test_only_whitelisted_players(two_players):
    (hidden_client, hidden), (seeker_client, seeker) = two_players
    reply = options(hidden_client, ONLY)
    assert list(reply[:6]) == ONLY
    assert PROTECTED in exiva(seeker_client, hidden)

    # the seeker is whitelisted; a name that doesn't exist is left out
    reply = options(hidden_client, ONLY[:4] + [True, False], players=[seeker.name, "Nobody Here"])
    assert list(reply[:6]) == ONLY[:4] + [True, False]
    assert list(reply[6]) == [seeker.name]
    assert "is standing next to you" in exiva(seeker_client, hidden)

    # removed again: the reply names who was removed
    reply = options(hidden_client, ONLY[:4] + [True, False], removed_players=[seeker.name])
    assert list(reply[6]) == [] and list(reply[7]) == [seeker.name]
    assert PROTECTED in exiva(seeker_client, hidden)


def test_party_and_vip_list(two_players, server):
    (hidden_client, hidden), (seeker_client, seeker) = two_players
    options(hidden_client, [False, False, True, True, False, False])
    assert PROTECTED in exiva(seeker_client, hidden)

    server.lua("local party = Party(Player(%s)) assert(party:addMember(Player(%s)))" % (quote(hidden.name),
                                                                                     quote(seeker.name)))
    assert "is standing next to you" in exiva(seeker_client, hidden)
    server.lua("Player(%s):getParty():disband()" % quote(hidden.name))
    assert PROTECTED in exiva(seeker_client, hidden)

    # on the VIP list of the hidden player's account
    hidden.lua("assert(db.query(('INSERT INTO `account_viplist` (`account_id`, `player_id`) VALUES (%%d, %%d)')"
               ":format(player:getAccountId(), Player(%s):getGuid())))" % quote(seeker.name))
    assert "is standing next to you" in exiva(seeker_client, hidden)


def test_guild_whitelist_and_own_guild(two_players, server):
    (hidden_client, hidden), (seeker_client, seeker) = two_players
    guild = "Exiva Seekers %d" % time.time_ns()
    server.lua("""
        local function sql(q) assert(db.query(q), q) end
        sql(('INSERT INTO `guilds` (`name`, `ownerid`, `creationdata`) SELECT %%s, `id`, 0 FROM `players` WHERE `name` = %%s')
            :format(db.escapeString(%s), db.escapeString(%s)))
        local id = db.lastInsertId()
        for _, name in ipairs({%s, %s}) do
            sql(('INSERT INTO `guild_membership` (`player_id`, `guild_id`, `rank_id`) SELECT p.`id`, %%d, r.`id` '
                .. 'FROM `players` p, `guild_ranks` r WHERE p.`name` = %%s AND r.`guild_id` = %%d AND r.`level` = 1')
                :format(id, db.escapeString(name), id))
        end""" % (quote(guild), quote(seeker.name), quote(seeker.name), quote(hidden.name)))
    # guild membership is loaded at login
    for client, someone in ((seeker_client, seeker), (hidden_client, hidden)):
        client.logout()
        client.login(someone)
    assert seeker.lua("return player:getGuild():getName()") == guild

    options(hidden_client, ONLY)
    assert PROTECTED in exiva(seeker_client, hidden)
    options(hidden_client, [False, True, False, False, False, False])
    assert "is standing next to you" in exiva(seeker_client, hidden)

    reply = options(hidden_client, ONLY[:5] + [True], guilds=[guild])
    assert list(reply[8]) == [guild]
    assert "is standing next to you" in exiva(seeker_client, hidden)


def test_kept_after_logout(two_players):
    (hidden_client, hidden), (seeker_client, seeker) = two_players
    options(hidden_client, ONLY[:4] + [True, False], players=[seeker.name])

    hidden_client.logout()
    mark = hidden_client.mark()
    hidden_client.login(hidden)
    reply = hidden_client.event("onReceiveExivaOptions", since=mark)
    assert list(reply[:6]) == ONLY[:4] + [True, False]
    assert list(reply[6]) == [seeker.name]


def test_config_key_is_registered(server):
    # without it, configKeys.EXIVA_RESTRICTIONS is nil and getBoolean reads another key
    assert server.lua("return configKeys.EXIVA_RESTRICTIONS ~= nil and "
                      "configManager.getBoolean(configKeys.EXIVA_RESTRICTIONS)") is True
