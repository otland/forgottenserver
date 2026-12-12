"""A virtual screen, and real mouse and keyboard input on it."""
import subprocess
import time

from Xlib import X, XK, display
from Xlib.ext import xtest

NAMES = {" ": "space", "!": "exclam", "@": "at", "#": "numbersign", ".": "period", ",": "comma", "-": "minus",
         "_": "underscore", ":": "colon", ";": "semicolon", "/": "slash", "?": "question", "(": "parenleft",
         ")": "parenright", "'": "apostrophe", '"': "quotedbl", "+": "plus", "=": "equal"}


class Screen:
    def __init__(self, number, width=1280, height=960):
        self.name = ":%d" % number
        self.process = subprocess.Popen(["Xvfb", self.name, "-screen", "0", "%dx%dx24" % (width, height),
                                         "-nolisten", "tcp"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(100):
            try:
                self.display = display.Display(self.name)
                return
            except Exception:
                time.sleep(0.1)
        raise RuntimeError("Xvfb did not start")

    def _send(self, kind, detail=0, **position):
        xtest.fake_input(self.display, kind, detail, **position)
        self.display.sync()
        time.sleep(0.03)  # the client reads its input once per frame

    def move(self, x, y):
        self._send(X.MotionNotify, x=x, y=y)

    def click(self, x, y, button=1, hold=()):
        self.move(x, y)
        for key in hold:
            self.key_down(key)
        self._send(X.ButtonPress, button)
        self._send(X.ButtonRelease, button)
        for key in reversed(hold):
            self.key_up(key)

    def drag(self, start, end, hold=()):
        self.move(*start)
        for key in hold:
            self.key_down(key)
        self._send(X.ButtonPress, 1)
        for step in range(1, 9):
            self.move(*(start[axis] + (end[axis] - start[axis]) * step // 8 for axis in (0, 1)))
        self._send(X.ButtonRelease, 1)
        for key in reversed(hold):
            self.key_up(key)

    def _code(self, key):
        return self.display.keysym_to_keycode(XK.string_to_keysym(key))

    def key_down(self, key):
        self._send(X.KeyPress, self._code(key))

    def key_up(self, key):
        self._send(X.KeyRelease, self._code(key))

    def key(self, *keys):
        """Presses the keys together: key("Control_L", "a")."""
        for key in keys:
            self.key_down(key)
        for key in reversed(keys):
            self.key_up(key)

    def type(self, text):
        for character in text:
            keysym = XK.string_to_keysym(NAMES.get(character, character))
            code = self.display.keysym_to_keycode(keysym)
            if self.display.keycode_to_keysym(code, 0) == keysym:
                self.key(NAMES.get(character, character))
            else:
                self.key("Shift_L", NAMES.get(character, character))

    def screenshot(self, path):
        subprocess.run("xwd -silent -root -display %s | convert xwd:- '%s'" % (self.name, path), shell=True, check=False)

    def close(self):
        self.display.close()
        self.process.terminate()
        self.process.wait()
