# Pi verification bundle

Phase 1 of the selective Cursor plugin adoption is installed as five shared skills. It works directly through Pi and existing execution owners, independently of the separately managed `pi-workflows` package. Session pickup, Glimpse review, Advisor automation, and the other roadmap phases are not enabled by this bundle.

## Receipt pilot

For public installer mocks run `python3 -B -m unittest discover -s tests -p test_install_surely.py` or `python3 -B -m unittest discover -s tests -p test_install_pi_session.py` from a disposable source export. This never substitutes for an authenticated release download. Keep that separate and explicitly authorized.

On Fedora 44 x86-64 and Apple Silicon macOS, the chezmoi hook runs `install-surely` to install the matching binary and capture adapter from the private Attamusc/surely release. Initial installation needs authenticated GitHub CLI access. Both files must match the pinned SHA-256 values before activation. An unmanaged destination, failed download or checksum mismatch stops the hook and can interrupt apply. Run `~/.local/bin/install-surely --verify` for an offline check of both files and the active link. Old JavaScript snapshots are incompatible.

Follow [Surely capture](../dot_agents/skills/verify-this/references/surely.md) only for an explicit pilot. Installing the pair does not opt a machine into the pilot. The managed pin is v0.3.1. The revised trial is enabled only by a local `~/.local/state/surely/pilot-v0.3.1/ACTIVE.md` marker. Renaming it to `PAUSED.md` pauses the trial. Installing or upgrading Surely does not create a marker.

The revised opt-in pilot (`docs/maintenance-pilot.md` in Surely) compares manual manifest preparation with local v0.3.1-assisted preparation on matched scoped tasks. Use `surely discover ROOT` to list JSON candidates and existing definition paths, then `surely draft ROOT ID [ID ...]` to print a canonical Markdown skeleton for selected stable IDs. Inspect repository and CI sources in both routes. Before any checks run, review scope, completeness, prerequisites, safety, effects, cleanup and bounds, and validate the finished temporary manifest outside the project. Include a build or wrapper and an unknown coverage case to check that drafting does not confer capture eligibility or hide required gaps. Measure the preparation path separately from optional legacy capture; use gate/record only for an independently eligible full manifest of audited leaves. The preparation pilot does not activate capture.

The paired synthetic benchmark exercises ten cases with two required commands each, alternating order against a scripted manual-format baseline. It measures elapsed time and evidence correctness, not human effort. Before making this a default, measure ten matched maintenance tasks per route, including all setup, selection, normalization and reconciliation. Require at least 50% fewer manual actions, unchanged coverage, byte-stable decisions, zero false greens and no added ordinary permissions or unauthorized writes. Record median time to a valid review packet. Keep it opt-in until those conditions are met.

## Choosing a verification action

| Need | Invoke | Durable write? |
|---|---|---|
| verify one target | `verify-this` | local report only |
| define project checks | `create-verification-skill` | approval required |
| audit existing checks | `maintain-verification-skill` | approval required |
| inspect impact | `blast-radius` | no |
| drive a live CLI | `control-cli` | depends on approved command |

Give `verify-this` one concrete change, claim, feature, command, or integration target. It obtains impact scope from `blast-radius`, builds a bounded manifest from an optional matching project definition or inspected repository and CI evidence, and writes a Markdown report. Use `control-cli` only when a check needs live CLI interaction. Creating or changing project checks is a separate, approval-gated action.

## Ownership

Each Phase 1 capability has one owner:

| Capability | Owner |
|---|---|
| General verification orchestration, evidence grading, report, and verdict | `verify-this` |
| Project verification-definition creation | `create-verification-skill` |
| Project verification-definition audit and maintenance proposals | `maintain-verification-skill` |
| Impact and rollback-scope analysis | `blast-radius` |
| Live CLI adapter selection, approval protocol, and cleanup proof | `control-cli` |

The skills do not replace existing owners. Pi tools govern ordinary command execution, and `command-safety` mechanically enforces its recognized destructive-command classes. `pi-interactive-subagents` and the selected terminal host govern visible child execution and lifecycle: Rex for new work and the actual host for existing sessions. Use Rex for new Pi workstation workflows on macOS and Fedora, including Fedora as a primary workstation or a Mac-driven Rex Server. Leave existing sessions with their actual host. `control-cli` adds no pane manager, PTY runtime, process supervisor, status reporter, session store, transcript store, or service wrapper. Missing capabilities are reported as `unsupported`; they do not trigger a tmux, process-control, or service fallback.

## Project definitions and maintenance

Trusted projects may commit one scoped definition at `.agents/skills/verify-<scope>/SKILL.md`. The shared contract defines each check's identifier, target, command or bounded procedure, safety class, required capabilities, timeout, expected signal, failure interpretation, retained evidence, and cleanup obligation. Manual procedures use an explicit target/action/finite-maximum/observation shape, with a finite stopping bound and named observable signal. The project supplies the values without redefining those meanings.

`create-verification-skill` first presents the exact proposed file and requires approval before writing it. `maintain-verification-skill` audits an explicitly supplied definition, proposes a diff, and likewise requires approval before a durable edit. Neither action infers guidance from transcripts or writes `AGENTS.md`, notes, or unrelated skills. If no matching committed definition exists, `verify-this` records scoped checks justified by repository and CI evidence in a temporary canonical manifest outside the repository. Both routes require an explicit coverage judgment against the success claim and blast radius. A scoped `PASS` is possible without a project skill; required gaps stay in the manifest and report and prevent a pass. A matching invalid or stale definition stops its checks and calls for maintenance, not an automatic replacement. Report validation always receives the selected or transient definition so it can compare exact table schemas, capabilities, check IDs, evidence, and cleanup.

## Evidence, reports, and privacy

Every check ends as `pass`, `fail`, `error`, `skipped`, or `unsupported`, with evidence graded `measured`, `observed`, `agent-reported`, or `unverified`. Only measured or directly observed evidence can support a pass. A launch, cancellation, or cleanup request is not proof that a process exited; cleanup must be established through the execution owner's final state.

The Markdown report is the human verdict artifact. Native command output, JSONL, screenshots, or runtime records remain supporting evidence and are referenced with bounded excerpts. Reports are user-local, session-local, or gitignored by default; they are not tracked project output unless the user explicitly chooses otherwise. Do not include credentials, full transcripts, sensitive session content, or unbounded environment dumps. The validator rejects recognizable common credential values in Authorization Basic/Bearer headers, GitHub tokens, AWS access-key IDs, high-entropy generic key/token/password assignments, PEM private-key headers, and URL userinfo. This closed pattern set catches common accidental disclosures; it does not prove comprehensive secret absence. Phase 1 neither indexes transcripts nor forwards them automatically.

Every declared mutation in `control-cli` requires procedural human approval. Before execution, show the exact command, target environment, expected mutation, timeout, and cleanup plan, then obtain explicit approval. `command-safety` separately provides mechanical enforcement for the destructive command classes it recognizes; its existing policy is not weakened by this protocol. Universal executable enforcement for every possible mutating command is deferred and is not a Phase 1 claim. Independent checks may continue when an optional capability is unavailable, but the affected check remains `unsupported` rather than being simulated.

## Provenance and updates

Each managed skill contains `UPSTREAM-SKILL.md`, preserving its pinned Cursor source, and `UPSTREAM.md`, recording the source path and commit, MIT license, ownership boundaries, local deviations, and re-sync procedure. When updating a skill, fetch the exact upstream revision, keep the preserved source byte-identical, review the adaptation against the shared contracts, update the commit/license/deviation record, and run the agent tests and portability check.

Phase 1 supports direct skill invocation regardless of package availability. The separately managed `pi-workflows` pin and activation status are documented in [Pi workflows](pi-workflows.md); no workflow can resume execution across a process or host restart.
