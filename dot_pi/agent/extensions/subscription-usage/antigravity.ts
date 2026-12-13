import { execFile } from "node:child_process";
import type { UsageSnapshot, UsageWindow } from "./usage.ts";

function runUsage(signal?: AbortSignal): Promise<string> {
  return new Promise((resolve, reject) => {
    const child = execFile("agy", ["usage", "--json"], {
      signal, timeout: 10_000, killSignal: "SIGKILL", maxBuffer: 256 * 1024, encoding: "utf8",
    }, (error, stdout) => error ? reject(error) : resolve(stdout));
    child.stdin?.end();
  });
}

function validName(value: unknown): value is string {
  return typeof value === "string" && /^[\p{L}\p{N} ._+()/-]{1,100}$/u.test(value) && value.trim() !== "";
}

export async function fetchAntigravity(
  signal?: AbortSignal,
  run = runUsage,
): Promise<UsageSnapshot | undefined> {
  let stdout: string;
  try {
    stdout = await run(signal);
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return undefined;
    throw new Error("agy usage failed");
  }

  const invalid = new Error("agy returned unavailable or invalid quota data");
  let result;
  try {
    result = JSON.parse(stdout);
  } catch {
    throw invalid;
  }
  const groups = result?.command?.data?.groups;
  if (result?.status !== "SUCCESS" || result.command?.name !== "usage" || !Array.isArray(groups) || !groups.length) throw invalid;
  const windows: UsageWindow[] = [];
  for (const group of groups) {
    if (!validName(group?.name) || !Array.isArray(group.buckets) || !group.buckets.length) throw invalid;
    for (const bucket of group.buckets) {
      const remaining = bucket?.remaining_fraction;
      if (!validName(bucket?.id) || !validName(bucket.window) || !Number.isFinite(remaining) ||
          remaining < 0 || remaining > 1 || windows.length >= 100 || windows.some(w => w.id === bucket.id)) throw invalid;
      const window: UsageWindow = {
        id: bucket.id,
        scope: group.name,
        label: bucket.window === "weekly" ? "7d" : bucket.window,
        usedPercent: (1 - remaining) * 100,
      };
      if (bucket.reset_time !== undefined) {
        if (typeof bucket.reset_time !== "string") throw invalid;
        const reset = Date.parse(bucket.reset_time);
        if (!Number.isFinite(reset) || reset < 0) throw invalid;
        window.resetsAt = Math.floor(reset / 1000);
      }
      windows.push(window);
    }
  }
  return { providerId: "antigravity", providerName: "Antigravity", windows, details: [] };
}
