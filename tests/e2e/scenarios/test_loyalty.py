"""Loyalty: points for each day of premium time, the title they give, the skill bonus and the highscores."""

from harness.server import quote

KNIGHT, SORCERER = 4, 1
CLIENT_SWORD = 2  # Skill.Sword in the client


def set_points(server, someone, points, premium_ends_at=None):
    sets = "loyalty_points = %d" % points
    if premium_ends_at is not None:
        sets += ", premium_ends_at = %d" % premium_ends_at
    server.lua("assert(db.query(%s))" % quote(
        "UPDATE accounts SET %s WHERE id = (SELECT account_id FROM players WHERE name = '%s')" % (sets, someone.name)))


def points(server, someone):
    return server.lua("""
        local resultId = db.storeQuery("SELECT a.`loyalty_points` FROM `accounts` a JOIN `players` p "
            .. "ON p.`account_id` = a.`id` WHERE p.`name` = " .. db.escapeString(%r))
        local points = result.getNumber(resultId, "loyalty_points")
        result.free(resultId)
        return points""" % someone.name)


def expected_level(server, vocation, skill, level, percent):
    """The level that the tries spent to reach level, plus percent of them once more, are worth."""
    return server.lua("""
        local vocation, skill, level, percent = Vocation(%d), %d, %d, %d
        local function req(l)
            if skill == SKILL_MAGLEVEL then return vocation:getRequiredManaSpent(l) end
            return vocation:getRequiredSkillTries(skill, l)
        end
        local total = 0
        for l = (skill == SKILL_MAGLEVEL and 1 or 11), level do total = total + req(l) end
        local spare = total * percent / 100
        while spare >= req(level + 1) do spare = spare - req(level + 1) level = level + 1 end
        return level""" % (vocation, skill, level, percent))


def server_name(server):
    return server.lua("return configManager.getString(configKeys.SERVER_NAME)")


def test_title_and_bonus_at_login(clients, character, server):
    someone = character(vocation=KNIGHT, skill_sword=80, skill_sword_tries=0, maglevel=5)
    set_points(server, someone, 3600)
    client = clients(1)[0]
    mark = client.mark()
    client.login(someone)
    client.message("Due to your long-term loyalty to %s, you currently benefit from a 50%% bonus on all of your "
                   "skills." % server_name(server), mark)

    assert someone.lua("return {player:getLoyaltyPoints(), player:getLoyaltyBonus(), player:getLoyaltyTitle()}") == [
        3600, 50, "Keeper of %s" % server_name(server)]
    assert someone.lua("return player:getDescription(-1)").endswith(
        "You are a Keeper of %s." % server_name(server))

    sword = expected_level(server, KNIGHT, 2, 80, 50)  # SKILL_SWORD
    assert sword > 80
    assert someone.lua("return {player:getSkillLevel(SKILL_SWORD), player:getLoyaltySkill(SKILL_SWORD), "
                       "player:getEffectiveSkillLevel(SKILL_SWORD)}") == [80, sword, sword]
    # the client shows the level with the bonus next to the base level
    client.wait("local p = g_game.getLocalPlayer() return p:getSkillLevel(%d) == %d and p:getSkillBaseLevel(%d) == 80"
                % (CLIENT_SWORD, sword, CLIENT_SWORD))


def test_magic_level_bonus(player, server):
    client, someone = player
    # a sorcerer at magic level 80, with 25% from 1800 points
    someone.lua("player:setLoyaltyPoints(1800) Loyalty.apply(player)")
    magic = expected_level(server, SORCERER, 7, 80, 25)  # SKILL_MAGLEVEL
    assert magic > 80
    assert someone.lua("return {player:getBaseMagicLevel(), player:getLoyaltyMagicLevel(), player:getMagicLevel()}") \
        == [80, magic, magic]
    client.wait("local p = g_game.getLocalPlayer() return p:getMagicLevel() == %d and p:getBaseMagicLevel() == 80"
                % magic)


def test_no_title_or_bonus_below_the_first_step(player, server):
    client, someone = player
    someone.lua("player:setLoyaltyPoints(49) Loyalty.apply(player)")
    assert someone.lua("return {player:getLoyaltyTitle(), player:getLoyaltyBonus()}") == ["", 0]
    assert "Scout" not in someone.lua("return player:getDescription(1)")
    someone.lua("player:setLoyaltyPoints(50) Loyalty.apply(player)")
    assert someone.lua("return player:getDescription(1)").endswith(" He is a Scout of %s." % server_name(server))
    someone.lua("player:setLoyaltyPoints(7000) Loyalty.apply(player)")
    assert someone.lua("return player:getDescription(1)").endswith(
        " He is an Enlightened of %s." % server_name(server))


def test_points_for_each_premium_day(two_players, character, server):
    (client, someone), (_, other) = two_players
    offline = character(2, 0)
    today = server.lua("return math.floor(os.time() / 86400)")
    # three days to count: today - 2, today - 1 and today
    server.lua("assert(db.query(\"INSERT INTO `server_config` (`config`, `value`) VALUES ('loyalty_day', '%d') "
               "ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)\"))" % (today - 3))
    set_points(server, someone, 10, (today + 10) * 86400)
    # premium ran out during yesterday: it was premium when today - 2 and today - 1 began, not today
    set_points(server, other, 0, (today - 1) * 86400 + 3600)
    set_points(server, offline, 0, 0)

    assert server.lua("return Loyalty.update()")
    assert [points(server, c) for c in (someone, other, offline)] == [13, 2, 0]
    # the players online get their new points at once
    assert someone.lua("return player:getLoyaltyPoints()") == 13
    assert other.lua("return player:getLoyaltyPoints()") == 2

    # the same day is counted once
    assert server.lua("return Loyalty.update()")
    assert [points(server, c) for c in (someone, other, offline)] == [13, 2, 0]


def test_first_run_starts_from_today(player, server):
    client, someone = player
    server.lua("assert(db.query(\"DELETE FROM `server_config` WHERE `config` = 'loyalty_day'\"))")
    set_points(server, someone, 5)
    assert server.lua("return Loyalty.update()")
    assert points(server, someone) == 5
    assert server.lua("""
        local resultId = db.storeQuery("SELECT `value` FROM `server_config` WHERE `config` = 'loyalty_day'")
        local value = tonumber(result.getString(resultId, "value"))
        result.free(resultId)
        return value == math.floor(os.time() / 86400)""")


def test_highscores(player, character, server):
    client, someone = player
    set_points(server, someone, 4321)
    # a second, higher character on the same account stands for it in the loyalty list
    main = "Loyal Main"
    server.lua("assert(db.query(%s))" % quote(
        "INSERT INTO players (name, account_id, level, vocation, experience, conditions) SELECT '%s', account_id, "
        "300, 4, 434127800, '' FROM players WHERE name = '%s'" % (main, someone.name)))
    try:
        entries = someone.lua("""
            highscoresCache = {}
            local scores = Highscores({category = HIGHSCORES_CATEGORY_LOYALTY, vocation = 0xFFFFFFFF, page = 1,
                action = HIGHSCORES_ACTION_OWN})
            scores:refresh()
            scores:render(player)
            local found = {}
            for _, entry in ipairs(scores:get().data) do
                if entry.points == 4321 then found[#found + 1] = {entry.name, entry.title} end
            end
            return {found, scores.params.page}""")
        assert entries == [[[main, "Guardian of %s" % server_name(server)]], 1]

        # the other lists show the loyalty title of each character's account
        title = someone.lua("""
            local scores = Highscores({category = HIGHSCORES_CATEGORY_LEVEL, vocation = 0xFFFFFFFF, page = 1,
                action = HIGHSCORES_ACTION_BROWSE})
            scores:refresh()
            for _, entry in ipairs(scores:get().data) do
                if entry.name == %s then return entry.title end
            end""" % quote(main))
        assert title == "Guardian of %s" % server_name(server)
    finally:
        server.lua("assert(db.query(\"DELETE FROM players WHERE name = '%s'\"))" % main)
        server.lua("highscoresCache = {}")
