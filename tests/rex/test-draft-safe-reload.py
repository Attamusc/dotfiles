#!/usr/bin/env python3
"""Prove draft and focus guards with two disposable Pi panes on a local Rex server."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import time
import uuid


EXTENSION = r'''
import { appendFileSync } from "node:fs";
import { createHash } from "node:crypto";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  const write = (event: string, extra = {}) => appendFileSync(process.env.REX_RELOAD_FIXTURE_EVENTS!, JSON.stringify({ event, block: process.env.REX_BLOCK, ...extra }) + "\n");
  const whyNot = (ctx: ExtensionContext) => {
    if (!ctx.hasUI || !ctx.isIdle() || ctx.hasPendingMessages()) return "not-idle";
    if (ctx.ui.getEditorText() !== "") return "draft";
  };
  pi.on("session_start", (event, ctx) => {
    write("start", { reason: event.reason, pid: process.pid, session: ctx.sessionManager.getSessionId() });
  });
  pi.registerShortcut("ctrl+shift+f11", {
    description: "Fixture: observe editor without modifying it",
    handler(ctx) {
      const draft = ctx.ui.getEditorText();
      write("editor", { length: draft.length, sha256: createHash("sha256").update(draft).digest("hex") });
    },
  });
  pi.registerShortcut("ctrl+shift+f10", {
    description: "Fixture: open a native Pi dialog",
    async handler(ctx) {
      write("dialog-open");
      const choice = await ctx.ui.select("Fixture: deliberately unanswered", ["Continue"]);
      write("dialog-closed", { accepted: choice !== undefined });
    },
  });
  pi.registerShortcut("ctrl+shift+f12", {
    description: "Fixture: request a reload without injecting editor text",
    handler(ctx) {
      const reason = whyNot(ctx);
      if (reason) { write("refused", { reason, stage: "shortcut" }); return; }
      pi.sendUserMessage("/fixture-draft-safe-reload", { expandPromptTemplates: true });
    },
  });
  pi.registerCommand("fixture-draft-safe-reload", {
    description: "Fixture: reload only if the Pi editor is still empty and idle",
    async handler(_args, ctx) {
      const reason = whyNot(ctx);
      if (reason) { write("refused", { reason, stage: "command" }); return; }
      write("reload-requested");
      await ctx.reload();
    },
  });
}
'''


def run(command, *, env=None, cwd=None, check=True):
    return subprocess.run(command, env=env, cwd=cwd, check=check, text=True, capture_output=True, timeout=7)


def live_identity(rex):
    response = json.loads(run([rex, "--autostart=false", "whoami", "--json"]).stdout)
    return response["instance_id"], response["pid"], response["session_count"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pi", required=True, type=pathlib.Path, help="Installed native Pi executable")
    args = parser.parse_args()
    rex = shutil.which("rex")
    pi = args.pi.resolve(strict=True)
    if rex is None or not pi.is_file():
        parser.error("requires the installed rex CLI and a native Pi binary")
    assert run([str(pi), "--version"]).stdout.strip() == "1.8.0"
    live = live_identity(rex)
    with tempfile.TemporaryDirectory(prefix="rex-draft-reload-", dir="/tmp") as directory:
        root = pathlib.Path(directory).resolve()
        home = root / "home"
        work = root / "work"
        home.mkdir()
        work.mkdir()
        agent_dir = home / ".pi" / "agent"
        extensions = agent_dir / "extensions"
        extensions.mkdir(parents=True)
        (agent_dir / "settings.json").write_text(json.dumps({"packages": [], "defaultProjectTrust": "never"}))
        (extensions / "fixture.ts").write_text(EXTENSION)
        events = root / "events.jsonl"
        events.touch()
        config = root / "init.lua"
        config.write_text("-- Isolated Rex fixture\n")
        socket = root / "rex.sock"
        endpoint = "unix://" + str(socket)
        env = {"HOME": str(home), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "SHELL": "/bin/sh",
               "TERM": "xterm-256color", "PI_OFFLINE": "1", "REX_RELOAD_FIXTURE_EVENTS": str(events)}
        prefix = [rex, "--autostart=false", "--server", endpoint, "--timeout", "3s"]

        def cli(*command, check=True):
            return run([*prefix, *command], env=env, cwd=work, check=check)

        def obj(*command):
            return json.loads(cli(*command).stdout)

        def evidence():
            data = events.read_text()
            return [json.loads(line) for line in data[:data.rfind("\n") + 1].splitlines()]

        def wait_event(kind, start=0, *, target=None):
            stop = time.monotonic() + 6
            while time.monotonic() < stop:
                for event in evidence()[start:]:
                    if event["event"] == kind and event["block"] == (target or block):
                        return event
                time.sleep(0.05)
            raise AssertionError(f"missing {kind} in fixture evidence: {evidence()!r}")

        assert cli("whoami", "--json", check=False).returncode == 4
        with (root / "server.log").open("wb") as log:
            server = subprocess.Popen([rex, "server", "run", "--listen", endpoint, "--socket-mode", "0600",
                                       "--state-dir", str(root / "state"), "--config", str(config), "--no-fs"],
                                      env=env, cwd=work, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)

        def verify():
            reply = obj("whoami", "--json")
            assert reply["pid"] == server.pid and reply["instance_id"] != live[0] and reply["endpoint"] == endpoint
            assert reply["api_revision"] == 31
            return reply

        fixture_pids = []
        try:
            time.sleep(0.65)
            assert verify()["session_count"] == 0
            fixture_id = str(uuid.uuid4())
            now = datetime.now(timezone.utc)
            stamp = now.isoformat(timespec="milliseconds").replace("+00:00", "Z")
            transcript = root / "fixture.jsonl"
            rows = [{"type": "session", "version": 3, "id": fixture_id, "timestamp": stamp, "cwd": str(work)},
                    {"type": "message", "id": "a1b2c3d4", "parentId": None, "timestamp": stamp,
                     "message": {"role": "user", "content": "Synthetic offline fixture", "timestamp": int(now.timestamp()*1000)}}]
            transcript.write_text("".join(json.dumps(row) + "\n" for row in rows))
            created = obj("new", "draft-safe-reload-fixture", "-c", str(work), "--shell=none", "--json", "--", str(pi),
                          "--no-approve", "--no-mcp", "--no-context-files", "--session", str(transcript))
            session_id = created["session_id"]
            block = created["initial_windows"][0]["block_ids"][0]

            def key(value, target=block):
                cli("send-key", "-s", session_id, "-b", target, "--action", "press", value)

            def focused():
                session = obj("session", "inspect", session_id, "--json")
                return next(w["focused_block_id"] for w in session["windows"]
                            if w["window_id"] == session["active_window_id"])

            def request_reload():
                # Fixture only: a preflight cannot bind the final key to a process.
                if focused() != block:
                    return False
                key("ctrl+shift+f12")
                return True

            before = wait_event("start")
            assert before["reason"] == "startup" and before["session"] == fixture_id
            pi_pid = before["pid"]
            fixture_pids.append(pi_pid)
            time.sleep(0.45)  # Allow the TUI to render and publish its initial OSC state.
            process = obj("block", "call", "-s", session_id, "-b", block, "process")
            assert process["foreground"]["pid"] == pi_pid
            status = obj("block", "call", "-s", session_id, "-b", block, "program_status")["records"]
            assert any(r.get("app") == "pi" and r.get("state") == "idle" and r.get("owner", {}).get("pid") == pi_pid
                       for r in status), status
            assert focused() == block
            sentinel = obj("split", "-s", session_id, "-b", block, "-c", str(work), "--shell=none", "--json",
                           "--", str(pi), "--no-approve", "--no-mcp", "--no-context-files", "--no-session")["block_ids"][0]
            peer = wait_event("start", target=sentinel)
            fixture_pids.append(peer["pid"])
            assert peer["pid"] != pi_pid and peer["session"] != fixture_id and focused() == sentinel
            peer_draft = "unrelated unsent input"
            cli("send", "-s", session_id, "-b", sentinel, peer_draft)

            def check_sentinel():
                cursor = len(evidence())
                key("ctrl+shift+f11", sentinel)
                observed = wait_event("editor", cursor, target=sentinel)
                assert observed["sha256"] == hashlib.sha256(peer_draft.encode()).hexdigest()
                assert [e for e in evidence() if e["block"] == sentinel and e["event"] != "editor"] == [peer]
                assert obj("block", "call", "-s", session_id, "-b", sentinel, "process")["foreground"]["pid"] == peer["pid"]

            assert not request_reload()
            check_sentinel()
            cli("focus", "-s", session_id, block)
            assert focused() == block
            print("PASS: focus changed after observation; preflight refused and the unrelated draft survived.")
            draft = "synthetic draft typed after Rex observed idle"
            cli("send", "-s", session_id, "-b", block, draft)
            cursor = len(evidence())
            key("ctrl+shift+f12")
            refused = wait_event("refused", cursor)
            assert refused["reason"] == "draft", refused
            key("ctrl+shift+f11")
            unchanged = wait_event("editor", cursor)
            assert unchanged["length"] == len(draft) and unchanged["sha256"] == hashlib.sha256(draft.encode()).hexdigest()
            assert not any(e["event"] == "reload-requested" for e in evidence())
            print("PASS: Pi refused a reload against a draft typed after Rex observed idle; editor bytes are unchanged.")

            key("ctrl+u")  # The fixture alone owns and clears its synthetic draft.
            cursor = len(evidence())
            key("ctrl+shift+f10")
            wait_event("dialog-open", cursor)
            time.sleep(0.25)
            key("ctrl+shift+f12")
            time.sleep(0.45)
            assert not any(e["event"] in ("dialog-closed", "reload-requested") for e in evidence()[cursor:])
            key("escape")
            assert wait_event("dialog-closed", cursor)["accepted"] is False
            print("PASS: the shortcut did not reload through a native Pi dialog or accept its answer.")

            cursor = len(evidence())
            key("ctrl+shift+f11")
            assert wait_event("editor", cursor)["length"] == 0
            assert not any(e["event"] == "reload-requested" for e in evidence())
            assert request_reload()
            wait_event("reload-requested", cursor)
            after = wait_event("start", cursor)
            assert after["reason"] == "reload" and after["pid"] == before["pid"] and after["session"] == fixture_id
            assert any(b["block_id"] == block for b in obj("block", "ls", "-s", session_id, "--json")["blocks"])
            assert sum(e["event"] == "reload-requested" for e in evidence()) == 1
            check_sentinel()
            assert focused() == block
            print("PASS: only the intended Pi reloaded; both PIDs, target conversation, focus and sentinel draft survived.")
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
            for pid in fixture_pids:
                deadline = time.monotonic() + 2
                while time.monotonic() < deadline:
                    try:
                        os.kill(pid, 0)  # Existence check only, never signals the process.
                    except ProcessLookupError:
                        break
                    time.sleep(0.05)
                else:
                    raise AssertionError("disposable Pi exit was not confirmed")
    assert live_identity(rex) == live
    print("Disposable Rex and both Pi processes exited; live Rex instance and session count unchanged.")


if __name__ == "__main__":
    main()
