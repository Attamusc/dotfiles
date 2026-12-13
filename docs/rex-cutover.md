# Herdr to Rex cutover

[ADR-0011](adr/0011-rex-only-workstation.md) makes Rex the target. The starting point is `e3549bfe4b`. Finish the migration when a fresh setup can run the supported workflows without installing, starting or calling Herdr. Historical references and tests that prohibit fallback are fine.

## Progress — 2026-12-12

- **Bootstrap updated in source, not applied.** Work and personal profiles on both platforms use Rex. Readiness v2 requires `command.rex` and records `manual.rex` for live verification.
- **Step 2 partially verified.** On Rex 1.0.1 (API 31), `test-workspace-actions.py` and `test-jj-workspace-pilot.py` passed on disposable servers with real jj and jjui. The workspace action test uses simulated picker input and a stand-in for Pi. Spin and pane picker Lua fixtures passed. No Mac app keyboard or Codespaces test was performed.
- **jj Workbench retired in source.** No private release download on either platform. Leave the installer-owned runtime directory and existing sessions alone.
- **Twilight chrome retired in source.** [Hyrule Dawn and Twilight](rex-workstation-pilot.md#hyrule-themes) keep all 20 terminal colors each. Neither platform deploys the two custom Herdr layouts, toolbar mod or duplicate theme JSON. Existing copies are left unmanaged because a running Herdr app may still reference them. Switch to the shipped layout and appearance before cleaning up old copies.
- **Step 3 complete in source: bulk commands retired.** With Rex API 31 and Pi 1.8.0, `python3 -B tests/rex/test-draft-safe-reload.py --pi "$HOME/.local/bin/pi"` refused a focus change at preflight, preserved a draft and left a native dialog unanswered. An idle Pi reloaded exactly once in the same conversation and pane. The other Pi kept its unsent draft and PID. The disposable server and both Pi processes exited; the live Rex instance and session count were unchanged.
- **Fedora source cutover complete; live verification pending.** No remote installation, service changes, reconnect or machine cleanup performed.

## 1. Decouple both bootstraps

- Stop installing Herdr via Homebrew or mise, provisioning its app mods and requiring its integration to reconcile Pi packages. Keep the standalone Pi check and pinned package reconciliation. Document Rex as a separately installed prerequisite, not a guessed Homebrew package.
- Stop deploying Herdr-only config and launcher files on both platforms. Do not delete anyone's installed files or disturb active sessions. Keep the shared Pi title behavior, current-session reload, and existing migration tools until their replacements are proven.
- Require Rex in both readiness profiles. Render both platforms in portability tests and assert the hooks make no Herdr calls. Preserve the checks against second lifecycle managers.
- Correct active guidance to target Rex for new work while honoring the actual owner of existing sessions. Keep the concurrent Rex picker work separate.

## 2. Verify workstation workflows

On a disposable Rex session, check exact checkout reuse, nested checkouts, Spin switch/create, Pi + shell and Pi + jjui layouts, changed-file handoff, title changes, cancel, detach and reattach. Record native key delivery separately from fixture results. Use the existing Rex picker and `jjui` for inspection and `jj` for writes. No embedded Workbench replacement is needed. Use Rex’s native sidebar and toolbar. For Codespaces, use an explicitly approved running target: verify checkout, reconnect to the same remote Pi session, preview the expected service, then close only owned resources. Do not infer application health from a matching HTTP error.

## 3. Retire bulk reload and restart

Use native `/reload` in the current Pi session, restart individual sessions manually, and keep `rex-pi-inventory` observation-only. Neither bulk operation blocks the cutover. The next reviewed apply removes the managed `pi-restart-all` executable, the two `reload-all` extension files and the installed parser test by exact path, not the parent directories. Reload existing sessions individually to unload the command.

Preview just this retirement, without running bootstrap hooks. Check for local edits before removing any of these files. The extension directory itself is not a removal target.

```sh
chezmoi apply --dry-run --verbose --exclude=scripts \
  ~/.local/bin/pi-restart-all \
  ~/.pi/agent/extensions/reload-all/agents.ts \
  ~/.pi/agent/extensions/reload-all/index.ts \
  ~/.pi/agent/test/reload-all.test.mjs
```

**Why there is no Rex replacement on API 31.** `rex api describe block.event` takes a session, block and event. `client.key` adds key and prefix handling; `com.superlogical.terminal.write` queues data. None checks an expected foreground PID and Pi conversation at delivery. A different foreground program could take over the same pane between observation and input. The disposable fixture controls both processes; its preflight is not an atomic receiver check. Do not promote it to production. Revisit when Rex or Pi offers receiver-bound delivery that also preserves the draft, dialog and owned-work checks.

## 4. Fedora workstation and Rex Server

Fedora 44 runs interactive work locally and hosts persistent Rex sessions for the Mac. The dotfiles deploy `~/.config/rex/init.lua` and the workstation tools. They do not install Rex, manage systemd units or add remote connections. Keep the existing installation if present. For a new machine use [Rex installation instructions](https://www.superlogical.com/rex/docs/installation). The optional `rex server install` command changes the Linux service and can enable user lingering; it is not a verification command.

1. In a fresh Fedora login shell, verify `command -v rex` and `rex version`. Check the existing server with `rex --autostart=false whoami --json`. Do not start a second server to mask a failed lookup.
2. Follow the [Fedora smoke checks](fedora-smoke-checks.html) locally, including a real Pi child. The Lua picker fixture (`lua tests/rex/test-fedora-workspace-tools.lua`) checks server-side tool resolution, not native Linux or remote client behavior.
3. From the Mac, select the existing Fedora host and reconnect to that exact session. Verify the same Pi conversation, child lifecycle and local-only reload. Local picker actions refuse remote contexts; use the Fedora terminal rather than opening a Mac checkout by mistake.
4. Only after verification, review legacy files, integration state and services separately. Retiring source does not uninstall a running host, rewrite Spin keybindings or remove private mods. Leave the external subagent package's host detection intact. The local Herdr Codespaces helper is retired. The Rex replacement is a separate workstream; do not remove remote state or stop Codespaces as part of local cleanup.

## Release and rollback

Run `bash scripts/check-portability.sh`, `python3 -B tests/test_workstation_readiness.py`, and the focused Pi and Rex suites for each slice. Check rendered output before any live apply. A source change is not a deployment: do not uninstall apps, remove user data, restart servers, or move existing sessions as part of these checks. Roll back a slice by reverting its source change and reviewing the targeted render. Never reroute a live session to a different host as rollback.
