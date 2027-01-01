---
name: atta-work
description: Route ordinary Atta investigations, recurring operational artifacts, playable POCs, features and bug fixes through bounded Pi work; use for natural requests to investigate, make a report, try an idea, implement or explicitly push a PR.
---

# Atta work

## Choose the native lane

Recognize ordinary dictated/task text; do not demand slash commands, tokens or a phase approval loop for direct/visible work. Default ambiguous task text to investigation. Ask only when an unresolved choice changes the problem or introduces consequential effects.

Use direct Pi work or the existing `subagent` tool for visible collaboration. Use Rex for new Pi workstation workflows on macOS and Fedora, including Fedora as a primary workstation or a Mac-driven Rex Server. Leave existing sessions with their actual host. Use the actual host: the selected host owns panes and pi-interactive-subagents owns child run/session delivery. For an explicit native Rex request, load the `rex` skill and follow the installed Rex CLI guide for panes/tabs, live CLI-agent peers, messaging and bounded waits; do not substitute Herdr or limit peers to fixtures. An acknowledgement is NOT completion: assess the correlated native result and require separate exit evidence only when claiming process closure. Do not manufacture an awaitable bridge, timer, reporter or lifecycle controller. Missing capabilities mean report the specific gap, not switch hosts.

### Route ordinary requests

Honor explicit workflow, direct-only, planning, todo, reviewer, validator and collaborator requests first. Otherwise choose once from the current request and advertised catalog. Never run a recipe just to discover or approve it.

- Answer questions and make small, obvious edits directly. For a bounded repository investigation needing a separate evidence pass, prefer advertised `user/atta-investigate`; never turn an investigation into a repair.
- For a requested feature or fix that benefits from independent checks, prefer advertised `user/atta-task`. Call `workflow_run` with that name, a concise selectionReason, and the implementation JSON below as one string in `args`. Carry forward the agreed scope, constraints and acceptance criteria. Use `established` for an existing pattern or `open` for a design choice the user has delegated. Clarify consequential unknowns first.
- Don't turn discussion or examples into edit requests. If a route isn't advertised, use ordinary direct work or collaboration. Never grant trust automatically.
- While an `atta-task` run is active, do not start another writer or edit directly in that workspace. Defer new edits until the run settles and its report is reconciled. If completion is unknown, check active runs and workspace state first.
- For background runs, return the run ID and stop. Inspect the report on completion. Do not duplicate work or replace required independent review or validation.

Explicit entry points:
- `/atta-investigate task text`: single read-tool-only repository investigation, automatic eligibility ONLY after runtime exact-version trust. No live telemetry commands.
- `/atta-task {"intent":"implement","task":"Fix the selected behavior","design":"established","acceptance":["focused project check"]}`: explicit override; also accepts investigate, recurring and poc. Raw text means investigate. Recurring requires `reference` plus the specialist skill named in task.
- `/atta-push 123`: separate explicit existing-PR CI/readiness composition, with upstream APPROVE boundary. PENDING is partial; no merge/auto-merge. This is not initial PR creation.

An idle `$atta-task` or `$atta-push` request grants that saved entry once. Ordinary visible/direct work does not need a token. Never silently trust a script or project. Saved scripts are trusted Node code, not a sandbox. Review imported recipe bytes as well as entrypoint bytes before approval: native exact-version trust hashes the entrypoint, not its dependency graph. The push wrapper embeds the authored iterate-pr workflow at render time so approval covers both; no recursive workflow_run or child workflow commands.

## Local maintenance pilot

For a personal maintenance fix only, if `~/.local/state/surely/pilot-v0.3.1/ACTIVE.md` exists, read it before preparing verification evidence. This is a bounded ten-task Surely pilot, not permission to run extra commands, access private data, or weaken checks. Skip employer work, untrusted projects and tasks outside its scope. No marker means no pilot.

## Assign roles and finish criteria

Use the machine-configured agent definitions for model, provider and thinking. For visible subagents, omit the model override and inherit the selected agent's configuration. Parent provides evidence, maker, judge, checker and prose-checker definitions. The existing `gpt` and `claude` provider mapping in `.data/pi/agent/model-providers.json`, extended by the machine's `.data-private/pi/agent/model-providers.json`, renders these definitions through `pi-model-provider`. Only override a model for an explicitly requested model comparison or user selection, retaining the configured provider for its family. Never hardcode a provider or silently switch providers to rescue missing authentication or availability; report the blocker instead.

Trusted role definitions MUST declare runner, model, thinking and permissions before dispatch. Selecting a native worker does not replace the independent reviewer/validator gates; those ordinary role names follow the machine-selected profiles (public Pi defaults or private native Claude). If the selected runner cannot honor the required model or controls, stop/report unsupported instead of changing provider, model or harness.

Saved current-workspace phases use Conductor execution v1. The configured role selects the harness. Judge and prose-checker return JSON verdict and proof without Pi-only controls. On a native Claude machine both require restricted, enabled profiles, a persistent Rex parent and existing Claude workspace trust. No fallback or retry after a missing provider, blocked role or uncertain exit. Dynamic, isolated and interactive paths remain Pi-only; never translate Pi tool overrides to another harness. Per-spawn Pi model/tools overrides are Pi-only. Unsupported Copilot controls are rejected, never dropped or translated.

Keep decomposition in the native caller. Each child gets one role, owned cwd, finish condition, bounded scope, tools and evidence request; no nested delegation. A portable visible launch inherits its trusted definition:

```typescript
subagent({ name: "Evidence", agent: "evidence", interactive: false,
  cwd: assignedWorkspace,
  task: "[bounded task, required evidence and stop condition]" })
```

For a deliberately Pi-only pass, the evidence tool set can be narrowed explicitly:

```typescript
subagent({ name: "Evidence", agent: "evidence", interactive: false,
  tools: "read,bash,codemode",
  cwd: assignedWorkspace,
  task: "Investigate the stated symptom in one evidence pass. Read the relevant domain skill before commands. No mutation, delegation or repair. Return hypotheses with cited evidence, next checks/actions, exact argv/status/output and missing access. Stop after this bounded handoff; do not claim completion from unsupported checks." })
```

Runner, model, thinking and permissions come from the selected role definition; the visible subagent tool does not expose a thinking override. Read the installed native tool schema before supplying overrides; do not turn an unsupported option into a claimed restriction. Bash/MCP/codemode availability is not OS read-only enforcement. Direct live investigations require already approved domain access, unlike the automatic read-only file recipe.

- **Investigate:** one evidence role. Finish with hypotheses/evidence/next checks/actions; no forced repair/review or giant risk report.
- **Recurring:** maker reads the accepted reference and named specialist skill, produces the artifact; one checker checks evidence gaps/conformity only. Do not reopen format/renderer design. Missing reference/skill means blocked.
- **POC:** for an open UX/integration decision, two independent Opus/Luna alternatives, then judge selects one; established design skips alternatives. Maker produces the minimum playable `.artifacts/<native runId>/poc` experiment. Checker drives the central interaction once. Deliver exact launch, proof, limitations and a small iteration plan, not a production suite.
- **Implement:** open decisions use the same two alternatives/judge; routine established-pattern work skips them. One maker owns changes in assigned cwd. Checker runs declared/project-appropriate acceptance; independent judge checks correctness and prose-checker retains upstream prose review initially. Admit at most two targeted fix/recheck passes for concrete counterevidence only. Missing access, execution/protocol failure, repeated shared-premise failure or unresolved cap means explicit partial, preserving work. No validation marathon.

For investigate and recurring work, collect evidence to close the decision, not to fill a packet:
- When continuing, start from the existing report and missing acceptance. Reuse valid saved evidence; prioritize unresolved decision-changing required gaps and state the next distinguishing query for each.
- Headline compatible populations. Unrelated populations are diagnostic, not causal share; distinguish already-scored failures from unscored or missed customer impact.
- Record cited direct answers, remaining required reads and uncertainty in the existing report/gap list (maker only) or returned evidence handoff; do not create a new tracker or require a report for ordinary investigation. Required reads come from the task, acceptance or applicable domain contract; suggested human next checks do not make an investigation incomplete. No exhaustive packet unless required. Unresolved required reads cannot be complete.
- The recurring checker flags direct answers and remaining required reads against acceptance; only concrete changed claims warrant recheck. This adds no forced review to ordinary investigation or automatic recurring repair/recheck loop.

The existing Pi-only saved recipes retain their explicit phase-specific Pi model/tool overrides; those are not portable Copilot launch controls. The saved recipe uses native per-child `timeoutMs`, workflow run ceiling and usage budget gates. Budget is checked between completed phases, not a hard dollar sandbox. Visible children do not inherit these saved-engine timers; do not claim a visible hard execution ceiling. Checkpoints are write-only, not restart resume.

## Preserve the useful handoff

Maintain owner, finish condition, direction, current revision, proof and blockers in the native report/checkpoint trail; do not add another controller/tracker. One writer retains dirty/partial work in assigned cwd. No isolation cleanup, automatic integration, reset, push or merge in task work.

For implementation, hand off the revision, changed paths, acceptance criteria, exact evidence, and open findings (location, expected, observed). On repair, identify the finding and the delta. Each gate checks the current revision independently. Repeat required and affected checks; cite why any reused optional evidence still applies. The saved `atta-task` recipe supplies the JSON format; direct work can use concise prose.

Before a success handoff, inspect execution AND business outcome. In the saved engine require `ok` plus validated task_outcome status/code pairs; missing/malformed/blocked/incomplete remains partial. Keep phase proof from the current revision, exact artifact paths, command argv/status/output and omissions. Fixture control-flow tests are not real model/runtime evidence.

Read existing domain skills before commands: availability-review-comment/queue, kusto-analysis, incident-ops-review-content, dd-docs/dd-pup/dd-audit/dd-apm, github, write-like-me/avoid-ai-writing and frontend-design as relevant. Use `pup --read-only` for Datadog evidence and reviews. In direct work, the caller or assigned maker may create or edit a user-requested incident notebook under the Datadog guidance in `AGENTS.md`; a request to investigate alone is read-only, and saved recipes still do not mutate live services. Slack public channels only. Use the project's npmrc, existing lockfile and installed dependencies; do not recreate dependencies or install to hide a missing capability. Respect live credential/service and publishing approval boundaries.
