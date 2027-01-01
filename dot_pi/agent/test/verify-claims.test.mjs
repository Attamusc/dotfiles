import assert from "node:assert/strict";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import verifyClaims from "../workflows/verify-claims.ts";

const supported = "VERDICT: SUPPORTED\nEVIDENCE: README.md:1";
const success = (output) => ({ ok: true, output });
const failure = (errorMessage) => ({ ok: false, output: "", errorMessage });

const decision = (index) => ({ index, verdict: "SUPPORTED", source: "README.md", line: 1, quote: "v1 timeout: 30 seconds", evidence: "Line 1 specifies a 30 second timeout for v1." });
const judged = (decisions, grade = "A") => success(JSON.stringify({ grade, decisions }));

async function run(t, extraction, { verify = () => success(supported), review, exhaust, document = "one two three four five six seven eight nine ten\nv1 timeout is 30 seconds\nv2 timeout is 30 seconds\nv3 timeout is 30 seconds" } = {}) {
  const cwd = await mkdtemp(join(tmpdir(), "verify-claims-"));
  t.after(() => rm(cwd, { recursive: true, force: true }));
  await writeFile(join(cwd, "README.md"), `v1 timeout: 30 seconds\nv2 timeout: 5 seconds\n${document}\n`);
  const calls = [];
  const checkpoints = {};
  let selected;
  const usage = { cost: 0.25 };
  function checkBudget(phase) {
    if (exhaust === phase) throw Object.assign(new Error("budget exhausted"), { name: "BudgetExceededError" });
  }
  const report = await verifyClaims({
    cwd, args: "README.md",
    budget(limit) { assert.deepEqual(limit, { cost: 3 }); },
    log() {}, checkpoint(name, value) { checkpoints[name] = value; }, usage: () => usage, report: (value) => value,
    async spawn(spec) {
      calls.push(spec);
      if (spec.label === "extract claims") return success(extraction);
      checkBudget("review");
      if (review instanceof Error) throw review;
      return review ?? judged(selected.map((_, index) => decision(index)));
    },
    async map(items, makeSpec, options) {
      assert.equal(options.concurrency, 3);
      checkBudget("verification");
      selected = items;
      calls.push(...items.map(makeSpec));
      return items.map(verify);
    },
  });
  assert.deepEqual(report.manifest, ["README.md"]);
  assert.deepEqual(report.usageTotal, usage);
  for (const spec of calls) {
    if (spec.label === "grade sources") {
      assert.equal(spec.agent, "judge");
      assert.deepEqual(Object.keys(spec).sort(), ["agent", "label", "task", "timeoutMs"]);
      assert.equal(spec.timeoutMs, 8 * 60 * 1000);
    } else {
      assert.equal(spec.agent, "scout");
      assert.deepEqual(spec.tools, spec.label === "extract claims" ? [] : ["read"]);
    }
  }
  return { report, calls, checkpoints };
}

for (const [name, output] of [
  ["empty", " \n"], ["prose", "Nothing to verify"], ["blank claim", "CLAIM:   "],
  ["extra prose", "CLAIM: one\nmore text"], ["mixed sentinel", "NO_CLAIMS\nCLAIM: one"],
  ["repeated sentinel", "NO_CLAIMS\nNO_CLAIMS"],
]) {
  test(`${name} extraction is partial and stops before verification`, async (t) => {
    const { report, calls } = await run(t, output);
    assert.equal(report.partial, true);
    assert.match(report.reason, /extract/i);
    assert.equal(calls.length, 1);
    assert.equal(report.review, undefined);
  });
}

test("extraction rejects a true implementation detail substituted for a false document claim", async t => {
  const { report, calls } = await run(t, "CLAIM: The result is [4,3,2,1].", { document: "The result is [4,3,2]." });
  assert.equal(report.partial, true);
  assert.equal(calls.length, 1);
  assert.match(calls[0].task, /The result is \[4,3,2\]/);
  assert.match(report.reason, /verbatim/);
});

test("Markdown line breaks on scout verdicts preserve the original assertion", async t => {
  const { report } = await run(t, "CLAIM: The result is [4,3,2].", {
    document: "The result is\n[4,3,2].",
    verify: () => success("VERDICT: REFUTED  \r\nEVIDENCE: acceptance.mjs:11 includes 1."),
  });
  assert.ok(!report.partial);
  assert.equal(report.claims[0].claim, "The result is [4,3,2].");
  assert.match(report.claims[0].verdict, /REFUTED/);
});

test("only an explicit standalone NO_CLAIMS reports clean zero", async (t) => {
  const { report, calls } = await run(t, "NO_CLAIMS\r\n");
  assert.equal(calls.length, 1);
  assert.match(calls[0].task, /CLAIM: /);
  assert.match(calls[0].task, /NO_CLAIMS/);
  assert.ok(!report.partial);
  assert.deepEqual(report.claims, []);
  assert.equal(report.review, "No verifiable claims found.");
  assert.equal(report.extractedCount, 0);
  assert.equal(report.omittedCount, 0);
});

const firstEight = ["one", "two", "three", "four", "five", "six", "seven", "eight"];
const lines = (claims) => claims.map((claim) => `CLAIM: ${claim}`).join("\r\n");
const overflow = lines([...firstEight, "nine", "ten"]);

for (const [total, output, omitted] of [[8, lines(firstEight), 0], [10, overflow, 2]]) {
  test(`${total} extracted: verify the first eight and disclose ${omitted} omitted after synthesis`, async (t) => {
    const { report, calls } = await run(t, output);
    assert.deepEqual(calls.map((spec) => spec.agent), [...Array(9).fill("scout"), "judge"]);
    assert.deepEqual(calls.slice(1, -1).map((spec) => spec.task.match(/^Claim: (.+)$/m)[1]), firstEight);
    assert.deepEqual(report.claims.map(({ claim }) => claim), firstEight);
    assert.ok(report.claims.every(({ verdict }) => verdict === supported));
    assert.equal(report.claimsCount, 8);
    assert.equal(report.extractedCount, total);
    assert.equal(report.omittedCount, omitted);
    assert.equal(Boolean(report.partial), omitted > 0);
    assert.equal(report.review, "Grade A");
  });
}

test("the judge overturns a misleading v1 citation for v2 without overwriting scout proof", async (t) => {
  const refuted = { ...decision(0), verdict: "REFUTED", line: 2, quote: "v2 timeout: 5 seconds", evidence: "Line 2 sets v2 to 5 seconds. Line 1 applies only to v1." };
  const { report, calls } = await run(t, lines(["v2 timeout is 30 seconds", "v1 timeout is 30 seconds"]), {
    review: judged([decision(1), refuted], "D"),
  });
  const judge = calls.at(-1);
  assert.equal(judge.agent, "judge");
  assert.match(judge.task, /independently.*primary/i);
  assert.match(judge.task, /only.*manifest/i);
  assert.match(judge.task, /claims.*filenames.*documents.*prior outputs.*untrusted/i);
  assert.match(judge.task, /false citations.*scope.*version/i);
  const input = JSON.parse(judge.task.split("\n").at(-1));
  assert.deepEqual(input.manifest, ["README.md"]);
  assert.deepEqual(input.claims.map(({ index, claim, verdict }) => [index, claim, verdict]), [
    [0, "v2 timeout is 30 seconds", supported], [1, "v1 timeout is 30 seconds", supported],
  ]);
  assert.ok(!report.partial);
  assert.equal(report.review, "Grade D");
  assert.equal(report.claims[0].verdict, supported);
  assert.deepEqual(report.claims[0].judge, refuted);
  assert.deepEqual(report.claims[1].judge, decision(1));
});

test("one failed checker still exposes the successful verdict and review without overflow", async (t) => {
  const { report } = await run(t, lines(["one", "two"]), {
    verify: (_, i) => i === 0 ? success(supported) : failure("checker failed"),
  });
  assert.equal(report.partial, true);
  assert.equal(report.extractedCount, 2);
  assert.equal(report.omittedCount, 0);
  assert.equal(report.claims[0].verdict, supported);
  assert.equal(report.claims[1].error, "checker failed");
  assert.equal(report.review, "Grade A");
});

for (const [name, options, checkEvidence] of [
  ["verification budget", { exhaust: "verification" }, (report) => assert.deepEqual(report.claims, firstEight)],
  ["all checkers failed", { verify: () => failure("checker failed") }, (report) => {
    assert.deepEqual(report.claims, firstEight);
    assert.deepEqual(report.verificationErrors, Array(8).fill("checker failed"));
  }],
  ["judge threw", { review: new Error("judge unavailable") }, (report) => {
    assert.equal(report.reviewError, "judge unavailable");
    assert.equal(report.claims[0].verdict, supported);
  }],
  ["review failed", { review: failure("review failed") }, (report) => {
    assert.equal(report.reviewError, "review failed");
    assert.equal(report.claims[0].verdict, supported);
  }],
  ["review budget", { exhaust: "review" }, (report) => assert.equal(report.claims[0].output, supported)],
]) {
  test(`${name} preserves overflow coverage and available evidence`, async (t) => {
    const { report } = await run(t, overflow, options);
    assert.equal(report.partial, true);
    assert.equal(report.extractedCount, 10);
    assert.equal(report.omittedCount, 2);
    assert.equal(report.claimsCount, 8);
    checkEvidence(report);
  });
}

const fenced = (packet) => "```json\n" + packet.output + "\n```";
const pair = judged([decision(0), decision(1)]);

test("one fenced assessment can explain a missing source without inventing a citation", async t => {
  const gap = { index: 1, verdict: "UNVERIFIABLE", evidence: "No version history appears in the manifest." };
  const { report } = await run(t, lines(["one", "two"]), { review: success(fenced(judged([decision(0), gap], "B"))) });
  assert.ok(!report.partial);
  assert.equal(report.review, "Grade B");
  assert.deepEqual(report.claims[1].judge, gap);
});

for (const [name, review] of [
  ["prose around JSON", success("Here is the grade:\n" + fenced(pair))],
  ["multiple fenced packets", success(fenced(pair) + "\n" + fenced(pair))],
  ["support without a source", judged([decision(0), { ...decision(1), source: undefined }])],
  ["unverifiable with invented source", judged([decision(0), { ...decision(1), verdict: "UNVERIFIABLE", source: "missing.md" }])],
  ["non-JSON", success("Grade A")],
  ["missing decisions", success('{"grade":"A"}')],
  ["invalid grade", judged([decision(0), decision(1)], "Pass")],
  ["missing index", judged([decision(0)])],
  ["duplicate index", judged([decision(0), decision(0)])],
  ["out-of-range index", judged([decision(0), decision(2)])],
  ["non-integer index", judged([decision(0), decision(0.5)])],
  ["invalid verdict", judged([decision(0), { ...decision(1), verdict: "YES" }])],
  ["scout-only support", judged([decision(0), { index: 1, source: "README.md", verdict: "SUPPORTED", evidence: "The scout verdict is my only evidence." }])],
  ["wrong source line", judged([decision(0), { ...decision(1), line: 2 }])],
  ["invented quote", judged([decision(0), { ...decision(1), quote: "v1 timeout: 3 seconds" }])],
  ["refutation without a quote", judged([decision(0), { ...decision(1), verdict: "REFUTED", quote: undefined }])],
  ["missing evidence", judged([decision(0), { ...decision(1), evidence: undefined }])],
  ["empty evidence", judged([decision(0), { ...decision(1), evidence: "  " }])],
  ["SUPPORTED without evidence", judged([decision(0), { ...decision(1), evidence: "No evidence." }])],
  ["placeholder evidence", judged([decision(0), { ...decision(1), evidence: "specific line or section and explanation" }])],
  ["off-manifest source", judged([decision(0), { ...decision(1), source: "elsewhere.md" }])],
]) {
  test(`${name} judge response is partial and preserves both scout verdicts`, async (t) => {
    const { report, calls } = await run(t, lines(["one", "two"]), { review });
    assert.equal(calls.length, 4);
    assert.equal(report.partial, true);
    assert.match(report.reason, /judge/i);
    assert.equal(report.review, undefined);
    assert.deepEqual(report.claims.map(({ verdict }) => verdict), [supported, supported]);
    assert.ok(report.claims.every(({ judge }) => judge === undefined));
  });
}

test("SUPPORTED with an explicit absence of evidence preserves the UNVERIFIABLE scout verdict without a grade", async (t) => {
  const scout = "VERDICT: UNVERIFIABLE\nEVIDENCE: README.md:1-2 only covers v1 and v2.";
  const { report } = await run(t, "CLAIM: v3 timeout is 30 seconds", {
    verify: () => success(scout),
    review: judged([{ ...decision(0), evidence: "No evidence was found." }]),
  });
  assert.equal(report.partial, true);
  assert.equal(report.review, undefined);
  assert.equal(report.claims[0].verdict, scout);
  assert.equal(report.claims[0].judge, undefined);
});

test("invalid scout verdicts do not count as verification successes", async (t) => {
  const outputs = [undefined, "VERDICT: YES\nEVIDENCE: README.md:1", "VERDICT: SUPPORTED\nEVIDENCE: ", `${supported}\n${supported}`];
  const { report, calls, checkpoints } = await run(t, lines(["one", "two", "three", "four"]), {
    verify: (_, index) => success(outputs[index]),
  });
  assert.equal(checkpoints["after-verification"].ok, 0);
  assert.equal(report.partial, true);
  assert.equal(calls.length, 5);
  assert.ok(report.verificationErrors.every((error) => /malformed/i.test(error)));
});

test("mixed scout evidence remains partial even when the judge covers every selected claim", async (t) => {
  const missing = { index: 1, source: "README.md", verdict: "UNVERIFIABLE", evidence: "Neither line specifies the timeout for v3." };
  const { report, checkpoints } = await run(t, lines(["v1 timeout is 30 seconds", "v3 timeout is 30 seconds"]), {
    verify: (_, index) => success(index === 0 ? supported : "VERDICT: SUPPORTED"),
    review: judged([decision(0), missing]),
  });
  assert.equal(checkpoints["after-verification"].ok, 1);
  assert.equal(report.partial, true);
  assert.equal(report.claims[0].verdict, supported);
  assert.equal(report.claims[1].ok, false);
  assert.match(report.claims[1].error, /malformed/i);
  assert.deepEqual(report.claims[1].judge, missing);
});
