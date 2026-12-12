import { existsSync } from "node:fs";
import { dirname, join, parse } from "node:path";
import type { ExtensionContext } from "@earendil-works/pi-coding-agent";

export type JjState = {
  kind: "jj";
  changeId: string;
  currentBookmarks: string[];
  nearestBookmark: string | null;
  ahead: number | null;
  conflicts: number;
  additions: number;
  deletions: number;
};

export type GitState = {
  kind: "git";
  branch: string;
  dirty: boolean;
};

export type VcsState = JjState | GitState | null;

export const JJ_REVSET = "latest(::@ & bookmarks())::@ | @";
export const JJ_TEMPLATE = [
  'if(current_working_copy, "current\\t" ++ change_id.shortest(8) ++ "\\t" ++ ',
  'json(local_bookmarks.map(|b| b.name())) ++ "\\t" ++ ',
  'conflicted_files.len() ++ "\\t" ++ self.diff().stat().total_added() ++ "\\t" ++ ',
  'self.diff().stat().total_removed() ++ "\\n", ',
  'if(local_bookmarks, "base\\t" ++ change_id.shortest(8) ++ "\\t" ++ ',
  'json(local_bookmarks.map(|b| b.name())) ++ "\\n", "step\\n"))',
].join("");

export function findJjWorkspace(start: string): string | null {
  let directory = start;
  const root = parse(directory).root;

  while (true) {
    if (existsSync(join(directory, ".jj"))) return directory;
    if (directory === root) return null;
    directory = dirname(directory);
  }
}

export function parseJjState(output: string): JjState | null {
  const lines = output.split("\n").filter(Boolean);
  const current = lines.find((line) => line.startsWith("current\t"));
  if (!current) return null;

  const [, changeId = "", bookmarkText = "", conflicts = "0", additions = "0", deletions = "0"] =
    current.split("\t");
  if (!changeId) return null;

  const base = lines.find((line) => line.startsWith("base\t"));
  const nearestBookmark = base
    ? (JSON.parse(base.split("\t")[2]) as string[])[0] ?? null
    : null;
  const currentBookmarks = JSON.parse(bookmarkText) as string[];
  const revisionsAboveBase = lines.filter(
    (line) => line === "step" || line.startsWith("base\t"),
  ).length;

  return {
    kind: "jj",
    changeId,
    currentBookmarks,
    nearestBookmark,
    ahead: nearestBookmark ? revisionsAboveBase : null,
    conflicts: Number(conflicts) || 0,
    additions: Number(additions) || 0,
    deletions: Number(deletions) || 0,
  };
}

export function parseGitState(output: string): GitState | null {
  const lines = output.split("\n").filter(Boolean);
  const head = lines.find((line) => line.startsWith("# branch.head "))?.slice(14);
  if (!head) return null;

  const oid = lines.find((line) => line.startsWith("# branch.oid "))?.slice(13);
  const branch = head === "(detached)" ? `detached@${oid?.slice(0, 8) || "unknown"}` : head;
  const dirty = lines.some((line) => !line.startsWith("# "));

  return { kind: "git", branch, dirty };
}

export function formatTokenCount(tokens: number): string {
  if (tokens < 1_000) return `${tokens}`;
  if (tokens < 1_000_000) return `${Math.round(tokens / 1_000)}k`;
  return `${(tokens / 1_000_000).toFixed(1)}M`;
}

export function formatCost(cost: number, subscription: boolean): string {
  let value: string;
  if (cost === 0) value = "$0";
  else if (cost < 1) value = `$${cost.toFixed(3)}`;
  else value = `$${cost.toFixed(2)}`;
  return subscription ? `${value} (sub)` : value;
}

type Branch = ReturnType<ExtensionContext["sessionManager"]["getBranch"]>;

// USD per million uncached input, cache read, cache write, and output tokens.
// https://docs.github.com/en/copilot/reference/copilot-billing/models-and-pricing
const solRates = [[2, 0.10, 2.50, 10], [4, 0.20, 5, 15]] as const;
const astraRates = [[8, 0.40, 10, 40], [16, 0.80, 20, 60]] as const;
const copilotRates = new Map<string, typeof solRates | typeof astraRates>([
  ["gpt-6.2-sol", solRates],
  ["gpt-6.2-astra", astraRates],
  ["gpt-6.3-astra", astraRates],
]);

export function formatSessionCost(branch: Branch): string {
  let recorded = 0;
  let hasRecorded = false;
  let estimated: number | undefined;
  let hasUnknown = false;

  for (const entry of branch) {
    const message = entry.type === "message" ? entry.message : undefined;
    const usage = message?.role === "assistant" || message?.role === "toolResult"
      ? message.usage
      : entry.type === "branch_summary" || entry.type === "compaction"
        ? entry.usage
        : undefined;
    if (!usage) continue;

    const { cost, input, cacheRead, cacheWrite, output } = usage;
    if (message?.role === "assistant" && message.provider === "github-copilot" &&
        cost.total === 0) {
      const billed = "totalFromProvider" in cost ? cost.totalFromProvider : undefined;
      const rates = copilotRates.get(message.model);
      if (billed === false && rates &&
          [input, cacheRead, cacheWrite, output].every(n => Number.isFinite(n) && n >= 0)) {
        const [inputRate, readRate, writeRate, outputRate] =
          rates[input + cacheRead + cacheWrite > 272_000 ? 1 : 0];
        estimated = (estimated ?? 0) +
          (input * inputRate + cacheRead * readRate + cacheWrite * writeRate + output * outputRate) / 1_000_000;
        continue;
      }
      if (billed !== true) {
        hasUnknown = true;
        continue;
      }
    }
    recorded += cost.total;
    hasRecorded = true;
  }

  if (estimated === undefined && !hasUnknown) return formatCost(recorded, false);

  const parts: string[] = [];
  if (estimated !== undefined) {
    const amount = estimated > 0 && estimated < 0.001 ? "<$0.001" : formatCost(estimated, false);
    parts.push(`${amount} est.`);
  }
  if (hasRecorded) parts.push(`${formatCost(recorded, false)} recorded`);
  if (hasUnknown) parts.push("cost unknown");
  return parts.join(" + ");
}

export function formatMcpSummary(
  tools: readonly { exposure: string; namespace?: { name: string } }[],
): string {
  const servers = new Set<string>();
  let count = 0;

  for (const tool of tools) {
    const namespace = tool.namespace?.name;
    if (!namespace?.startsWith("mcp__") || tool.exposure === "hidden") continue;
    servers.add(namespace);
    count += 1;
  }

  return servers.size === 0 ? "MCP 0 tools" : `MCP ${servers.size} srv / ${count} tools`;
}

export function composeFooterRuntime(input: {
  context: string;
  cost: string;
  speed?: string;
  mcp?: string;
  subscription: boolean;
  statuses: ReadonlyMap<string, string>;
}): { items: string[]; overflowStatuses: string[] } {
  const items = [input.context];
  const subscriptionUsage = input.statuses.get("subscription-usage");

  items.push(input.subscription && subscriptionUsage ? subscriptionUsage : input.cost);
  if (input.speed) items.push(input.speed);
  if (input.mcp) items.push(input.mcp);

  const overflowStatuses = Array.from(input.statuses.entries())
    .filter(([id]) => !input.subscription || id !== "subscription-usage")
    .sort(([left], [right]) => left.localeCompare(right))
    .flatMap(([, text]) => text.split("\n"));

  return { items, overflowStatuses };
}

export function sanitizeLabel(text: string): string {
  return text
    .replace(/\x1b\[[0-9;]*m/g, "")
    .replace(/[\x00-\x1f\x7f]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

export function sanitizeStatusLine(text: string): string {
  return text.replace(/[\r\n\t]/g, " ").replace(/ +/g, " ").trim();
}
