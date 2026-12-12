"""Inspection: the details of an item, and the Cyclopedia's inspection of the character's equipment."""
from harness.server import quote

NORMAL_OBJECT, NPC_TRADE, CYCLOPEDIA = 0, 1, 3
INSPECTION_TAB = 9


def details(data):
    return {entry["key"]: entry["value"] for entry in data["descriptions"]}


def inspect_position(client, x, y, z):
    mark = client.mark()
    client.lua("g_game.inspectionNormalObject({x = %d, y = %d, z = %d})" % (x, y, z))
    return client.event("onParseItemDetail", since=mark)[0]


def test_equipped_item(player):
    client, someone = player
    client_id = someone.give("plate armor", slot=4)
    data = inspect_position(client, 0xFFFF, 4, 0)
    assert data["inspectionType"] == NORMAL_OBJECT
    assert data["name"] == "plate armor" and data["item"] == client_id
    assert data["creatureId"] == someone.lua("return player:getId()")

    found = details(data)
    armor, weight = someone.lua("local t = ItemType('plate armor') return {t:getArmor(), t:getWeight()}")
    assert found["Armor"] == str(armor)
    assert found["Weight"] == "%.2f oz" % (weight / 100)
    assert found["Body Position"] == "body"


def test_item_on_the_ground(player, server, arena):
    client, someone = player
    x, y, z = arena[0] + 1, arena[1], arena[2]
    server.lua("assert(Game.createItem('fire sword', 1, Position(%d, %d, %d)))" % (x, y, z))
    found = details(inspect_position(client, x, y, z))
    assert found["Attack"] == "24 physical + 11 fire"
    assert found["Defence"] == "20 +1"
    assert found["Weapon Type"] == "sword"
    assert found["Body Position"] == "weapon hand"
    assert found["Description"] == "The blade is a magic flame."


def test_item_out_of_sight(player, server, arena):
    client, someone = player
    # beyond the arena, out of the client's view
    x, y, z = arena[0] + 12, arena[1], arena[2]
    server.lua("local p = Position(%d, %d, %d) if not Tile(p) then Game.createTile(p, true) end "
               "assert(Game.createItem('fire sword', 1, p))" % (x, y, z))
    mark = client.mark()
    client.lua("g_game.inspectionNormalObject({x = %d, y = %d, z = %d})" % (x, y, z))
    client.message("Sorry, not possible.", mark)
    assert not [event for event, _ in client.events[mark:] if event == "onParseItemDetail"]


def test_cyclopedia_and_npc_trade(player):
    client, someone = player
    client_id = someone.lua("return ItemType('sudden death rune'):getClientId()")
    for kind in (CYCLOPEDIA, NPC_TRADE):
        mark = client.mark()
        client.lua("g_game.inspectionObject(%d, %d, 1)" % (kind, client_id))
        data = client.event("onParseItemDetail", since=mark)[0]
        assert data["inspectionType"] == kind and data["item"] == client_id
        assert details(data)["Rune Spell Name"] == someone.lua(
            "return ItemType('sudden death rune'):getRuneSpellName()")


def test_character_equipment(player):
    client, someone = player
    helmet = someone.give("steel helmet", slot=1)
    sword = someone.give("fire sword", slot=6)
    mark = client.mark()
    client.lua("g_game.requestCharacterInfo(0, %d)" % INSPECTION_TAB)
    data = client.event("onParseCyclopediaCharacterInspection", since=mark)[0]
    slots = {entry["slot"]: entry for entry in data["inventoryItems"]}
    assert sorted(slots) == [1, 6]
    assert slots[1]["item"] == helmet and slots[1]["name"] == "steel helmet"
    assert slots[6]["item"] == sword
    assert {entry["key"]: entry["value"] for entry in slots[6]["descriptions"]}["Attack"] == "24 physical + 11 fire"

    assert data["playerName"] == someone.name
    found = {entry["key"]: entry["value"] for entry in data["playerDescriptions"]}
    assert found["Level"] == "100" and found["Vocation"] == "Sorcerer"
    assert found["Outfit"] == someone.lua(
        "for _, o in ipairs(Game.getOutfits(player:getSex())) do if o.lookType == player:getOutfit().lookType then "
        "return o.name end end")


def test_professions(player):
    client, someone = player
    # only knights and paladins can wear it
    client_id = someone.lua("return ItemType('magic plate armor'):getClientId()")
    mark = client.mark()
    client.lua("g_game.inspectionObject(%d, %d, 1)" % (CYCLOPEDIA, client_id))
    found = details(client.event("onParseItemDetail", since=mark)[0])
    vocations = someone.lua("return ItemType('magic plate armor'):getVocationString()")
    assert vocations and found["Professions"] == vocations
