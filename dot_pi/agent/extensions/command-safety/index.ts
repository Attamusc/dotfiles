import {
  isToolCallEventType,
  type ExtensionAPI,
} from "@earendil-works/pi-coding-agent";
import {
  inspectDestructiveCommand,
  inspectDiscoveryCommand,
} from "./policy.ts";

// Policy lives in a sibling module so the test suite can import it without pi's runtime.
// The sibling must stay `.ts`: pi hands `.mjs` to Node's native ESM loader, whose module map
// is keyed by URL and never invalidated, so a `.mjs` sibling stays frozen at whatever the
// process loaded at startup while `/reload` re-evaluates this file. Any skew between the two
// then surfaces as "(0 , _policy.inspectSomething) is not a function" until pi is restarted.
// jiti transpiles `.ts` itself and re-evaluates it on every reload, so both files stay in step.

export default function commandSafety(pi: ExtensionAPI) {
  pi.on("tool_call", async (event, ctx) => {
    if (!isToolCallEventType("bash", event)) return;

    const isSubagent = Boolean(process.env.PI_SUBAGENT_AGENT);
    const destructiveDecision = inspectDestructiveCommand(event.input.command, { isSubagent });
    if (destructiveDecision) {
      const { reason } = destructiveDecision;
      const deny = (detail: string) => ({ block: true as const, reason: `${reason} ${detail}` });
      if (destructiveDecision.block) return deny("Subagents cannot request approval.");
      if (!ctx.hasUI) return deny("No confirmation UI is available.");

      try {
        const confirmed = await ctx.ui.confirm(
          "Authorize destructive command?",
          `${reason}\n\n${event.input.command}`,
        );
        if (confirmed !== true) return deny("Approval declined or cancelled.");
      } catch {
        return deny("The confirmation dialog failed.");
      }
    }

    if (!isSubagent) return;

    const discoveryDecision = inspectDiscoveryCommand(event.input.command);
    if (discoveryDecision?.block) return discoveryDecision;
    if (discoveryDecision?.timeout && event.input.timeout === undefined) {
      event.input.timeout = discoveryDecision.timeout;
    }
  });
}
