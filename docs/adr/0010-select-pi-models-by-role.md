# ADR-0010: Choose Pi models separately for conversation and autonomous work

**Status:** Accepted
**Date:** 2026-12-12
**Related:** [Pi model providers and planner overrides](../private-overlays.md#pi-model-providers)

Use GPT-6.3 Astra at **medium** effort for the main Pi conversation and **high** effort for the explicitly delegated interactive planner. In daily use, the operator found the 6.2 models difficult to collaborate with. That experience outweighs a small advantage on a rubric that never measured how much steering the conversation required.

Keep autonomous agents on their own model and effort settings. In particular, the worker stays on GPT-6.2 Sol low, maker and evidence on Sol high, and independent reviewers on Claude Opus 5.5. Ordinary `/plan` stays in the main conversation; it does not automatically switch to the planner's model or effort.

## What the trials measured

Three rounds used Pi 1.8.0 with GitHub Copilot and anonymized answers graded by Claude Opus 5.5. Scores are comparable within a row only.

| Exercise | Result | What it tells us |
|---|---|---|
| Four single-turn tasks without tools | Sol 6.2 high 19/20; Astra 6.3 medium 17/20; Astra 6.3 high 20/20 | Medium took 40 seconds across the four answers versus 85 for Sol. This was the only round that included medium. |
| Two read-only repository investigations, two runs each | Sol 6.2 high 40/40; Astra 6.3 high 37/40 | Both averaged about 33 seconds per two-turn session. Across four sessions, estimated cost was $0.38 for Sol versus $1.51 for Astra. |
| Two runs of a planning task with a follow-up | Astra 6.2 high 16/20; Astra 6.3 high 15/20 | Mean time fell from 60 to 33 seconds with 6.3. This round did not use the installed planner instructions. |
| Two runs using the planner instructions and a mid-task constraint change | Astra 6.2 high 18/20; Astra 6.3 high 16/20, averaged per run | Mean time was 241 versus 219 seconds. All four revised plans scored 5/5 for technical correctness. One 6.2 run required a retry. |

Half the final rubric measured workflow fit. The judge also favored a concrete credential-continuity proposal over flagging an unresolved account-identity requirement. Credential continuity does not prove account identity. That scoring choice is debatable, and neither approach was implemented in the trial.

## Consequences

At the [Copilot rates used in the trials](https://docs.github.com/en/copilot/reference/copilot-billing/models-and-pricing), Astra cost four times as much per token as Sol, including cached reads. We accept that premium for interactive work. The trials don't establish that 6.3 is a better autonomous worker or that medium is the optimal effort.

The initial rollout uses machine-local settings and planner overrides. A fresh checkout does not inherit them. Verify the effective model and effort at cold startup: a model appearing in the picker after discovery does not prove Pi selected it at launch.

For future interactive comparisons, have the operator assess real conversations, including corrections, repeated instructions and recovery after a change of direction. For autonomous work, compare tested changes on identical tasks. In both cases measure elapsed time and estimated cost **through acceptance**, including retries and human intervention.
