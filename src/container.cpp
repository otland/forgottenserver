// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "container.h"

#include "depotchest.h"
#include "game.h"
#include "housetile.h"
#include "inbox.h"
#include "iomap.h"
#include "rewardchest.h"
#include "spectators.h"
#include "storeinbox.h"

extern Game g_game;

Container::Container(uint16_t type) : Container(type, items[type].maxItems) {}

Container::Container(uint16_t type, uint16_t size, bool unlocked /*= true*/, bool pagination /*= false*/) :
    Item(type), maxSize(size), unlocked(unlocked), pagination(pagination)
{}

Container::Container(Tile* tile) : Container(ITEM_BROWSEFIELD, 30, false, true)
{
	TileItemVector* itemVector = tile->getItemList();
	if (itemVector) {
		for (const auto& itemPtr : *itemVector) {
			Item* item = itemPtr.get();
			if ((item->getContainer() || item->hasProperty(CONST_PROP_MOVEABLE)) &&
			    !item->hasAttribute(ITEM_ATTRIBUTE_UNIQUEID)) {
				itemlist.push_front(item->shared_from_this());
				item->setParent(this);
			}
		}
	}

	setParent(tile);
}

Container::~Container()
{
	if (getID() == ITEM_BROWSEFIELD) {
		g_game.browseFields.erase(getTile());

		const auto parent = getParent();
		for (const auto& itemPtr : itemlist) {
			Item* item = itemPtr.get();
			item->setParent(parent);
		}
	} else {
		for (const auto& item : itemlist) {
			item->setParent(nullptr);
		}
	}
}

Item* Container::clone() const
{
	Container* clone = static_cast<Container*>(Item::clone());
	if (!clone) {
		return nullptr;
	}

	for (const auto& itemPtr : itemlist) {
		Item* item = itemPtr.get();
		clone->addItem(item->clone());
	}
	clone->totalWeight = totalWeight;
	return clone;
}

std::string Container::getName(bool addArticle /* = false*/) const
{
	const ItemType& it = items[id];
	return getNameDescription(it, this, -1, addArticle);
}

bool Container::hasContainerParent() const
{
	if (getID() == ITEM_BROWSEFIELD) {
		return false;
	}

	if (hasParent()) {
		if (auto creature = getParent()->getCreature()) {
			return !creature->getPlayer();
		}
	}
	return true;
}

void Container::addItem(Item* item)
{
	if (!item) {
		return;
	}

	itemlist.push_back(item->shared_from_this());
	item->setParent(this);
}

Attr_ReadValue Container::readAttr(AttrTypes_t attr, PropStream& propStream)
{
	if (attr == ATTR_CONTAINER_ITEMS) {
		if (!propStream.read<uint32_t>(serializationCount)) {
			return ATTR_READ_ERROR;
		}
		return ATTR_READ_END;
	}
	return Item::readAttr(attr, propStream);
}

bool Container::unserializeItemNode(OTB::Loader& loader, const OTB::Node& node, PropStream& propStream)
{
	bool ret = Item::unserializeItemNode(loader, node, propStream);
	if (!ret) {
		return false;
	}

	for (auto& itemNode : node.children) {
		// load container items
		if (itemNode.type != OTBM_ITEM) {
			// unknown type
			return false;
		}

		PropStream itemPropStream;
		if (!loader.getProps(itemNode, itemPropStream)) {
			return false;
		}

		Item* item = Item::CreateItem(itemPropStream);
		if (!item) {
			return false;
		}

		if (!item->unserializeItemNode(loader, itemNode, itemPropStream)) {
			return false;
		}

		addItem(item);
		updateItemWeight(item->getWeight());
	}
	return true;
}

void Container::updateItemWeight(int32_t diff)
{
	totalWeight += diff;

	if (const auto parent = getParent()) {
		if (const auto item = parent->getItem()) {
			if (const auto parentContainer = item->getContainer()) {
				parentContainer->updateItemWeight(diff);
			}
		}
	}
}

uint32_t Container::getWeight() const { return Item::getWeight() + totalWeight; }

Item* Container::getItemByIndex(size_t index) const
{
	if (index >= size()) {
		return nullptr;
	}
	return itemlist[index].get();
}

uint32_t Container::getItemHoldingCount() const
{
	uint32_t counter = 0;
	for (ContainerIterator it = iterator(); it.hasNext(); it.advance()) {
		++counter;
	}
	return counter;
}

bool Container::isHoldingItem(const Item* item) const
{
	for (ContainerIterator it = iterator(); it.hasNext(); it.advance()) {
		if (*it == item) {
			return true;
		}
	}
	return false;
}

void Container::onAddContainerItem(Item* item)
{
	SpectatorVec spectators;
	g_game.map.getSpectators(spectators, getPosition(), false, true, 1, 1, 1, 1);

	// send to client
	for (Creature* spectator : spectators) {
		assert(dynamic_cast<Player*>(spectator) != nullptr);
		static_cast<Player*>(spectator)->sendAddContainerItem(this, item);
	}

	// event methods
	for (Creature* spectator : spectators) {
		assert(dynamic_cast<Player*>(spectator) != nullptr);
		static_cast<Player*>(spectator)->onAddContainerItem(item);
	}
}

void Container::onUpdateContainerItem(uint32_t index, Item* oldItem, Item* newItem)
{
	SpectatorVec spectators;
	g_game.map.getSpectators(spectators, getPosition(), false, true, 1, 1, 1, 1);

	// send to client
	for (Creature* spectator : spectators) {
		assert(dynamic_cast<Player*>(spectator) != nullptr);
		static_cast<Player*>(spectator)->sendUpdateContainerItem(this, index, newItem);
	}

	// event methods
	for (Creature* spectator : spectators) {
		assert(dynamic_cast<Player*>(spectator) != nullptr);
		static_cast<Player*>(spectator)->onUpdateContainerItem(this, oldItem, newItem);
	}
}

void Container::onRemoveContainerItem(uint32_t index, Item* item)
{
	SpectatorVec spectators;
	g_game.map.getSpectators(spectators, getPosition(), false, true, 1, 1, 1, 1);

	// send change to client
	for (Creature* spectator : spectators) {
		assert(dynamic_cast<Player*>(spectator) != nullptr);
		static_cast<Player*>(spectator)->sendRemoveContainerItem(this, index);
	}

	// event methods
	for (Creature* spectator : spectators) {
		assert(dynamic_cast<Player*>(spectator) != nullptr);
		static_cast<Player*>(spectator)->onRemoveContainerItem(this, item);
	}
}

bool Container::isInCorpse() const
{
	for (const Container* container = this; container;) {
		if (Item::items[container->getID()].corpseType != RACE_NONE) {
			return true;
		}

		const Thing* parent = container->getParent();
		const Item* parentItem = parent ? parent->getItem() : nullptr;
		container = parentItem ? parentItem->getContainer() : nullptr;
	}
	return false;
}

bool Container::isInRewardChest() const
{
	for (const Thing* thing = this; thing;) {
		if (dynamic_cast<const RewardChest*>(thing)) {
			return true;
		}

		const Item* item = thing->getItem();
		if (!item || !item->getContainer()) {
			return false;
		}
		thing = thing->getParent();
	}
	return false;
}

ReturnValue Container::queryAdd(int32_t index, const Thing& thing, uint32_t count, uint32_t flags,
                                Creature* actor /* = nullptr*/) const
{
	bool childIsOwner = hasBitSet(FLAG_CHILDISOWNER, flags);
	if (childIsOwner) {
		// a child container is querying, since we are the top container (not carried by a player) just return with no
		// error.
		return RETURNVALUE_NOERROR;
	}

	if (!unlocked) {
		return RETURNVALUE_NOTPOSSIBLE;
	}

	const Item* item = thing.getItem();
	if (!item) {
		return RETURNVALUE_NOTPOSSIBLE;
	}

	if (!item->isPickupable()) {
		return RETURNVALUE_CANNOTPICKUP;
	}

	if (item == this) {
		return RETURNVALUE_THISISIMPOSSIBLE;
	}

	// players can take loot out of a corpse, but not put items into it
	if (actor && actor->getPlayer() && isInCorpse() && !getBoolean(ConfigManager::ALLOW_ADDING_ITEMS_TO_CORPSES)) {
		return RETURNVALUE_NOTPOSSIBLE;
	}

	// players take rewards out of their reward chest, but can not put items into it
	if (actor && isInRewardChest()) {
		return RETURNVALUE_NOTPOSSIBLE;
	}

	// quiver: allow ammo only
	if (getWeaponType() == WEAPON_QUIVER && item->getWeaponType() != WEAPON_AMMO) {
		return RETURNVALUE_QUIVERAMMOONLY;
	}

	// store items can be only moved into depot chest or store inbox
	if (item->isStoreItem() && !dynamic_cast<const DepotChest*>(this)) {
		return RETURNVALUE_ITEMCANNOTBEMOVEDTHERE;
	}

	if (auto parent = getParent()) {
		// don't allow moving items into container that is store item and is in store inbox
		if (isStoreItem() && dynamic_cast<const StoreInbox*>(parent)) {
			ReturnValue ret = RETURNVALUE_ITEMCANNOTBEMOVEDTHERE;
			if (!item->isStoreItem()) {
				ret = RETURNVALUE_CANNOTMOVEITEMISNOTSTOREITEM;
			}
			return ret;
		}

		if (hasBitSet(FLAG_NOLIMIT, flags)) {
			while (parent) {
				if (parent == &thing) {
					return RETURNVALUE_THISISIMPOSSIBLE;
				}

				parent = parent->getParent();
			}
		} else {
			while (parent) {
				if (parent == &thing) {
					return RETURNVALUE_THISISIMPOSSIBLE;
				}

				if (dynamic_cast<const Inbox*>(parent)) {
					return RETURNVALUE_CONTAINERNOTENOUGHROOM;
				}

				parent = parent->getParent();
			}

			if (index == INDEX_WHEREEVER && size() >= capacity() && !hasPagination()) {
				return RETURNVALUE_CONTAINERNOTENOUGHROOM;
			}
		}
	}

	if (actor && getBoolean(ConfigManager::ONLY_INVITED_CAN_MOVE_HOUSE_ITEMS)) {
		const auto topParent = getTopParent();
		if (const auto tile = topParent->getTile()) {
			if (const auto houseTile = tile->getHouseTile()) {
				if (!topParent->getCreature() && !houseTile->getHouse()->isInvited(actor->getPlayer())) {
					return RETURNVALUE_PLAYERISNOTINVITED;
				}
			}
		}

		if (topParent != this) {
			return topParent->queryAdd(INDEX_WHEREEVER, *item, count, flags | FLAG_CHILDISOWNER, actor);
		}
	}

	return RETURNVALUE_NOERROR;
}

ReturnValue Container::queryMaxCount(int32_t index, const Thing& thing, uint32_t count, uint32_t& maxQueryCount,
                                     uint32_t flags) const
{
	const Item* item = thing.getItem();
	if (!item) {
		maxQueryCount = 0;
		return RETURNVALUE_NOTPOSSIBLE;
	}

	if (hasBitSet(FLAG_NOLIMIT, flags) || hasPagination()) {
		maxQueryCount = std::max<uint32_t>(1, count);
		return RETURNVALUE_NOERROR;
	}

	int32_t freeSlots = std::max<int32_t>(capacity() - size(), 0);

	if (item->isStackable()) {
		uint32_t n = 0;

		if (index == INDEX_WHEREEVER) {
			// Iterate through every item and check how much free stackable slots there is.
			uint32_t slotIndex = 0;
			for (const auto& containerItemPtr : itemlist) {
				Item* containerItem = containerItemPtr.get();
				if (containerItem != item && containerItem->equals(item) &&
				    containerItem->getItemCount() < ITEM_STACK_SIZE) {
					if (queryAdd(slotIndex++, *item, count, flags) == RETURNVALUE_NOERROR) {
						n += ITEM_STACK_SIZE - containerItem->getItemCount();
					}
				}
			}
		} else {
			const Item* destItem = getItemByIndex(index);
			if (item->equals(destItem) && destItem->getItemCount() < ITEM_STACK_SIZE) {
				if (queryAdd(index, *item, count, flags) == RETURNVALUE_NOERROR) {
					n = ITEM_STACK_SIZE - destItem->getItemCount();
				}
			}
		}

		maxQueryCount = freeSlots * ITEM_STACK_SIZE + n;
		if (maxQueryCount < count) {
			return RETURNVALUE_CONTAINERNOTENOUGHROOM;
		}
	} else {
		maxQueryCount = freeSlots;
		if (maxQueryCount == 0) {
			return RETURNVALUE_CONTAINERNOTENOUGHROOM;
		}
	}
	return RETURNVALUE_NOERROR;
}

ReturnValue Container::queryRemove(const Thing& thing, uint32_t count, uint32_t flags,
                                   Creature* actor /*= nullptr */) const
{
	int32_t index = getThingIndex(&thing);
	if (index == -1) {
		return RETURNVALUE_NOTPOSSIBLE;
	}

	const Item* item = thing.getItem();
	if (!item) {
		return RETURNVALUE_NOTPOSSIBLE;
	}

	if (count == 0 || (item->isStackable() && count > item->getItemCount())) {
		return RETURNVALUE_NOTPOSSIBLE;
	}

	if (!item->isMoveable() && !hasBitSet(FLAG_IGNORENOTMOVEABLE, flags)) {
		return RETURNVALUE_NOTMOVEABLE;
	}

	if (actor && getBoolean(ConfigManager::ONLY_INVITED_CAN_MOVE_HOUSE_ITEMS)) {
		const auto topParent = getTopParent();
		if (const auto tile = topParent->getTile()) {
			if (const auto houseTile = tile->getHouseTile()) {
				if (!topParent->getCreature() && !houseTile->getHouse()->isInvited(actor->getPlayer())) {
					return RETURNVALUE_PLAYERISNOTINVITED;
				}
			}
		}
	}

	return RETURNVALUE_NOERROR;
}

Thing* Container::queryDestination(int32_t& index, const Thing& thing, Item** destItem, uint32_t& flags)
{
	if (!unlocked) {
		*destItem = nullptr;
		return this;
	}

	if (index == 254 /*move up*/) {
		index = INDEX_WHEREEVER;
		*destItem = nullptr;

		Container* parentContainer = dynamic_cast<Container*>(getParent());
		if (parentContainer) {
			return parentContainer;
		}
		return this;
	}

	if (index == 255 /*add wherever*/) {
		index = INDEX_WHEREEVER;
		*destItem = nullptr;
	} else if (index >= static_cast<int32_t>(capacity())) {
		/*
		if you have a container, maximize it to show all 20 slots
		then you open a bag that is inside the container you will have a bag
		with 8 slots and a "grey" area where the other 12 slots where from the
		container if you drop the item on that grey area the client calculates
		the slot position as if the bag has 20 slots
		*/
		index = INDEX_WHEREEVER;
		*destItem = nullptr;
	}

	const Item* item = thing.getItem();
	if (!item) {
		return this;
	}

	if (index != INDEX_WHEREEVER) {
		if (const auto itemFromIndex = getItemByIndex(index)) {
			if (const auto receiver = itemFromIndex->getReceiver()) {
				index = INDEX_WHEREEVER;
				*destItem = nullptr;
				return receiver;
			}

			*destItem = itemFromIndex;
		}
	}

	bool autoStack = !hasBitSet(FLAG_IGNOREAUTOSTACK, flags);
	if (autoStack && item->isStackable() && item->getParent() != this) {
		if (*destItem && (*destItem)->equals(item) && (*destItem)->getItemCount() < ITEM_STACK_SIZE) {
			return this;
		}

		// try find a suitable item to stack with
		uint32_t n = 0;
		for (const auto& listItemPtr : itemlist) {
			Item* listItem = listItemPtr.get();
			if (listItem != item && listItem->equals(item) && listItem->getItemCount() < ITEM_STACK_SIZE) {
				*destItem = listItem;
				index = n;
				return this;
			}
			++n;
		}
	}
	return this;
}

void Container::addThing(int32_t index, Thing* thing)
{
	if (index >= static_cast<int32_t>(capacity())) {
		return /*RETURNVALUE_NOTPOSSIBLE*/;
	}

	Item* item = thing->getItem();
	if (!item) {
		return /*RETURNVALUE_NOTPOSSIBLE*/;
	}

	item->setParent(this);
	itemlist.push_front(item->shared_from_this());
	updateItemWeight(item->getWeight());
	ammoCount += item->getItemCount();

	// send change to client
	if (hasParent()) {
		onAddContainerItem(item);
	}
}

void Container::addItemBack(Item* item)
{
	addItem(item);
	updateItemWeight(item->getWeight());
	ammoCount += item->getItemCount();

	// send change to client
	if (hasParent()) {
		onAddContainerItem(item);
	}
}

void Container::updateThing(Thing* thing, uint16_t itemId, uint32_t count)
{
	int32_t index = getThingIndex(thing);
	if (index == -1) {
		return /*RETURNVALUE_NOTPOSSIBLE*/;
	}

	Item* item = thing->getItem();
	if (!item) {
		return /*RETURNVALUE_NOTPOSSIBLE*/;
	}

	ammoCount += count;
	ammoCount -= item->getItemCount();

	const int32_t oldWeight = item->getWeight();
	item->setID(itemId);
	item->setSubType(count);
	updateItemWeight(-oldWeight + item->getWeight());

	// send change to client
	if (hasParent()) {
		onUpdateContainerItem(index, item, item);
	}
}

void Container::replaceThing(uint32_t index, Thing* thing)
{
	if (!thing) {
		return;
	}

	Item* item = thing->getItem();
	if (!item) {
		return /*RETURNVALUE_NOTPOSSIBLE*/;
	}

	Item* replacedItem = getItemByIndex(index);
	if (!replacedItem) {
		return /*RETURNVALUE_NOTPOSSIBLE*/;
	}

	ammoCount -= replacedItem->getItemCount();

	// the replaced item is still used by the caller, keep it until the end of the cycle
	g_game.ReleaseItem(replacedItem);
	itemlist[index] = item->shared_from_this();
	item->setParent(this);
	updateItemWeight(-static_cast<int32_t>(replacedItem->getWeight()) + item->getWeight());

	ammoCount += item->getItemCount();

	// send change to client
	if (hasParent()) {
		onUpdateContainerItem(index, replacedItem, item);
	}

	replacedItem->setParent(nullptr);
}

void Container::removeThing(Thing* thing, uint32_t count)
{
	if (!thing) {
		return;
	}

	Item* item = thing->getItem();
	if (!item) {
		return /*RETURNVALUE_NOTPOSSIBLE*/;
	}

	int32_t index = getThingIndex(thing);
	if (index == -1) {
		return /*RETURNVALUE_NOTPOSSIBLE*/;
	}

	if (item->isStackable() && count != item->getItemCount()) {
		uint8_t newCount = static_cast<uint8_t>(std::max<int32_t>(0, item->getItemCount() - count));
		const int32_t oldWeight = item->getWeight();

		ammoCount -= (item->getItemCount() - newCount);

		item->setItemCount(newCount);
		updateItemWeight(-oldWeight + item->getWeight());

		// send change to client
		if (hasParent()) {
			onUpdateContainerItem(index, item, item);
		}
	} else {
		updateItemWeight(-static_cast<int32_t>(item->getWeight()));

		ammoCount -= item->getItemCount();

		// send change to client
		if (hasParent()) {
			onRemoveContainerItem(index, item);
		}

		// the container lets go of the item, keep it until the end of the cycle
		g_game.ReleaseItem(item);
		item->setParent(nullptr);
		itemlist.erase(itemlist.begin() + index);
	}
}

int32_t Container::getThingIndex(const Thing* thing) const
{
	int32_t index = 0;
	for (const auto& itemPtr : itemlist) {
		Item* item = itemPtr.get();
		if (item == thing) {
			return index;
		}
		++index;
	}
	return -1;
}

uint32_t Container::getItemTypeCount(uint16_t itemId, int32_t subType /* = -1*/) const
{
	uint32_t count = 0;
	for (const auto& itemPtr : itemlist) {
		Item* item = itemPtr.get();
		if (item->getID() == itemId) {
			count += countByType(item, subType);
		}
	}
	return count;
}

std::map<uint32_t, uint32_t>& Container::getAllItemTypeCount(std::map<uint32_t, uint32_t>& countMap) const
{
	for (const auto& itemPtr : itemlist) {
		Item* item = itemPtr.get();
		countMap[item->getID()] += item->getItemCount();
	}
	return countMap;
}

ItemVector Container::getItems(bool recursive /*= false*/)
{
	ItemVector containerItems;
	if (recursive) {
		for (ContainerIterator it = iterator(); it.hasNext(); it.advance()) {
			containerItems.push_back(*it);
		}
	} else {
		for (const auto& itemPtr : itemlist) {
			Item* item = itemPtr.get();
			containerItems.push_back(item);
		}
	}
	return containerItems;
}

void Container::postAddNotification(Thing* thing, const Thing* oldParent, int32_t index, ReceiverLink_t)
{
	const auto topParent = getTopParent();
	if (topParent == this) {
		if (const auto tile = topParent->getTile()) {
			// Container is at the top level, on the ground
			tile->postAddNotification(thing, oldParent, index, LINK_NEAR);
		}
	} else if (const auto creature = topParent->getCreature()) {
		if (const auto player = creature->getPlayer()) {
			// Container is inside a player's inventory
			player->postAddNotification(thing, oldParent, index, LINK_TOPPARENT);
		}
	} else {
		// Container is inside another container
		topParent->postAddNotification(thing, oldParent, index, LINK_PARENT);
	}
}

void Container::postRemoveNotification(Thing* thing, const Thing* newParent, int32_t index, ReceiverLink_t)
{
	const auto topParent = getTopParent();
	if (topParent == this) {
		if (const auto tile = topParent->getTile()) {
			// Container is at the top level, on the ground
			tile->postRemoveNotification(thing, newParent, index, LINK_NEAR);
		}
	} else if (const auto creature = topParent->getCreature()) {
		if (const auto player = creature->getPlayer()) {
			// Container is inside a player's inventory
			player->postRemoveNotification(thing, newParent, index, LINK_TOPPARENT);
		}
	} else {
		// Container is inside another container
		topParent->postRemoveNotification(thing, newParent, index, LINK_PARENT);
	}
}

void Container::internalRemoveThing(Thing* thing)
{
	auto cit = std::find_if(itemlist.begin(), itemlist.end(), [thing](const auto& it) { return it.get() == thing; });
	if (cit == itemlist.end()) {
		return;
	}

	g_game.ReleaseItem(*cit);
	itemlist.erase(cit);
}

void Container::internalAddThing(uint32_t, Thing* thing)
{
	Item* item = thing->getItem();
	if (!item) {
		return;
	}

	item->setParent(this);
	itemlist.push_front(item->shared_from_this());
	updateItemWeight(item->getWeight());
	ammoCount += item->getItemCount();
}

void Container::startDecaying()
{
	Item::startDecaying();

	for (const auto& itemPtr : itemlist) {
		Item* item = itemPtr.get();
		item->startDecaying();
	}
}

ContainerIterator Container::iterator() const
{
	ContainerIterator cit;
	if (!itemlist.empty()) {
		cit.over.push_back(this);
		cit.cur = itemlist.begin();
	}
	return cit;
}

Item* ContainerIterator::operator*() { return cur->get(); }

void ContainerIterator::advance()
{
	if (Item* i = cur->get()) {
		if (Container* c = i->getContainer()) {
			if (!c->empty()) {
				over.push_back(c);
			}
		}
	}

	++cur;

	if (cur == over.front()->itemlist.end()) {
		over.pop_front();
		if (!over.empty()) {
			cur = over.front()->itemlist.begin();
		}
	}
}
