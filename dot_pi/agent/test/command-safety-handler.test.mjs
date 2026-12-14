import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import { test } from 'node:test';

// The standalone test suite doesn't install Pi. Stub only its event type guard.
const hooks = registerHooks({
  resolve(specifier, context, next) {
    if (specifier !== '@earendil-works/pi-coding-agent') return next(specifier, context);
    return {
      shortCircuit: true,
      url: 'data:text/javascript,export const isToolCallEventType = (name,event) => name === event.toolName;',
    };
  },
});
let handler;
try {
  const { default: register } = await import('../extensions/command-safety/index.ts');
  register({ on(name, fn) { assert.equal(name, 'tool_call'); handler = fn; } });
} finally {
  hooks.deregister();
}

const merge = { toolName: 'bash', input: { command: 'gh pr merge 42 --merge' } };
const noPrompt = { confirm: () => assert.fail('unexpected confirmation') };

function setRole(t, subagent) {
  const previous = process.env.PI_SUBAGENT_AGENT;
  t.after(() => {
    if (previous === undefined) delete process.env.PI_SUBAGENT_AGENT;
    else process.env.PI_SUBAGENT_AGENT = previous;
  });
  if (subagent) process.env.PI_SUBAGENT_AGENT = 'worker';
  else delete process.env.PI_SUBAGENT_AGENT;
}

for (const mode of ['tui', 'rpc']) {
  test(`${mode}: show the exact command and require fresh approval on every call`, async t => {
    setRole(t, false);
    let prompts = 0;
    const ctx = { mode, hasUI: true, ui: { async confirm(title, message) {
      assert.ok(message.endsWith(merge.input.command));
      return ++prompts === 1;
    } } };
    assert.equal(await handler(merge, ctx), undefined);
    const denied = await handler(merge, ctx);
    assert.equal(denied.block, true);
    assert.match(denied.reason, /declined/i);
    assert.equal(prompts, 2);
  });
}

test('headless sessions block without prompting', async t => {
  setRole(t, false);
  const result = await handler(merge, { hasUI: false, ui: noPrompt });
  assert.equal(result.block, true);
  assert.match(result.reason, /no .*UI/i);
});

test('subagents cannot request approval even with a UI', async t => {
  setRole(t, true);
  const result = await handler(merge, { hasUI: true, ui: noPrompt });
  assert.equal(result.block, true);
  assert.match(result.reason, /subagent/i);
});

test('a failed dialog never authorizes the command', async t => {
  setRole(t, false);
  const ui = { async confirm() { throw new Error('disconnected'); } };
  const result = await handler(merge, { hasUI: true, ui });
  assert.equal(result.block, true);
  assert.match(result.reason, /dialog failed/i);
});

test('ordinary commands do not prompt', async t => {
  setRole(t, false);
  assert.equal(await handler({ toolName: 'bash', input: { command: 'git status' } }, { hasUI: true, ui: noPrompt }), undefined);
});
