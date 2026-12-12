-- The imbuements: their tiers, categories and each imbuement with its effect and materials ({item id, count}).
-- An imbuement's id is its place in Imbuements.list.
Imbuements = {}

Imbuements.tiers = {
	{name = "Basic", price = 5000, protectionPrice = 10000, successRate = 90, removeCost = 15000, duration = 72000},
	{name = "Intricate", price = 30000, protectionPrice = 30000, successRate = 70, removeCost = 15000, duration = 72000},
	{name = "Powerful", price = 200000, protectionPrice = 50000, successRate = 50, removeCost = 15000, duration = 72000},
}

Imbuements.categories = {
	[0] = "Elemental Damage",
	[1] = "Life Leech",
	[2] = "Mana Leech",
	[3] = "Critical Hit",
	[4] = "Elemental Protection (Death)",
	[5] = "Elemental Protection (Earth)",
	[6] = "Elemental Protection (Fire)",
	[7] = "Elemental Protection (Ice)",
	[8] = "Elemental Protection (Energy)",
	[9] = "Elemental Protection (Holy)",
	[10] = "Increase Speed",
	[11] = "Skillboost (Axe Fighting)",
	[12] = "Skillboost (Sword Fighting)",
	[13] = "Skillboost (Club Fighting)",
	[14] = "Skillboost (Shielding)",
	[15] = "Skillboost (Distance Fighting)",
	[16] = "Skillboost (Magic Level)",
	[17] = "Increase Capacity",
	[18] = "Skillboost (Fist Fighting)",
	[19] = "Paralysis Deflection",
}

Imbuements.list = {
	-- 1
	{name = "Scorch", tier = 1, category = 0, group = "Elemental Damage (Fire)", icon = 13, premium = false,
		description = "Converts 10% of the physical damage to fire damage.",
		effect = {type = "damage", combat = COMBAT_FIREDAMAGE, value = 10},
		items = {{10553, 25}}},
	-- 2
	{name = "Scorch", tier = 2, category = 0, group = "Elemental Damage (Fire)", icon = 13, premium = true,
		description = "Converts 25% of the physical damage to fire damage.",
		effect = {type = "damage", combat = COMBAT_FIREDAMAGE, value = 25},
		items = {{10553, 25}, {5920, 5}}},
	-- 3
	{name = "Scorch", tier = 3, category = 0, group = "Elemental Damage (Fire)", icon = 13, premium = true,
		description = "Converts 50% of the physical damage to fire damage.",
		effect = {type = "damage", combat = COMBAT_FIREDAMAGE, value = 50},
		items = {{10553, 25}, {5920, 5}, {5954, 5}}},
	-- 4
	{name = "Venom", tier = 1, category = 0, group = "Elemental Damage (Earth)", icon = 7, premium = false,
		description = "Converts 10% of the physical damage to earth damage.",
		effect = {type = "damage", combat = COMBAT_EARTHDAMAGE, value = 10},
		items = {{10603, 25}}},
	-- 5
	{name = "Venom", tier = 2, category = 0, group = "Elemental Damage (Earth)", icon = 7, premium = true,
		description = "Converts 25% of the physical damage to earth damage.",
		effect = {type = "damage", combat = COMBAT_EARTHDAMAGE, value = 25},
		items = {{10603, 25}, {10557, 20}}},
	-- 6
	{name = "Venom", tier = 3, category = 0, group = "Elemental Damage (Earth)", icon = 7, premium = true,
		description = "Converts 50% of the physical damage to earth damage.",
		effect = {type = "damage", combat = COMBAT_EARTHDAMAGE, value = 50},
		items = {{10603, 25}, {10557, 20}, {23565, 2}}},
	-- 7
	{name = "Frost", tier = 1, category = 0, group = "Elemental Damage (Ice)", icon = 19, premium = false,
		description = "Converts 10% of the physical damage to ice damage.",
		effect = {type = "damage", combat = COMBAT_ICEDAMAGE, value = 10},
		items = {{10578, 25}}},
	-- 8
	{name = "Frost", tier = 2, category = 0, group = "Elemental Damage (Ice)", icon = 19, premium = true,
		description = "Converts 25% of the physical damage to ice damage.",
		effect = {type = "damage", combat = COMBAT_ICEDAMAGE, value = 25},
		items = {{10578, 25}, {24170, 10}}},
	-- 9
	{name = "Frost", tier = 3, category = 0, group = "Elemental Damage (Ice)", icon = 19, premium = true,
		description = "Converts 50% of the physical damage to ice damage.",
		effect = {type = "damage", combat = COMBAT_ICEDAMAGE, value = 50},
		items = {{10578, 25}, {24170, 10}, {10567, 5}}},
	-- 10
	{name = "Electrify", tier = 1, category = 0, group = "Elemental Damage (Energy)", icon = 10, premium = false,
		description = "Converts 10% of the physical damage to energy damage.",
		effect = {type = "damage", combat = COMBAT_ENERGYDAMAGE, value = 10},
		items = {{21310, 25}}},
	-- 11
	{name = "Electrify", tier = 2, category = 0, group = "Elemental Damage (Energy)", icon = 10, premium = true,
		description = "Converts 25% of the physical damage to energy damage.",
		effect = {type = "damage", combat = COMBAT_ENERGYDAMAGE, value = 25},
		items = {{21310, 25}, {24631, 5}}},
	-- 12
	{name = "Electrify", tier = 3, category = 0, group = "Elemental Damage (Energy)", icon = 10, premium = true,
		description = "Converts 50% of the physical damage to energy damage.",
		effect = {type = "damage", combat = COMBAT_ENERGYDAMAGE, value = 50},
		items = {{21310, 25}, {24631, 5}, {26164, 1}}},
	-- 13
	{name = "Reap", tier = 1, category = 0, group = "Elemental Damage (Death)", icon = 4, premium = false,
		description = "Converts 10% of the physical damage to death damage.",
		effect = {type = "damage", combat = COMBAT_DEATHDAMAGE, value = 10},
		items = {{12440, 25}}},
	-- 14
	{name = "Reap", tier = 2, category = 0, group = "Elemental Damage (Death)", icon = 4, premium = true,
		description = "Converts 25% of the physical damage to death damage.",
		effect = {type = "damage", combat = COMBAT_DEATHDAMAGE, value = 25},
		items = {{12440, 25}, {10564, 20}}},
	-- 15
	{name = "Reap", tier = 3, category = 0, group = "Elemental Damage (Death)", icon = 4, premium = true,
		description = "Converts 50% of the physical damage to death damage.",
		effect = {type = "damage", combat = COMBAT_DEATHDAMAGE, value = 50},
		items = {{12440, 25}, {10564, 20}, {11337, 5}}},
	-- 16
	{name = "Vampirism", tier = 1, category = 1, group = "Life Leech", icon = 46, premium = false,
		description = "Converts 5% of damage to HP with a chance of 100%.",
		effect = {type = "lifeleech", chance = 100, amount = 500},
		items = {{10602, 25}}},
	-- 17
	{name = "Vampirism", tier = 2, category = 1, group = "Life Leech", icon = 46, premium = true,
		description = "Converts 10% of damage to HP with a chance of 100%.",
		effect = {type = "lifeleech", chance = 100, amount = 1000},
		items = {{10602, 25}, {10550, 15}}},
	-- 18
	{name = "Vampirism", tier = 3, category = 1, group = "Life Leech", icon = 46, premium = true,
		description = "Converts 25% of damage to HP with a chance of 100%.",
		effect = {type = "lifeleech", chance = 100, amount = 2500},
		items = {{10602, 25}, {10550, 15}, {10580, 5}}},
	-- 19
	{name = "Void", tier = 1, category = 2, group = "Mana Leech", icon = 49, premium = false,
		description = "Converts 3% of damage to MP with a chance of 100%.",
		effect = {type = "manaleech", chance = 100, amount = 300},
		items = {{12448, 25}}},
	-- 20
	{name = "Void", tier = 2, category = 2, group = "Mana Leech", icon = 49, premium = true,
		description = "Converts 5% of damage to MP with a chance of 100%.",
		effect = {type = "manaleech", chance = 100, amount = 500},
		items = {{12448, 25}, {22534, 25}}},
	-- 21
	{name = "Void", tier = 3, category = 2, group = "Mana Leech", icon = 49, premium = true,
		description = "Converts 8% of damage to MP with a chance of 100%.",
		effect = {type = "manaleech", chance = 100, amount = 800},
		items = {{12448, 25}, {22534, 25}, {25386, 5}}},
	-- 22
	{name = "Strike", tier = 1, category = 3, group = "Critical Hit", icon = 1, premium = false,
		description = "Raises crit hit damage by 15% and crit hit chance by 10%.",
		effect = {type = "critical", chance = 10, amount = 15},
		items = {{12400, 20}}},
	-- 23
	{name = "Strike", tier = 2, category = 3, group = "Critical Hit", icon = 1, premium = true,
		description = "Raises crit hit damage by 25% and crit hit chance by 10%.",
		effect = {type = "critical", chance = 10, amount = 25},
		items = {{12400, 20}, {11228, 25}}},
	-- 24
	{name = "Strike", tier = 3, category = 3, group = "Critical Hit", icon = 1, premium = true,
		description = "Raises crit hit damage by 50% and crit hit chance by 10%.",
		effect = {type = "critical", chance = 10, amount = 50},
		items = {{12400, 20}, {11228, 25}, {25384, 5}}},
	-- 25
	{name = "Lich Shroud", tier = 1, category = 4, group = "Elemental Protection (Death)", icon = 25, premium = false,
		description = "Reduces death damage by 2%.",
		effect = {type = "reduction", combat = COMBAT_DEATHDAMAGE, value = 2},
		items = {{12422, 25}}},
	-- 26
	{name = "Lich Shroud", tier = 2, category = 4, group = "Elemental Protection (Death)", icon = 25, premium = true,
		description = "Reduces death damage by 5%.",
		effect = {type = "reduction", combat = COMBAT_DEATHDAMAGE, value = 5},
		items = {{12422, 25}, {24663, 20}}},
	-- 27
	{name = "Lich Shroud", tier = 3, category = 4, group = "Elemental Protection (Death)", icon = 25, premium = true,
		description = "Reduces death damage by 10%.",
		effect = {type = "reduction", combat = COMBAT_DEATHDAMAGE, value = 10},
		items = {{12422, 25}, {24663, 20}, {10577, 5}}},
	-- 28
	{name = "Snake Skin", tier = 1, category = 5, group = "Elemental Protection (Earth)", icon = 28, premium = false,
		description = "Reduces earth damage by 3%.",
		effect = {type = "reduction", combat = COMBAT_EARTHDAMAGE, value = 3},
		items = {{20103, 25}}},
	-- 29
	{name = "Snake Skin", tier = 2, category = 5, group = "Elemental Protection (Earth)", icon = 28, premium = true,
		description = "Reduces earth damage by 8%.",
		effect = {type = "reduction", combat = COMBAT_EARTHDAMAGE, value = 8},
		items = {{20103, 25}, {10611, 20}}},
	-- 30
	{name = "Snake Skin", tier = 3, category = 5, group = "Elemental Protection (Earth)", icon = 28, premium = true,
		description = "Reduces earth damage by 15%.",
		effect = {type = "reduction", combat = COMBAT_EARTHDAMAGE, value = 15},
		items = {{20103, 25}, {10611, 20}, {12658, 10}}},
	-- 31
	{name = "Dragon Hide", tier = 1, category = 6, group = "Elemental Protection (Fire)", icon = 34, premium = false,
		description = "Reduces fire damage by 3%.",
		effect = {type = "reduction", combat = COMBAT_FIREDAMAGE, value = 3},
		items = {{5877, 20}}},
	-- 32
	{name = "Dragon Hide", tier = 2, category = 6, group = "Elemental Protection (Fire)", icon = 34, premium = true,
		description = "Reduces fire damage by 8%.",
		effect = {type = "reduction", combat = COMBAT_FIREDAMAGE, value = 8},
		items = {{5877, 20}, {18425, 10}}},
	-- 33
	{name = "Dragon Hide", tier = 3, category = 6, group = "Elemental Protection (Fire)", icon = 34, premium = true,
		description = "Reduces fire damage by 15%.",
		effect = {type = "reduction", combat = COMBAT_FIREDAMAGE, value = 15},
		items = {{5877, 20}, {18425, 10}, {12614, 5}}},
	-- 34
	{name = "Quara Scale", tier = 1, category = 7, group = "Elemental Protection (Ice)", icon = 40, premium = false,
		description = "Reduces ice damage by 3%.",
		effect = {type = "reduction", combat = COMBAT_ICEDAMAGE, value = 3},
		items = {{11212, 25}}},
	-- 35
	{name = "Quara Scale", tier = 2, category = 7, group = "Elemental Protection (Ice)", icon = 40, premium = true,
		description = "Reduces ice damage by 8%.",
		effect = {type = "reduction", combat = COMBAT_ICEDAMAGE, value = 8},
		items = {{11212, 25}, {11224, 15}}},
	-- 36
	{name = "Quara Scale", tier = 3, category = 7, group = "Elemental Protection (Ice)", icon = 40, premium = true,
		description = "Reduces ice damage by 15%.",
		effect = {type = "reduction", combat = COMBAT_ICEDAMAGE, value = 15},
		items = {{11212, 25}, {11224, 15}, {15425, 10}}},
	-- 37
	{name = "Cloud Fabric", tier = 1, category = 8, group = "Elemental Protection (Energy)", icon = 31, premium = false,
		description = "Reduces energy damage by 3%.",
		effect = {type = "reduction", combat = COMBAT_ENERGYDAMAGE, value = 3},
		items = {{10561, 20}}},
	-- 38
	{name = "Cloud Fabric", tier = 2, category = 8, group = "Elemental Protection (Energy)", icon = 31, premium = true,
		description = "Reduces energy damage by 8%.",
		effect = {type = "reduction", combat = COMBAT_ENERGYDAMAGE, value = 8},
		items = {{10561, 20}, {15482, 15}}},
	-- 39
	{name = "Cloud Fabric", tier = 3, category = 8, group = "Elemental Protection (Energy)", icon = 31, premium = true,
		description = "Reduces energy damage by 15%.",
		effect = {type = "reduction", combat = COMBAT_ENERGYDAMAGE, value = 15},
		items = {{10561, 20}, {15482, 15}, {10582, 10}}},
	-- 40
	{name = "Demon Presence", tier = 1, category = 9, group = "Elemental Protection (Holy)", icon = 37, premium = false,
		description = "Reduces holy damage by 3%.",
		effect = {type = "reduction", combat = COMBAT_HOLYDAMAGE, value = 3},
		items = {{10556, 25}}},
	-- 41
	{name = "Demon Presence", tier = 2, category = 9, group = "Elemental Protection (Holy)", icon = 37, premium = true,
		description = "Reduces holy damage by 8%.",
		effect = {type = "reduction", combat = COMBAT_HOLYDAMAGE, value = 8},
		items = {{10556, 25}, {10555, 25}}},
	-- 42
	{name = "Demon Presence", tier = 3, category = 9, group = "Elemental Protection (Holy)", icon = 37, premium = true,
		description = "Reduces holy damage by 15%.",
		effect = {type = "reduction", combat = COMBAT_HOLYDAMAGE, value = 15},
		items = {{10556, 25}, {10555, 25}, {11221, 20}}},
	-- 43
	{name = "Swiftness", tier = 1, category = 10, group = "Increase Speed", icon = 73, premium = false,
		description = "Raises walking speed by 10.",
		effect = {type = "speed", value = 10},
		items = {{19738, 15}}},
	-- 44
	{name = "Swiftness", tier = 2, category = 10, group = "Increase Speed", icon = 73, premium = true,
		description = "Raises walking speed by 15.",
		effect = {type = "speed", value = 15},
		items = {{19738, 15}, {11219, 25}}},
	-- 45
	{name = "Swiftness", tier = 3, category = 10, group = "Increase Speed", icon = 73, premium = true,
		description = "Raises walking speed by 30.",
		effect = {type = "speed", value = 30},
		items = {{19738, 15}, {11219, 25}, {15484, 20}}},
	-- 46
	{name = "Vibrancy", tier = 1, category = 19, group = "Paralysis Deflection", icon = 79, premium = false,
		description = "Removes paralysis with a chance of 15% and always deflects PvP paralysis upon additional paralyse attacks.",
		effect = {type = "paralysis", chance = 15},
		items = {{24709, 20}}},
	-- 47
	{name = "Vibrancy", tier = 2, category = 19, group = "Paralysis Deflection", icon = 79, premium = true,
		description = "Removes paralysis with a chance of 25% and always deflects PvP paralysis upon additional paralyse attacks.",
		effect = {type = "paralysis", chance = 25},
		items = {{24709, 20}, {26163, 15}}},
	-- 48
	{name = "Vibrancy", tier = 3, category = 19, group = "Paralysis Deflection", icon = 79, premium = true,
		description = "Removes paralysis with a chance of 50% and always deflects PvP paralysis upon additional paralyse attacks.",
		effect = {type = "paralysis", chance = 50},
		items = {{24709, 20}, {26163, 15}, {31223, 5}}},
	-- 49
	{name = "Chop", tier = 1, category = 11, group = "Skillboost (Axe Fighting)", icon = 52, premium = false,
		description = "Raises axe fighting skill by 1.",
		effect = {type = "skill", skill = SKILL_AXE, value = 1},
		items = {{11113, 20}}},
	-- 50
	{name = "Chop", tier = 2, category = 11, group = "Skillboost (Axe Fighting)", icon = 52, premium = true,
		description = "Raises axe fighting skill by 2.",
		effect = {type = "skill", skill = SKILL_AXE, value = 2},
		items = {{11113, 20}, {12403, 25}}},
	-- 51
	{name = "Chop", tier = 3, category = 11, group = "Skillboost (Axe Fighting)", icon = 52, premium = true,
		description = "Raises axe fighting skill by 4.",
		effect = {type = "skill", skill = SKILL_AXE, value = 4},
		items = {{11113, 20}, {12403, 25}, {23571, 20}}},
	-- 52
	{name = "Slash", tier = 1, category = 12, group = "Skillboost (Sword Fighting)", icon = 70, premium = false,
		description = "Raises sword fighting skill by 1.",
		effect = {type = "skill", skill = SKILL_SWORD, value = 1},
		items = {{10608, 25}}},
	-- 53
	{name = "Slash", tier = 2, category = 12, group = "Skillboost (Sword Fighting)", icon = 70, premium = true,
		description = "Raises sword fighting skill by 2.",
		effect = {type = "skill", skill = SKILL_SWORD, value = 2},
		items = {{10608, 25}, {23573, 25}}},
	-- 54
	{name = "Slash", tier = 3, category = 12, group = "Skillboost (Sword Fighting)", icon = 70, premium = true,
		description = "Raises sword fighting skill by 4.",
		effect = {type = "skill", skill = SKILL_SWORD, value = 4},
		items = {{10608, 25}, {23573, 25}, {10571, 5}}},
	-- 55
	{name = "Bash", tier = 1, category = 13, group = "Skillboost (Club Fighting)", icon = 55, premium = false,
		description = "Raises club fighting skill by 1.",
		effect = {type = "skill", skill = SKILL_CLUB, value = 1},
		items = {{10574, 20}}},
	-- 56
	{name = "Bash", tier = 2, category = 13, group = "Skillboost (Club Fighting)", icon = 55, premium = true,
		description = "Raises club fighting skill by 2.",
		effect = {type = "skill", skill = SKILL_CLUB, value = 2},
		items = {{10574, 20}, {24845, 15}}},
	-- 57
	{name = "Bash", tier = 3, category = 13, group = "Skillboost (Club Fighting)", icon = 55, premium = true,
		description = "Raises club fighting skill by 4.",
		effect = {type = "skill", skill = SKILL_CLUB, value = 4},
		items = {{10574, 20}, {24845, 15}, {11322, 10}}},
	-- 58
	{name = "Precision", tier = 1, category = 15, group = "Skillboost (Distance Fighting)", icon = 58, premium = false,
		description = "Raises distance fighting skill by 1.",
		effect = {type = "skill", skill = SKILL_DISTANCE, value = 1},
		items = {{12420, 25}}},
	-- 59
	{name = "Precision", tier = 2, category = 15, group = "Skillboost (Distance Fighting)", icon = 58, premium = true,
		description = "Raises distance fighting skill by 2.",
		effect = {type = "skill", skill = SKILL_DISTANCE, value = 2},
		items = {{12420, 25}, {21311, 20}}},
	-- 60
	{name = "Precision", tier = 3, category = 15, group = "Skillboost (Distance Fighting)", icon = 58, premium = true,
		description = "Raises distance fighting skill by 4.",
		effect = {type = "skill", skill = SKILL_DISTANCE, value = 4},
		items = {{12420, 25}, {21311, 20}, {11215, 10}}},
	-- 61
	{name = "Blockade", tier = 1, category = 14, group = "Skillboost (Shielding)", icon = 67, premium = false,
		description = "Raises shielding skill by 1.",
		effect = {type = "skill", skill = SKILL_SHIELD, value = 1},
		items = {{10558, 20}}},
	-- 62
	{name = "Blockade", tier = 2, category = 14, group = "Skillboost (Shielding)", icon = 67, premium = true,
		description = "Raises shielding skill by 2.",
		effect = {type = "skill", skill = SKILL_SHIELD, value = 2},
		items = {{10558, 20}, {12659, 25}}},
	-- 63
	{name = "Blockade", tier = 3, category = 14, group = "Skillboost (Shielding)", icon = 67, premium = true,
		description = "Raises shielding skill by 4.",
		effect = {type = "skill", skill = SKILL_SHIELD, value = 4},
		items = {{10558, 20}, {12659, 25}, {22533, 25}}},
	-- 64
	{name = "Epiphany", tier = 1, category = 16, group = "Skillboost (Magic Level)", icon = 64, premium = false,
		description = "Raises magic level by 1.",
		effect = {type = "skill", skill = SKILL_MAGLEVEL, value = 1},
		items = {{10552, 25}}},
	-- 65
	{name = "Epiphany", tier = 2, category = 16, group = "Skillboost (Magic Level)", icon = 64, premium = true,
		description = "Raises magic level by 2.",
		effect = {type = "skill", skill = SKILL_MAGLEVEL, value = 2},
		items = {{10552, 25}, {12408, 15}}},
	-- 66
	{name = "Epiphany", tier = 3, category = 16, group = "Skillboost (Magic Level)", icon = 64, premium = true,
		description = "Raises magic level by 4.",
		effect = {type = "skill", skill = SKILL_MAGLEVEL, value = 4},
		items = {{10552, 25}, {12408, 15}, {11226, 15}}},
	-- 67
	{name = "Punch", tier = 1, category = 18, group = "Skillboost (Fist Fighting)", icon = 61, premium = false,
		description = "Raises fist fighting skill by 1.",
		effect = {type = "skill", skill = SKILL_FIST, value = 1},
		items = {{10607, 20}}},
	-- 68
	{name = "Punch", tier = 2, category = 18, group = "Skillboost (Fist Fighting)", icon = 61, premium = true,
		description = "Raises fist fighting skill by 2.",
		effect = {type = "skill", skill = SKILL_FIST, value = 2},
		items = {{11198, 25}, {12445, 20}}},
	-- 69
	{name = "Punch", tier = 3, category = 18, group = "Skillboost (Fist Fighting)", icon = 61, premium = true,
		description = "Raises fist fighting skill by 4.",
		effect = {type = "skill", skill = SKILL_FIST, value = 4},
		items = {{11198, 25}, {12445, 20}}},
	-- 70
	{name = "Featherweight", tier = 1, category = 17, group = "Increase Capacity", icon = 76, premium = false,
		description = "Raises capacity by 3.",
		effect = {type = "capacity", value = 3},
		items = {{28350, 20}}},
	-- 71
	{name = "Featherweight", tier = 2, category = 17, group = "Increase Capacity", icon = 76, premium = true,
		description = "Raises capacity by 8.",
		effect = {type = "capacity", value = 8},
		items = {{28350, 20}, {28358, 10}}},
	-- 72
	{name = "Featherweight", tier = 3, category = 17, group = "Increase Capacity", icon = 76, premium = true,
		description = "Raises capacity by 15.",
		effect = {type = "capacity", value = 15},
		items = {{28350, 20}, {28358, 10}, {22539, 5}}},
}
