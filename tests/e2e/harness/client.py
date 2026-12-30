"""Starts a real game client on a virtual screen and controls it (see client/testctl)."""
import itertools
import json
import os
import queue
import subprocess
import threading
import time

from websockets.exceptions import ConnectionClosed
from websockets.sync.server import serve

from .server import quote
from .x11 import Screen

SLOT_WIDGETS = {1: "helmet", 2: "amulet", 3: "backpack", 4: "armor", 5: "shield", 6: "sword", 7: "legs", 8: "boots",
                9: "ring", 10: "tools"}


class ClientError(AssertionError):
    pass


class Client:
    last_connection = 0

    def __init__(self, number, game="/game", out="/out"):
        self.number, self.out = number, out
        self.ids = itertools.count(1)
        self.answers, self.events, self.lock = {}, [], threading.Condition()
        self.socket, self.ready = None, threading.Event()
        self.screen = Screen(100 + number)
        self.listener = serve(self._serve, "127.0.0.1", 0, max_size=None, compression=None)
        threading.Thread(target=self.listener.serve_forever, daemon=True).start()
        port = self.listener.socket.getsockname()[1]
        self.log = open(os.path.join(out, "client%d.log" % number), "w")
        env = dict(os.environ, DISPLAY=self.screen.name, OTC_TESTCTL="ws://127.0.0.1:%d/" % port,
                   LIBGL_ALWAYS_SOFTWARE="1", LP_NUM_THREADS="2", ALSOFT_DRIVERS="null", HOME="/tmp/home%d" % number)
        os.makedirs(env["HOME"], exist_ok=True)
        self.process = subprocess.Popen([game + "/otclient", "--user-dir=/tmp/otc%d" % number], cwd=game, env=env,
                                        stdout=self.log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
        deadline = time.time() + 60
        while not self.ready.wait(0.2):
            if self.process.poll() is not None or time.time() > deadline:
                raise ClientError("the client did not come up (exit code %s), see client%d.log"
                                  % (self.process.poll(), number))
        self.lua("g_window.move({x = 0, y = 0}) g_window.resize({width = 1280, height = 960}) g_app.setMaxFps(40)")
        self.lua("modules.client_options.setOption('enableLights', false)")  # the arena is pitch dark at night
        self.wait("local r = g_ui.getRootWidget() return r:getWidth() == 1280 and r:getHeight() == 960")
        time.sleep(0.5)
        self.click_text("English")  # the first-run language window
        try:
            self.wait("return not T.find('localesWindow')")
        except ClientError:
            self.screenshot(os.path.join(out, "start-client%d.png" % number))
            raise

    # Control channel
    def _serve(self, socket):
        self.socket = socket
        try:
            for text in socket:
                message = json.loads(text)
                with self.lock:
                    if "event" in message:
                        self.events.append((message["event"], message["args"]))
                        if message["event"] == "ready":
                            self.ready.set()
                    else:
                        self.answers[message["id"]] = message
                    self.lock.notify_all()
        except ConnectionClosed:
            pass  # the client is gone; the next request says so

    def _request(self, timeout, **request):
        number = next(self.ids)
        self.socket.send(json.dumps(dict(request, id=number)))
        with self.lock:
            if not self.lock.wait_for(lambda: number in self.answers, timeout):
                raise ClientError("no answer from the client (exit code %s) to: %s"
                                  % (self.process.poll(), request["lua"]))
            answer = self.answers.pop(number)
        if not answer["ok"]:
            raise ClientError("%s\nin: %s" % (answer.get("result"), request["lua"]))
        return answer.get("result")

    def lua(self, source, timeout=30):
        return self._request(timeout, lua=source)

    def wait(self, source, timeout=10):
        """Waits, inside the client, until the chunk returns something true."""
        return self._request(timeout + 15, lua=source, wait=int(timeout * 1000))

    def mark(self):
        with self.lock:
            return len(self.events)

    def event(self, name, match=None, since=0, timeout=10):
        """The arguments of the first such event after the mark, waiting for it if needed."""
        def search():
            return next((args for event, args in self.events[since:]
                         if event == name and (match is None or match(*args))), None)
        with self.lock:
            if not self.lock.wait_for(lambda: search() is not None, timeout):
                raise ClientError("no %s in %ss, got: %s" % (name, timeout, self.events[since:][-15:]))
            return search()

    def message(self, text, since=0, timeout=10):
        return self.event("onTextMessage", lambda mode, message: text in message, since, timeout)[1]

    def heard(self, text, since=0, timeout=10):
        """(name, text) of the first spoken line that contains the text."""
        args = self.event("onTalk", lambda name, level, mode, message, *rest: text in message, since, timeout)
        return args[0], args[3]

    @property
    def state(self):
        return self.lua("return T.state()")

    # Real input
    def point(self, path, timeout=10):
        point = self.wait("return T.point(T.find(%s))" % quote(path), timeout)
        if point.get("covered"):
            raise ClientError("widget %s is covered by %s" % (path, point["covered"]))
        return point["x"], point["y"]

    def tile_point(self, x, y, z):
        point = self.wait("return T.tilePoint(%d, %d, %d)" % (x, y, z))
        return point["x"], point["y"]

    def click(self, path, button=1, hold=()):
        self.screen.click(*self.point(path), button=button, hold=hold)

    def click_text(self, text, inside=None):
        parent = ", T.find(%s)" % quote(inside) if inside else ""
        point = self.wait("return T.point(T.findText(%s%s))" % (quote(text), parent))
        self.screen.click(point["x"], point["y"])

    def click_tile(self, x, y, z, button=1, hold=()):
        self.screen.click(*self.tile_point(x, y, z), button=button, hold=hold)

    def fill(self, path, text):
        """Replaces the text of an input field by typing."""
        self.click(path)
        self.screen.key("Control_L", "a")
        self.screen.key("BackSpace")
        self.screen.type(text)
        self.wait("return T.find(%s):getText() == %s" % (quote(path), quote(text)), 5)

    def say(self, text):
        """Types into the chat line."""
        self.wait("return T.find('consoleTextEdit')")
        if not self.lua("return T.find('consoleTextEdit'):isEnabled()"):
            self.screen.key("Return")
            self.wait("return T.find('consoleTextEdit'):isEnabled()", 3)
        self.lua("T.find('consoleTextEdit'):focus()")
        self.screen.type(text)
        self.wait("return T.find('consoleTextEdit'):getText() == %s" % quote(text), 5)
        self.screen.key("Return")

    def slot_point(self, slot):
        # not by id alone: every slot holds children named after the other slots
        point = self.wait("return T.point(T.find('maininventorypanel/onPanel'):getChildById(%s))" % quote(SLOT_WIDGETS[slot]))
        return point["x"], point["y"]

    # Session
    def open_login(self):
        self.lua("if EnterGame then EnterGame.firstShow() EnterGame.show() end")
        self.wait("return T.find('enterGame')")

    def login(self, character):
        """Logs in through the login window. The fields are set directly; test_login.py types into them."""
        self.open_login()
        self.lua("""
            local w = T.find('enterGame')
            w:getChildById('serverHostTextEdit'):setText('http://127.0.0.1/')
            w:getChildById('serverPortTextEdit'):setText('8080')
            w:getChildById('clientComboBox'):setCurrentOption(1310)
            w:getChildById('httpLoginBox'):setChecked(true)
            w:getChildById('accountNameTextEdit'):setText(%s)
            w:getChildById('accountPasswordTextEdit'):setText(%s)
            EnterGame.doLogin()""" % (quote(character.email), quote(character.password)), timeout=120)
        self.enter(character)

    def enter(self, character):
        self.wait("return T.find('charactersWindow')", 60)
        # the server blocks an address after several connections when two are less than 500 ms apart
        time.sleep(max(0, Client.last_connection + 0.7 - time.time()))
        self.lua("CharacterList.doLogin()")
        Client.last_connection = time.time()
        self.wait("return g_game.isOnline() and g_game.getLocalPlayer():getName() == %s and "
                  "g_map.getTile(g_game.getLocalPlayer():getPosition()) ~= nil and "
                  "g_game.getLocalPlayer():canWalk()" % quote(character.name), 30)

    def logout(self):
        if self.lua("return g_game.isOnline()"):
            self.lua("g_game.forceLogout()")
        self.wait("return not g_game.isOnline()", 15)
        self.lua("if CharacterList.isVisible() then CharacterList.hide() end")

    @staticmethod
    def server_wait(someone, condition):
        someone.server.wait("local player = Player(%s) return player and (%s)" % (quote(someone.name), condition))

    def server_wait_position(self, someone, position):
        self.server_wait(someone, "player:getPosition() == Position(%(x)d, %(y)d, %(z)d)" % position)

    def screenshot(self, path):
        self.screen.screenshot(path)

    def close(self):
        code = self.process.poll()
        if code is None:  # the client aborts when its WebSocket closes during a normal exit, so do not ask it to
            self.process.kill()
            self.process.wait()
        self.listener.shutdown()
        self.screen.close()
        self.log.close()
        return code
