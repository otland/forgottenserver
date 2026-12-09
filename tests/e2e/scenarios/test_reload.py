"""Reloading scripts while creatures use what is reloaded."""
import pytest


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
