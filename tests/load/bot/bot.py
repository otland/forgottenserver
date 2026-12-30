"""One simulated player: logs in, plays for a while, leaves in one of several ways, comes back."""
import asyncio
import os
import random
import re
import struct

import habits as habits_of
import proto

STATE = re.compile(rb'<<LTS\|([^>]*)>>')
PEER = re.compile(rb'<<LTP\|(\w+)\|(\d+)>>')

DEBUG = bool(os.environ.get('LOADBOT_DEBUG'))

# LOADBOT_SLOW=<count>:<bytes per second>: the first <count> bots read at most that fast, 0 is not at all. They still
# play, like a client that cannot keep up with what the server sends.
_slow = os.environ.get('LOADBOT_SLOW', '')
SLOW_COUNT, SLOW_RATE = (int(part) for part in _slow.split(':')) if _slow else (0, 0)

CHAT = ["hi", "anyone selling a sword?", "lol", "where is the depot", "brb", "need a healer", "exiva", "ty",
        "buying gold", "nice loot", "party?", "which way to the dragons", "afk", "gz", "run!"]


class Stats:
    FIELDS = ("logins", "login_failures", "sessions", "logouts", "drops", "relogs", "lost", "actions", "queries",
              "replies", "bytes_in", "packets_in", "trades", "parties", "deaths", "stale")

    def __init__(self):
        for field in self.FIELDS:
            setattr(self, field, 0)
        self.online = 0
        self.actions_by_kind = {}

    def count(self, kind):
        self.actions += 1
        self.actions_by_kind[kind] = self.actions_by_kind.get(kind, 0) + 1

    def as_dict(self):
        result = {field: getattr(self, field) for field in self.FIELDS}
        result["online"] = self.online
        result["by_kind"] = dict(self.actions_by_kind)
        return result


class Connection:
    """An open game connection of one character."""

    def __init__(self, bot):
        self.bot = bot
        self.reader = None
        self.writer = None
        self.xtea = None
        self.closed = False
        self.task = None

    async def open(self):
        bot = self.bot
        self.reader, self.writer = await asyncio.wait_for(asyncio.open_connection(bot.cfg.host, bot.cfg.port), 20)
        if bot.cfg.proxy:
            self.writer.write(proto.proxy_header(bot.ip, random.randint(1024, 65535)))
        self.writer.write(b'loadtest\n')
        length = struct.unpack('<H', await asyncio.wait_for(self.reader.readexactly(2), 20))[0]
        challenge = await asyncio.wait_for(self.reader.readexactly(length), 20)
        if len(challenge) < 12 or challenge[6] != 0x1F:
            raise ConnectionError("unexpected challenge")
        key = os.urandom(16)
        self.xtea = proto.Xtea(key)
        self.writer.write(proto.login_packet(bot.cfg.rsa, key, bot.token, bot.name, challenge))
        await self.writer.drain()
        self.task = asyncio.ensure_future(self._read())

    async def _read(self):
        bot = self.bot
        stats = bot.stats
        try:
            while True:
                length = struct.unpack('<H', await self.reader.readexactly(2))[0]
                body = await self.reader.readexactly(length)
                if bot.index < SLOW_COUNT and stats.logins and bot.id:
                    await asyncio.sleep((length + 2) / SLOW_RATE if SLOW_RATE else 3600)
                stats.bytes_in += length + 2
                stats.packets_in += 1
                payload = proto.unframe(self.xtea, body)
                if DEBUG:
                    print('RECV', length, None if payload is None else payload[:48].hex(), flush=True)
                if payload:
                    bot.on_payload(self, payload)
        except (asyncio.IncompleteReadError, ConnectionError, OSError):
            pass
        finally:
            self.closed = True

    def send(self, payload):
        if self.closed:
            return
        try:
            self.writer.write(proto.frame(self.xtea, payload))
        except (ConnectionError, OSError):
            self.closed = True

    def close(self):
        self.closed = True
        if self.task:
            self.task.cancel()
        if self.writer:
            try:
                self.writer.close()
            except (ConnectionError, OSError):
                pass


class Bot:
    def __init__(self, index, cfg, stats, rng):
        self.index = index
        self.cfg = cfg
        self.stats = stats
        self.rng = rng
        self.name = cfg.name_of(index)
        self.token = cfg.token_of(index)
        self.ip = (10, (index >> 16) & 0xFF, (index >> 8) & 0xFF, index & 0xFF)
        self.conn = None
        self.reset_state()

    def reset_state(self):
        self.id = 0
        self.pos = None
        self.hp = 0
        self.pz = False
        self.inventory = {}  # slot -> (sprite, count)
        self.backpack = []  # (index, sprite, count, is_container)
        self.creatures = []  # (id, kind, dx, dy, name)
        self.ground = []  # (x, y, z, sprite, stackpos, count, pickupable)
        self.replies = 0
        self.unanswered = 0
        self.container_open = False
        self.pending = []  # (due time, payload) answers to another bot's request
        self.heading = None
        self.target = None

    # --- incoming -------------------------------------------------------------------------------------------------

    def on_payload(self, conn, payload):
        if conn is not self.conn:
            return
        if b'<<LT' not in payload:
            return
        for match in STATE.finditer(payload):
            self.on_state(match.group(1).decode('latin-1'))
        for match in PEER.finditer(payload):
            self.on_peer(match.group(1).decode(), int(match.group(2)))

    def on_state(self, text):
        fields = text.split('|')
        if len(fields) < 8:
            return
        self.stats.replies += 1
        self.replies += 1
        self.unanswered = 0
        self.id = int(fields[0])
        self.pos = tuple(int(v) for v in fields[1].split(','))
        hp = int(fields[2])
        if hp <= 0 < self.hp:
            self.stats.deaths += 1
        self.hp = hp
        self.pz = fields[3] == '1'
        self.inventory = {}
        for part in filter(None, fields[4].split(',')):
            slot, sprite, count = (int(v) for v in part.split(':'))
            self.inventory[slot] = (sprite, count)
        self.backpack = [tuple(int(v) for v in part.split(':')) for part in filter(None, fields[5].split(','))]
        self.creatures = []
        for part in filter(None, fields[6].split(';')):
            cid, kind, dx, dy, name = part.split(':', 4)
            self.creatures.append((int(cid), kind, int(dx), int(dy), name))
        self.ground = [tuple(int(v) for v in part.split(',')) for part in filter(None, fields[7].split(';'))]

    def on_peer(self, kind, sender):
        """Another bot announced a trade or a party invitation in a private message; play along."""
        now = asyncio.get_event_loop().time()
        rng = self.rng
        if kind == 'trade':
            offer = self.pick_backpack_item()
            if offer:
                self.pending.append((now + rng.uniform(0.4, 1.0), proto.p_trade_request(*offer, sender)))
                self.pending.append((now + rng.uniform(1.2, 1.8), proto.p_trade_look(True, 0)))
                last = proto.p_trade_accept() if rng.random() < 0.7 else proto.p_trade_close()
                self.pending.append((now + rng.uniform(2.0, 3.0), last))
                self.stats.trades += 1
        elif kind == 'party':
            self.pending.append((now + rng.uniform(0.5, 1.5), proto.p_party_join(sender)))
            if rng.random() < 0.5:
                self.pending.append((now + rng.uniform(15, 40), proto.p_party_leave()))
            self.stats.parties += 1

    # --- behaviour ------------------------------------------------------------------------------------------------

    def pick_backpack_item(self):
        """(position, sprite, stackpos) of a random item in the backpack, which is opened as container 0."""
        if not self.backpack or proto.SLOT_BACKPACK not in self.inventory:
            return None
        index, sprite, _count, _container = self.rng.choice(self.backpack)
        return proto.container_pos(0, index), sprite, index

    def nearby(self, kind, reach=None):
        return [c for c in self.creatures if c[1] == kind and (reach is None or max(abs(c[2]), abs(c[3])) <= reach)]

    def adjacent(self):
        x, y, z = self.pos
        dx, dy = self.rng.choice(list(proto.STEP.values()))
        return proto.pos(x + dx, y + dy, z)

    # where the recorded actions are in the roll of act()
    ROLLS = {'say': (52, 60), 'look': (60, 62), 'open': (62, 66), 'close': (62, 66), 'move_item': (66, 83),
             'use_item': (83, 86), 'channel': (96.5, 98)}

    def act_as(self, habits, action):
        payloads = habits_of.perform(self, habits, action)
        if payloads is None:
            payloads = self.act(self.rng.uniform(*self.ROLLS[action]))[1]
        return action, payloads

    def act(self, roll=None):
        """Returns (kind, [payloads]) for the next thing this player does."""
        rng = self.rng
        if roll is None:
            roll = rng.random() * 100
        send = []

        if roll < 34:
            if rng.random() < 0.6:
                return 'walk', [proto.p_walk(rng.choice(list(proto.WALK)))]
            base = rng.choice(list(proto.AUTOWALK))
            path = [base if rng.random() < 0.7 else rng.choice(list(proto.AUTOWALK)) for _ in range(rng.randint(2, 9))]
            return 'autowalk', [proto.p_autowalk(path)]
        if roll < 38:
            return 'turn', [proto.p_turn(rng.randrange(4))]
        if roll < 50:
            monsters = self.nearby('m')
            if monsters:
                target = rng.choice(monsters)[0]
                if rng.random() < 0.15:
                    return 'follow', [proto.p_follow(target)]
                return 'attack', [proto.p_fight_modes(rng.randint(1, 3), rng.randint(0, 1), 1), proto.p_attack(target)]
            return 'walk', [proto.p_walk(rng.choice(list(proto.WALK)))]
        if roll < 52:
            players = self.nearby('p')
            if players and rng.random() < self.cfg.pvp:
                return 'attack_player', [proto.p_fight_modes(1, 1, 0), proto.p_attack(rng.choice(players)[0])]
            return 'cancel', [proto.p_cancel_attack()]
        if roll < 60:
            text = rng.choice(CHAT)
            kind = rng.random()
            if kind < 0.7:
                return 'say', [proto.p_say(text)]
            if kind < 0.8:
                return 'whisper', [proto.p_whisper(text)]
            if kind < 0.85:
                return 'yell', [proto.p_yell(text.upper())]
            return 'private', [proto.p_private(self.cfg.name_of(rng.randrange(self.cfg.players)), text)]
        if roll < 62:
            creatures = self.creatures
            if creatures:
                return 'look_creature', [proto.p_look_creature(rng.choice(creatures)[0])]
            return 'turn', [proto.p_turn(rng.randrange(4))]

        # everything below needs to know what the player carries
        backpack = self.inventory.get(proto.SLOT_BACKPACK)
        if roll < 66:
            if backpack:
                if self.container_open and rng.random() < 0.3:
                    self.container_open = False
                    return 'close_container', [proto.p_close_container(0)]
                self.container_open = True
                return 'open_backpack', [proto.p_use(proto.slot_pos(proto.SLOT_BACKPACK), backpack[0], 0, 0)]
            return 'turn', [proto.p_turn(rng.randrange(4))]
        if roll < 72:
            item = self.pick_backpack_item()
            if item:
                at, sprite, stackpos = item
                count = rng.choice((1, 1, 5, 100))
                return 'drop', [proto.p_throw(at, sprite, stackpos, self.adjacent(), count)]
            return 'turn', [proto.p_turn(rng.randrange(4))]
        if roll < 79:
            pickable = [g for g in self.ground if g[6]]
            if pickable and backpack:
                x, y, z, sprite, stackpos, count, _ = rng.choice(pickable)
                target = proto.slot_pos(proto.SLOT_BACKPACK) if rng.random() < 0.7 else proto.container_pos(0, 0)
                return 'pickup', [proto.p_throw(proto.pos(x, y, z), sprite, stackpos, target, min(count, 100))]
            return 'walk', [proto.p_walk(rng.choice(list(proto.WALK)))]
        if roll < 83:
            if self.ground:
                x, y, z, sprite, stackpos, count, _ = rng.choice(self.ground)
                return 'push', [proto.p_throw(proto.pos(x, y, z), sprite, stackpos, self.adjacent(), min(count, 100))]
            return 'turn', [proto.p_turn(rng.randrange(4))]
        if roll < 86:
            item = self.pick_backpack_item()
            if item:
                at, sprite, stackpos = item
                kind = rng.random()
                if kind < 0.4:  # split a stack or reorder inside the backpack
                    return 'shuffle', [proto.p_throw(at, sprite, stackpos, proto.container_pos(0, rng.randrange(8)),
                                                     rng.choice((1, 3, 100)))]
                if kind < 0.7:  # eat, light a torch, open a nested container in a second window
                    return 'use', [proto.p_use(at, sprite, stackpos, 1)]
                if kind < 0.85:
                    return 'look', [proto.p_look(at, sprite, stackpos)]
                return 'use_on', [proto.p_use_on(at, sprite, stackpos, self.adjacent(), 0, 0)]
            return 'turn', [proto.p_turn(rng.randrange(4))]
        if roll < 88:
            hands = [(slot, self.inventory[slot]) for slot in (5, 6, 4) if slot in self.inventory]
            if hands and backpack:
                slot, (sprite, _count) = rng.choice(hands)
                if rng.random() < 0.5:
                    return 'unequip', [proto.p_throw(proto.slot_pos(slot), sprite, 0,
                                                     proto.slot_pos(proto.SLOT_BACKPACK), 1)]
                return 'equip', [proto.p_equip(sprite)]
            item = self.pick_backpack_item()
            if item:
                return 'equip', [proto.p_equip(item[1])]
            return 'turn', [proto.p_turn(rng.randrange(4))]
        if roll < 90:
            return 'browse_field', [proto.p_browse_field(self.adjacent()), proto.p_seek_container(0, 0)]
        if roll < 93:
            partners = self.nearby('p', 2)
            offer = self.pick_backpack_item()
            if partners and offer:
                partner = rng.choice(partners)
                self.stats.trades += 1
                now = asyncio.get_event_loop().time()
                last = proto.p_trade_accept() if rng.random() < 0.7 else proto.p_trade_close()
                self.pending.append((now + rng.uniform(2.5, 3.5), last))
                return 'trade', [proto.p_private(partner[4], '<<LTP|trade|%d>>' % self.id),
                                 proto.p_trade_request(*offer, partner[0])]
            return 'say', [proto.p_say(rng.choice(CHAT))]
        if roll < 95:
            partners = self.nearby('p')
            if partners:
                partner = rng.choice(partners)
                self.stats.parties += 1
                return 'party', [proto.p_private(partner[4], '<<LTP|party|%d>>' % self.id),
                                 proto.p_party_invite(partner[0]), proto.p_party_shared_exp(True)]
            return 'party_leave', [proto.p_party_leave()]
        if roll < 96.5:
            return 'outfit', [proto.p_request_outfit(),
                              proto.p_set_outfit(rng.choice((128, 129, 130, 131, 136, 137, 138, 139)),
                                                 rng.randrange(133), rng.randrange(133), rng.randrange(133),
                                                 rng.randrange(133))]
        if roll < 98:
            channel = rng.choice((3, 5, 6, 7))  # world chat, trade, help; an unknown id is refused
            return 'channel', [proto.p_request_channels(), proto.p_open_channel(channel),
                               proto.p_channel(channel, rng.choice(CHAT))]
        if roll < 99:
            return 'vip', [proto.p_vip_add(self.cfg.name_of(rng.randrange(self.cfg.players)))]
        send.append(proto.p_stop_walk())
        return 'stop', send

    # --- life cycle -----------------------------------------------------------------------------------------------

    async def login(self):
        conn = Connection(self)
        try:
            await conn.open()
        except (asyncio.TimeoutError, asyncio.IncompleteReadError, ConnectionError, OSError):
            conn.close()
            self.stats.login_failures += 1
            return None
        return conn

    async def play(self, conn, seconds, stop):
        """Plays on `conn` for `seconds`. Returns False if the connection died or the server stopped answering."""
        loop = asyncio.get_event_loop()
        rng = self.rng
        cfg = self.cfg
        end = loop.time() + seconds
        next_query = 0
        next_ping = loop.time() + 10
        habits = habits_of.Habits(cfg.habits, rng) if cfg.habits else None
        next_action = loop.time()
        planned = None
        while loop.time() < end and not stop.is_set():
            if conn.closed:
                return False
            now = loop.time()
            if now >= next_query:
                if self.unanswered >= 6:
                    self.stats.stale += 1
                    return False
                conn.send(proto.p_oracle())
                self.stats.queries += 1
                self.unanswered += 1
                next_query = now + rng.uniform(0.7, 1.3) * cfg.query_interval
            if now >= next_ping:
                conn.send(proto.p_ping())
                next_ping = now + 10
            if self.pending:
                due = [entry for entry in self.pending if entry[0] <= now]
                self.pending = [entry for entry in self.pending if entry[0] > now]
                for _when, payload in due:
                    conn.send(payload)
            if habits and not (self.replies and self.pos):
                next_action = now
            elif habits:
                while next_action <= now:
                    if planned:
                        kind, payloads = self.act_as(habits, planned)
                        self.stats.count(kind)
                        for payload in payloads:
                            conn.send(payload)
                    delay, planned = habits.next()
                    next_action += delay
            elif self.replies and self.pos:
                kind, payloads = self.act()
                self.stats.count(kind)
                for payload in payloads:
                    conn.send(payload)
            try:
                await conn.writer.drain()
            except (ConnectionError, OSError):
                return False
            if habits:
                await asyncio.sleep(min(1, max(0.02, next_action - loop.time())))
            else:
                await asyncio.sleep(rng.uniform(0.5, 1.5) * cfg.think)
        return not conn.closed

    async def run(self, start_delay, stop):
        rng = self.rng
        cfg = self.cfg
        stats = self.stats
        await asyncio.sleep(start_delay)
        while not stop.is_set():
            self.reset_state()
            conn = await self.login()
            if not conn:
                await asyncio.sleep(rng.uniform(3, 8))
                continue
            self.conn = conn
            stats.logins += 1
            stats.online += 1
            try:
                alive = await self.play(conn, rng.expovariate(1 / cfg.session), stop)
                if alive and not stop.is_set() and rng.random() < cfg.relog:
                    # log in again while the first connection is still open; the server replaces the old client
                    second = await self.login()
                    if second:
                        stats.relogs += 1
                        self.conn = second
                        conn.close()
                        conn = second
                        alive = await self.play(conn, rng.expovariate(1 / cfg.session), stop)
                stats.sessions += 1
                if not alive:
                    stats.lost += 1
                elif not stop.is_set() and rng.random() < cfg.drop:
                    stats.drops += 1  # vanish without a word, the character stays in the game for a while
                else:
                    conn.send(proto.p_cancel_attack())
                    conn.send(proto.p_logout())
                    stats.logouts += 1
                    try:
                        await conn.writer.drain()
                    except (ConnectionError, OSError):
                        pass
                    await asyncio.sleep(1)
            finally:
                stats.online -= 1
                conn.close()
                self.conn = None
            if not stop.is_set():
                await asyncio.sleep(rng.uniform(0.5, 1.5) * cfg.pause)
