"""The exaltation forge: fusion, transfer, conversions and the history. The 13.10 client has no forge window, so the
tests send the requests through g_game and read the answers from its signals."""
import time

FUSION, TRANSFER, DUST_TO_SLIVERS, SLIVERS_TO_CORE, INCREASE_LIMIT = range(5)
DUST, SLIVERS, CORES = 70, 71, 72


def weapon(server, minimum=2, other_than=0, exactly=0):
    """A weapon with a classification of at least minimum, or exactly one: (server id, client id, classification)."""
    found = server.lua("""
        for id = 100, 65000 do
            local t = ItemType(id)
            local c = t:getClassification()
            if c >= %d and (%d == 0 or c == %d) and t:getWeaponType() ~= WEAPON_NONE and t:getName() ~= ''
                    and t:getWeaponType() ~= WEAPON_AMMO and t:getClientId() ~= %d and not t:isStackable() then
                return {id, t:getClientId(), c}
            end
        end""" % (minimum, exactly, exactly, other_than))
    assert found, "no weapon with a classification of %d or more" % minimum
    return found


def give(someone, item, tier=0, count=1):
    someone.lua("local bag = player:getSlotItem(CONST_SLOT_BACKPACK) for i = 1, %d do "
                "assert(bag:addItem(%d, 1)):setTier(%d) end" % (count, item, tier))


def prepare(someone, dust=100, gold=50000000):
    someone.give("backpack", slot=3)
    someone.lua("Forge.setDust(player, %d) player:setBankBalance(%d)" % (dust, gold))


def forge_request(client, action, first=0, tier=0, second=0, improve=False, protect=False):
    time.sleep(0.6)  # the server ignores requests within half a second of the last
    client.lua("g_game.forgeRequest(%d, false, %d, %d, %d, %s, %s)"
               % (action, first, tier, second, str(improve).lower(), str(protect).lower()))


def use_forge(client, server, arena):
    """Puts an exaltation forge next to the centre of the arena and uses it, which the server needs before it takes
    forge requests."""
    x, y, z = arena
    forge = server.lua("for _, c in ipairs(Forge.forgeClientIds) do local t = Game.getItemTypeByClientId(c) "
                       "if t and t:getId() ~= 0 then return {t:getId(), c} end end")
    assert forge, "the item list has no exaltation forge"
    server.lua("local tile = Tile(Position(%d, %d, %d)) if not tile:getItemById(%d) then "
               "Game.createItem(%d, 1, tile:getPosition()) end" % (x + 1, y, z, forge[0], forge[0]))
    client.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                "return true end end" % (x + 1, y, z, forge[1]))
    mark = client.mark()
    client.lua("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
               "g_game.use(i) end end" % (x + 1, y, z, forge[1]))
    return client.event("onOpenForge", since=mark)[0]


def result(client, mark):
    return client.event("forgeResultData", since=mark)[0]


def tiers_in_chest(someone, item):
    return someone.lua("""
        local chestId = Game.getItemTypeByClientId(Forge.chestClientId):getId()
        local tiers = {}
        for _, i in ipairs(player:getSlotItem(CONST_SLOT_BACKPACK):getItems(true)) do
            if i:getId() == %d and i:getParent():getId() == chestId then tiers[#tiers + 1] = i:getTier() end
        end
        table.sort(tiers) return tiers""" % item)


def test_open_forge(player, server):
    client, someone = player
    prepare(someone)
    sword, sword_client, classification = weapon(server)
    other, other_client, _ = weapon(server, other_than=sword_client, exactly=classification)
    give(someone, sword, 0, 2)
    give(someone, sword, 2)
    give(someone, other, 0)

    mark = client.mark()
    someone.lua("Forge.open(player)")
    window = client.event("onOpenForge", since=mark)[0]
    assert {"id": sword_client, "tier": 0, "count": 2} in [
        {key: entry[key] for key in ("id", "tier", "count")} for entry in window["fusionItems"]]
    donors = [donor for transfer in window["transfers"] for donor in transfer["donors"]]
    assert [(d["id"], d["tier"]) for d in donors] == [(sword_client, 2)]
    receivers = [r["id"] for transfer in window["transfers"] for r in transfer["receivers"]]
    assert sword_client in receivers and other_client in receivers
    assert window["dustLevel"] == 100
    assert client.lua("return g_game.getLocalPlayer():getResourceBalance(%d)" % DUST) == 100

    # the prices of the forge come with the window, and at login
    prices = client.event("forgeData", since=mark)[0]["classPrices"]
    assert any(entry["classId"] == 4 and len(entry["tiers"]) == 10 for entry in prices)


def test_fusion(player, server, arena):
    client, someone = player
    prepare(someone)
    sword, sword_client, classification = weapon(server)
    give(someone, sword, 0, 2)
    price = someone.lua("return Forge.prices[%d][1][1]" % classification)
    money = someone.lua("return player:getTotalMoney()")

    use_forge(client, server, arena)
    server.lua("Forge.rolls = {success = 1, bonus = 0}")
    try:
        mark = client.mark()
        forge_request(client, FUSION, sword_client, 0, sword_client)
        outcome = result(client, mark)
    finally:
        server.lua("Forge.rolls = nil")
    assert (outcome["success"], outcome["leftTier"], outcome["rightTier"], outcome["bonus"]) == (True, 0, 1, 0)
    assert tiers_in_chest(someone, sword) == [1]
    assert someone.lua("return player:getTotalMoney()") == money - price
    assert someone.lua("return Forge.getDust(player)") == 0
    client.event("onOpenForge", since=mark)

    # without the dust the forge closes
    mark = client.mark()
    give(someone, sword, 0, 2)
    forge_request(client, FUSION, sword_client, 0, sword_client)
    client.event("onCloseForgeCloseWindows", since=mark)
    client.message("You do not have enough dust.", mark)


def test_failed_fusion_with_cores(player, server, arena):
    client, someone = player
    prepare(someone)
    sword, sword_client, _ = weapon(server)
    give(someone, sword, 1, 2)
    someone.lua("player:addItem(Forge.getCoreId(), 2)")
    use_forge(client, server, arena)

    # an improved chance that still fails, and the protection keeps the second item's tier
    server.lua("Forge.rolls = {success = 66, tierLoss = 51}")
    try:
        mark = client.mark()
        forge_request(client, FUSION, sword_client, 1, sword_client, improve=True, protect=True)
        outcome = result(client, mark)
    finally:
        server.lua("Forge.rolls = nil")
    assert (outcome["success"], outcome["bonus"]) == (False, 8)
    assert tiers_in_chest(someone, sword) == [1, 1]
    assert someone.lua("return Forge.getCores(player)") == 0

    # without protection a failure costs the second item a tier
    give(someone, sword, 1, 2)
    someone.lua("Forge.setDust(player, 100)")
    server.lua("Forge.rolls = {success = 100, tierLoss = 1}")
    try:
        mark = client.mark()
        forge_request(client, FUSION, sword_client, 1, sword_client)
        outcome = result(client, mark)
    finally:
        server.lua("Forge.rolls = nil")
    assert outcome["success"] is False
    assert tiers_in_chest(someone, sword) == [0, 1, 1, 1]


def test_transfer(player, server, arena):
    client, someone = player
    prepare(someone)
    sword, sword_client, classification = weapon(server)
    other, other_client, _ = server.lua("""
        for id = 100, 65000 do
            local t = ItemType(id)
            if t:getClassification() == %d and t:getClientId() ~= %d and t:getName() ~= '' and not t:isStackable()
                    and t:getWeaponType() ~= WEAPON_AMMO then
                return {id, t:getClientId(), t:getClassification()}
            end
        end""" % (classification, sword_client))
    give(someone, sword, 2)
    give(someone, other, 0)
    someone.lua("player:addItem(Forge.getCoreId(), 1)")
    gold = someone.lua("return Forge.prices[%d][2][1]" % classification)
    money = someone.lua("return player:getTotalMoney()")
    use_forge(client, server, arena)

    mark = client.mark()
    forge_request(client, TRANSFER, sword_client, 2, other_client)
    outcome = result(client, mark)
    assert (outcome["actionType"], outcome["leftTier"], outcome["rightTier"]) == (1, 2, 1)
    assert tiers_in_chest(someone, other) == [1]
    assert someone.lua("return player:getItemCount(%d)" % sword) == 0
    assert someone.lua("return player:getTotalMoney()") == money - gold
    assert someone.lua("return Forge.getCores(player)") == 0


def test_conversions_and_history(player, server, arena):
    client, someone = player
    prepare(someone, dust=100)
    use_forge(client, server, arena)

    mark = client.mark()
    forge_request(client, DUST_TO_SLIVERS)
    client.wait("return g_game.getLocalPlayer():getResourceBalance(%d) == 3" % SLIVERS)
    assert someone.lua("return Forge.getDust(player)") == 40

    forge_request(client, INCREASE_LIMIT)
    someone.server.wait("return Forge.getDustLimit(Player(%r)) == 101" % someone.name)
    assert someone.lua("return Forge.getDust(player)") == 15

    someone.lua("player:addItem(Forge.getSliverId(), 47)")
    forge_request(client, SLIVERS_TO_CORE)
    client.wait("return g_game.getLocalPlayer():getResourceBalance(%d) == 1" % CORES)
    assert someone.lua("return Forge.getSlivers(player)") == 0

    # the limit and the dust stay over a relogin
    client.logout()
    someone.server.wait("return not Player(%r)" % someone.name)
    client.login(someone)
    assert someone.lua("return {Forge.getDust(player), Forge.getDustLimit(player)}") == [15, 101]

    # the forge has to be used again after a relogin
    mark = client.mark()
    time.sleep(0.6)
    client.lua("g_game.sendForgeBrowseHistoryRequest(0)")
    client.event("onCloseForgeCloseWindows", since=mark)
    use_forge(client, server, arena)

    mark = client.mark()
    time.sleep(0.6)
    client.lua("g_game.sendForgeBrowseHistoryRequest(0)")
    page, last, count, entries = client.event("onBrowseForgeHistory", since=mark)
    assert (page, last, count) == (0, 1, 3)
    assert entries[0]["description"] == "Converted 50 slivers to 1 exalted core."
    assert entries[2]["description"] == "Converted 60 dust to 3 slivers."


def test_use_a_forge(player, server, arena):
    client, someone = player
    prepare(someone, dust=100)
    x, y, z = arena

    # without having used a forge, requests are refused and the window is closed
    mark = client.mark()
    forge_request(client, DUST_TO_SLIVERS)
    client.event("onCloseForgeCloseWindows", since=mark)
    assert someone.lua("return {Forge.getDust(player), Forge.getSlivers(player)}") == [100, 0]

    use_forge(client, server, arena)
    forge_request(client, DUST_TO_SLIVERS)
    client.wait("return g_game.getLocalPlayer():getResourceBalance(%d) == 3" % SLIVERS)

    # away from the forge, it no longer takes requests, even back next to it
    someone.lua("player:teleportTo(Position(%d, %d, %d))" % (x - 3, y, z))
    mark = client.mark()
    forge_request(client, DUST_TO_SLIVERS)
    client.event("onCloseForgeCloseWindows", since=mark)
    someone.lua("player:teleportTo(Position(%d, %d, %d))" % (x, y, z))
    mark = client.mark()
    forge_request(client, DUST_TO_SLIVERS)
    client.event("onCloseForgeCloseWindows", since=mark)
    assert someone.lua("return {Forge.getDust(player), Forge.getSlivers(player)}") == [40, 3]
