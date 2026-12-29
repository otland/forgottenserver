"""Imbuing: the item slots, the shrine window and the imbuements' effects."""
import re
import time

import pytest

from harness.server import quote

SPIKE_SWORD, WAR_HAMMER, MAGIC_PLATE_ARMOR, BOOTS_OF_HASTE, BACKPACK = 2383, 2391, 2472, 2195, 1988
FIERY_HEART, SHRINE = 10553, 27858


@pytest.fixture
def player(clients, character):
    """A knight with a backpack, who can wear the knight equipment."""
    someone = character(vocation=4)
    client = clients(1)[0]
    client.login(someone)
    someone.give("backpack", slot=3)
    return client, someone


def imbuement(server, name, tier):
    return server.lua("for id, i in ipairs(Imbuements.list) do if i.name == '%s' and i.tier == %d then return id end end"
                      % (name, tier))


def wear(someone, item_id, slot):
    assert someone.lua("return player:addItem(%d, 1, false, 1, %s) ~= nil" % (item_id, slot))


def imbue(someone, slot, imbuement_id, seconds=72000, item_slot=1):
    someone.lua("Imbuing.set(player:getSlotItem(%s), %d, %d, %d) Imbuing.update(player)"
                % (slot, item_slot, imbuement_id, seconds))


def monster(server, name, position, health=10000):
    """A creature that stays where it is; keep it away from the player, or it attacks."""
    return server.lua("local m = Game.createMonster('%s', Position(%d, %d, %d), false, true) m:setMaxHealth(%d) "
                      "m:setHealth(%d) m:changeSpeed(-1000) return m:getId()" % ((name,) + tuple(position) + (health, health)))


def test_item_slots(server):
    assert server.lua("return ItemType(%d):getImbuementSlots()" % MAGIC_PLATE_ARMOR) == 2
    types = server.lua("return ItemType(%d):getImbuementTypes()" % MAGIC_PLATE_ARMOR)
    assert types["elemental protection death"] == 3
    assert "critical hit" not in types
    assert server.lua("return ItemType(ITEM_CRYSTAL_COIN):getImbuementSlots()") == 0


def test_window_apply_and_remove(player, server, arena):
    client, someone = player
    x, y, z = arena
    scorch = imbuement(server, "Scorch", 1)
    wear(someone, SPIKE_SWORD, "CONST_SLOT_LEFT")
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(%d, 30) player:setBankBalance(100000)" % FIERY_HEART)
    server.lua("Game.createItem(%d, 1, Position(%d, %d, %d))" % (SHRINE, x + 1, y, z))
    shrine_client_id = server.lua("return ItemType(%d):getClientId()" % SHRINE)

    # the shrine is used on the sword
    client.wait("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
                "return true end end" % (x + 1, y, z, shrine_client_id))
    mark = client.mark()
    client.lua("for _, i in ipairs(g_map.getTile({x=%d, y=%d, z=%d}):getItems()) do if i:getId() == %d then "
               "g_game.useWith(i, g_game.getLocalPlayer():getInventoryItem(InventorySlotLeft)) end end"
               % (x + 1, y, z, shrine_client_id))
    item_id, tier, slots, active, available, materials = client.event("onImbuementItem", since=mark)
    assert item_id == server.lua("return ItemType(%d):getClientId()" % SPIKE_SWORD)
    assert slots == 2
    assert not active
    ids = [entry["id"] for entry in available]
    assert scorch in ids
    # sword imbuements, not armour ones
    assert imbuement(server, "Lich Shroud", 1) not in ids
    # the materials the player has
    assert server.lua("return ItemType(%d):getClientId()" % FIERY_HEART) in materials

    # Basic Scorch with protection always works: 5000 gold and 10000 for the protection
    mark = client.mark()
    client.lua("g_game.applyImbuement(0, %d, true)" % scorch)
    client.message("You imbued your spike sword with Basic Scorch.", mark)
    # 20 hours, running while the sword is worn
    imbued, seconds = someone.lua("return {Imbuing.get(player:getSlotItem(CONST_SLOT_LEFT), 1)}")
    assert imbued == scorch and 72000 - 5 <= seconds <= 72000
    assert someone.lua("return player:getBankBalance()") == 100000 - 15000
    assert someone.lua("return player:getItemCount(%d)" % FIERY_HEART) == 5

    # the same kind twice is refused
    client.lua("g_game.applyImbuement(1, %d, true)" % scorch)
    client.message("The item already has an imbuement of this kind.", mark)

    # the description shows it
    assert re.search(r"\nImbuements: \(Basic Scorch (20:00|19:59)h, Empty Slot\)\.\n",
                     someone.lua("return player:getSlotItem(CONST_SLOT_LEFT):getDescription(1)"))

    # removing it costs 15000
    client.lua("g_game.clearImbuement(0)")
    server.wait("return Imbuing.get(Player(%d):getSlotItem(CONST_SLOT_LEFT), 1) == nil" % someone.lua("return player:getId()"))
    assert someone.lua("return player:getBankBalance()") == 100000 - 30000
    client.lua("g_game.closeImbuingWindow()")


def test_failure_loses_the_materials(player, server):
    client, someone = player
    scorch = imbuement(server, "Scorch", 1)
    wear(someone, SPIKE_SWORD, "CONST_SLOT_LEFT")
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(%d, 25) player:setBankBalance(5000)" % FIERY_HEART)
    server.lua("E2E.random = math.random math.random = function(a, b) if a == 100 and not b then return 100 end "
               "return E2E.random(a, b) end")
    try:
        assert someone.lua("return Imbuing.open(player, player:getSlotItem(CONST_SLOT_LEFT))")
        assert not someone.lua("return Imbuing.apply(player, 1, %d, false)" % scorch)
    finally:
        server.lua("math.random = E2E.random")
    assert someone.lua("return Imbuing.get(player:getSlotItem(CONST_SLOT_LEFT), 1)") is None
    assert someone.lua("return {player:getBankBalance(), player:getItemCount(%d)}" % FIERY_HEART) == [0, 0]


def test_skills_critical_and_leech(player, server):
    client, someone = player
    wear(someone, WAR_HAMMER, "CONST_SLOT_LEFT")
    club = someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)")
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Bash", 3), item_slot=1)
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Strike", 3), item_slot=2)
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Vampirism", 3), item_slot=3)
    assert someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)") == club + 4
    assert someone.lua("return {player:getSpecialSkill(SPECIALSKILL_CRITICALHITCHANCE), "
                       "player:getSpecialSkill(SPECIALSKILL_CRITICALHITAMOUNT), "
                       "player:getSpecialSkill(SPECIALSKILL_LIFELEECHCHANCE), "
                       "player:getSpecialSkill(SPECIALSKILL_LIFELEECHAMOUNT)}") == [10, 50, 100, 2500]

    # taking the weapon off takes the effects away
    someone.lua("player:getSlotItem(CONST_SLOT_LEFT):moveTo(player:getSlotItem(CONST_SLOT_BACKPACK)) Imbuing.update(player)")
    assert someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)") == club
    assert someone.lua("return player:getSpecialSkill(SPECIALSKILL_CRITICALHITCHANCE)") == 0


def test_speed_and_capacity(player, server):
    client, someone = player
    wear(someone, BOOTS_OF_HASTE, "CONST_SLOT_FEET")
    speed = someone.lua("return player:getSpeed()")
    capacity, free = someone.lua("return {player:getCapacity(), player:getFreeCapacity()}")
    imbue(someone, "CONST_SLOT_FEET", imbuement(server, "Swiftness", 3))
    # 30 in Tibia's units is 60 in the server's
    assert someone.lua("return player:getSpeed()") == speed + 60
    imbue(someone, "CONST_SLOT_BACKPACK", imbuement(server, "Featherweight", 3))
    assert someone.lua("return player:getCapacity()") == capacity + capacity * 15 // 100
    assert someone.lua("return player:getFreeCapacity()") == free + capacity * 15 // 100

    someone.lua("Imbuing.clear(player:getSlotItem(CONST_SLOT_FEET), 1) Imbuing.clear(player:getSlotItem(CONST_SLOT_BACKPACK), 1) "
                "Imbuing.update(player)")
    assert someone.lua("return {player:getSpeed(), player:getCapacity()}") == [speed, capacity]


def test_protection(player, server, arena):
    client, someone = player
    x, y, z = arena
    wear(someone, MAGIC_PLATE_ARMOR, "CONST_SLOT_ARMOR")
    imbue(someone, "CONST_SLOT_ARMOR", imbuement(server, "Lich Shroud", 3))
    someone.lua("player:setMaxHealth(10000) player:addHealth(10000)")
    health = someone.lua("return player:getHealth()")
    rat = monster(server, "Rat", (x + 3, y, z))
    pid = someone.lua("return player:getId()")
    try:
        # Powerful Lich Shroud: 10% less death damage
        server.lua("doTargetCombat(%d, %d, COMBAT_DEATHDAMAGE, -100, -100, CONST_ME_NONE)" % (rat, pid))
        assert someone.lua("return player:getHealth()") == health - 90
    finally:
        server.lua("Creature(%d):remove()" % rat)


def test_elemental_damage(player, server, arena):
    """Half of a weapon hit becomes fire before it is blocked: each half meets its own defences."""
    client, someone = player
    x, y, z = arena
    wear(someone, SPIKE_SWORD, "CONST_SLOT_LEFT")
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Scorch", 3))
    assert someone.lua("return {player:getWeaponConversion()}") == [server.lua("return COMBAT_FIREDAMAGE"), 50]
    client.lua("g_game.setChaseMode(DontChase)")

    def attack(target):
        client.wait("return g_map.getCreatureById(%d)" % target)
        client.lua("g_game.attack(g_map.getCreatureById(%d))" % target)

    # a rat's hits are split into physical and fire damage
    rat = monster(server, "Rat", (x + 1, y, z))
    server.lua("E2E.seen = {} E2E.hooks.onHealthChange = function(creature, attacker, primary, primaryType, secondary, "
               "secondaryType) if creature:getId() == %d then E2E.seen[#E2E.seen + 1] = {primaryType, secondaryType} end end"
               % rat)
    server.lua("Creature(%d):registerEvent('E2EHealth')" % rat)
    try:
        attack(rat)
        assert server.wait("return E2E.seen[1]", 20) == [server.lua("return COMBAT_PHYSICALDAMAGE"),
                                                         server.lua("return COMBAT_FIREDAMAGE")]
    finally:
        client.lua("g_game.cancelAttack()")
        server.lua("E2E.hooks.onHealthChange = nil local m = Creature(%d) if m then m:remove() end" % rat)

    # a tormented ghost is immune to physical damage, not to fire: the fire half hurts it
    ghost = monster(server, "Tormented Ghost", (x + 1, y, z))
    try:
        attack(ghost)
        server.wait("local m = Creature(%d) return m and m:getHealth() < m:getMaxHealth()" % ghost, 30)
    finally:
        client.lua("g_game.cancelAttack()")
        server.lua("local m = Creature(%d) if m then m:remove() end" % ghost)

    # taking the sword off ends it
    someone.lua("player:getSlotItem(CONST_SLOT_LEFT):moveTo(player:getSlotItem(CONST_SLOT_BACKPACK)) Imbuing.update(player)")
    assert someone.lua("return {player:getWeaponConversion()}") == [server.lua("return COMBAT_NONE"), 0]


def test_protection_under_magic_shield(player, server, arena):
    """The protection also reduces a hit taken by magic shield, and what is left of it for the health only once."""
    client, someone = player
    x, y, z = arena
    wear(someone, MAGIC_PLATE_ARMOR, "CONST_SLOT_ARMOR")
    imbue(someone, "CONST_SLOT_ARMOR", imbuement(server, "Lich Shroud", 3))
    someone.lua("player:setMaxHealth(10000) player:addHealth(10000) player:setMaxMana(1000) player:addMana(1000) "
                "local c = Condition(CONDITION_MANASHIELD) c:setParameter(CONDITION_PARAM_TICKS, 60000) player:addCondition(c)")
    rat = monster(server, "Rat", (x + 3, y, z))
    pid = someone.lua("return player:getId()")
    try:
        health, mana = someone.lua("return {player:getHealth(), player:getMana()}")
        server.lua("doTargetCombat(%d, %d, COMBAT_DEATHDAMAGE, -100, -100, CONST_ME_NONE)" % (rat, pid))
        assert someone.lua("return {player:getHealth(), player:getMana()}") == [health, mana - 90]

        # 90 of 100: 50 from the mana, the other 40 from the health
        someone.lua("player:addMana(-player:getMana() + 50)")
        server.lua("doTargetCombat(%d, %d, COMBAT_DEATHDAMAGE, -100, -100, CONST_ME_NONE)" % (rat, pid))
        assert someone.lua("return {player:getHealth(), player:getMana()}") == [health - 40, 0]
    finally:
        server.lua("Creature(%d):remove()" % rat)
        someone.lua("player:removeCondition(CONDITION_MANASHIELD)")


def test_time_runs_out(player, server):
    client, someone = player
    wear(someone, WAR_HAMMER, "CONST_SLOT_LEFT")
    club = someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)")
    mark = client.mark()
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Bash", 1), seconds=2)
    assert someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)") == club + 1
    client.message("Your Basic Bash imbuement on your war hammer has run out.", mark)
    assert someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)") == club

    # the time stands still in a protection zone
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Bash", 1), seconds=100)
    back = someone.lua("local p = player:getPosition() return {p.x, p.y, p.z}")
    someone.lua("player:teleportTo(player:getTown():getTemplePosition())")
    try:
        assert someone.lua("return player:getTile():hasFlag(TILESTATE_PROTECTIONZONE)")
        before = someone.lua("return select(2, Imbuing.get(player:getSlotItem(CONST_SLOT_LEFT), 1))")
        time.sleep(2.5)
        assert someone.lua("return select(2, Imbuing.get(player:getSlotItem(CONST_SLOT_LEFT), 1))") == before
    finally:
        someone.lua("player:teleportTo(Position(%d, %d, %d))" % tuple(back))


def test_paralysis_deflection(player, server):
    client, someone = player
    wear(someone, BOOTS_OF_HASTE, "CONST_SLOT_FEET")
    vibrancy = imbuement(server, "Vibrancy", 3)
    server.lua("E2E.chance = Imbuements.list[%d].effect.chance Imbuements.list[%d].effect.chance = 100" % (vibrancy, vibrancy))
    try:
        imbue(someone, "CONST_SLOT_FEET", vibrancy)
        # in one call, as the next second can already deflect it
        assert someone.lua("local c = Condition(CONDITION_PARALYZE) c:setParameter(CONDITION_PARAM_TICKS, 20000) "
                           "c:setFormula(-0.9, 0, -0.9, 0) player:addCondition(c) "
                           "return player:getCondition(CONDITION_PARALYZE) ~= nil")
        server.wait("return Player(%d):getCondition(CONDITION_PARALYZE) == nil" % someone.lua("return player:getId()"))
    finally:
        server.lua("Imbuements.list[%d].effect.chance = E2E.chance" % vibrancy)


def test_kept_after_logout(player, server):
    client, someone = player
    wear(someone, WAR_HAMMER, "CONST_SLOT_LEFT")
    club = someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)")
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Bash", 3), seconds=5000)

    client.logout()
    client.login(someone)
    assert someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)") == club + 4
    seconds = someone.lua("return select(2, Imbuing.get(player:getSlotItem(CONST_SLOT_LEFT), 1))")
    assert 5000 - 15 <= seconds < 5000


def test_effects_follow_the_item(player, server):
    """Moving the item in the client takes the effects away and brings them back at once."""
    client, someone = player
    wear(someone, WAR_HAMMER, "CONST_SLOT_LEFT")
    club = someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)")
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Bash", 3))
    pid = someone.lua("return player:getId()")

    client.wait("return g_game.getLocalPlayer():getInventoryItem(InventorySlotLeft) ~= nil")
    client.lua("g_game.move(g_game.getLocalPlayer():getInventoryItem(InventorySlotLeft), "
               "{x=65535, y=InventorySlotBack, z=0}, 1)")
    server.wait("return Player(%d):getEffectiveSkillLevel(SKILL_CLUB) == %d" % (pid, club))

    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(InventorySlotBack))")
    client.wait("for _, c in pairs(g_game.getContainers()) do if c:getItem(0) then return true end end")
    client.lua("for _, c in pairs(g_game.getContainers()) do "
               "g_game.move(c:getItem(0), {x=65535, y=InventorySlotLeft, z=0}, 1) end")
    server.wait("return Player(%d):getEffectiveSkillLevel(SKILL_CLUB) == %d" % (pid, club + 4))


def test_effects_after_a_kick(player, server):
    """A player who is kicked (or dies) does not log out, and gets the same id again: the effects come back."""
    client, someone = player
    wear(someone, WAR_HAMMER, "CONST_SLOT_LEFT")
    club = someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)")
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Bash", 3), seconds=5000)
    assert someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)") == club + 4

    someone.lua("player:remove()")
    client.wait("return not g_game.isOnline()", 15)
    client.logout()
    client.login(someone)
    assert someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)") == club + 4


def test_effects_leave_with_the_item(player, server):
    """An item that leaves its slot without being moved by the player (a trade, a script) takes its effects along."""
    client, someone = player
    speed = someone.lua("return player:getSpeed()")
    wear(someone, BOOTS_OF_HASTE, "CONST_SLOT_FEET")
    imbue(someone, "CONST_SLOT_FEET", imbuement(server, "Swiftness", 3))
    assert someone.lua("return player:getSpeed()") > speed + 60
    imbue(someone, "CONST_SLOT_BACKPACK", imbuement(server, "Featherweight", 3))

    someone.lua("player:getSlotItem(CONST_SLOT_FEET):remove() player:getSlotItem(CONST_SLOT_BACKPACK):remove()")
    pid = someone.lua("return player:getId()")
    server.wait("local p = Player(%d) return p:getSpeed() == %d and p:getCapacityBonus() == 0" % (pid, speed))


def test_window_needs_the_shrine(player, server, arena):
    """The window's requests are only taken while the player is next to the shrine it was opened at."""
    client, someone = player
    x, y, z = arena
    scorch = imbuement(server, "Scorch", 1)
    wear(someone, SPIKE_SWORD, "CONST_SLOT_LEFT")
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(%d, 30) player:setBankBalance(100000)" % FIERY_HEART)
    server.lua("Game.createItem(%d, 1, Position(%d, %d, %d))" % (SHRINE, x + 1, y, z))
    assert someone.lua("return Imbuing.open(player, player:getSlotItem(CONST_SLOT_LEFT), "
                       "Tile(Position(%d, %d, %d)):getItemById(%d))" % (x + 1, y, z, SHRINE))

    someone.lua("player:teleportTo(Position(%d, %d, %d))" % (x - 3, y, z))
    mark = client.mark()
    assert not someone.lua("return Imbuing.apply(player, 1, %d, true)" % scorch)
    client.message("You are not at the shrine.", mark)
    assert someone.lua("return Imbuing.get(player:getSlotItem(CONST_SLOT_LEFT), 1)") is None
    assert someone.lua("return player:getBankBalance()") == 100000

    # back at the shrine, the window has been closed: it has to be opened again
    someone.lua("player:teleportTo(Position(%d, %d, %d))" % (x, y, z))
    assert not someone.lua("return Imbuing.apply(player, 1, %d, true)" % scorch)
    assert someone.lua("return Imbuing.open(player, player:getSlotItem(CONST_SLOT_LEFT), "
                       "Tile(Position(%d, %d, %d)):getItemById(%d))" % (x + 1, y, z, SHRINE))
    assert someone.lua("return Imbuing.apply(player, 1, %d, true)" % scorch)
    someone.lua("Imbuing.close(player)")


def test_window_follows_the_item_in_its_container(player, server):
    """The materials and coins taken from the item's container move it there: the next request still finds it."""
    client, someone = player
    scorch, vampirism = imbuement(server, "Scorch", 1), imbuement(server, "Vampirism", 1)
    # the backpack, front to back: the coins, the materials, the sword and an identical sword behind it
    someone.lua("local bp = player:getSlotItem(CONST_SLOT_BACKPACK) bp:addItem(%d) bp:addItem(%d):setCustomAttribute('e2e', 1) "
                "bp:addItem(10602, 25) bp:addItem(%d, 25) for _ = 1, 3 do bp:addItem(ITEM_PLATINUM_COIN, 100) end "
                "bp:addItem(ITEM_CRYSTAL_COIN, 3) player:setBankBalance(0)" % (SPIKE_SWORD, SPIKE_SWORD, FIERY_HEART))
    find = ("local bp = player:getSlotItem(CONST_SLOT_BACKPACK) for i = 0, bp:getSize() - 1 do local it = bp:getItem(i) "
            "if it:getId() == %d and (it:getCustomAttribute('e2e') ~= nil) == %s then return %s end end")
    assert someone.lua((find % (SPIKE_SWORD, "true", "Imbuing.open(player, it)")))
    assert someone.lua("return Imbuing.apply(player, 1, %d, true)" % scorch)
    assert someone.lua("return Imbuing.apply(player, 2, %d, true)" % vampirism)
    assert someone.lua("return player:getMoney()") == 30000

    imbued = someone.lua(find % (SPIKE_SWORD, "true", "{(Imbuing.get(it, 1)), (Imbuing.get(it, 2))}"))
    assert imbued == [scorch, vampirism]
    assert someone.lua(find % (SPIKE_SWORD, "false", "Imbuing.get(it, 1) == nil and Imbuing.get(it, 2) == nil"))

    # clearing it takes coins again
    assert someone.lua("return Imbuing.remove(player, 1)")
    assert someone.lua("return Imbuing.remove(player, 2)")
    assert someone.lua(find % (SPIKE_SWORD, "true", "Imbuing.get(it, 1) == nil and Imbuing.get(it, 2) == nil"))
    assert someone.lua("return player:getMoney()") == 0
    someone.lua("Imbuing.close(player)")


def test_speed_kept_after_a_reload(player, server):
    """A reload of the scripts does not give the speed of the worn imbuements again."""
    client, someone = player
    speed = someone.lua("return player:getSpeed()")
    wear(someone, BOOTS_OF_HASTE, "CONST_SLOT_FEET")
    imbue(someone, "CONST_SLOT_FEET", imbuement(server, "Swiftness", 3))
    imbued = someone.lua("return player:getSpeed()")
    assert imbued > speed + 60

    server.lua("addEvent(function() Game.reload(RELOAD_TYPE_SCRIPTS) E2E.reloaded = true end, 10)")
    server.wait("return E2E.reloaded", 30)
    server.lua("E2E.reloaded = nil")
    # a few of the imbuements' seconds after it
    time.sleep(2.5)
    assert someone.lua("return player:getSpeed()") == imbued

    # a logout that does not happen takes the speed away, and it comes back once
    someone.lua("Imbuing.forget(player, true)")
    assert someone.lua("return player:getSpeed()") == imbued - 60
    someone.lua("Imbuing.update(player)")
    assert someone.lua("return player:getSpeed()") == imbued


@pytest.fixture
def classic_slots(server):
    """classicEquipmentSlots = true, which lets any item be held in a hand."""
    original = server.lua("local f = io.open('config.lua') local s = f:read('a') f:close() return s")
    server.lua("local f = io.open('config.lua', 'a') f:write('\\nclassicEquipmentSlots = true\\n') f:close() "
               "assert(Game.reload(RELOAD_TYPE_CONFIG))")
    assert server.lua("return configManager.getBoolean(configKeys.CLASSIC_EQUIPMENT_SLOTS)")
    yield
    server.lua("local f = io.open('config.lua', 'w') f:write(%s) f:close() assert(Game.reload(RELOAD_TYPE_CONFIG))"
               % quote(original))


def test_no_effects_from_armour_in_a_hand(player, server, classic_slots):
    """Under classic equipment slots any item can be held in a hand: only weapons and shields work there."""
    client, someone = player
    speed = someone.lua("return player:getSpeed()")
    wear(someone, BOOTS_OF_HASTE, "CONST_SLOT_LEFT")
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Swiftness", 3))
    wear(someone, MAGIC_PLATE_ARMOR, "CONST_SLOT_RIGHT")
    imbue(someone, "CONST_SLOT_RIGHT", imbuement(server, "Lich Shroud", 3))
    assert someone.lua("return player:getSpeed()") == speed
    assert someone.lua("local active = Imbuing.getActive(player) return active == nil or #active.ids == 0")
    # a weapon in a hand still works
    someone.lua("player:getSlotItem(CONST_SLOT_LEFT):remove() player:getSlotItem(CONST_SLOT_RIGHT):remove()")
    wear(someone, WAR_HAMMER, "CONST_SLOT_LEFT")
    club = someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)")
    imbue(someone, "CONST_SLOT_LEFT", imbuement(server, "Bash", 3))
    assert someone.lua("return player:getEffectiveSkillLevel(SKILL_CLUB)") == club + 4


def test_cyclopedia_base_capacity(player, server):
    """The Cyclopedia's general stats show the capacity with the Featherweight bonus, and the base capacity without."""
    client, someone = player
    base = someone.lua("return player:getCapacity()")
    imbue(someone, "CONST_SLOT_BACKPACK", imbuement(server, "Featherweight", 3))
    client.lua("modules.game_cyclopedia.show('character')")
    try:
        client.lua("E2EStats = nil connect(g_game, {onParseCyclopediaCharacterGeneralStats = "
                   "function(stats) E2EStats = {stats.capacity, stats.baseCapacity} end})")
        client.lua("g_game.requestCharacterInfo(0, 1)")  # general stats
        assert client.wait("return E2EStats") == [base + base * 15 // 100, base]
    finally:
        client.lua("modules.game_cyclopedia.hide()")
