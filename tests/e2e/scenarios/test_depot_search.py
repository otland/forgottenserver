"""The depot search: what the player keeps in their depot, inbox and supply stash, where it is, and taking it out. The
test client needs client/patches/depot-search.patch to read the results and the search icon of containers."""
import time

from scenarios.test_supply_stash import at_depot

DEPOT, INBOX = 0x20, 0x21


def send(client, chunk):
    time.sleep(0.6)  # the server ignores searches within half a second of the last
    client.lua("local m = OutputMessage.create() %s g_game.getProtocolGame():send(m)" % chunk)


def kind(client_id, tier=None):
    return "m:addU16(%d) %s" % (client_id, "m:addU8(%d)" % tier if tier is not None else "")


def test_depot_search(player, server, arena):
    client, someone = player
    mark = client.mark()
    potion, sword = at_depot(client, someone, server, arena)
    # the locker offers the search, the backpack does not
    icons = [args for event, args in client.events[mark:] if event == "onContainerSearchIcon"]
    assert icons[0] == [0, False] and icons[-1][1] is True
    bag = server.lua("return ItemType('bag'):getClientId()")
    sword_tier = 0 if server.lua("return ItemType('sword'):getClassification() > 0") else None
    weapon = server.lua("for id = 100, 65000 do local t = ItemType(id) if t:getClassification() > 0 and "
                        "t:getWeaponType() == WEAPON_SWORD and t:getName() ~= 'sword' then return {id, t:getClientId()} end end")
    someone.lua("""
        local box = player:getDepotChest(1, true)
        box:addItem(ItemType('sword'):getId(), 1)
        box:addItem(ItemType('sword'):getId(), 1)
        box:addItem(ItemType('bag'):getId(), 1):addItem(ItemType('health potion'):getId(), 5)
        box:addItem(%d, 1):setTier(2)
        assert(player:getInbox():addItem(ItemType('sword'):getId(), 1, INDEX_WHEREEVER, FLAG_NOLIMIT))
        player:setStashItemCount(ItemType('health potion'):getId(), 10)""" % weapon[0])

    # everything, by kind
    mark = client.mark()
    send(client, "m:addU8(0x92)")
    items = client.event("onDepotSearchResults", since=mark)[0]
    assert [sword, 0, 3] in items and [potion, 0, 15] in items and [weapon[1], 2, 1] in items
    # the bag holding potions is listed as well, as the look-up and retrieving find it
    assert [bag, 0, 1] in items

    # where one kind is
    mark = client.mark()
    send(client, "m:addU8(0x94) " + kind(sword, sword_tier))
    _, tier, depot_count, depot_items, inbox_count, inbox_items, stash = client.event("onDepotSearchDetail", since=mark)
    assert (tier, depot_count, len(depot_items), inbox_count, len(inbox_items), stash) == (0, 2, 2, 1, 1, 0)

    mark = client.mark()
    send(client, "m:addU8(0x94) " + kind(weapon[1], 2))
    detail = client.event("onDepotSearchDetail", since=mark)
    assert (detail[0], detail[1], detail[2]) == (weapon[1], 2, 1)

    mark = client.mark()
    send(client, "m:addU8(0x94) " + kind(potion))
    detail = client.event("onDepotSearchDetail", since=mark)
    assert (detail[2], detail[4], detail[6]) == (5, 0, 10)

    # opening the bag that holds the potions in the depot
    mark = client.mark()
    send(client, "m:addU8(0x95) m:addPosition({x=65535, y=%d, z=0})" % DEPOT)
    assert client.event("onContainerSearchIcon", since=mark)[1] is True
    client.wait("for _, c in pairs(g_game.getContainers()) do if c:getItemsCount() == 1 and c:getItem(0):getId() == %d "
                "then return true end end" % potion)

    # taking the swords out of the depot
    swords = someone.lua("return player:getItemCount(ItemType('sword'):getId())")
    mark = client.mark()
    send(client, "m:addU8(0x29) %s m:addU8(1)" % kind(sword, sword_tier))
    detail = client.event("onDepotSearchDetail", since=mark)
    assert (detail[2], detail[4]) == (0, 1)
    assert someone.lua("return player:getItemCount(ItemType('sword'):getId())") == swords + 2

    mark = client.mark()
    send(client, "m:addU8(0x93)")
    client.event("onCloseDepotSearch", since=mark)


def test_from_a_container_in_the_locker(player, server, arena):
    client, someone = player
    at_depot(client, someone, server, arena)
    someone.lua("player:getDepotChest(1, true):addItem(ItemType('sword'):getId(), 1)")
    locker, chest = server.lua("return {ItemType(2589):getClientId(), ItemType(2594):getClientId()}")

    # the depot chest opens in the window of the locker, which closes
    mark = client.mark()
    client.lua("for _, c in pairs(g_game.getContainers()) do if c:getContainerItem():getId() == %d then "
               "for _, i in ipairs(c:getItems()) do if i:getId() == %d then g_game.open(i, c) end end end end"
               % (locker, chest))
    client.wait("for _, c in pairs(g_game.getContainers()) do if c:getContainerItem():getId() == %d then return true "
                "end end" % chest)
    assert client.wait("for _, c in pairs(g_game.getContainers()) do if c:getContainerItem():getId() == %d then "
                       "return false end end return true" % locker)
    assert client.event("onContainerSearchIcon", since=mark)[1] is True

    # the search works from it
    mark = client.mark()
    send(client, "m:addU8(0x92)")
    assert client.event("onDepotSearchResults", since=mark)

    # and from a depot box, opened in the window of the depot chest
    box = server.lua("return ItemType(%d):getClientId()" % someone.lua("return player:getDepotChest(1):getId()"))
    mark = client.mark()
    client.lua("for _, c in pairs(g_game.getContainers()) do if c:getContainerItem():getId() == %d then "
               "for _, i in ipairs(c:getItems()) do if i:getId() == %d then g_game.open(i, c) end end end end"
               % (chest, box))
    client.wait("for _, c in pairs(g_game.getContainers()) do if c:getContainerItem():getId() == %d then return true "
                "end end" % box)
    assert client.event("onContainerSearchIcon", since=mark)[1] is True
    mark = client.mark()
    send(client, "m:addU8(0x92)")
    sword = server.lua("return ItemType('sword'):getClientId()")
    assert [item for item in client.event("onDepotSearchResults", since=mark)[0] if item[0] == sword]


def test_only_at_the_depot(player, server, arena):
    client, someone = player
    someone.lua("player:getDepotChest(1, true):addItem(ItemType('sword'):getId(), 1)")
    mark = client.mark()
    send(client, "m:addU8(0x92)")
    time.sleep(1)
    assert not [args for event, args in client.events[mark:] if event == "onDepotSearchResults"]


def retrieve(client, client_id, tier=None, from_depot=True):
    mark = client.mark()
    send(client, "m:addU8(0x29) %s m:addU8(%d)" % (kind(client_id, tier), 1 if from_depot else 0))
    return client.event("onDepotSearchDetail", since=mark), mark


def test_retrieve_within_capacity(player, server, arena):
    client, someone = player
    potion, sword = at_depot(client, someone, server, arena)
    sword_tier = 0 if server.lua("return ItemType('sword'):getClassification() > 0") else None
    someone.lua("""
        local box = player:getDepotChest(1, true)
        box:addItem(ItemType('sword'):getId(), 1)
        box:addItem(ItemType('sword'):getId(), 1)
        box:addItem(ItemType('health potion'):getId(), 10)
        -- room for three and a half potions, too little for a sword
        player:setCapacity(player:getCapacity() - player:getFreeCapacity()
            + math.floor(ItemType('health potion'):getWeight() * 3.5))
        assert(player:getFreeCapacity() < ItemType('sword'):getWeight())""")
    swords = someone.lua("return player:getItemCount(ItemType('sword'):getId())")
    potions = someone.lua("return player:getItemCount(ItemType('health potion'):getId())")

    # the swords are too heavy and stay in the depot
    detail, mark = retrieve(client, sword, sword_tier)
    assert detail[2] == 2
    assert someone.lua("return player:getItemCount(ItemType('sword'):getId())") == swords
    client.message("too heavy", since=mark)

    # of the potions, as many as the capacity allows
    detail, _ = retrieve(client, potion)
    assert detail[2] == 7
    assert someone.lua("return player:getItemCount(ItemType('health potion'):getId())") == potions + 3


def test_retrieve_into_full_containers(player, server, arena):
    client, someone = player
    potion, _ = at_depot(client, someone, server, arena)
    rope = server.lua("return ItemType('rope'):getId()")
    room = someone.lua("""
        player:setCapacity(10000000)
        for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
            if slot ~= CONST_SLOT_BACKPACK and not player:getSlotItem(slot) then
                player:addItemEx(Game.createItem(%d, 1), false, slot)
            end
        end
        local backpack = player:getSlotItem(CONST_SLOT_BACKPACK)
        local bag
        for _, item in ipairs(backpack:getItems()) do
            if item:isContainer() then bag = item end
        end
        for _, container in ipairs({backpack, bag}) do
            while container:getSize() < container:getCapacity() do
                container:addItem(%d, 1)
            end
        end
        local box = player:getDepotChest(1, true)
        box:addItem(ItemType('health potion'):getId(), 100)
        box:addItem(ItemType('health potion'):getId(), 100)
        -- what the stacks the player has can take
        local room = 0
        for _, item in ipairs(backpack:getItems(true)) do
            if item:getId() == ItemType('health potion'):getId() then room = room + 100 - item:getCount() end
        end
        return room""" % (rope, rope))
    potions = someone.lua("return player:getItemCount(ItemType('health potion'):getId())")

    # only the stacks the player already has fill up, no container takes more items than it holds
    detail, mark = retrieve(client, potion)
    assert detail[2] == 200 - room
    assert someone.lua("return player:getItemCount(ItemType('health potion'):getId())") == potions + room
    assert someone.lua("""
        for _, item in ipairs(player:getSlotItem(CONST_SLOT_BACKPACK):getItems(true)) do
            if item:isContainer() and item:getSize() > item:getCapacity() then return false end
        end
        return player:getSlotItem(CONST_SLOT_BACKPACK):getSize() <= player:getSlotItem(CONST_SLOT_BACKPACK):getCapacity()""")
    client.message("not enough room", since=mark)


def test_retrieve_into_full_containers_within_capacity(player, server, arena):
    client, someone = player
    potion, _ = at_depot(client, someone, server, arena)
    rope = server.lua("return ItemType('rope'):getId()")
    someone.lua("""
        local potion = ItemType('health potion')
        player:setCapacity(10000000)
        for slot = CONST_SLOT_HEAD, CONST_SLOT_AMMO do
            if slot ~= CONST_SLOT_BACKPACK and not player:getSlotItem(slot) then
                player:addItemEx(Game.createItem(%d, 1), false, slot)
            end
        end
        local backpack = player:getSlotItem(CONST_SLOT_BACKPACK)
        local bag
        for _, item in ipairs(backpack:getItems()) do
            if item:isContainer() then bag = item end
        end
        for _, container in ipairs({backpack, bag}) do
            while container:getSize() < container:getCapacity() do
                container:addItem(%d, 1)
            end
        end
        -- the two stacks the player has take five potions each
        for _, item in ipairs(backpack:getItems(true)) do
            if item:getId() == potion:getId() then item:transform(item:getId(), 95) end
        end
        player:getDepotChest(1, true):addItem(potion:getId(), 100)
        -- capacity for fifty of them
        player:setCapacity(player:getCapacity() - player:getFreeCapacity() + potion:getWeight() * 50)""" % (rope, rope))
    potions = someone.lua("return player:getItemCount(ItemType('health potion'):getId())")
    assert potions == 190

    # as many as there is room for, which is less than the capacity allows
    detail, mark = retrieve(client, potion)
    assert detail[2] == 90
    assert someone.lua("return player:getItemCount(ItemType('health potion'):getId())") == 200
    client.message("not enough room", since=mark)


def test_retrieve_passes_over_store_items(player, server, arena):
    client, someone = player
    potion, _ = at_depot(client, someone, server, arena)
    someone.lua("""
        player:setCapacity(10000000)
        local box = player:getDepotChest(1, true)
        box:addItem(ItemType('health potion'):getId(), 20)
        -- the store item comes first
        local item = Game.createItem(ItemType('health potion'):getId(), 10)
        item:setStoreItem(true)
        box:addItemEx(item, 0)""")
    potions = someone.lua("return player:getItemCount(ItemType('health potion'):getId())")

    # the store item stays in the depot, the ordinary potions after it are carried
    detail, mark = retrieve(client, potion)
    assert detail[2] == 10
    assert someone.lua("return player:getItemCount(ItemType('health potion'):getId())") == potions + 20
    assert someone.lua("""
        for _, item in ipairs(player:getSlotItem(CONST_SLOT_BACKPACK):getItems(true)) do
            if item:isStoreItem() then return false end
        end
        return true""")
    client.message("cannot be moved there", since=mark)
