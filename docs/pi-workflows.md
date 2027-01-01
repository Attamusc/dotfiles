# Pi workflows

The managed package source is pinned exactly as
`git:github.com/Attamusc/pi-workflows@8f7ba9c04a1aa3753c620a814c4eaf99043aea6b`.
Host package reconciliation and fresh-Pi smoke are separate gates. The pin
in source does not establish whether a particular host has activated it.

## Atta ordinary-work route

`atta-work` is the default skill for investigations, recurring deliverables, POCs,
features and fixes. It selects direct work, available trusted automatic recipes or existing visible collaboration; it does not require a separate planner/todo activation. Explicit planning,
approved todo work and general reviewer/validator contracts remain available.
The five phase roles are `evidence`, `maker`, `checker`, `judge` and `prose-checker`.
The existing specialist skills, packages, MCP configuration and private settings
are preserved. Atta is a locally authored workflow, not an upstream plugin.

Visible launches and ordinary saved phases inherit the selected agent’s configured
model and provider. The five phase agents and the saved Opus/Luna comparison
use the machine’s `gpt` and `claude` provider mapping. Missing authentication
blocks that route; it does not trigger a provider switch.

Saved recipes run headlessly, separately from visible children. `atta-task` accepts structured intent/acceptance; raw task text means
investigation. Recurring work needs an accepted reference and named domain skill.
`atta-push` handles an existing PR, not initial PR creation; APPROVE and no-merge
boundaries remain. New sources are untrusted until their exact versions receive
native approval. Installing them does not authorize automatic execution.

Saved runs preserve the package's existing 60-minute run ceiling; this migration
does not export a timeout override. The managed mise environment limits saved
helper concurrency to 2 per Pi process; additional helpers wait for a slot. Start
a fresh Pi process with that environment after deployment. These limits do not
govern visible Herdr children, open chats or review-pass counts. Per-phase budgets
and outcome reports do not provide OS containment or a hard dollar guarantee.
An execution success without a valid completed task outcome remains partial.
Ordinary investigation may finish with useful evidence and human next checks;
optional follow-up ideas do not make that outcome incomplete.

### Implementation handoff and ten-task pilot

The skill handles trivial edits directly. For a scoped feature or fix that
benefits from independent checks, it can select `user/atta-task` and pass the
same JSON as the explicit example below. Use `established` for the normal
maker loop or `open` to compare alternatives first. Run one writer per workspace. Wait for the completion report before starting another edit, including direct edits. This is operator guidance, not a lock.

Approve the reviewed version with `/workflows trust approve user/atta-task`.
This lets Pi select it automatically without per-run approval. Revoke with
`/workflows trust revoke user/atta-task`.

To force the implementation route explicitly, for example in a disposable
fixture with an existing parser and tests:

```text
/atta-task {"intent":"implement","design":"established","task":"Reject empty input in the fixture parser","acceptance":["Empty input returns an error","Existing valid inputs still parse","Run the parser tests"]}
```

After `task_outcome`, the maker returns one JSON object as its entire final message (6,000 characters maximum):
`{"revision":1,"paths":["src/parser.ts"],"evidence":"node --test: exit 0, 3 passed","delta":"Reject empty input"}`.
On repair, cite the finding phases in the delta. Paths are workspace-relative
claims, not access grants. Revision numbers count writer passes, not Git hashes.
The request supplies acceptance; if omitted, the task itself is the criterion.

The checker, judge and prose checker each report fresh evidence on every pass.
The Pi checker reports through task_outcome. Judge and prose-checker use a
runner-neutral answer, e.g. `{"verdict":"completed","proof":"..."}`, with
completed, needs-fix, blocked or incomplete verdicts. The Opus alternative is a
separate judge invocation. A native Claude phase uses the restricted role,
not a model override, and never synthesizes a Pi tool result.
A `needs-fix` response must be one JSON object with string fields `location`, `expected`
and `observed`. The recipe attaches the phase ID and gives the maker only the
latest findings to address. Each rechecker gets its own previous proof when
bounded, never a cached pass. Rerun mandatory and affected checks. Explain why
unaffected optional evidence still applies. The report keeps `handoffs` and
raw phase `history`; neither a well-formed packet nor a successful process proves
correctness. A malformed packet, blocked check or exhausted second repair leaves
a partial result. The $8 and 40,000 output-token gates stop new phases, not work already in flight. Preserve work and reconcile before retrying. No auto-integration.

After source review and activation, sample the next ten authorized, independent
implementation tasks. Use the existing run reports, not a new tracker. For each,
note first-pass acceptance, requests for missing evidence, repairs tied to findings,
checks repeated without a relevant change, missed required checks, elapsed time
and reported cost. Include partial runs and mark unavailable samples unknown.
Compare with similar direct handoffs; don't infer quality from routing counts.
Investigate any missed required check before widening use. Do not replace independent reviewer/validator gates.

## Pi Goals

The public Pi settings pin `git:github.com/Attamusc/pi-goals@9bed238e9d2cb85005b446dbb71ebcd9a33eb735`.
Remove any direct Pi Goals entry from private `extensions` before switching.
Don't add a second package or pass `-e`.

For development, merge this into `.data-private/pi/agent/settings.json`,
using your checkout directory, not its entry file:

```json
{
  "packageSourceOverrides": {
    "git:github.com/Attamusc/pi-goals@9bed238e9d2cb85005b446dbb71ebcd9a33eb735": "~/projects/github.com/attamusc/pi-goals"
  }
}
```

The override replaces the exact pin in place. Update its key when the pin
changes or remove the mapping to restore the managed package. Start a fresh
Pi session after switching sources and check that `/goal` appears once.

- The driving agent interprets conversational requests without a separate
  classifier. It can call `start_goal` after setup, or `resume_goal` or
  `clear_goal` for a paused, blocked or stalled goal. Each fresh user turn
  permits one successful change. New input or settlement expires the request.
  Use slash commands when you want deterministic control.
- `/goal --check npm test` requires that exact Bash command to succeed on an
  unchanged Git worktree. Use a command that is safe to repeat.
- `/goal --check npm test :: Fix the failure without weakening assertions`
  also asks a tool-free evaluator to assess the objective. Without `--check`,
  completion relies on that assessment alone. Citations don't prove correctness.
- `/goal` opens the floating inspector in the TUI or reports status in RPC.
  Press `h` for checkpoint history and `Esc` to return. Saved outcomes survive
  reload; they do not certify the current workspace.
- `/goal pause` stops new continuations, not running jobs.
  `/goal resume` starts a fresh budget; `/goal clear` removes the goal.

Goals doesn't authorize new actions or override a workflow's stopping rules.
It judges the objective, not a built-in list of skills. When a review matters,
name the acceptance criteria and the required final assessment. Report the
revision, checks, seat outcomes and open issues together. Evidence excerpts
are bounded: put the decision and any requested score first. Missing evidence
isn't a negative vote or proof of success.

## Council: direct review, not a saved recipe

The [dotfiles skill](../dot_pi/agent/skills/council/SKILL.md) owns review
policy. The three profiles choose execution locally. Subagents delivers
the reports; Council verifies findings. A plain review neither edits files
nor asks for scores. A requested floor applies individually, never on average.
See [Council milestones and checks](council.md).

For an offline composition check, run `npm test` in the Pi Goals checkout
with Pi 1.10.0 and Node 22+. The host fixture in `test/host.test.mjs`
delivers a simulated 9.2 report for a 9.5 objective. Verify that evaluation
waits for delivery, the next turn receives a continuation and the fixture
stalls rather than completing. The judge is scripted; this checks ordering
and evidence transport, not real reviewer judgment or command discovery.

## Security and runtime boundary

Saved workflow TypeScript is trusted in-process code. Dynamic source alone is
permission-sandboxed. Node 24 does not by itself disable `$workflow`: the
extension probes absolute Node 25+ executables on PATH as well as its current
runtime. A working permission probe is required; there is no unsandboxed
fallback, and activation must not change the host's Node selection implicitly.

Direct verification skills remain usable without the package. Workflow JSONL
and checkpoints provide audit and reconstruction evidence; they do not resume
work or continue execution across a Pi or host restart.

## Optional Bun startup patch

The [workflow patch](pi-workflows-193c9ed-skip-bun-probe.patch) targets
`193c9edf7f2104704877588cf40c4460b45c7e48` (SHA-256
`98f46666b6a3ddda54b185d01c2d2b57a507a726f7433060861f91388ea8c862`). In
Bun-hosted Pi, it skips launching Pi itself as a candidate for the external Node
sandbox. PATH ordering, canonical-file checks, the permission handshake and
sandbox flags stay the same. The patch is inactive and does not change the managed pin.

In a staged Pi 1.8.0 test, both arms used the same local package identity and
profile, `--offline --no-mcp --no-session`, no outbound network access, and an
empty todo fixture store. The workflow source differed only by the patch. After
one excluded warm-up pair, seven alternating pairs took a median of **749 → 558 ms**
to repaint input and enter resource discovery (7/7 improved). First editor repaint
alone took **404 → 380 ms** (4/7 improved, ranges overlapped). The registry and
schemas matched (23 tools, 16 active tools, 28 commands). This does not measure
resource-discovery completion, authenticated Pi, or the managed profile.

The patched source passed three focused runtime tests and seven sandbox-denial
tests. The native fixture also preserved the registry after `/reload`. With no
compatible Node on PATH, the dynamic tool stayed unavailable and saved commands
remained. The patch applies to the exact pin and produces the tested source
byte-for-byte.

Before opting in, stage the patched package and its dependencies at a stable
local path and check the intended workspace for duplicate project package
entries. Use [exact-source substitution](private-overlays.md#pi-settings)
instead of adding the local package alongside the Git pin. Removing the override
restores the managed source on the next settings render. Override and rollback
were rehearsed in staging; neither was applied to the live profile.

## Managed workflow disposition

Eleven saved workflows are managed: the original eight plus three Atta recipes.
The saved workflow owns `/deep-review`; the direct structural-review prompt is
`/deep-code-review`, avoiding duplicate command registration. `report-validate`
is the original tool-free automatic validator: it discovers repository containment
with inert filesystem inspection, reports VCS status as unavailable, and never
invokes Git, jj, hooks, fsmonitor, filters or another repository-configured program.
`atta-investigate` is additionally automatic-eligible only after native exact-source
trust; its intended read-tool pass is not universal read-only containment or live
query authorization. `resume-status` remains explicit and status-only because VCS
status can execute repository-configured programs; it never resumes work.
It sends only VCS status and an optional explicit workspace text handoff to
one tool-free scout. It does not discover tracker records or sessions.
Treat the status as evidence, not permission to mutate files.
Before approving `resume-status`, `report-validate` or `verify-claims` on
another machine, confirm the paired runtime turns `tools: []` into
`--no-tools`. An older engine can silently inherit default tools. A source
typecheck against a package pin does not test the actual child launch.

`deep-review` captures a single bounded text patch (12 changes, 80 KiB total).
Each judge task including rubric and scope must fit 56 KiB, leaving 4 KiB
for native instructions. An oversized task stops review before fan-out.
Oversized synthesis retains the per-file notes without a verdict.
No argument compares committed HEAD with its branch base. `HEAD` or another
single Git revision compares that commit with tracked working files, excluding
untracked files, submodule dirt and clean filters. `A..B` uses both commits;
`A...B` starts at their merge base. `jj:REV` uses jj's recorded change without
snapshotting the worktree. Reviewers receive the captured hunks, rename and
deletion evidence, not instructions to reopen current files. The report
identifies the endpoints and patch hash. Empty comparisons are not approvals.

Chezmoi embeds `iterate-pr` in `atta-push` at render time. The approved
entrypoint covers both sets of bytes and loads without sibling files. Missing
pass usage stops iteration without inferring zero spend.

| Workflow | Disposition | Invocation / boundary |
|---|---|---|
| `atta-investigate` | Atta | automatic; bounded repository evidence, intended read tool; no live-query grant |
| `atta-task` | Atta | automatic; one writer, task-outcome checks, at most two concrete implementation fix passes; no integration/push/merge |
| `atta-push` | Atta | explicit; existing-PR composition of `iterate-pr`, APPROVE before effects; never merge |
| `deep-review` | retained | explicit; bounded read-only review |
| `diagnose-and-fix` | deferred | Package isolation exposes mutable jj identities and cannot guarantee that reviewed bytes equal integrated bytes. Use the `diagnosing-bugs` skill directly. |
| `investigate` | retained | explicit; bounded read-only investigation |
| `iterate-pr` | retained | explicit per-run approval names repository, PR, network/credential use, and commit/push/reply effects |
| `jungle-book` | retained | explicit; bounded read-only classification |
| `mine-workflows` | retained | explicit; bounded transcript-as-data analysis; proposals only |
| `portability-phase` | deferred | Package isolation cannot faithfully materialize every captured Git/jj tree entry without a second VCS serializer. Run `scripts/check-portability.sh` directly and use the normal review/commit workflow. |
| `report-validate` | retained | automatic; one bounded tool-free validator over contained artifact bytes |
| `resume-status` | retained | explicit; bounded status report only |
| `verify-claims` | retained | explicit; bounded read-only verification; document content is untrusted data |

No retained workflow calls package isolation, integration, or isolation cleanup.
`iterate-pr` preserves its approval boundary before network, credential, commit,
push, or reply effects. Denial leaves the invoking tree unchanged.

## Checking reports and claims in another repository

Run these personal commands from a repository root. No project recipe copy is
needed. Review what the model will receive before approving a run: the report
and linked files, or document claims and relevant repository evidence. Use only
material appropriate for the selected providers.

- `/report-validate reports/weekly.md` compares the report with local artifacts
  linked using inline Markdown, e.g. `[results](data/counts.csv)` relative to
  the report. Use self-contained evidence with explicit figures and units.
  No Git status or remote links are fetched. One scout gets the supplied text,
  no tools. Limits: 20 local links, 64 KiB per file, 256 KiB total, 96 KiB for
  the serialized task including instructions. Automatic eligibility requires
  exact-version trust; use **Run once** for an explicit trial instead.
- `/verify-claims docs/claims.md` extracts verbatim assertions from up to
  48 KiB of text, checks up to eight against a repository manifest of at most
  160 files, then asks the configured judge for independent citations. With
  native Claude, use a persistent Pi session in Rex and an already trusted
  Claude workspace. Review omissions, qualifiers and quoted lines, not just
  the overall grade. A matching quote does not prove the interpretation.

For report validation, `INVALID` means a completed check identified a problem
such as a missing file, stale figure or instruction to manipulate the result.
`NEEDS_EVIDENCE` means the evidence is insufficient, including when no local
artifact was linked. A partial result with no verdict means validation did not
complete. `VALID` is a model assessment checked against supplied excerpts,
not proof of the current checkout or arbitrary calculations.

**Runtime requirement:** both recipes use `tools: []`. Use a paired Workflows
and Conductor runtime verified to launch Pi with `--no-tools` (tested locally
at `2274813` and `ccdd567`). Do not approve either on the older public pins:
an empty list there can enable default tools. Trust is local and does not
transfer to another machine.

## Conductor execution and the Pi-only guard

The personal profile pairs Workflows with Conductor execution v1.
Current-workspace saved jobs require exactly one session provider. Upgrade
both packages together and restart Pi before using saved recipes. Profiles
without a provider cannot dispatch these jobs. Dynamic, explicitly isolated
and interactive execution retain the Pi-only guard.

The isolated contract-2 workflow source preserves parsed runner/CLI intent and
canonical origin through discovery and rejects foreign transports before Pi
spawn. Under scope `both`, project Pi shadows of trusted native roles and foreign
CLI user roles fail before precedence can hide them, including complete user
roles. Ordinary Pi overrides and explicit `cli: pi` remain. This is a
Pi-only workflow guard, not a foreign workflow executor or budget transfer. Changing the
managed source pin does not reconcile an already running host installation.

Common delegation guidance uses definition defaults for runner, model, thinking
and permissions. Existing saved recipes retain intentional Pi-only phase
model/tool overrides; unsupported Copilot controls are rejected, not dropped.
Ordinary reviewer/validator names inherit machine-selected profiles: public Pi
defaults or private native Claude. The explicit history-mining recipe retains
the Pi-only `workflow-reviewer` role. Structural review, investigation challenge
and pattern classification use `judge` without model or tool overrides. A
native selection requires the paired Conductor runtime and existing workspace
trust. Do not deploy these recipes on an older Pi-only host.

Opt-in `worker-copilot` and `worker-copilot-readonly` templates live only under
`.chezmoitemplates/native-agent-definitions/` and are never emitted into discovery
roots by ordinary apply. The coding role reuses the ordinary worker-body partial;
the follow-up has separate reader instructions. Current baseline subagent4e74606
and workflows1614faf ignore new runner fields and can route these roles as Pi;
they are not fail-closed native consumers. Do not activate templates until all
compatible packages are installed and every consuming owner confirms reload,
under the separately approved ordered rollout. Deactivate native definitions
before any consumer downgrade. No autoloaded destination wrapper is supplied.

Native task MCP bindings explicitly use the current trusted host's absolute
Node and HOME, never saved-record or project runtime values. Captured scope cwd,
single-token store override (including empty) and stable managed actor bind the
same store without child environment inheritance. File/shell approvals are
broad trusted-job grants, not an OS/path sandbox or certification of all global
native plugins. Later native acceptance must use these rendered staged templates
in isolated trusted-global resource roots; parser fixtures do not prove actual
CLI argv, permissions or restricted-profile resume.

## Candidate checks and host activation

API, dynamic, and package harnesses accept only a real clean detached Git
worktree whose full `HEAD` equals the exact pin. Every harness requires the
candidate-owned TypeScript compiler. Modified tracked files and untracked
non-ignored files fail closed; ignored `node_modules` installed inside the
candidate is permitted. Marker-only directories and archives are rejected.
Prepare the disposable candidate without changing the source checkout:

```sh
git -C "$PKG" worktree add --detach "$TEST_ROOT" "$PIN"
node scripts/check-pi-workflows-package.mjs \
  --candidate "$TEST_ROOT" --revision "$PIN"
```

Pi is a standalone release at `~/.local/bin/pi` on macOS and Fedora. The
Fedora bootstrap verifies the pinned archive before installation. Built-in MCP reads the merged
`mcpServers` configuration without the adapter package. The setup hook is
content-addressed to public and private settings. If its execution is
separately approved on a host, it reconciles configured Git pins
with per-package `pi update --extension` calls before installing Herdr's
managed Pi integration. Unpinned checkouts are left for a separate update.
On a fresh host, the first online Pi startup installs missing declared packages;
that first install can run package lifecycle scripts. Existing unpinned checkouts
are not refreshed merely by starting Pi. The pinned-package update command also
installs a missing configured checkout.
There is no second installer, package symlink, tmux/cmux fallback, lifecycle
manager, or status reporter.

Each host needs separately approved reconciliation, followed by a fresh-Pi
package listing, `/workflows` check, and live workflow smoke. Run that smoke
from a fresh terminal and expect the eleven managed user workflows; project
workflows can add or shadow names. Source validation does not substitute for host
verification. Check the effective package source rather than silently replacing a
machine-local checkout. A resource reload alone does not refresh process environment.

The candidate's 24 checks covered mocked control flow and native resource discovery;
its real investigation cook-off exercised the visible lane. Those results do not
certify every saved effectful POC/implementation/push path or live permission boundary.
The migration retains explicit trust and source/behavior distinctions rather than
promoting an old smoke result into acceptance of a new source hash.
