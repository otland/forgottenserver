"""Plays back the habits that profile/mine.py learned from recordings: which action follows which, and when."""
import json

import proto

SPELLS = [  # by vocation: sorcerer, druid, paladin, knight
    ["exura gran", "exori vis", "exori frigo", "exura", "utani hur"],
    ["exura gran", "exori frigo", "exori vis", "exura", "utani hur"],
    ["exura san", "exori san", "exura gran", "utani hur"],
    ["exura ico", "exori", "exori hur", "utani hur"],
]
HOTKEY = proto.pos(0xFFFF, 0, 0)  # the server looks the item up in the player's backpack
SUDDEN_DEATH, ULTIMATE_HEALING, MANA_POTION = 3155, 3160, 268  # client ids


def load(path):
    with open(path) as file:
        profile = json.load(file)
    for mode in profile["modes"].values():
        mode["next"] = {previous: (list(following), list(following.values()))
                        for previous, following in mode["next"].items() if following}
    return profile


class Habits:
    """The sequence of actions of one player."""

    def __init__(self, profile, rng):
        self.profile = profile
        self.rng = rng
        self.mode = rng.choices(list(profile["modes"]), [mode["share"] for mode in profile["modes"].values()])[0]
        self.left = self.stay()
        self.action = "step"

    def stay(self):
        return self.rng.expovariate(1 / self.profile["modes"][self.mode]["seconds"])

    def next(self):
        """(seconds to wait, action)"""
        if self.left <= 0:
            self.mode = "calm" if self.mode == "fight" else "fight"
            self.left = self.stay()
        mode = self.profile["modes"][self.mode]
        previous = self.action if self.action in mode["next"] else "step"
        self.action = self.rng.choices(*mode["next"][previous])[0]
        delay = self.rng.choice(mode["delay"]["%s>%s" % (previous, self.action)]) / 1000
        self.left -= delay
        return delay, self.action


def perform(bot, habits, action):
    """Payloads for `action` of `bot`, or None if its general repertoire (Bot.handle_item etc.) should be used."""
    rng = bot.rng
    if action == "step":
        if bot.heading is None or rng.random() > habits.profile["straight"]:
            bot.heading = rng.choice(list(proto.WALK))
        payloads = [proto.p_walk(bot.heading)]
        # recordings do not show whom a player attacks, so pick a monster whenever there is none
        monsters = [creature[0] for creature in bot.nearby("m")]
        if habits.mode == "fight" and monsters and bot.target not in monsters:
            bot.target = rng.choice(monsters)
            payloads.append(proto.p_attack(bot.target))
        return payloads
    if action == "turn":
        return [proto.p_turn(rng.randrange(4))]
    if action == "spell":
        return [proto.p_say(rng.choice(SPELLS[(bot.index + 1) % 4]))]
    if action == "potion":
        return [proto.p_use_on_creature(HOTKEY, MANA_POTION, 0, bot.id)]
    if action == "rune":
        monsters = [creature[0] for creature in bot.nearby("m")]
        if monsters:
            target = bot.target if bot.target in monsters else rng.choice(monsters)
            return [proto.p_use_on_creature(HOTKEY, SUDDEN_DEATH, 0, target)]
        return [proto.p_use_on_creature(HOTKEY, ULTIMATE_HEALING, 0, bot.id)]
    if action == "npc_trade":
        return [proto.p_say("hi"), proto.p_say("trade")]
    return None
