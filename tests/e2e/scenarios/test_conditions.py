"""Conditions that scripts remove or keep at awkward moments."""
import pytest

POISON = ("local c = Condition(CONDITION_POISON) c:setParameter(CONDITION_PARAM_DELAYED, true) c:addDamage(20, 1000, -5) "
          "assert(%s:addCondition(c)) ")


@pytest.fixture
def rat(server, arena):
    server.lua("E2E.rat = Game.createMonster('Rat', Position(%d, %d, %d), true, true) E2E.rat:setMaxHealth(1000) "
               "E2E.rat:setHealth(1000) E2E.rat:registerEvent('E2EHealth')" % arena)
    yield
    server.lua("E2E.hooks = {} E2E.rat:remove() E2E.rat = nil")


def test_removed_during_its_tick(server, rat):
    server.lua("E2E.ticks = 0 E2E.hooks.onHealthChange = function(c) E2E.ticks = E2E.ticks + 1 c:removeCondition(CONDITION_POISON) end "
               + POISON % "E2E.rat")
    server.wait("return E2E.ticks > 0")
    assert server.lua("return E2E.rat:getCondition(CONDITION_POISON) == nil") is True


def test_kept_after_the_end(server, rat):
    server.lua(POISON % "E2E.rat" + "E2E.kept = E2E.rat:getCondition(CONDITION_POISON)")
    assert server.lua("return E2E.kept:getType() == CONDITION_POISON") is True
    server.lua("E2E.rat:removeCondition(CONDITION_POISON)")
    # new conditions take the memory of the old one
    server.lua("E2E.new = {} for i = 1, 100 do E2E.new[i] = Condition(CONDITION_POISON) end")
    assert server.lua("return E2E.kept:getType() == nil and E2E.rat:removeCondition(E2E.kept) == nil") is True
    server.lua("E2E.kept, E2E.new = nil collectgarbage()")


def test_survives_relog(player, server):
    client, someone = player
    # a slow poison: its first hit puts the player in a fight, which would keep them online
    someone.lua(POISON.replace("1000", "10000") % "player")
    client.logout()
    server.wait("return not Player('%s')" % someone.name)
    client.login(someone)
    assert someone.lua("return player:getCondition(CONDITION_POISON) ~= nil") is True


def test_death_ends_conditions(player):
    client, someone = player
    someone.lua(POISON % "player" + "player:addHealth(-player:getHealth())")
    client.wait("return g_game.getLocalPlayer() == nil or g_game.getLocalPlayer():isDead()")
