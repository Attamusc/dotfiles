check_agent_contract() {
  local settings="$PUBLIC_SOURCE/.data/pi/agent/settings.json"
  local mcp="$PUBLIC_SOURCE/.data/pi/agent/mcp.json"
  local opencode_template=dot_config/opencode/private_opencode.jsonc.tmpl
  local opencode_public="$WORK/opencode-public.json"
  local opencode_private="$WORK/opencode-private.json"
  local pi_routing_public="$WORK/pi-routing-public"
  local pi_routing_private="$WORK/pi-routing-private"
  local pi_routing_planner_private="$WORK/pi-routing-planner-private"
  local private_providers="$PUBLIC_SOURCE/.data-private/pi/agent/model-providers.json"
  local private_settings="$PUBLIC_SOURCE/.data-private/pi/agent/settings.json"
  local agent
  local private_mcp="$PUBLIC_SOURCE/.data-private/pi/agent/mcp.json"
  local public_mcp_backup="$WORK/public-mcp-backup.json"
  local hook=.chezmoiscripts/run_onchange_after_30-setup-pi.sh.tmpl
  local old_hook="$PUBLIC_SOURCE/.chezmoiscripts/run_once_after_30-setup-pi.sh.tmpl"
  local darwin_hook="$WORK/pi-darwin-hook.sh"
  local fedora_hook="$WORK/pi-fedora-hook.sh"
  local changed_hook="$WORK/pi-changed-hook.sh"
  local settings_backup="$WORK/pi-settings-backup.json"
  local settings_changed="$WORK/pi-settings-changed.json"
  local mise_home="$WORK/pi-fedora-home"
  local mise_stub="$mise_home/.local/bin/mise"
  local gh_stub="$mise_home/.local/bin/gh"
  local fake_pi="$mise_home/.local/bin/pi"
  local mise_stub_log="$WORK/mise-stub.log"
  local mise_stub_expected="$WORK/mise-stub.expected"
  local gh_stub_log="$WORK/gh-stub.log"
  local gh_stub_expected="$WORK/gh-stub.expected"
  local active_runtime_files="$WORK/active-runtime-files"
  local cmux_heading_probe="$WORK/cmux-heading-probe.md"
  local cmux_uppercase_probe="$WORK/cmux-uppercase-probe.md"
  local cmux_pattern='pi-cmux|CMUX_HOME|skills/cmux|(^|[^[:alnum:]_-])cmux([^[:alnum:]_-]|$)'
  local relative_path runtime_file platform stage rendered

  [[ -f "$settings" && -f "$mcp" && -f "$PUBLIC_SOURCE/$opencode_template" ]] || \
    fail "missing public agent configuration"
  [[ -f "$PUBLIC_SOURCE/$hook" ]] || fail "missing Pi package reconciliation hook"
  [[ ! -e "$old_hook" ]] || fail "warning-only Pi setup hook remains"
  [[ ! -e "$PUBLIC_SOURCE/dot_pi/agent/extensions/pi-workflows" \
    && ! -L "$PUBLIC_SOURCE/dot_pi/agent/extensions/pi-workflows" ]] || \
    fail "local or symlinked pi-workflows duplicate remains"

  [[ ! -e "$PUBLIC_SOURCE/dot_pi/agent/skills/cmux" \
    && ! -L "$PUBLIC_SOURCE/dot_pi/agent/skills/cmux" ]] || \
    fail "cmux skill path remains in managed runtime"
  : >"$active_runtime_files"
  while IFS= read -r -d '' runtime_file; do
    relative_path=${runtime_file#"$PUBLIC_SOURCE/"}
    is_runtime_source "$relative_path" || continue
    printf '%s\n' "$runtime_file" >>"$active_runtime_files"
  done < <(find "$PUBLIC_SOURCE" \( -type f -o -type l \) -print0)
  if grep -Ei 'pi-cmux|CMUX_HOME|skills/cmux|(^|/)cmux(/|$)' "$active_runtime_files" >/dev/null 2>&1; then
    fail "cmux remains in an active managed runtime path"
  fi
  while IFS= read -r runtime_file; do
    if grep -Eiq "$cmux_pattern" "$runtime_file"; then
      fail "cmux remains in active managed runtime configuration"
    fi
  done <"$active_runtime_files"
  printf '%s\n' '### Use cmux' >"$cmux_heading_probe"
  grep -Eiq "$cmux_pattern" "$cmux_heading_probe" || \
    fail "cmux scanner ignores active Markdown headings"
  printf '%s\n' '### Use CMUX' >"$cmux_uppercase_probe"
  grep -Eiq "$cmux_pattern" "$cmux_uppercase_probe" || \
    fail "cmux scanner is case-sensitive"

  render_source_template darwin arm64 '' '' "$opencode_template" "$opencode_public"
  jq empty "$opencode_public" || fail "public OpenCode configuration rendered invalid JSON"

  python3 - "$settings" "$mcp" "$opencode_public" "$PUBLIC_SOURCE/dot_config/opencode" <<'PY'
import json
import pathlib
import re
import sys

settings=json.loads(pathlib.Path(sys.argv[1]).read_text())
mcp=json.loads(pathlib.Path(sys.argv[2]).read_text())
opencode=json.loads(pathlib.Path(sys.argv[3]).read_text())
expected_packages=[
    "git:github.com/HazAT/glimpse",
    "git:github.com/Attamusc/pi-interactive-subagents@47ab1de713733c9f86dbdf29e7e80ecc5434f6cc",
    "git:github.com/Attamusc/pi-television@eda8453fab02b88aa9cff04baf570e5a8741a8e7",
    "git:github.com/Attamusc/pi-lsp@9d26e3364cc1483f5556eba87fdf83157ac3dbe0",
    "git:github.com/Attamusc/pi-workflows@8f7ba9c04a1aa3753c620a814c4eaf99043aea6b",
    "git:github.com/Attamusc/pi-goals@9bed238e9d2cb85005b446dbb71ebcd9a33eb735",
]
assert settings["packages"] == expected_packages
assert settings["extensions"] == []
assert len(settings["packages"]) == len(set(settings["packages"]))
for package in settings["packages"]:
    assert "pi-cmux" not in package
    assert "pi-herdr" not in package
for package in settings["packages"]:
    if package.startswith("git:github.com/Attamusc/"):
        assert re.search(r"@[0-9a-f]{40}$", package)
assert mcp == {"mcpServers": {}}
assert settings["defaultTools"] == ["+codemode"]
assert "lastChangelogVersion" not in settings
assert settings["quietStartup"] is True
assert opencode == {
    "model": "github-copilot/gpt-6-sol",
    "mcp": {"servers": {}},
}
root = pathlib.Path(sys.argv[4])
allowed = ["git log*", "git diff*", "git show*", "jj log*", "jj diff*", "jj show*"]
for name in ("planner", "spec", "advisor"):
    source = (root / "agents" / f"{name}.md").read_text()
    frontmatter = source.split("---", 2)[1]
    assert not re.search(r"^(permission|tools):", frontmatter, re.MULTILINE)
    rules = re.findall(r'  - action: (\w+)\n    resource: "([^"\n]+)"\n    effect: (\w+)', frontmatter)
    effect = "deny" if name == "advisor" else "allow"
    resources = allowed if name == "advisor" else [*allowed, "wc *", "find *", "ls *"]
    assert rules == [("edit", "*", effect), ("shell", "*", "ask"),
                     *(("shell", resource, "allow") for resource in resources)], name
    assert "mode: subagent" in frontmatter
    model = "claude-opus-5.5" if name == "advisor" else "gpt-6-sol"
    assert f"model: github-copilot/{model}" in frontmatter
for name in ("note", "research", "plan"):
    source = (root / "commands" / f"{name}.md").read_text()
    frontmatter = source.split("---", 2)[1]
    assert "subagent: true" in frontmatter and "subtask:" not in frontmatter
    assert "$ARGUMENTS" in source
assert "agent: planner" in (root / "commands" / "plan.md").read_text()
for document in (settings, mcp, opencode):
    encoded=json.dumps(document)
    assert "/Users/" not in encoded and "/home/" not in encoded
PY

  mkdir -p "$pi_routing_public" "$pi_routing_private"
  for agent in adversarial-reviewer council-sol planner researcher private_reviewer scout private_validator worker evidence maker checker judge prose-checker; do
    render_source_template darwin arm64 '' '' \
      "dot_pi/agent/agents/$agent.md.tmpl" "$pi_routing_public/${agent#private_}.md"
  done
  render_source_template darwin arm64 '' '' \
    dot_pi/agent/extensions/answer/index.ts.tmpl "$pi_routing_public/answer.ts"
  render_source_template darwin arm64 '' '' \
    dot_pi/agent/settings.json.tmpl "$pi_routing_public/settings.json"
  render_source_template darwin arm64 '' '' \
    dot_pi/agent/workflows/atta-task.ts.tmpl "$pi_routing_public/atta-task.ts"

  mkdir -p "$(dirname "$private_providers")"
  cat >"$private_providers" <<'EOF'
{
  "gpt": "openai-codex",
  "claude": "anthropic"
}
EOF
  cat >"$private_settings" <<'EOF'
{
  "defaultProvider": "openai-codex",
  "defaultModel": "gpt-6.2-sol",
  "packages": ["git:github.com/example/private-package@0123456789abcdef0123456789abcdef01234567"],
  "extensions": ["-extensions/github-copilot-dynamic/index.ts"]
}
EOF
  for agent in adversarial-reviewer council-sol planner researcher private_reviewer scout private_validator worker evidence maker checker judge prose-checker; do
    render_source_template darwin arm64 '' '' \
      "dot_pi/agent/agents/$agent.md.tmpl" "$pi_routing_private/${agent#private_}.md"
  done
  render_source_template darwin arm64 '' '' \
    dot_pi/agent/extensions/answer/index.ts.tmpl "$pi_routing_private/answer.ts"
  render_source_template darwin arm64 '' '' \
    dot_pi/agent/settings.json.tmpl "$pi_routing_private/settings.json"
  render_source_template darwin arm64 '' '' \
    dot_pi/agent/workflows/atta-task.ts.tmpl "$pi_routing_private/atta-task.ts"
  cp -R "$pi_routing_private" "$pi_routing_planner_private"
  printf '%s\n' '{"model":"synthetic-planner"}' >"$PUBLIC_SOURCE/.data-private/pi/agent/planner.json"
  for agent in adversarial-reviewer planner researcher private_reviewer scout private_validator worker; do
    render_source_template darwin arm64 '' '' \
      "dot_pi/agent/agents/$agent.md.tmpl" "$pi_routing_planner_private/${agent#private_}.md"
  done
  render_source_template darwin arm64 '' '' \
    dot_pi/agent/settings.json.tmpl "$pi_routing_planner_private/settings.json"
  rm -rf -- "$PUBLIC_SOURCE/.data-private"

  python3 - "$pi_routing_public" "$pi_routing_private" "$pi_routing_planner_private" <<'PY'
import json
import pathlib
import re
import sys

def check(root, gpt_provider, claude_provider, sol_model, expected_extensions, planner_model=None):
    root = pathlib.Path(root)
    planner_model = planner_model or sol_model
    expected_models = {
        "adversarial-reviewer.md": f"{claude_provider}/claude-opus-5.5",
        "council-sol.md": f"{gpt_provider}/{sol_model}",
        "planner.md": f"{gpt_provider}/{planner_model}",
        "researcher.md": f"{gpt_provider}/gpt-6.1-terra",
        "reviewer.md": f"{claude_provider}/claude-opus-5.5",
        "scout.md": f"{gpt_provider}/gpt-6-luna",
        "validator.md": f"{claude_provider}/claude-opus-5.5",
        "worker.md": f"{gpt_provider}/{sol_model}",
        "evidence.md": f"{gpt_provider}/{sol_model}",
        "maker.md": f"{gpt_provider}/{sol_model}",
        "checker.md": f"{gpt_provider}/{sol_model}",
        "judge.md": f"{claude_provider}/claude-opus-5.5",
        "prose-checker.md": f"{claude_provider}/claude-opus-5.5",
    }
    for filename, expected in expected_models.items():
        source = (root / filename).read_text()
        actual = re.search(r"^model:\s*(\S+)$", source, re.MULTILINE).group(1)
        assert actual == expected, (filename, actual, expected)

    task = (root / "atta-task.ts").read_text()
    assert 'spec("judge", "alternative-opus"' in task
    assert f'const lunaModel = "{gpt_provider}/gpt-6-luna"' in task

    answer = (root / "answer.ts").read_text()
    assert f'const PROVIDER_ID = "{gpt_provider}";' in answer

    settings = json.loads((root / "settings.json").read_text())
    assert settings["defaultProvider"] == gpt_provider
    assert settings["defaultModel"] == sol_model
    assert settings["compaction"]["modelOverrides"] == {
        "github-copilot/gpt-6.2-sol": {"reserveTokens": 65536},
    }
    assert settings["extensions"] == expected_extensions
    managed = "git:github.com/Attamusc/pi-workflows@8f7ba9c04a1aa3753c620a814c4eaf99043aea6b"
    assert settings["packages"].count(managed) == 1
    if root.name in ("pi-routing-private", "pi-routing-planner-private"):
        assert settings["packages"][-1] == "git:github.com/example/private-package@0123456789abcdef0123456789abcdef01234567"
        assert settings["packages"].index(managed) < len(settings["packages"]) - 1

check(
    sys.argv[1],
    "github-copilot",
    "github-copilot",
    "gpt-6.2-sol",
    [],
)
check(
    sys.argv[2],
    "openai-codex",
    "anthropic",
    "gpt-6.2-sol",
    ["-extensions/github-copilot-dynamic/index.ts"],
)
check(
    sys.argv[3],
    "openai-codex",
    "anthropic",
    "gpt-6.2-sol",
    ["-extensions/github-copilot-dynamic/index.ts"],
    planner_model="synthetic-planner",
)
PY

  cp "$mcp" "$public_mcp_backup"
  jq '.mcpServers = {
    "synthetic-public": {"command": "public-command"},
    "synthetic-local": {"command": "must-be-replaced"}
  }' "$public_mcp_backup" >"$mcp"
  mkdir -p "$(dirname "$private_mcp")"
  cat >"$private_mcp" <<'EOF'
{
  "mcpServers": {
    "synthetic-local": {
      "command": "synthetic-command",
      "args": ["--flag"],
      "env": {"SYNTHETIC_TOKEN": "placeholder"},
      "cwd": "/synthetic/work",
      "timeout": 9.5
    },
    "synthetic-disabled": {
      "command": "disabled-command",
      "enabled": false,
      "exposure": "direct"
    },
    "synthetic-remote": {
      "url": "https://example.invalid/mcp",
      "headers": {"Authorization": "Bearer placeholder"},
      "oauth": {
        "clientId": "synthetic-client",
        "clientSecret": "synthetic-secret",
        "scope": "synthetic-scope",
        "callbackUrl": "http://127.0.0.1:19876/mcp/oauth/callback"
      },
      "timeout": 12
    },
    "synthetic-remote-no-auth": {
      "url": "https://no-auth.example.invalid/mcp",
      "enabled": true
    },
    "synthetic-port": {
      "url": "https://port.example.invalid/mcp",
      "oauth": {"clientId": "synthetic-client", "callbackPort": 8765}
    }
  }
}
EOF
  render_source_template darwin arm64 '' '' "$opencode_template" "$opencode_private"
  cp "$public_mcp_backup" "$mcp"
  rm -rf -- "$PUBLIC_SOURCE/.data-private"
  jq empty "$opencode_private" || fail "private OpenCode configuration rendered invalid JSON"
  python3 - "$opencode_private" <<'PY'
import json
import pathlib
import sys

mcp=json.loads(pathlib.Path(sys.argv[1]).read_text())["mcp"]["servers"]
assert mcp == {
    "synthetic-public": {
        "type": "local",
        "command": ["public-command"],
        "disabled": False,
        "codemode": False,
    },
    "synthetic-local": {
        "type": "local",
        "command": ["synthetic-command", "--flag"],
        "environment": {"SYNTHETIC_TOKEN": "placeholder"},
        "cwd": "/synthetic/work",
        "disabled": False,
        "codemode": False,
        "timeout": {"catalog": 9500, "execution": 9500},
    },
    "synthetic-disabled": {
        "type": "local",
        "command": ["disabled-command"],
        "disabled": True,
        "codemode": False,
    },
    "synthetic-remote": {
        "type": "remote",
        "url": "https://example.invalid/mcp",
        "headers": {"Authorization": "Bearer placeholder"},
        "oauth": {
            "client_id": "synthetic-client",
            "client_secret": "synthetic-secret",
            "scope": "synthetic-scope",
            "redirect_uri": "http://127.0.0.1:19876/mcp/oauth/callback",
        },
        "disabled": False,
        "codemode": False,
        "timeout": {"catalog": 12000, "execution": 12000},
    },
    "synthetic-remote-no-auth": {
        "type": "remote",
        "url": "https://no-auth.example.invalid/mcp",
        "disabled": False,
        "codemode": False,
    },
    "synthetic-port": {
        "type": "remote",
        "url": "https://port.example.invalid/mcp",
        "oauth": {"client_id": "synthetic-client", "redirect_uri": "http://127.0.0.1:8765/callback"},
        "disabled": False,
        "codemode": False,
    },
}
print("ok: native OpenCode V2 configuration and file definitions")
PY

  render_source_template darwin arm64 '' '' "$hook" "$darwin_hook"
  render_source_template linux amd64 fedora 44 "$hook" "$fedora_hook"
  bash -n "$darwin_hook"
  bash -n "$fedora_hook"
  for platform in darwin fedora; do
    for stage in 10-install-mise-tools 20-setup-neovim 30-setup-pi; do
      rendered="$WORK/mise-env-$platform-$stage.sh"
      if [[ "$platform" == darwin ]]; then
        render_source_template darwin arm64 '' '' ".chezmoiscripts/run_onchange_after_$stage.sh.tmpl" "$rendered"
      else
        render_source_template linux amd64 fedora 44 ".chezmoiscripts/run_onchange_after_$stage.sh.tmpl" "$rendered"
      fi
      python3 - "$rendered" <<'PY'
import pathlib
import sys

lines = pathlib.Path(sys.argv[1]).read_text().splitlines()
for required in ('cd "$HOME"', 'unset MISE_GLOBAL_CONFIG_FILE',
                 'export MISE_CONFIG_DIR="$HOME/.config/mise"',
                 'export MISE_UPGRADE_AUTO_PRUNE=false'):
    indices = [i for i, line in enumerate(lines) if line.strip() == required]
    assert len(indices) == 1, (sys.argv[1], required)
    mise_uses = [i for i, line in enumerate(lines) if '"$mise_bin"' in line]
    assert not mise_uses or indices[0] < mise_uses[0], sys.argv[1]
assert not any('MISE_GLOBAL_CONFIG_FILE=' in line for line in lines), sys.argv[1]
PY
    done
  done
  grep -Fq '# Public Pi settings SHA-256:' "$PUBLIC_SOURCE/$hook" || \
    fail "Pi hook is not content-addressed to public settings"
  grep -Fq '# Private Pi settings SHA-256:' "$PUBLIC_SOURCE/$hook" || \
    fail "Pi hook is not content-addressed to private settings"
  local retired_hook
  for retired_hook in "$PUBLIC_SOURCE"/.chezmoiscripts/*herdr*; do
    [[ ! -e "$retired_hook" ]] || fail "Herdr installer still present: ${retired_hook##*/}"
  done
  grep -Fq 'mise_prefix=$("$brew" --prefix mise)' "$darwin_hook" || \
    fail "macOS mise ownership is not Homebrew-derived"
  grep -Fq 'gh auth status --hostname github.com' "$fedora_hook" || \
    fail "Pi hook does not require authenticated private-package access"
  grep -Fq 'GIT_CONFIG_GLOBAL="$local_git_config" gh auth setup-git' "$fedora_hook" || \
    fail "Pi hook does not configure GitHub credentials in the local Git seam"
  for rendered_hook in "$darwin_hook" "$fedora_hook"; do
    grep -Fq 'pi_bin="$HOME/.local/bin/pi"' "$rendered_hook" || \
      fail "Pi hook does not select standalone Pi"
    ! grep -Fq '"$mise_bin" which pi' "$rendered_hook" || \
      fail "Pi hook still asks mise to resolve Pi"
    grep -Fq 'export PATH="$HOME/.local/bin:$PATH"' "$rendered_hook" || \
      fail "Pi setup cannot find standalone Pi on PATH"
    grep -Fq '"$mise_bin" exec -- "$pi_bin" --version' "$rendered_hook" || \
      fail "Pi version check does not use the selected binary"
    grep -Fq 'GIT_TERMINAL_PROMPT=0 "$mise_bin" exec -- "$pi_bin" update --extension "$package"' "$rendered_hook" || \
      fail "Pi reconciliation does not use the selected binary noninteractively"
    ! grep -Fq 'update --extensions' "$rendered_hook" || \
      fail "Pi setup would update unpinned packages"
    ! grep -Eiq 'pi-herdr|pi-cmux|tmux|sendStatus|agent_(start|end)|session_(start|shutdown)' "$rendered_hook" || \
      fail "Pi setup duplicates fallback, lifecycle, or status ownership"
  done
  ! grep -Eq '"\$pi_bin" install([[:space:]]|$)' "$PUBLIC_SOURCE/$hook" || \
    fail "Pi hook uses install without a package source"
  if grep -Eq '\|\|[[:space:]]*(:|true|echo)|not found.*skipping|Warning:' "$PUBLIC_SOURCE/$hook"; then
    fail "Pi package reconciliation suppresses required failures"
  fi

  mkdir -p "$(dirname "$mise_stub")" "$(dirname "$fake_pi")" "$mise_home/.config/mise" "$mise_home/.pi/agent"
  : >"$mise_home/.config/mise/config.toml"
  cat >"$mise_home/.pi/agent/settings.json" <<'EOF'
{"packages":["git:github.com/example/moving","git:github.com/example/empty@","git:github.com/example/pinned@0123456789abcdef0123456789abcdef01234567","git:github.com/example/second@abcdef0123456789abcdef0123456789abcdef01"]}
EOF
  cat >"$mise_stub" <<'EOF'
#!/bin/sh
[ -z "${MISE_GLOBAL_CONFIG_FILE:-}" ] || exit 91
[ "${MISE_CONFIG_DIR:-}" = "$HOME/.config/mise" ] || exit 97
[ "${MISE_UPGRADE_AUTO_PRUNE:-}" = false ] || exit 98
[ "$PWD" = "$HOME" ] || exit 95
printf '%s\n' "$*" >>"$MISE_STUB_LOG"
if [ "${1:-}" = exec ]; then
  [ "$PWD" = "$HOME" ] || exit 95
  [ "$(command -v pi)" = "$HOME/.local/bin/pi" ] || exit 99
  if [ "${3:-}" = "$HOME/.local/bin/pi" ] && [ "${4:-}" = update ]; then
    [ -z "$(cat)" ] || exit 96
  fi
  exit 0
fi
exit 92
EOF
  cat >"$gh_stub" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$GH_STUB_LOG"
if [ "$*" = "auth status --hostname github.com" ]; then
  exit 0
fi
if [ "$*" = "auth setup-git" ] && [ "${GIT_CONFIG_GLOBAL:-}" = "$HOME/.gitconfig.local" ]; then
  exit 0
fi
exit 94
EOF
  cat >"$fake_pi" <<'EOF'
#!/bin/sh
exit 93
EOF
  chmod +x "$mise_stub" "$gh_stub" "$fake_pi"
  HOME="$mise_home" \
    MISE_GLOBAL_CONFIG_FILE=/synthetic/ignored \
    MISE_STUB_LOG="$mise_stub_log" \
    GH_STUB_LOG="$gh_stub_log" \
    PATH="$mise_home/.local/bin:/usr/bin:/bin" \
    bash "$fedora_hook" >/dev/null
  cat >"$mise_stub_expected" <<EOF
exec -- $fake_pi --version
exec -- $fake_pi update --extension git:github.com/example/pinned@0123456789abcdef0123456789abcdef01234567
exec -- $fake_pi update --extension git:github.com/example/second@abcdef0123456789abcdef0123456789abcdef01
EOF
  diff -u "$mise_stub_expected" "$mise_stub_log" >/dev/null || \
    fail "Fedora Pi mise execution arguments are incorrect"
  cat >"$gh_stub_expected" <<'EOF'
auth status --hostname github.com
auth setup-git
EOF
  diff -u "$gh_stub_expected" "$gh_stub_log" >/dev/null || \
    fail "Pi hook GitHub credential setup arguments are incorrect"
  [[ -f "$mise_home/.gitconfig.local" ]] || fail "Pi hook did not create the machine-local Git seam"
  [[ $(python3 -c 'import os,stat,sys; print(f"{stat.S_IMODE(os.stat(sys.argv[1]).st_mode):o}")' \
      "$mise_home/.gitconfig.local") == 600 ]] || fail "Pi hook local Git seam is not mode 0600"

  cp "$settings" "$settings_backup"
  jq '.portabilityDigestProbe = true' "$settings" >"$settings_changed"
  cp "$settings_changed" "$settings"
  render_source_template linux amd64 fedora 44 "$hook" "$changed_hook"
  cp "$settings_backup" "$settings"
  cmp -s "$fedora_hook" "$changed_hook" && fail "Pi settings changes do not rerun package reconciliation"

  printf 'ok: portable public Pi and agent configuration\n'
}

check_machine_local_rendering() {
  local private="$PUBLIC_SOURCE/.data-private"
  local target="$WORK/home/.pi/agent/settings.json"
  local settings_template=dot_pi/agent/settings.json.tmpl
  local rendered="$WORK/machine-local"

  local package_pin local_package=./local-packages/pi-workflows-test
  package_pin=$(jq -er '.packages[] | strings | select(startswith("git:github.com/Attamusc/pi-workflows@"))' \
    "$PUBLIC_SOURCE/.data/pi/agent/settings.json")

  mkdir -p "$rendered" "$(dirname "$target")" "$private/pi/agent" "$private/copilot"
  printf '%s\n' '{"lastChangelogVersion":"9.2.1","theme":"destination-only"}' >"$target"
  local goals_pin
  goals_pin=$(jq -er '.packages[] | strings | select(startswith("git:github.com/Attamusc/pi-goals@"))' \
    "$PUBLIC_SOURCE/.data/pi/agent/settings.json")
  jq -n --arg old "$package_pin" --arg new "$local_package" --arg goals "$goals_pin" \
    '{lastChangelogVersion:"0.0.1",extensions:["-extensions/example.ts"],
      packageSourceOverrides:{($old):$new,($goals):"~/dev/pi-goals"}}' >"$private/pi/agent/settings.json"
  printf '%s\n' '{"autoUpdatesChannel":"stable"}' >"$private/copilot/settings.json"
  printf '%s\n' '{"mcpServers":{"pi-only":{"url":"https://pi-only.example.invalid/mcp"}}}' >"$private/pi/agent/mcp-pi-only.json"
  printf '%s\n' '{"mcpServers":{"shared":{"url":"https://shared.example.invalid/mcp"}}}' >"$private/pi/agent/mcp.json"

  render_source_template darwin arm64 '' '' "$settings_template" "$rendered/settings.json"
  render_source_template darwin arm64 '' '' dot_copilot/private_settings.json.tmpl "$rendered/copilot.json"
  render_source_template darwin arm64 '' '' dot_pi/agent/private_mcp.json.tmpl "$rendered/mcp.json"
  render_source_template darwin arm64 '' '' dot_config/opencode/private_opencode.jsonc.tmpl "$rendered/opencode.json"
  jq -e '.lastChangelogVersion == "9.2.1" and .theme == "system"' "$rendered/settings.json" >/dev/null
  jq -e --arg old "$package_pin" --arg new "$local_package" --slurpfile public "$PUBLIC_SOURCE/.data/pi/agent/settings.json" \
    --arg goals "$goals_pin" \
    '(has("packageSourceOverrides") | not) and .extensions == ["-extensions/example.ts"] and
     .packages == ($public[0].packages | map(if . == $old then $new elif . == $goals then "~/dev/pi-goals" else . end))' \
    "$rendered/settings.json" >/dev/null || fail 'local Pi package must replace the exact public source in place'
  jq -e '.autoUpdatesChannel == "stable" and .model == "gpt-6.2-sol"' "$rendered/copilot.json" >/dev/null
  jq -e '.mcpServers | keys == ["pi-only", "shared"]' "$rendered/mcp.json" >/dev/null
  jq -e '.mcp.servers | keys == ["shared"]' "$rendered/opencode.json" >/dev/null

  rm -f -- "$target"
  render_source_template darwin arm64 '' '' "$settings_template" "$rendered/settings.json"
  jq -e 'has("lastChangelogVersion") | not' "$rendered/settings.json" >/dev/null
  printf '%s\n' '{"packageSourceOverrides":{"stale-pin":"./wrong-package"}}' >"$private/pi/agent/settings.json"
  if render_source_template darwin arm64 '' '' "$settings_template" "$rendered/settings.json" 2>"$rendered/error"; then
    fail 'stale Pi package replacement unexpectedly rendered'
  fi
  grep -Fq 'packageSourceOverrides: no exact package source matched' "$rendered/error" || \
    fail 'stale Pi package replacement did not report the unmatched source'
  rm -rf -- "$private"
  render_source_template darwin arm64 '' '' "$settings_template" "$rendered/settings.json"
  jq -e --arg old "$package_pin" '.packages | index($old) != null' "$rendered/settings.json" >/dev/null
  printf 'ok: machine-local Pi and Copilot rendering\n'
}

check_agent_contract
check_machine_local_rendering
