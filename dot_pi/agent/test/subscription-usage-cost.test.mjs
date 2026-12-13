import test from 'node:test';
import assert from 'node:assert/strict';
import { formatSessionDashboard } from '../extensions/subscription-usage/usage.ts';

function call(totalFromProvider, total = 0, model = 'gpt-6.2-sol', provider = 'github-copilot') {
  const usage = { input: 100000, cacheRead: 0, cacheWrite: 0, output: 0, cost: { total, totalFromProvider } };
  return { type: 'message', message: { role: 'assistant', provider, model, usage } };
}
const render = (branch, active = false) => formatSessionDashboard([], branch, active).join('\n');

test('confirmed zero has a separate list price, not a replacement estimate', () => {
  const panel = render([call(true)]);
  assert.match(panel, /Recorded: \$0\n/);
  assert.match(panel, /List-price equivalent: \$0.200/);
  assert.doesNotMatch(panel, /Estimated|No usage data/);
});

test('Copilot attribution excludes other providers, tools and summaries', () => {
  const other = call(true, 99, 'gpt-6.2-sol', 'anthropic');
  const { usage } = other.message;
  const unrelated = [other, { type: 'message', message: { role: 'toolResult', usage } },
    { type: 'branch_summary', usage }, { type: 'compaction', usage }];
  assert.equal(render(unrelated), render([]));
  assert.match(render([], true), /No Copilot calls/);
  const panel = render([...unrelated, call(false), call(true, 0.05), call(undefined), call(false, 0, 'unknown')]);
  assert.match(panel, /Recorded: \$0.050/);
  assert.match(panel, /Estimated \(unreported cost\): \$0.200/);
  assert.match(panel, /Unknown cost: 2 calls/);
  assert.match(panel, /List-price equivalent: \$0.600 \(3 of 4 calls\)/);
});

test('personal quota dashboard stays intact and mixed sessions retain quotas', () => {
  const quotas = [{ providerId: 'anthropic', providerName: 'Claude', windows: [], details: ['Quota detail'] }];
  const personal = formatSessionDashboard(quotas, [], false);
  assert.deepEqual(personal, ['SUBSCRIPTION USAGE', '', 'Claude', '  Quota detail']);
  const mixed = formatSessionDashboard(quotas, [call(true)], false);
  assert.deepEqual(mixed.slice(0, personal.length), personal);
  assert.ok(mixed.includes('GitHub Copilot · current branch'));
});

test('missing usage and invalid counts never imply free calls', () => {
  const invalid = call(false);
  invalid.message.usage.input = -1;
  const missing = call(false);
  delete missing.message.usage;
  const panel = render([missing, invalid]);
  assert.match(panel, /List-price equivalent: unavailable/);
  assert.doesNotMatch(panel, /\$0/);
});
