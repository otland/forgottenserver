"""House auctions, moving out and house transfers from the Cyclopedia. The client reads the house list and results
without showing them, so the tests check the houses on the server; a packet the client cannot read fails a test."""
LIST, BID, MOVE_OUT, TRANSFER, CANCEL_MOVE_OUT, CANCEL_TRANSFER, ACCEPT, REJECT = range(8)
BID_SUCCESS, BID_LOWER, BID_ONLY_ONE, BID_MONEY = 0, 1, 7, 17


def pick_houses(server, count):
    """Free houses of one town, by client id, and the town's name."""
    return server.lua("""
        local byTown = {}
        for _, house in ipairs(Game.getHouses()) do
            if house:getOwnerGuid() == 0 then
                local name = house:getTown():getName()
                byTown[name] = byTown[name] or {}
                table.insert(byTown[name], house:getId())
            end
        end
        for name, ids in pairs(byTown) do
            if #ids >= %d then
                table.sort(ids)
                local picked = {}
                for i = #ids - %d + 1, #ids do picked[#picked + 1] = House(ids[i]):getClientId() end
                return {name, picked}
            end
        end""" % (count, count))


def request(client, action, house=0, timestamp=0, value=0, name=""):
    client.lua("g_game.sendCyclopediaHouseAuction(%d, %d, %d, %d, %r)" % (action, house, timestamp, value, name))
    client.lua("return true")  # the server answered with the house list in between, or the client would have failed


def row(server, house):
    return server.lua("""
        local id
        for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then id = h:getId() end end
        local r = db.storeQuery("SELECT * FROM `houses` WHERE `id` = " .. id)
        local t = {}
        for _, c in ipairs({"owner", "bid", "bid_end", "last_bid", "highest_bidder", "move_out", "transfer_to",
                "transfer_price", "transfer_end", "transfer_accepted"}) do
            t[c] = result.getNumber(r, c)
        end
        result.free(r)
        return t""" % house)


def wait_row(server, house, check, what):
    import time
    deadline = time.time() + 5
    while time.time() < deadline:
        current = row(server, house)
        if check(current):
            return current
        time.sleep(0.1)
    raise AssertionError("%s: %s" % (what, row(server, house)))


def owner(server, house):
    return server.lua("for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then return h:getOwnerGuid() end end"
                      % house)


def end_now(server, house, columns):
    server.lua("""
        for _, h in ipairs(Game.getHouses()) do
            if h:getClientId() == %d then db.query("UPDATE `houses` SET %s WHERE `id` = " .. h:getId()) end
        end
        HouseAuction.process()""" % (house, ", ".join("`%s` = 1" % column for column in columns)))


def guid(someone):
    return someone.lua("return player:getGuid()")


def test_auction(two_players, server):
    (client_a, alice), (client_b, bob) = two_players
    town, (house, other) = pick_houses(server, 2)
    alice.lua("player:setBankBalance(5000)")
    bob.lua("player:setBankBalance(3000)")

    request(client_a, LIST, name=town)
    request(client_a, LIST)

    # the first bid sets the end of the auction; the price stays 0 until someone else bids
    request(client_a, BID, house, value=1000)
    first = wait_row(server, house, lambda r: r["highest_bidder"] == guid(alice), "alice's bid")
    assert first["bid"] == 1000 and first["last_bid"] == 0
    assert abs(first["bid_end"] - server.lua("return os.time()") - 7 * 24 * 3600) < 60

    # a lower bid raises the price to it, a higher one wins at one more than the old maximum
    request(client_b, BID, house, value=500)
    wait_row(server, house, lambda r: r["last_bid"] == 500 and r["highest_bidder"] == guid(alice), "bob's lower bid")
    request(client_b, BID, house, value=2000)
    wait_row(server, house, lambda r: r["highest_bidder"] == guid(bob) and r["bid"] == 2000 and r["last_bid"] == 1001,
             "bob's higher bid")
    request(client_b, LIST, name=town)  # with bob as the bidder
    request(client_a, LIST, name=town)  # with someone else as the bidder

    # one bid per character, and only with the money in the bank
    request(client_b, BID, other, value=100)
    request(client_a, BID, other, value=100000)
    assert row(server, other)["highest_bidder"] == 0

    end_now(server, house, ["bid_end"])
    assert owner(server, house) == guid(bob)
    assert bob.lua("return player:getBankBalance()") == 3000 - 1001
    assert alice.lua("return player:getBankBalance()") == 5000
    after = row(server, house)
    assert (after["highest_bidder"], after["bid"], after["last_bid"], after["bid_end"]) == (0, 0, 0, 0)

    # an owner cannot bid on another house
    request(client_b, BID, other, value=100)
    request(client_b, LIST)
    assert row(server, other)["highest_bidder"] == 0
    server.lua("for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then h:setOwnerGuid(0) end end" % house)


def test_move_out_and_transfer(two_players, server):
    (client_a, alice), (client_b, bob) = two_players
    town, (house,) = pick_houses(server, 1)
    server.lua("for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then h:setOwnerGuid(%d) end end"
               % (house, guid(alice)))
    later = server.lua("return os.time()") + 3 * 24 * 3600

    # moving out, cancelled and then carried out
    request(client_b, MOVE_OUT, house, timestamp=later)
    assert row(server, house)["move_out"] == 0
    request(client_a, MOVE_OUT, house, timestamp=later)
    wait_row(server, house, lambda r: r["move_out"] == later, "moving out")
    request(client_a, LIST)
    request(client_a, CANCEL_MOVE_OUT, house)
    wait_row(server, house, lambda r: r["move_out"] == 0, "cancelled moving out")

    # a transfer to bob, rejected
    request(client_a, TRANSFER, house, timestamp=later, value=700, name=bob.name)
    wait_row(server, house, lambda r: r["transfer_to"] == guid(bob) and r["transfer_price"] == 700, "the transfer")
    request(client_a, LIST)
    request(client_b, LIST)
    request(client_b, REJECT, house)
    wait_row(server, house, lambda r: r["transfer_to"] == 0, "the rejected transfer")

    # accepted only with the money, and carried out at its date
    request(client_a, TRANSFER, house, timestamp=later, value=700, name=bob.name)
    wait_row(server, house, lambda r: r["transfer_to"] == guid(bob), "the second transfer")
    bob.lua("player:setBankBalance(100)")
    request(client_b, ACCEPT, house)
    assert row(server, house)["transfer_accepted"] == 0
    bob.lua("player:setBankBalance(1000)")
    request(client_b, ACCEPT, house)
    wait_row(server, house, lambda r: r["transfer_accepted"] == 1, "the accepted transfer")
    request(client_b, LIST)
    alice.lua("player:setBankBalance(0)")
    end_now(server, house, ["transfer_end"])
    assert owner(server, house) == guid(bob)
    assert bob.lua("return player:getBankBalance()") == 300
    assert alice.lua("return player:getBankBalance()") == 700
    assert row(server, house)["transfer_to"] == 0

    # bob moves out at once
    request(client_b, MOVE_OUT, house, timestamp=1)
    wait_row(server, house, lambda r: r["move_out"] != 0, "bob moving out")
    end_now(server, house, ["move_out"])
    assert owner(server, house) == 0


def test_transfer_is_charged_when_offline(two_players, server):
    """The new owner pays and the old owner is paid at the date of the transfer, also when they are logged out."""
    (client_a, alice), (client_b, bob) = two_players
    town, (house,) = pick_houses(server, 1)
    server.lua("for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then h:setOwnerGuid(%d) end end"
               % (house, guid(alice)))
    alice.lua("player:setBankBalance(0)")
    bob.lua("player:setBankBalance(900)")
    later = server.lua("return os.time()") + 3600
    request(client_a, TRANSFER, house, timestamp=later, value=400, name=bob.name)
    wait_row(server, house, lambda r: r["transfer_to"] == guid(bob), "the transfer")
    request(client_b, ACCEPT, house)
    wait_row(server, house, lambda r: r["transfer_accepted"] == 1, "the accepted transfer")
    bob_guid, alice_guid = guid(bob), guid(alice)
    client_a.logout()
    client_b.logout()
    server.wait("return not Player(%r) and not Player(%r)" % (alice.name, bob.name))
    end_now(server, house, ["transfer_end"])
    assert owner(server, house) == bob_guid
    balances = server.lua("local r = db.storeQuery('SELECT `id`, `balance` FROM `players` WHERE `id` IN (%d, %d)') "
                          "local t = {} repeat t[tostring(result.getNumber(r, 'id'))] = result.getNumber(r, 'balance') "
                          "until not result.next(r) result.free(r) return t" % (alice_guid, bob_guid))
    assert balances == {str(alice_guid): 400, str(bob_guid): 500}
    server.lua("for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then h:setOwnerGuid(0) end end" % house)


def test_list_costs_one_query(two_players, server):
    """A list, and a bid with the list after it, read the database once and not once or twice per house."""
    (client_a, alice), (client_b, bob) = two_players
    town, (house, other) = pick_houses(server, 2)
    server.lua("for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then h:setOwnerGuid(%d) end end"
               % (other, guid(bob)))
    server.lua("""
        E2E_QUERIES = 0
        E2E_STORE_QUERY = E2E_STORE_QUERY or db.storeQuery
        db.storeQuery = function(...) E2E_QUERIES = E2E_QUERIES + 1 return E2E_STORE_QUERY(...) end""")
    try:
        import time
        request(client_a, LIST, name=town)
        server.wait("return E2E_QUERIES > 0")
        time.sleep(0.5)
        listed = server.lua("return E2E_QUERIES")
        request(client_a, LIST)
        server.wait("return E2E_QUERIES > %d" % listed)
        time.sleep(0.5)
        mine = server.lua("return E2E_QUERIES") - listed
    finally:
        server.lua("db.storeQuery = E2E_STORE_QUERY")
    assert server.lua("local n = 0 for _, h in ipairs(Game.getHouses()) do "
                      "if h:getTown():getName() == %r then n = n + 1 end end return n" % town) > 2
    assert (listed, mine) == (1, 1)
    server.lua("for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then h:setOwnerGuid(0) end end"
               % other)


def test_house_without_town(two_players, server):
    """A house whose town does not exist leaves the lists, bids on it and the rows of new houses working."""
    (client_a, alice), (client_b, bob) = two_players
    town, (house,) = pick_houses(server, 1)
    alice.lua("player:setBankBalance(5000)")
    server.lua("""
        E2E_GET_TOWN = E2E_GET_TOWN or House.getTown
        House.getTown = function(self)
            if self:getClientId() == %d then return nil end
            return E2E_GET_TOWN(self)
        end""" % house)
    try:
        request(client_a, LIST, name=town)
        request(client_a, BID, house, value=100)
        wait_row(server, house, lambda r: r["highest_bidder"] == guid(alice), "the bid")
        town_id = server.lua("""
            local id
            for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then id = h:getId() end end
            db.query("DELETE FROM `houses` WHERE `id` = " .. id)
            HouseAuction.addMissingHouses()
            local r = db.storeQuery("SELECT `town_id` FROM `houses` WHERE `id` = " .. id)
            local townId = r and result.getNumber(r, "town_id")
            if r then result.free(r) end
            return townId""" % house)
        assert town_id == 0
    finally:
        server.lua("House.getTown = E2E_GET_TOWN")


def set_owner(server, house, owner_guid):
    server.lua("for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then h:setOwnerGuid(%d) end end"
               % (house, owner_guid))


def test_no_second_house_at_the_end(two_players, server):
    """A winner or new owner who got another house in the meantime (say with !buyhouse) neither gets the house nor
    pays for it."""
    (client_a, alice), (client_b, bob) = two_players
    town, (house, other, third) = pick_houses(server, 3)
    alice.lua("player:setBankBalance(5000)")
    try:
        request(client_a, BID, house, value=1000)
        wait_row(server, house, lambda r: r["highest_bidder"] == guid(alice), "alice's bid")
        set_owner(server, other, guid(alice))
        end_now(server, house, ["bid_end"])
        assert owner(server, house) == 0
        assert alice.lua("return player:getBankBalance()") == 5000
        assert row(server, house)["highest_bidder"] == 0
        set_owner(server, other, 0)

        set_owner(server, house, guid(bob))
        later = server.lua("return os.time()") + 3600
        request(client_b, TRANSFER, house, timestamp=later, value=400, name=alice.name)
        wait_row(server, house, lambda r: r["transfer_to"] == guid(alice), "the transfer")
        request(client_a, ACCEPT, house)
        wait_row(server, house, lambda r: r["transfer_accepted"] == 1, "the accepted transfer")
        set_owner(server, third, guid(alice))
        end_now(server, house, ["transfer_end"])
        assert owner(server, house) == guid(bob)
        assert alice.lua("return player:getBankBalance()") == 5000
        assert row(server, house)["transfer_to"] == 0
    finally:
        for h in (house, other, third):
            set_owner(server, h, 0)


def test_no_bid_after_the_end(two_players, server):
    """Once the end of an auction has passed, bids are refused until the server settles it."""
    (client_a, alice), (client_b, bob) = two_players
    town, (house,) = pick_houses(server, 1)
    alice.lua("player:setBankBalance(5000)")
    bob.lua("player:setBankBalance(5000)")
    request(client_a, BID, house, value=1000)
    wait_row(server, house, lambda r: r["highest_bidder"] == guid(alice), "alice's bid")
    server.lua("""
        for _, h in ipairs(Game.getHouses()) do
            if h:getClientId() == %d then db.query("UPDATE `houses` SET `bid_end` = 1 WHERE `id` = " .. h:getId()) end
        end""" % house)
    request(client_b, BID, house, value=4000)
    request(client_b, BID, house, value=500)
    after = row(server, house)
    assert (after["highest_bidder"], after["bid"], after["last_bid"]) == (guid(alice), 1000, 0)
    server.lua("""
        for _, h in ipairs(Game.getHouses()) do
            if h:getClientId() == %d then
                db.query("UPDATE `houses` SET `bid_end` = 0, `highest_bidder` = 0, `bid` = 0, `last_bid` = 0 WHERE `id` = " .. h:getId())
            end
        end""" % house)


def test_list_sends_paid_until_of_the_house(two_players, server):
    """The list shows the date the rent is paid until as the server has it, not as last saved."""
    (client_a, alice), (client_b, bob) = two_players
    town, (house,) = pick_houses(server, 1)
    set_owner(server, house, guid(alice))
    paid_until = server.lua("return os.time()") + 12345
    server.lua("""
        for _, h in ipairs(Game.getHouses()) do if h:getClientId() == %d then h:setPaidUntil(%d) end end
        E2E_SENT = {}
        E2E_ADD_U32 = E2E_ADD_U32 or NetworkMessage.addU32
        NetworkMessage.addU32 = function(self, value) E2E_SENT[value] = true return E2E_ADD_U32(self, value) end"""
               % (house, paid_until))
    try:
        request(client_a, LIST)
        server.wait("return E2E_SENT[%d] == true" % paid_until)
    finally:
        server.lua("NetworkMessage.addU32 = E2E_ADD_U32")
        set_owner(server, house, 0)
