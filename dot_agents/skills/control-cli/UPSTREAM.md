# Upstream

This skill adapts Cursor Team Kit's `control-cli` skill into a capability-selection and safety protocol for the existing Pi execution owners.

- Source: https://github.com/cursor/plugins/blob/889ec4b68fa5aab0e867dad71ec3fdf386ae48f3/cursor-team-kit/skills/control-cli/SKILL.md
- Repository: https://github.com/cursor/plugins
- Path: `cursor-team-kit/skills/control-cli/SKILL.md`
- Commit: `889ec4b68fa5aab0e867dad71ec3fdf386ae48f3`
- License: MIT

## Preserved upstream content

- `UPSTREAM-SKILL.md` is the pinned upstream `SKILL.md`, byte-identical.

## Ownership

- The local skill owns only interaction classification, capability selection, preflight requirements, and completion-evidence rules.
- Pi `bash` and `command-safety` own ordinary command execution and destructive-command approval.
- `pi-interactive-subagents` and the selected Rex or Herdr host own visible interactive Pi-agent surfaces, run/session identity, interruption, termination, status, and process-exit proof.
- Rex owns explicitly requested native Rex CLI-agent panes/tabs, processes, messaging and waits; Herdr owns peers launched through its native surface. Peer turns and eventual cleanup are distinct.
- `pi-workflows` owns saved pipelines only after its activation gate passes.

## Local deviations

- Removed runtime and harness construction. The adaptation never creates a PTY, daemon, pane manager, process supervisor, status reporter, session store, or transcript store.
- Removed upstream multiplexer ownership and all fallback multiplexer guidance. Use Rex for new Pi workstation workflows on macOS and Fedora, including Fedora as a primary workstation or a Mac-driven Rex Server. Leave existing sessions with their actual host. Explicit native Rex CLI collaboration uses Rex without a Herdr bridge or fixture restriction.
- Removed temporary PTY scripts, direct key injection, screen capture, inspector recipes, recording, and transcript duplication.
- Replaced harness selection with a closed capability table. Missing approved capabilities produce `unsupported` rather than an improvised runtime.
- Added a mandatory preflight declaring the exact invocation, target, mutation, timeout or stopping condition, capture boundary, cleanup owner, and evidence path.
- Treat an explicit request to open a native Rex pane/tab and run a named agent as approval for that bounded launch and messaging, not unrelated mutations or cleanup. Scope mutation approval by external target/effects, privacy, permissions, destruction and spending; include ordinary local preparation and fixture/test/evidence repair without command-byte reapproval. Preserve excluded action boundaries and `command-safety` destructive-command confirmation. Keep native exact-version/hash trust for saved executable workflows distinct from ordinary local work; deliberately frozen executable packets require durable source and no silent changes before external action.
- Preserved interactive-subagent run/session correlation and its distinction between interrupting an active turn and requesting hard termination.
- Retained the Pi-child owner-proven process-exit completion rule; cancellation, interrupt, and termination-request acknowledgements do not establish completion.
- Added native Rex CLI and persistent Herdr peer classes, exposed in skill discovery, with discovered harness/provider/model separate from task names. Verify any requested restriction configuration before launch and its runtime enforcement at startup or first turn; neither flags nor model self-report certify isolation.
- Require one submitter, one outstanding prompt, correlated bounded replies and native waits per peer. Preserve Herdr's working/blocked settlement rules for Herdr peers. Ending a turn leaves the process retained unless cleanup was requested; native removal/exit proof is separate. Never auto-accept trust or permission prompts.
- Prohibit exposing or duplicating session transcript contents; reports reference bounded native evidence instead.

## Re-sync

1. Fetch the upstream file at the pinned commit into `UPSTREAM-SKILL.md` without modification.
2. Review upstream changes only for improvements to classification, preflight, evidence, or cleanup semantics.
3. Preserve the local execution-owner boundaries and fail-closed behavior.
4. Update the commit, license, and deviations above.
