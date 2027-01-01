import test, { after } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { resolve, join } from "node:path";
import { copyFile, mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { execFileSync } from "node:child_process";
import { createRequire } from "node:module";
import { pathToFileURL } from "node:url";
import { requireExactCandidate } from "./pi-workflows-candidate.mjs";

const root = resolve(import.meta.dirname, "../../..");
const agentDir = join(root, "dot_pi/agent");
const roles = ["evidence", "maker", "checker", "judge", "prose-checker"];
const entries = ["atta-task", "atta-investigate", "atta-push"];
const sourcePath = path => join(agentDir, existsSync(join(agentDir, path)) ? path : `${path}.tmpl`);
const read = path => readFileSync(sourcePath(path), "utf8");
const fixtureRoots = [];
after(async () => { await Promise.all(fixtureRoots.map(path => rm(path, { recursive: true, force: true }))); });

async function routingProfile(providers, native = false) {
  const source = await mkdtemp(join(tmpdir(), "atta-routing-"));
  fixtureRoots.push(source);
  await mkdir(join(source, ".data/pi/agent"), { recursive: true });
  await mkdir(join(source, ".chezmoitemplates"));
  await mkdir(join(source, "dot_pi/agent/workflows"), { recursive: true });
  await copyFile(join(agentDir, "workflows/iterate-pr.ts"), join(source, "dot_pi/agent/workflows/iterate-pr.ts"));
  await mkdir(join(source, "home"));
  await writeFile(join(source, "config.toml"), "");
  await copyFile(join(root, ".data/pi/agent/model-providers.json"), join(source, ".data/pi/agent/model-providers.json"));
  for (const template of ["pi-model-provider", "pi-sol-model", "review-runner", "review-native-header"]) {
    await copyFile(join(root, ".chezmoitemplates", template), join(source, ".chezmoitemplates", template));
  }
  if (providers) {
    await mkdir(join(source, ".data-private/pi/agent"), { recursive: true });
    await writeFile(join(source, ".data-private/pi/agent/model-providers.json"), JSON.stringify(providers));
    if (native) await writeFile(join(source, ".data-private/pi/agent/review-runner.json"), JSON.stringify({ runner: "claude", reviewerPermissions: "harness" }));
  }
  const render = path => execFileSync("chezmoi", ["--config", join(source, "config.toml"), "--source", source, "--destination", join(source, "home"), "--cache", join(source, "cache"), "--no-tty", "--refresh-externals=never", "execute-template"], { input: read(path), encoding: "utf8" });
  const workflows = join(source, "rendered-workflows");
  await mkdir(workflows);
  for (const file of readdirSync(join(agentDir, "workflows")).filter(name => /\.ts(?:\.tmpl)?$/.test(name))) {
    const name = file.replace(/\.tmpl$/, "");
    await writeFile(join(workflows, name), render(`workflows/${name}`));
  }
  return { workflows, render, task: await import(pathToFileURL(join(workflows, "atta-task.ts"))) };
}
const publicProfile = await routingProfile();
const privateProfile = await routingProfile({ gpt: "openai-codex", claude: "anthropic" });

test("Atta roles preserve machine-configured providers, tools and native child boundaries", () => {
  for (const role of roles) {
    const text = publicProfile.render(`agents/${role}.md`);
    assert.match(text, new RegExp(`^name: ${role}$`, "m"));
    assert.match(text, /thinking: high\n/);
    assert.match(text, /spawning: false\nauto-exit: true\nsystem-prompt: append/);
    assert.match(text, new RegExp(`model: github-copilot/${["judge", "prose-checker"].includes(role) ? "claude-opus-5\\.5" : "gpt-6\\.2-sol"}`));
    if (["judge", "prose-checker"].includes(role)) assert.match(text, /^tools: read$/m);
    else if (role === "maker") assert.match(text, /^tools: read, bash, edit, write, codemode, mcp__\*, lsp$/m);
    else assert.match(text, /^tools: read, bash, codemode, mcp__\*, lsp$/m);
  }
});

test("Atta routing inherits agent models rather than forcing a provider", () => {
  const skill = read("skills/atta-work/SKILL.md");
  assert.doesNotMatch(skill, /github-copilot\//);
  assert.doesNotMatch(skill, /Override models explicitly/);
  assert.match(skill, /machine-configured agent definitions/);
  assert.match(skill, /omit.*model.*override/i);
  assert.doesNotMatch(skill.split("```typescript")[1].split("```")[0], /\bmodel\s*:/);
  for (const role of roles) {
    const text = privateProfile.render(`agents/${role}.md`);
    assert.match(text, new RegExp(`^model: ${["judge", "prose-checker"].includes(role) ? "anthropic/claude-opus-5\\.5" : "openai-codex/gpt-6\\.2-sol"}$`, "m"));
  }
});

test("Atta routing preserves continuation, trust and renamed entry guidance", () => {
  const skill = read("skills/atta-work/SKILL.md");
  for (const entry of entries) assert.ok(skill.includes(`/${entry} `));
  assert.match(skill, /start from the existing report and missing acceptance/i);
  assert.match(skill, /suggested human next checks do not make an investigation incomplete/i);
  assert.match(skill, /not an OS sandbox|not a sandbox/);
  assert.match(skill, /hashes the entrypoint, not its dependency graph/);
  assert.match(skill, /at most two targeted fix\/recheck passes/);
  for (const path of ["skills/atta-work/SKILL.md", ...entries.map(n => `workflows/${n}.ts`), ...roles.map(n => `agents/${n}.md`)]) {
    assert.doesNotMatch(read(path), /pstack-(?:work|task|investigate|push)/);
    assert.doesNotMatch(read(path), /\/Users\/|\/home\//);
  }
});

test("native saved discovery (not live execution)", { skip: !process.env.PI_WORKFLOWS_CANDIDATE && "exact candidate/compiler unavailable; set PI_WORKFLOWS_CANDIDATE" }, async () => {
  const { root: candidate } = requireExactCandidate(process.env.PI_WORKFLOWS_CANDIDATE, "8f7ba9c04a1aa3753c620a814c4eaf99043aea6b");
  const require = createRequire(join(candidate, "package.json"));
  const { createJiti } = await import(pathToFileURL(require.resolve("jiti")));
  const { discoverSavedWorkflows } = await createJiti(import.meta.url).import(join(candidate, "src/inventory.ts"));
  const found = discoverSavedWorkflows(root, { projectTrusted: false, userDir: publicProfile.workflows });
  assert.equal(found.length, 11);
  assert.equal(found.find(w => w.name === "atta-task").metadata.invocationPolicy, "automatic");
  assert.equal(found.find(w => w.name === "atta-investigate").metadata.invocationPolicy, "automatic");
  for (const name of entries) assert.ok(found.some(entry => entry.name === name));
  assert.ok(!found.some(entry => /^pstack-(task|investigate|push)$/.test(entry.name)));
});

test("native skill discovery (not model routing acceptance)", { skip: !process.env.PI_CODING_AGENT_SDK && "set PI_CODING_AGENT_SDK to an existing SDK module; no installation attempted" }, async () => {
  const { loadSkillsFromDir } = await import(pathToFileURL(resolve(process.env.PI_CODING_AGENT_SDK)));
  const found = loadSkillsFromDir({ dir: join(agentDir, "skills"), source: "user" });
  assert.ok(found.skills.some(skill => skill.name === "atta-work"));
});
test("Atta promotes one skill, five roles and three saved entries", () => {
  for (const path of ["skills/atta-work/SKILL.md", ...["evidence", "maker", "checker", "judge", "prose-checker"].map(name => `agents/${name}.md`), ...["atta-task", "atta-investigate", "atta-push"].map(name => `workflows/${name}.ts`)]) {
    assert.ok(existsSync(sourcePath(path)), `${path} must be promoted`);
  }
});

// These fixtures exercise routing/protocols, not live permissions or model acceptance.
const { default: task, parseArgs } = publicProfile.task;
const { default: investigate } = await import('../workflows/atta-investigate.ts');
const isolatedPush = await mkdtemp(join(tmpdir(), "push-entry-"));
fixtureRoots.push(isolatedPush);
const pushEntry = join(isolatedPush, "atta-push.ts");
await copyFile(join(publicProfile.workflows, "atta-push.ts"), pushEntry);
const { default: push } = await import(pathToFileURL(pushEntry));
const result = (code = 'completed', extra = {}) => ({ ok: true, output: 'Concrete proof: file.ts:10; node --test: exit 0. Finding: selected behavior fails.', taskOutcomeObservation: { kind: 'reported', value: { protocol: 'agent-task-outcome', version: 1, status: ({completed:'succeeded','needs-fix':'failed',blocked:'blocked',incomplete:'incomplete'})[code], code, summary:'bounded evidence' } }, ...extra });
const handoff = (revision, extra = {}) => JSON.stringify({
  revision, paths: ['src/example.ts'], evidence: 'node --test: exit 0, 3 passed',
  delta: revision === 1 ? 'Added parsing' : 'Reject empty input for acceptance-r1', ...extra,
});
const finding = JSON.stringify({ location: 'src/example.ts:10', expected: 'reject empty input', observed: 'accepted empty input' });
function review(verdict = "completed", proof = "Inspected src/example.ts:10", extra = {}) {
  return { ok: true, output: JSON.stringify({ verdict, proof, ...extra }), taskOutcomeObservation: { kind: "unknown", reason: "not-requested" } };
}
function success(spec) {
  if (["judge", "prose-checker"].includes(spec.agent)) return review();
  const revision = spec.label === 'make' ? 1 : Number(spec.label.split('-')[1]) + 1;
  return spec.agent === 'maker' ? result('completed', {output: handoff(revision)}) : result();
}
function fixture(args, handler = success) {
  const calls = [];
  return { args, cwd: '/assigned/dirty-workspace', runId:'fixture-1', calls, spawn: async spec => { calls.push(spec); return handler(spec, calls.length); }, parallel: async function(specs) { return Promise.all(specs.map(s => this.spawn(s))); }, usage: () => ({cost:0}), budget: () => {}, checkpoint: () => {}, report: x => x, integrate: () => assert.fail('must not integrate'), cleanupIsolation: () => assert.fail('must not clean'), call: () => assert.fail('no bridge') };
}
const args = (intent, design = 'established') => JSON.stringify({intent,task:'Scoped task',design,...(intent==='recurring'?{reference:'accepted example; use incident-ops-review-content'}:{})});
test('mock: strict arguments and natural text default', () => {
  assert.equal(parseArgs('Investigate latency').intent,'investigate');
  for(const raw of ['', 'x'.repeat(16001), '{bad', '[]', '{"intent":"push","task":"x","design":"open"}', '{"intent":"implement","task":" ","design":"open"}', '{"intent":"poc","task":"x","design":"open","path":"/tmp"}', '{"intent":"recurring","task":"x","design":"established"}', '{"intent":"poc","task":"x","design":"open","acceptance":[""]}']) assert.throws(()=>parseArgs(raw));
});
for (const intent of ['investigate','recurring','poc','implement']) test(`mock: ${intent} completes with scoped roles`, async()=> {
  const wf = fixture(args(intent)); const report = await task(wf);
  assert.equal(report.done,true); assert.equal(report.noMerge,true); assert.equal(report.noPush,true);
  assert.equal(wf.calls.filter(s=>s.agent==='maker').length,intent==='investigate'?0:1);
  assert.equal(wf.calls.some(s=>s.label.startsWith('alternative')),false);
  for (const s of wf.calls) {
    assert.equal(s.cwd,wf.cwd); assert.equal(s.isolate,false); assert.equal(s.timeoutMs,480000);
    assert.equal(Object.hasOwn(s,'model'),false,'ordinary phases must inherit the agent model');
    if (["judge", "prose-checker"].includes(s.agent)) {
      for (const key of ["thinking", "tools", "taskOutcome"]) assert.ok(!Object.hasOwn(s, key));
      assert.doesNotMatch(s.task, /Call task_outcome/);
    } else {
      assert.equal(s.taskOutcome,'observe'); assert.equal(s.thinking,'high');
    }
  }
  for (const s of wf.calls) {
    assert.match(s.task, /Use pup --read-only for Datadog queries/);
    assert.match(s.task, /No nested delegation, workflow invocation, publishing, PR push, merging, live service mutation/);
  }
});
test('mock: investigate and recurring prompts prioritize decision evidence and honest closure', async()=> {
  for (const intent of ['investigate','recurring']) {
    const wf=fixture(args(intent)); assert.equal((await task(wf)).done,true);
    const producer=wf.calls.find(s=>s.agent===(intent==='investigate'?'evidence':'maker'));
    assert.equal(Object.hasOwn(producer, "model"), false, "decision-evidence phases inherit the producer's model");
    for (const pattern of [/existing report.*missing acceptance/i, /next distinguishing query/i, /reuse valid saved evidence/i, /compatible populations/i, /diagnostic.*causal share/i, /already-scored.*unscored.*missed customer impact/i, /no exhaustive packet/i, /requested acceptance.*unresolved required reads.*incomplete/i]) assert.match(producer.task,pattern);
    assert.match(producer.task,/suggested next checks for a human do not make an investigation incomplete/i);
    assert.ok(producer.task.includes('report/gap list (maker only) or returned evidence handoff'));
    if (intent==='investigate') assert.equal(wf.calls.length,1);
    else {
      const checker=wf.calls.find(s=>s.agent==='checker');
      assert.match(checker.task,/direct answers.*remaining required reads/i);
      assert.match(checker.task,/only concrete changed claims warrant recheck/i);
      assert.match(checker.task,/unresolved required reads mean blocked or incomplete/i);
      assert.equal(wf.calls.length,2);
    }
  }
});
for (const intent of ['poc','implement']) test(`mock: ${intent} open uses two alternatives then judge then maker`, async()=> {
  const wf=fixture(args(intent,'open')); assert.equal((await task(wf)).done,true);
  assert.deepEqual(wf.calls.slice(0,4).map(s=>s.label),['alternative-opus','alternative-luna','choose-direction','make']);
  assert.equal(wf.calls[0].agent,'judge'); assert.equal(wf.calls[0].model,undefined); assert.equal(wf.calls[1].model,'github-copilot/gpt-6-luna');
  assert.ok(wf.calls.slice(2).every(s=>!Object.hasOwn(s,'model')));
});
test('mock: alternative model overrides use machine-configured providers', async()=> {
  const wf=fixture(args('poc','open'));
  assert.equal((await privateProfile.task.default(wf)).done,true);
  assert.equal(wf.calls[0].agent,'judge'); assert.equal(wf.calls[0].model,undefined);
  assert.equal(wf.calls[1].model,'openai-codex/gpt-6-luna');
  assert.ok(wf.calls.slice(2).every(s=>!Object.hasOwn(s,'model')));
});
test("native phase roles remain restricted and accept only concrete revision evidence", async () => {
  const profile = await routingProfile({ gpt: "openai-codex", claude: "anthropic" }, true);
  for (const role of ["judge", "prose-checker"]) {
    const text = profile.render("agents/" + role + ".md");
    assert.match(text, /^---\nname: /);
    for (const line of ["runner: claude", "model: opus", "workspace-trust: existing", "permission-mode: dontAsk", "native-tools: [Read, Glob, Grep]"]) assert.ok(text.includes(line));
    assert.doesNotMatch(text, /^tools:|permission-policy: harness|system-prompt:|spawning:/m);
  }
  const wf = fixture(args("implement", "open"), s => s.label === "correctness-r1"
    ? review("needs-fix", "Observed empty input", JSON.parse(finding)) : success(s));
  const report = await profile.task.default(wf);
  assert.equal(report.done, true);
  assert.equal(report.revision, 2);
  assert.equal(report.handoffs[0].findings[0].phase, "correctness-r1");
  for (const s of wf.calls.filter(s => ["judge","prose-checker"].includes(s.agent))) {
    for (const key of ["thinking","tools","taskOutcome","model"]) assert.ok(!Object.hasOwn(s,key));
  }
  for (const invalid of [
    review("completed"," "), review("completed", "OK."),
    review("completed", "specific observations with paths or a justified non-applicability"),
    review("completed", "Reviewed src/example.ts", JSON.parse(finding)),
    review("needs-fix"), review("unknown"), review("blocked"), {...review(),ok:false}
  ]) {
    const bad = fixture(args("implement"), s => s.agent === "judge" ? invalid : success(s));
    assert.equal((await profile.task.default(bad)).partial,true);
    assert.equal(bad.calls.length,4);
  }
});

test("the maker loop uses normal workflow arguments and starts with one writer", async () => {
  const request = {intent:"implement", task:"Fix empty input handling", design:"established", acceptance:["Cover an empty input"]};
  const wf = fixture(JSON.stringify(request));
  const report = await task(wf);
  assert.equal(report.done, true);
  assert.deepEqual(wf.calls.map(s => s.label), ["make", "acceptance-r1", "correctness-r1", "prose-r1"]);
  for (const spec of wf.calls) assert.ok(spec.task.includes(JSON.stringify(request)));
});

test('mock: automatic wrapper cannot route effectful JSON and has only read',async()=> {
  const wf=fixture(args('implement','open')); assert.equal((await investigate(wf)).done,true);
  assert.equal(wf.calls.length,1); assert.deepEqual(wf.calls[0].tools,['read']); assert.equal(wf.calls[0].agent,'evidence');
  assert.equal(Object.hasOwn(wf.calls[0],'model'),false);
});
for(const [name,r] of [['execution',result('completed',{ok:false,stopReason:'timeout'})],['missing',result('completed',{taskOutcomeObservation:{kind:'unknown'}})],['status mismatch',result('completed',{taskOutcomeObservation:{kind:'reported',value:{protocol:'agent-task-outcome',version:1,status:'blocked',code:'completed',summary:'x'}}})],['blocked',result('blocked')]]) test(`mock: ${name} preserves partial proof without later phases`,async()=> {
  const wf=fixture(args('implement'),()=>r);const report=await task(wf);
  assert.equal(report.done,false);assert.equal(report.partial,true);assert.equal(report.preserved,true);assert.equal(wf.calls.length,1);assert.equal(report.history[0].proof,r.output);
});
test('mock: two targeted fix passes exhaust; current revision check proof retained',async()=> {
  const wf=fixture(args('implement'),s=>s.agent==='checker'?result('needs-fix',{output:finding}):success(s));
  const report=await task(wf);assert.equal(report.done,false);assert.match(report.reason,/exhausted/);
  assert.equal(wf.calls.filter(s=>s.label.startsWith('fix-')).length,2);
  assert.equal(wf.calls.filter(s=>s.agent==='checker').length,3);assert.equal(report.revision,3);
  assert.equal(report.history.at(-1).revision,3);
});
test('mock: fix then fresh recheck succeeds; old failure does not poison result',async()=> {
  const wf=fixture(args('implement'),s=>s.label==='acceptance-r1'?result('needs-fix',{output:finding}):success(s));
  assert.equal((await task(wf)).done,true);assert.equal(wf.calls.filter(s=>s.label.startsWith('fix-')).length,1);
});
test('implementation links maker, independent checks, findings and repair to the right revisions', async () => {
  const request = {...parseArgs(args('implement')), acceptance: ['Empty inputs are invalid']};
  const wf = fixture(JSON.stringify(request), s => {
    if (s.label === 'acceptance-r1') return result('needs-fix', {output: finding});
    if (s.label === 'fix-1') return result('completed', {output: handoff(2, {paths: ['test/example.ts']})});
    if (s.label === 'correctness-r1') return review('completed', 'Checked transition invariants');
    return success(s);
  });
  const report = await task(wf);
  assert.equal(report.done, true);
  assert.deepEqual(report.history.map(p => p.revision), [1,1,1,1,2,2,2,2]);
  assert.deepEqual(report.handoffs[0].acceptance, request.acceptance);
  assert.equal(report.handoffs[0].findings[0].phase, 'acceptance-r1');
  assert.deepEqual(report.handoffs[1].findings, []);
  assert.match(wf.calls.find(s => s.label === 'correctness-r2').task, /Checked transition invariants/);
  assert.doesNotMatch(wf.calls.find(s => s.label === 'acceptance-r2').task, /Checked transition invariants/);
  const repair = wf.calls.find(s => s.label === 'fix-1');
  assert.match(repair.task, /acceptance-r1/);
  assert.match(repair.task, /accepted empty input/);
  assert.match(repair.task, /Added parsing/);
  for (const check of wf.calls.filter(s => s.label.endsWith('-r2'))) {
    for (const part of ['src/example.ts', 'test/example.ts', 'acceptance-r1', 'Reject empty input', 'Empty inputs are invalid', '3 passed']) assert.ok(check.task.includes(part), part);
  }
});
test('implementation stops on missing, stale or unsafe maker evidence', async () => {
  for (const output of ['done', handoff(2), handoff(1, {paths: ['../other']}), handoff(1, {evidence:' '}), handoff(1, {delta:''})]) {
    const wf = fixture(args('implement'), () => result('completed', {output}));
    const report = await task(wf);
    assert.equal(report.partial, true);
    assert.equal(wf.calls.length, 1);
    assert.equal(report.history[0].proof, output);
  }
});
test('unstructured feedback or missing check evidence cannot trigger repair or success', async () => {
  for (const [code,output] of [['needs-fix','looks wrong'], ['needs-fix','{"location":"file"}'], ['completed','']]) {
    const wf = fixture(args('implement'), s => s.agent === 'judge' ? result(code, {output}) : success(s));
    const report = await task(wf);
    assert.equal(report.partial, true);
    assert.equal(wf.calls.length, 4);
  }
});
test('check evidence survives budget rejection before prose or repair', async () => {
  for (const stop of ['prose-r1', 'fix-1']) {
    const wf = fixture(args('implement'), spec => {
      if (spec.label === stop) throw new Error('BudgetExceededError');
      return spec.agent === 'checker' ? result('needs-fix', {output: finding}) : success(spec);
    });
    const report = await task(wf);
    assert.equal(report.partial, true);
    assert.equal(report.revision, 1);
    assert.match(report.reason, /BudgetExceeded/);
    assert.deepEqual(report.history.map(x => x.phase), ['make', 'acceptance-r1', 'correctness-r1', ...(stop === 'fix-1' ? ['prose-r1'] : [])]);
    assert.equal(report.history[1].proof, finding);
  }
});

test('maker normalizes relative paths and accepts a single fenced JSON object, not prose or traversal', async () => {
  for (const [output, valid] of [
    ['```json\n' + handoff(1, {paths:['./src/example.ts']}) + '\n```', true],
    [handoff(1, {paths:['./../outside']}), false],
    [handoff(1, {paths:['./C:/outside']}), false],
    ['preface ' + handoff(1), false],
    [handoff(1) + handoff(1), false],
  ]) {
    const wf = fixture(args('implement'), s => s.agent === 'maker' ? result('completed', {output}) : success(s));
    const report = await task(wf);
    assert.equal(report.done, valid);
    if (valid) assert.deepEqual(report.handoffs[0].paths, ['src/example.ts']);
    else assert.equal(wf.calls.length, 1);
  }
});

test('mock: budget/native exception preserves earlier phases',async()=> {
  const wf=fixture(args('poc'),(_,n)=> { if(n===2) throw new Error('BudgetExceededError');return result(); });
  const report=await task(wf);assert.equal(report.partial,true);assert.equal(report.history.length,1);assert.match(report.reason,/BudgetExceeded/);
});
test('mock: failed alternative never starts writer',async()=> {
  const wf=fixture(args('poc','open'),s=>result('completed',{ok:s.label!=='alternative-luna'}));
  assert.equal((await task(wf)).done,false);assert.equal(wf.calls.length,2);
});
test('mock: empty findings forbid targeted retry',async()=> {
  const wf=fixture(args('implement'),s=>s.agent==='checker'?result('needs-fix',{output:''}):success(s));
  assert.match((await task(wf)).reason,/without concrete/);assert.equal(wf.calls.filter(s=>s.label.startsWith('fix-')).length,0);
});
test('mock: push has explicit boundary and no recursive workflow/auto merge; invalid PR has no effects',async()=> {
  const wf=fixture('not-a-pr');const report=await push(wf);assert.equal(report.done,false);assert.equal(report.noMerge,true);assert.equal(wf.calls.length,0);
  const source=readFileSync(pushEntry,'utf8');
  assert.doesNotMatch(source, /from ['"]\.\//);
  assert.equal(source.match(/@model-invocation:/g)?.length, 1);
  assert.match(source, /approval.trim\(\) !== "APPROVE"/);
  assert.match(source,/@model-invocation: explicit/);assert.match(source,/return iteratePr\(composed\)/);assert.match(source,/Never merge or auto-merge/);assert.doesNotMatch(source,/workflow_run/);
  const upstream=readFileSync(new URL('../workflows/iterate-pr.ts',import.meta.url),'utf8');
  assert.match(upstream,/approval.trim\(\) !== "APPROVE"/);assert.match(upstream,/status === "PENDING"\) return wf.report\(\{ done: false/);
  assert.doesNotMatch(upstream, /wf\.(?:parallel|map)\s*\(/, "new dispatch paths require updating the push composition");
  const [spawn] = upstream.match(/wf\.spawn\(\{[\s\S]*?^    \}\);/m) ?? [];
  assert.ok(spawn, "changes to iterate-pr dispatch require updating the push composition");
  assert.doesNotMatch(spawn, /\bmodel\s*:/, "iterate-pr spawns must inherit the maker's model through the push wrapper");
});

for (const answer of ["DENY", "APPROVE"]) test(`mock: valid PR ${answer} preserves approval and Atta spawn/report overrides`, async () => {
  const cwd = await mkdtemp(join(tmpdir(), "atta-push-"));
  try {
    execFileSync("git", ["init", "-q", cwd]);
    execFileSync("git", ["-C", cwd, "remote", "add", "origin", "https://github.com/fixture/atta.git"]);
    let approved = false;
    const wf = fixture("123", () => {
      assert.equal(approved, true, "spawn must follow APPROVE");
      return result("completed", { output: "ITERATE_STATUS: GREEN", usage: { turns: 1, input: 0, output: 0, cacheRead: 0, cacheWrite: 0, contextTokens: 0, cost: 0 } });
    });
    wf.cwd = cwd;
    wf.ask = async (question, options) => {
      assert.equal(wf.calls.length, 0, "no child before approval");
      assert.ok(question.includes("fixture/atta, PR 123"));
      assert.match(question, /network access and credentials/);
      assert.equal(options.default, "DENY");
      approved = answer === "APPROVE";
      return answer;
    };
    const report = await push(wf);
    assert.equal(report.noMerge, true);
    assert.equal(report.approvalBoundary, "iterate-pr explicit APPROVE before effects");
    assert.equal(report.done, approved);
    assert.equal(wf.calls.length, approved ? 1 : 0);
    if (approved) {
      const spec = wf.calls[0];
      assert.equal(spec.agent, "maker");
      assert.equal(Object.hasOwn(spec, "model"), false, "push must inherit the maker's configured model");
      assert.equal(spec.thinking, "high");
      assert.deepEqual(spec.tools, ["read", "bash", "edit", "write", "codemode"]);
      assert.match(spec.task, /Never merge or auto-merge/);
      assert.match(report.reason, /CI green/);
    } else assert.equal(report.reason, "approval denied");
  } finally { await rm(cwd, { recursive: true, force: true }); }
});
