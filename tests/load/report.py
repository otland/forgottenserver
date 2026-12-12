#!/usr/bin/env python3
"""Summarises a load test run: report.py <output directory> <server exit code>. Exits 1 if the run found a problem."""
import json
import os
import re
import sys

out, exit_code = sys.argv[1], int(sys.argv[2])
log = open(os.path.join(out, "server.log"), errors="replace").read().splitlines()



def parse(marker):
    entries = []
    for line in log:
        if marker in line:
            entry = {}
            for part in line.split(marker, 1)[1].split():
                key, _, value = part.partition("=")
                entry[key] = int(value) if value.lstrip("-").isdigit() else None
            entries.append(entry)
    return entries


stats = parse("LOADSTAT ")
census = parse("LOADCENSUS ")
census_kinds = {}
parent_kinds = {}
# the unreachable creatures of each census, in order; their lines come before the census's LOADCENSUS line
creatures_by_census, current = [], set()
for line in log:
    if line.startswith("CENSUS unreachable x") and ": creature " in line:
        current.add(line.partition(": ")[2])
    elif "LOADCENSUS " in line:
        creatures_by_census.append(current)
        current = set()
for line in log:
    if line.startswith("CENSUS parent x"):
        count, _, kind = line[len("CENSUS parent x"):].partition(": ")
        parent_kinds[kind] = max(parent_kinds.get(kind, 0), int(count))
    if line.startswith("CENSUS unreachable x"):
        count, _, kind = line[len("CENSUS unreachable x"):].partition(": ")
        census_kinds[kind] = max(census_kinds.get(kind, 0), int(count))

asan = [line for line in log if "ERROR: AddressSanitizer" in line]
asan_kinds = {}
for line in log:
    if line.startswith("SUMMARY: AddressSanitizer"):
        asan_kinds[line] = asan_kinds.get(line, 0) + 1
lua_errors = sum(1 for line in log if "Lua Script Error" in line or "LOADTEST chaos error" in line)
lua_kinds = {}
for index, line in enumerate(log):
    if "Lua Script Error" in line:
        detail = next((l for l in log[index + 1:index + 6] if re.search(r"\.lua:\d+:", l)), line)
        detail = re.sub(r"\d{3,}", "N", detail.strip())
        lua_kinds[detail] = lua_kinds.get(detail, 0) + 1
clean_shutdown = any("Shutting down... done" in line for line in log[-50:])
try:
    bots = json.load(open(os.path.join(out, "bots.json")))
except (OSError, ValueError):
    bots = {}


def column(key):
    return [entry[key] for entry in stats if entry.get(key) is not None]


def describe(key):
    values = column(key)
    if not values:
        return "not measured"
    return "start %d, peak %d, end %d" % (values[0], max(values), values[-1])


problems = []
if asan:
    problems.append("%d AddressSanitizer report(s)" % len(asan))
if exit_code != 0:
    problems.append("server exit code %d" % exit_code)
if not clean_shutdown:
    problems.append("no clean shutdown")
if census:
    final = census[-1]
    # A player whose removal is still queued in a task looks unreachable for a moment, because the census cannot
    # see into the task queues. A leaked creature stays unreachable, so it has to be in the last two censuses.
    leaked = creatures_by_census[-1] & creatures_by_census[-2] if len(creatures_by_census) > 1 else set()
    if final["unreachable_items"] or leaked:
        problems.append("%d item(s) and %d creature(s) alive but unreachable at the end" % (
            final["unreachable_items"], len(leaked)))
dangling = [kind for kind in parent_kinds if kind.startswith("dangling")]
if dangling:
    problems.append("%d kind(s) of item with a parent that does not exist" % len(dangling))
if not bots:
    problems.append("bots did not finish")
elif bots.get("logins", 0) == 0:
    problems.append("no bot logged in")

lines = ["Load test report: " + out, ""]
lines.append("players online   : " + describe("players"))
lines.append("monsters         : " + describe("monsters"))
lines.append("live items       : " + describe("live_items"))
lines.append("live creatures   : " + describe("live_creatures"))
lines.append("Lua memory (kB)  : " + describe("lua_kb"))
if census:
    lines.append("census           : %d taken, %d-%d ms each; unreachable items: peak %d, end %d; unreachable "
                 "creatures: peak %d, end %d; removed but still referenced: peak %d, end %d" % (
                     len(census), min(c["ms"] for c in census), max(c["ms"] for c in census),
                     max(c["unreachable_items"] for c in census), census[-1]["unreachable_items"],
                     max(c["unreachable_creatures"] for c in census), census[-1]["unreachable_creatures"],
                     max(c["held_creatures"] for c in census), census[-1]["held_creatures"]))
    for kind, count in sorted(census_kinds.items(), key=lambda item: -item[1])[:12]:
        lines.append("   %5dx %s" % (count, kind[:150]))
    if parent_kinds:
        lines.append("parents          : items whose parent is gone or does not hold them (most at once)")
        for kind, count in sorted(parent_kinds.items(), key=lambda item: -item[1])[:12]:
            lines.append("   %5dx %s" % (count, kind[:150]))
else:
    lines.append("census           : not available (build without instrument.py)")
deaths = column("deaths")
if deaths:
    lines.append("player deaths    : %d" % deaths[-1])
stale = {}
for line in log:
    if line.startswith("CENSUS stale pointer"):
        kind = re.sub(r" of .*? \(", " of a player (", re.sub(r"container \d+", "container", line[7:]))
        stale[kind] = stale.get(kind, 0) + 1
for kind, count in stale.items():
    lines.append("   %5dx %s" % (count, kind[:150]))
    if "(in game)" in kind and not any("stale pointer" in problem for problem in problems):
        problems.append("stale pointer in a player that is in the game")
lags = sorted(column("lag_ms"))
if lags:
    lines.append("dispatcher lag   : median %d ms, p95 %d ms, max %d ms (1 s timer overrun, worst per interval)" % (
        lags[len(lags) // 2], lags[int(len(lags) * 0.95)], lags[-1]))
if bots:
    lines.append("bots             : %d logins, %d failed logins, %d sessions (%d logout, %d dropped, %d lost), "
                 "%d relogins" % (bots.get("logins", 0), bots.get("login_failures", 0), bots.get("sessions", 0),
                                  bots.get("logouts", 0), bots.get("drops", 0), bots.get("lost", 0),
                                  bots.get("relogs", 0)))
    lines.append("                   %d actions, %d state queries (%d answered), %d trades, %d party invitations, "
                 "%.0f MB received" % (bots.get("actions", 0), bots.get("queries", 0), bots.get("replies", 0),
                                      bots.get("trades", 0), bots.get("parties", 0),
                                      bots.get("bytes_in", 0) / 1048576))
    kinds = sorted(bots.get("by_kind", {}).items(), key=lambda item: -item[1])
    lines.append("                   " + ", ".join("%s %d" % item for item in kinds))
lines.append("Lua errors       : %d" % lua_errors)
for detail, count in sorted(lua_kinds.items(), key=lambda item: -item[1])[:8]:
    lines.append("   %5dx %s" % (count, detail[:150]))
lines.append("AddressSanitizer : %d report(s)" % len(asan))
for detail, count in sorted(asan_kinds.items(), key=lambda item: -item[1])[:10]:
    lines.append("   %5dx %s" % (count, detail[:170]))
lines.append("shutdown         : %s, exit code %d" % ("clean" if clean_shutdown else "NOT clean", exit_code))
lines.append("")
lines.append("RESULT: " + ("FAIL: " + "; ".join(problems) if problems else "PASS"))
text = "\n".join(lines)
print(text)
with open(os.path.join(out, "report.txt"), "w") as report:
    report.write(text + "\n")
sys.exit(1 if problems else 0)
