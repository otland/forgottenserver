"""Guilds handed to Lua are released again: the server reports no leak at shutdown."""
import time

from harness.server import quote


def test_guild_from_lua_is_released(player, server):
    client, someone = player
    name = "Userdata Guild %d" % time.time_ns()
    server.lua("""
        local function sql(q) assert(db.query(q), q) end
        sql(('INSERT INTO `guilds` (`name`, `ownerid`, `creationdata`) SELECT %%s, `id`, 0 FROM `players` WHERE `name` = %%s')
            :format(db.escapeString(%s), db.escapeString(%s)))
        local id = db.lastInsertId()
        sql(('INSERT INTO `guild_membership` (`player_id`, `guild_id`, `rank_id`) SELECT p.`id`, %%d, r.`id` '
            .. 'FROM `players` p, `guild_ranks` r WHERE p.`name` = %%s AND r.`guild_id` = %%d AND r.`level` = 3')
            :format(id, db.escapeString(%s), id))""" % (quote(name), quote(someone.name), quote(someone.name)))
    # guild membership is loaded at login
    client.logout()
    client.login(someone)

    guild_id = someone.lua("return player:getGuild():getId()")
    assert someone.lua("return Guild(%d):getName()" % guild_id) == name
    assert someone.lua("return player:getGuild() == Guild(%d)" % guild_id)
    server.lua("collectgarbage()")

    # once the last member logs out the guild is unloaded, and nothing in Lua still holds it
    client.logout()
    server.wait("return not Guild(%d)" % guild_id)
