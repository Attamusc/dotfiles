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
