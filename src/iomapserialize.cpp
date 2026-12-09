// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "iomapserialize.h"

#include "bed.h"
#include "game.h"
#include "housetile.h"
#include "iologindata.h"

extern Game g_game;

void IOMapSerialize::loadHouseItems(Map* map)
{
	int64_t start = OTSYS_TIME();

	DBResult_ptr result = Database::getInstance().storeQuery("SELECT `house_id`, `data` FROM `tile_store`");
	if (!result) {
		return;
	}

	do {
		// items of a house that is not on the map are handed to its owner in removeMissingHouses
		if (!map->houses.getHouse(result->getNumber<uint32_t>("house_id"))) {
			continue;
		}

		auto attr = result->getString("data");
		PropStream propStream;
		propStream.init(attr.data(), attr.size());

		uint16_t x, y;
		uint8_t z;
		if (!propStream.read<uint16_t>(x) || !propStream.read<uint16_t>(y) || !propStream.read<uint8_t>(z)) {
			continue;
		}

		Tile* tile = map->getTile(x, y, z);
		if (!tile) {
			continue;
		}

		uint32_t item_count;
		if (!propStream.read<uint32_t>(item_count)) {
			continue;
		}

		while (item_count--) {
			loadItem(propStream, tile);
		}
	} while (result->next());
	std::cout << "> Loaded house items in: " << (OTSYS_TIME() - start) / (1000.) << " s" << std::endl;
}

bool IOMapSerialize::saveHouseItems()
{
	int64_t start = OTSYS_TIME();
	Database& db = Database::getInstance();

	// Start the transaction
	DBTransaction transaction;
	if (!transaction.begin()) {
		return false;
	}

	// clear old tile data
	if (!db.executeQuery("DELETE FROM `tile_store`")) {
		return false;
	}

	DBInsert stmt("INSERT INTO `tile_store` (`house_id`, `data`) VALUES ");

	PropWriteStream stream;
	for (const auto& it : g_game.map.houses.getHouses()) {
		// save house items
		House* house = it.second.get();
		for (HouseTile* tile : house->getTiles()) {
			saveTile(stream, tile);

			if (auto attributes = stream.getStream(); !attributes.empty()) {
				if (!stmt.addRow(fmt::format("{:d}, {:s}", house->getId(), db.escapeString(attributes)))) {
					return false;
				}
				stream.clear();
			}
		}
	}

	if (!stmt.execute()) {
		return false;
	}

	// End the transaction
	bool success = transaction.commit();
	std::cout << "> Saved house items in: " << (OTSYS_TIME() - start) / (1000.) << " s" << std::endl;
	return success;
}

void IOMapSerialize::removeMissingHouses()
{
	Database& db = Database::getInstance();

	DBResult_ptr result = db.storeQuery("SELECT `id`, `owner` FROM `houses`");
	if (!result) {
		return;
	}

	do {
		uint32_t houseId = result->getNumber<uint32_t>("id");
		if (g_game.map.houses.getHouse(houseId)) {
			continue;
		}

		uint32_t ownerId = result->getNumber<uint32_t>("owner");

		// deleting the house also deletes its stored items, hand them to the owner first
		uint32_t itemCount = 0;
		if (ownerId != 0 && !sendHouseItemsToOwner(houseId, ownerId, itemCount)) {
			std::cout << "[Warning - IOMapSerialize::removeMissingHouses] House " << houseId
			          << " does not exist on the map, but its items could not be sent to the owner (owner: " << ownerId
			          << "). Keeping it in the database." << std::endl;
			continue;
		}

		std::cout << "[Warning - IOMapSerialize::removeMissingHouses] House " << houseId
		          << " does not exist on the map, removing it from the database (owner: " << ownerId << ", "
		          << itemCount << " items sent to the owner's inbox)." << std::endl;
		db.executeQuery(fmt::format("DELETE FROM `houses` WHERE `id` = {:d}", houseId));
	} while (result->next());
}

bool IOMapSerialize::sendHouseItemsToOwner(uint32_t houseId, uint32_t ownerId, uint32_t& itemCount)
{
	DBResult_ptr result = Database::getInstance().storeQuery(
	    fmt::format("SELECT `data` FROM `tile_store` WHERE `house_id` = {:d}", houseId));
	if (!result) {
		return true;
	}

	if (IOLoginData::getNameByGuid(ownerId).empty()) {
		// the owner does not exist anymore, there is nobody to send the items to
		return true;
	}

	Player owner(nullptr);
	if (!IOLoginData::loadPlayerById(&owner, ownerId)) {
		return false;
	}

	// the tiles of the house are gone, load the items into a container instead
	Container holder{ITEM_BAG};
	do {
		auto attr = result->getString("data");
		PropStream propStream;
		propStream.init(attr.data(), attr.size());

		uint16_t x, y;
		uint8_t z;
		uint32_t tileItemCount;
		if (!propStream.read<uint16_t>(x) || !propStream.read<uint16_t>(y) || !propStream.read<uint8_t>(z) ||
		    !propStream.read<uint32_t>(tileItemCount)) {
			continue;
		}

		while (tileItemCount--) {
			if (!loadItem(propStream, &holder)) {
				break;
			}
		}
	} while (result->next());

	// same selection as House::transferToDepot
	ItemList moveItemList;
	for (const auto& itemPtr : holder.getItemList()) {
		Item* item = itemPtr.get();
		if (item->isPickupable()) {
			moveItemList.push_back(item);
		} else if (const Container* container = item->getContainer()) {
			for (const auto& containerItemPtr : container->getItemList()) {
				Item* containerItem = containerItemPtr.get();
				moveItemList.push_back(containerItem);
			}
		}
	}

	if (moveItemList.empty()) {
		return true;
	}

	for (Item* item : moveItemList) {
		if (g_game.internalMoveItem(item->getParent(), owner.getInbox().get(), INDEX_WHEREEVER, item,
		                            item->getItemCount(), nullptr, FLAG_NOLIMIT) == RETURNVALUE_NOERROR) {
			++itemCount;
		}
	}
	return IOLoginData::savePlayer(&owner);
}

bool IOMapSerialize::loadContainer(PropStream& propStream, Container* container)
{
	while (container->serializationCount > 0) {
		if (!loadItem(propStream, container)) {
			std::cout << "[Warning - IOMapSerialize::loadContainer] Unserialization error for container item: "
			          << container->getID() << std::endl;
			return false;
		}
		container->serializationCount--;
	}

	uint8_t endAttr;
	if (!propStream.read<uint8_t>(endAttr) || endAttr != 0) {
		std::cout << "[Warning - IOMapSerialize::loadContainer] Unserialization error for container item: "
		          << container->getID() << std::endl;
		return false;
	}
	return true;
}

bool IOMapSerialize::loadItem(PropStream& propStream, Thing* parent)
{
	uint16_t id;
	if (!propStream.read<uint16_t>(id)) {
		return false;
	}

	Tile* tile = nullptr;
	if (!parent->hasParent()) {
		tile = parent->getTile();
	}

	const ItemType& iType = Item::items[id];
	if (iType.moveable || iType.forceSerialize || !tile) {
		// create a new item
		Item* item = Item::CreateItem(id);
		if (item) {
			if (item->unserializeAttr(propStream)) {
				Container* container = item->getContainer();
				if (container && !loadContainer(propStream, container)) {
					return false;
				}

				parent->internalAddThing(item);
				item->startDecaying();
			} else {
				std::cout << "WARNING: Unserialization error in IOMapSerialize::loadItem()" << id << std::endl;
				return false;
			}
		}
	} else {
		// Stationary items like doors/beds/blackboards/bookcases
		Item* item = nullptr;
		if (const TileItemVector* items = tile->getItemList()) {
			for (const auto& findItemPtr : *items) {
				Item* findItem = findItemPtr.get();
				if (findItem->getID() == id) {
					item = findItem;
					break;
				} else if (iType.isDoor() && findItem->getDoor()) {
					item = findItem;
					break;
				} else if (iType.isBed() && findItem->getBed()) {
					item = findItem;
					break;
				}
			}
		}

		if (item) {
			if (item->unserializeAttr(propStream)) {
				Container* container = item->getContainer();
				if (container && !loadContainer(propStream, container)) {
					return false;
				}

				g_game.transformItem(item, id);
			} else {
				std::cout << "WARNING: Unserialization error in IOMapSerialize::loadItem()" << id << std::endl;
			}
		} else {
			// The map changed since the last save, just read the attributes
			Item* dummy = Item::CreateItem(id); // never placed, so it is released with the other new items
			if (dummy) {
				dummy->unserializeAttr(propStream);
				Container* container = dummy->getContainer();
				if (container) {
					if (!loadContainer(propStream, container)) {
						return false;
					}
				} else if (BedItem* bedItem = dynamic_cast<BedItem*>(dummy)) {
					uint32_t sleeperGUID = bedItem->getSleeper();
					if (sleeperGUID != 0) {
						g_game.removeBedSleeper(sleeperGUID);
					}
				}
			}
		}
	}
	return true;
}

void IOMapSerialize::saveItem(PropWriteStream& stream, const Item* item)
{
	const Container* container = item->getContainer();

	// Write ID & props
	stream.write<uint16_t>(item->getID());
	item->serializeAttr(stream);

	if (container) {
		// Hack our way into the attributes
		stream.write<uint8_t>(ATTR_CONTAINER_ITEMS);
		stream.write<uint32_t>(container->size());
		for (auto it = container->getReversedItems(), end = container->getReversedEnd(); it != end; ++it) {
			saveItem(stream, it->get());
		}
	}

	stream.write<uint8_t>(0x00); // attr end
}

void IOMapSerialize::saveTile(PropWriteStream& stream, const Tile* tile)
{
	const TileItemVector* tileItems = tile->getItemList();
	if (!tileItems) {
		return;
	}

	// Items are loaded back with Tile::internalAddThing, which appends top items after those with the same order but
	// inserts down items at the beginning. Save top items in stack order and down items reversed so that both keep
	// their order.
	std::vector<Item*> items;
	std::vector<Item*> downItems;
	for (const auto& itemPtr : *tileItems) {
		Item* item = itemPtr.get();
		const ItemType& it = Item::items[item->getID()];

		// Note that these are NEGATED, ie. these are the items that will be saved.
		if (!(it.moveable || it.forceSerialize || item->getDoor() ||
		      (item->getContainer() && !item->getContainer()->empty()) || it.canWriteText || item->getBed())) {
			continue;
		}

		// doors and beds as they are in the map are loaded from the map, saving them would override later map edits
		if (!it.moveable && !it.forceSerialize) {
			if (const Door* door = item->getDoor(); door && door->getMapId() == item->getID()) {
				continue;
			}

			if (const BedItem* bed = item->getBed();
			    bed && bed->getMapId() == item->getID() && bed->getSleeper() == 0) {
				continue;
			}
		}

		if (it.alwaysOnTop) {
			items.push_back(item);
		} else {
			downItems.push_back(item);
		}
	}
	items.insert(items.end(), downItems.rbegin(), downItems.rend());
	const uint32_t count = items.size();

	if (!items.empty()) {
		const Position& tilePosition = tile->getPosition();
		stream.write<uint16_t>(tilePosition.x);
		stream.write<uint16_t>(tilePosition.y);
		stream.write<uint8_t>(tilePosition.z);

		stream.write<uint32_t>(count);
		for (const Item* item : items) {
			saveItem(stream, item);
		}
	}
}

bool IOMapSerialize::loadHouseInfo()
{
	Database& db = Database::getInstance();

	DBResult_ptr result = db.storeQuery("SELECT `id`, `owner`, `paid`, `warnings` FROM `houses`");
	if (!result) {
		return false;
	}

	do {
		House* house = g_game.map.houses.getHouse(result->getNumber<uint32_t>("id"));
		if (house) {
			house->setOwner(result->getNumber<uint32_t>("owner"), false);
			house->setPaidUntil(result->getNumber<time_t>("paid"));
			house->setPayRentWarnings(result->getNumber<uint32_t>("warnings"));
		}
	} while (result->next());

	result = db.storeQuery("SELECT `house_id`, `listid`, `list` FROM `house_lists`");
	if (result) {
		do {
			House* house = g_game.map.houses.getHouse(result->getNumber<uint32_t>("house_id"));
			if (house) {
				house->setAccessList(result->getNumber<uint32_t>("listid"), result->getString("list"));
			}
		} while (result->next());
	}
	return true;
}

bool IOMapSerialize::saveHouseInfo()
{
	Database& db = Database::getInstance();

	DBTransaction transaction;
	if (!transaction.begin()) {
		return false;
	}

	if (!db.executeQuery("DELETE FROM `house_lists`")) {
		return false;
	}

	for (const auto& it : g_game.map.houses.getHouses()) {
		House* house = it.second.get();
		DBResult_ptr result = db.storeQuery(fmt::format("SELECT `id` FROM `houses` WHERE `id` = {:d}", house->getId()));
		if (result) {
			db.executeQuery(fmt::format(
			    "UPDATE `houses` SET `owner` = {:d}, `paid` = {:d}, `warnings` = {:d}, `name` = {:s}, `town_id` = {:d}, `rent` = {:d}, `size` = {:d}, `beds` = {:d} WHERE `id` = {:d}",
			    house->getOwner(), house->getPaidUntil(), house->getPayRentWarnings(),
			    db.escapeString(house->getName()), house->getTownId(), house->getRent(), house->getTiles().size(),
			    house->getBedCount(), house->getId()));
		} else {
			db.executeQuery(fmt::format(
			    "INSERT INTO `houses` (`id`, `owner`, `paid`, `warnings`, `name`, `town_id`, `rent`, `size`, `beds`) VALUES ({:d}, {:d}, {:d}, {:d}, {:s}, {:d}, {:d}, {:d}, {:d})",
			    house->getId(), house->getOwner(), house->getPaidUntil(), house->getPayRentWarnings(),
			    db.escapeString(house->getName()), house->getTownId(), house->getRent(), house->getTiles().size(),
			    house->getBedCount()));
		}
	}

	DBInsert stmt("INSERT INTO `house_lists` (`house_id` , `listid` , `list`) VALUES ");

	for (const auto& it : g_game.map.houses.getHouses()) {
		House* house = it.second.get();

		std::string listText;
		if (house->getAccessList(GUEST_LIST, listText) && !listText.empty()) {
			if (!stmt.addRow(fmt::format("{:d}, {:d}, {:s}", house->getId(), std::to_underlying(GUEST_LIST),
			                             db.escapeString(listText)))) {
				return false;
			}

			listText.clear();
		}

		if (house->getAccessList(SUBOWNER_LIST, listText) && !listText.empty()) {
			if (!stmt.addRow(fmt::format("{:d}, {:d}, {:s}", house->getId(), std::to_underlying(SUBOWNER_LIST),
			                             db.escapeString(listText)))) {
				return false;
			}

			listText.clear();
		}

		for (const auto& doorPtr : house->getDoors()) {
			Door* door = doorPtr.get();
			if (door->getAccessList(listText) && !listText.empty()) {
				if (!stmt.addRow(fmt::format("{:d}, {:d}, {:s}", house->getId(), door->getDoorId(),
				                             db.escapeString(listText)))) {
					return false;
				}

				listText.clear();
			}
		}
	}

	if (!stmt.execute()) {
		return false;
	}

	return transaction.commit();
}

bool IOMapSerialize::saveHouse(House* house)
{
	Database& db = Database::getInstance();

	// Start the transaction
	DBTransaction transaction;
	if (!transaction.begin()) {
		return false;
	}

	uint32_t houseId = house->getId();

	// clear old tile data
	if (!db.executeQuery(fmt::format("DELETE FROM `tile_store` WHERE `house_id` = {:d}", houseId))) {
		return false;
	}

	DBInsert stmt("INSERT INTO `tile_store` (`house_id`, `data`) VALUES ");

	PropWriteStream stream;
	for (HouseTile* tile : house->getTiles()) {
		saveTile(stream, tile);

		if (auto attributes = stream.getStream(); attributes.size() > 0) {
			if (!stmt.addRow(fmt::format("{:d}, {:s}", houseId, db.escapeString(attributes)))) {
				return false;
			}
			stream.clear();
		}
	}

	if (!stmt.execute()) {
		return false;
	}

	// End the transaction
	return transaction.commit();
}
