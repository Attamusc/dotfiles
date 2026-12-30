---
name: verify-this
description: "Verify one change, claim, feature, command, or integration with bounded checks, graded evidence, and a canonical Markdown report. Use for 'verify this', 'prove it works', or 'did this fix it'."
---

# Verify This

This skill is the single front door for verification. It owns target selection, the check manifest, evidence grading, and the final verdict. It selects repository-evidenced checks but leaves project tests, blast-radius analysis, command and process execution, contract methodology, GitHub, and browser automation to their existing owners.

Read `references/verification-definition.md` and `references/verification-report.md` before planning or running checks.

## Procedure

### 1. Define one target

Restate exactly one change, claim, feature, command, or integration as a falsifiable success claim. Record the included and excluded boundaries. If the request contains independent targets, ask the user to select one; do not combine verdicts.

Record the repository state and pre-existing changes. Never reset, clean, checkout, overwrite, or include unrelated work to obtain a result.

### 2. Choose the manifest source

Derive a narrow scope name from the target. In a trusted project, prefer the single most specific matching, committed `.agents/skills/verify-<scope>/SKILL.md` when one exists. Do not merge definitions or create one automatically. Inspect the chosen definition for applicability and staleness; if invalid or stale, stop its checks, retain them as `skipped` or `error` as appropriate, and recommend `maintain-verification-skill`. Do not bypass the stop by redrafting its commands.

Otherwise, inspect relevant repository instructions, CI jobs (including filters, setup and working directories), test/build configuration, and the changed paths and their consumers. Select checks that exercise the scoped success claim, not every command CI runs. Record the source and what each check proves. If using Surely v0.3.1's optional local discovery or drafting, follow `references/surely.md`; neither command is necessary to build a manifest.

For this route, write a temporary canonical definition-shaped manifest in a user- or session-local directory **outside the repository**, not in a project skill directory. No committed definition or new skill is required. Validate either manifest source before executing checks with `node ~/.agents/skills/verify-this/scripts/validate-verification.mjs definition <path>`; exit status 0 is required. The validator emits bounded section/field errors, not artifact content. Validation checks structure, not whether the checks are safe, current or sufficient.

### 3. Establish blast radius

Invoke the `blast-radius` skill with the target, success claim, selected definition, and relevant diff or plan. Carry its affected paths, contracts, rollback scope, verification implications, and unknowns into the manifest and report. Do not recreate or broaden its analysis.

For a contract-specific target, invoke `verify-integration` and follow its methodology rather than copying it here. Compose with `tdd`, `github`, or `playwright-cli` only when a manifest check requires that owner's capability.

### 4. Build the bounded manifest

Before execution, list every planned check. Checks from a project definition retain their stable IDs and order. Assign additional repository-evidenced checks the lowest unused positive `CHECK-<n>` identifiers in planned order. For each check record:

- target and purpose;
- exact command or bounded manual procedure;
- safety class (`read-only` or `mutating`);
- required host capabilities and execution owner;
- timeout or objective stopping condition;
- expected pass signal and failure interpretation;
- bounded evidence to retain;
- cleanup obligation and proof.

Reject checks that lack an objective pass signal, a bound, a justified relationship to the target, or a valid execution owner. Keep rejected and unavailable checks visible; record them as `skipped` or `unsupported` according to the report contract, never as passes.

Make an explicit coverage judgment before running anything: map each in-scope success condition and affected contract to required checks and name any unresolved assumptions or gaps. Neither a committed definition nor discovery establishes completeness. For an unmet or unknown requirement with no justified executable check, keep a required entry with a bounded manual procedure for observing the missing signal, not a guessed command. If it cannot run, report it as `skipped` (or `unsupported` if a declared capability is unavailable). Do this even when there are no runnable checks. Use such entries in the transient manifest to represent stopped or missing checks when an invalid definition cannot serve as report input; identify that definition and the validation errors under limitations. This reporting manifest does not authorize execution. Validate the final selected or transient definition-shaped input before execution; drafting and editing do not carry forward an earlier validation.

### 5. Execute through existing owners

If the user requested Surely capture, apply `references/surely.md` before launching anything.

Use Rex for new Pi workstation workflows on macOS and Fedora, including Fedora as a primary workstation or a Mac-driven Rex Server. Leave existing sessions with their actual host. Invoke `control-cli` for every live CLI or interactive check. It selects Pi `bash` plus `command-safety`, `pi-interactive-subagents` on the selected host, or an activated `pi-workflows` runtime and governs preflight, approval, timeout, capture, cleanup, and exit proof. Never implement a substitute controller or bypass its mutation approval.

Execute only manifest checks. When a required capability is unavailable, record `unsupported` and continue only independent checks. Preserve bounded output or a reference to the owner's native record. Native JSONL, session records, transcripts, screenshots, and command output are supporting evidence, not another verdict store.

### 6. Close every manifest entry

Give every planned check exactly one terminal status: `pass`, `fail`, `error`, `skipped`, or `unsupported`. Give each exactly one evidence grade: `measured`, `observed`, `agent-reported`, or `unverified`.

A `pass` requires `measured` or `observed` evidence. Agent summaries remain `agent-reported`; do not promote them to observations. Prefer measured evidence when evidence conflicts and preserve the disagreement. A check with required but unproven cleanup is `error`, not `pass`. A cancellation or termination request is not exit proof. If a check never started and created no state, preserve the declared cleanup action and use the report contract's never-started evidence rule. Never claim cleanup ran when it did not.

For a Surely capture pilot, replay the packet and check the actual recorded outcomes against every manifest entry. A current packet is supporting evidence only; it is neither approval nor a verdict.

### 7. Render the canonical report

Render the report exactly as required by `references/verification-report.md`, including every required section and every check in both the results and cleanup tables. Put bounded excerpts in evidence references and list all skipped, unsupported, invalid, stale, or rejected checks and all blast-radius unknowns under limitations.

The verdict is exactly `PASS`, `FAIL`, or `INCOMPLETE` under that contract. Validate the rendered report with `node ~/.agents/skills/verify-this/scripts/validate-verification.mjs report <path> --definition <selected-or-transient-definition-path>` and do not report or accept it unless the command exits 0. The absence of a committed definition does not determine the verdict. `PASS` requires justified coverage of the entire scoped claim and qualifying results with proven cleanup. Required coverage gaps prevent `PASS`: report `INCOMPLETE` when no required check failed, or `FAIL` when a completed required check failed, and preserve the gaps in limitations either way. Store the report only in a user-local, session-local, or gitignored location unless the user explicitly approves publication.
