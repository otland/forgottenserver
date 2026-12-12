"""Game.withPlayer: changing a player who is offline from Lua, or the player who is online."""

from harness.server import quote


def balance(server, someone):
    return server.lua("""
        local resultId = db.storeQuery("SELECT `balance` FROM `players` WHERE `name` = " .. db.escapeString(%r))
        local balance = result.getNumber(resultId, "balance")
        result.free(resultId)
        return balance""" % someone.name)


def test_offline_player_is_saved(clients, character, server):
    someone = character()
    assert server.lua("""
        return Game.withPlayer(%s, function(player)
            assert(not player.teleportTo and not player.remove and not player.save)
            local parcel = Game.createItem(ITEM_PARCEL, 1)
            parcel:addItem(2597, 1)
            assert(player:getInbox():addItemEx(parcel, INDEX_WHEREEVER, FLAG_NOLIMIT) == RETURNVALUE_NOERROR)
            assert(player:getDepotChest(1, true):addItem(ITEM_GOLD_COIN, 25))
            player:setBankBalance(player:getBankBalance() + 500)
            player:setStorageValue(45001, 7)
        end)""" % quote(someone.name)) is True
    assert balance(server, someone) == 500

    client = clients(1)[0]
    client.login(someone)
    assert someone.lua("""
        local inbox = player:getInbox()
        local parcel = inbox:getItem(0)
        return {inbox:getSize(), parcel:getId() == ITEM_PARCEL, parcel:getItem(0):getId() == 2597,
            player:getDepotChest(1):getItem(0):getCount(), player:getBankBalance(), player:getStorageValue(45001)}
        """) == [1, True, True, 25, 500, 7]


def test_by_guid_and_name(character, server):
    someone = character()
    guid = server.lua("""
        local guid
        Game.withPlayer(%s, function(player) guid = player:getGuid() end)
        return guid""" % quote(someone.name))
    assert server.lua("""
        local name
        Game.withPlayer(%d, function(player) name = player:getName() end)
        return name""" % guid) == someone.name


def test_online_player_gets_the_live_object(player, server):
    client, someone = player
    assert server.lua("""
        return Game.withPlayer(%s, function(player)
            assert(player == Player(%s) and player:isPlayer())
            player:setBankBalance(321)
        end)""" % (quote(someone.name), quote(someone.name))) is True
    assert someone.lua("return player:getBankBalance()") == 321


def test_returning_false_skips_the_save(character, server):
    someone = character()
    assert server.lua("""
        return Game.withPlayer(%s, function(player)
            player:setBankBalance(999)
            return false
        end)""" % quote(someone.name)) is True
    assert balance(server, someone) == 0


def test_error_is_raised_without_saving(character, server):
    someone = character()
    assert server.lua("""
        local ok, err = pcall(Game.withPlayer, %s, function(player)
            player:setBankBalance(999)
            error("boom")
        end)
        return not ok and err:find("boom", 1, true) ~= nil""" % quote(someone.name))
    assert balance(server, someone) == 0


def test_kept_references_die_with_the_call(character, server):
    someone = character()
    # a stale copy kept by the script can not be used, or saved over a newer one, after the call
    assert server.lua("""
        local kept, inbox
        Game.withPlayer(%s, function(player) kept, inbox = player, player:getInbox() end)
        return kept:getName() == nil and kept:getBankBalance() == nil and inbox:getSize() == nil""" %
                      quote(someone.name))


def test_nested_call_for_the_same_player(character, server):
    someone, other = character(), character()
    assert server.lua("""
        local inner, err, otherName
        local outer = Game.withPlayer(%s, function(player)
            player:setBankBalance(100)
            inner, err = pcall(Game.withPlayer, %s, function(copy) copy:setBankBalance(200) end)
            Game.withPlayer(%s, function(o) otherName = o:getName() end)
        end)
        return outer and not inner and err:find("already loaded", 1, true) ~= nil and otherName == %s""" % (
        quote(someone.name), quote(someone.name), quote(other.name), quote(other.name)))
    assert balance(server, someone) == 100


def test_unknown_player_and_bad_arguments(server):
    assert server.lua("""
        local called = false
        local unknown = Game.withPlayer("Nobody Here At All", function() called = true end)
        local unknownGuid = Game.withPlayer(0x7fffffff, function() called = true end)
        local okType = pcall(Game.withPlayer, true, function() called = true end)
        local okCallback = pcall(Game.withPlayer, "Nobody Here At All", 5)
        return unknown == nil and unknownGuid == nil and not okType and not okCallback and not called""")
