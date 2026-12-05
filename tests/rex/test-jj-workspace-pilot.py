#!/usr/bin/env python3
"""Exercise jj workspace workflows with jjui panes on a disposable Rex server."""

import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


def run(argv, *, env=None, cwd=None, check=True):
    return subprocess.run(argv, env=env, cwd=cwd, text=True, capture_output=True, check=check, timeout=7)


def main():
    rex, jj, jjui = map(shutil.which, ("rex", "jj", "jjui"))
    assert rex and jj and jjui, "requires installed Rex, jj, and jjui"

    def live_identity():
        data = json.loads(run([rex, "--autostart=false", "whoami", "--json"]).stdout)
        return data["instance_id"], data["pid"], data["session_count"]

    live = live_identity()
    with tempfile.TemporaryDirectory(prefix="rex-jj-workspace-", dir="/tmp") as directory:
        root = Path(directory).resolve()
        home = root / "home"
        main = root / "primary"
        other = root / "secondary"
        home.mkdir()
        main.mkdir()
        tools = ":".join(str(Path(exe).parent) for exe in (jj, jjui))
        env = {"HOME": str(home), "PATH": f"{tools}:/usr/bin:/bin:/usr/sbin:/sbin", "SHELL": "/bin/sh",
               "TERM": "xterm-256color", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"}

        def j(work, *argv):
            return run([jj, "--no-pager", *argv], env=env, cwd=work).stdout.strip()

        j(main, "git", "init")
        j(main, "config", "set", "--repo", "user.name", "Rex fixture")
        j(main, "config", "set", "--repo", "user.email", "fixture@example.invalid")
        (main / "main.txt").write_text("primary stays unchanged\n")
        j(main, "describe", "-m", "primary Rex fixture")
        j(main, "workspace", "add", "--name", "secondary", "-m", "secondary Rex fixture", str(other))
        (other / "work.txt").write_text("secondary content survives forget\n")
        j(other, "status")
        assert j(main, "workspace", "root") == str(main) and j(other, "workspace", "root") == str(other)
        primary_id = j(main, "log", "-r", "@", "--no-graph", "-T", "commit_id")
        previous_other = j(other, "log", "-r", "@", "--no-graph", "-T", "change_id")
        config = root / "init.lua"
        config.write_text("-- isolated jj fixture\n")
        endpoint = "unix://" + str(root / "rex.sock")
        prefix = [rex, "--autostart=false", "--server", endpoint, "--timeout", "3s"]

        def cli(*argv, check=True):
            return run([*prefix, *argv], env=env, cwd=main, check=check)

        def obj(*argv):
            return json.loads(cli(*argv).stdout)

        assert cli("whoami", "--json", check=False).returncode == 4
        with (root / "server.log").open("wb") as log:
            server = subprocess.Popen([rex, "server", "run", "--listen", endpoint, "--socket-mode", "0600",
                                       "--state-dir", str(root / "state"), "--config", str(config), "--no-fs"],
                                      cwd=main, env=env, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)

        def verify():
            result = obj("whoami", "--json")
            assert result["instance_id"] != live[0] and result["pid"] == server.pid and result["endpoint"] == endpoint
            assert result["api_revision"] == 31
            return result

        try:
            time.sleep(0.65)
            assert verify()["session_count"] == 0
            created = obj("new", "jj-fixture", "-c", str(main), "--shell=none", "--json", "--", jjui, "--period", "0", str(main))
            sid = created["session_id"]
            primary = created["initial_windows"][0]
            secondary = obj("window", "new", "-s", sid, "secondary", "-c", str(other), "--focus=false", "--shell=none", "--json",
                            "--", jjui, "--period", "0", str(other))
            time.sleep(0.8)
            primary_block, other_block = primary["block_ids"][0], secondary["block_ids"][0]

            def proc(block):
                return obj("block", "call", "-s", sid, "-b", block, "process")["foreground"]

            assert proc(primary_block)["cwd"] == str(main)
            assert proc(other_block)["cwd"] == str(other)
            for block, label in ((primary_block, "primary Rex fixture"), (other_block, "secondary Rex fixture")):
                assert label in cli("capture", "-s", sid, "-b", block, "--trim").stdout
            assert obj("session", "inspect", sid, "--json")["active_window_id"] == primary["window_id"]
            cli("focus", "-s", sid, secondary["window_id"])
            assert obj("session", "inspect", sid, "--json")["active_window_id"] == secondary["window_id"]
            print("PASS: switched to the jjui tab at the exact secondary workspace; both workspaces stayed open.")

            j(other, "commit", "-m", "secondary committed fixture")
            assert j(other, "log", "-r", "@-", "--no-graph", "-T", "description") == "secondary committed fixture"
            assert j(other, "log", "-r", "@-", "--no-graph", "-T", "change_id") == previous_other
            assert j(other, "log", "-r", "@", "--no-graph", "-T", "change_id") != previous_other
            assert j(other, "diff", "--summary") == ""
            assert j(main, "log", "-r", "@", "--no-graph", "-T", "commit_id") == primary_id
            print("PASS: jj commit created a new empty change in secondary without changing the primary commit.")

            before = proc(other_block)["pid"]
            assert any(line.startswith("secondary:") for line in j(main, "workspace", "list").splitlines())
            j(main, "workspace", "forget", "secondary")
            assert not any(line.startswith("secondary:") for line in j(main, "workspace", "list").splitlines())
            assert (other / "work.txt").read_text() == "secondary content survives forget\n"
            assert (main / "main.txt").read_text() == "primary stays unchanged\n"
            assert proc(other_block)["pid"] == before
            print("PASS: forget removed only workspace registration; the files and Rex tab stayed open.")
        finally:
            try:
                if server.poll() is None:
                    verify()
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
    print("Disposable Rex and workspace fixture removed; live Rex instance and session count unchanged.")


if __name__ == "__main__":
    main()
