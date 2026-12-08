// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_IOMAPSERIALIZE_H
#define FS_IOMAPSERIALIZE_H

class Container;
class House;
class Item;
class Map;
class PropStream;
class PropWriteStream;
class Thing;
class Tile;

class IOMapSerialize
{
public:
	static void loadHouseItems(Map* map);
	static bool saveHouseItems();
	static bool loadHouseInfo();
	static bool saveHouseInfo();

	// Removes houses that are in the database but not on the map, after sending their items to the owner. Players
	// can only be loaded once the game state is initialized, so this cannot be part of loadHouseInfo.
	static void removeMissingHouses();

	static bool saveHouse(House* house);

private:
	static void saveItem(PropWriteStream& stream, const Item* item);
	static void saveTile(PropWriteStream& stream, const Tile* tile);

	static bool loadContainer(PropStream& propStream, Container* container);
	static bool loadItem(PropStream& propStream, Thing* parent);

	static bool sendHouseItemsToOwner(uint32_t houseId, uint32_t ownerId, uint32_t& itemCount);
};

#endif // FS_IOMAPSERIALIZE_H
