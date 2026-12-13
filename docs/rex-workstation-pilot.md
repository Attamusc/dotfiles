# Rex workstation pilot

The original pilot used Rex 1.0.1 / API 31 for the Spin picker, Codespaces, and jj/Pi workstation controls. Fedora and mobile were outside that pass. The current Pi package pin supports Rex API 31 and newer, including API 32. The [cutover plan](rex-cutover.md) tracks macOS and Fedora workstation use and the separate Mac-to-Fedora verification.

## Spin picker

`dot_config/rex/init.lua` adds **Spin: Open or Switch Project…** (`Ctrl+B`, then `P`). The picker lists sessions on the Rex server running the action and Spin projects discovered on that host. A **switch** row selects the exact session. A **new** row opens a shell in the selected project, even if a session already has the same label. The picker does not start services or clone repositories. It refuses duplicate Spin `owner/repo` entries and checks that the selection is still unique and that `spin go` returns an existing absolute directory ending in the selected `/owner/repo` before creating a session.

The picker uses the dotfiles-managed mise Spin shim, not the Rex server’s `PATH`. It honors `MISE_DATA_DIR` (or `XDG_DATA_HOME` for the default mise directory), with automatic installation and network updates disabled. This pilot does not enumerate projects or sessions on other Rex hosts. To try the source change, preview only `~/.config/rex/init.lua` with `chezmoi diff`, then apply and reload that config explicitly. Afterward, use the app to test a switch, a new shell in the expected directory, and Escape. Rex may show the picker on eligible clients; the queued session switch targets the invoking app. The connected app advertises `session.select(session_id)`, but the headless checks did not invoke it or prove native key delivery.

Checks: `lua tests/rex/test-spin-picker.lua` exercises switch/create/cancel and stale or ambiguous targets; `rex config check dot_config/rex/init.lua` checks Rex's actual configuration parser. A disposable Rex server loaded the action and ran real Spin discovery on a synthetic project tree. A separate disposable check ran the installed `spin go --` through Rex Lua, resolved a path with spaces, created two distinct same-label sessions with shells in that directory, and verified that Lua could handle an empty session inventory.

## Tabs and panes switcher

**Tabs & Panes: Switch…** (`Ctrl+K`, or `Ctrl+B` then `T`) lists one row per local pane across sessions. The subtitle shows the session and tab, and typing filters by those names or the pane title. Pane names use the live terminal title when available and fall back to the running program and directory. Explicit tab names are preserved in the subtitle. Only empty tabs get a separate folder row; sessions and panes on other hosts are excluded. Selecting a pane focuses that exact pane. Escape leaves focus unchanged.

The right side shows only activity symbols: `•••` working, `?` needs input, `✓` done, or `!` error. If a program did not report activity, the picker uses the terminal’s exit status when available; idle shells get no badge. Panes sort individually: needs input and errors first, then completions reported in the last 30 minutes, then working panes. Each group sorts by the newest report; older or untimestamped completions, idle panes and empty tabs retain Rex’s usual order at the bottom. Sort times are the last activity report, not necessarily a state change. The symbols are sampled when the picker opens; Rex’s custom picker does not expose the sidebar’s animated badges.

The action uses Rex’s own picker and checks the selected IDs again before switching. The Lua fixture covers remote filtering, title and status rules, and stale selections. The disposable server test verifies cross-session focus and the exact client switch request; it does not deliver the shortcut or render the palette in the app. To enable it, apply `~/.config/rex/init.lua` and run `rex config reload` on the local server.

### Floating Attention Inbox

**Tabs & Panes: Floating Preview…** (`Ctrl+B`, then `Shift+T`) opens the Attention Inbox in a centered Rex floating terminal. It uses the same local rows and activity order as **Switch…**, minus other floating pickers. `Ctrl+K` and `Ctrl+B`, then `T` still invoke the native picker. `Ctrl+B`, then `Z` opens a plain floating terminal using Rex’s **New Floating Pane** action.

The list has three sections: **Needs attention**, **Recent & running**, and **Other panes**. Search filters literal terms against the pane title, session, and tab without reordering matches. Section labels are not selectable and disappear if their section has no match. There are no column headings or side panel. A `●` marks the originating pane; each row’s age at the right edge is the time since its activity report at open, or `—` if there is no timestamp. A bottom line follows the highlight and shows activity, the foreground executable name, and its working directory. It does not show process arguments or IDs.

Rex Server 1.0.1 / API 31 offers `terminal.format` and `rex capture`, but neither can select only the visible screen. The picker never calls capture. Rows and the selected ID go through private pipes, with no preview or history file. Other clients viewing the same tab can see the picker, including pane titles and working directories. Use an unshared tab with throwaway panes for testing.

The palette action returns immediately; a separate Rex Lua worker opens the layer and reads the selected ID. `attention-inbox.lua` runs in Rex’s bundled Lua inside the popup and uses `stty` to set and restore terminal mode. No fzf or separate runtime is needed. The worker closes the layer before changing focus. Esc restores the focus beneath the popup. The worker times out after about 24 seconds and removes the idle popup. Jumps out of the source tab ask the invoking app to run `session.select` using its existing **Remote Control** permission; same-tab jumps do not use it. The floating pattern comes from [Omer’s rexessions](https://github.com/omerxx/rexessions); [Rex Floaters’ Pluck UI](https://github.com/enkelm/rex-floaters/blob/ea9d88d45126779f9566765bcda6ad0148c66f42/floaters/pluck/executor/ui.lua#L195-L312) is a reference for the Lua terminal loop. Neither is a dependency.

`lua tests/rex/test-attention-inbox.lua` checks filtering, sections, and narrow layouts. `python3 -B tests/rex/test-floating-tabs-panes-picker.py` drives the Lua inbox in disposable Rex terminals. It checks the opener reply, rendering, keys, resize, exact server focus, the cross-session request received by a substitute client, stale targets, and cleanup. Neither test drives the Mac app.

#### Mac app smoke test

On Rex for Mac 1.0.0 with Rex Server 1.0.1 / API 31, the palette action opened the floating pane, but keystrokes did not reach it. The app test stopped there; Esc, Enter and stale-target handling are unverified in the app. The failure is consistent with the server ordering `client.action` and input on the same connection while the action waits for fzf. The disposable test sent input on a separate connection and did not exercise that ordering.

The async revision was then applied to `~/.config/rex/init.lua` and reloaded as generation 11. The Mac operator reported that the sequence below passed: physical keys reached fzf, the metadata followed the highlight without a jump, Esc restored the origin, Enter landed on the exact split both within and across sessions, and a closed target caused no jump. The final server state confirmed `Origin-A` had focus with no popup or `Same-B` remaining, and `Cross-C` held focus in the other session. Remote Control was already on and was not changed. The richer fzf preview was applied as generation 12. The Lua inbox was applied as generation 13. The Mac operator reported a successful functional check, with a brief sizing flicker on open. Neither trial pane was missing afterward, so the stale-target case is verified on the disposable server only. To try it after approval, preview `chezmoi diff ~/.config/rex/init.lua ~/.config/rex/attention-inbox.lua`, apply those two files with `chezmoi apply --exclude=scripts ~/.config/rex/init.lua ~/.config/rex/attention-inbox.lua`, then run `rex --autostart=false config reload`. To roll back the action, restore the prior `init.lua` and reload after closing the picker.

From a separate Terminal shell on this Mac, create two throwaway Rex sessions:

```sh
mark='printf "\033]0;%s\aSCREEN-%s\n" "$1" "$1"; exec /bin/sleep 600'
a=$(rex new 'Picker POC A' --json --shell=none -- /bin/sh -c "$mark" marker Origin-A)
as=$(printf '%s' "$a" | jq -er .session_id)
origin=$(printf '%s' "$a" | jq -er '.initial_windows[0].block_ids[0]')
same=$(rex split -s "$as" -b "$origin" --focus=false --json --shell=none -- /bin/sh -c "$mark" marker Same-B | jq -er '.block_ids[0]')
b=$(rex new 'Picker POC B' --json --shell=none -- /bin/sh -c "$mark" marker Other-Anchor)
bs=$(printf '%s' "$b" | jq -er .session_id)
anchor=$(printf '%s' "$b" | jq -er '.initial_windows[0].block_ids[0]')
rex split -s "$bs" -b "$anchor" --focus=false --shell=none -- /bin/sh -c "$mark" marker Cross-C
```

1. In Rex, select **Picker POC A** with `Origin-A` focused. Open the floating action from the palette. Try the arrow keys, then type `Same-B`. Press Ctrl+U to clear and type `Cross-C`. Check that the bottom detail line follows the highlight, no `SCREEN-…` text appears, and focus stays in the picker. Press Esc; `Origin-A` should still have focus.
2. Reopen, type `Same-B`, then Enter. The popup should close onto `Same-B` in the same tab. Reopen, type `Cross-C`, then Enter. Rex should show **Picker POC B** focused on `Cross-C`, not `Other-Anchor`.
3. Return to `Origin-A`, reopen, and highlight `Same-B`. In the separate Terminal run `rex block close -s "$as" "$same"`, then press Enter in the picker. The popup should close without a jump, leaving focus on `Origin-A`.
4. Clean up only the test sessions: `rex kill "$as"` and `rex kill "$bs"`.

## Project and workspace actions

| Shortcut | Palette action | Effect |
| --- | --- | --- |
| `Ctrl+B`, then `F` | **Projects: Open or Switch…** | Find the dotfiles source or a checkout under a configured ghq root. Focus a matching pane by directory or create a shell session. A nested checkout does not count as its parent project. |
| `Ctrl+B`, then `J` | **jj: Open Workspace…** | From a terminal in a jj workspace, choose a registered workspace by name and path. Switch to its existing `jjui` tab in the current Rex session or open one. Discovery does not snapshot or change registrations. Opening `jjui` can snapshot as part of its normal startup; it remains an interactive editor. |
| `Ctrl+B`, then `O` | **Workspace: Start…** | Choose a checkout, then review and select **Shell**, **Pi + Shell**, or **Pi + jjui**. Creates a new session; the two-pane presets put Pi on the left. **Pi + jjui** requires a jj workspace root. No profile starts development services. |

`Ctrl+B`, then `I` (**Pi: New Tab**) opens and focuses a tab in the current Rex session, starting a fresh Pi conversation in the focused terminal’s directory. This action and the Pi workspace presets run the login shell’s interactive startup files and first-prompt hooks before starting Pi, giving Pi the same `PATH` as a fresh shell in that directory in the tested setup. `Ctrl+B`, then `C` still opens a shell tab.

Waiting for those startup files and hooks costs launch time, and the cost depends on the shell setup. In seven warm pairs on a disposable server, **Pi: New Tab** reached Pi’s resource-discovery entry in a median of 834 ms without interactive setup and 1,064 ms with it. Both arms used the same unpatched offline Pi profile and staged Zsh, which included the packaged Bob completion and Starship repository check. All seven pairs were slower. This measures the server action, not physical key delivery, palette rendering, editor repaint, or authenticated Pi. The change is for `PATH` parity, not startup speed.

The project picker scans only ghq’s normal `host/owner/repo` checkout layout (Git or jj) plus the chezmoi source. A recursive `ghq list -p` timed out on this machine's project tree. These actions resolve tools on the server executing the action: Homebrew on macOS; DNF chezmoi and home-scoped, offline mise lookups for ghq, jj and jjui on Fedora. Both use `~/.local/bin/pi`. These local pickers refuse actions invoked from a remote session. The Spin action and its shortcut are separate.

`python3 -B tests/rex/test-workspace-actions.py` uses a disposable Rex server, real jj and jjui, injected palette answers, and a stub Pi. It verifies exact-path reuse, same-name and nested checkout handling, all three launch layouts, and `PATH` parity between Pi and a regular shell. It does not test physical keystrokes, palette rendering, the client's session switch, or authenticated Pi. To try the actions live, preview `chezmoi diff ~/.config/rex/init.lua`, apply that one file with `chezmoi apply --exclude=scripts ~/.config/rex/init.lua`, then run `rex config reload` on the intended server.

## Show me in Rex

With Remote Control turned on, ask Pi to **show me the diff** (jjui), **let me explore the change** (Neovim with changed files in quickfix), or **take me to the run** (focus the existing run, or open its saved log without rerunning it). Pi uses the task's exact checkout, change, or run. It opens a tab unless you say **beside Pi**. Nothing jumps into view automatically when work finishes. The [Pi skill](../dot_pi/agent/skills/rex-show-me/SKILL.md) documents the native commands and targeting rules.

## Hyrule themes

The [Ghostty theme files](../dot_config/ghostty/themes/) are the source of truth for Hyrule Dawn and Hyrule Twilight. Both preserve the original foreground, background, cursor, selection and all 16 ANSI colors. Use Rex’s native sidebar and toolbar; there is no separate layout or mod to install.

The themes install at `~/.config/ghostty/themes/hyrule-dawn` and `~/.config/ghostty/themes/hyrule-twilight`. In Rex, use [Settings → Themes → Import Theme](https://www.superlogical.com/rex/docs/reference/mac-settings#import-theme) for both files, assign Dawn to Light and Twilight to Dark, and use Auto appearance. Import can immediately select the imported theme. In Ghostty, the optional setting `theme = light:hyrule-dawn,dark:hyrule-twilight` pairs these files. Installing the files does not change Ghostty’s configured theme.

## Codespaces: transport accepted; app health out of scope

On one already-running Codespace, the pilot verified the checkout over a pinned host key and staged checksum-verified Rex 1.0.1 and Pi 1.8.0 under a private user directory. A second SSH bridge reached the same Rex instance, session, pane, Pi process, and offline conversation. No persistent service or real Pi login was involved.

The existing private `web` listener on port 80 returned nginx `404` for `/status`. A Rex forward bound to an ephemeral `127.0.0.1` port returned the same status and identical response bytes. This satisfies the pilot’s transport criterion. It does not demonstrate a working Rails preview; port 3000 had no listener. App health is not a blocker for this migration. Port 80 stayed private. The forward and the disposable Rex server were removed. The forwarded socket refused `rex server stop` from the Mac, so the stop was issued against the exact owned server socket **on the Codespace**.

For another pilot, confirm the **already-running Codespace name**, **absolute remote checkout path**, and **existing preview port**. Do not silently wake another Codespace, alter port visibility, or install a remote service. The old Herdr connector is retired; the Rex replacement is a separate workstream:

1. Verify the Codespace is available and the checkout resolves to the requested directory. Preserve the retired helper's `gh codespace ssh --stdio` proxy, per-Codespace known-hosts file, changed-key refusal, and `ForwardAgent no`. If there is an existing remote Rex socket, the first route to try is OpenSSH's `-F` with its Unix-socket form of `-L`: forward the verified remote socket to a socket in a private local directory, then point Rex at that local `unix://` endpoint. This preserves the scoped SSH configuration without registering a shared host or editing the main SSH config. Verify stream-local forwarding on the approved target; don't assume an `ssh://` alias inherits the helper's private `-F` file. If there is no usable remote Rex server, report the exact install or startup prerequisite before changing it.
2. Open one owned Rex work session at the verified checkout. Preserve the checksum-pinned remote Pi and per-Codespace profile. Do not copy Mac credentials or dotfiles. Reconnect and verify that the same remote Rex session and Pi conversation are still visible. Check reuse before adopting a new launcher.
3. Forward the approved service with `rex … forward new -s <owned-session> -L 127.0.0.1:0:127.0.0.1:<preview-port>`. Use the actual bound port from `rex forward ls --json`, test against the expected preview, and close only the owned forward. No wildcard listener, public port, or Codespace shutdown is part of the pilot.

## jj and workstation controls

`jjui` 0.10.12 with `jj` 0.44.0 ran in a disposable Rex pane. It rendered the scratch revision list and `d` showed the old and new file content without changing the file. Use `jjui <checkout>` for revision and diff inspection.

`python3 -B tests/rex/test-jj-workspace-pilot.py` also proved the core workspace workflows in a scratch repo. Two `jjui` tabs stayed open at the exact primary and secondary workspace paths, and Rex switched by tab ID. `jj commit -m` in the secondary workspace preserved its prior change, created a new empty change, and left the primary commit unchanged. `jj workspace forget secondary` removed only the workspace registration; the files and Rex tab remained. The write operations ran through `jj` CLI, not a `jjui` action. The Rex picker only opens or switches to registered workspaces. Use `jjui` for inspection and `jj` for writes; the retired Herdr Workbench needs no Rex equivalent.

- **Current-session reload:** Use Pi’s native `/reload` in the session you want to update.
- **Fleet inventory:** [`rex-pi-inventory`](../dot_local/bin/executable_rex-pi-inventory) is a macOS-only, read-only dry run. Pass an absolute path to the local Unix socket with `--socket` and the trusted native Pi binary with `--pi`. The tool resolves symlinks before pinning the socket identity. It correlates direct Pi process identity, idle/done OSC status, and Rex’s trusted, chosen session resume record, then rechecks the observations. It outputs opaque Rex IDs and a hashed session reference—not process arguments, editor contents, or session paths. Every row reports `safe_to_operate: false` because draft state is not verified and a first-second resume timestamp cannot rule out PID reuse in that second. A disposable Rex/Pi run returned one correlated observation.
- **Two-pane reload proof:** `python3 -B tests/rex/test-draft-safe-reload.py --pi "$HOME/.local/bin/pi"` uses two disposable Pi panes on Rex API 31. The fixture refuses changed focus at preflight, preserves a draft and a native dialog, and verifies that only the intended idle session reloads. The other Pi keeps its PID and its unsent draft. This is a test, not a fleet command.
- **Exact receiver and owned-work proof:** The offline Rex integration fixture in the Copilot candidate arms a single reload request over a temporary, private Unix socket. The receiving Pi checks its own PID, session and Rex block, and refuses if it cannot verify that it owns zero children. The test rejected mismatches in each identity field, refused with two real fixture subagents even while the parent was idle, and refused again when a child started after arming. Arming alone never reloads; a separate test waited past expiry and verified that its shortcut did nothing. The one-shot shortcut and Pi command recheck before one eligible reload, preserving the original process, pane and conversation. This test socket is not an installed control interface.
- **Fleet reload and restart:** [Retired on both hosts](adr/0011-rex-only-workstation.md#fleet-controls--amendment-2026-12-12). A pane identifier does not bind delivery to the observed Pi process. Do not automate cross-pane keystrokes.
- [ADR-0011](adr/0011-rex-only-workstation.md) defines the Rex-only target on both hosts. Existing sessions stay with their actual owner.
