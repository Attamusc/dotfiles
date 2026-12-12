---
name: control-cli
description: "Select an existing host capability for bounded CLI execution and require approval, lifecycle ownership, and exit evidence. Use for controlled commands, visible interactive Pi agents, native Rex CLI agent peers, or repeatable saved pipelines."
---

# Control CLI

Select and govern an existing execution capability. This skill is a procedural adapter: it does not implement a terminal, PTY, daemon, pane manager, process supervisor, status reporter, session store, or transcript store.

## Classify and Select

Classify the requested interaction before launch and use exactly one approved owner:

| Need | Existing owner | If unavailable |
|---|---|---|
| ordinary command | Pi `bash` + `command-safety` | `unsupported` |
| visible interactive Pi agent | `pi-interactive-subagents` on the selected host | `unsupported` |
| native Rex CLI agent peer | Rex's native CLI, including panes/tabs, messaging and waits | `unsupported` |
| repeatable saved pipeline | `pi-workflows` after its activation gate | use direct checks or `unsupported` |

Use Rex for new Pi workstation workflows on macOS and Fedora, including Fedora as a primary workstation or a Mac-driven Rex Server. Leave existing sessions with their actual host. Honor an explicit native Rex request with Rex, including live Copilot CLI peers; do not substitute Herdr or restrict the request to fixtures. Load the `rex` skill and installed CLI guide before choosing commands.

Do not improvise a substitute runtime. A repository-native checked-in test may be run as an ordinary command, but its processes remain owned by Pi `bash` and its declared timeout. If the request needs terminal interaction that none of the approved owners provides, report `unsupported` and explain the missing capability.

## Preflight

Before every launch, declare:

- interaction class and selected owner;
- exact command or exact subagent/workflow invocation;
- working directory and target environment;
- safety class: `read-only` or `mutating`;
- expected filesystem, repository, service, or external-state mutation;
- timeout or concrete stopping condition;
- output-capture boundary and evidence path;
- cleanup obligation and the host capability that owns it;
- owner-provided signal that will prove completion and process exit for an ordinary command or Pi child; for a persistent peer, separate turn-settlement evidence from eventual native-host removal/exit proof.

For an agent peer, also declare the discovered harness/provider/model separately from the task name, exact session/pane and agent target, focus behavior, single-submitter and one-outstanding-prompt plan, retention window, and cleanup plan. When tool/permission/trust restrictions are requested, verify native configuration before launch and runtime enforcement at startup or first turn, including relevant plugins, MCP and hooks. Help text, flags and model self-report alone do not prove isolation. If a required restriction cannot be established, stop and report the gap. Never automatically accept permission or trust prompts.

An explicit request to open a native Rex pane/tab and run a named agent authorizes that bounded launch and messaging; state the target and stopping condition without demanding another approval for the same action. It does not authorize unrelated file changes, installs, broader permissions or closing existing panes. For other mutating interactions, show the preflight and obtain approval unless already covered by the user's approved objective and scope. Approval follows external targets/effects, privacy, permissions, destruction and spending, not incidental local command bytes. Already-approved bounded work covers ordinary local preparation and fixture/test/evidence repair; renew approval only when its effect, authority or external target changes (including a changed external Core parent), not for local path/hash/packet churn. Explicitly excluded live/remote/publish/install/apply/activate boundaries remain excluded. Pi `bash` remains subject to `command-safety`; destructive commands must pass its interactive confirmation and are blocked when confirmation is unavailable.

Saved executable workflows still require native exact-version/hash trust; ordinary local work does not acquire a frozen-hash approval scheme. If an exact executable packet is deliberately approved, persist its source/packet durably, not only in `/tmp`, and do not silently change that frozen executable before external action.

Do not launch when the stopping bound, native owner, or expected result signal is unknown. For requested cleanup, also establish the native exit/removal signal. Never put credentials in commands or retained evidence.

## Execute Through the Owner

### Ordinary command

Use Pi `bash` with the declared `cwd` and timeout. Retain only the bounded command output or artifact needed to support the result. The `bash` result and exit code are the completion evidence. If the command starts children, completion additionally requires evidence from the owner that the command and its owned children exited; otherwise report cleanup as unverified, not complete.

### Visible interactive Pi agent

Use `pi-interactive-subagents` with `interactive: true`; the actual terminal host owns the visible surface and process lifecycle. Record the returned run identity and session identity so later interrupt, terminate, resume, status, and completion evidence remain correlated to the same run.

Use interruption and termination according to the owner contract:

- `subagent_interrupt` interrupts the active model turn. The pane, session, watcher, and running entry remain alive. Its acknowledgement is not exit evidence.
- `subagent_terminate` requests a hard stop. Its acknowledgement may still leave termination unconfirmed.
- Completion requires the owner's correlated result or status proving wrapper/process exit or confirmed absence of the recorded child process.

Do not infer exit from a keypress, a quiet pane, a cancellation request, an interrupt acknowledgement, or a terminate request. If the owner cannot prove exit, report cleanup as unverified and the interaction as incomplete.

Do not read, copy, expose, or store the session transcript through this protocol. Reference only the owner-provided run/session identifiers and bounded result or evidence artifact.

### Native Rex CLI agent peer

Use only the installed Rex CLI's native commands for the requested session, new pane/tab, agent launch, messages and bounded waits. Discover commands from the installed guide rather than guessing syntax. Record returned identities and correlate replies to this exchange. Use one submitter and one outstanding prompt per peer. Do not add a shell polling loop, mailbox, transcript relay, custom supervisor or Herdr bridge. Stop on timeout, identity mismatch, ambiguous evidence or a trust/permission prompt and report the specific gap.

A settled turn with an assessed reply does not imply process exit. If the user asks both agents to end their turns, report turn completion and leave the peer pane/process retained; do not close it unless cleanup was also authorized. Native removal/exit evidence is required only when claiming cleanup or process exit.

### Persistent Herdr agent peer

Only to continue an existing Herdr peer in its current session, use Herdr's native agent surface for a named, retained Herdr collaborator, not `pi-interactive-subagents` or an invented process/session/attention owner. Ensure approval covers the named pane/process target and effects before starting; do not change focus merely to retrieve output. Record the Herdr identity; designate exactly one submitter and allow exactly one outstanding prompt for that peer. Submission acknowledgement is only `submitted`: an observed post-submission `working` for that identity permits later settlement and bounded-answer assessment; an immediately observed post-submission `blocked` is valid without prior `working` and always pauses for human input. Do not treat `blocked` as settled or submit another prompt while it remains outstanding. A standalone wait may match preexisting idle; idle alone does not establish turn correlation or answer quality. Read a bounded settled answer without marking the human-facing seen state, and assess it against the task before claiming a useful result. On timeout, blocked trust/permission, changed identity, or ambiguous output, stop and report the evidence gap; do not auto-replay, replace the process, or accept a prompt.

A settled turn leaves the peer process retained for the agreed window. Report the retained pane as an outstanding resource, not as process exit or Pi-child completion. Closing it requires separate approval for the exact identity; Herdr owns removal and must provide removal/exit proof. A close request alone is not proof, and an unrelated or human-created pane must never be closed.

### Repeatable saved pipeline

Use `pi-workflows` only after its activation gate has passed for the current installation. The workflow runtime owns execution, persistence, timeouts, and cleanup. Until that gate passes, run independently useful checks directly through approved owners; if direct execution cannot satisfy the need, report `unsupported`.

## Completion Report

Report:

- selected interaction class and owner;
- approval outcome for a mutation, if any;
- bounded evidence reference and observed result;
- timeout or stopping-condition outcome;
- cleanup owner;
- owner-provided process-exit evidence, or for a peer, the retained identity/window and cleanup status;
- final state: `complete`, `incomplete`, or `unsupported` for commands and Pi children; for peers, native turn state and the correlated bounded answer assessed (or a blocked/timeout evidence gap), plus separate process state (`retained` or native-host-proven removed/exited).

For commands and Pi children, use `complete` only when the selected owner reports the expected result and proves that no process owned by the interaction remains. A peer's assessed settled turn does not imply process cleanup. A request or acknowledgement to cancel, interrupt, close, or terminate is never sufficient process-exit evidence.
