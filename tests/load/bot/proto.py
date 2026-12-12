"""Wire protocol of the game server as far as the load bots need it: framing, XTEA, login and client packets."""
import base64
import os
import struct
import zlib

import numpy as np

PROXY_SIGNATURE = bytes([0x0D, 0x0A, 0x0D, 0x0A, 0x00, 0x0D, 0x0A, 0x51, 0x55, 0x49, 0x54, 0x0A])
_DELTA = 0x9E3779B9
_M = 0xFFFFFFFF


def proxy_header(source_ip, source_port):
    """PROXY protocol v2 header announcing an IPv4 client; the server trusts it from loopback peers only."""
    addresses = bytes(source_ip) + bytes([127, 0, 0, 1]) + struct.pack('>HH', source_port, 7172)
    return PROXY_SIGNATURE + b'\x21\x11' + struct.pack('>H', len(addresses)) + addresses


class Xtea:
    def __init__(self, key):
        k = struct.unpack('<4I', key)
        self.rk = []
        total = 0
        for _ in range(32):
            self.rk.append((total + k[total & 3]) & _M)
            total = (total + _DELTA) & _M
            self.rk.append((total + k[(total >> 11) & 3]) & _M)
        self.np_rk = [np.uint32(x) for x in self.rk]

    def encrypt(self, data):
        rk = self.rk
        out = bytearray()
        for off in range(0, len(data), 8):
            left, right = struct.unpack_from('<2I', data, off)
            for i in range(0, 64, 2):
                left = (left + ((((right << 4) ^ (right >> 5)) + right) ^ rk[i])) & _M
                right = (right + ((((left << 4) ^ (left >> 5)) + left) ^ rk[i + 1])) & _M
            out += struct.pack('<2I', left, right)
        return bytes(out)

    def decrypt(self, data):
        if len(data) > 96:
            return self._decrypt_blocks(data)
        rk = self.rk
        out = bytearray()
        for off in range(0, len(data), 8):
            left, right = struct.unpack_from('<2I', data, off)
            for i in range(62, -2, -2):
                right = (right - ((((left << 4) ^ (left >> 5)) + left) ^ rk[i + 1])) & _M
                left = (left - ((((right << 4) ^ (right >> 5)) + right) ^ rk[i])) & _M
            out += struct.pack('<2I', left, right)
        return bytes(out)

    def _decrypt_blocks(self, data):
        # the blocks are independent, so all of them go through each round together
        words = np.frombuffer(data, dtype='<u4').reshape(-1, 2)
        left = words[:, 0].copy()
        right = words[:, 1].copy()
        rk = self.np_rk
        four, five = np.uint32(4), np.uint32(5)
        for i in range(62, -2, -2):
            right -= (((left << four) ^ (left >> five)) + left) ^ rk[i + 1]
            left -= (((right << four) ^ (right >> five)) + right) ^ rk[i]
        out = np.empty(words.shape, dtype='<u4')
        out[:, 0] = left
        out[:, 1] = right
        return out.tobytes()


def tstr(text):
    raw = text.encode('latin-1', 'replace') if isinstance(text, str) else text
    return struct.pack('<H', len(raw)) + raw


def login_packet(rsa_public, xtea_key, token, name, challenge):
    """First packet of a game connection. `challenge` is the body of the server's challenge message."""
    timestamp, random_byte = struct.unpack('<IB', challenge[7:12])
    plain = b'\x00' + xtea_key + b'\x00' + tstr(base64.b64encode(token)) + tstr(name) + struct.pack(
        '<IB', timestamp, random_byte)
    plain = plain.ljust(128, b'\x00')
    encrypted = pow(int.from_bytes(plain, 'big'), rsa_public.e, rsa_public.n).to_bytes(128, 'big')
    payload = b'\x0a' + struct.pack('<HHI', 2, 1310, 1310) + tstr('13.10') + b'\x00\x00\x00' + encrypted
    packet = struct.pack('<I', zlib.adler32(payload)) + payload
    return struct.pack('<H', len(packet)) + packet


def frame(xtea, payload):
    body = struct.pack('<H', len(payload)) + payload
    if len(body) % 8:
        body += os.urandom(8 - len(body) % 8)
    encrypted = xtea.encrypt(body)
    return struct.pack('<HI', len(encrypted) + 4, zlib.adler32(encrypted)) + encrypted


def unframe(xtea, body):
    """Decrypts one server message (without its two length bytes). Returns the payload or None."""
    encrypted = body[4:]
    if not encrypted or len(encrypted) % 8:
        return None
    plain = xtea.decrypt(encrypted)
    length = struct.unpack_from('<H', plain)[0]
    if length + 2 > len(plain):
        return None
    return plain[2:2 + length]


# --- client packets -------------------------------------------------------------------------------------------------

ORACLE_OPCODE = 0x3C  # handled by server/loadtest.lua, not a real client packet

WALK = {'n': 0x65, 'e': 0x66, 's': 0x67, 'w': 0x68, 'ne': 0x6A, 'se': 0x6B, 'sw': 0x6C, 'nw': 0x6D}
AUTOWALK = {'e': 1, 'ne': 2, 'n': 3, 'nw': 4, 'w': 5, 'sw': 6, 's': 7, 'se': 8}
STEP = {'n': (0, -1), 'e': (1, 0), 's': (0, 1), 'w': (-1, 0), 'ne': (1, -1), 'se': (1, 1), 'sw': (-1, 1),
        'nw': (-1, -1)}

SLOT_BACKPACK = 3


def pos(x, y, z):
    return struct.pack('<HHB', x, y, z)


def slot_pos(slot):
    return pos(0xFFFF, slot, 0)


def container_pos(cid, index):
    return pos(0xFFFF, 0x40 | cid, index)


def p_oracle():
    return bytes([ORACLE_OPCODE])


def p_ping():
    return b'\x1e'


def p_logout():
    return b'\x14'


def p_walk(direction):
    return bytes([WALK[direction]])


def p_autowalk(directions):
    return bytes([0x64, len(directions)] + [AUTOWALK[d] for d in directions])


def p_stop_walk():
    return b'\x69'


def p_turn(index):
    return bytes([0x6F + index])


def p_say(text):
    return b'\x96\x01' + tstr(text)


def p_whisper(text):
    return b'\x96\x02' + tstr(text)


def p_yell(text):
    return b'\x96\x03' + tstr(text)


def p_private(receiver, text):
    return b'\x96\x05' + tstr(receiver) + tstr(text)


def p_channel(channel, text):
    return b'\x96\x07' + struct.pack('<H', channel) + tstr(text)


def p_request_channels():
    return b'\x97'


def p_open_channel(channel):
    return b'\x98' + struct.pack('<H', channel)


def p_close_channel(channel):
    return b'\x99' + struct.pack('<H', channel)


def p_fight_modes(fight, chase, secure):
    return bytes([0xA0, fight, chase, secure, 0])


def p_attack(creature):
    return b'\xa1' + struct.pack('<II', creature, creature)


def p_follow(creature):
    return b'\xa2' + struct.pack('<II', creature, creature)


def p_cancel_attack():
    return b'\xbe'


def p_throw(from_pos, sprite, stackpos, to_pos, count):
    return b'\x78' + from_pos + struct.pack('<HB', sprite, stackpos) + to_pos + bytes([count])


def p_use(at, sprite, stackpos, index):
    return b'\x82' + at + struct.pack('<HBB', sprite, stackpos, index)


def p_use_on(from_pos, sprite, stackpos, to_pos, to_sprite, to_stackpos):
    return b'\x83' + from_pos + struct.pack('<HB', sprite, stackpos) + to_pos + struct.pack('<HB', to_sprite,
                                                                                                to_stackpos)


def p_use_on_creature(from_pos, sprite, stackpos, creature):
    return b'\x84' + from_pos + struct.pack('<HBI', sprite, stackpos, creature)


def p_rotate(at, sprite, stackpos):
    return b'\x85' + at + struct.pack('<HB', sprite, stackpos)


def p_close_container(cid):
    return bytes([0x87, cid])


def p_container_up(cid):
    return bytes([0x88, cid])


def p_look(at, sprite, stackpos):
    return b'\x8c' + at + struct.pack('<HB', sprite, stackpos)


def p_look_creature(creature):
    return b'\x8d' + struct.pack('<I', creature)


def p_browse_field(at):
    return b'\xcb' + at


def p_seek_container(cid, index):
    return b'\xcc' + struct.pack('<BH', cid, index)


def p_equip(sprite):
    return b'\x77' + struct.pack('<HB', sprite, 0)


def p_trade_request(at, sprite, stackpos, player):
    return b'\x7d' + at + struct.pack('<HBI', sprite, stackpos, player)


def p_trade_look(counter_offer, index):
    return bytes([0x7E, 1 if counter_offer else 0, index])


def p_trade_accept():
    return b'\x7f'


def p_trade_close():
    return b'\x80'


def p_party_invite(player):
    return b'\xa3' + struct.pack('<I', player)


def p_party_join(leader):
    return b'\xa4' + struct.pack('<I', leader)


def p_party_leave():
    return b'\xa7'


def p_party_shared_exp(active):
    return bytes([0xA8, 1 if active else 0])


def p_request_outfit():
    return b'\xd2'


def p_set_outfit(look_type, head, body, legs, feet):
    return b'\xd3\x00' + struct.pack('<H5B', look_type, head, body, legs, feet, 0) + struct.pack(
        '<H4BHB', 0, 0, 0, 0, 0, 0, 0)


def p_vip_add(name):
    return b'\xdc' + tstr(name)
