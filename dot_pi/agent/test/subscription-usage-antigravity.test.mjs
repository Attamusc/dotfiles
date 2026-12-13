import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fetchAntigravity } from '../extensions/subscription-usage/antigravity.ts';
import { formatDashboardLines } from '../extensions/subscription-usage/usage.ts';
import { createUsageLifecycle } from '../extensions/subscription-usage/lifecycle.ts';

// Structured fields from agy 1.5.30; response text and descriptions intentionally omitted.
const groups = [
  { name: 'Gemini Models', buckets: [
    { id: 'gemini-weekly', window: 'weekly', remaining_fraction: 0.9578715562820435, reset_time: '2026-12-14T18:55:32Z' },
    { id: 'gemini-5h', window: '5h', remaining_fraction: 1, reset_time: '2026-12-14T03:49:33Z' },
  ] },
  { name: 'Claude and GPT models', buckets: [
    { id: '3p-weekly', window: 'weekly', remaining_fraction: 1 },
    { id: '3p-5h', window: '5h', remaining_fraction: 1 },
  ] },
];
const output = (groups) => JSON.stringify({ status: 'SUCCESS', command: { name: 'usage', data: { groups } } });
const fetchFixture = () => fetchAntigravity(undefined, async () => output(groups));

test('agy groups retain separate limits and optional UTC resets', async () => {
  const snapshot = await fetchFixture();
  assert.equal(snapshot.windows.length, 4);
  assert.equal(snapshot.windows[0].resetsAt, Date.parse(groups[0].buckets[0].reset_time) / 1000);
  assert.equal(snapshot.windows[2].resetsAt, undefined);
  const panel = formatDashboardLines([snapshot], 'UTC').join('\n');
  assert.match(panel, /Gemini 7d .*96% left/);
  assert.match(panel, /Claude\/GPT 5h .*100% left/);
  assert.equal(panel.match(/resets/g).length, 2);
});

test('missing agy is silent; failed and malformed responses are not quota', async () => {
  assert.equal(await fetchAntigravity(undefined, async () => { throw Object.assign(new Error(), { code: 'ENOENT' }); }), undefined);
  for (const result of ['not JSON', '{"status":"ERROR"}', output([]), output([{ name: 'x', buckets: [{ id: 'x', window: '5h', remaining_fraction: 2 }] }])]) {
    await assert.rejects(fetchAntigravity(undefined, async () => result), /agy/);
  }
  await assert.rejects(fetchAntigravity(undefined, async () => { throw new Error('private stderr'); }), /^Error: agy usage failed$/);
});

test('Antigravity runs only on demand and failed refresh clears old quota', async () => {
  let calls = 0;
  const records = [];
  const lifecycle = createUsageLifecycle({
    fetchUsage: async id => {
      if (id !== 'antigravity') return undefined;
      if (++calls === 1) return fetchFixture();
      if (calls === 2) throw new Error('unavailable');
    },
    createHistory: () => ({ record: snapshot => records.push(snapshot) }),
    updateFooter: () => {},
  });
  const ctx = { hasUI: true, model: { provider: 'anthropic' } };
  await lifecycle.sessionStart({}, ctx);
  await lifecycle.agentSettled({}, ctx);
  assert.equal(calls, 0);
  await lifecycle.usage('', ctx);
  assert.equal(lifecycle.state().snapshots.get('antigravity').windows.length, 4);
  await lifecycle.usage('', ctx);
  assert.equal(lifecycle.state().snapshots.size, 0);
  assert.equal(lifecycle.state().errors.get('antigravity'), 'unavailable');
  await lifecycle.usage('', ctx);
  assert.equal(lifecycle.state().errors.size, 0);
  assert.equal(records.length, 1);
});
