"""Runs Lua on the server under test, through files in a shared directory (see server/e2e.lua)."""
import json
import os
import time


class ServerError(AssertionError):
    pass


class ServerDied(ServerError):
    pass


def exited(directory):
    """The exit code of the server if it ended, from server/start.sh, or None."""
    try:
        with open(os.path.join(directory, "exited")) as file:
            return int(file.read().strip() or -1)
    except FileNotFoundError:
        return None


def quote(value):
    """A Python value as Lua source."""
    if value is None:
        return "nil"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, (list, tuple)):
        return "{%s}" % ", ".join(quote(entry) for entry in value)
    if isinstance(value, dict):
        return "{%s}" % ", ".join("[%s] = %s" % (quote(key), quote(entry)) for key, entry in value.items())
    return '"%s"' % "".join(c if c.isalnum() or c in " _-.,:;!?@/()[]<>" and ord(c) < 128 else "\\%03d" % ord(c)
                            for c in str(value))


class Server:
    def __init__(self, directory):
        self.directory = directory
        self.count = 0

    def lua(self, source, timeout=60):
        self.count += 1
        path = os.path.join(self.directory, str(self.count))
        with open(path + ".tmp-lua", "w") as file:
            file.write(source)
        os.rename(path + ".tmp-lua", path + ".lua")
        deadline = time.time() + timeout
        while not os.path.exists(path + ".json"):
            code = exited(self.directory)
            if code is not None:
                raise ServerDied("the server ended with exit code %d, see server.log" % code)
            if time.time() > deadline:
                raise ServerError("no answer from the server to: " + source)
            time.sleep(0.01)
        with open(path + ".json") as file:
            answer = json.load(file)
        if not answer["ok"]:
            raise ServerError("%s\nin: %s" % (answer.get("result"), source))
        return answer.get("result")

    def call(self, function, *args):
        return self.lua("return %s(%s)" % (function, ", ".join(quote(arg) for arg in args)))

    def wait(self, source, timeout=10):
        """Repeats the chunk until it returns something true."""
        deadline = time.time() + timeout
        while True:
            result = self.lua(source)
            if result:
                return result
            if time.time() > deadline:
                raise ServerError("condition not met in %ss: %s" % (timeout, source))
            time.sleep(0.05)

    def player(self, name):
        return self.call("E2E.player", name)

    def ground(self, x, y, z):
        return self.call("E2E.ground", x, y, z) or []

    def item(self, name, count, x, y, z):
        """Puts an item on the ground and returns its client id."""
        return self.lua("local t = ItemType(%s); assert(Game.createItem(t:getId(), %d, Position(%d, %d, %d))); "
                        "return t:getClientId()" % (quote(name), count, x, y, z))

    def monster(self, name, x, y, z, still=False):
        return self.lua("local m = assert(Game.createMonster(%s, Position(%d, %d, %d), false, true)) "
                        "if %s then m:changeSpeed(-1000) end return m:getId()" % (quote(name), x, y, z, quote(still)))

    def npc(self, name, x, y, z):
        return self.lua("return assert(Game.createNpc(%s, Position(%d, %d, %d), false, true)):getId()"
                        % (quote(name), x, y, z))
