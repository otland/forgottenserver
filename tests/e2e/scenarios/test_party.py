"""Parties that scripts disband or keep at awkward moments."""
import pytest

from harness.server import quote


@pytest.fixture
def party(two_players, server):
    (one, first), (two, second) = two_players
    names = quote(first.name), quote(second.name)
    server.lua("E2E.party = Party(Player(%s)) assert(E2E.party:addMember(Player(%s)))" % names)
    yield two_players, names
    server.lua("E2E.hooks = {} E2E.party = nil")


def in_party(server, name):
    return server.lua("local p = Player(%s) return p ~= nil and p:getParty() ~= nil" % name)


def test_userdata_after_disband(party, server):
    _, names = party
    server.lua("E2E.other = Player(%s):getParty() E2E.party:disband()" % names[0])
    assert server.lua("return E2E.other:getLeader() == nil and E2E.other:getMemberCount() == nil") is True
    assert not in_party(server, names[0]) and not in_party(server, names[1])


def test_leader_logs_out_and_script_keeps_the_party(party, server):
    ((one, first), _), names = party
    server.lua("E2E.hooks.onDisband = function() return false end")
    one.logout()
    server.wait("return not Player(%s)" % names[0])
    assert not in_party(server, names[1])
    assert server.lua("return E2E.party:getLeader() == nil") is True


@pytest.mark.parametrize("event", ["onLeave", "onPassLeadership"])
def test_disband_inside_event(party, server, event):
    _, names = party
    server.lua("E2E.hooks.%s = function(party) party:disband() return true end" % event)
    if event == "onLeave":
        server.lua("E2E.party:removeMember(Player(%s))" % names[1])
    else:
        server.lua("E2E.party:setLeader(Player(%s))" % names[1])
    assert not in_party(server, names[0]) and not in_party(server, names[1])


@pytest.mark.parametrize("event", ["onInvite", "onJoin", "onRevokeInvitation"])
def test_disband_inside_invitation(two_players, server, event):
    (one, first), (two, second) = two_players
    ids = first.state["id"], second.state["id"]
    server.lua("E2E.calls = 0 E2E.hooks.%s = function(party) E2E.calls = E2E.calls + 1 party:disband() return true end" % event)
    one.wait("return g_map.getCreatureById(%d)" % ids[1])
    one.lua("g_game.partyInvite(%d)" % ids[1])
    if event != "onInvite":
        two.wait("local c = g_map.getCreatureById(%d) return c and c:getShield() ~= ShieldNone" % ids[0])
        if event == "onJoin":
            two.lua("g_game.partyJoin(%d)" % ids[0])
        else:
            one.lua("g_game.partyRevokeInvitation(%d)" % ids[1])
    server.wait("return E2E.calls > 0")
    assert not in_party(server, quote(first.name)) and not in_party(server, quote(second.name))
    server.lua("E2E.hooks = {}")


def test_new_leader_leaves_inside_the_handover(party, server):
    ((one, first), _), names = party
    # an open invitation makes the leadership pass on instead of ending the party
    server.lua("E2E.hooks.onPassLeadership = function(party, player) E2E.hooks.onPassLeadership = nil party:removeMember(player) return true end "
               "E2E.hooks.onDisband = function() return false end "
               "local npc = Player(%s) assert(npc) E2E.party:setLeader(Player(%s))" % names)
    assert server.lua("return E2E.party:getLeader():getName()") == first.name
    one.logout()
    server.wait("return not Player(%s)" % names[0])
    assert server.lua("return E2E.party:getLeader() == nil") is True


def test_party_chat_ends_with_membership(party, server):
    ((one, first), (two, second)), names = party
    for client in (one, two):
        mark = client.mark()
        client.lua("g_game.requestChannels()")  # this creates the channel of the party
        client.event("onChannelList", since=mark)
        client.lua("g_game.joinChannel(1)")
        client.event("onOpenChannel", since=mark)
    mark = two.mark()
    one.lua("g_game.talkChannel(MessageModes.Channel, 1, 'hello party')")
    assert two.heard("hello party", mark)[0] == first.name
    two.lua("g_game.partyLeave()")
    server.wait("return not Player(%s):getParty()" % names[1])
