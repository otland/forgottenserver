# Player behaviour learned from recordings

`players.json` describes what 1027 recordings of Tibia 8.40 to 8.61 (455 hours) show people doing: which action follows
which, after what delay, separately for fights and calm moments. `run.sh --recorded` makes the bots act like that.

It has counts and timings only. The recordings contain other people's names and conversations, so they and everything
else that is downloaded stay out of the repository.

## Making it again

In an empty work directory:

1. Build `miner` from <https://github.com/tibiacast/tibiarc> (AGPL, used as a separate program) into `tibiarc/build/`.
   Clone without submodules: the only one is a recording collection of about 10 GB.
2. Put recordings into `rec/<version>/`, for example `rec/8.40/`, from the `tibia-recordings-<version>` items on
   archive.org.
3. Put `Tibia.dat`, `Tibia.spr` and `Tibia.pic` into `data/<version without dot>/`. The `.pic` only has to parse.
4. `python3 -I mine.py <work dir> players.json`

Recordings are untrusted files: run this in a container without network access.

## Limits

- A recording holds what the server sent. Actions are inferred from their results, so a step into a wall, or a spell
  that was refused, is not seen. Potions and runes used by hotkey are seen even if the server then refused them.
- People recorded their best hunts and fights, not an evening at the depot. Three quarters of the time is fighting.
- 8.x players had no market, quickloot, or the other things that came later.
- Whom to attack, where to walk and what to say are not learned. Bots walk in a random direction and keep it as often
  as the recorded players did.
