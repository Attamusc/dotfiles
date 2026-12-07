/**
 * github-copilot-dynamic — Dynamic model discovery for GitHub Copilot.
 *
 * Refreshes the live Copilot /models list in the background after a session
 * starts. Pi uses its built-in list while discovery is pending, then shows
 * the models GitHub actually serves for this account (including subscription-gated
 * and feature-flagged models not in pi-ai's static models.generated.js).
 *
 * Failure modes (all silent — static models remain):
 *   - No auth.json or missing github-copilot entry
 *   - JWT exchange fails (network, 401)
 *   - /models fetch fails (network, non-2xx)
 *   - /models response is malformed or produces an empty filtered list
 *
 * The refreshed JWT is kept in-memory only; auth.json is never written.
 *
 * Each model's `api` is derived from the endpoint capabilities advertised by
 * Copilot's live model metadata. Model-family fallbacks cover older responses
 * that did not include `supported_endpoints`.
 */

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { getApi, getCompat, getThinkingLevelMap } from "./model-mapping.ts";

// Re-declared from pi-ai's COPILOT_HEADERS (not exported by pi-ai).
const COPILOT_HEADERS: Record<string, string> = {
  "User-Agent": "GitHubCopilotChat/0.35.0",
  "Editor-Version": "vscode/1.107.0",
  "Editor-Plugin-Version": "copilot-chat/0.35.0",
  "Copilot-Integration-Id": "vscode-chat",
};

const TAG = "[github-copilot-dynamic]";
const DISCOVERY_TIMEOUT_MS = 5_000;

// Vendored from pi-ai. These lived at `@earendil-works/pi-ai/oauth` until 0.82.1 moved
// them behind the package exports map, where no public subpath reaches them. The logic
// parses a token format GitHub controls, not a pi abstraction, so a local copy is more
// stable than the import was.
function getGitHubCopilotBaseUrl(token: string, enterpriseDomain?: string): string {
  const match = token?.match(/proxy-ep=([^;]+)/);
  if (match) return `https://${match[1].replace(/^proxy\./, "api.")}`;
  if (enterpriseDomain) return `https://copilot-api.${enterpriseDomain}`;
  return "https://api.individual.githubcopilot.com";
}

/**
 * Mint a short-lived Copilot JWT from the stored GitHub token.
 *
 * Copilot JWTs last about 30 minutes, so a session started any later than that after the
 * last use finds `auth.json` stale. Skipping discovery in that case made the extension
 * non-deterministic — it silently fell back to pi's static registry depending on how
 * recently pi had run. Minting one costs a single GET.
 *
 * The result is deliberately not written back to `auth.json`. pi owns that file and
 * refreshes on its own schedule; writing from here would race it. This token is used for
 * the /models call and discarded.
 */
async function mintCopilotJwt(refreshToken: string, enterpriseDomain: string | undefined, signal: AbortSignal): Promise<string | null> {
  const domain = enterpriseDomain || "github.com";
  try {
    const response = await fetch(`https://api.${domain}/copilot_internal/v2/token`, {
      signal,
      headers: {
        Accept: "application/json",
        Authorization: `Bearer ${refreshToken}`,
        ...COPILOT_HEADERS,
      },
    });
    if (!response.ok) {
      console.error(`${TAG} token mint failed: HTTP ${response.status}`);
      return null;
    }
    const raw: unknown = await response.json();
    const token = (raw as { token?: unknown })?.token;
    return typeof token === "string" ? token : null;
  } catch (err: unknown) {
    if (!signal.aborted) console.error(`${TAG} token mint failed: ${err instanceof Error ? err.message : String(err)}`);
    return null;
  }
}

interface AuthEntry {
  type: string;
  access: string;
  refresh: string;
  expires: number;
  enterpriseUrl?: string;
}

interface CopilotAuth {
  jwt: string;
  baseUrl: string;
  enterpriseUrl?: string;
}

interface RawModel {
  id: string;
  name?: string;
  model_picker_enabled?: boolean;
  supported_endpoints?: string[];
  policy?: { state: string } | null;
  capabilities?: {
    limits?: {
      max_context_window_tokens?: number;
      max_output_tokens?: number;
    };
    supports?: {
      adaptive_thinking?: boolean;
      reasoning_effort?: string[];
    };
  };
}

async function readCopilotAuth(signal: AbortSignal): Promise<CopilotAuth | null> {
  const authPath = join(homedir(), ".pi", "agent", "auth.json");

  let raw: string;
  try {
    raw = readFileSync(authPath, "utf8");
  } catch {
    console.error(`${TAG} no auth.json found, skipping dynamic discovery`);
    return null;
  }

  let authData: Record<string, AuthEntry>;
  try {
    authData = JSON.parse(raw);
  } catch {
    console.error(`${TAG} failed to parse auth.json, skipping dynamic discovery`);
    return null;
  }

  const entry = authData["github-copilot"];
  if (!entry) {
    console.error(`${TAG} no github-copilot credentials in auth.json, skipping dynamic discovery`);
    return null;
  }

  // Use cached Copilot JWT if still valid.
  if (entry.expires > Date.now()) {
    return {
      jwt: entry.access,
      baseUrl: getGitHubCopilotBaseUrl(entry.access, entry.enterpriseUrl),
      enterpriseUrl: entry.enterpriseUrl,
    };
  }

  // JWT expired. Mint a fresh one rather than skipping discovery, otherwise whether the
  // dynamic model list appears depends on how recently pi last ran.
  const minted = await mintCopilotJwt(entry.refresh, entry.enterpriseUrl, signal);
  if (signal.aborted) return null;
  if (!minted) {
    console.error(`${TAG} could not mint a Copilot JWT, using pi's built-in model list this run`);
    return null;
  }
  return {
    jwt: minted,
    baseUrl: getGitHubCopilotBaseUrl(minted, entry.enterpriseUrl),
    enterpriseUrl: entry.enterpriseUrl,
  };
}

async function fetchModels(auth: CopilotAuth, signal: AbortSignal): Promise<RawModel[] | null> {
  let response: Response;
  try {
    response = await fetch(`${auth.baseUrl}/models`, {
      signal,
      headers: {
        Authorization: `Bearer ${auth.jwt}`,
        Accept: "application/json",
        ...COPILOT_HEADERS,
      },
    });
  } catch (err: unknown) {
    if (!signal.aborted) console.error(`${TAG} /models fetch failed: ${err instanceof Error ? err.message : String(err)}`);
    return null;
  }

  if (signal.aborted) return null;
  if (!response.ok) {
    console.error(`${TAG} /models returned HTTP ${response.status}, skipping dynamic discovery`);
    return null;
  }

  let body: unknown;
  try {
    body = await response.json();
  } catch {
    if (!signal.aborted) console.error(`${TAG} /models response is not valid JSON, skipping dynamic discovery`);
    return null;
  }

  if (
    typeof body !== "object" ||
    body === null ||
    !Array.isArray((body as Record<string, unknown>).data)
  ) {
    console.error(`${TAG} /models response missing .data array, skipping dynamic discovery`);
    return null;
  }

  return (body as { data: RawModel[] }).data;
}

function isModelEligible(model: RawModel): boolean {
  if (model.model_picker_enabled === false) return false;
  if (model.policy?.state === "disabled") return false;
  return true;
}

function toPiModel(raw: RawModel) {
  return {
    id: raw.id,
    name: raw.name ?? raw.id,
    api: getApi(raw),
    headers: { ...COPILOT_HEADERS },
    compat: getCompat(raw),
    reasoning: true,
    thinkingLevelMap: getThinkingLevelMap(raw),
    input: ["text", "image"] as ("text" | "image")[],
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
    contextWindow: raw.capabilities?.limits?.max_context_window_tokens ?? 128000,
    maxTokens: raw.capabilities?.limits?.max_output_tokens ?? 16000,
  };
}

async function refreshCatalog(pi: ExtensionAPI, signal: AbortSignal): Promise<void> {
  try {
    if (signal.aborted) return;
    const auth = await readCopilotAuth(signal);
    if (!auth || signal.aborted) return;

    const rawModels = await fetchModels(auth, signal);
    if (!rawModels || signal.aborted) return;

    const eligible = rawModels.filter(isModelEligible);
    if (eligible.length === 0) {
      console.error(`${TAG} /models returned no eligible models after filtering, skipping registerProvider`);
      return;
    }

    const models = eligible.map(toPiModel);
    // `models` replaces the provider's model list, which is the whole point: pi's built-in
    // registry is static (29 definitions in 0.82.1, filtered to entitlements), so a model
    // GitHub ships today stays invisible until pi cuts a release. This list comes from the
    // live /models response instead.
    //
    // No `oauth` is supplied. pi's built-in github-copilot provider already owns the
    // credential, and re-registering the same id keeps that auth while swapping the models.
    pi.registerProvider("github-copilot", {
      baseUrl: auth.baseUrl,
      models,
    });
  } catch (err: unknown) {
    if (!signal.aborted) console.error(`${TAG} unexpected error: ${err instanceof Error ? err.message : String(err)}`);
  }
}

export default function (pi: ExtensionAPI) {
  let discovery: AbortController | undefined;
  pi.on("session_start", () => {
    discovery?.abort();
    if (process.env.PI_OFFLINE === "1") return;
    discovery = new AbortController();
    const signal = AbortSignal.any([discovery.signal, AbortSignal.timeout(DISCOVERY_TIMEOUT_MS)]);
    setImmediate(() => void refreshCatalog(pi, signal));
  });
  pi.on("session_shutdown", () => discovery?.abort());
}
