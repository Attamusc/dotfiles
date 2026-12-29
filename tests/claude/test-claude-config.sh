#!/usr/bin/env bash
# Contract tests for the Claude Code configuration: instructions extracted from
# Pi's AGENTS.md, the subagents, the settings merge, the command-safety and
# worktree hooks and the skill links. Everything renders into temporary homes; the real ~/.claude is untouched.

set -euo pipefail

ROOT=$(cd -P -- "${1:-$(dirname -- "${BASH_SOURCE[0]}")/../..}" && pwd -P)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/test-claude-config.XXXXXX")
trap 'rm -rf -- "$WORK"' EXIT HUP INT TERM

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

chezmoi_in() {
  local source=$1 home=$2
  shift 2
  mkdir -p "$home"
  HOME="$home" chezmoi \
    --source "$source" \
    --destination "$home" \
    --cache "$WORK/cache" \
    --config "$WORK/config/chezmoi.toml" \
    --persistent-state "$WORK/state.boltdb" \
    --no-tty \
    "$@" 2> >(grep -v 'config file template has changed' >&2)
}

mkdir -p "$WORK/cache" "$WORK/config"
HOME="$WORK/home" chezmoi --source "$ROOT" --destination "$WORK/home" --cache "$WORK/cache" --no-tty \
  execute-template --init --file "$ROOT/.chezmoi.toml.tmpl" >"$WORK/config/chezmoi.toml"

# --- CLAUDE.md -------------------------------------------------------------
rendered="$WORK/CLAUDE.md"
chezmoi_in "$ROOT" "$WORK/home" execute-template --file "$ROOT/dot_claude/CLAUDE.md.tmpl" >"$rendered"

for heading in 'Proactive Mindset' 'Prose Discipline' 'Verify Before Claiming Done' 'Investigate Before Fixing'; do
  grep -qx "### $heading" "$rendered" || fail "CLAUDE.md is missing section: $heading"
done
for absent in '# You are Pi' 'Search Narrowly' '## MCP Servers' 'herdr' '`session-reader`' '`implement`'; do
  ! grep -qiF -- "$absent" "$rendered" || fail "CLAUDE.md carries Pi-only content: $absent"
done
grep -qF '`commit`' "$rendered" || fail "CLAUDE.md skill triggers lost the commit row"
! grep -qx -- '---' "$rendered" || fail "CLAUDE.md carries a section separator"
printf 'ok: CLAUDE.md extracts the shared principles and skill triggers\n'

mutated="$WORK/mutated-source"
mkdir -p "$mutated/dot_pi/agent" "$mutated/dot_claude"
cp -- "$ROOT/dot_claude/CLAUDE.md.tmpl" "$mutated/dot_claude/"
cp -R -- "$ROOT/dot_agents" "$mutated/"
sed 's/^### Prose Discipline$/### Writing/' "$ROOT/dot_pi/agent/AGENTS.md" >"$mutated/dot_pi/agent/AGENTS.md"
if chezmoi_in "$mutated" "$WORK/home" execute-template --file "$mutated/dot_claude/CLAUDE.md.tmpl" >/dev/null 2>"$WORK/mutated.err"; then
  fail "CLAUDE.md rendered although a required section was renamed"
fi
grep -qF 'Prose Discipline' "$WORK/mutated.err" || fail "missing-section error does not name the section"
printf 'ok: CLAUDE.md fails loudly when a required section disappears\n'

# --- subagents -------------------------------------------------------------
agents_home="$WORK/agents-home"
mkdir -p "$agents_home/.claude"
chezmoi_in "$ROOT" "$agents_home" apply --exclude scripts "$agents_home/.claude/agents"
for agent in worker reviewer validator adversarial-reviewer; do
  file="$agents_home/.claude/agents/$agent.md"
  [[ "$(head -n 1 "$file")" == '---' ]] || fail "$agent: frontmatter is not on the first line"
  grep -qx "name: $agent" "$file" || fail "$agent: name does not match its file"
  grep -q '^description: .' "$file" || fail "$agent: missing description"
  ! grep -qF '{{' "$file" || fail "$agent: unrendered template directive"
  grep -qF "\`$agent\`" "$rendered" || fail "CLAUDE.md does not say when to use $agent"
done
for agent in reviewer validator adversarial-reviewer; do
  tools=$(sed -n 's/^tools: //p' "$agents_home/.claude/agents/$agent.md")
  [[ -n "$tools" && ! "$tools" =~ (Edit|Write|Agent) ]] || fail "$agent: review tools are not read-only: $tools"
  [[ "$tools" == *LSP* ]] || fail "$agent: cannot use the language servers"
done
grep -qx 'isolation: worktree' "$agents_home/.claude/agents/worker.md" || fail "worker is not isolated"
adversary="$agents_home/.claude/agents/adversarial-reviewer.md"
grep -qF '## Verdict Scale (D3)' "$adversary" || fail "adversarial-reviewer lost Pi's method"
for absent in 'codemode' '~/.pi/agent/reviews' 'thinking: high' 'claude-opus-5.5'; do
  ! grep -qF -- "$absent" "$adversary" || fail "adversarial-reviewer carries Pi-only content: $absent"
done
for skill in $(sed -n 's/.*load `\(adversarial-[a-z-]*\)`.*/\1/p' "$adversary") adversarial-shepardize; do
  [[ -f "$ROOT/dot_pi/agent/skills/$skill/SKILL.md" ]] || fail "adversarial-reviewer points at a missing procedure: $skill"
done
printf 'ok: subagents render, stay read-only where promised and match CLAUDE.md\n'

# --- language servers ------------------------------------------------------
lsp_home="$WORK/lsp-home"
mkdir -p "$lsp_home/.claude" "$lsp_home/.local/share"
chezmoi_in "$ROOT" "$lsp_home" apply --exclude scripts "$lsp_home/.claude/skills" "$lsp_home/.local/share/claude-lsp"
plugin="$lsp_home/.claude/skills/language-servers"
lsp_root="$lsp_home/.local/share/claude-lsp"
jq -e '.name == "language-servers"' "$plugin/.claude-plugin/plugin.json" >/dev/null || fail "language server plugin manifest is wrong"
jq -e '[.[].extensionToLanguage | keys[]] | length == (unique | length)' "$plugin/.lsp.json" >/dev/null ||
  fail "two language servers claim the same extension"
installer="$ROOT/.chezmoiscripts/run_onchange_after_18-install-claude-language-servers.sh.tmpl"
while IFS= read -r command; do
  case "$command" in
    "$lsp_root/bin/"*)
      grep -qF "\$root/bin/${command##*/}\"" "$installer" || fail "installer never verifies ${command##*/}" ;;
    "$lsp_root/node_modules/.bin/"*)
      jq -e --arg bin "${command##*/}" '[.packages[].bin // {} | keys[]] | index($bin) != null' \
        "$lsp_root/package-lock.json" >/dev/null || fail "no pinned npm package provides ${command##*/}" ;;
    *) fail "language server is not run from the managed directory: $command" ;;
  esac
done < <(jq -r '.[].command' "$plugin/.lsp.json")
jq -e --slurpfile manifest "$lsp_root/package.json" '.packages[""].dependencies == $manifest[0].dependencies' \
  "$lsp_root/package-lock.json" >/dev/null || fail "language server lockfile does not match package.json"
printf 'ok: language servers run only from the pinned install directory\n'

# --- settings.json merge ---------------------------------------------------
settings_home="$WORK/settings-home"
mkdir -p "$settings_home/.claude"
cat >"$settings_home/.claude/settings.json" <<'JSON'
{
  "theme": "auto",
  "modelSettings": { "claude-opus-5-5": { "effortLevel": "high" } },
  "hooks": {
    "PreToolUse": [
      { "matcher": "Edit", "hooks": [{ "type": "command", "command": "echo keep-me" }] },
      {
        "matcher": "Bash|Read",
        "hooks": [
          { "type": "command", "command": "node old/command-safety.mjs" },
          { "type": "command", "command": "echo preserve-this-unrelated-hook", "timeout": 23 },
          { "type": "prompt", "prompt": "Check command-safety.mjs usage" }
        ]
      },
      { "matcher": "Bash", "hooks": [{ "type": "command", "command": "node duplicate/command-safety.mjs" }] }
    ],
    "Stop": [ { "hooks": [{ "type": "command", "command": "echo stop" }] } ]
  }
}
JSON
for _ in 1 2; do
  chezmoi_in "$ROOT" "$settings_home" apply --exclude scripts "$settings_home/.claude/settings.json"
done
merged="$settings_home/.claude/settings.json"
jq -e '.theme == "auto" and .modelSettings["claude-opus-5-5"].effortLevel == "high"' "$merged" >/dev/null ||
  fail "settings merge dropped user keys"
jq -e '.hooks.Stop | length == 1' "$merged" >/dev/null || fail "settings merge dropped other hook events"
jq -e '[.hooks.PreToolUse[] | select(.matcher == "Edit")] | length == 1' "$merged" >/dev/null ||
  fail "settings merge dropped an unrelated PreToolUse hook"
jq -e '[.hooks.PreToolUse[] | select(.matcher == "Bash|Read")] == [
  {"matcher": "Bash|Read", "hooks": [
    {"type": "command", "command": "echo preserve-this-unrelated-hook", "timeout": 23},
    {"type": "prompt", "prompt": "Check command-safety.mjs usage"}
  ]}
]' "$merged" >/dev/null || fail "settings merge dropped unrelated hooks from a shared entry"
jq -e '[.hooks.PreToolUse[].hooks[] | select(.type == "command") |
  select(.command | contains("command-safety.mjs"))] | length == 1' "$merged" >/dev/null ||
  fail "settings merge did not leave exactly one command-safety hook"
chezmoi_in "$ROOT" "$settings_home" cat "$settings_home/.claude/settings.json" >"$WORK/merged-again.json"
jq -e '.statusLine.command == "node \"$HOME/.claude/statusline.mjs\""' "$merged" >/dev/null ||
  fail "settings merge did not register the status line"
cmp -s "$merged" "$WORK/merged-again.json" || fail "settings merge is not idempotent"

empty_home="$WORK/empty-home"
chezmoi_in "$ROOT" "$empty_home" apply --exclude scripts "$empty_home/.claude"
jq -e '[.hooks.PreToolUse, .hooks.WorktreeCreate, .hooks.WorktreeRemove] | all(length == 1)' \
  "$empty_home/.claude/settings.json" >/dev/null || fail "settings merge did not create the hooks in a fresh home"
[[ -s "$empty_home/.claude/CLAUDE.md" && -f "$empty_home/.claude/hooks/command-safety.mjs" &&
  -f "$empty_home/.claude/hooks/worktree.mjs" ]] || fail "fresh home is missing CLAUDE.md or a hook"
printf 'ok: settings.json merge keeps user keys and is idempotent\n'

# --- command-safety hook ---------------------------------------------------
# Run the command settings.json registers, against the hook deployed beside it.
safety_command=$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$empty_home/.claude/settings.json")
hook() {
  local command=$1 agent=$2
  jq -cn --arg command "$command" --arg agent "$agent" --arg cwd "$WORK" \
    '{tool_name: "Bash", tool_input: {command: $command}, cwd: $cwd}
     + (if $agent == "" then {} else {agent_id: $agent} end)' |
    HOME="$empty_home" PATH="${hook_path-$PATH}" \
      COMMAND_SAFETY_POLICY="${hook_policy-$ROOT/dot_pi/agent/extensions/command-safety/policy.ts}" \
      /bin/sh -c "$safety_command" >"$WORK/hook.out" 2>"$WORK/hook.err"
  if [[ -s "$WORK/hook.out" ]]; then
    jq -r '.hookSpecificOutput.permissionDecision' "$WORK/hook.out"
  else
    printf 'allow\n'
  fi
}
expect_hook() {
  local expected=$1 command=$2 agent=${3:-}
  local actual
  actual=$(hook "$command" "$agent")
  [[ "$actual" == "$expected" ]] ||
    fail "hook: '$command' (agent=${agent:-main}) gave $actual, expected $expected"
}
expect_hook allow 'ls -la'
expect_hook ask 'git push --force origin main'
expect_hook deny 'git push --force origin main' sub-1
expect_hook ask 'rm -rf ~/projects'
expect_hook allow 'jj abandon'
expect_hook deny 'jj abandon' sub-1
expect_hook deny 'find / -name x' sub-1
expect_hook allow 'find / -name x'
printf 'ok: command-safety hook maps Pi policy to ask/deny\n'

hook_policy="$WORK/missing-policy.ts" expect_hook ask 'ls -la'
hook_path="$WORK/no-node" expect_hook ask 'ls -la'
mv "$empty_home/.claude/hooks/command-safety.mjs" "$WORK/"
expect_hook ask 'ls -la'
mv "$WORK/command-safety.mjs" "$empty_home/.claude/hooks/"
printf 'ok: a command-safety hook that cannot run asks instead of allowing\n'

# --- status line -----------------------------------------------------------
statusline() {
  HOME="$empty_home" sh -c "$(jq -r '.statusLine.command' "$empty_home/.claude/settings.json")" | sed 's/\x1b\[[0-9;]*m//g'
}
actual=$(jq -n '{model: {display_name: "Opus"}, effort: {level: "high"}, context_window: {used_percentage: 8.4},
  rate_limits: {five_hour: {used_percentage: 23.5, resets_at: (now + 8130)},
                seven_day: {used_percentage: 91.2, resets_at: (now + 273630)}}}' | statusline)
[[ "$actual" == '5h 77% left (2h 15m) · 7d 9% left (3d 4h) · ctx 8% · Opus high' ]] || fail "status line shows: $actual"
actual=$(jq -n '{model: {display_name: "Haiku"}, context_window: {used_percentage: null}}' | statusline)
[[ "$actual" == 'Haiku' ]] || fail "status line without limits shows: $actual"
actual=$(jq -n '{rate_limits: {five_hour: {used_percentage: null, resets_at: null}, seven_day: {used_percentage: 104, resets_at: (now + 90)}},
  context_window: {used_percentage: 8}}' | statusline)
[[ "$actual" == '7d 0% left (2m) · ctx 8%' ]] || fail "status line with partial limits shows: $actual"
actual=$(jq -n '{model: {display_name: "Haiku"}, rate_limits: null}' | statusline)
[[ "$actual" == 'Haiku' ]] || fail "status line with null limits shows: $actual"
printf 'ok: status line shows remaining limits and tolerates missing ones\n'

# --- shared todos ----------------------------------------------------------
# The task package is private, so a stub stands in and prints how it was started.
todo_home="$WORK/todo-home"
mkdir -p "$todo_home/.claude/skills" "$todo_home/.pi/agent/extensions"
chezmoi_in "$ROOT" "$todo_home" apply --exclude scripts "$todo_home/.claude/skills/shared-todos" "$todo_home/.pi/agent/extensions/todos"
pin="$todo_home/.pi/agent/extensions/todos/package-pin.json"
package="$todo_home/.local/share/pi-agent-tasks/$(jq -r .sha256 "$pin")"
mkdir -p "$package/node_modules/@attamusc/agent-tasks" "$WORK/todo-repo/.git" "$WORK/todo-repo/sub"
cp "$pin" "$package/.installed-release.json"
jq '{name: "@attamusc/agent-tasks", version, private: true}' "$pin" >"$package/node_modules/@attamusc/agent-tasks/package.json"
printf 'import { mkdir } from "node:fs/promises";\nexport const initializeStore = (root) => mkdir(root, { recursive: true });\n' >"$package/core.mjs"
printf 'export const startTaskMcpServer = (options) => console.log(JSON.stringify(options));\n' >"$package/mcp.mjs"
todo_plugin="$todo_home/.claude/skills/shared-todos"
todo_server() {
  HOME="$todo_home" CLAUDE_CODE_SESSION_ID=abc TODO_SCOPE_CWD="${todo_cwd-$WORK/todo-repo/sub}" PI_TODO_PATH="$1" \
    node --no-warnings "$todo_plugin/server.mjs"
}
started=$(todo_server '')
expected=$(HOME="$todo_home" node --no-warnings --input-type=module -e '
  const [scope, cwd] = process.argv.slice(1);
  const { scopedTodosDir } = await import(scope);
  console.log(scopedTodosDir(cwd, `${process.env.HOME}/.pi/history`));' \
  "$todo_home/.pi/agent/extensions/todos/scope.ts" "$WORK/todo-repo/sub")
jq -e --arg store "$expected" '.storeRoot == $store and .actorId == "claude-abc" and .allowForce == false
  and (.allowedActions | index("claim") != null and index("delete") == null)' <<<"$started" >/dev/null ||
  fail "shared todo server started with: $started"
[[ -d "$expected" ]] || fail "shared todo server did not create the store"
[[ "$(todo_server "$WORK/other-store" | jq -r .storeRoot)" == "$WORK/other-store" ]] || fail "shared todo server ignores PI_TODO_PATH"
# Restarting creates the unscoped "sub" alias, which a second checkout then finds taken.
todo_server '' >/dev/null
mkdir -p "$WORK/other-repo/sub/.git"
todo_cwd="$WORK/other-repo/sub" todo_server '' >/dev/null
started=$(todo_cwd="$WORK/other-repo/sub" todo_server '' 2>"$WORK/todo.err") || fail "a taken alias stopped the shared todo server"
grep -q 'Both legacy and repository-scoped' "$WORK/todo.err" || fail "a taken alias was not reported"
[[ "$(jq -r .storeRoot <<<"$started")" == "$todo_home/.pi/history/sub-"*/todos ]] || fail "a taken alias changed the store: $started"
jq -e '.mcpServers.todos.env.TODO_SCOPE_CWD == "${CLAUDE_PROJECT_DIR}"' "$todo_plugin/.mcp.json" >/dev/null ||
  fail "shared todos are not scoped to the project"
grep -qx '## Frontier algorithm' "$todo_plugin/skills/todo-tracker/SKILL.md" || fail "todo-tracker skill lost Pi's conventions"
printf 'ok: shared todo server uses the same store as Pi\n'

# --- worktree hook ---------------------------------------------------------
# jj and git read identity and settings from the environment, not the real home.
tree_home=$(cd -P -- "$WORK" && pwd -P)/tree-home
mkdir -p "$tree_home"
export JJ_CONFIG="$WORK/jj.toml" GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\nname = "Test"\nemail = "test@example.invalid"\n' >"$JJ_CONFIG"
printf '[user]\nname = Test\nemail = test@example.invalid\n' >"$GIT_CONFIG_GLOBAL"
worktree_create() {
  jq -cn --arg cwd "$1" --arg name "$2" '{hook_event_name: "WorktreeCreate", cwd: $cwd, name: $name}' |
    HOME="$tree_home" node "$ROOT/dot_claude/hooks/worktree.mjs"
} 2>"${3:-$WORK/tree.err}"
worktree_remove() {
  jq -cn --arg path "$1" '{hook_event_name: "WorktreeRemove", cwd: "/", worktree_path: $path}' |
    HOME="$tree_home" node "$ROOT/dot_claude/hooks/worktree.mjs" 2>"$WORK/tree.err"
}
jj_quiet() { jj --quiet --no-pager "$@"; }
jj_descriptions() { jj_quiet --ignore-working-copy -R "$1" log --no-graph -r 'all()' -T 'description.first_line() ++ "\n"'; }

jj_repo="$tree_home/jj-repo"
jj_quiet git init --colocate "$jj_repo"
mkdir "$jj_repo/sub"
echo base >"$jj_repo/sub/file"
(cd "$jj_repo" && jj_quiet commit -m base && echo wip >wip)
tree_pids=()
for i in 1 2 3 4; do
  worktree_create "$jj_repo/sub" "agent-$i" "$WORK/tree-$i.err" >"$WORK/tree-$i" &
  tree_pids[$i]=$!
done
tree_failed=0
for i in 1 2 3 4; do
  if wait "${tree_pids[$i]}"; then
    continue
  else
    printf 'error: parallel jj workspace agent-%s exited %s (stderr, up to 4096 bytes):\n' "$i" "$?" >&2
    head -c 4096 "$WORK/tree-$i.err" >&2 || :
    printf '\n' >&2
    tree_failed=1
  fi
done
(( tree_failed == 0 )) || fail "parallel jj workspace creation failed"
for i in 1 2 3 4; do
  [[ -f "$(cat "$WORK/tree-$i")/sub/file" ]] || fail "parallel jj workspace agent-$i was not created"
done
tree=$(cat "$WORK/tree-1")
[[ "$tree" == "$tree_home/.claude/worktrees/"*/agent-1 ]] || fail "jj workspace is in the wrong place: $tree"
[[ ! -e "$tree/wip" ]] || fail "jj workspace includes the main checkout's uncommitted work"
[[ "$(cd "$tree" && jj_quiet root)" == "$tree" ]] || fail "jj in the workspace resolves to another checkout"
[[ "$(worktree_create "$jj_repo" agent-1)" == "$tree" ]] || fail "existing jj workspace was not reused"

(cd "$tree" && echo done >result && jj_quiet commit -m 'agent work' && echo loose >uncommitted)
[[ -f "$jj_repo/wip" && ! -e "$jj_repo/result" ]] || fail "agent work leaked into the main checkout"
worktree_remove "$tree" || fail "jj workspace removal failed: $(cat "$WORK/tree.err")"
[[ ! -e "$tree" ]] || fail "removed jj workspace is still on disk"
! grep -q '^agent-1:' <<<"$(jj_quiet -R "$jj_repo" workspace list)" || fail "removed jj workspace is still registered"
grep -qx 'agent work' <<<"$(jj_descriptions "$jj_repo")" ||
  fail "removal dropped the agent's commit: $(jj_descriptions "$jj_repo")"
[[ -n "$(jj_quiet -R "$jj_repo" log --no-graph -r 'files(root:"uncommitted")' -T 'change_id')" ]] ||
  fail "removal dropped the agent's uncommitted work"

tree=$(cat "$WORK/tree-2")
head -c 2000000 /dev/zero >"$tree/oversized"
! worktree_remove "$tree" || fail "removed a workspace holding a file jj refused to snapshot"
[[ -f "$tree/oversized" ]] || fail "oversized file was deleted"

tree=$(cat "$WORK/tree-3")
git init -q "$tree/nested"
echo base >"$tree/nested/file"
git -C "$tree/nested" add file
git -C "$tree/nested" commit -qm base
! worktree_remove "$tree" || fail "removed a workspace holding a nested repository"
[[ -f "$tree/nested/file" ]] || fail "nested repository was deleted"

tree=$(cat "$WORK/tree-4")
echo loose >"$tree/manual"
HOME="$tree_home" node "$ROOT/dot_claude/hooks/worktree.mjs" remove "$tree" || fail "manual removal failed"
[[ ! -e "$tree" ]] || fail "manually removed workspace is still on disk"
[[ -n "$(jj_quiet -R "$jj_repo" log --no-graph -r 'files(root:"manual")' -T 'change_id')" ]] ||
  fail "manual removal dropped uncommitted work"

printf '[snapshot]\nauto-track = "none()"\n' >>"$JJ_CONFIG"
tree=$(worktree_create "$jj_repo" agent-5)
echo loose >"$tree/untracked"
! worktree_remove "$tree" || fail "removed a workspace holding files jj does not track"
[[ -f "$tree/untracked" ]] || fail "untracked file was deleted"

git_repo="$tree_home/git-repo"
git init -q "$git_repo"
echo base >"$git_repo/file"
git -C "$git_repo" add file
git -C "$git_repo" commit -qm base
tree=$(worktree_create "$git_repo" feature/one) || fail "git worktree creation failed: $(cat "$WORK/tree.err")"
[[ "$(git -C "$tree" branch --show-current)" == worktree-feature-one ]] || fail "git worktree has the wrong branch"
[[ "$(worktree_create "$git_repo" feature/one)" == "$tree" ]] || fail "existing git worktree was not reused"
echo dirty >"$tree/dirty"
! worktree_remove "$tree" || fail "removed a git worktree with uncommitted work"
rm -- "$tree/dirty"
worktree_remove "$tree" || fail "clean git worktree removal failed: $(cat "$WORK/tree.err")"
[[ ! -e "$tree" ]] || fail "removed git worktree is still on disk"

! worktree_remove "$jj_repo" || fail "hook removed a directory it does not own"
[[ -d "$jj_repo" ]] || fail "main checkout was deleted"
mkdir "$tree_home/plain"
! worktree_create "$tree_home/plain" x >/dev/null || fail "hook accepted a directory outside any repository"
printf 'ok: worktree hook isolates jj and git agents and keeps their work\n'

# --- skill links -----------------------------------------------------------
link_home="$WORK/link-home"
mkdir -p "$link_home/.agents/skills/alpha" "$link_home/.agents/skills/beta" \
  "$link_home/.agents/skills/no-skill-md" "$link_home/.pi/agent/skills/commit" \
  "$link_home/.pi/agent/skills/implement" "$link_home/.claude/skills/synced" \
  "$link_home/elsewhere/beta"
for skill in .agents/skills/alpha .agents/skills/beta .pi/agent/skills/commit .pi/agent/skills/implement elsewhere/beta; do
  printf -- '---\nname: x\n---\n' >"$link_home/$skill/SKILL.md"
done
ln -s "$link_home/elsewhere/beta" "$link_home/.claude/skills/beta"
ln -s "$link_home/.agents/skills/gone" "$link_home/.claude/skills/gone"
ln -s "$link_home/elsewhere/missing" "$link_home/.claude/skills/foreign-dangling"

script="$WORK/link-skills.sh"
chezmoi_in "$ROOT" "$WORK/home" execute-template \
  --file "$ROOT/.chezmoiscripts/run_after_41-link-claude-skills.sh.tmpl" |
  sed 's|^source /tmp/chezmoi-utils.sh$|green= reset=|' >"$script"
for _ in 1 2; do
  HOME="$link_home" bash "$script" >"$WORK/link.out"
done

skills="$link_home/.claude/skills"
[[ "$(readlink "$skills/alpha")" == "$link_home/.agents/skills/alpha" ]] || fail "shared skill not linked"
[[ "$(readlink "$skills/commit")" == "$link_home/.pi/agent/skills/commit" ]] || fail "commit skill not linked"
[[ ! -e "$skills/implement" ]] || fail "Pi-only skill was linked"
[[ ! -e "$skills/no-skill-md" ]] || fail "directory without SKILL.md was linked"
[[ "$(readlink "$skills/beta")" == "$link_home/elsewhere/beta" ]] || fail "foreign symlink was replaced"
[[ -d "$skills/synced" && ! -L "$skills/synced" ]] || fail "synced directory was touched"
[[ ! -L "$skills/gone" ]] || fail "stale owned link was not pruned"
[[ -L "$skills/foreign-dangling" ]] || fail "foreign dangling link was pruned"
grep -qF 'already linked' "$WORK/link.out" || fail "second run was not a no-op"
printf 'ok: skill links are additive, owned and idempotent\n'

printf 'ok: claude configuration contract passed\n'
