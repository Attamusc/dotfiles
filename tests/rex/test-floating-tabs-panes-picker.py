#!/usr/bin/env python3
"""Drive the floating Lua inbox on a disposable Rex server (no app attached)."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


SOURCE = Path(__file__).resolve().parents[2] / "dot_config/rex/init.lua"
LABEL = "Tabs & Panes [floating preview POC]"
ACTION = "tabs_panes_floating_preview"


def eventually(check, timeout=5):
    deadline = time.monotonic() + timeout
    while True:
        result = check()
        if result:
            return result
        assert time.monotonic() < deadline, f"timed out at {check.__name__}"
        time.sleep(0.05)


def main():
    rex = shutil.which("rex")
    assert rex, "installed Rex CLI required"
    with tempfile.TemporaryDirectory(prefix="rex-float-", dir="/tmp") as temp:
        endpoint = f"unix://{temp}/rex.sock"
        argv = [rex, "-S", endpoint, "--autostart=false", "--timeout", "35s"]
        env = {**os.environ, "HOME": temp, "XDG_CONFIG_HOME": temp, "XDG_DATA_HOME": temp,
               "XDG_STATE_HOME": temp, "TMPDIR": temp}
        for key in ("REX_CONFIG", "REX_BLOCK", "REX_CLIENT", "REX_SERVER"):
            env.pop(key, None)

        def run(*args, check=True):
            return subprocess.run([*argv, *args], env=env, text=True, capture_output=True,
                                  timeout=8, check=check)

        def obj(*args):
            return json.loads(run(*args).stdout)

        def view(session):
            return obj("session", "inspect", session, "--json")

        def focus_of(session):
            state = view(session)
            return next(w["focused_block_id"] for w in state["windows"]
                        if w["window_id"] == state["active_window_id"])

        def pane_command(title, state="idle"):
            return ("--shell=none", "--", "/bin/sh", "-c",
                    "printf '\\033]0;%s\\a\\033]7501;state=%s\\aSCREEN-ONLY-%s\\n' \"$1\" \"$2\" \"$1\"; exec /bin/sleep 180",
                    "marker", title, state)

        def close_server(server):
            server.terminate()
            try:
                server.wait(timeout=5)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait(timeout=5)

        with tempfile.TemporaryFile() as log:
            server = subprocess.Popen([rex, "server", "run", "--listen", endpoint, "--socket-mode", "0600",
                                       "--state-dir", temp, "--config", str(SOURCE), "--no-fs", "--restore=false"],
                                      env=env, cwd=temp, stdin=subprocess.DEVNULL, stdout=log, stderr=log)
            pending = []
            try:
                def server_ready():
                    result = run("whoami", "--json", check=False)
                    if result.returncode == 0:
                        return json.loads(result.stdout)
                ident = eventually(server_ready)
                assert (ident["pid"], ident["endpoint"], ident["session_count"]) == (server.pid, endpoint, 0)
                source = obj("new", "POC Alpha", "--window", "Fixture Left", "--json", *pane_command("ORIGIN-A", "blocked"))
                target = obj("new", "POC Beta", "--window", "Fixture Right", "--json", *pane_command("OTHER-ANCHOR"))
                sid, tid = source["session_id"], target["session_id"]
                sw, tw = source["initial_windows"][0], target["initial_windows"][0]
                origin = sw["block_ids"][0]

                def split(s, b, title, state):
                    cwd = Path(temp) / ("work-" + state)
                    cwd.mkdir()
                    return obj("split", "-s", s, "-b", b, "-c", str(cwd), "--focus=false", "--json",
                               *pane_command(title, state))["block_ids"][0]

                # Show quotes and shell metacharacters as literal title text.
                same = split(sid, origin, "SPLIT-B's $(literal)", "working")
                cross = split(tid, tw["block_ids"][0], "CROSS-C", "done")
                assert focus_of(sid) == origin and focus_of(tid) != cross

                def popup():
                    return next((b["block_id"] for w in view(sid)["windows"] for layer in w["layers"]
                                 if layer["kind"] == "floating" for b in layer["blocks"] if b.get("label") == LABEL), None)

                def shell_method(s, b, method, fmt="{}"):
                    return obj("block", "call", "-s", s, "-b", b, method, fmt)

                def screen(p):
                    # Only inspect the fixture popup's alternate screen, never target scrollback.
                    if shell_method(sid, p, "modes").get("screen") != "alternate":
                        return ""
                    return shell_method(sid, p, "format", '{"format":"text","max_bytes":8192,"trim":true}')["content"]

                def open_picker(*, cross_session=False):
                    # Bootstrap like the app and let client.action infer the focused block.
                    receipt = Path(temp) / "opened"
                    receipt.unlink(missing_ok=True)
                    action = subprocess.Popen([*argv, "do", "-s", sid, "--for", "8s", "-e", """
                        assert(rex.call('session.attach_all', { event_scope = 'all' }))
                        if rex.args.cross_session then
                          rex.on('client_perform_requested', function(_, ev)
                            print(assert(rex.json.encode(ev)))
                            assert(rex.call('client.reply', { call_id = ev.call_id, result = true }))
                            rex.stop(0)
                          end)
                        end
                        local response = assert(rex.call('client.action', rex.args.action))
                        local out = assert(io.open(rex.args.receipt, 'w'))
                        out:write(assert(rex.json.encode(response)))
                        out:close()
                    """, "--args", json.dumps({"action": {"action": ACTION, "session_id": sid, "origin": "palette"},
                                              "receipt": str(receipt), "cross_session": cross_session})],
                                              env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                    pending.append(action)

                    # Regression: the opener must reply before we send any input.
                    def ready():
                        if receipt.exists() and (response := receipt.read_text()):
                            try:
                                return json.loads(response)
                            except json.JSONDecodeError:
                                return None
                        if action.poll() is not None:
                            raise AssertionError(action.communicate())
                    assert "client_actions" in eventually(ready)
                    p = eventually(popup)
                    shell_method(sid, p, "resize", '{"columns":138,"rows":28}')
                    eventually(lambda: "Attention Inbox" in screen(p) and "Enter Jump" in screen(p))
                    assert focus_of(sid) == p
                    return action, p

                def key(p, name):
                    run("send-key", "-s", sid, "-b", p, name)

                def highlight(p, query, title, context, activity, directory):
                    run("send", "-s", sid, "-b", p, query)
                    def preview_matches():
                        display = screen(p)
                        return display if title in display and directory in display else None
                    try:
                        display = eventually(preview_matches)
                    except AssertionError as err:
                        raise AssertionError(screen(p)) from err
                    assert context in display and activity in display and "Just now" in display, display
                    assert "sleep" in display and "SCREEN-ONLY" not in display, display
                    assert "block:" not in display and "Pane details" not in display, display
                    assert focus_of(sid) == p, "highlight moved focus away from the inbox"

                def clean():
                    return not popup() and not list(Path(temp).glob("rex-pane-picker.*"))

                def finish(action, *, cleanup_timeout=5):
                    out, err = action.communicate(timeout=5)
                    assert action.returncode == 0, (out, err)
                    eventually(clean, timeout=cleanup_timeout)
                    return out

                action, p = open_picker()
                display = screen(p)
                assert "Needs input" in display and "● ?   ORIGIN-A" in display, display
                assert "Needs attention" in display and "Recent & running" in display and "Other panes" in display, display
                assert "Session / tab" not in display and "Pane details" not in display, display
                assert display.index("ORIGIN-A") < display.index("CROSS-C") < display.index("SPLIT-B"), display
                ages = [line.index("Just now") for line in display.splitlines() if "Just now" in line]
                assert len(ages) == 3 and len(set(ages)) == 1, display
                key(p, "down")
                eventually(lambda: "Done · sleep in" in screen(p))
                assert focus_of(sid) == p
                shell_method(sid, p, "resize", '{"columns":22,"rows":5}')
                key(p, "enter")
                eventually(lambda: "Enlarge pane" in screen(p))
                assert focus_of(sid) == p, "Enter must not choose from a frame invalidated by resize"
                shell_method(sid, p, "resize", '{"columns":138,"rows":28}')
                eventually(lambda: "Done · sleep in" in screen(p))
                highlight(p, "split-b", "SPLIT-B's $(literal)", "POC Alpha / Fixture Left", "Working", "work-working")
                filtered = screen(p)
                assert "Recent & running" in filtered and "Needs attention" not in filtered and "Other panes" not in filtered, filtered
                key(p, "esc")
                finish(action)
                assert focus_of(sid) == origin
                print("PASS: Lua inbox groups, aligned ages, arrow navigation, resize, filtering, details, and Esc")

                action, p = open_picker()
                highlight(p, "split-b", "SPLIT-B's $(literal)", "POC Alpha / Fixture Left", "Working", "work-working")
                key(p, "enter")
                finish(action)
                eventually(lambda: focus_of(sid) == same)
                run("focus", "-s", sid, origin)
                print("PASS: Enter closes the layer before focusing the exact same-tab split")

                action, p = open_picker(cross_session=True)
                highlight(p, "Fixture Right", "CROSS-C", "POC Beta / Fixture Right", "Done", "work-done")
                assert focus_of(tid) == tw["block_ids"][0], "preview moved focus in the other session"
                key(p, "enter")
                request = json.loads(finish(action))
                assert request["action"] == "session.select", request
                assert request["args"] == {"session_id": tid, "window_id": tw["window_id"]}, request
                assert focus_of(tid) == cross and focus_of(sid) == origin
                print("PASS: cross-session Enter focuses the exact split and sends the exact session.select request")

                action, p = open_picker()
                highlight(p, "split-b", "SPLIT-B's $(literal)", "POC Alpha / Fixture Left", "Working", "work-working")
                run("block", "close", "-s", sid, same)
                key(p, "enter")
                finish(action)
                assert focus_of(sid) == origin and focus_of(tid) == cross
                print("PASS: closed target fails without jumping or leaving the popup behind")

                other_popup = obj("api", "call", "-s", tid, "session.new_layer", json.dumps({
                    "bounds": [0.1, 0.1, 0.8, 0.8],
                    "layout": {"block": {"flavor": "com.superlogical.terminal.shell", "label": LABEL,
                                         "options": {"command": pane_command("EXCLUDED-POPUP")[2:], "shell": "none"}}},
                }))
                eventually(lambda: shell_method(tid, other_popup["block_ids"][0], "title").get("title") == "EXCLUDED-POPUP")
                action, p = open_picker()
                run("send", "-s", sid, "-b", p, "excluded-popup\n")
                no_rows = eventually(lambda: (text if "No matching panes" in (text := screen(p)) else None))
                assert other_popup["block_ids"][0][-12:] not in no_rows
                key(p, "enter")
                assert focus_of(sid) == p, "Enter with no matches must not close or jump"
                run("block", "close", "-s", sid, p)
                finish(action)
                assert focus_of(sid) == origin
                print("PASS: another popup is excluded; an externally closed popup cleans up and restores origin")

                action, _ = open_picker()
                finish(action, cleanup_timeout=28)
                assert focus_of(sid) == origin
                print("PASS: the detached worker times out and removes the idle popup and pipes")
            finally:
                try:
                    if pending and (p := popup()):
                        run("block", "close", "-s", sid, p, check=False)
                    for action in pending:
                        action.communicate(timeout=5)
                finally:
                    close_server(server)
                    for action in pending:
                        if action.poll() is None:
                            action.kill()
                            action.communicate(timeout=5)


if __name__ == "__main__":
    main()
