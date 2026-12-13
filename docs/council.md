# Council milestones

Council is a dotfiles skill. Profiles choose how each seat runs. The subagents
plugin owns execution and delivery. Goals can pursue an objective involving
Council, but neither needs to know the other's implementation.

| Milestone | Acceptance |
| --- | --- |
| 1. Command ownership | Pin a subagents revision without a bundled Council. Only dotfiles supplies the skill. |
| 2. Portable seats | Three stable profile names; machine-specific routes and permissions stay in profiles. |
| 3. Review policy | Independent readiness decisions, shared evidence, optional per-seat scores. |
| 4. Convergence | Verify findings, repair only when authorized and stop when further work isn't justified. |
| 5. Goals composition | Check child delivery, evidence and continuation without a Council-specific evaluator. |
| 6. Workflow trials | Exercise review, plan, repair, threshold and implementation objectives; distinguish offline checks from live evidence. |
| 7. Rollout | Document examples and verify command ownership and profile discovery on each target before use. |

Source changes and offline checks precede activation. Refresh installed packages,
apply profiles and run live panels only as separately authorized.

## Acceptance trials

Use a small known change and a plan with an explicit constraint. Keep the
same evidence when comparing panels. Record any verified defect, rejected
finding, decision change, elapsed time and reviewer that changed the outcome.

| Request | Expected behavior |
| --- | --- |
| `council this` | One assessment, no edits or scores. Missing seats mean incomplete. |
| `council this plan` | Challenge assumptions and alternatives against the constraint. No implementation. |
| `council this and fix the issues` | Reproduce and repair confirmed defects. Verify the fix; decline optional scope. |
| `council this until every reviewer scores it at least 9.5` | Keep the floor out of briefs. A 9, 10, 10 panel misses. Don't reroll an unchanged target. |
| `/goal Get this implementation through Council with no blockers` | Wait for all required reports and checks. A missing report cannot pass; nonblocking limitations need no score. |

Offline, check that explicit `/skill:council` requests expand to the skill
with their arguments intact and don't start Goals. Use the Goals fixture
to check that a delivered child report reaches the evaluator alongside
the objective. Scripted replies can't verify natural-language skill selection,
review quality, repair decisions or live provider access.

## Rollout on each machine

1. Inspect the rendered Pi settings and any [package source override](private-overlays.md#pi-settings).
   A local replacement must also omit the bundled Council. Refresh the
   subagents checkout to the selected revision before enabling the skill.
   Don't rely on discovery order to resolve duplicates.
2. Review the [Sol template](../dot_pi/agent/agents/council-sol.md.tmpl) and
   [staged profile examples](../.chezmoitemplates/native-agent-definitions/README.md).
   Sol follows the GPT provider map. Opus and Neon are **not** automatically
   installed. Retain existing trusted profiles or provision the named seats
   for this host. A different provider may need a different model identifier.
   Confirm workspace trust and permission scope separately.
3. After the approved dotfiles apply, start fresh Pi in the target project.
   Inspect command sources without prompting a model:

   ```sh
   printf '%s\n' '{"type":"get_commands","id":"sources"}' |
     pi --mode rpc --no-session |
     jq -c 'select(.id=="sources") | .data.commands[] |
       select(.name=="skill:council" or .name=="goal") |
       [.name,.sourceInfo.path]'
   ```

   Expect one `skill:council` from the managed user skill, never a plugin
   or project shadow. If using Goals, expect one `goal` from the chosen
   extension. Inspect `subagent_capabilities` with search `council` for
   all three intended profiles. Discovery alone doesn't prove execution.
   Stop on unexpected sources, absent controls or unavailable profiles.
4. With live review authorized, start with a bounded read-only trial.
   Verify that three independent reports arrive before trying repairs.

## One-shot objective

```text
/goal Implement the parser change in the approved plan. Use subagents for
independent work. Fix confirmed in-scope issues. Keep going until npm test
passes and Council finds no blockers on the final revision. Don't publish.
```

Use a single input message. Add an explicit per-seat floor only when that
is the desired outcome. Goals can continue after an early answer, not
override a budget, an unavailable seat or a lack of justified next steps.
