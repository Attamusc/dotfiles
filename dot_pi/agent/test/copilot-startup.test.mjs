import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { setImmediate as nextTurn } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { registerCatalog } from "../extensions/github-copilot-dynamic/catalog.ts";

const provider = "github-copilot";
const id = "gpt-6-fixture";
const live = { id, model_picker_enabled: true, supported_endpoints: ["/responses"],
  capabilities: { limits: { max_context_window_tokens: 900000, max_output_tokens: 64000 },
    supports: { reasoning_effort: ["high", "xhigh"] } } };
const credential = { type: "oauth", availableModelIds: [id] };

function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), "pi-copilot-startup-"));
  const path = join(dir, "metadata.json");
  const original = { offline: process.env.PI_OFFLINE, fetch: globalThis.fetch };
  delete process.env.PI_OFFLINE;
  t.after(() => {
    if (original.offline === undefined) delete process.env.PI_OFFLINE;
    else process.env.PI_OFFLINE = original.offline;
    globalThis.fetch = original.fetch;
    rmSync(dir, { recursive: true, force: true });
  });
  const events = new Map();
  const notifications = [];
  const builtin = { id: "builtin", contextWindow: 100000 };
  const classifier = { id: "decisions", type: "classifier" };
  let refreshModels;
  function load() {
    registerCatalog({
      registerProvider(name, config) {
        assert.equal(name, provider);
        assert.ok(config.headers["Editor-Version"]);
        assert.equal(config.headers["Copilot-Integration-Id"], "vscode-chat");
        refreshModels = config.refreshModels;
      },
      on: (event, fn) => events.set(event, fn),
    }, [builtin, classifier], path);
  }
  load();
  const refreshed = Promise.withResolvers();
  const ctx = {
    hasUI: true, ui: { notify: text => notifications.push(text) },
    modelRegistry: {
      async getProviderAuth() { return { source: "OAuth", auth: { apiKey: "fixture-key", baseUrl: "https://fixture.invalid" } }; },
      async refresh(options) {
        assert.deepEqual(options.providers, [provider]);
        assert.equal(options.allowNetwork, false);
        refreshed.resolve(await refreshModels({ credential }));
        return { errors: new Map(), aborted: false };
      },
    },
  };
  return { dir, path, load, builtin, classifier, ctx, notifications, refreshed: refreshed.promise,
    refresh: (auth = credential, stored) => refreshModels({ credential: auth, stored }),
    start: () => events.get("session_start")({}, ctx), shutdown: () => events.get("session_shutdown")() };
}

test("offline refresh adds only OAuth snapshot IDs, preserving native models and classifiers", async t => {
  const f = fixture(t);
  process.env.PI_OFFLINE = "1";
  let requests = 0;
  f.ctx.modelRegistry.getProviderAuth = () => { requests++; };
  const models = await f.refresh();
  assert.deepEqual(models.slice(0, 2), [f.builtin, f.classifier]);
  assert.equal(models[2].id, id);
  assert.equal(models[2].api, "openai-responses");
  const updated = { id, contextWindow: 500000 };
  assert.deepEqual((await f.refresh(credential, { models: [updated] })).at(-1), updated);
  assert.equal(f.start(), undefined);
  await nextTurn();
  assert.equal(requests, 0);
  assert.deepEqual(await f.refresh({ type: "api_key" }), [f.builtin, f.classifier]);
});

test("live metadata is nonblocking, projected for restart and cannot expand an account's permissions", { timeout: 3000 }, async t => {
  const f = fixture(t);
  writeFileSync(f.path, "invalid");
  f.load();
  const response = Promise.withResolvers();
  const started = Promise.withResolvers();
  globalThis.fetch = (url, options) => {
    assert.equal(url, "https://fixture.invalid/models");
    assert.ok(options.signal instanceof AbortSignal);
    started.resolve();
    return response.promise;
  };
  await f.refresh();
  assert.equal(f.start(), undefined);
  await started.promise;
  assert.equal(readFileSync(f.path, "utf8"), "invalid");
  response.resolve(Response.json({ data: [{ ...live, headers: { private: "fixture-key" } },
    { ...live, id: "other-account" }, { ...live, id: "builtin", model_picker_enabled: false }] }));
  const models = await f.refreshed;
  await nextTurn();
  assert.equal(models.some(m => m.id === "other-account"), false);
  assert.equal(f.notifications.length, 1);
  assert.doesNotMatch(readFileSync(f.path, "utf8"), /fixture-key|other-account|headers|fixture.invalid/);
  f.load();
  const cached = (await f.refresh()).find(m => m.id === id);
  assert.equal(cached.contextWindow, 900000);
  assert.equal(cached.maxTokens, 64000);
  assert.deepEqual(cached.thinkingLevelMap, { xhigh: "xhigh" });
  assert.equal((await f.refresh({ ...credential, availableModelIds: ["builtin"] })).some(m => m.id === id), false);
});

test("disabled, hidden and non-tool models never enter live additions", { timeout: 3000 }, async t => {
  const f = fixture(t);
  globalThis.fetch = async () => Response.json({ data: [{ ...live, policy: { state: "disabled" } },
    { id: "hidden", model_picker_enabled: false }, { id: "no-tools", capabilities: { supports: { tool_calls: false } } }] });
  await f.refresh();
  f.start();
  await f.refreshed;
  const models = await f.refresh({ ...credential, availableModelIds: [id, "hidden", "no-tools"] });
  assert.deepEqual(models, [f.builtin, f.classifier]);
  assert.equal(existsSync(f.path), false);
});

test("shutdown discards late auth and model responses", async t => {
  const f = fixture(t);
  const auth = Promise.withResolvers();
  const response = Promise.withResolvers();
  let signal;
  const getAuth = f.ctx.modelRegistry.getProviderAuth;
  f.ctx.modelRegistry.getProviderAuth = () => auth.promise;
  globalThis.fetch = (_, options) => { signal = options.signal; return response.promise; };
  await f.refresh();
  f.start();
  await nextTurn();
  f.shutdown();
  auth.resolve(await getAuth());
  await nextTurn();
  assert.equal(signal, undefined);
  f.start();
  await nextTurn();
  f.shutdown();
  assert.equal(signal.aborted, true);
  response.resolve(Response.json({ data: [live] }));
  await nextTurn();
  assert.equal(existsSync(f.path), false);
});

test("Pi resolves an unbundled default before session_start and lists it offline", t => {
  const f = fixture(t);
  const plugin = fileURLToPath(new URL("../extensions/github-copilot-dynamic/index.ts", import.meta.url));
  const run = (...args) => spawnSync("pi", ["--offline", "--no-mcp", "--no-session", "--no-tools", "--no-approve", "-ne", "-e", plugin, ...args], {
    cwd: f.dir, env: { ...process.env, PI_CODING_AGENT_DIR: f.dir }, encoding: "utf8", timeout: 10000,
    input: '{"type":"get_state","id":"state"}\n',
  });
  writeFileSync(join(f.dir, "auth.json"), JSON.stringify({ [provider]: { ...credential, access: "fixture", refresh: "fixture", expires: 4102444800000, availableModelIds: [id, "gpt-6.2-sol"] } }));
  writeFileSync(join(f.dir, "settings.json"), JSON.stringify({ defaultProvider: provider, defaultModel: id }));
  writeFileSync(join(f.dir, "copilot-model-metadata.json"), JSON.stringify([live]));
  const list = run("--list-models", id);
  if (list.error?.code === "ENOENT") return t.skip("Pi CLI not installed");
  assert.equal(list.status, 0, list.stderr);
  assert.ok(list.stdout.includes(id), list.stdout);
  for (const args of [[], ["--model", `${provider}/${id}`]]) {
    const rpc = run("--mode", "rpc", ...args);
    assert.equal(rpc.status, 0, rpc.stderr);
    assert.doesNotMatch(rpc.stderr, /custom model id/);
    const state = rpc.stdout.trim().split("\n").map(line => JSON.parse(line)).find(m => m.id === "state");
    assert.equal(state.data.model.id, id);
    assert.equal(state.data.model.contextWindow, 900000);
  }
});
