// Claude Code WorktreeCreate/WorktreeRemove hook: isolates agents in jj workspaces.
//
// Claude Code isolates parallel work with `git worktree add`. In a colocated jj
// repository that checkout has no .jj of its own, so jj commands run inside it
// resolve to the main checkout and commit the user's working copy. This creates
// a jj workspace instead.
//
// Configuring WorktreeCreate replaces Claude Code's default for every
// repository, so plain git repositories get an equivalent git worktree here.
// Both live outside the repository, under ~/.claude/worktrees/<repo>/<name>.
//
// Claude Code never runs WorktreeRemove for a finished subagent. Clean up after
// one with: node ~/.claude/hooks/worktree.mjs remove <path>
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, realpathSync, rmSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join, relative } from "node:path";

function fail(message) {
  process.stderr.write(`worktree hook: ${message}\n`);
  process.exit(1);
}

function run(command, args, cwd) {
  const result = spawnSync(command, args, { cwd, encoding: "utf8" });
  if (result.error) fail(`${command}: ${result.error.message}`);
  return { ok: result.status === 0, out: result.stdout.trim(), err: result.stderr.trim() };
}

function must(command, args, cwd) {
  const result = run(command, args, cwd);
  if (!result.ok) fail(`${command} ${args.join(" ")} failed: ${result.err}`);
  return result;
}

function findRepository(start) {
  for (let dir = start; ; dir = dirname(dir)) {
    if (existsSync(join(dir, ".jj"))) return { vcs: "jj", root: dir };
    if (existsSync(join(dir, ".git"))) return { vcs: "git", root: dir };
    if (dir === dirname(dir)) fail(`${start} is not in a jj or git repository`);
  }
}

function gitCommonDir(cwd) {
  return run("git", ["rev-parse", "--path-format=absolute", "--git-common-dir"], cwd).out;
}

function create({ cwd, name }) {
  const { vcs, root } = findRepository(realpathSync(cwd));
  const slug = name.replaceAll(/[^A-Za-z0-9_-]+/g, "-");
  const path = join(worktreesRoot, root.replaceAll(/[^A-Za-z0-9]/g, "-"), slug);

  if (existsSync(path)) {
    const reusable =
      vcs === "jj"
        ? run("jj", ["--ignore-working-copy", "workspace", "root", "--name", slug], root).out === path
        : gitCommonDir(path) === gitCommonDir(root);
    if (!reusable) fail(`${path} exists but is not a workspace of ${root}`);
    return path;
  }

  mkdirSync(dirname(path), { recursive: true });
  if (vcs === "jj") {
    // Starts from @-, the parent of the main checkout's uncommitted changes.
    must("jj", ["workspace", "add", "--name", slug, path], root);
    return path;
  }

  const branch = `worktree-${slug}`;
  if (run("git", ["show-ref", "--verify", "--quiet", `refs/heads/${branch}`], root).ok) {
    must("git", ["worktree", "add", path, branch], root);
  } else {
    must("git", ["worktree", "add", "-b", branch, path, "HEAD"], root);
  }
  return path;
}

function remove({ worktree_path: requested }) {
  if (!existsSync(requested)) return;
  const path = realpathSync(requested);
  const [repository, name, ...rest] = relative(worktreesRoot, path).split("/");
  if (repository === ".." || !name || rest.length > 0) {
    fail(`refusing to remove ${path}: not under ${worktreesRoot}`);
  }

  if (!existsSync(join(path, ".jj"))) {
    // Without --force, git keeps a worktree that still holds uncommitted work.
    must("git", ["worktree", "remove", path], path);
    return;
  }

  // Snapshot first: uncommitted work then survives as a jj change after the
  // directory is gone. Keep the directory if anything stayed out of the
  // snapshot: oversized files, untracked files or a nested repository.
  const snapshot = must("jj", ["status"], path);
  const untracked = existsSync(join(path, ".git"))
    ? must("git", ["status", "--porcelain"], path).out.split("\n").filter((line) => line.startsWith("??"))
    : [];
  if (untracked.length > 0 || /refused to snapshot|^Untracked paths:/im.test(`${snapshot.err}\n${snapshot.out}`)) {
    fail(`keeping ${path}: it holds files jj does not track\n${untracked.join("\n")}`);
  }
  must("jj", ["workspace", "forget"], path);
  rmSync(path, { recursive: true });
}

const worktreesRoot = join(realpathSync(homedir()), ".claude", "worktrees");

const [mode, target] = process.argv.slice(2);
if (mode === "remove" && target) {
  remove({ worktree_path: target });
  process.exit(0);
}

let raw = "";
for await (const chunk of process.stdin) raw += chunk;
const input = JSON.parse(raw);

if (input.hook_event_name === "WorktreeCreate") process.stdout.write(`${create(input)}\n`);
else if (input.hook_event_name === "WorktreeRemove") remove(input);
else fail(`unexpected event ${input.hook_event_name}`);
