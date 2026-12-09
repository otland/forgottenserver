// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_SCRIPTHANDLE_H
#define FS_SCRIPTHANDLE_H

#include <cstdint>
#include <vector>

namespace tfs::lua {

// Tells whether an object still exists without owning any part of it. It is trivially destructible, so a userdata
// that holds one needs no finalizer.
struct ScriptReference
{
	uint32_t slot = 0;
	uint64_t generation = 0;

	bool operator==(const ScriptReference&) const = default;
	bool expired() const;
};

// Member of the objects scripts can refer to. It takes a slot when the object is first given to a script; the slot
// moves on to its next generation when the object is destroyed. Only for the dispatcher thread.
class ScriptHandle
{
public:
	ScriptHandle() = default;
	~ScriptHandle()
	{
		if (slot != 0) {
			++getSlots().generations[slot];
			getSlots().unused.push_back(slot);
		}
	}

	// a copy of the object is another object
	ScriptHandle(const ScriptHandle&) {}
	ScriptHandle& operator=(const ScriptHandle&) = delete;

	ScriptReference getReference() const
	{
		auto& slots = getSlots();
		if (slot == 0) {
			if (slots.unused.empty()) {
				slot = static_cast<uint32_t>(slots.generations.size());
				slots.generations.push_back(1);
			} else {
				slot = slots.unused.back();
				slots.unused.pop_back();
			}
		}
		return {slot, slots.generations[slot]};
	}

private:
	struct Slots
	{
		std::vector<uint64_t> generations{1}; // slot 0 is never given out
		std::vector<uint32_t> unused;
	};

	static Slots& getSlots()
	{
		// never destroyed, global objects may still hold creatures and items at exit
		static Slots& slots = *new Slots;
		return slots;
	}

	mutable uint32_t slot = 0;

	friend struct ScriptReference;
};

inline bool ScriptReference::expired() const { return ScriptHandle::getSlots().generations[slot] != generation; }

} // namespace tfs::lua

#endif // FS_SCRIPTHANDLE_H
