#!/usr/bin/env python3
"""Summarises compare.sh: compare.py <output dir> <baseline> <other>..."""
import glob
import os
import re
import statistics
import sys

# 95% quantiles of Student's t for 1, 2, ... degrees of freedom
T95 = [12.71, 4.30, 3.18, 2.78, 2.57, 2.45, 2.36, 2.31, 2.26]
WARMUP, WINDOW = 80, 185  # seconds after the first player


def measure(path):
    stat, samples = None, []
    load_time = None
    for line in open(path, errors="replace"):
        if "LOADSTAT " in line:
            stat = {key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", line)}
        elif line.startswith("PERF "):
            fields = dict(part.split("=") for part in line.split()[1:])
            threads = sorted((int(tid), int(cpu)) for tid, cpu in (t.split(":") for t in fields["threads"].split(",") if t))
            # the main thread does the network; then come the monitor, the dispatcher and the scheduler
            samples.append((int(fields["ms"]) / 1000, {key: int(fields[key]) / 1024 for key in ("rss", "hwm", "heap")},
                            [cpu / 1e6 for _, cpu in threads], stat))
        elif "Map loading time" in line:
            load_time = float(re.search(r"([\d.]+) s", line).group(1))
    idle = [s for s in samples if s[3] and s[3]["players"] == 0 and s[0] < samples[-1][0] - 60][-1]
    start = next(s[0] for s in samples if s[3] and s[3]["players"] > 0)
    window = [s for s in samples if WARMUP <= s[0] - start <= WARMUP + WINDOW]
    first, last = window[0], window[-1]
    span = last[0] - first[0]
    cpu = lambda index: (last[2][index] - first[2][index]) / span * 100
    query = (last[3]["query_ms"] - first[3]["query_ms"]) / 10 / (last[3]["t"] - first[3]["t"])
    mean = lambda key: statistics.mean(s[1][key] for s in window)
    lags = sorted({s[3]["t"]: s[3]["lag_ms"] for s in window}.values())
    return {
        "dispatcher CPU, % of a core": cpu(2),
        "- of which the bots' queries": query,
        "- game only": cpu(2) - query,
        "network CPU, % of a core": cpu(0),
        "whole server CPU, % of a core": sum(last[2][i] - first[2][i] for i in range(len(first[2])) if i != 1) / span * 100,
        "median lag, ms": statistics.median(lags),
        "worst lag (world save), ms": lags[-1],
        "map loading, s": load_time or 0,
        "heap without players, MB": idle[1]["heap"],
        "RSS without players, MB": idle[1]["rss"],
        "heap with players, MB": mean("heap"),
        "RSS with players, MB": mean("rss"),
        "peak RSS, MB": last[1]["hwm"],
        "players": statistics.mean(s[3]["players"] for s in window),
        "monsters": statistics.mean(s[3]["monsters"] for s in window),
        "monsters killed and replaced": last[3]["spawned"] - first[3]["spawned"],
    }


out, names = sys.argv[1], sys.argv[2:]
rounds = sorted(int(os.path.basename(p).split("-")[0]) for p in glob.glob(os.path.join(out, "*-%s" % names[0])))
data = {name: {r: measure(os.path.join(out, "%d-%s" % (r, name), "server.log")) for r in rounds
               if os.path.exists(os.path.join(out, "%d-%s" % (r, name), "server.log"))} for name in names}
print("mean of %d rounds; change against %s with its 95%% confidence interval, paired by round" % (len(rounds), names[0]))
for key in data[names[0]][rounds[0]]:
    print("\n" + key)
    base = data[names[0]]
    for name in names:
        values = [data[name][r][key] for r in data[name]]
        text = "  %-12s %9.2f" % (name, statistics.mean(values))
        if name != names[0]:
            changes = [data[name][r][key] - base[r][key] for r in data[name] if r in base]
            change, reference = statistics.mean(changes), statistics.mean(base[r][key] for r in base)
            error = T95[min(len(changes) - 2, 8)] * statistics.stdev(changes) / len(changes) ** 0.5 if len(changes) > 1 else 0
            text += "  %+8.2f +- %.2f" % (change, error)
            if reference:
                text += "  (%+.1f%% +- %.1f%%)" % (change / reference * 100, error / reference * 100)
        print(text + "   [" + " ".join("%.4g" % value for value in values) + "]")
