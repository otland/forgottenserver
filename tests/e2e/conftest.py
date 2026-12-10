import hashlib
import itertools
import os
import re
import string
import time

import pytest

from harness.client import Client
from harness.server import Server, exited, quote

OUT = os.environ.get("E2E_OUT", "/out")
CTL = os.environ.get("E2E_CTL", "/ctl")
numbers = itertools.count(1)


class Character:
    """A fresh account with one character. lastlogin is set, or the first-login outfit window would open."""

    def __init__(self, server, position, **fields):
        number = next(numbers)
        letters = string.ascii_lowercase
        self.name = fields.pop("name", "Tester " + (letters[number // 26 % 26] + letters[number % 26]).capitalize())
        self.email, self.password = "e2e%d@example.invalid" % number, "secret%d" % number
        self.server = server
        row = dict(level=100, experience=15694800, vocation=1, health=1000, healthmax=1000, mana=1000, manamax=1000,
                   cap=2000, town_id=1, looktype=128, maglevel=80, sex=1, lastlogin=1, conditions="", posx=position[0],
                   posy=position[1], posz=position[2])
        row.update(fields)
        server.lua("""
            local function sql(q) assert(db.query(q), q) end
            sql(%s) local account = db.lastInsertId() sql((%s):format(account))""" % (
            quote("INSERT INTO accounts (name, password, email, premium_ends_at) VALUES ('e2e%d', '%s', '%s', 4000000000)"
                  % (number, hashlib.sha1(self.password.encode()).hexdigest(), self.email)),
            quote("INSERT INTO players (name, account_id, %s) VALUES ('%s', %%d, %s)"
                  % (", ".join(row), self.name, ", ".join("'%s'" % value for value in row.values())))))

    @property
    def state(self):
        return self.server.player(self.name)

    def lua(self, source):
        """Runs a chunk on the server with this character as 'player'."""
        return self.server.lua("local player = assert(Player(%s), 'not online') %s" % (quote(self.name), source))

    def give(self, item, count=1, slot=None):
        return self.lua("local t = ItemType(%s) assert(player:addItem(t:getId(), %d, false, 1%s)) return t:getClientId()"
                        % (quote(item), count, ", %d" % slot if slot else ""))


@pytest.fixture(scope="session")
def server():
    server = Server(CTL)
    server.lua("return true", timeout=30)
    return server


# Errors of the client that have nothing to do with the server under test.
KNOWN_CLIENT_ERRORS = re.compile(r"game_forge\.lua:18:|^Lua function callback failed: LUA ERROR:$")


def problems(path, offset):
    """Errors that the server or a client logged after the offset."""
    if not os.path.exists(path):
        return []
    with open(path, errors="replace") as file:
        file.seek(offset)
        text = re.sub(r"\x1b\[[0-9;]*m|\x1b?\[m", "", file.read())
    if "server" in path:
        found = re.findall(r"^\S*(?: \S+)*?\. ?(\S+\.lua:\d+: .*)$|^(\S+\.lua:\d+: .*)$|^(SUMMARY: AddressSanitizer.*)$", text, re.M)
        lines = ["".join(groups) for groups in found]
        return lines or (["Lua Script Error, see server.log"] if "Lua Script Error" in text else [])
    return [line for line in re.findall(r"\[error\] (.*)", text) if not KNOWN_CLIENT_ERRORS.search(line.strip())]


def server_log_tail(lines=20):
    try:
        with open(os.path.join(OUT, "server.log"), errors="replace") as file:
            return "".join(file.readlines()[-lines:])
    except FileNotFoundError:
        return ""


@pytest.fixture(autouse=True)
def server_alive():
    """Stops the run once the server has ended: every later test would only wait for it."""
    code = exited(CTL)
    if code is not None:
        time.sleep(0.5)  # the end of the log comes through docker
        pytest.exit("the server ended with exit code %d, the last lines of server.log:\n%s"
                    % (code, server_log_tail()), returncode=1)


@pytest.fixture(autouse=True)
def no_errors(request):
    """Fails a test during which the server logged a Lua or AddressSanitizer error, or a client logged an error, such
    as a packet it could not parse."""
    logs = [os.path.join(OUT, name) for name in ("server.log", "client1.log", "client2.log")]
    offsets = [os.path.getsize(path) if os.path.exists(path) else 0 for path in logs]
    yield
    time.sleep(0.3)  # the log comes through docker
    found = ["%s: %s" % (os.path.basename(path), line) for path, offset in zip(logs, offsets)
             for line in problems(path, offset)]
    assert not found, "errors logged during the test:\n" + "\n".join(sorted(set(found)))


@pytest.fixture(scope="session")
def pool():
    clients = []
    yield clients
    for client in clients:
        client.close()


@pytest.fixture
def clients(pool, request):
    """clients(2) gives two running clients, not logged in. They are reused between tests."""
    used = []

    def get(count):
        for index in range(count):
            if index == len(pool):
                pool.append(Client(index + 1, out=OUT))
            elif pool[index].process.poll() is not None:
                pool[index].close()
                pool[index] = Client(index + 1, out=OUT)
            used.append(pool[index])
        return used

    yield get
    for client in used:
        if getattr(request.node, "failed", False):
            name = os.path.join(OUT, "%s-client%d" % (re.sub(r"\W+", "_", request.node.name), client.number))
            client.screenshot(name + ".png")
            try:
                with open(name + ".txt", "w") as file:
                    file.write(client.lua("return T.dump()", 5))
            except Exception:
                pass
        assert client.process.poll() is None, "client %d died, see its log" % client.number
        client.logout()


@pytest.fixture
def arena(server):
    """The centre of an empty, walled lawn that no other test uses."""
    centre = (2000 + 40 * next(numbers), 2000, 7)
    assert server.call("E2E.arena", *centre)
    return centre


@pytest.fixture
def character(server, arena):
    """character(dx, dy, **columns) creates a character at an offset from the centre of the arena."""
    def create(dx=0, dy=0, **fields):
        return Character(server, (arena[0] + dx, arena[1] + dy, arena[2]), **fields)
    return create


@pytest.fixture
def player(clients, character):
    """One logged-in character: (client, character)."""
    someone = character()
    client = clients(1)[0]
    client.login(someone)
    return client, someone


@pytest.fixture
def two_players(clients, character):
    people = [character(0, 0), character(1, 0)]
    both = list(clients(2))
    for client, someone in zip(both, people):
        client.login(someone)
    return list(zip(both, people))


@pytest.hookimpl(hookwrapper=True)
def pytest_runtest_makereport(item, call):
    report = (yield).get_result()
    if report.failed:
        item.failed = True
