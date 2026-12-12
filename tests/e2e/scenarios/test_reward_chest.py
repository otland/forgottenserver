"""Reward chest: a boss's loot shared among everyone who fought it, taken from the corpse or a reward chest."""

import pytest

# Monster types can only be made while the scripts load, so a rat stands in for the boss, with fixed loot.
BOSS = """
if not E2E.rewardBoss then
    E2E.rewardBoss = Reward.isRewardBoss
    E2E.rewardLoot = Reward.getLoot
    Reward.isRewardBoss = function(monster)
        if E2E.ratBoss and monster:isMonster() and monster:getName() == "Rat" and not monster:getMaster() then
            return Reward.isEnabled()
        end
        return E2E.rewardBoss(monster)
    end
    MonsterType("rat"):registerEvent("RewardChestBossHealth")
    MonsterType("rat"):registerEvent("RewardChestBossDeath")
    Reward.getLoot = function(monsterType)
        if monsterType:getName() ~= "Rat" then return E2E.rewardLoot(monsterType) end
        local function entry(id) return {itemId = id, chance = 100000, maxCount = 1, subType = -1, actionId = -1,
            text = "", childLoot = {}} end
        return {entry(ItemType("plate armor"):getId()), entry(ITEM_GOLD_COIN)}
    end
end
"""


@pytest.fixture(autouse=True)
def rat_boss(server):
    server.lua("E2E.ratBoss = true")
    yield
    server.lua("E2E.ratBoss = nil")


def spawn_boss(server, position):
    server.lua(BOSS)
    return server.lua("return assert(Game.createMonster('Rat', Position(%d, %d, %d), false, true)):getId()"
                      % position)


def hit(server, attacker, target, amount, combat="COMBAT_PHYSICALDAMAGE"):
    server.lua("doTargetCombatHealth(%s, %s, %s, %d, %d, CONST_ME_NONE)" % (attacker, target, combat, amount, amount))


def player_id(someone):
    return someone.lua("return player:getId()")


def rewards(someone):
    """The reward containers in the player's reward chest: their items' names, sorted."""
    return someone.lua("""
        local list = {}
        for _, reward in ipairs(player:getRewardChest():getItems()) do
            local names = {}
            for _, item in ipairs(reward:getItems()) do names[#names + 1] = item:getName() end
            table.sort(names)
            list[#list + 1] = names
        end
        return list""")


def kill(server, attacker, boss):
    hit(server, attacker, boss, -1000)
    server.wait("return Creature(%d) == nil" % boss)


def test_loot_for_each_participant(two_players, character, server, arena):
    (client_a, a), (client_b, b) = two_players
    x, y, z = arena
    offline = character(3, 0)
    boss = spawn_boss(server, (x + 1, y + 1, z))

    mark_a, mark_b = client_a.mark(), client_b.mark()
    hit(server, boss, player_id(b), -50)  # b takes damage from the boss
    # someone who healed during the fight and logged out before it ended
    guid = server.lua("return (function() local id local r = db.storeQuery(\"SELECT id FROM players WHERE name = '%s'\") "
                      "id = result.getNumber(r, 'id') result.free(r) return id end)()" % offline.name)
    server.lua("Reward.fights[%d][%d] = {damageOut = 0, damageIn = 0, healing = 40}" % (boss, guid))
    kill(server, player_id(a), boss)  # a deals all the damage

    expected = [["gold coin", "plate armor"]]
    assert rewards(a) == expected and rewards(b) == expected
    for client, mark in ((client_a, mark_a), (client_b, mark_b)):
        client.message("The following items dropped by a rat are available in your reward chest: "
                       "{3031|a gold coin}, {3357|a plate armor}.", mark)

    # the corpse holds no loot of its own
    assert server.lua("local tile = Tile(Position(%d, %d, %d)) local corpse = tile:getTopDownItem() "
                      "return corpse:getSize() == 0 and corpse:getCustomAttribute('rewardId') ~= nil" % (x + 1, y + 1, z))

    # the offline participant finds it after logging in
    client_a.logout()
    client_a.login(offline)
    assert rewards(offline) == expected


def test_shares_and_loot_factor(server):
    scores = server.lua("""
        Reward.fights[1] = {[10] = {damageOut = 300, damageIn = 0, healing = 0},
                            [11] = {damageOut = 100, damageIn = 50, healing = 0},
                            [12] = {damageOut = 0, damageIn = 0, healing = 0}}
        local scores = Reward.getScores(1)
        Reward.fights[1] = nil
        local result = {}
        for guid, score in pairs(scores) do result[tostring(guid)] = math.floor(score * 1000 + 0.5) end
        return result""")
    # 10: (0.75 + 0) / 2, 11: (0.25 + 1) / 2, 12 did nothing
    assert scores == {"10": 375, "11": 625}
    assert server.lua("return Reward.getLootFactor(0.625, 2) == 1 and Reward.getLootFactor(0.25, 2) == 0.5 "
                      "and math.abs(Reward.getLootFactor(0.1, 3) - 0.3) < 1e-9")


def test_open_corpse_shows_own_reward(two_players, server, arena):
    (client_a, a), (client_b, b) = two_players
    x, y, z = arena
    position = (x + 1, y, z)
    boss = spawn_boss(server, position)
    kill(server, player_id(a), boss)  # only a took part

    corpse_id = server.lua("return ItemType(Tile(Position(%d, %d, %d)):getTopDownItem():getId()):getClientId()"
                           % position)
    use_corpse = ("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                  "g_game.use(i) end end" % (*position, corpse_id))
    client_a.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                  "return true end end" % (*position, corpse_id))
    client_a.lua(use_corpse)
    client_a.wait("for _, c in pairs(T.state().containers) do if c.name == 'reward container' and #c.items == 2 then "
                  "return true end end")

    # taking an item out of it takes it out of the reward chest
    a.give("backpack", slot=3)
    a.lua("local reward = player:getRewardChest():getItem(0) "
          "assert(reward:getItem(0):moveTo(player:getSlotItem(CONST_SLOT_BACKPACK)))")
    assert len(rewards(a)[0]) == 1

    # someone who did not take part can not open it
    mark = client_b.mark()
    client_b.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                  "return true end end" % (*position, corpse_id))
    client_b.lua(use_corpse)
    client_b.message("You are not the owner.", mark)


def test_reward_chest_on_the_map(player, server, arena):
    client, someone = player
    x, y, z = arena
    boss = spawn_boss(server, (x + 1, y, z))
    kill(server, player_id(someone), boss)

    chest = server.lua("local c = Game.createItem(ITEM_REWARD_CHEST, 1, Position(%d, %d, %d)) "
                       "return ItemType(c:getId()):getClientId()" % (x - 1, y, z))
    client.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                "return true end end" % (x - 1, y, z, chest))
    client.lua("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
               "g_game.use(i) end end" % (x - 1, y, z, chest))
    client.wait("for _, c in pairs(T.state().containers) do if c.name == 'reward chest' and #c.items == 1 then "
                "return true end end")

    # players can not put items into the reward chest or a reward container
    someone.give("backpack", slot=3)
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(ITEM_GOLD_COIN, 1)")
    client.wait("return T.state().inventory.s3")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("for _, c in pairs(T.state().containers) do if c.name == 'backpack' and #c.items == 1 then "
                "return true end end")
    for target in ("reward chest", "reward container"):
        if target == "reward container":
            client.lua("for _, c in pairs(g_game.getContainers()) do if c:getName() == 'reward chest' then "
                       "g_game.open(c:getItem(0), c) end end")
            client.wait("for _, c in pairs(T.state().containers) do if c.name == 'reward container' then "
                        "return true end end")
        mark = client.mark()
        client.lua("""
            local coin, to
            for _, c in pairs(g_game.getContainers()) do
                if c:getName() == 'backpack' then coin = c:getItem(0) end
                if c:getName() == %r then to = c:getSlotPosition(0) end
            end
            g_game.move(coin, to, 1)""" % target)
        client.message("Sorry, not possible.", mark)
        assert someone.lua("return player:getSlotItem(CONST_SLOT_BACKPACK):getItemCountById(ITEM_GOLD_COIN)") == 1
    assert rewards(someone) == [["gold coin", "plate armor"]]


def test_old_and_empty_rewards_removed_at_login(player, server):
    client, someone = player
    someone.lua("""
        local chest = player:getRewardChest()
        local function add(date, filled)
            local reward = Game.createItem(ITEM_REWARD_CONTAINER, 1)
            reward:setAttribute(ITEM_ATTRIBUTE_DATE, date)
            if filled then reward:addItem(ITEM_GOLD_COIN, 1) end
            assert(chest:addItemEx(reward, INDEX_WHEREEVER, FLAG_NOLIMIT) == RETURNVALUE_NOERROR)
        end
        add(os.time() - Reward.keepTime - 60, true)
        add(os.time() - 60, false)
        add(os.time() - 60, true)""")
    client.logout()
    client.login(someone)
    assert rewards(someone) == [["gold coin"]]


def test_normal_loot_when_disabled(player, server, arena):
    client, someone = player
    x, y, z = arena
    server.lua("E2E.rewardEnabled = Reward.isEnabled Reward.isEnabled = function() return false end")
    try:
        boss = spawn_boss(server, (x + 1, y, z))
        kill(server, player_id(someone), boss)
        assert server.lua("local corpse = Tile(Position(%d, %d, %d)):getTopDownItem() "
                          "return {corpse:getItemCountById(ITEM_GOLD_COIN) > 0, corpse:getCustomAttribute('rewardId')}"
                          % (x + 1, y, z)) == [True]
        assert not rewards(someone)
    finally:
        server.lua("Reward.isEnabled = E2E.rewardEnabled")
