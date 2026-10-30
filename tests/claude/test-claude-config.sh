#!/usr/bin/env bash
# Contract tests for the Claude Code configuration: instructions extracted from
# Pi's AGENTS.md, the settings merge, the command-safety hook and the skill
# links. Everything renders into temporary homes; the real ~/.claude is untouched.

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
cmp -s "$merged" "$WORK/merged-again.json" || fail "settings merge is not idempotent"

empty_home="$WORK/empty-home"
chezmoi_in "$ROOT" "$empty_home" apply --exclude scripts "$empty_home/.claude"
jq -e '.hooks.PreToolUse | length == 1' "$empty_home/.claude/settings.json" >/dev/null ||
  fail "settings merge did not create the hook in a fresh home"
[[ -s "$empty_home/.claude/CLAUDE.md" && -f "$empty_home/.claude/hooks/command-safety.mjs" ]] ||
  fail "fresh home is missing CLAUDE.md or the hook"
printf 'ok: settings.json merge keeps user keys and is idempotent\n'

# --- command-safety hook ---------------------------------------------------
hook() {
  local command=$1 agent=$2
  jq -cn --arg command "$command" --arg agent "$agent" --arg cwd "$WORK" \
    '{tool_name: "Bash", tool_input: {command: $command}, cwd: $cwd}
     + (if $agent == "" then {} else {agent_id: $agent} end)' |
    COMMAND_SAFETY_POLICY="$ROOT/dot_pi/agent/extensions/command-safety/policy.ts" \
      node --no-warnings "$ROOT/dot_claude/hooks/command-safety.mjs" >"$WORK/hook.out"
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
