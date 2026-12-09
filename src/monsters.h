// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_MONSTERS_H
#define FS_MONSTERS_H

#include "const.h"
#include "enums.h"
#include "map.h"

class Condition;
class LuaScriptInterface;

const uint32_t MAX_LOOTCHANCE = 100000;

inline constexpr int32_t BESTIARY_MAX_DIFFICULTY = 5;
inline constexpr int32_t BESTIARY_MAX_OCCURRENCE = 4;

struct LootBlock
{
	uint16_t id;
	uint32_t countmax;
	uint32_t chance;

	// optional
	int32_t subType;
	int32_t actionId;
	std::string text;

	std::vector<LootBlock> childLoot;
	LootBlock()
	{
		id = 0;
		countmax = 1;
		chance = 0;

		subType = -1;
		actionId = -1;
	}
};

class Loot
{
public:
	Loot() = default;

	// non-copyable
	Loot(const Loot&) = delete;
	Loot& operator=(const Loot&) = delete;

	LootBlock lootBlock;
};

struct summonBlock_t
{
	std::string name;
	uint32_t chance;
	uint32_t speed;
	uint32_t max;
	MagicEffectClasses effect = CONST_ME_TELEPORT;
	MagicEffectClasses masterEffect = CONST_ME_NONE;
	bool force = false;
};

class BaseSpell;
struct spellBlock_t
{
	spellBlock_t() = default;
	~spellBlock_t();
	spellBlock_t(const spellBlock_t& other) = delete;
	spellBlock_t& operator=(const spellBlock_t& other) = delete;
	spellBlock_t(spellBlock_t&& other) :
	    spell(other.spell),
	    spellName(std::move(other.spellName)),
	    chance(other.chance),
	    speed(other.speed),
	    range(other.range),
	    minCombatValue(other.minCombatValue),
	    maxCombatValue(other.maxCombatValue),
	    combatSpell(other.combatSpell),
	    isMelee(other.isMelee)
	{
		other.spell = nullptr;
	}

	BaseSpell* spell = nullptr;
	std::string spellName; // set if the spell belongs to g_spells
	uint32_t chance = 100;
	uint32_t speed = 2000;
	uint32_t range = 0;
	int32_t minCombatValue = 0;
	int32_t maxCombatValue = 0;
	bool combatSpell = false;
	bool isMelee = false;
};

struct voiceBlock_t
{
	std::string text;
	bool yellText;
};

struct BestiaryInfo
{
	std::string className = "";
	uint32_t raceId = 0;
	uint32_t prowess = 0;
	uint32_t expertise = 0;
	uint32_t mastery = 0;
	uint32_t charmPoints = 0;
	uint32_t difficulty = 0;
	uint32_t occurrence = 0;
	std::string locations = "";
};

class MonsterType
{
	struct MonsterInfo
	{
		LuaScriptInterface* scriptInterface;

		std::map<CombatType_t, int32_t> elementMap;

		std::vector<voiceBlock_t> voiceVector;

		std::vector<LootBlock> lootItems;
		std::vector<std::string> scripts;
		std::vector<spellBlock_t> attackSpells;
		std::vector<spellBlock_t> defenseSpells;
		std::vector<summonBlock_t> summons;

		Skulls_t skull = SKULL_NONE;
		Outfit_t outfit = {};
		RaceType_t race = RACE_BLOOD;

		LightInfo light = {};
		uint16_t lookcorpse = 0;

		uint64_t experience = 0;

		uint32_t manaCost = 0;
		uint32_t yellChance = 0;
		uint32_t yellSpeedTicks = 0;
		uint32_t staticAttackChance = 95;
		uint32_t maxSummons = 0;
		uint32_t changeTargetSpeed = 0;
		uint32_t conditionImmunities = 0;
		uint32_t damageImmunities = 0;
		uint32_t baseSpeed = 200;

		int32_t creatureAppearEvent = -1;
		int32_t creatureDisappearEvent = -1;
		int32_t creatureMoveEvent = -1;
		int32_t creatureSayEvent = -1;
		int32_t thinkEvent = -1;
		int32_t targetDistance = 1;
		int32_t runAwayHealth = 0;
		int32_t health = 100;
		int32_t healthMax = 100;
		int32_t changeTargetChance = 0;
		int32_t defense = 0;
		int32_t armor = 0;

		bool canPushItems = false;
		bool canPushCreatures = false;
		bool pushable = true;
		bool isAttackable = true;
		bool isBoss = false;
		bool isChallengeable = true;
		bool isConvinceable = false;
		bool isHostile = true;
		bool isIgnoringSpawnBlock = false;
		bool isIllusionable = false;
		bool isSummonable = false;
		bool hiddenHealth = false;
		bool canWalkOnEnergy = true;
		bool canWalkOnFire = true;
		bool canWalkOnPoison = true;

		MonstersEvent_t eventType = MONSTERS_EVENT_NONE;
	};

public:
	MonsterType() = default;

	// non-copyable
	MonsterType(const MonsterType&) = delete;
	MonsterType& operator=(const MonsterType&) = delete;

	bool loadCallback(LuaScriptInterface* scriptInterface);

	std::string name;
	std::string nameDescription;

	MonsterInfo info;
	BestiaryInfo bestiaryInfo;

	void loadLoot(MonsterType* monsterType, LootBlock lootBlock);
};

class MonsterSpell
{
public:
	MonsterSpell() = default;

	MonsterSpell(const MonsterSpell&) = delete;
	MonsterSpell& operator=(const MonsterSpell&) = delete;

	std::string name = "";
	std::string scriptName = "";

	uint8_t chance = 100;
	uint8_t range = std::max<uint8_t>(Map::maxClientViewportX + 1, Map::maxClientViewportY + 1);
	uint8_t drunkenness = 0;

	uint16_t interval = 2000;

	int32_t minCombatValue = 0;
	int32_t maxCombatValue = 0;
	int32_t attack = 0;
	int32_t skill = 0;
	int32_t length = 0;
	int32_t spread = 0;
	int32_t radius = 0;
	int32_t ring = 0;
	int32_t conditionMinDamage = 0;
	int32_t conditionMaxDamage = 0;
	int32_t conditionStartDamage = 0;
	int32_t tickInterval = 0;
	int32_t minSpeedChange = 0;
	int32_t maxSpeedChange = 0;
	int32_t duration = 0;

	bool isScripted = false;
	bool needTarget = false;
	bool needDirection = false;
	bool combatSpell = false;
	bool isMelee = false;

	Outfit_t outfit = {};
	ShootType_t shoot = CONST_ANI_NONE;
	MagicEffectClasses effect = CONST_ME_NONE;
	ConditionType_t conditionType = CONDITION_NONE;
	CombatType_t combatType = COMBAT_UNDEFINEDDAMAGE;
};

class Monsters
{
public:
	Monsters() = default;
	// non-copyable
	Monsters(const Monsters&) = delete;
	Monsters& operator=(const Monsters&) = delete;

	bool loadFromXml(bool reloading = false);
	bool isLoaded() const { return loaded; }
	bool reload();
	// looks up the spells that belong to g_spells again, they are other objects after a reload
	void updateSpells();

	MonsterType* getMonsterType(const std::string& name, bool loadFromFile = true);
	bool deserializeSpell(MonsterSpell* spell, spellBlock_t& sb, const std::string& description = "");

	MonsterType* getMonsterType(uint32_t raceId);
	bool addBestiaryMonsterType(const MonsterType* monsterType);
	bool isValidBestiaryInfo(const BestiaryInfo& bestiaryInfo) const;

	std::unique_ptr<LuaScriptInterface> scriptInterface;
	std::map<std::string, MonsterType> monsters;
	std::map<std::string, std::set<std::string>> bestiary;

private:
	std::unique_ptr<Condition> getDamageCondition(ConditionType_t conditionType, int32_t maxDamage, int32_t minDamage,
	                                              int32_t startDamage, uint32_t tickInterval);
	bool deserializeSpell(const pugi::xml_node& node, spellBlock_t& sb, const std::string& description = "");

	MonsterType* loadMonster(const std::string& file, const std::string& monsterName, bool reloading = false);

	void loadLootContainer(const pugi::xml_node& node, LootBlock&);
	bool loadLootItem(const pugi::xml_node& node, LootBlock&);

	std::map<std::string, std::string> unloadedMonsters;
	std::unordered_map<uint32_t, std::string> bestiaryMonsters;

	bool loaded = false;
};

#endif // FS_MONSTERS_H
