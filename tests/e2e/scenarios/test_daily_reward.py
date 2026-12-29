"""The daily reward: the reward wall, collecting at a shrine or with an instant reward access, the rewards of the week,
the streak and its jokers, the history and the bonuses in resting areas."""
import datetime
import zoneinfo

import pytest

from harness.server import quote

HEALTH_POTION, MANA_POTION, SUDDEN_DEATH_RUNE = 7618, 7620, 2268


def wall_module(pool, action):
    """The reward wall and the store, which the instant reward access is bought from."""
    for client in pool:
        if client.process.poll() is None:
            for module in ("game_rewardwall", "game_store"):
                client.lua("local m = g_modules.getModule('%s') if m and m:isLoaded() == %s then m:%s() end"
                           % (module, "true" if action == "unload" else "false", action))


@pytest.fixture(autouse=True)
def no_wall_windows(pool):
    """The client's reward wall, store and their message boxes would take the keyboard from later tests."""
    wall_module(pool, "unload")
    yield
    wall_module(pool, "unload")


@pytest.fixture(scope="module", autouse=True)
def wall_window_back(pool):
    yield
    wall_module(pool, "load")


def client_id(server, item_id):
    return server.lua("return ItemType(%d):getClientId()" % item_id)


def at_shrine(client, someone, distance=1):
    """Opens the reward wall as a reward shrine that far from the player does, and returns the wall."""
    mark = client.mark()
    someone.lua("local p = player:getPosition() DailyReward.open(player, Position(p.x + %d, p.y, p.z))" % distance)
    return wall(client, mark)


def wall(client, mark):
    keys = ("shrine", "next", "day", "collected", "error", "jokers", "until", "streak", "state")
    return dict(zip(keys, client.event("onOpenRewardWall", since=mark)))


def collected(client, items=None, access=False):
    mark = client.mark()
    picks = ", ".join("[%d] = %d" % item for item in (items or {}).items())
    client.lua("g_game.requestGetRewardDaily(%d, {%s})" % (1 if access else 0, picks))
    return wall(client, mark)


def refused(client, items=None, access=False):
    mark = client.mark()
    picks = ", ".join("[%d] = %d" % item for item in (items or {}).items())
    client.lua("g_game.requestGetRewardDaily(%d, {%s})" % (1 if access else 0, picks))
    return client.event("onServerError", since=mark)[1]


def inbox_count(someone, item_id):
    return someone.lua("return player:getStoreInbox():getItemCountById(%d)" % item_id)


def test_wall_and_collecting_at_a_shrine(player, server):
    client, someone = player
    mark = client.mark()
    opened = at_shrine(client, someone)
    assert opened["shrine"] == 1 and opened["day"] == 0 and opened["collected"] == 0 and opened["state"] == 2
    assert opened["next"] == 0 and opened["streak"] == 0

    data = client.event("onDailyReward", since=mark)[0]
    assert data["days"] == 7
    # free and premium accounts choose 5 and 10 items on the first day
    assert data["freeRewards"][0]["itemsToSelect"] == 5 and data["premiumRewards"][0]["itemsToSelect"] == 10
    choices = [item["itemId"] for item in data["premiumRewards"][0]["selectableItems"]]
    assert client_id(server, SUDDEN_DEATH_RUNE) in choices
    assert data["premiumRewards"][2]["bundleItems"][0]["bundleType"] == 2  # prey wildcards
    assert data["premiumRewards"][6]["bundleItems"][0]["itemId"] == 30  # minutes of XP boost
    assert [b["id"] for b in data["bonuses"]] == [2, 3, 4, 5, 6, 7]
    client.event("onDailyRewardCollectionState", lambda state: state == 1, since=mark)

    mark = client.mark()
    after = collected(client, {client_id(server, HEALTH_POTION): 6, client_id(server, SUDDEN_DEATH_RUNE): 4})
    assert after["collected"] == 1 and after["streak"] == 1 and after["day"] == 1 and after["next"] > 0
    client.event("onDailyRewardCollectionState", lambda state: state == 0, since=mark)
    assert inbox_count(someone, HEALTH_POTION) == 6 and inbox_count(someone, SUDDEN_DEATH_RUNE) == 4

    # once a day
    assert refused(client, {client_id(server, HEALTH_POTION): 1}) == "You have already collected your daily reward."
    assert inbox_count(someone, HEALTH_POTION) == 6


def test_shrine_or_instant_access(player, server):
    client, someone = player
    potion = {client_id(server, MANA_POTION): 5}
    mark = client.mark()
    client.lua("g_game.sendOpenRewardWall()")
    assert wall(client, mark)["shrine"] == 0
    assert refused(client, potion) == "You can collect your daily reward for free only at a reward shrine."
    assert refused(client, potion, access=True) == "You don't have an instant reward access."

    # only next to the shrine
    assert at_shrine(client, someone, distance=2)["shrine"] == 0
    assert refused(client, potion) == "You can collect your daily reward for free only at a reward shrine."
    assert at_shrine(client, someone)["shrine"] == 1
    someone.lua("local p = player:getPosition() DailyReward.open(player, Position(p.x, p.y, p.z + 1))")
    assert refused(client, potion) == "You can collect your daily reward for free only at a reward shrine."

    # bought in the store
    someone.lua("player:addCoins(100)")
    store_offer = server.lua("for _, c in ipairs(StoreCatalogue) do for _, o in ipairs(c.offers or {}) do "
                             "if o.type == 'instantaccess' then return o.id end end end")
    mark = client.mark()
    client.lua("g_game.buyStoreOffer(%d, 0, '', 0, '')" % store_offer)
    client.event("onParseStoreGetPurchaseStatus", since=mark)
    assert someone.lua("return DailyReward.getInstantAccess(player)") == 1
    client.event("onResourcesBalanceChange", lambda value, old, kind: kind == 20 and value == 1, since=mark)

    # the choice is checked
    assert refused(client, {client_id(server, MANA_POTION): 11}, access=True) == "You can choose at most 10 items."
    assert refused(client, {client_id(server, 2400): 1}, access=True) == "You can't choose this item."
    assert refused(client, {}, access=True) == "You have to choose at least one item."

    assert collected(client, potion, access=True)["collected"] == 1
    assert someone.lua("return DailyReward.getInstantAccess(player)") == 0
    assert inbox_count(someone, MANA_POTION) == 5


def test_rewards_of_the_week(player, server):
    client, someone = player
    someone.lua("player:setStorageValue(PlayerStorageKeys.preyWildcards, 0) "
                "player:setStorageValue(PlayerStorageKeys.dailyRewardDay, 2)")
    at_shrine(client, someone)
    collected(client)
    assert someone.lua("return Prey.getWildcards(player)") == 2

    # the last reward of the week, then the week begins again
    someone.lua("player:setStorageValue(PlayerStorageKeys.dailyRewardDay, 6) "
                "player:setStorageValue(PlayerStorageKeys.dailyRewardLastClaim, -1)")
    at_shrine(client, someone)
    assert collected(client)["day"] == 0
    assert someone.lua("return XpBoost.getTime(player)") == 30 * 60

    # free accounts get less
    someone.lua("player:setStorageValue(PlayerStorageKeys.dailyRewardDay, 2) "
                "player:setStorageValue(PlayerStorageKeys.dailyRewardLastClaim, -1) "
                "db.query('UPDATE accounts SET premium_ends_at = 0 WHERE id = ' .. player:getAccountId()) "
                "player:setPremiumEndsAt(0)")
    try:
        at_shrine(client, someone)
        collected(client)
        assert someone.lua("return Prey.getWildcards(player)") == 3
    finally:
        someone.lua("player:setPremiumEndsAt(4000000000) "
                    "db.query('UPDATE accounts SET premium_ends_at = 4000000000 WHERE id = ' .. player:getAccountId())")


def test_streak_and_jokers(player, server):
    client, someone = player
    today = server.lua("return DailyReward.getDay()")

    def missed(days, streak, jokers):
        someone.lua("player:setStorageValue(PlayerStorageKeys.dailyRewardLastClaim, %d) "
                    "player:setStorageValue(PlayerStorageKeys.dailyRewardStreak, %d) "
                    "player:setStorageValue(PlayerStorageKeys.dailyRewardJokers, %d)" % (today - 1 - days, streak, jokers))
        return at_shrine(client, someone)

    # a joker for each day without a reward keeps the streak
    mark = client.mark()
    assert missed(2, 5, 3)["streak"] == 5
    assert someone.lua("return DailyReward.getJokers(player)") == 1
    client.message("You used 2 jokers to keep your daily reward streak.", mark)

    # without enough jokers the streak ends
    mark = client.mark()
    assert missed(2, 5, 1)["streak"] == 0
    client.message("You lost your daily reward streak.", mark)

    # without a streak the jokers are kept
    mark = client.mark()
    assert missed(1, 0, 1)["streak"] == 0
    assert someone.lua("return DailyReward.getJokers(player)") == 1
    assert not any(event == "onTextMessage" and "streak" in args[1] for event, args in client.events[mark:])

    # a reward yesterday keeps the streak, and today's adds to it
    assert missed(0, 4, 0)["streak"] == 4
    assert collected(client, {client_id(server, HEALTH_POTION): 1})["streak"] == 5


def test_one_day_number_per_date_across_daylight_saving(server):
    """In a timezone that changes between UTC+12 and UTC+13 every date still has its own day number, the days since
    1970 by the server's calendar. The server's clock is replaced by Pacific/Auckland for the check."""
    zone = zoneinfo.ZoneInfo("Pacific/Auckland")
    dates = [datetime.date(2026, 9, 24) + datetime.timedelta(days=n) for n in range(6)]
    dates += [datetime.date(2027, 4, 1) + datetime.timedelta(days=n) for n in range(6)]
    fields, times, cases = [], [], []
    for date in dates:
        for hour in (9, 12, 14):
            local = datetime.datetime(date.year, date.month, date.day, hour, tzinfo=zone)
            stamp = int(local.timestamp())
            fields.append("[%d] = {year = %d, month = %d, day = %d, hour = %d, min = 0, sec = 0, isdst = %s}"
                          % (stamp, date.year, date.month, date.day, hour, "true" if local.dst() else "false"))
            times.append("['%d-%d-%d-%d'] = %d" % (date.year, date.month, date.day, hour, stamp))
            days = (date - datetime.date(1970, 1, 1)).days
            cases.append((stamp, days - 1 if hour < 10 else days))
    days = server.lua("""
        local fields, times = {%s}, {%s}
        local date, time = os.date, os.time
        os.date = function(format, stamp) return format == "*t" and fields[stamp] or date(format, stamp) end
        os.time = function(t)
            if not t then return time() end
            return times[string.format("%%d-%%d-%%d-%%d", t.year, t.month, t.day, t.hour or 12)] or time(t)
        end
        local ok, result = pcall(function()
            local days = {}
            for _, stamp in ipairs({%s}) do days[#days + 1] = DailyReward.getDay(stamp) end
            return days
        end)
        os.date, os.time = date, time
        assert(ok, result)
        return result
    """ % (", ".join(fields), ", ".join(times), ", ".join(str(stamp) for stamp, _ in cases)))
    assert days == [day for _, day in cases]


def test_history(player, server):
    client, someone = player
    mark = client.mark()
    client.lua("g_game.requestOpenRewardHistory()")
    assert client.event("onServerError", since=mark)[1] == "You don't have any entries yet."

    at_shrine(client, someone)
    collected(client, {client_id(server, HEALTH_POTION): 3})
    server.wait("local r = db.storeQuery('SELECT COUNT(*) AS n FROM daily_reward_history WHERE player_id = ' .. "
                "Player(%s):getGuid()) local n = result.getNumber(r, 'n') result.free(r) return n == 1"
                % quote(someone.name))
    mark = client.mark()
    client.lua("g_game.requestOpenRewardHistory()")
    entries = client.event("onRewardHistory", since=mark)[0]
    assert len(entries) == 1
    assert entries[0][2] == "Claimed reward no. 1: 3x health potion." and entries[0][3] == 1


def test_resting_area(player, server):
    client, someone = player
    back = someone.lua("local p = player:getPosition() return {p.x, p.y, p.z}")
    someone.lua("player:setStorageValue(PlayerStorageKeys.dailyRewardStreak, 1) DailyReward.updateResting(player, true)")
    mark = client.mark()
    someone.lua("player:teleportTo(player:getTown():getTemplePosition())")
    try:
        assert someone.lua("return player:getTile():hasFlag(TILESTATE_PROTECTIONZONE)")
        client.event("onRestingAreaState", lambda zone, state, text: zone == 1 and state == 0, since=mark)
        assert someone.lua("return {player:getRestingRegeneration()}") == [0, 0]

        mark = client.mark()
        someone.lua("player:setStorageValue(PlayerStorageKeys.dailyRewardStreak, 7)")
        zone, state, text = client.event("onRestingAreaState", lambda zone, state, text: state == 1, since=mark)
        assert "Double Hit Point Regeneration" in text and "Soul Points Regeneration" in text
        assert someone.lua("return {player:getRestingRegeneration()}") == [2, 2]

        # health from food doubles in a resting area
        someone.lua("player:addHealth(-(player:getHealth() - 1)) "
                    "local c = Condition(CONDITION_REGENERATION, CONDITIONID_DEFAULT) c:setTicks(60000) "
                    "c:setParameter(CONDITION_PARAM_HEALTHGAIN, 5) c:setParameter(CONDITION_PARAM_HEALTHTICKS, 1000) "
                    "player:addCondition(c)")
        server.wait("return Player(%s):getHealth() >= 11" % quote(someone.name), timeout=5)

        # stamina and soul points
        someone.lua("player:setStamina(2000) player:addSoul(-player:getSoul())")
        someone.lua("DailyReward.onThink(player, 3 * 60 * 1000)")
        assert someone.lua("return player:getStamina()") == 2001
        assert someone.lua("return player:getSoul()") == 1
    finally:
        someone.lua("player:teleportTo(Position(%d, %d, %d))" % tuple(back))
    client.event("onRestingAreaState", lambda zone, state, text: zone == 0, since=mark)
    assert someone.lua("return {player:getRestingRegeneration()}") == [2, 2]


def test_history_of_many_items(player, server):
    """Twenty different items make a description longer than 255 characters, it is still in the history."""
    client, someone = player
    someone.lua("player:setStorageValue(PlayerStorageKeys.dailyRewardDay, 3)")
    mark = client.mark()
    at_shrine(client, someone)
    choices = client.event("onDailyReward", since=mark)[0]["premiumRewards"][3]["selectableItems"]
    assert len(choices) >= 20
    collected(client, {item["itemId"]: 1 for item in choices[:20]})
    server.wait("local r = db.storeQuery('SELECT COUNT(*) AS n FROM daily_reward_history WHERE player_id = ' .. "
                "Player(%s):getGuid()) local n = result.getNumber(r, 'n') result.free(r) return n == 1"
                % quote(someone.name))
    mark = client.mark()
    client.lua("g_game.requestOpenRewardHistory()")
    entries = client.event("onRewardHistory", since=mark)[0]
    assert len(entries) == 1
    assert entries[0][2].startswith("Claimed reward no. 4: 1x ") and len(entries[0][2]) > 255
    assert entries[0][2].count(", ") == 19
