#!/usr/bin/env python3
"""Run the configured actions on a disposable Rex server using real jj and jjui.

Inject palette answers and record client actions instead of driving a live app.
"""

import json
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import time


SOURCE = Path(__file__).resolve().parents[2] / "dot_config/rex/init.lua"


def run(argv, *, env=None, cwd=None, check=True):
    return subprocess.run(argv, env=env, cwd=cwd, text=True, capture_output=True, check=check, timeout=8)


def main():
    rex = shutil.which("rex")
    assert rex, "requires the installed Rex CLI"
    brew = next((p for p in (Path("/opt/homebrew/bin"), Path("/usr/local/bin"))
                 if all((p / name).is_file() for name in ("jj", "jjui", "ghq", "chezmoi"))), None)
    assert brew, "requires Homebrew jj, jjui, ghq, and chezmoi"

    def live_identity():
        result = run([rex, "--autostart=false", "whoami", "--json"], check=False)
        if result.returncode == 4:
            return None
        result.check_returncode()
        data = json.loads(result.stdout)
        return data["instance_id"], data["pid"], data["session_count"]

    live = live_identity()
    with tempfile.TemporaryDirectory(prefix="rex-actions-", dir="/tmp") as temp:
        root = Path(temp).resolve()
        home = root / "home"
        projects = root / "projects"
        primary = projects / "host" / "owner A" / "repo"
        other = projects / "host" / "owner B" / "repo"
        secondary = root / "secondary workspace"
        nested = primary / "nested checkout"
        dotfiles = root / "dotfiles"
        for directory in (home, primary, other, nested, dotfiles):
            directory.mkdir(parents=True, exist_ok=True)
        env = {
            "HOME": str(home), "PATH": f"{brew}:/usr/bin:/bin:/usr/sbin:/sbin",
            "SHELL": "/bin/zsh", "ZDOTDIR": str(home), "TERM": "xterm-256color", "GHQ_ROOT": str(projects),
            "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
        }
        config = home / ".config/chezmoi/chezmoi.toml"
        config.parent.mkdir(parents=True)
        config.write_text(f"sourceDir = {json.dumps(str(dotfiles))}\n")
        (home / ".zprofile").write_text('export PATH="$ZDOTDIR/login-bin:$PATH"\n')
        (home / ".zshrc").write_text('''
export PATH="$ZDOTDIR/.local/bin:$PATH"
rex_fixture_precmd() {
    [[ $path[1] == "$PWD/workspace-bin" ]] || export PATH="$PWD/workspace-bin:$PATH"
}
precmd_functions+=(rex_fixture_precmd)
''')
        pi = home / ".local/bin/pi"
        pi.parent.mkdir(parents=True)
        pi_path = home / "pi.path"
        pi.write_text(f'''#!/bin/sh
printf '%s\\n' "$PATH" > {shlex.quote(str(pi_path))}
printf 'fixture-pi-started\\n'
exec /bin/sleep 60
''')
        pi.chmod(0o755)

        def j(directory, *args):
            return run([str(brew / "jj"), "--no-pager", *args], env=env, cwd=directory).stdout.rstrip("\n")

        j(primary, "git", "init")
        j(primary, "config", "set", "--repo", "user.name", "Rex fixture")
        j(primary, "config", "set", "--repo", "user.email", "rex-fixture@example.invalid")
        j(primary, "workspace", "add", "--name", "secondary", str(secondary))
        for checkout in (other, nested):
            run(["git", "init", "-q"], env=env, cwd=checkout)
        (primary / "pending.txt").write_text("Do not snapshot this by listing workspaces.\n")
        original_op = j(primary, "--ignore-working-copy", "op", "log", "-n1", "-T", "id", "--no-graph")

        # Keep production code verbatim; only the prompt, action context's client presence,
        # and client-side selection delivery are replaced. All server calls are real.
        harness = root / "action-fixture.lua"
        harness.write_text("""
local names = rex.args.names or {}
local chosen = 0
local selections = {}
local titles = {
  jj_workspace_picker = {'jj'},
  project_picker = {'Projects'},
  workspace_start = {'Checkout', 'Layout'},
  tabs_panes_picker = {'Tabs & Panes'},
}
local action_name
rex.ui.pick = function(spec)
  chosen = chosen + 1
  assert(spec.title == titles[action_name][chosen], 'unexpected picker header: ' .. spec.title)
  local name = names[chosen]
  if not name then return nil end
  for _, item in ipairs(spec.items) do
    if item.id == name or item.subtitle == name then return item.id end
  end
  error('expected picker row missing: ' .. name)
end
rex.client.queue = function(name, args)
  assert(name == 'session.select')
  selections[#selections + 1] = args
end
local register = rex.action
rex.action = function(spec)
  local original = spec.run
  spec.run = function(ctx)
    ctx.client_id = 'fixture'
    action_name = spec.name
    if rex.args.remote then ctx.server = 'fixture-remote' end
    if spec.name == 'tabs_panes_picker' then
      -- Model the app's server-wide bootstrap; rex do attaches only to its target session.
      assert(rex.call('session.attach_all', { event_scope = 'session' }))
    end
    original(ctx)
    local selection = selections[1]
    if spec.name == 'pi_new_tab' or spec.name == 'tabs_panes_picker' then return selection or false end
    return selection and selection.session_id or false
  end
  register(spec)
end
""" + SOURCE.read_text())
        endpoint = "unix://" + str(root / "rex.sock")
        prefix = [rex, "--server", endpoint, "--autostart=false", "--timeout", "5s"]

        def cli(*args, check=True):
            return run([*prefix, *args], env=env, cwd=primary, check=check)

        def obj(*args):
            return json.loads(cli(*args).stdout)

        def action(session, name, *choices, ok=True, remote=False):
            state = inspect(session)
            focused = next(w for w in state["windows"] if w["window_id"] == state["active_window_id"])
            result = cli("do", "-s", session, "-b", focused["focused_block_id"], str(harness), "--action", name,
                         "--args", json.dumps({"names": choices, "remote": remote}), "--json", check=False)
            if ok:
                assert result.returncode == 0, result.stderr
                return json.loads(result.stdout)
            assert result.returncode, result.stdout
            return result.stderr

        def inspect(session):
            return obj("session", "inspect", session, "--json")

        def proc(session, block):
            return obj("block", "call", "-s", session, "-b", block, "process").get("foreground")

        def focus_cwd(session):
            state = inspect(session)
            window = next(w for w in state["windows"] if w["window_id"] == state["active_window_id"])
            process = proc(session, window["focused_block_id"])
            assert process and "cwd" in process, (window["label"], process)
            return process["cwd"]

        def shell_session(label, cwd):
            return obj("new", label, "-c", str(cwd), "--json")["session_id"]

        def read_path_receipt(path):
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                try:
                    value = path.read_text()
                except FileNotFoundError:
                    pass
                else:
                    if value.endswith("\n"):
                        return value.rstrip("\n")
                time.sleep(0.02)
            raise AssertionError(f"Timed out waiting for a complete PATH receipt: {path.name}")

        def path_at_prompt(session, cwd):
            state = inspect(session)
            window = next(w for w in state["windows"] if w["window_id"] == state["active_window_id"])
            target = ("-s", session, "-b", window["focused_block_id"])
            output = home / "shell.path"
            output.unlink(missing_ok=True)
            cli("send", *target, r'''printf '%s\n' "$PATH" > ''' + shlex.quote(str(output)))
            cli("send-key", *target, "enter")
            path = read_path_receipt(output)
            assert path.split(":")[:3] == [str(cwd / "workspace-bin"), str(pi.parent), str(home / "login-bin")], path
            return path

        def assert_pi_path(expected):
            actual = read_path_receipt(pi_path)
            assert actual == expected, f"Pi PATH differs from the regular shell:\n  Pi: {actual}\n  Shell: {expected}"

        assert cli("whoami", "--json", check=False).returncode == 4
        with (root / "server.log").open("wb") as log:
            server = subprocess.Popen([rex, "server", "run", "--listen", endpoint, "--socket-mode", "0600",
                                       "--state-dir", str(root / "state"), "--config", str(SOURCE), "--no-fs"],
                                      env=env, cwd=primary, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)

        def verify_owned():
            result = obj("whoami", "--json")
            assert (result["pid"], result["endpoint"], result["api_revision"]) == (server.pid, endpoint, 31)
            return result

        try:
            time.sleep(0.45)
            assert verify_owned()["session_count"] == 0
            sid = shell_session("starting shell", primary)
            nested_sid = shell_session("nested shell", nested)
            time.sleep(0.3)
            primary_path = path_at_prompt(sid, primary)
            nested_path = path_at_prompt(nested_sid, nested)
            for name in ("jj_workspace_picker", "project_picker", "workspace_start", "pi_new_tab", "tabs_panes_picker"):
                assert "from a local Rex session" in action(sid, name, remote=True, ok=False)
            first = inspect(nested_sid)["windows"][0]
            switch = obj("window", "new", "Switcher fixture", "-s", nested_sid, "--json")
            switch_tab, switch_pane = switch["window_id"], switch["block_ids"][0]
            cli("focus", "-s", nested_sid, switch_tab)
            assert action(sid, "tabs_panes_picker") is False
            assert inspect(nested_sid)["active_window_id"] == switch_tab
            pane = obj("split", "-s", nested_sid, "-b", first["focused_block_id"], "--json")["block_ids"][0]
            assert action(sid, "tabs_panes_picker", first["focused_block_id"]) == {
                "session_id": nested_sid, "window_id": first["window_id"],
            }
            picked = inspect(nested_sid)
            assert picked["active_window_id"] == first["window_id"]
            assert next(w for w in picked["windows"] if w["window_id"] == first["window_id"])["focused_block_id"] == first["focused_block_id"]
            cli("block", "close", "-s", nested_sid, pane)
            assert "expected picker row missing" in action(sid, "tabs_panes_picker", switch_tab, ok=False)
            assert action(sid, "tabs_panes_picker", switch_pane) == {
                "session_id": nested_sid, "window_id": switch_tab,
            }
            assert inspect(nested_sid)["active_window_id"] == switch_tab
            cli("window", "close", "-s", nested_sid, switch_tab)
            print("PASS: the picker focuses exact panes across sessions without duplicate tab rows.")
            assert action(sid, "jj_workspace_picker") is False
            assert len(inspect(sid)["windows"]) == 1
            assert j(primary, "--ignore-working-copy", "op", "log", "-n1", "-T", "id", "--no-graph") == original_op
            action(sid, "jj_workspace_picker", str(secondary))
            time.sleep(0.45)
            state = inspect(sid)
            jj_tab = state["active_window_id"]
            assert len(state["windows"]) == 2 and focus_cwd(sid) == str(secondary)
            cli("focus", "-s", sid, state["windows"][0]["window_id"])
            action(sid, "jj_workspace_picker", str(secondary))
            state = inspect(sid)
            assert len(state["windows"]) == 2 and state["active_window_id"] == jj_tab
            print("PASS: the jj picker does not snapshot while listing; it opens and reuses the exact jjui tab.")

            assert action(sid, "project_picker") is False
            assert action(nested_sid, "project_picker", str(primary)) == sid
            assert focus_cwd(sid) == str(primary), "must not select the nested checkout"
            other_sid = action(sid, "project_picker", str(other))
            files_sid = action(sid, "project_picker", str(dotfiles))
            time.sleep(0.3)
            assert len({sid, nested_sid, other_sid, files_sid}) == 4
            assert focus_cwd(other_sid) == str(other) and focus_cwd(files_sid) == str(dotfiles)
            assert action(sid, "project_picker", str(other)) == other_sid
            print("PASS: project picker distinguishes same-name paths and nested checkouts, and includes dotfiles.")

            count = verify_owned()["session_count"]
            assert action(sid, "workspace_start", str(primary)) is False
            assert "needs a jj workspace root" in action(sid, "workspace_start", str(other), "pi-jjui", ok=False)
            assert verify_owned()["session_count"] == count
            options = [("shell", 1), ("pi-shell", 2), ("pi-jjui", 2)]
            for preset, expected in options:
                pi_path.unlink(missing_ok=True)
                created = action(sid, "workspace_start", str(primary), preset)
                time.sleep(0.35)
                blocks = obj("block", "ls", "-s", created, "--json")["blocks"]
                assert len(blocks) == expected
                for block in blocks:
                    assert proc(created, block["block_id"])["cwd"] == str(primary)
                if preset != "shell":
                    agent = next(b for b in blocks if b["label"] == "Pi")
                    assert "fixture-pi-started" in cli("capture", "-s", created, "-b", agent["block_id"], "--trim").stdout
                    assert_pi_path(primary_path)
                if preset == "pi-jjui":
                    review = next(b for b in blocks if b["label"] == "jjui")
                    assert proc(created, review["block_id"])["name"] == "jjui"
            print("PASS: all three presets use the chosen checkout; cancel, remote context, and invalid Pi + jjui launch nothing.")

            before = inspect(nested_sid)
            count = verify_owned()["session_count"]
            pi_path.unlink(missing_ok=True)
            selection = action(nested_sid, "pi_new_tab")
            after = inspect(nested_sid)
            assert selection == {"session_id": nested_sid, "window_id": after["active_window_id"]}
            assert verify_owned()["session_count"] == count
            assert len(after["windows"]) == len(before["windows"]) + 1
            assert after["active_window_id"] != before["active_window_id"]
            tab = next(w for w in after["windows"] if w["window_id"] == after["active_window_id"])
            block = tab["focused_block_id"]
            output = cli("capture", "-s", nested_sid, "-b", block, "--trim").stdout
            assert "fixture-pi-started" in output
            assert focus_cwd(nested_sid) == str(nested)
            assert_pi_path(nested_path)
            print("PASS: both Pi actions match the regular shell's PATH, including login, interactive, and first-prompt setup.")
            print("PASS: Pi starts in the same session and directory; the client action requests the exact new tab ID.")
        finally:
            try:
                if server.poll() is None:
                    verify_owned()
                    cli("server", "stop")
            finally:
                if server.poll() is None:
                    try:
                        server.wait(timeout=4)
                    except subprocess.TimeoutExpired:
                        server.terminate()
                        server.wait(timeout=4)
            assert server.returncode == 0 and cli("whoami", "--json", check=False).returncode == 4
    assert live_identity() == live
    print("Disposable server stopped; live Rex identity and session count unchanged.")


if __name__ == "__main__":
    main()
