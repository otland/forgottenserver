"""Fighting, spells, runes, potions, death."""


def see(client, creature):
    client.wait("return g_map.getCreatureById(%d)" % creature)


def test_kill_and_loot(player, server, arena):
    client, someone = player
    x, y, z = arena
    rat = server.monster("Rat", x + 1, y, z, still=True)  # or it runs away when hurt
    see(client, rat)
    experience = someone.lua("return player:getExperience()")
    client.lua("g_game.setChaseMode(ChaseOpponent) g_game.attack(g_map.getCreatureById(%d))" % rat)
    server.wait("return not Monster(%d)" % rat, 30)
    client.wait("return not g_map.getCreatureById(%d) or g_map.getCreatureById(%d):isDead()" % (rat, rat))
    assert someone.lua("return player:getExperience()") > experience
    # the corpse is there on both sides, and opens
    corpse = server.wait("for _, i in ipairs(E2E.ground(%d, %d, %d)) do if i.items then return i end end "
                         "for dx = -2, 2 do for dy = -2, 2 do for _, i in ipairs(E2E.ground(%d + dx, %d + dy, %d)) do "
                         "if i.items then i.x, i.y = %d + dx, %d + dy return i end end end end"
                         % (x + 1, y, z, x, y, z, x, y))
    cx, cy = corpse.get("x", x + 1), corpse.get("y", y)
    client.wait("for _, t in ipairs(g_map.getTile({x=%d,y=%d,z=%d}):getItems()) do if t:getId() == %d then "
                "g_game.open(t) return true end end" % (cx, cy, z, corpse["client"]))
    client.wait("return T.state().containers.c0")


def test_attack_by_mouse(player, server, arena):
    client, _ = player
    x, y, z = arena
    rat = server.monster("Rat", x + 2, y, z, still=True)
    server.lua("local m = Monster(%d) m:setMaxHealth(10000) m:addHealth(10000)" % rat)
    see(client, rat)
    client.lua("g_game.setChaseMode(ChaseOpponent)")
    client.click_tile(x + 2, y, z, button=1, hold=["Alt_L"])
    client.wait("local c = g_game.getAttackingCreature() return c and c:getId() == %d" % rat)
    server.wait("local m = Monster(%d) return m and m:getHealth() < m:getMaxHealth() or not m" % rat, 20)
    server.lua("local m = Monster(%d) if m then m:remove() end" % rat)


def test_healing_spell(player):
    client, someone = player
    someone.lua("player:addHealth(-500)")
    client.wait("return g_game.getLocalPlayer():getHealth() == 500")
    client.say("exura")
    client.wait("local p = g_game.getLocalPlayer() return p:getHealth() > 500 and p:getMana() < 1000")
    state = someone.state
    assert (client.state["health"], client.state["mana"]) == (state["health"], state["mana"])


def test_rune_on_monster(player, server, arena):
    client, someone = player
    x, y, z = arena
    someone.give("backpack", slot=3)
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(2268, 5)")  # sudden death rune
    dragon = server.monster("Dragon", x + 3, y, z)
    see(client, dragon)
    client.wait("return T.state().inventory.s3")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("return T.state().containers.c0 and T.state().containers.c0.items[1]")
    client.lua("g_game.useWith(g_game.getContainers()[0]:getItem(0), g_map.getCreatureById(%d))" % dragon)
    client.wait("return T.state().containers.c0.items[1].count == 4")
    server.wait("local m = Monster(%d) return not m or m:getHealth() < m:getMaxHealth()" % dragon)
    server.lua("local m = Monster(%d) if m then m:remove() end" % dragon)


def test_potion(player):
    client, someone = player
    someone.lua("player:addHealth(-500)")
    someone.give("backpack", slot=3)
    potion = someone.give("health potion")
    client.wait("return T.state().inventory.s3 and T.state().health == 500")
    client.lua("g_game.open(g_game.getLocalPlayer():getInventoryItem(3))")
    client.wait("local c = T.state().containers.c0 return c and c.items[1] and c.items[1].id == %d" % potion)
    client.lua("g_game.useWith(g_game.getContainers()[0]:getItem(0), g_game.getLocalPlayer())")
    client.wait("return g_game.getLocalPlayer():getHealth() > 500")


def test_death_and_respawn(player, server, arena):
    client, someone = player
    mark = client.mark()
    someone.lua("player:addHealth(-player:getHealth())")
    client.event("onDeath", since=mark)
    server.wait("return not Player('%s')" % someone.name)
    corpse = [item for item in server.ground(*arena) if "dead" in item["name"]]
    assert corpse, "no corpse on the ground"
    client.lua("g_game.forceLogout()")
    client.logout()
    client.login(someone)
    temple = someone.lua("local p = player:getTown():getTemplePosition() return {x = p.x, y = p.y, z = p.z}")
    assert someone.state["position"] == temple == client.state["position"]
    assert someone.state["level"] < 100


def test_no_logout_in_fight(player, server, arena):
    client, someone = player
    someone.lua("local c = Condition(CONDITION_INFIGHT) c:setParameter(CONDITION_PARAM_TICKS, 60000) player:addCondition(c)")
    mark = client.mark()
    client.lua("g_game.safeLogout()")
    client.message("You may not logout during", mark)
    assert someone.state
    someone.lua("player:removeCondition(CONDITION_INFIGHT)")


def test_every_health_script_gets_positive_damage(player, server, arena):
    client, someone = player
    x, y, z = arena
    # the player already has the reward chest's health event; this one comes after it
    someone.lua("player:registerEvent('E2EHealth')")
    server.lua("E2E.seen = nil E2E.hooks.onHealthChange = function(creature, attacker, primary) E2E.seen = primary end")
    try:
        rat = server.monster("Rat", x + 3, y, z, still=True)
        server.lua("doTargetCombatHealth(%d, %d, COMBAT_PHYSICALDAMAGE, -50, -50, CONST_ME_NONE)"
                   % (rat, someone.lua("return player:getId()")))
        assert server.lua("return E2E.seen") == 50
        assert someone.lua("return player:getHealth()") == someone.lua("return player:getMaxHealth()") - 50
    finally:
        server.lua("E2E.hooks.onHealthChange = nil")
        someone.lua("player:unregisterEvent('E2EHealth')")
        server.lua("local m = Creature(%d) if m then m:remove() end" % rat)


def test_area_critical_hit(player, server, arena):
    client, someone = player
    x, y, z = arena
    someone.lua("""local c = Condition(CONDITION_ATTRIBUTES)
        c:setParameter(CONDITION_PARAM_TICKS, 60000)
        c:setParameter(CONDITION_PARAM_SPECIALSKILL_CRITICALHITCHANCE, 100)
        c:setParameter(CONDITION_PARAM_SPECIALSKILL_CRITICALHITAMOUNT, 50)
        player:addCondition(c)""")
    rat = server.monster("Rat", x + 3, y, z, still=True)
    server.lua("local m = Monster(%d) m:setMaxHealth(10000) m:setHealth(10000)" % rat)
    try:
        # 50% more on a critical hit, the same as with a single target
        server.lua("doAreaCombat(%d, COMBAT_PHYSICALDAMAGE, Position(%d, %d, %d), 0, -100, -100, CONST_ME_NONE)"
                   % (someone.lua("return player:getId()"), x + 3, y, z))
        assert server.lua("return Monster(%d):getHealth()" % rat) == 10000 - 150
    finally:
        server.lua("local m = Monster(%d) if m then m:remove() end" % rat)
