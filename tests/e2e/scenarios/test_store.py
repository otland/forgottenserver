"""The in-game store: coins, categories and offers, purchases, the history and coin transfers."""
import pytest

from harness.server import quote

GREAT_HEALTH_POTION, SUDDEN_DEATH_RUNE = 7591, 2268
COIN_NORMAL = 90  # the client's resource type of the coins


def store_module(pool, action):
    for client in pool:
        if client.process.poll() is None:
            client.lua("local m = g_modules.getModule('game_store') if m and m:isLoaded() == %s then m:%s() end"
                       % ("true" if action == "unload" else "false", action))


@pytest.fixture(autouse=True)
def no_store_windows(pool):
    """The client's store windows and message boxes would stay open and take the keyboard from later tests."""
    store_module(pool, "unload")
    yield
    store_module(pool, "unload")


@pytest.fixture(scope="module", autouse=True)
def store_window_back(pool):
    yield
    store_module(pool, "load")


def offer(server, name, count=None):
    """The id of the first offer of the catalogue with the name (and count)."""
    return server.lua("for _, c in ipairs(StoreCatalogue) do for _, o in ipairs(c.offers or {}) do "
                      "if o.name == %s and (%s == nil or o.count == %s) then return o.id end end end"
                      % (quote(name), count or "nil", count or "nil"))


def coins(someone):
    return someone.lua("return player:getCoins()")


def buy(client, offer_id):
    client.lua("g_game.buyStoreOffer(%d, 0, '', 0, '')" % offer_id)


def bought(client, offer_id):
    """Buys the offer and returns the message of the purchase."""
    mark = client.mark()
    buy(client, offer_id)
    return client.event("onParseStoreGetPurchaseStatus", since=mark)[0]


def refused(client, offer_id):
    """Tries to buy the offer and returns the error."""
    mark = client.mark()
    buy(client, offer_id)
    return client.event("onParseStoreError", since=mark)[0]


def category(client, name):
    mark = client.mark()
    client.lua("g_game.requestStoreOffers(%s, '', 0, 0)" % quote(name))
    return client.event("onParseStoreCreateProducts", lambda data: data["categoryName"] == name, since=mark)[0]


def test_balance_and_categories(player):
    client, someone = player
    mark = client.mark()
    someone.lua("player:addCoins(500)")
    client.event("onParseStoreGetCoin", lambda *balance: list(balance) == [500, 500], since=mark)

    mark = client.mark()
    client.lua("g_game.openStore(0, '')")
    categories = {c["name"]: c for c in client.event("onParseStoreGetCategories", since=mark)[0]}
    assert categories["Mounts"]["parent"] == "Cosmetics"
    assert "parent" not in categories["Cosmetics"]
    assert {c["name"] for c in categories["Cosmetics"]["subCategories"]} == {"Mounts", "Outfits"}
    assert categories["Premium Time"]["icons"] == ["Category_PremiumTime.png"]
    client.event("onParseStoreGetCoin", lambda *balance: list(balance) == [500, 500], since=mark)


def test_market_shows_the_balance(player):
    client, someone = player
    someone.lua("player:addCoins(250) player:getDepotChest(1, true)")
    mark = client.mark()
    someone.lua("player:sendEnterMarket()")
    client.event("onMarketEnter", since=mark)
    client.event("onResourcesBalanceChange", lambda value, old, kind: kind == COIN_NORMAL and value == 250, since=mark)


def test_offers(player, server):
    client, someone = player
    potions = category(client, "Potions")
    names = [o["name"] for o in potions["offers"]]
    # the amounts of a potion are one offer
    assert names.count("Great Health Potion") == 1
    great = next(o for o in potions["offers"] if o["name"] == "Great Health Potion")
    assert [(s["count"], s["price"]) for s in great["subOffers"]] == [(100, 18), (250, 41)]
    assert great["itemId"] == server.lua("return ItemType(%d):getClientId()" % GREAT_HEALTH_POTION)

    # a parent category shows the offers of its subcategories
    names = [o["name"] for o in category(client, "Consumables")["offers"]]
    assert "Great Health Potion" in names and "Sudden Death Rune" in names and "Twist of Fate" in names

    # an offer the player can't buy says why
    someone.lua("player:addMount(23)")
    mounts = category(client, "Mounts")
    horse = next(o for o in mounts["offers"] if o["name"] == "Armoured War Horse")
    assert horse["mountId"] == server.lua("for _, m in ipairs(Game.getMounts()) do if m.id == 23 then "
                                          "return m.clientId end end")
    assert horse["subOffers"][0]["disabled"]
    assert mounts["disableReasons"][horse["subOffers"][0]["reasonIdDisable"]] == "You already have this mount."
    other = next(o for o in mounts["offers"] if o["name"] != "Armoured War Horse")
    assert not other["subOffers"][0]["disabled"]

    outfits = category(client, "Outfits")
    arena = next(o for o in outfits["offers"] if o["name"] == "Full Arena Champion Outfit")
    assert arena["outfitId"] == 884

    mark = client.mark()
    client.lua("g_game.sendRequestStoreSearch('horse', 0, 0)")
    found = client.event("onParseStoreCreateProducts", lambda data: data["categoryName"] == "Search", since=mark)[0]
    assert "Armoured War Horse" in [o["name"] for o in found["offers"]]
    assert all("horse" in o["name"].lower() for o in found["offers"])


def test_buy_items(player, server):
    client, someone = player
    someone.lua("player:addCoins(100)")
    mark = client.mark()
    assert bought(client, offer(server, "Great Health Potion", 100)) == \
        "You have purchased 100x Great Health Potion for 18 coins."
    client.event("onParseStoreGetCoin", lambda *balance: list(balance) == [82, 82], since=mark)
    assert coins(someone) == 82
    assert someone.lua("return player:getStoreInbox():getItemCountById(%d)" % GREAT_HEALTH_POTION) == 100
    # consumables can be taken out of the store inbox
    assert not someone.lua("return player:getStoreInbox():getItem(0):isStoreItem()")

    runes = offer(server, "Sudden Death Rune", 250)
    price = server.lua("return Store.getOffer(%d).price" % runes)
    someone.lua("Store.forget(player)")  # no exhaustion
    bought(client, runes)
    assert someone.lua("return player:getStoreInbox():getItemCountById(%d)" % SUDDEN_DEATH_RUNE) == 250
    assert coins(someone) == 82 - price


def test_not_enough_coins(player, server):
    client, someone = player
    someone.lua("player:addCoins(10)")
    assert refused(client, offer(server, "Armoured War Horse")) == "You don't have enough coins."
    assert coins(someone) == 10
    assert not someone.lua("return player:hasMount(23)")
    someone.lua("Store.forget(player)")
    assert refused(client, 999999) == "This offer is not available."


def test_mount_only_once(player, server):
    client, someone = player
    someone.lua("player:addCoins(2000)")
    horse = offer(server, "Armoured War Horse")
    bought(client, horse)
    assert someone.lua("return player:hasMount(23)")
    assert coins(someone) == 2000 - 870

    someone.lua("Store.forget(player)")
    assert refused(client, horse) == "You already have this mount."
    assert coins(someone) == 2000 - 870


def test_premium_mount_needs_premium(player, server):
    """A premium mount is not owned without premium time, so it can't be bought again then."""
    client, someone = player
    someone.lua("player:addCoins(2000)")
    rhea = offer(server, "Coral Rhea")
    bought(client, rhea)
    assert someone.lua("return player:hasMount(169)")
    assert coins(someone) == 1500

    someone.lua("Store.forget(player) "
                "db.query('UPDATE accounts SET premium_ends_at = 0 WHERE id = ' .. player:getAccountId()) "
                "player:setPremiumEndsAt(0)")
    try:
        assert refused(client, rhea) == "You need a premium account to buy this mount."
        assert coins(someone) == 1500
        # taming a mount the player already has does nothing
        assert not someone.lua("return player:addMount(169)")
    finally:
        someone.lua("player:setPremiumEndsAt(4000000000) "
                    "db.query('UPDATE accounts SET premium_ends_at = 4000000000 WHERE id = ' .. player:getAccountId())")
    assert someone.lua("return player:hasMount(169)")


def test_other_offers(player, server):
    client, someone = player
    someone.lua("player:addCoins(5000) player:setStorageValue(PlayerStorageKeys.preyWildcards, 0)")
    premium = someone.lua("return player:getPremiumEndsAt()")

    def purchase(name, count=None):
        someone.lua("Store.forget(player)")
        bought(client, offer(server, name, count))

    purchase("30 Days of Premium Time")
    assert someone.lua("return player:getPremiumEndsAt()") == premium + 30 * 86400

    purchase("All Regular Blessings", 1)
    assert someone.lua("return player:getBlessingCharges(BLESSING_SPIRITUAL_SHIELDING)") == 1
    assert someone.lua("return player:getBlessingCharges(BLESSING_TWIST_OF_FATE)") == 0
    purchase("Twist of Fate", 5)
    assert someone.lua("return player:getBlessingCharges(BLESSING_TWIST_OF_FATE)") == 5
    # no more than five charges
    someone.lua("Store.forget(player)")
    assert "more than 5 charges" in refused(client, offer(server, "Twist of Fate", 1))

    purchase("Prey Wildcard", 5)
    assert someone.lua("return Prey.getWildcards(player)") == 5

    purchase("Full Arena Champion Outfit")
    assert someone.lua("return player:hasOutfit(884, 3)")

    # the sex changes and the outfit follows
    someone.lua("local o = player:getOutfit() o.lookType = 884 o.lookAddons = 3 player:setOutfit(o)")
    purchase("Character Sex Change")
    assert someone.lua("return player:getSex()") == 0
    assert someone.lua("return player:getOutfit().lookType") == 885
    assert someone.lua("return player:getOutfit().lookAddons") == 3


def test_history(player, server):
    client, someone = player
    mark = client.mark()
    client.lua("g_game.openTransactionHistory(100)")
    assert client.event("onParseStoreError", since=mark)[0] == "You don't have any entries yet."

    someone.lua("player:addCoins(100)")
    for count in (100, 250):
        someone.lua("Store.forget(player)")
        bought(client, offer(server, "Great Health Potion", count))
    server.wait("local r = db.storeQuery('SELECT COUNT(*) AS n FROM store_history WHERE account_id = ' .. "
                "Player(%s):getAccountId()) local n = result.getNumber(r, 'n') result.free(r) return n == 2"
                % quote(someone.name))

    mark = client.mark()
    client.lua("g_game.openTransactionHistory(100)")
    page, pages, entries = client.event("onParseStoreGetHistory", since=mark)
    assert page == 0 and pages == 1
    # newest first: time, mode, amount, coin type, description
    assert [(e[1], e[2], e[4]) for e in entries] == [(0, -41, "250x Great Health Potion"),
                                                    (0, -18, "100x Great Health Potion")]


def test_transfer(two_players, server):
    (client, someone), (other_client, other) = two_players
    someone.lua("player:addCoins(100)")

    def transfer(name, amount):
        someone.lua("Store.forget(player)")
        client.lua("g_game.transferCoins(%s, %d)" % (quote(name), amount))

    mark, other_mark = client.mark(), other_client.mark()
    transfer(other.name, 30)
    assert client.event("onParseStoreGetPurchaseStatus", since=mark) == \
        ["You have transferred 30 coins to %s." % other.name]
    client.event("onParseStoreGetCoin", lambda *balance: list(balance) == [70, 70], since=mark)
    other_client.event("onParseStoreGetCoin", lambda *balance: list(balance) == [30, 30], since=other_mark)
    assert coins(someone) == 70 and coins(other) == 30

    for name, amount, error in ((other.name, 500, "You don't have this amount of coins."),
                                ("Nobody At All", 5, "There is no character with this name."),
                                (someone.name, 5, "You can't transfer coins to a character of your own account.")):
        mark = client.mark()
        transfer(name, amount)
        assert client.event("onParseStoreError", since=mark)[0] == error
    assert coins(someone) == 70 and coins(other) == 30

    server.wait("local r = db.storeQuery('SELECT COUNT(*) AS n FROM store_history WHERE account_id = ' .. "
                "Player(%s):getAccountId() .. ' AND mode = 1 AND coin_amount = 30') local n = result.getNumber(r, 'n') "
                "result.free(r) return n == 1" % quote(other.name))


def test_exhaustion(player, server):
    client, someone = player
    someone.lua("player:addCoins(100)")
    potions = offer(server, "Great Health Potion", 100)
    mark = client.mark()
    buy(client, potions)
    buy(client, potions)
    assert client.event("onParseStoreError", since=mark)[0] == "You are exhausted."
    assert coins(someone) == 82


def xp_boost_offer(client):
    boosts = category(client, "Boosts")
    return next(o for o in boosts["offers"] if o["name"] == "XP Boost"), boosts["disableReasons"]


def kill(someone, name, position):
    """Has the player kill a new creature, waits until it has died and returns the experience gained."""
    before = someone.lua("return player:getExperience()")
    creature = someone.lua("local m = Game.createMonster(%s, Position(%d, %d, %d), false, true) "
                           "doTargetCombatHealth(player:getId(), m:getId(), COMBAT_PHYSICALDAMAGE, -100000, -100000, "
                           "CONST_ME_NONE) return m:getId()" % (quote(name), *position))
    someone.server.wait("return Creature(%d) == nil" % creature)
    return someone.lua("return player:getExperience()") - before


def test_xp_boost(player, server, arena):
    client, someone = player
    x, y, z = arena
    someone.lua("player:addCoins(1000)")
    plain = kill(someone, "Dragon", (x + 1, y, z))
    assert plain > 0

    boost, _ = xp_boost_offer(client)
    assert [(s["price"], s["disabled"]) for s in boost["subOffers"]] == [(30, False)]
    assert bought(client, boost["subOffers"][0]["id"]) == "You have purchased XP Boost for 30 coins."
    assert coins(someone) == 970
    assert someone.lua("return player:getXpBoostTime()") == 3600
    client.wait("return g_game.getLocalPlayer():getStoreExpBoostTime() == 3600")

    # one boost at a time
    boost, reasons = xp_boost_offer(client)
    assert reasons[boost["subOffers"][0]["reasonIdDisable"]] == "You already have an active XP boost."
    someone.lua("Store.forget(player)")
    assert refused(client, boost["subOffers"][0]["id"]) == "You already have an active XP boost."

    # 50% more experience from monsters, and a minute of hunting is spent
    assert abs(kill(someone, "Dragon", (x + 1, y, z)) - plain * 1.5) <= 1
    assert someone.lua("return XpBoost.getTime(player)") == 3540
    client.wait("return g_game.getLocalPlayer():getStoreExpBoostTime() == 3540")

    # paused at 14 hours of stamina or less
    stamina = someone.lua("return player:getStamina()")
    someone.lua("XpBoost.logout(player) player:setStamina(14 * 60)")
    kill(someone, "Dragon", (x + 1, y, z))
    assert someone.lua("return XpBoost.getTime(player)") == 3540
    someone.lua("player:setStamina(%d)" % stamina)

    # the button of the skills window opens the boosts
    mark = client.mark()
    client.lua("g_game.sendRequestStorePremiumBoost()")
    client.event("onParseStoreCreateProducts", lambda data: data["categoryName"] == "Boosts", since=mark)

    # every purchase of a day costs more, up to five
    someone.lua("player:setStorageValue(PlayerStorageKeys.xpBoostTime, 0) player:setXpBoostTime(0)")
    boost, _ = xp_boost_offer(client)
    assert [(s["price"], s["disabled"]) for s in boost["subOffers"]] == [(45, False)]
    someone.lua("player:setStorageValue(PlayerStorageKeys.xpBoostPurchases, tonumber(os.date('%Y%m%d')) * 10 + 5)")
    boost, reasons = xp_boost_offer(client)
    assert boost["subOffers"][0]["price"] == 360
    assert reasons[boost["subOffers"][0]["reasonIdDisable"]] == "You can't buy more XP boosts today."
    # a purchase of another day doesn't count
    someone.lua("player:setStorageValue(PlayerStorageKeys.xpBoostPurchases, 202001015)")
    boost, _ = xp_boost_offer(client)
    assert [(s["price"], s["disabled"]) for s in boost["subOffers"]] == [(30, False)]
