import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setImmediate as nextTurn } from "node:timers/promises";
import { test } from "node:test";
import loadCatalog from "../extensions/github-copilot-dynamic/index.ts";

const models = () => Response.json({ data: [
  { id: "gpt-test", supported_endpoints: ["/responses"] },
  { id: "disabled", model_picker_enabled: false },
] });

function fixture(t, { offline = false, expired = false } = {}) {
  const home = mkdtempSync(join(tmpdir(), "pi-copilot-startup-"));
  const dir = join(home, ".pi", "agent");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "auth.json"), JSON.stringify({
    "github-copilot": { type: "oauth", access: "fixture", refresh: "fixture", expires: expired ? 1 : Date.now() + 60_000 },
  }));
  const original = { home: process.env.HOME, offline: process.env.PI_OFFLINE, fetch: globalThis.fetch };
  process.env.HOME = home;
  if (offline) process.env.PI_OFFLINE = "1";
  else delete process.env.PI_OFFLINE;
  t.after(() => {
    if (original.home === undefined) delete process.env.HOME;
    else process.env.HOME = original.home;
    if (original.offline === undefined) delete process.env.PI_OFFLINE;
    else process.env.PI_OFFLINE = original.offline;
    globalThis.fetch = original.fetch;
    rmSync(home, { recursive: true, force: true });
  });

  const handlers = new Map();
  const registrations = [];
  const published = Promise.withResolvers();
  const pi = {
    on: (event, handler) => handlers.set(event, handler),
    registerProvider: (provider, config) => {
      registrations.push({ provider, config });
      published.resolve();
    },
  };
  return {
    pi, registrations, published: published.promise,
    start: () => handlers.get("session_start")({ reason: "startup" }),
    shutdown: () => handlers.get("session_shutdown")({ reason: "reload" }),
  };
}

test("Copilot catalog does not block extension or session startup and publishes when ready", { timeout: 3000 }, async (t) => {
  const state = fixture(t);
  const response = Promise.withResolvers();
  const started = Promise.withResolvers();
  globalThis.fetch = (url, options) => {
    assert.match(String(url), /\/models$/);
    assert.ok(options.signal instanceof AbortSignal);
    started.resolve();
    return response.promise;
  };
  assert.equal(loadCatalog(state.pi), undefined);
  assert.equal(state.start(), undefined);
  await started.promise;
  assert.deepEqual(state.registrations, []);
  response.resolve(models());
  await state.published;
  assert.equal(state.registrations[0].provider, "github-copilot");
  assert.deepEqual(state.registrations[0].config.models.map((model) => [model.id, model.api]), [["gpt-test", "openai-responses"]]);
  state.shutdown();
});

test("Copilot catalog skips offline startup and discards results from a closed session", { timeout: 3000 }, async (t) => {
  const state = fixture(t, { offline: true, expired: true });
  const started = Promise.withResolvers();
  const tokenResponse = Promise.withResolvers();
  let requests = 0;
  globalThis.fetch = (url, options) => {
    requests++;
    assert.match(String(url), /\/copilot_internal\/v2\/token$/);
    started.resolve(options.signal);
    return tokenResponse.promise;
  };
  loadCatalog(state.pi);
  state.start();
  await nextTurn();
  assert.equal(requests, 0);

  delete process.env.PI_OFFLINE;
  state.start();
  const signal = await started.promise;
  state.shutdown();
  assert.equal(signal.aborted, true);
  tokenResponse.resolve(Response.json({ token: "fixture" }));
  await nextTurn();
  assert.equal(requests, 1, "must not fetch models after a late token response");
  assert.deepEqual(state.registrations, []);
});

test("Copilot catalog does not publish an in-flight model response after reload", { timeout: 3000 }, async (t) => {
  const state = fixture(t);
  const response = Promise.withResolvers();
  const started = Promise.withResolvers();
  globalThis.fetch = (_url, options) => {
    started.resolve(options.signal);
    return response.promise;
  };
  loadCatalog(state.pi);
  state.start();
  const signal = await started.promise;
  state.shutdown();
  assert.equal(signal.aborted, true);
  response.resolve(models());
  await nextTurn();
  assert.deepEqual(state.registrations, []);
});
