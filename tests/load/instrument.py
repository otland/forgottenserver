#!/usr/bin/env python3
"""Adds lifetime instrumentation to a source tree: instrument.py <tree>. For test builds only.

Every Item and Creature registers itself while it is alive. Two Lua functions expose that:

  Game.getLiveObjects() -> items, creatures
      how many exist right now

  Game.getCensus() -> table
      walks everything that owns items or creatures (map tiles, containers, players with their depots and inboxes,
      houses, the decay and release lists) and compares that with what is alive. An object that is alive but that
      no owner can reach is a leak, whatever else is going on in the world at that moment. Details of unreachable
      objects are printed as CENSUS lines.

The edits are textual and written to apply to upstream master as well as to the shared_ptr branches.
"""
import os
import sys

root = sys.argv[1]


def edit(path, pairs):
    path = os.path.join(root, path)
    with open(path) as source:
        text = source.read()
    for old, new in pairs:
        if old not in text:
            raise SystemExit("instrument.py: %s no longer contains %r" % (path, old))
        text = text.replace(old, new, 1)
    with open(path, "w") as target:
        target.write(text)


PROBE = '''
#include <atomic>
#include <mutex>
#include <unordered_set>

class Creature;
class Item;

namespace leakprobe {

inline std::atomic<long long> items{0}, creatures{0};
inline std::mutex mutex;
inline std::unordered_set<const Item*> liveItems;
inline std::unordered_set<const Creature*> liveCreatures;

struct ItemProbe
{
	explicit ItemProbe(const Item* owner) : owner(owner)
	{
		++items;
		std::lock_guard<std::mutex> lock(mutex);
		liveItems.insert(owner);
	}
	ItemProbe(const ItemProbe&) = delete;
	~ItemProbe()
	{
		--items;
		std::lock_guard<std::mutex> lock(mutex);
		liveItems.erase(owner);
	}
	const Item* owner;
};

struct CreatureProbe
{
	explicit CreatureProbe(const Creature* owner) : owner(owner)
	{
		++creatures;
		std::lock_guard<std::mutex> lock(mutex);
		liveCreatures.insert(owner);
	}
	CreatureProbe(const CreatureProbe&) = delete;
	~CreatureProbe()
	{
		--creatures;
		std::lock_guard<std::mutex> lock(mutex);
		liveCreatures.erase(owner);
	}
	const Creature* owner;
};

struct Census
{
	long long liveItems = 0, reachableItems = 0, pendingItems = 0, unreachableItems = 0;
	long long liveCreatures = 0, heldCreatures = 0, pendingCreatures = 0, unreachableCreatures = 0;
	long long danglingParents = 0;
};

} // namespace leakprobe
'''

CENSUS = '''
#include "connection.h"
#include "protocolgame.h"
#include "spawn.h"

// --- load test instrumentation (tests/load/instrument.py) ---------------------------------------------------------
namespace {

template <class T>
const T* censusPtr(const T* pointer)
{
	return pointer;
}

template <class T>
const T* censusPtr(const std::shared_ptr<T>& pointer)
{
	return pointer.get();
}

template <class T>
const T* censusPtr(const std::unique_ptr<T>& pointer)
{
	return pointer.get();
}

struct CensusWalker
{
	std::unordered_set<const Item*> seen;
	std::unordered_set<const Thing*> tiles;

	void visit(const Item* item)
	{
		// a raw pointer may be stale (an open container of a player that left, for one), only follow it to
		// something that exists
		if (!item || !leakprobe::liveItems.contains(item) || !seen.insert(item).second) {
			return;
		}

		if (const Container* container = item->getContainer()) {
			for (const auto& content : container->getItemList()) {
				visit(censusPtr(content));
			}
		}
	}

	void visit(const Tile* tile)
	{
		tiles.insert(tile);
		visit(tile->getGround());
		if (const TileItemVector* tileItems = tile->getItemList()) {
			for (const auto& item : *tileItems) {
				visit(censusPtr(item));
			}
		}
	}

	void visit(const QTreeNode* node)
	{
		if (!node) {
			return;
		}

		if (!node->isLeaf()) {
			for (int i = 0; i < 4; ++i) {
				visit(node->loadtestChild(i));
			}
			return;
		}

		const auto leaf = static_cast<const QTreeLeafNode*>(node);
		for (int z = 0; z < MAP_MAX_LAYERS; ++z) {
			const Floor* floor = leaf->getFloor(z);
			if (!floor) {
				continue;
			}

			for (const auto& row : floor->tiles) {
				for (const auto& tile : row) {
					if (tile) {
						visit(censusPtr(tile));
					}
				}
			}
		}
	}
};

} // namespace

leakprobe::Census Game::loadtestCensus()
{
	std::lock_guard<std::mutex> lock(leakprobe::mutex);

	CensusWalker walker;
	walker.visit(&map.loadtestRoot());

	for (const auto& [id, house] : map.houses.getHouses()) {
		walker.visit(house->loadtestTransferContainer());
	}

	int stalePointers = 0;

	// every player that exists owns its items, in the game or not; a player that should not exist any more is
	// reported below as an unreachable creature, not as a pile of unreachable items
	for (const Creature* creature : leakprobe::liveCreatures) {
		const Player* player = creature->getPlayer();
		if (!player) {
			continue;
		}

		for (const auto& item : player->inventory) {
			walker.visit(censusPtr(item));
		}
		for (const auto& [depotId, chest] : player->depotChests) {
			walker.visit(censusPtr(chest));
		}
		walker.visit(censusPtr(player->depotLocker));
		walker.visit(censusPtr(player->rewardChest));
		walker.visit(censusPtr(player->inbox));
		walker.visit(censusPtr(player->storeInbox));
		walker.visit(censusPtr(player->tradeItem));
		walker.visit(censusPtr(player->writeItem));
		for (const auto& [cid, openContainer] : player->openContainers) {
			if (openContainer.container && !leakprobe::liveItems.contains(openContainer.container) &&
			    ++stalePointers <= 10) {
				std::cout << "CENSUS stale pointer: open container " << static_cast<int>(cid) << " of "
				          << player->getName() << (player->isRemoved() ? " (removed)" : " (in game)")
				          << " was destroyed" << std::endl;
			}
			walker.visit(openContainer.container);
		}
	}

	for (const auto& [tile, container] : browseFields) {
		walker.visit(container);
	}

	leakprobe::Census census;
	census.reachableItems = walker.seen.size();

	// kept alive on purpose until the end of the cycle or until they decay
	for (const auto& item : ToReleaseItems) {
		walker.visit(censusPtr(item));
	}
	for (const auto& item : toDecayItems) {
		walker.visit(censusPtr(item));
	}
	for (const auto& bucket : decayItems) {
		for (const auto& item : bucket) {
			walker.visit(censusPtr(item));
		}
	}
	census.pendingItems = walker.seen.size() - census.reachableItems;

	census.liveItems = leakprobe::liveItems.size();
	census.liveCreatures = leakprobe::liveCreatures.size();

	// unreachable items; what an unreachable container holds is reported with the container
	std::vector<const Item*> unreachable;
	for (const Item* item : leakprobe::liveItems) {
		if (!walker.seen.contains(item)) {
			unreachable.push_back(item);
		}
	}
	census.unreachableItems = unreachable.size();

	if (!unreachable.empty()) {
		CensusWalker contents;
		for (const Item* item : unreachable) {
			if (const Container* container = item->getContainer()) {
				for (const auto& content : container->getItemList()) {
					contents.visit(censusPtr(content));
				}
			}
		}

		std::map<std::string, int> kinds;
		for (const Item* item : unreachable) {
			if (!contents.seen.contains(item)) {
				const Container* container = item->getContainer();
				++kinds[fmt::format("item {:d} ({:s}){:s}{:s}", item->getID(), item->getName(),
				                    container ? fmt::format(", container with {:d} item(s)", container->size()) : "",
				                    item->hasParent() ? ", has a parent" : ", no parent")];
			}
		}

		int shown = 0;
		for (const auto& [kind, count] : kinds) {
			if (++shown > 20) {
				std::cout << "CENSUS ... and " << (kinds.size() - 20) << " more kinds" << std::endl;
				break;
			}
			std::cout << "CENSUS unreachable x" << count << ": " << kind << std::endl;
		}
	}

	// Parents. An item's parent must exist, or the item points at freed memory and the next getParent(),
	// getTopParent() or getHoldingPlayer() on it reads it. A parent that exists but does not hold the item is
	// reported too: when that parent goes away, it does not know to clear the pointer.
	{
		std::unordered_set<const Thing*> things = walker.tiles;
		for (const Item* item : leakprobe::liveItems) {
			things.insert(item);
		}
		for (const Creature* creature : leakprobe::liveCreatures) {
			things.insert(creature);
		}

		std::map<std::string, int> parentKinds;
		for (const Item* item : leakprobe::liveItems) {
			const Thing* parent = item->getRealParent();
			if (!parent) {
				continue;
			}

			const auto what = fmt::format("item {:d} ({:s})", item->getID(), item->getName());
			if (!things.contains(parent)) {
				++census.danglingParents;
				++parentKinds["dangling: " + what];
			} else if (parent->getThingIndex(item) < 0) {
				std::string holder = "something else";
				// a creature answers getTile() with the tile it stands on, so ask for creatures first
				if (const Item* parentItem = parent->getItem()) {
					holder = fmt::format("item {:d}", parentItem->getID());
				} else if (const Creature* creature = parent->getCreature()) {
					holder = creature->getPlayer() ? "a player" : "a creature";
				} else if (parent->getTile()) {
					holder = "a tile";
				}
				++parentKinds[fmt::format("not held: {:s}, parent {:s}", what, holder)];
			}
		}

		int shownParents = 0;
		for (const auto& [kind, count] : parentKinds) {
			if (++shownParents > 20) {
				break;
			}
			std::cout << "CENSUS parent x" << count << ": " << kind << std::endl;
		}
	}

	// Creatures: in the game, or still referenced by something that is. A creature that was removed stays around
	// while a spawn, a target list, a summoner or a connection refers to it ("held"); one that nothing refers to
	// any more, or only other such creatures, is a leak.
	std::unordered_set<const Creature*> reached;
	std::vector<const Creature*> queue;
	const auto reach = [&](const Creature* creature) {
		// a raw pointer may be stale, only follow it to something that exists
		if (creature && leakprobe::liveCreatures.contains(creature) && reached.insert(creature).second) {
			queue.push_back(creature);
		}
	};

	for (const auto& [id, creature] : players) {
		reach(censusPtr(creature));
	}
	for (const auto& [id, creature] : monsters) {
		reach(censusPtr(creature));
	}
	for (const auto& [id, creature] : npcs) {
		reach(censusPtr(creature));
	}
	const size_t inGame = reached.size();

	for (const auto& creature : ToReleaseCreatures) {
		reach(censusPtr(creature));
	}
	census.pendingCreatures = reached.size() - inGame;

	for (const auto& list : checkCreatureLists) {
		for (const auto& creature : list) {
			reach(censusPtr(creature));
		}
	}
	for (const auto& spawn : map.spawns.spawnList) {
		for (const auto& [id, monster] : spawn.spawnedMap) {
			reach(censusPtr(monster));
		}
	}
	{
		auto& manager = ConnectionManager::getInstance();
		std::lock_guard<std::mutex> connectionsLock(manager.connectionManagerLock);
		for (const auto& connection : manager.connections) {
			if (const auto protocol = std::dynamic_pointer_cast<ProtocolGame>(connection->protocol)) {
				reach(censusPtr(protocol->player));
			}
		}
	}

	while (!queue.empty()) {
		const Creature* creature = queue.back();
		queue.pop_back();

		reach(creature->master);
		reach(creature->attackedCreature);
		reach(creature->followCreature);
		for (const auto& summon : creature->summons) {
			reach(censusPtr(summon));
		}
		if (const Monster* monster = creature->getMonster()) {
			for (const auto& target : monster->getTargetList()) {
				reach(censusPtr(target));
			}
			for (const auto& other : monster->getFriendList()) {
				reach(censusPtr(other));
			}
		}
	}
	census.heldCreatures = reached.size() - inGame - census.pendingCreatures;

	std::map<std::string, int> creatureKinds;
	for (const Creature* creature : leakprobe::liveCreatures) {
		if (!reached.contains(creature)) {
			++census.unreachableCreatures;
			++creatureKinds[fmt::format("creature {:s}{:s}", creature->getName(),
			                            creature->isRemoved() ? ", removed" : ", not removed")];
		}
	}

	int shown = 0;
	for (const auto& [kind, count] : creatureKinds) {
		if (++shown > 20) {
			break;
		}
		std::cout << "CENSUS unreachable x" << count << ": " << kind << std::endl;
	}
	return census;
}
'''

LUA = '''int LuaScriptInterface::luaGameGetLiveObjects(lua_State* L)
{
	tfs::lua::pushNumber(L, leakprobe::items.load());
	tfs::lua::pushNumber(L, leakprobe::creatures.load());
	return 2;
}

int LuaScriptInterface::luaGameGetCensus(lua_State* L)
{
	const leakprobe::Census census = g_game.loadtestCensus();
	lua_createtable(L, 0, 9);
	setField(L, "heldCreatures", census.heldCreatures);
	setField(L, "liveItems", census.liveItems);
	setField(L, "reachableItems", census.reachableItems);
	setField(L, "pendingItems", census.pendingItems);
	setField(L, "unreachableItems", census.unreachableItems);
	setField(L, "liveCreatures", census.liveCreatures);
	setField(L, "pendingCreatures", census.pendingCreatures);
	setField(L, "unreachableCreatures", census.unreachableCreatures);
	setField(L, "danglingParents", census.danglingParents);
	return 1;
}

int LuaScriptInterface::luaGameGetNpcCount(lua_State* L)'''

# the probes
path = os.path.join(root, "src/thing.h")
with open(path) as source:
    text = source.read()
anchor = text.index("class Thing")
insert_at = text.index("\n", text.rfind("#include", 0, anchor)) + 1
with open(path, "w") as target:
    target.write(text[:insert_at] + PROBE + text[insert_at:])

edit("src/item.h", [("	std::unique_ptr<ItemAttributes> attributes;",
                     "	std::unique_ptr<ItemAttributes> attributes;\n	leakprobe::ItemProbe leakProbe_{this};")])
edit("src/creature.h", [("	uint32_t id = 0;", "	uint32_t id = 0;\n	leakprobe::CreatureProbe leakProbe_{this};")])

# access for the census
edit("src/map.h", [
    ("	bool isLeaf() const { return leaf; }",
     "	bool isLeaf() const { return leaf; }\n	const QTreeNode* loadtestChild(int index) const { return std::to_address(child[index]); }"),
    ("	QTreeNode root;", "	QTreeNode root;\n\npublic:\n	const QTreeNode& loadtestRoot() const { return root; }\n\nprivate:"),
])
edit("src/house.h", [("	Container transfer_container{ITEM_LOCKER};",
                      "	Container transfer_container{ITEM_LOCKER};\n\npublic:\n"
                      "	const Container* loadtestTransferContainer() const { return &transfer_container; }\n\nprivate:")])
for path, declaration in (("src/spawn.h", "class Spawn\n{"), ("src/spawn.h", "class Spawns\n{"),
                          ("src/connection.h", "class ConnectionManager\n{"),
                          ("src/connection.h", "class Connection : public std::enable_shared_from_this<Connection>\n{"),
                          ("src/protocolgame.h", "class ProtocolGame final : public Protocol\n{")):
    edit(path, [(declaration, declaration + "\n	friend class Game;\n")])
edit("src/game.h", [("	void ReleaseItem(Item* item);",
                     "	void ReleaseItem(Item* item);\n	leakprobe::Census loadtestCensus();")])
with open(os.path.join(root, "src/game.cpp"), "a") as target:
    target.write(CENSUS)

# Lua
edit("src/luascript.h", [("	static int luaGameGetPlayerCount(lua_State* L);",
                          "	static int luaGameGetPlayerCount(lua_State* L);\n"
                          "	static int luaGameGetLiveObjects(lua_State* L);\n"
                          "	static int luaGameGetCensus(lua_State* L);")])
edit("src/luascript.cpp", [
    ('	registerMethod(L, "Game", "getPlayerCount", LuaScriptInterface::luaGameGetPlayerCount);',
     '	registerMethod(L, "Game", "getPlayerCount", LuaScriptInterface::luaGameGetPlayerCount);\n'
     '	registerMethod(L, "Game", "getLiveObjects", LuaScriptInterface::luaGameGetLiveObjects);\n'
     '	registerMethod(L, "Game", "getCensus", LuaScriptInterface::luaGameGetCensus);'),
    ("int LuaScriptInterface::luaGameGetNpcCount(lua_State* L)", LUA),
])

# the sanitizer build has warnings that are not errors in a normal build
edit("CMakeLists.txt", [(" -Werror ", " ")])
print("instrumented " + root)
