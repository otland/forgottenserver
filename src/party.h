// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_PARTY_H
#define FS_PARTY_H

#include "const.h"
#include "scripthandle.h"

class Creature;
class Player;

using PlayerVector = std::vector<Player*>;

inline constexpr int32_t EXPERIENCE_SHARE_RANGE = 30;
inline constexpr int32_t EXPERIENCE_SHARE_FLOORS = 1;
// milliseconds between updates of the party hunt analyser
inline constexpr int32_t PARTY_ANALYZER_INTERVAL = 1500;

// what a member of a party gained and spent since the party hunt analyser started
struct PartyAnalyzerMember
{
	std::map<uint16_t, uint64_t> loot; // item id => count
	std::map<uint16_t, uint64_t> supplies;
	uint64_t damage = 0;
	uint64_t healing = 0;
};

enum PartyAnalyzerPriceType_t : uint8_t
{
	PARTYANALYZER_PRICE_MARKET = 0,
	PARTYANALYZER_PRICE_LEADER = 1,
};

enum PartyAnalyzerAction_t : uint8_t
{
	PARTYANALYZER_ACTION_RESET = 0,
	PARTYANALYZER_ACTION_PRICETYPE = 1,
	PARTYANALYZER_ACTION_PRICEVALUE = 3,
};

enum SharedExpStatus_t : uint8_t
{
	SHAREDEXP_OK,
	SHAREDEXP_TOOFARAWAY,
	SHAREDEXP_LEVELDIFFTOOLARGE,
	SHAREDEXP_MEMBERINACTIVE,
	SHAREDEXP_EMPTYPARTY
};

// Owned by the leader and the members. Scripts can disband a party from any of its events; whoever still works with it
// then finds a party without leader and members.
class Party : public std::enable_shared_from_this<Party>
{
public:
	explicit Party(Player* leader) : leader(leader) {}

	// creates a party and makes the player its leader
	static Party* create(Player* leader);

	// non-copyable
	Party(const Party&) = delete;
	Party& operator=(const Party&) = delete;

	Player* getLeader() const { return leader; }
	PlayerVector& getMembers() { return memberList; }
	const PlayerVector& getMembers() const { return memberList; }
	const PlayerVector& getInvitees() const { return inviteList; }
	size_t getMemberCount() const { return memberList.size(); }
	size_t getInvitationCount() const { return inviteList.size(); }

	void disband(bool force = false);
	bool invitePlayer(Player& player);
	bool joinParty(Player& player);
	void revokeInvitation(Player& player);
	bool passPartyLeadership(Player* player, bool forceRemove = false);
	bool leaveParty(Player* player, bool forceRemove = false);

	bool removeInvite(Player& player, bool removeFromPlayer = true);

	bool isPlayerInvited(const Player* player) const;
	void updateAllPartyIcons();
	void broadcastPartyMessage(MessageClasses msgClass, const std::string& msg, bool sendToInvitations = false);
	bool empty() const { return memberList.empty() && inviteList.empty(); }
	bool canOpenCorpse(uint32_t ownerId) const;

	void shareExperience(uint64_t experience, Creature* source = nullptr);
	bool setSharedExperience(Player* player, bool sharedExpActive);
	bool isSharedExperienceActive() const { return sharedExpActive; }
	bool isSharedExperienceEnabled() const { return sharedExpEnabled; }
	bool canUseSharedExperience(const Player* player) const;
	SharedExpStatus_t getMemberSharedExperienceStatus(const Player* player) const;
	void updateSharedExperience();

	void updatePlayerTicks(Player* player, uint32_t points);
	void clearPlayerPoints(Player* player);

	// party hunt analyser
	void addAnalyzerLoot(const Player* player, uint16_t itemId, uint32_t count);
	void addAnalyzerSupply(const Player* player, uint16_t itemId);
	void addAnalyzerDamage(const Player* player, uint64_t damage);
	void addAnalyzerHealing(const Player* player, uint64_t healing);
	void resetAnalyzer();
	void switchAnalyzerPriceType();
	// the leader's own prices for the items, by client id
	void setAnalyzerPrices(const std::map<uint16_t, uint64_t>& prices);
	// the value of an item: coins by their worth, others by the leader's or the market's price
	uint64_t getAnalyzerPrice(uint16_t itemId) const;
	uint64_t getAnalyzerValue(const std::map<uint16_t, uint64_t>& items) const;
	const PartyAnalyzerMember& getAnalyzerMember(const Player* player) const;
	time_t getAnalyzerStart() const { return analyzerStart; }
	PartyAnalyzerPriceType_t getAnalyzerPriceType() const { return analyzerPriceType; }
	// sends the analyser to the leader and the members: now, or once PARTY_ANALYZER_INTERVAL has passed since the last
	void updateAnalyzer();

	tfs::lua::ScriptReference getScriptReference() const { return scriptHandle.getReference(); }

private:
	PartyAnalyzerMember* getAnalyzerData(const Player* player);
	void sendAnalyzer();

	std::map<uint32_t, PartyAnalyzerMember> analyzerMembers; // by player guid
	std::map<uint16_t, uint64_t> analyzerPrices;             // by client id
	time_t analyzerStart = time(nullptr);
	PartyAnalyzerPriceType_t analyzerPriceType = PARTYANALYZER_PRICE_MARKET;
	bool analyzerPending = false;
	int64_t lastAnalyzerSend = 0;

	SharedExpStatus_t getSharedExperienceStatus();

	std::map<uint32_t, int64_t> ticksMap;

	PlayerVector memberList;
	PlayerVector inviteList;

	Player* leader;

	bool sharedExpActive = false;
	bool sharedExpEnabled = false;

	tfs::lua::ScriptHandle scriptHandle;
};

#endif // FS_PARTY_H
