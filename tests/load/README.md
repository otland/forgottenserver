# Load test

Simulates a busy server: by default 1000 players that log in, walk, fight, talk, move items, trade, form parties, die,
log out, lose their connection and come back, while the server saves, cleans the map and spawns raids. It is meant to
find crashes, use-after-free and leaks in object lifetime code, which only show up when many things happen at once.

Everything runs in Docker. Nothing is installed on the host and the source tree under test is mounted read-only.

## Running it

    tests/load/prepare.sh <git-ref> /path/to/tree     # instrumented copy of a revision (a detached worktree)
    tests/load/run.sh --src /path/to/tree             # 1000 players, 10 minutes, AddressSanitizer build

`run.sh` builds the tree, starts a fresh MariaDB, creates the accounts, starts the server and the bots, shuts the
server down and prints a report. It exits 1 if the report says FAIL.

    run.sh --src <tree> [--build <dir>] [--out <dir>] [--mode asan|release] [--name <suffix>] [--settle <seconds>]
           [--recorded] [--perf] [-- <bot options>]

`--recorded` makes the bots act at the pace and in the order that old game recordings show, with spells, runes and
potions, instead of at random. Nobody trades or forms parties then, so run both. See `profile/README.md`.

`--perf` gives the server the first quarter of the CPUs and everything else the rest, and preloads
`server/perfmon.c`, which writes a `PERF` line with the server's memory use and CPU time per thread to `server.log`
every five seconds. Use it with `--mode release`.

Bot options go after `--`, see `bot/main.py --help`. The common ones: `--players`, `--duration`, `--ramp`,
`--session` (mean session length), `--think` (mean time between two actions of a player), `--drop`, `--relog`,
`--seed`. Use `--name` to run two tests side by side. A tree that was not prepared works too, but `--mode asan` may
not compile (`-Werror`) and the report has no object counts and no census.

Server-side knobs are environment variables, all optional: `LOADTEST_CHAOS=0` (no raids, kills, item rain, saves,
cleans), `LOADTEST_TOWN_SHARE`, `LOADTEST_SAVE_INTERVAL`, `LOADTEST_CLEAN_INTERVAL`, `LOADTEST_CENSUS_INTERVAL`,
`LOADTEST_STAT_INTERVAL` (seconds; 0 turns a timer off), `LOADTEST_MONSTERS` (keep at least this many monsters
alive next to the bots).

Two more variables change the setup rather than the server:

- `LOADBOT_SLOW=<count>:<bytes per second>`: the first `<count>` bots read what the server sends at most that fast,
  `0` meaning not at all once they are logged in. They keep playing, like a client that cannot keep up.
- `SERVER_DOCKER_ARGS`: extra `docker run` arguments for the server container. Loopback sockets have large buffers
  that hide a client that reads slowly; to see the server queue up data, make them small:

      SERVER_DOCKER_ARGS="--sysctl net.ipv4.tcp_wmem='4096 16384 65536' --sysctl net.ipv4.tcp_rmem='4096 16384 65536'" \
        LOADBOT_SLOW=100:1000 tests/load/run.sh --src <tree> --mode release --perf --recorded

## Comparing revisions

    tests/load/compare.sh <output dir> <rounds> <name>=<tree>... [-- <bot options>]

runs every tree `<rounds>` times with `--mode release --perf --recorded` and 2000 monsters, in a different order each
round, then prints, for each tree against the first one, the difference in dispatcher lag, CPU time and memory with a
95% confidence interval. The first 80 seconds after the first login are skipped. Builds go to `<tree>-build`. Expect
a few percent of noise in CPU time; three rounds or more are needed to tell small differences apart.

## What is real and what is not

Real: every bot is a TCP connection that speaks the game protocol (RSA login with a session token, XTEA, checksums)
and sends the packets a client sends. All actions go through `ProtocolGame::parsePacket`. Each bot comes from its own
address, announced with a PROXY protocol header on a loopback connection, so the server's per-address connection
limit applies per bot and not to the whole test. The server runs the stock configuration and data pack.

Not real:

- The bots do not parse what the server sends, except for one thing. To know where they are and what is around
  them they send a custom packet (`0x3C`) that `server/loadtest.lua` answers with a text message. That handler is
  extra Lua work that a real server does not do, about one call per bot every three seconds.
- `server/loadtest.lua` also moves most bots from the temple to a monster spawn at login, gives each a starter kit,
  and on timers kills a random bot, spawns monsters next to bots, drops items, teleports bots, saves and cleans.
- Bots act at random, or with `--recorded` in learned sequences but without a goal. They do not chase loot, use houses
  or the market; only `--recorded` bots cast spells.
- Bots announce a trade or a party invitation to the other bot in a private message so that it can respond.

## Reading the report

- **census** (prepared trees only): every 30 seconds the server walks everything that owns items or creatures and
  compares that with what is alive. *Unreachable* objects are alive but owned by nothing: leaks. The run fails if
  there are any at the end. This works while the world is changing, so no baseline comparison is needed.
  *Removed but still referenced* creatures are dead monsters and logged-out players that a spawn, a target list or a
  connection still points to. They are expected to come and go; a figure that only grows is worth a look.
- **AddressSanitizer**: any report fails the run. The log has the stack traces.
- **dispatcher lag**: by how much a one-second server timer was late, the worst value per five seconds. Under
  AddressSanitizer the server is several times slower than a release build; use `--mode release` for timing.
- **lost** sessions: the connection closed or the bot got no answer for a while. Deaths end up here.

`out/<time>/` keeps `server.log`, `bots.log`, `bots.json` and `report.txt`.

## Files

| | |
|---|---|
| `run.sh`, `prepare.sh` | entry points |
| `instrument.py` | adds object tracking, `Game.getLiveObjects()` and `Game.getCensus()` to a tree |
| `seed.py` | SQL for the accounts, characters and sessions |
| `bot/proto.py` | framing, XTEA, login and the client packets |
| `bot/bot.py` | what a player does |
| `bot/habits.py`, `profile/` | the recorded behaviour and how it was made |
| `bot/main.py` | worker processes, ramp-up, statistics |
| `server/loadtest.lua` | state query, starter kit, chaos, statistics; inactive without `LOADTEST=1` |
| `server/config.load.lua` | appended to `config.lua.dist` |
| `server/perfmon.c` | memory and CPU sampling for `--perf` |
| `server/build.sh`, `server/start.sh` | run inside the container |
| `compare.sh`, `compare.py` | several revisions side by side |
| `report.py` | turns the logs into the report and the exit code |

`LOADBOT_DEBUG=1` makes the bots print every packet they receive; use it with one or two players.
