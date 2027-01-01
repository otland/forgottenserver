"""Item tiers: stored on items of a classification, shown on look, sent to the client and kept over a relogin."""
from harness.server import quote
from scenarios.test_items import client_ground

SKULL_WHITE = 3

CLASSIFIED = ("local id = 100 while id < 50000 do local t = ItemType(id) "
              "if t:getClassification() > 0 and t:isPickupable() and t:getWeaponType() ~= WEAPON_NONE "
              "and not t:isStackable() and t:getName() ~= '' then return id end id = id + 1 end")


def test_tier_set_shown_and_kept(player, server, arena):
    client, someone = player
    x, y, z = arena
    weapon = server.lua(CLASSIFIED)
    assert weapon, "the item list has no weapon with a classification"
    client_id = server.lua("return ItemType(%d):getClientId()" % weapon)
    classification = server.lua("return ItemType(%d):getClassification()" % weapon)

    # only classified items take a tier, and only up to 10
    assert server.lua("local i = Game.createItem(ItemType('meat'):getId(), 1) local ok = i:setTier(1) "
                      "local t = i:getTier() i:remove() return {ok, t}") == [False, 0]
    assert server.lua("local i = Game.createItem(%d, 1) local ok = i:setTier(11) i:remove() return ok" % weapon) is False

    server.lua("Game.createItem(%d, 1, Position(%d, %d, %d)):setTier(3)" % (weapon, x + 1, y, z))
    client.wait(client_ground(x + 1, y, z, client_id))
    find = ("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
            % (x + 1, y, z, client_id))
    assert client.lua(find + "return i:getTier() end end") == 3

    mark = client.mark()
    client.click_tile(x + 1, y, z, hold=["Shift_L"])
    assert "Classification: %d Tier: 3 (" % classification in client.message("You see", mark)

    # a tier change reaches the client of a player holding the item
    someone.give("backpack", slot=3)
    someone.lua("local i = Tile(Position(%d, %d, %d)):getItemById(%d) i:moveTo(player:getSlotItem(CONST_SLOT_BACKPACK))"
                % (x + 1, y, z, weapon))
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):getItem(0):setTier(5)")
    assert someone.lua("return player:getSlotItem(CONST_SLOT_BACKPACK):getItem(0):getTier()") == 5

    client.logout()
    someone.server.wait("return not Player('%s')" % someone.name)
    client.login(someone)
    assert someone.lua("return player:getSlotItem(CONST_SLOT_BACKPACK):getItem(0):getTier()") == 5

    # tier 0 removes the attribute
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):getItem(0):setTier(0)")
    assert someone.lua("return player:getSlotItem(CONST_SLOT_BACKPACK):getItem(0):hasAttribute(ITEM_ATTRIBUTE_TIER)") is False


HEAD, ARMOR, LEFT = 1, 4, 6
FATAL, DODGE, MOMENTUM = 13, 14, 15


def classified(server, slot_bit=None, weapon=False):
    """A classified item for a slot (a bit of the slot position) or a weapon."""
    if weapon:
        check = "t:getWeaponType() == WEAPON_SWORD"
    else:
        check = "bit.band(t:getSlotPosition(), %d) ~= 0 and t:getWeaponType() == WEAPON_NONE" % slot_bit
    found = server.lua("for id = 100, 65000 do local t = ItemType(id) if t:getClassification() > 0 and t:getName() ~= '' "
                       "and %s then return id end end" % check)
    assert found, "no classified item for %s" % (slot_bit or "weapon")
    return found


def equip(someone, item, slot, tier):
    someone.lua("local item = player:addItem(%d, 1, false, 1, %d) assert(item, 'not equipped') "
                "assert(item:setTier(%d))" % (item, slot, tier))


def chance(a, b, c, tier):
    return a * tier * tier + b * tier + c


def test_chances_in_the_skills(player, server, arena):
    client, someone = player
    sword = classified(server, weapon=True)
    armor = classified(server, 8)
    helmet = classified(server, 1)

    equip(someone, sword, LEFT, 1)
    client.wait("return g_game.getLocalPlayer():getSkillLevel(%d) == 50" % FATAL)

    # this item list has no classified boots, which would raise the other chances
    equip(someone, armor, ARMOR, 2)
    equip(someone, helmet, HEAD, 1)
    expected = [round(chance(0.05, 0.4, 0.05, 1) * 100), round(chance(0.0307576, 0.440697, 0.026, 2) * 100),
                round(chance(0.05, 1.9, 0.05, 1) * 100)]
    client.wait("local p = g_game.getLocalPlayer() return p:getSkillLevel(%d) == %d and p:getSkillLevel(%d) == %d "
                "and p:getSkillLevel(%d) == %d" % (FATAL, expected[0], DODGE, expected[1], MOMENTUM, expected[2]))

    # taking the weapon off removes its chance
    someone.lua("player:getSlotItem(CONST_SLOT_LEFT):remove()")
    client.wait("return g_game.getLocalPlayer():getSkillLevel(%d) == 0" % FATAL)

    assert ("(%0.2f%% Ruse)" % chance(0.0307576, 0.440697, 0.026, 2)) in someone.lua(
        "return player:getSlotItem(CONST_SLOT_ARMOR):getDescription(1)")


def test_onslaught(player, server, arena):
    client, someone = player
    x, y, z = arena
    equip(someone, classified(server, weapon=True), LEFT, 10)
    hits = someone.lua("""
        local rat = Game.createMonster("rat", Position(%d, %d, %d), false, true)
        rat:setMaxHealth(1000000) rat:addHealth(1000000)
        local seen = {}
        for i = 1, 200 do
            local before = rat:getHealth()
            doTargetCombat(player, rat, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)
            seen[tostring(before - rat:getHealth())] = true
        end
        rat:remove()
        local list = {} for k in pairs(seen) do list[#list + 1] = tonumber(k) end table.sort(list) return list""" % (x + 1, y, z))
    assert hits == [100, 160]



def test_onslaught_on_a_critical_hit(player, server, arena):
    client, someone = player
    x, y, z = arena
    equip(someone, classified(server, weapon=True), LEFT, 10)
    someone.lua("""local c = Condition(CONDITION_ATTRIBUTES)
        c:setParameter(CONDITION_PARAM_TICKS, 60000)
        c:setParameter(CONDITION_PARAM_SPECIALSKILL_CRITICALHITCHANCE, 100)
        c:setParameter(CONDITION_PARAM_SPECIALSKILL_CRITICALHITAMOUNT, 50)
        player:addCondition(c)""")
    # every hit is critical (150 of 100); onslaught adds 60% of that, alone or in an area
    for combat in ("doTargetCombat(player, rat, COMBAT_PHYSICALDAMAGE, -100, -100, CONST_ME_NONE)",
                   "doAreaCombat(player, COMBAT_PHYSICALDAMAGE, rat:getPosition(), 0, -100, -100, CONST_ME_NONE)"):
        hits = someone.lua("""
            local rat = Game.createMonster("rat", Position(%d, %d, %d), false, true)
            rat:setMaxHealth(1000000) rat:addHealth(1000000)
            local seen = {}
            for i = 1, 200 do
                local before = rat:getHealth()
                %s
                seen[tostring(before - rat:getHealth())] = true
            end
            rat:remove()
            local list = {} for k in pairs(seen) do list[#list + 1] = tonumber(k) end table.sort(list) return list"""
                           % (x + 1, y, z, combat))
        assert hits == [150, 240], combat

def test_ruse(player, server, arena):
    client, someone = player
    x, y, z = arena
    equip(someone, classified(server, 8), ARMOR, 10)
    mark = client.mark()
    dodged = someone.lua("""
        player:setMaxHealth(1000000) player:addHealth(1000000)
        local rat = Game.createMonster("rat", Position(%d, %d, %d), false, true)
        local dodged = 0
        for i = 1, 200 do
            local before = player:getHealth()
            doTargetCombat(rat, player, COMBAT_PHYSICALDAMAGE, -10, -10, CONST_ME_NONE)
            if player:getHealth() == before then dodged = dodged + 1 end
        end
        rat:remove()
        return dodged""" % (x + 1, y, z))
    assert 0 < dodged < 100
    client.message("You dodged an attack.", mark)


def test_ruse_still_counts_as_an_attack(two_players, server):
    """An area attack that one player dodges still gives the attacker the skull and the fight."""
    (_, attacker), (_, target) = two_players
    equip(target, classified(server, 8), ARMOR, 10)
    first_dodge = target.lua("""
        player:setMaxHealth(1000000) player:addHealth(1000000)
        local attacker = Player(%s)
        local function reset()
            attacker:removeCondition(CONDITION_INFIGHT, CONDITIONID_DEFAULT)
            player:removeCondition(CONDITION_INFIGHT, CONDITIONID_DEFAULT)
        end
        local found
        for i = 1, 1000 do
            reset()
            player:addHealth(1000000)
            local before = player:getHealth()
            doAreaCombat(attacker, COMBAT_FIREDAMAGE, player:getPosition(), 0, -1000, -1000, CONST_ME_NONE)
            if player:getHealth() == before then
                found = {attacker:isPzLocked(), attacker:getSkull(), player:getCondition(CONDITION_INFIGHT, CONDITIONID_DEFAULT) ~= nil}
                break
            end
        end
        reset()
        return found""" % quote(attacker.name))
    assert first_dodge == [True, SKULL_WHITE, True]


def test_momentum(player, server, arena):
    client, someone = player
    equip(someone, classified(server, 1), HEAD, 10)
    mark = client.mark()
    someone.lua("""
        local cooldown = Condition(CONDITION_SPELLCOOLDOWN, CONDITIONID_DEFAULT)
        cooldown:setParameter(CONDITION_PARAM_SUBID, 1)
        cooldown:setParameter(CONDITION_PARAM_TICKS, 120000)
        player:addCondition(cooldown)
        local fight = Condition(CONDITION_INFIGHT)
        fight:setParameter(CONDITION_PARAM_TICKS, 60000)
        player:addCondition(fight)""")
    client.message("Momentum was triggered.", mark, timeout=60)
    left = someone.lua("return player:getCondition(CONDITION_SPELLCOOLDOWN, CONDITIONID_DEFAULT, 1):getEndTime() - os.mtime()")
    assert left < 118000
