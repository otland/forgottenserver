# End-to-end tests with a real game client

Starts the server from a source tree, starts one or two real clients ([opentibiabr/otclient](https://github.com/opentibiabr/otclient),
unmodified, protocol 13.10) on virtual screens, and plays: log in, walk, fight, trade, and so on. `tests/load` is the
companion for many players; this is for "does each thing work, and do client and server agree".

    tests/load/prepare.sh <git-ref> /path/to/tree      # or use any tree, without the leak census
    tests/e2e/run.sh --src /path/to/tree               # everything
    tests/e2e/run.sh --src /path/to/tree -- -k trade   # arguments after -- go to pytest

Needs Docker, git and bash. The first run builds the client and its dependencies (10 to 20 minutes on a fast machine)
and downloads the game assets (110 MB) into `~/.cache/tfs-e2e` (`TFS_E2E_CACHE` changes it). `--client <tree>` uses
another client checkout, `--mode release` a server without AddressSanitizer.

A run fails when a test fails, the server does not shut down cleanly, or AddressSanitizer reports something. A test also
fails when the server logs a Lua error, or a client an error such as an unreadable packet, while it runs. `out/<time>/`
has the logs, and a screenshot and widget list of every client for each failed test.

## How it works

- `client/patches/*.patch` add what the tests need and the pinned client lacks, such as reading the depot search
  results. They go on a copy of the checkout (`~/.cache/tfs-e2e/client-patched`), which is built instead; `--client`
  uses its tree as it is.
- `client/testctl` is a client module, copied into the test copy of the client. It connects to the test over a local
  WebSocket, runs the Lua it is sent, waits for conditions inside the client, and reports game events.
- Mouse and keyboard input is real X11 input on the virtual screen (`harness/x11.py`), so the client's own input and
  window code is tested. Where a test is not about the UI it calls `g_game` directly.
- `server/e2e.lua` runs the Lua that tests write to a shared directory: to set the scene and to read the true state.
- Each test gets new characters and its own walled lawn outside the map. Clients are reused between tests.
- To run code inside a server event, a test sets `E2E.hooks.<event>`, for example `E2E.hooks.onHealthChange` or the
  Party events (`onJoin`, `onLeave`, `onDisband`, `onInvite`, `onRevokeInvitation`, `onPassLeadership`). `start.sh`
  turns the Party events on in the test copy of `events.xml`; `e2e.lua` forwards them to the hooks.

`testctl` and `e2e.lua` run any code they are given. Never install them in a real client or server.
The containers share a network without internet access, and publish no ports.

## Writing a test

    def test_potion(player, server, arena):
        client, someone = player                     # logged in, standing at arena = (x, y, z)
        someone.lua("player:addHealth(-500)")        # server side, with `player` set
        client.wait("return g_game.getLocalPlayer():getHealth() == 500")    # client side

`client.click(id)`, `click_text`, `click_tile`, `screen.drag`, `screen.key`, `fill` and `say` are real input;
`client.state` and `someone.state` are the two views of the character; `client.event` waits for a game event after a
`client.mark()`. Wait for conditions, do not sleep. `T.dump()` in a client chunk lists the visible widgets.
