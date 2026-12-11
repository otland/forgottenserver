// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "rewardchest.h"

#include "tools.h"

RewardChest::RewardChest(uint16_t type) : Container(type, 30, false, true) {}

ReturnValue RewardChest::queryAdd(int32_t, const Thing& thing, uint32_t, uint32_t flags, Creature*) const
{
	// only the server adds rewards
	if (!hasBitSet(FLAG_NOLIMIT, flags)) {
		return RETURNVALUE_NOTPOSSIBLE;
	}

	const Item* item = thing.getItem();
	if (!item || item == this) {
		return RETURNVALUE_NOTPOSSIBLE;
	}
	return RETURNVALUE_NOERROR;
}

void RewardChest::postAddNotification(Thing* thing, const Thing* oldParent, int32_t index, ReceiverLink_t)
{
	if (const auto parent = getParent()) {
		parent->postAddNotification(thing, oldParent, index, LINK_PARENT);
	}
}

void RewardChest::postRemoveNotification(Thing* thing, const Thing* newParent, int32_t index, ReceiverLink_t)
{
	if (const auto parent = getParent()) {
		parent->postRemoveNotification(thing, newParent, index, LINK_PARENT);
	}
}

Container* RewardChest::getReward(int64_t rewardId) const
{
	for (const auto& item : getItemList()) {
		if (Container* reward = item->getContainer(); reward && reward->getIntAttr(ITEM_ATTRIBUTE_DATE) == rewardId) {
			return reward;
		}
	}
	return nullptr;
}
