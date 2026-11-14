// Claude Code PreToolUse hook: applies Pi's command-safety policy to Bash calls.
//
// The policy is imported from Pi's deployed extension so both harnesses judge
// commands identically. Pi confirms destructive commands in the main session
// and blocks them in subagents; Claude Code marks subagent calls with
// `agent_id`, so the same split maps to "ask" and "deny".
import { homedir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const policyPath =
  process.env.COMMAND_SAFETY_POLICY ??
  join(homedir(), ".pi/agent/extensions/command-safety/policy.ts");
const { inspectDestructiveCommand, inspectDiscoveryCommand } = await import(
  pathToFileURL(policyPath).href
);

let raw = "";
for await (const chunk of process.stdin) raw += chunk;
const input = JSON.parse(raw);

if (input.tool_name !== "Bash") process.exit(0);

const command = input.tool_input?.command ?? "";
const isSubagent = input.agent_id !== undefined;
// The rm rule resolves relative targets against the session's directory.
if (input.cwd) process.chdir(input.cwd);

const decision =
  inspectDestructiveCommand(command, { isSubagent }) ??
  (isSubagent ? inspectDiscoveryCommand(command) : undefined);

if (decision?.block || decision?.confirm) {
  process.stdout.write(
    JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: decision.block ? "deny" : "ask",
        permissionDecisionReason: `command-safety: ${decision.reason}`,
      },
    }),
  );
}
