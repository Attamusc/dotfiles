import type { ExtensionAPI, ExtensionContext, ProviderModelConfig } from "@earendil-works/pi-coding-agent";
import { randomUUID } from "node:crypto";
import { readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { getApi, getCompat, getThinkingLevelMap, type Metadata } from "./model-mapping.ts";

const PROVIDER = "github-copilot";
const HEADERS = {
  "User-Agent": "GitHubCopilotChat/0.35.0",
  "Editor-Version": "vscode/1.107.0",
  "Editor-Plugin-Version": "copilot-chat/0.35.0",
  "Copilot-Integration-Id": "vscode-chat",
};

// Reconstruct only capabilities. Neither the cache nor discovery can grant access,
// supply headers, select an endpoint host, or override credentials.
function project(raw: Metadata): Metadata {
  const limits = raw.capabilities?.limits;
  const supports = raw.capabilities?.supports;
  const efforts = supports?.reasoning_effort;
  const endpoints = raw.supported_endpoints;
  const positive = (n?: number) => n !== undefined && Number.isSafeInteger(n) && n > 0 ? n : undefined;
  return {
    id: raw.id,
    supported_endpoints: Array.isArray(endpoints)
      ? endpoints.filter(e => ["/responses", "/chat/completions", "/v1/messages"].includes(e)) : undefined,
    capabilities: {
      limits: {
        max_context_window_tokens: positive(limits?.max_context_window_tokens),
        max_output_tokens: positive(limits?.max_output_tokens),
      },
      supports: {
        adaptive_thinking: supports?.adaptive_thinking === true,
        reasoning_effort: Array.isArray(efforts) ? efforts.filter(e => e === "xhigh" || e === "max") : undefined,
      },
    },
  };
}

function toPiModel(raw: Metadata) {
  return {
    id: raw.id, name: raw.id, api: getApi(raw), compat: getCompat(raw),
    reasoning: true, thinkingLevelMap: getThinkingLevelMap(raw),
    input: ["text", "image"] as ("text" | "image")[],
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
    contextWindow: raw.capabilities?.limits?.max_context_window_tokens ?? 128000,
    maxTokens: raw.capabilities?.limits?.max_output_tokens ?? 16000,
  };
}

function readMetadata(path: string): Map<string, Metadata> {
  try {
    const rows: Metadata[] = JSON.parse(readFileSync(path, "utf8"));
    return new Map(rows.map(row => [row.id, project(row)]));
  } catch {
    return new Map();
  }
}

function saveMetadata(path: string, rows: Metadata[]) {
  const tmp = `${path}.${randomUUID()}`;
  try {
    writeFileSync(tmp, JSON.stringify(rows), { mode: 0o600, flag: "wx" });
    renameSync(tmp, path);
  } catch {
    rmSync(tmp, { force: true });
    console.error("[github-copilot-dynamic] Unable to cache model capabilities");
  }
}

export function registerCatalog(pi: ExtensionAPI, builtins: ProviderModelConfig[], path: string) {
  let metadata = readMetadata(path);
  let discovery: AbortController | undefined;
  let authorized = new Set<string>();
  let known = new Set<string>();
  let excluded = new Set<string>();

  // Pi runs this hook before model selection, including offline and --list-models.
  // A returned list replaces all operations, so retain the host's classifier models too.
  pi.registerProvider(PROVIDER, {
    // Pi resolves request headers from the registration, not refreshModels results.
    headers: HEADERS,
    refreshModels: async ({ credential, stored }) => {
      const ids = credential?.type === "oauth" ? credential.availableModelIds : undefined;
      authorized = new Set(Array.isArray(ids) ? ids.filter(id => typeof id === "string" && id) : []);
      const models = new Map(builtins.map(m => [`${m.type ?? "chat"}:${m.id}`, m]));
      for (const m of stored?.models ?? []) models.set(`${m.type ?? "chat"}:${m.id}`, m);
      known = new Set([...models.values()].filter(m => !m.type || m.type === "chat").map(m => m.id));
      for (const id of authorized) {
        if (excluded.has(id)) models.delete(`chat:${id}`);
        else if (!known.has(id)) models.set(`chat:${id}`, toPiModel(metadata.get(id) ?? { id }));
      }
      return [...models.values()];
    },
  });

  async function discover(ctx: ExtensionContext, signal: AbortSignal) {
    try {
      // Pi owns token renewal and the account-specific base URL.
      const resolved = await ctx.modelRegistry.getProviderAuth(PROVIDER);
      const auth = resolved?.auth;
      if (signal.aborted || !auth?.apiKey || !auth.baseUrl || resolved?.source !== "OAuth") return;
      const response = await fetch(`${auth.baseUrl}/models`, {
        headers: { ...HEADERS, "X-GitHub-Api-Version": "2026-06-01", Accept: "application/json", Authorization: `Bearer ${auth.apiKey}` },
        signal,
      });
      if (!response.ok || signal.aborted) return;
      const body = await response.json() as { data?: Metadata[] };
      if (signal.aborted || !Array.isArray(body?.data)) return;
      const rows = body.data.filter(m => typeof m?.id === "string" && m.id);
      const eligible = rows.filter(m => m.model_picker_enabled !== false && m.policy?.state !== "disabled" &&
        m.capabilities?.supports?.tool_calls !== false);
      if (!rows.length) return;
      const live = new Map(eligible.map(m => [m.id, project(m)]));
      excluded = new Set(rows.filter(m => !live.has(m.id)).map(m => m.id));
      const previous = metadata;
      metadata = new Map([...metadata, ...live]);
      const result = await ctx.modelRegistry.refresh({ providers: [PROVIDER], allowNetwork: false, signal });
      if (signal.aborted || result.aborted || result.errors.size) return;
      const additions = [...metadata.values()].filter(m => authorized.has(m.id) && !known.has(m.id) && !excluded.has(m.id));
      if (additions.some(m => JSON.stringify(m) !== JSON.stringify(previous.get(m.id)))) {
        saveMetadata(path, additions);
      }
      if (ctx.hasUI && eligible.some(m => m.model_picker_enabled === true && !authorized.has(m.id))) {
        ctx.ui.notify("Copilot's live catalog includes models absent from Pi's OAuth snapshot. Refresh via /login github-copilot, then /reload.", "warning");
      }
    } catch {
      if (!signal.aborted) console.error("[github-copilot-dynamic] Live catalog unavailable; keeping local models");
    }
  }

  pi.on("session_start", (_event, ctx) => {
    discovery?.abort();
    if (!authorized.size || process.env.PI_OFFLINE === "1" || process.env.PI_OFFLINE === "true") return;
    discovery = new AbortController();
    const signal = AbortSignal.any([discovery.signal, AbortSignal.timeout(5000)]);
    setImmediate(() => { if (!signal.aborted) void discover(ctx, signal); });
  });
  pi.on("session_shutdown", () => discovery?.abort());
}
