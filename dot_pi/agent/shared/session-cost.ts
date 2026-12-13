import type { ExtensionContext } from "@earendil-works/pi-coding-agent";

export function formatCost(cost: number, subscription: boolean): string {
  let value: string;
  if (cost === 0) value = "$0";
  else if (cost < 1) value = `$${cost.toFixed(3)}`;
  else value = `$${cost.toFixed(2)}`;
  return subscription ? `${value} (sub)` : value;
}

export type Branch = ReturnType<ExtensionContext["sessionManager"]["getBranch"]>;

// USD per million uncached input, cache read, cache write, and output tokens.
// https://docs.github.com/en/copilot/reference/copilot-billing/models-and-pricing
const solRates = [[2, 0.10, 2.50, 10], [4, 0.20, 5, 15]] as const;
const astraRates = [[8, 0.40, 10, 40], [16, 0.80, 20, 60]] as const;
const copilotRates = new Map<string, typeof solRates | typeof astraRates>([
  ["gpt-6.2-sol", solRates],
  ["gpt-6.2-astra", astraRates],
  ["gpt-6.3-astra", astraRates],
]);

export function sessionCosts(branch: Branch, scope: "all" | "copilot") {
  let recorded: number | undefined;
  let estimated: number | undefined;
  let unknown = 0;
  let calls = 0;
  let priced = 0;
  let listPrice = 0;

  for (const entry of branch) {
    const message = entry.type === "message" ? entry.message : undefined;
    const copilot = message?.role === "assistant" && message.provider === "github-copilot"
      ? message : undefined;
    if (scope === "copilot" && !copilot) continue;
    if (copilot) calls++;
    const usage = message?.role === "assistant" || message?.role === "toolResult"
      ? message.usage
      : entry.type === "branch_summary" || entry.type === "compaction"
        ? entry.usage
        : undefined;
    if (!usage) {
      if (scope === "copilot") unknown++;
      continue;
    }

    const { cost, input, cacheRead, cacheWrite, output } = usage;
    if (copilot) {
      const rates = copilotRates.get(copilot.model);
      let price: number | undefined;
      if (rates && [input, cacheRead, cacheWrite, output].every(n => Number.isFinite(n) && n >= 0)) {
        const [inputRate, readRate, writeRate, outputRate] =
          rates[input + cacheRead + cacheWrite > 272_000 ? 1 : 0];
        price = (input * inputRate + cacheRead * readRate + cacheWrite * writeRate + output * outputRate) / 1_000_000;
        listPrice += price;
        priced++;
      }
      if (cost.total === 0) {
        const reported = "totalFromProvider" in cost ? cost.totalFromProvider : undefined;
        if (reported === false && price !== undefined) {
          estimated = (estimated ?? 0) + price;
          continue;
        }
        if (reported !== true) {
          unknown++;
          continue;
        }
      }
    }
    recorded = (recorded ?? 0) + cost.total;
  }
  return { recorded, estimated, unknown, calls, priced, listPrice };
}
