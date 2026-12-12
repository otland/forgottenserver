"""Chat, party, VIP, trade between two real clients; NPCs."""
from harness.server import quote


def test_say(two_players):
    (one, first), (two, _) = two_players
    mark = two.mark()
    one.say("hello there")
    assert two.heard("hello there", mark) == (first.name, "hello there")


def test_private_message(two_players):
    (one, first), (two, second) = two_players
    mark = two.mark()
    one.say("@" + second.name + "@ psst")
    if not any(event == "onTalk" for event, _ in two.events[mark:]):
        one.lua("g_game.talkPrivate(MessageModes.PrivateTo, %s, 'psst')" % quote(second.name))
    assert two.heard("psst", mark)[0] == first.name


def test_channel(two_players):
    (one, first), (two, _) = two_players
    for client in (one, two):
        mark = client.mark()
        client.lua("g_game.joinChannel(3)")  # world chat
        client.event("onOpenChannel", since=mark)
    mark = two.mark()
    one.lua("g_game.talkChannel(MessageModes.Channel, 3, 'anyone around')")
    assert two.heard("anyone around", mark)[0] == first.name


def test_party(two_players, server):
    (one, first), (two, second) = two_players
    ids = [first.state["id"], second.state["id"]]
    one.wait("return g_map.getCreatureById(%d)" % ids[1])
    one.lua("g_game.partyInvite(%d)" % ids[1])
    two.wait("local c = g_map.getCreatureById(%d) return c and c:getShield() ~= ShieldNone" % ids[0])
    two.lua("g_game.partyJoin(%d)" % ids[0])
    server.wait("local p = Player(%s):getParty() return p and p:getMemberCount() == 1" % quote(first.name))
    two.lua("g_game.partyLeave()")
    server.wait("return not Player(%s):getParty()" % quote(first.name))
    one.wait("return g_game.getLocalPlayer():getShield() == ShieldNone")


def test_vip(two_players):
    (one, _), (two, second) = two_players
    one.lua("g_game.addVip(%s)" % quote(second.name))
    online = "for _, vip in pairs(g_game.getVips()) do if vip[1] == %s and vip[2] == %d then return true end end"
    one.wait(online % (quote(second.name), 1))
    two.logout()
    one.wait(online % (quote(second.name), 0))


def test_player_trade(two_players):
    (one, first), (two, second) = two_players
    sword, shield = first.give("sword", slot=6), second.give("wooden shield", slot=5)
    one.wait("return T.state().inventory.s6")
    two.wait("return T.state().inventory.s5")
    marks = one.mark(), two.mark()
    one.lua("g_game.requestTrade(g_game.getLocalPlayer():getInventoryItem(6), g_map.getCreatureById(%d))" % second.state["id"])
    two.message("wants to trade with you", marks[1])
    two.lua("g_game.requestTrade(g_game.getLocalPlayer():getInventoryItem(5), g_map.getCreatureById(%d))" % first.state["id"])
    one.event("onCounterTrade", since=marks[0])
    one.click("acceptButton")
    two.click("acceptButton")
    one.event("onCloseTrade", since=marks[0])
    items = [[item["client"] for item in someone.state["inventory"].values()] for someone in (first, second)]
    assert items == [[shield], [sword]]


def test_npc_trade(player, server, arena):
    client, someone = player
    x, y, z = arena
    someone.give("backpack", slot=3)
    someone.lua("player:getSlotItem(CONST_SLOT_BACKPACK):addItem(ItemType('gold coin'):getId(), 100)")
    npc = server.npc("Riona", x + 2, y, z)
    client.wait("return g_map.getCreatureById(%d)" % npc)
    mark = client.mark()
    client.say("hi")
    client.heard(someone.name, mark)
    client.lua("g_game.talkChannel(MessageModes.NpcTo, 0, 'trade')")
    offers = client.event("onOpenNpcTrade", since=mark)[0]
    rope = next(offer for offer in offers if offer[1] == "rope")
    assert rope[3] == 50
    client.lua("g_game.buyItem(Item.create(%d), 1, false, false)" % rope[0])
    server.wait("return Player(%s):getItemCount(ItemType('rope'):getId()) == 1" % quote(someone.name))
    assert someone.state["money"] == 50
    server.lua("Npc(%d):remove()" % npc)


def test_outfit(two_players):
    (one, first), (two, _) = two_players
    mark = one.mark()
    one.lua("g_game.requestOutfit()")
    one.event("onOpenOutfitWindow", since=mark)
    one.lua("local o = g_game.getLocalPlayer():getOutfit() o.type = 129 o.head = 94 g_game.changeOutfit(o)")
    two.wait("local o = g_map.getCreatureById(%d):getOutfit() return o.type == 129 and o.head == 94" % first.state["id"])
