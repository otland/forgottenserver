// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "party.h"

#include "chat.h"
#include "configmanager.h"
#include "events.h"
#include "game.h"
#include "iomarket.h"
#include "scheduler.h"

extern Chat* g_chat;
extern Game g_game;

Party* Party::create(Player* leader)
{
	auto party = std::make_shared<Party>(leader);
	leader->setParty(party);
	return party.get();
}

void Party::disband(bool force /* = false*/)
{
	// the players let go of the party below
	const auto self = shared_from_this();

	if (!leader || (!tfs::events::party::onDisband(this) && !force) || !leader) {
		return;
	}

	// has to be done while the players are in the party
	leader->sendClosePrivate(CHANNEL_PARTY);
	for (Player* member : memberList) {
		member->sendClosePrivate(CHANNEL_PARTY);
	}
	g_chat->deletePartyChannel(this);

	Player* currentLeader = leader;
	leader = nullptr;

	currentLeader->setParty(nullptr);
	g_game.updatePlayerShield(currentLeader);
	currentLeader->sendCreatureSkull(currentLeader);
	currentLeader->sendTextMessage(MESSAGE_INFO_DESCR, "Your party has been disbanded.");

	for (Player* invitee : inviteList) {
		invitee->removePartyInvitation(this);
		currentLeader->sendCreatureShield(invitee);
	}
	inviteList.clear();

	for (Player* member : memberList) {
		member->setParty(nullptr);
		member->sendTextMessage(MESSAGE_INFO_DESCR, "Your party has been disbanded.");
	}

	for (Player* member : memberList) {
		g_game.updatePlayerShield(member);

		for (Player* otherMember : memberList) {
			otherMember->sendCreatureSkull(member);
		}

		member->sendCreatureSkull(currentLeader);
		currentLeader->sendCreatureSkull(member);
	}
	memberList.clear();
}

bool Party::leaveParty(Player* player, bool forceRemove /* = false */)
{
	if (!player) {
		return false;
	}

	if (player->getParty() != this && leader != player) {
		return false;
	}

	const auto self = shared_from_this();

	bool canRemove = tfs::events::party::onLeave(this, player);
	if (!forceRemove && !canRemove) {
		return false;
	}

	if (!leader || (player->getParty() != this && leader != player)) {
		return true; // the script disbanded the party or removed the player
	}

	bool missingLeader = false;
	if (leader == player) {
		if (!memberList.empty()) {
			if (memberList.size() == 1 && inviteList.empty()) {
				missingLeader = true;
			} else {
				passPartyLeadership(memberList.front(), true);
				if (!leader || player->getParty() != this) {
					return true; // changed by the script
				}

				// nobody took over
				missingLeader = leader == player;
			}
		} else {
			missingLeader = true;
		}
	}

	// since we already passed the leadership, we remove the player from the list
	auto it = std::find(memberList.begin(), memberList.end(), player);
	if (it != memberList.end()) {
		memberList.erase(it);
	}

	// has to be done while the player is in the party
	player->sendClosePrivate(CHANNEL_PARTY);
	player->setParty(nullptr);
	g_game.updatePlayerShield(player);

	for (Player* member : memberList) {
		member->sendCreatureSkull(player);
		player->sendPlayerPartyIcons(member);
	}

	leader->sendCreatureSkull(player);
	player->sendCreatureSkull(player);
	player->sendPlayerPartyIcons(leader);

	// remove pending invitation icons from the screen
	for (Player* invitee : inviteList) {
		player->sendCreatureShield(invitee);
	}

	player->sendTextMessage(MESSAGE_INFO_DESCR, "You have left the party.");

	updateSharedExperience();

	clearPlayerPoints(player);
	analyzerMembers.erase(player->getGUID());

	broadcastPartyMessage(MESSAGE_INFO_DESCR, fmt::format("{:s} has left the party.", player->getName()));
	updateAnalyzer();

	if (missingLeader) {
		// the leader is gone, scripts cannot keep the party
		disband(true);
	} else if (empty()) {
		disband();
	}

	return true;
}

bool Party::passPartyLeadership(Player* player, bool forceRemove /* = false*/)
{
	if (!player || leader == player || player->getParty() != this) {
		return false;
	}

	const auto self = shared_from_this();

	if (!tfs::events::party::onPassLeadership(this, player) && !forceRemove) {
		return false;
	}

	if (!leader || leader == player || player->getParty() != this) {
		return false; // changed by the script
	}

	// Remove it before to broadcast the message correctly
	auto it = std::find(memberList.begin(), memberList.end(), player);
	if (it != memberList.end()) {
		memberList.erase(it);
	}

	broadcastPartyMessage(MESSAGE_INFO_DESCR, fmt::format("{:s} is now the leader of the party.", player->getName()),
	                      true);

	Player* oldLeader = leader;
	leader = player;

	memberList.insert(memberList.begin(), oldLeader);

	updateSharedExperience();

	for (Player* member : memberList) {
		member->sendCreatureShield(oldLeader);
		member->sendCreatureShield(leader);
	}

	for (Player* invitee : inviteList) {
		invitee->sendCreatureShield(oldLeader);
		invitee->sendCreatureShield(leader);
	}

	leader->sendCreatureShield(oldLeader);
	leader->sendCreatureShield(leader);

	player->sendTextMessage(MESSAGE_INFO_DESCR, "You are now the leader of the party.");

	// prices of the old leader
	analyzerPrices.clear();
	updateAnalyzer();
	return true;
}

bool Party::joinParty(Player& player)
{
	const auto self = shared_from_this();

	// check if lua scripts allow the player to join
	if (!leader || !tfs::events::party::onJoin(this, &player)) {
		return false;
	}

	if (!leader || player.getParty()) {
		return false; // changed by the script
	}

	// first player accepted the invitation the party gets officially formed the leader can no longer take invitations
	// from others
	if (memberList.empty()) {
		leader->clearPartyInvitations();

		// this can disband other parties, which runs scripts
		if (!leader || player.getParty()) {
			return false;
		}
	}

	// add player to the party
	memberList.push_back(&player);
	player.setParty(self);
	broadcastPartyMessage(MESSAGE_INFO_DESCR, fmt::format("{:s} has joined the party.", player.getName()));

	// remove player pending invitations to this and other parties
	player.clearPartyInvitations();
	if (!leader || player.getParty() != this) {
		return true; // changed by the script
	}

	// update player icon on the screen
	g_game.updatePlayerShield(&player);

	// update player-member party icons
	for (Player* member : memberList) {
		member->sendCreatureSkull(&player);
		player.sendPlayerPartyIcons(member);
	}

	// update player-leader party icons
	leader->sendCreatureSkull(&player);
	player.sendPlayerPartyIcons(leader);
	// update player own skull
	player.sendCreatureSkull(&player);

	// show the new member who else is invited
	for (Player* invitee : inviteList) {
		player.sendCreatureShield(invitee);
	}

	// check the party eligibility for shared experience
	updateSharedExperience();
	if (!leader || player.getParty() != this) {
		return true; // changed by the script
	}

	updateAnalyzer();

	const std::string& leaderName = leader->getName();
	player.sendTextMessage(
	    MESSAGE_INFO_DESCR,
	    fmt::format("You have joined {:s}'{:s} party. Open the party channel to communicate with your companions.",
	                leaderName, leaderName.back() == 's' ? "" : "s"));
	return true;
}

bool Party::removeInvite(Player& player, bool removeFromPlayer /* = true*/)
{
	auto it = std::find(inviteList.begin(), inviteList.end(), &player);
	if (it == inviteList.end()) {
		return false;
	}

	const auto self = shared_from_this();
	inviteList.erase(it);

	leader->sendCreatureShield(&player);
	player.sendCreatureShield(leader);

	if (removeFromPlayer) {
		player.removePartyInvitation(this);
	}

	if (empty()) {
		disband();
	}

	return true;
}

void Party::revokeInvitation(Player& player)
{
	const auto self = shared_from_this();

	if (!tfs::events::party::onRevokeInvitation(this, &player) || !leader) {
		return;
	}

	player.sendTextMessage(MESSAGE_INFO_DESCR, fmt::format("{:s} has revoked {:s} invitation.", leader->getName(),
	                                                       leader->getSex() == PLAYERSEX_FEMALE ? "her" : "his"));
	leader->sendTextMessage(MESSAGE_INFO_DESCR, fmt::format("Invitation for {:s} has been revoked.", player.getName()));
	removeInvite(player);
}

bool Party::invitePlayer(Player& player)
{
	if (!leader || isPlayerInvited(&player)) {
		return false;
	}

	if (empty()) {
		leader->sendTextMessage(
		    MESSAGE_INFO_DESCR,
		    fmt::format("{:s} has been invited. Open the party channel to communicate with your members.",
		                player.getName()));
		g_game.updatePlayerShield(leader);
		leader->sendCreatureSkull(leader);
	} else {
		leader->sendTextMessage(MESSAGE_INFO_DESCR, fmt::format("{:s} has been invited.", player.getName()));
	}

	// add player to invite lists
	inviteList.push_back(&player);
	player.addPartyInvitation(shared_from_this());

	// update leader-invitee party status
	leader->sendCreatureShield(&player);
	player.sendCreatureShield(leader);

	// update the invitation status for other members
	for (Player* member : memberList) {
		member->sendCreatureShield(&player);
	}

	player.sendTextMessage(MESSAGE_INFO_DESCR, fmt::format("{:s} has invited you to {:s} party.", leader->getName(),
	                                                       leader->getSex() == PLAYERSEX_FEMALE ? "her" : "his"));
	return true;
}

bool Party::isPlayerInvited(const Player* player) const
{
	return std::find(inviteList.begin(), inviteList.end(), player) != inviteList.end();
}

void Party::updateAllPartyIcons()
{
	if (!leader) {
		return;
	}

	for (Player* member : memberList) {
		for (Player* otherMember : memberList) {
			member->sendCreatureShield(otherMember);
		}

		member->sendCreatureShield(leader);
		leader->sendCreatureShield(member);
	}
	leader->sendCreatureShield(leader);
}

void Party::broadcastPartyMessage(MessageClasses msgClass, const std::string& msg, bool sendToInvitations /*= false*/)
{
	if (!leader) {
		return;
	}

	for (Player* member : memberList) {
		member->sendTextMessage(msgClass, msg);
	}

	leader->sendTextMessage(msgClass, msg);

	if (sendToInvitations) {
		for (Player* invitee : inviteList) {
			invitee->sendTextMessage(msgClass, msg);
		}
	}
}

void Party::updateSharedExperience()
{
	if (sharedExpActive) {
		bool result = getSharedExperienceStatus() == SHAREDEXP_OK;
		if (result != sharedExpEnabled) {
			sharedExpEnabled = result;
			updateAllPartyIcons();
		}
	}
}

namespace {

const char* getSharedExpReturnMessage(SharedExpStatus_t value)
{
	switch (value) {
		case SHAREDEXP_OK:
			return "Shared Experience is now active.";
		case SHAREDEXP_TOOFARAWAY:
			return "Shared Experience has been activated, but some members of your party are too far away.";
		case SHAREDEXP_LEVELDIFFTOOLARGE:
			return "Shared Experience has been activated, but the level spread of your party is too wide.";
		case SHAREDEXP_MEMBERINACTIVE:
			return "Shared Experience has been activated, but some members of your party are inactive.";
		case SHAREDEXP_EMPTYPARTY:
			return "Shared Experience has been activated, but you are alone in your party.";
		default:
			return "An error occured. Unable to activate shared experience.";
	}
}

} // namespace

bool Party::setSharedExperience(Player* player, bool sharedExpActive)
{
	if (!player || leader != player) {
		return false;
	}

	if (this->sharedExpActive == sharedExpActive) {
		return true;
	}

	this->sharedExpActive = sharedExpActive;

	if (sharedExpActive) {
		SharedExpStatus_t sharedExpStatus = getSharedExperienceStatus();
		this->sharedExpEnabled = sharedExpStatus == SHAREDEXP_OK;
		leader->sendTextMessage(MESSAGE_INFO_DESCR, getSharedExpReturnMessage(sharedExpStatus));
	} else {
		leader->sendTextMessage(MESSAGE_INFO_DESCR, "Shared Experience has been deactivated.");
	}

	updateAllPartyIcons();
	return true;
}

void Party::shareExperience(uint64_t experience, Creature* source /* = nullptr*/)
{
	const auto self = shared_from_this();

	uint64_t shareExperience = experience;
	tfs::events::party::onShareExperience(this, shareExperience);

	if (!leader) {
		return;
	}

	// gaining experience can run scripts that change the party
	auto players = memberList;
	players.push_back(leader);
	for (Player* player : players) {
		player->onGainSharedExperience(shareExperience, source);
	}
}

bool Party::canUseSharedExperience(const Player* player) const
{
	return getMemberSharedExperienceStatus(player) == SHAREDEXP_OK;
}

SharedExpStatus_t Party::getMemberSharedExperienceStatus(const Player* player) const
{
	if (memberList.empty()) {
		return SHAREDEXP_EMPTYPARTY;
	}

	uint32_t highestLevel = leader->getLevel();
	for (Player* member : memberList) {
		if (member->getLevel() > highestLevel) {
			highestLevel = member->getLevel();
		}
	}

	uint32_t minLevel = static_cast<uint32_t>(std::ceil((static_cast<float>(highestLevel) * 2) / 3));
	if (player->getLevel() < minLevel) {
		return SHAREDEXP_LEVELDIFFTOOLARGE;
	}

	if (!leader->getPosition().isInRange(player->getPosition(), EXPERIENCE_SHARE_RANGE, EXPERIENCE_SHARE_RANGE,
	                                     EXPERIENCE_SHARE_FLOORS)) {
		return SHAREDEXP_TOOFARAWAY;
	}

	if (!player->hasFlag(PlayerFlag_NotGainInFight)) {
		// check if the player has healed/attacked anything recently
		auto it = ticksMap.find(player->getID());
		if (it == ticksMap.end()) {
			return SHAREDEXP_MEMBERINACTIVE;
		}

		uint64_t timeDiff = OTSYS_TIME() - it->second;
		if (timeDiff > static_cast<uint64_t>(getNumber(ConfigManager::PZ_LOCKED))) {
			return SHAREDEXP_MEMBERINACTIVE;
		}
	}
	return SHAREDEXP_OK;
}

SharedExpStatus_t Party::getSharedExperienceStatus()
{
	SharedExpStatus_t leaderStatus = getMemberSharedExperienceStatus(leader);
	if (leaderStatus != SHAREDEXP_OK) {
		return leaderStatus;
	}

	for (Player* member : memberList) {
		SharedExpStatus_t memberStatus = getMemberSharedExperienceStatus(member);
		if (memberStatus != SHAREDEXP_OK) {
			return memberStatus;
		}
	}
	return SHAREDEXP_OK;
}

void Party::updatePlayerTicks(Player* player, uint32_t points)
{
	if (points != 0 && !player->hasFlag(PlayerFlag_NotGainInFight)) {
		ticksMap[player->getID()] = OTSYS_TIME();
		updateSharedExperience();
	}
}

void Party::clearPlayerPoints(Player* player)
{
	auto it = ticksMap.find(player->getID());
	if (it != ticksMap.end()) {
		ticksMap.erase(it);
		updateSharedExperience();
	}
}

bool Party::canOpenCorpse(uint32_t ownerId) const
{
	if (Player* player = g_game.getPlayerByID(ownerId)) {
		return (leader && leader->getID() == ownerId) || player->getParty() == this;
	}
	return false;
}

PartyAnalyzerMember* Party::getAnalyzerData(const Player* player)
{
	if (!player || (player != leader && std::find(memberList.begin(), memberList.end(), player) == memberList.end())) {
		return nullptr;
	}
	return &analyzerMembers[player->getGUID()];
}

const PartyAnalyzerMember& Party::getAnalyzerMember(const Player* player) const
{
	static const PartyAnalyzerMember none;
	auto it = analyzerMembers.find(player->getGUID());
	return it != analyzerMembers.end() ? it->second : none;
}

void Party::addAnalyzerLoot(const Player* player, uint16_t itemId, uint32_t count)
{
	if (auto data = getAnalyzerData(player)) {
		data->loot[itemId] += count;
		updateAnalyzer();
	}
}

void Party::addAnalyzerSupply(const Player* player, uint16_t itemId)
{
	if (auto data = getAnalyzerData(player)) {
		data->supplies[itemId]++;
		updateAnalyzer();
	}
}

void Party::addAnalyzerDamage(const Player* player, uint64_t damage)
{
	if (auto data = getAnalyzerData(player)) {
		data->damage += damage;
		updateAnalyzer();
	}
}

void Party::addAnalyzerHealing(const Player* player, uint64_t healing)
{
	if (auto data = getAnalyzerData(player)) {
		data->healing += healing;
		updateAnalyzer();
	}
}

void Party::resetAnalyzer()
{
	analyzerMembers.clear();
	analyzerStart = time(nullptr);
	updateAnalyzer();
}

void Party::switchAnalyzerPriceType()
{
	analyzerPriceType =
	    analyzerPriceType == PARTYANALYZER_PRICE_MARKET ? PARTYANALYZER_PRICE_LEADER : PARTYANALYZER_PRICE_MARKET;
	updateAnalyzer();
}

void Party::setAnalyzerPrices(const std::map<uint16_t, uint64_t>& prices)
{
	analyzerPrices = prices;
	updateAnalyzer();
}

uint64_t Party::getAnalyzerPrice(uint16_t itemId) const
{
	const ItemType& it = Item::items[itemId];
	if (it.worth != 0) {
		return it.worth;
	}

	if (analyzerPriceType == PARTYANALYZER_PRICE_LEADER) {
		auto price = analyzerPrices.find(it.clientId);
		if (price != analyzerPrices.end()) {
			return price->second;
		}
	}

	// the average of the market's sales and purchases
	uint64_t total = 0;
	uint64_t transactions = 0;
	for (const MarketStatistics* statistics :
	     {tfs::iomarket::getSaleStatistics(itemId), tfs::iomarket::getPurchaseStatistics(itemId)}) {
		if (statistics) {
			total += statistics->totalPrice;
			transactions += statistics->numTransactions;
		}
	}
	return transactions != 0 ? total / transactions : 0;
}

uint64_t Party::getAnalyzerValue(const std::map<uint16_t, uint64_t>& items) const
{
	uint64_t value = 0;
	for (const auto& [itemId, count] : items) {
		value += getAnalyzerPrice(itemId) * count;
	}
	return value;
}

void Party::sendAnalyzer()
{
	if (!leader) {
		return;
	}

	lastAnalyzerSend = OTSYS_TIME();
	leader->sendPartyAnalyzer(*this);
	for (Player* member : memberList) {
		member->sendPartyAnalyzer(*this);
	}
}

void Party::updateAnalyzer()
{
	if (analyzerPending || !leader) {
		return;
	}

	// the client ignores updates that come too soon after another
	int64_t delay = lastAnalyzerSend + PARTY_ANALYZER_INTERVAL - OTSYS_TIME();
	if (delay <= 0) {
		sendAnalyzer();
		return;
	}

	analyzerPending = true;
	g_scheduler.addEvent(createSchedulerTask(static_cast<uint32_t>(delay), [party = weak_from_this()]() {
		if (auto self = party.lock()) {
			self->analyzerPending = false;
			self->sendAnalyzer();
		}
	}));
}
