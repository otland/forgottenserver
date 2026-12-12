"""Reloading scripts while creatures use what is reloaded."""
import pytest

from harness.server import quote


@pytest.mark.parametrize("kind", ["RELOAD_TYPE_SCRIPTS", "RELOAD_TYPE_SPELLS", "RELOAD_TYPE_ALL"])
def test_monster_casts_after_reload(player, server, arena, kind):
    _, someone = player
    x, y, z = arena
    someone.lua("player:setMaxHealth(100000) player:addHealth(100000)")
    server.monster("War Golem", x + 2, y, z)  # its attacks include spells from data/scripts/spells
    server.wait("return Player('%s'):getHealth() < 100000" % someone.name)
    server.lua("addEvent(function() Game.reload(%s) E2E.reloaded = true end, 50)" % kind)
    server.wait("return E2E.reloaded", 30)
    server.lua("E2E.reloaded = nil E2E.health = Player('%s'):getHealth()" % someone.name)
    server.wait("return Player('%s'):getHealth() < E2E.health - 1000" % someone.name, 60)


MEMORY = """
collectgarbage("collect")
collectgarbage("collect")
local functions = 0
for _, value in pairs(debug.getregistry()) do
    if type(value) == "table" then
        local count = 0
        for _, entry in pairs(value) do
            if type(entry) == "function" then
                count = count + 1
            end
        end
        functions = math.max(functions, count)
    end
end
return {kb = collectgarbage("count"), functions = functions}
"""


def reload_scripts(server, times):
    for _ in range(times):
        server.lua("addEvent(function() Game.reload(RELOAD_TYPE_SCRIPTS) E2E.reloaded = true end, 10)")
        server.wait("return E2E.reloaded", 30)


def test_reload_frees_old_scripts(server):
    reload_scripts(server, 2)
    before = server.lua(MEMORY)
    reload_scripts(server, 10)
    after = server.lua(MEMORY)
    print("before", before, "after", after)
    # the largest table of functions in the registry is the event table of the scripts
    assert after["functions"] <= before["functions"]
    # keeping the old scripts costs about 1.5 MB per reload
    assert (after["kb"] - before["kb"]) / 10 < 100


@pytest.mark.parametrize("kind", ["RELOAD_TYPE_ITEMS", "RELOAD_TYPE_WEAPONS"])
def test_reload_frees_what_it_replaces(server, kind):
    # LeakSanitizer reports at shutdown what a reload replaced without freeing, such as the weapons
    for _ in range(3):
        server.lua("addEvent(function() Game.reload(%s) E2E.reloaded = true end, 10)" % kind)
        server.wait("return E2E.reloaded", 60)
        server.lua("E2E.reloaded = nil")


# the event callbacks registered by data/scripts, from the upvalues of Event
CALLBACKS = """
local index, i = getmetatable(Event).__index, 1
while true do
    local name, value = debug.getupvalue(index, i)
    if not name then break end
    if name == "EventData" then
        local count = 0
        for _, events in pairs(value) do count = count + events.maxn end
        return count
    end
    i = i + 1
end
"""


@pytest.mark.parametrize("kind", ["RELOAD_TYPE_SCRIPTS", "RELOAD_TYPE_ALL"])
def test_reload_does_not_register_callbacks_again(server, kind):
    before = server.lua(CALLBACKS)
    assert before > 0
    quests = server.lua("return #Game.getQuests()")
    for _ in range(2):
        server.lua("addEvent(function() Game.reload(%s) E2E.reloaded = true end, 10)" % kind)
        server.wait("return E2E.reloaded", 60)
        server.lua("E2E.reloaded = nil")
    assert server.lua(CALLBACKS) == before
    assert server.lua("return #Game.getQuests()") == quests


def test_reload_items_keeps_what_script_weapons_set(server):
    # a revscript weapon writes into the item type, which /reload items replaces from items.xml
    fields = ("local t = ItemType(%d) local a = t:getAbilities() return {t:getAttack(), t:getDefense(), "
              "t:getExtraDefense(), t:getShootRange(), t:getHitChance(), t:getWeaponType(), a.elementDamage, "
              "a.elementType}")
    item = server.lua("return ItemType('crossbow'):getId()")
    before = server.lua(fields % item)
    # weapons are made while the scripts load, so this one goes in a script of its own
    script = ("local w = Weapon(WEAPON_SWORD) w:id(%d) w:attack(77) w:defense(33, 4) w:range(3) w:hitChance(42) "
              "w:extraElement(11, COMBAT_ICEDAMAGE) w:register()" % item)
    path = "data/scripts/weapons/zz_e2e_weapon.lua"
    server.lua("local f = assert(io.open(%s, 'w')) f:write(%s) f:close()" % (quote(path), quote(script)))
    try:
        reload(server, "RELOAD_TYPE_SCRIPTS")
        changed = [77, 33, 4, 3, 42, 1, 11, 512]
        assert server.lua(fields % item) == changed != before
        reload(server, "RELOAD_TYPE_ITEMS")
        assert server.lua(fields % item) == changed
    finally:
        server.lua("os.remove(%s)" % quote(path))


def reload(server, kind):
    server.lua("addEvent(function() Game.reload(%s) E2E.reloaded = true end, 10)" % kind)
    server.wait("return E2E.reloaded", 60)
    server.lua("E2E.reloaded = nil")


@pytest.mark.parametrize("param, reloaded", [("items", "the scripts and data files"), ("", "the scripts and data files"),
                                             ("config", "config")])
def test_reload_command(clients, character, server, param, reloaded):
    god = character(group_id=6)
    server.lua("assert(db.query(%s))" % quote(
        "UPDATE accounts SET type = 6 WHERE id = (SELECT account_id FROM players WHERE name = '%s')" % god.name))
    client = clients(1)[0]
    client.login(god)
    mark = client.mark()
    client.say(("/reload " + param).strip())
    client.message("Reloaded %s." % reloaded, mark, timeout=30)
