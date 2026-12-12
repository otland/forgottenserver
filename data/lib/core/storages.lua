--[[
Reserved player storage ranges:
- 300000 to 301000+ reserved for achievements
- 20000 to 21000+ reserved for achievement progress
- 10000000 to 20000000 reserved for outfits and mounts on source
]]--

AccountStorageKeys = {
}

GlobalStorageKeys = {
	cobraBastionFlask = 30000,
}

PlayerStorageKeys = {
	-- Misc:
	annihilatorReward = 30015,
	goldenOutfit = 30016,
	quickLootFallback = 30017,
	promotion = 30018,
	delayLargeSeaShell = 30019,
	firstRod = 30020,
	delayWallMirror = 30021,
	exivaRestrictions = 30022,
	madSheepSummon = 30023,
	crateUsable = 30024,
	preyThirdSlot = 30025,
	afflictedOutfit = 30026,
	afflictedPlagueMask = 30027,
	afflictedPlagueBell = 30028,
	xpBoostTime = 30029,
	xpBoostPurchases = 30030,
	nailCaseUseCount = 30031,
	swampDigging = 30032,
	insectoidCell = 30033,
	preyWildcards = 30034,
	mutatedPumpkin = 30035,
	dailyRewardStreak = 30036, -- days in a row with a daily reward
	dailyRewardDay = 30037, -- the next reward of the week, from 0
	dailyRewardLastClaim = 30038, -- the day (DailyReward.getDay) of the last claim
	dailyRewardJokers = 30039,
	dailyRewardJokerMonth = 30040, -- the month of the last free joker
	dailyRewardInstantAccess = 30041, -- instant reward accesses, to claim without a shrine

	-- Achievements:
	achievementsTotal = 19999,
	achievementsCounter = 20000,
	achievementsBase = 300000,

	-- Bestiary:
	bestiaryKillsBase = 400000,
	-- the race ids of the creatures in the bestiary tracker, one in each key from bestiaryTrackerBase + 1
	bestiaryTrackerBase = 500000,

	-- Prey: the slots, 20 keys from preyBase + slot * 20 (data/scripts/lib/prey.lua)
	preyBase = 600000,
}
