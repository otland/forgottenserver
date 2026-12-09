#!/usr/bin/env python3
"""Learns how people play from old Tibia recordings, for the load bots. Usage: mine.py <work dir> <output.json>

The work directory has tibiarc/build/miner, data/<version>/ and rec/<version>/ (see README.md). A recording holds what
the server sent, so the player's actions are inferred from their results. Only counts and timings are kept: names and
chat are read to tell the player's own words from others' and then dropped.
"""
import bisect
import collections
import concurrent.futures
import hashlib
import json
import os
import re
import subprocess
import sys

SPELL = re.compile(r"^(ex|ad|ut|al)(ura|ori|evo|ana|eta|ito|ani|iva|o|amo|isio|hur|an)\b", re.I)
FIGHT_WINDOW = 10000  # ms after damage or a combat action that still count as fighting
IDLE = 60000          # a longer gap is the player being away, or a cut in the recording
COMBAT = {"spell", "rune", "potion"}


def actions(frames):
    """[(time, action)], [times of damage taken] of the recording player, {step in the same direction or not: count}."""
    me = name = position = health = heading = None
    found, hurt, straight = [], [], collections.Counter()
    start = frames[0]["Timestamp"]
    for frame in frames:
        now, kinds, seen = frame["Timestamp"], collections.Counter(), set()
        for event in frame["Events"]:
            kind = event["Event"]
            kinds[kind] += 1
            if kind == "WorldInitialized":
                me = event["PlayerId"]
            elif kind == "CreatureSeen" and event["CreatureId"] == me and event.get("Name"):
                name = event["Name"]
            elif kind == "PlayerMoved":
                new = event["Position"]["X"], event["Position"]["Y"], event["Position"]["Z"]
                if position and 0 < max(abs(a - b) for a, b in zip(new, position)) <= 1:
                    seen.add("step")
                    step = new[0] - position[0], new[1] - position[1]
                    straight[step == heading] += 1
                    heading = step
                position = new
            elif kind == "PlayerDataUpdated":
                if health is not None and event["Health"] < health:
                    hurt.append(now)
                health = event["Health"]
            elif kind.startswith("CreatureSpoke") and name and event.get("AuthorName") == name:
                text = event["Message"]
                if text.startswith("Aaaah"):
                    pass  # drinking a potion, counted below
                elif kind == "CreatureSpokeOnMap":
                    seen.add("spell" if SPELL.match(text) else "say")
                else:
                    seen.add("channel")
            elif kind == "MissileFired" and position and (event["Origin"]["X"], event["Origin"]["Y"]) == position[:2]:
                seen.add("missile")
            elif kind == "StatusMessageReceived" and event["Message"].startswith("You see "):
                seen.add("look")
            elif kind == "StatusMessageReceived" and event["Message"].startswith("Using "):
                # a hotkey, also when the server then refuses it: that is load as well
                used = re.search(r"rune|potion|$", event["Message"]).group()
                seen.add(used or "use_item")
            elif kind == "CreatureHeadingUpdated" and event["CreatureId"] == me:
                seen.add("turn")
        if now - start < 1500:
            continue  # the login burst
        changed = kinds["ContainerTransformedItem"] + kinds["ContainerRemovedItem"]
        moved = kinds["ContainerRemovedItem"] + kinds["ContainerAddedItem"]
        if "missile" in seen and changed and "spell" not in seen:
            seen.add("rune")
        elif not seen & {"potion", "spell", "rune"}:
            if moved:
                seen.add("move_item")
            elif changed:
                seen.add("use_item")
        if kinds["ContainerOpened"]:
            seen.add("open")
        elif kinds["ContainerClosed"]:
            seen.add("close")
        if kinds["NPCTradeOpened"]:
            seen.add("npc_trade")
        if "turn" in seen and "step" in seen:
            seen.discard("turn")
        found += [(now, action) for action in sorted(seen - {"missile"})]
    return found, hurt, straight


def groups(values):
    count = min(20, len(values))
    edges = [len(values) * index // count for index in range(count + 1)]
    return [round(sum(values[a:b]) / (b - a)) for a, b in zip(edges, edges[1:])]


def mine(job):
    work, version, path = job
    data = os.path.join(work, "data", version.replace(".", ""))
    for extra in ([], ["--input-format", path.rsplit(".", 1)[-1]]):
        try:
            run = subprocess.run([os.path.join(work, "tibiarc/build/miner"), "--input-version", version, "--skip-terrain",
                                  *extra, data, path], capture_output=True, timeout=300)
            frames = json.loads(run.stdout) if run.returncode == 0 else []
        except (subprocess.TimeoutExpired, ValueError):
            frames = []
        if frames:
            break
    if len(frames) < 50 or frames[-1]["Timestamp"] - frames[0]["Timestamp"] < 30000:
        return None
    found, hurt, straight = actions(frames)
    if len(found) < 10:
        return None
    marks = sorted(hurt + [time for time, action in found if action in COMBAT])

    def fighting(time):
        index = bisect.bisect_right(marks, time)
        return index > 0 and time - marks[index - 1] <= FIGHT_WINDOW

    steps = []  # (mode, previous action, next action, delay)
    away = 0
    for (before, previous), (time, action) in zip(found, found[1:]):
        if time - before > IDLE:
            away += time - before
        else:
            steps.append(("fight" if fighting(before) else "calm", previous, action, time - before))
    return steps, away, straight


def main():
    work, output = sys.argv[1:3]
    jobs, known = [], set()
    for version in sorted(os.listdir(os.path.join(work, "rec"))):
        for file in sorted(os.listdir(os.path.join(work, "rec", version))):
            path = os.path.join(work, "rec", version, file)
            digest = hashlib.md5(open(path, "rb").read()).digest()
            if digest not in known:
                known.add(digest)
                jobs.append((work, version, path))
    with concurrent.futures.ProcessPoolExecutor(12) as pool:
        results = [result for result in pool.map(mine, jobs) if result]

    modes = {mode: {"next": collections.defaultdict(collections.Counter), "delay": collections.defaultdict(list), "ms": 0}
             for mode in ("calm", "fight")}
    switches = collections.Counter()
    for steps, _, _ in results:
        last = None
        for mode, previous, action, delay in steps:
            modes[mode]["next"][previous][action] += 1
            modes[mode]["delay"][previous, action].append(delay)
            modes[mode]["ms"] += delay
            switches[last, mode] += last is not None and last != mode
            last = mode

    profile = {"recordings": len(results), "rejected": len(jobs) - len(results),
               "hours": round(sum(mode["ms"] for mode in modes.values()) / 3.6e6, 1),
               "away_hours": round(sum(away for _, away, _ in results) / 3.6e6, 1), "modes": {}}
    for name, mode in modes.items():
        minutes = mode["ms"] / 60000
        totals = collections.Counter()
        for counter in mode["next"].values():
            totals.update(counter)
        other = "fight" if name == "calm" else "calm"
        profile["modes"][name] = {
            "share": round(mode["ms"] / sum(m["ms"] for m in modes.values()), 3),
            "seconds": round(mode["ms"] / 1000 / max(1, switches[name, other]), 1),  # average stay
            "per_minute": {action: round(count / minutes, 3) for action, count in totals.most_common()},
            "next": {previous: {action: count for action, count in counter.most_common() if count >= 3}
                     for previous, counter in sorted(mode["next"].items())},
            # delay in ms between two actions: the means of up to 20 equally large groups, so the average is kept
            "delay": {"%s>%s" % key: groups(sorted(values))
                      for key, values in sorted(mode["delay"].items()) if len(values) >= 3},
        }
    straight = sum((result[2] for result in results), collections.Counter())
    profile["straight"] = round(straight[True] / sum(straight.values()), 3)
    with open(output, "w") as file:
        json.dump(profile, file, separators=(",", ":"))
    for name, mode in profile["modes"].items():
        print(name, {key: mode[key] for key in ("share", "seconds", "per_minute")}, "total/min", round(sum(mode["per_minute"].values()), 1))
    print({key: profile[key] for key in ("recordings", "rejected", "hours", "away_hours", "straight")})


if __name__ == "__main__":
    main()
