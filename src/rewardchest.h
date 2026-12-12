// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_REWARDCHEST_H
#define FS_REWARDCHEST_H

#include "container.h"

class RewardChest;
using RewardChest_ptr = std::shared_ptr<RewardChest>;

// A player's own reward chest. It holds a reward container for each boss kill, which the server fills; players
// can only take items out of it. It is opened through a reward chest on the map or the corpse of the boss.
class RewardChest final : public Container
{
public:
	explicit RewardChest(uint16_t type);

	ReturnValue queryAdd(int32_t index, const Thing& thing, uint32_t count, uint32_t flags,
	                     Creature* actor = nullptr) const override;

	void postAddNotification(Thing* thing, const Thing* oldParent, int32_t index,
	                         ReceiverLink_t link = LINK_OWNER) override;
	void postRemoveNotification(Thing* thing, const Thing* newParent, int32_t index,
	                            ReceiverLink_t link = LINK_OWNER) override;

	bool canRemove() const override { return false; }

	// the reward container of a boss kill, by the time of the kill
	Container* getReward(int64_t rewardId) const;
};

#endif // FS_REWARDCHEST_H
