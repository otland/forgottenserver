#!/usr/bin/env python3
"""Load generator: keeps a population of simulated players busy on a game server. See ../README.md."""
import argparse
import asyncio
import hashlib
import json
import multiprocessing
import random
import signal
import sys
import time

from cryptography.hazmat.primitives.serialization import load_pem_private_key

import bot as botlib
import habits


def name_of(index):
    return "Loadbot %04d" % (index + 1)


def token_of(index):
    return hashlib.md5(b"loadbot-%d" % (index + 1)).digest()


class Config:
    name_of = staticmethod(name_of)
    token_of = staticmethod(token_of)

    def __init__(self, args):
        self.__dict__.update(vars(args))
        self.habits = habits.load(args.profile) if args.profile else None
        with open(args.key, 'rb') as key_file:
            self.rsa = load_pem_private_key(key_file.read(), None).public_key().public_numbers()


async def worker_main(args, indexes, queue):
    cfg = Config(args)
    stats = botlib.Stats()
    stop = asyncio.Event()
    loop = asyncio.get_event_loop()
    loop.add_signal_handler(signal.SIGTERM, stop.set)
    loop.add_signal_handler(signal.SIGINT, lambda: None)  # the parent decides when to stop

    tasks = []
    for index in indexes:
        rng = random.Random(args.seed * 1000003 + index)
        delay = args.ramp * index / max(1, args.players)
        tasks.append(asyncio.ensure_future(botlib.Bot(index, cfg, stats, rng).run(delay, stop)))

    started = time.time()
    while time.time() - started < args.duration and not stop.is_set():
        try:
            await asyncio.wait_for(stop.wait(), 5)
        except asyncio.TimeoutError:
            pass
        queue.put(stats.as_dict())

    stop.set()
    await asyncio.wait(tasks, timeout=30)
    for task in tasks:
        task.cancel()
    queue.put(stats.as_dict())
    queue.put(None)


def worker(args, indexes, queue):
    asyncio.run(worker_main(args, indexes, queue))


def merge(parts):
    total = {}
    for part in parts:
        for key, value in part.items():
            if key == "by_kind":
                kinds = total.setdefault("by_kind", {})
                for kind, count in value.items():
                    kinds[kind] = kinds.get(kind, 0) + count
            else:
                total[key] = total.get(key, 0) + value
    return total


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=7172)
    parser.add_argument("--key", default="key.pem", help="the server's RSA key")
    parser.add_argument("--players", type=int, default=1000)
    parser.add_argument("--workers", type=int, default=8)
    parser.add_argument("--duration", type=float, default=600, help="seconds, ramp included")
    parser.add_argument("--ramp", type=float, default=120, help="seconds over which the players arrive")
    parser.add_argument("--session", type=float, default=240, help="mean length of a session in seconds")
    parser.add_argument("--pause", type=float, default=5, help="mean time offline between two sessions")
    parser.add_argument("--think", type=float, default=1.0, help="mean time between two actions of a player")
    parser.add_argument("--profile", help="act like the players in this file from profile/mine.py; --think is ignored")
    parser.add_argument("--query-interval", type=float, default=3.0, help="how often a bot asks for its state")
    parser.add_argument("--drop", type=float, default=0.25, help="share of sessions that end without a logout")
    parser.add_argument("--relog", type=float, default=0.1, help="share of sessions that log in a second time")
    parser.add_argument("--pvp", type=float, default=0.2, help="how readily a bot attacks another player")
    parser.add_argument("--no-proxy", dest="proxy", action="store_false",
                        help="do not send a PROXY header (the server then limits logins per address)")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--summary", help="write the final numbers to this JSON file")
    args = parser.parse_args()

    queue_of = {}
    processes = []
    for number in range(args.workers):
        indexes = list(range(number, args.players, args.workers))
        if not indexes:
            continue
        queue = multiprocessing.Queue()
        process = multiprocessing.Process(target=worker, args=(args, indexes, queue), daemon=True)
        process.start()
        processes.append(process)
        queue_of[process] = queue

    def stop(*_):
        for process in processes:
            if process.is_alive():
                process.terminate()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    latest = {process: {} for process in processes}
    running = set(processes)
    started = time.time()
    last_print = started
    previous = {}
    while running:
        for process in list(running):
            queue = queue_of[process]
            try:
                while True:
                    item = queue.get(timeout=0.2)
                    if item is None:
                        running.discard(process)
                        break
                    latest[process] = item
            except Exception:  # queue.Empty
                if not process.is_alive():
                    running.discard(process)
        now = time.time()
        if now - last_print >= 5 or not running:
            total = merge(latest.values())
            span = now - last_print
            rate = lambda key: (total.get(key, 0) - previous.get(key, 0)) / max(span, 0.001)
            print("BOTSTAT t=%d online=%d logins=%d failed=%d lost=%d stale=%d deaths=%d actions/s=%.0f replies/s=%.0f "
                  "kB/s=%.0f" % (now - started, total.get("online", 0), total.get("logins", 0),
                                 total.get("login_failures", 0), total.get("lost", 0), total.get("stale", 0),
                                 total.get("deaths", 0), rate("actions"), rate("replies"), rate("bytes_in") / 1024),
                  flush=True)
            previous = total
            last_print = now

    total = merge(latest.values())
    total["seconds"] = round(time.time() - started, 1)
    print("BOTSUMMARY " + json.dumps(total, sort_keys=True), flush=True)
    if args.summary:
        with open(args.summary, "w") as out:
            json.dump(total, out, indent=1, sort_keys=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
