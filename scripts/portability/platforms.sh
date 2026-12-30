shell_for_file() {
  local file=$1
  local relative_path=$2
  local first_line

  first_line=''
  if IFS= read -r first_line <"$file"; then
    :
  fi
  case "$first_line" in
    *'/bin/bash'*|*'/usr/bin/env bash'*)
      printf 'bash\n'
      ;;
    *'/bin/zsh'*|*'/usr/bin/env zsh'*)
      printf 'zsh\n'
      ;;
    *'/bin/sh'*|*'/usr/bin/env sh'*)
      printf 'sh\n'
      ;;
    *)
      case "$relative_path" in
        *.zsh|.zshrc|*/.zshrc)
          printf 'zsh\n'
          ;;
        *.sh)
          printf 'sh\n'
          ;;
      esac
      ;;
  esac
}

check_shell_files() {
  local directory=$1
  local label=$2
  local count=0
  local file relative_path shell syntax_error

  while IFS= read -r -d '' file; do
    relative_path=${file#"$directory/"}
    shell=$(shell_for_file "$file" "$relative_path")
    [[ -n "$shell" ]] || continue

    if [[ "$shell" == sh ]] && grep -Eq \
        '(^|[;[:space:]])\[\[|^[[:space:]]*function[[:space:]]|^[[:space:]]*local[[:space:]]|(^|[;[:space:]])read[[:space:]]+-p|<[[:space:]]*\(' \
        "$file"; then
      printf 'error: Bash-only syntax under sh shebang in %s (%s render)\n' \
        "$relative_path" "$label" >&2
      return 1
    fi

    if ! syntax_error=$("$shell" -n "$file" 2>&1); then
      printf 'error: invalid %s syntax in %s (%s render):\n%s\n' \
        "$shell" "$relative_path" "$label" "$syntax_error" >&2
      return 1
    fi
    count=$((count + 1))
  done < <(find "$directory" -type f -print0)

  printf 'ok: %s rendered shell syntax (%d files)\n' "$label" "$count"
}

synthetic_git_config() {
  local home=$1
  shift

  HOME="$home" \
  XDG_CONFIG_HOME="$home/.config" \
  GIT_CONFIG_GLOBAL="$home/.gitconfig" \
  GIT_CONFIG_NOSYSTEM=1 \
    git config --global --includes "$@"
}

check_git_config() {
  local rendered=$1
  local platform=$2
  local public_config="$rendered/.gitconfig"
  local git_home="$WORK/git-home-$platform"
  local local_config="$git_home/.gitconfig.local"
  local value status

  [[ -f "$public_config" ]] || fail "missing rendered Git configuration: $public_config"

  mkdir -p "$git_home/.config"
  cp -- "$public_config" "$git_home/.gitconfig"

  synthetic_git_config "$git_home" --list >/dev/null || \
    fail "$platform Git configuration fails when ~/.gitconfig.local is absent"

  value=$(synthetic_git_config "$git_home" --get include.path) || \
    fail "$platform Git configuration does not include ~/.gitconfig.local"
  [[ "$value" == '~/.gitconfig.local' ]] || \
    fail "$platform Git include target is unexpected: $value"

  for key in user.signingkey gpg.program gpg.ssh.program; do
    if value=$(synthetic_git_config "$git_home" --get "$key"); then
      fail "$platform public Git configuration sets $key"
    else
      status=$?
      [[ $status -eq 1 ]] || fail "$platform Git query failed for $key"
    fi
  done

  if value=$(synthetic_git_config "$git_home" --get-regexp '^credential\.'); then
    fail "$platform public Git configuration contains credential settings: $value"
  else
    status=$?
    [[ $status -eq 1 ]] || fail "$platform Git credential query failed"
  fi

  value=$(synthetic_git_config "$git_home" --get user.name) || \
    fail "$platform public Git configuration lost user.name"
  [[ -n "$value" ]] || fail "$platform public Git user.name is empty"
  value=$(synthetic_git_config "$git_home" --get user.email) || \
    fail "$platform public Git configuration lost user.email"
  [[ -n "$value" ]] || fail "$platform public Git user.email is empty"
  [[ $(synthetic_git_config "$git_home" --get core.editor) == nvim ]] || \
    fail "$platform public Git configuration lost the shared editor"
  [[ $(synthetic_git_config "$git_home" --get core.pager) == delta ]] || \
    fail "$platform public Git configuration lost the shared pager"
  synthetic_git_config "$git_home" --get alias.main-branch >/dev/null || \
    fail "$platform public Git configuration lost shared aliases"
  [[ $(synthetic_git_config "$git_home" --get gpg.format) == ssh ]] || \
    fail "$platform public Git configuration lost the SSH signing baseline"

  if value=$(synthetic_git_config "$git_home" --type=bool --get commit.gpgsign); then
    [[ "$value" == false ]] || \
      fail "$platform public Git configuration enables signed commits"
  else
    status=$?
    [[ $status -eq 1 ]] || fail "$platform Git commit.gpgsign query failed"
  fi

  cat >"$local_config" <<'EOF'
[credential]
  helper = synthetic-local-helper
[user]
  signingkey = synthetic-local-signing-key
[commit]
  gpgsign = true
[gpg "ssh"]
  program = /synthetic/local/ssh-signer
[portability]
  localIncludeLoaded = true
EOF

  [[ $(synthetic_git_config "$git_home" --get portability.localIncludeLoaded) == true ]] || \
    fail "$platform Git configuration did not load ~/.gitconfig.local"
  [[ $(synthetic_git_config "$git_home" --get credential.helper) == synthetic-local-helper ]] || \
    fail "$platform local Git configuration did not supply credential settings"
  [[ $(synthetic_git_config "$git_home" --get user.signingkey) == synthetic-local-signing-key ]] || \
    fail "$platform local Git configuration did not supply a signing key"
  [[ $(synthetic_git_config "$git_home" --get gpg.ssh.program) == /synthetic/local/ssh-signer ]] || \
    fail "$platform local Git configuration did not supply a signing program"
  [[ $(synthetic_git_config "$git_home" --type=bool --get commit.gpgsign) == true ]] || \
    fail "$platform local Git configuration did not enable signed commits"

  printf 'ok: %s Git machine-local include behavior\n' "$platform"
}

check_darwin_shell_startup() {
  local home="$WORK/darwin-shell-home"
  local zsh_bin

  zsh_bin=$(command -v zsh)
  mkdir -p "$home/.config/zsh/config"
  cp "$WORK/rendered-darwin/.zshrc" "$home/.zshrc"
  printf '# isolated shell fixture\n' >"$home/.config/zsh/base.zsh"
  printf '# isolated shell fixture\n' >"$home/.config/zsh/config/tool.zsh"

  env -i \
    HOME="$home" \
    ZDOTDIR="$home" \
    PATH=/usr/bin:/bin \
    SSH_AUTH_SOCK="$home/launchd-agent.socket" \
    "$zsh_bin" -dfc '
      source "$ZDOTDIR/.zshrc"
      [[ $SSH_AUTH_SOCK == "$HOME/launchd-agent.socket" ]]
    ' || fail "macOS shell startup failed or replaced the inherited SSH agent socket"

  printf 'export SSH_AUTH_SOCK="$HOME/localrc-agent.socket"\n' >"$home/.localrc"
  env -i \
    HOME="$home" \
    ZDOTDIR="$home" \
    PATH=/usr/bin:/bin \
    SSH_AUTH_SOCK="$home/launchd-agent.socket" \
    "$zsh_bin" -dfc '
      source "$ZDOTDIR/.zshrc"
      [[ $SSH_AUTH_SOCK == "$HOME/localrc-agent.socket" ]]
    ' || fail "macOS shell startup failed or replaced the localrc SSH agent socket"

  mkdir -p "$home/bin"
  cat >"$home/bin/starship" <<'EOF'
#!/bin/sh
printf 'export FIXTURE_STARSHIP=path\n'
EOF
  chmod +x "$home/bin/starship"
  cat >>"$home/.localrc" <<'EOF'
alias starship=fixture_starship
fixture_starship() { print -r -- 'export FIXTURE_STARSHIP=alias'; }
EOF
  env -i HOME="$home" ZDOTDIR="$home" PATH="$home/bin:/usr/bin:/bin" \
    "$zsh_bin" -dfc 'source "$ZDOTDIR/.zshrc"; [[ $FIXTURE_STARSHIP == alias ]]' || \
    fail "macOS shell startup ignored the Starship alias from .localrc"

  local rex_dir="$home/Rex Beta.app/Contents/MacOS"
  mkdir -p "$rex_dir"
  touch "$rex_dir/rex" "$home/bin/rex"
  chmod +x "$rex_dir/rex" "$home/bin/rex"
  printf 'export PATH="$HOME/bin:/usr/bin:/bin"\n' >"$home/.config/zsh/base.zsh"
  env -i HOME="$home" ZDOTDIR="$home" REX_BIN_DIR="$rex_dir" PATH="$rex_dir:/usr/bin:/bin" \
    "$zsh_bin" -dfc '
      source "$ZDOTDIR/.zshrc"
      [[ $(command -v rex) == "$REX_BIN_DIR/rex" ]]
    ' || fail "macOS shell startup lost the Rex server CLI after rebuilding PATH"

  printf 'ok: fresh macOS zsh preserves Rex CLI priority, SSH agent sockets and the localrc Starship alias\n'
}

check_fedora_shell_startup() {
  local home="$WORK/rendered-linux"
  local zsh_bin

  zsh_bin=$(command -v zsh)
  mkdir -p \
    "$home/.cargo/bin" \
    "$home/.local/bin" \
    "$home/.local/share/mise/shims" \
    "$home/.local/share/bob/nvim-bin"
  cat >"$home/.local/bin/mise" <<'EOF'
#!/bin/sh
if [ "${1:-}" = activate ]; then
  printf '%s\n' 'export PATH="$HOME/.local/share/mise/shims:$PATH"'
fi
EOF
  cat >"$home/.local/share/mise/shims/nvim" <<'EOF'
#!/bin/sh
exit 0
EOF
  cat >"$home/.local/share/bob/nvim-bin/nvim" <<'EOF'
#!/bin/sh
exit 0
EOF
  cat >"$home/.cargo/env" <<'EOF'
export PATH="$HOME/.cargo/bin:$PATH"
EOF
  chmod +x \
    "$home/.local/bin/mise" \
    "$home/.local/share/mise/shims/nvim" \
    "$home/.local/share/bob/nvim-bin/nvim"

  local optional_probe_output
  optional_probe_output=$(env -i \
    HOME="$home" \
    PATH=/usr/bin:/bin \
    "$zsh_bin" -dfc '
      which() {
        print -u2 -- "/usr/bin/which: no op in ($PATH)"
        return 1
      }
      source "$HOME/.config/zsh/config/op.zsh"
    ' 2>&1)
  [[ -z "$optional_probe_output" ]] || \
    fail "missing optional shell tools write startup errors: $optional_probe_output"

  printf '%s\n' 'export PORTABILITY_LOCALRC=loaded' >"$home/.localrc"
  env -i \
    HOME="$home" \
    ZDOTDIR="$home" \
    XDG_RUNTIME_DIR="$home/xdg-runtime" \
    PATH=/usr/bin:/bin \
    "$zsh_bin" -dfc '
      alias which="alias | /usr/bin/which --tty-only --read-alias --show-tilde --show-dot"
      source "$ZDOTDIR/.zshrc"
      [[ $PORTABILITY_LOCALRC == loaded ]]
      [[ $SSH_AUTH_SOCK == "$HOME/xdg-runtime/ssh-agent.socket" ]]
      [[ ${aliases[copy]} == wl-copy ]]
      [[ ${aliases[o]} == xdg-open ]]
      [[ ${aliases[v]} == nvim ]]
      (( $+functions[sg] ))
      [[ -z ${aliases[which]+x} ]] || exit 1
      [[ $(eval "which sg") == "sg () {"* ]] || exit 1
      [[ $path[1] == "$HOME/.local/share/bob/nvim-bin" ]]
      [[ $(command -v nvim) == "$HOME/.local/share/bob/nvim-bin/nvim" ]]
      [[ -z ${CMUX_HOME+x} ]]
      [[ $PATH != *::* ]]
    '
  rm -f "$home/.localrc"
  printf 'ok: fresh Fedora zsh startup\n'
}

render_platform() {
  local platform=$1
  local architecture=$2
  local os_release=$3
  local profile=${4:-work}
  local target=$platform
  if [[ "$profile" == personal ]]; then target="$platform-personal"; fi
  local rendered="$WORK/rendered-$target"
  local archive="$WORK/$target.tar"
  local config="$WORK/config/chezmoi.toml"
  local state="$WORK/state-$target.boltdb"
  local override source_only private_file

  # Inject ignored artifacts so the archive exercises chezmoi's own filters.
  mkdir -p "$PUBLIC_SOURCE/dot_local/bin/__pycache__"
  : >"$PUBLIC_SOURCE/dot_local/bin/__pycache__/portability.pyc"

  override=$(jq -cn \
    --arg os "$platform" \
    --arg arch "$architecture" \
    --arg home "$WORK/home" \
    --arg os_release "$os_release" \
    '{chezmoi: {os: $os, arch: $arch, username: "portability", hostname: "portability", homeDir: $home}}
     | if $os_release == "" then . else .chezmoi.osRelease = {id: $os_release, versionID: "44"} end')

  HOME="$WORK/home" \
  XDG_CACHE_HOME="$WORK/cache" \
  XDG_CONFIG_HOME="$WORK/config" \
  XDG_DATA_HOME="$WORK/data" \
    chezmoi \
      --source "$PUBLIC_SOURCE" \
      --destination "$WORK/home" \
      --cache "$WORK/cache/chezmoi" \
      --config "$config" \
      --persistent-state "$state" \
      --no-tty \
      --refresh-externals=never \
      --override-data "$override" \
      archive --format tar --output "$archive"

  mkdir -p "$rendered"
  tar -xf "$archive" -C "$rendered"
  [[ ! -e "$rendered/.local/bin/__pycache__" ]] || fail "$platform render includes Python caches"
  python3 - "$rendered/.config/bob/config.toml" "$WORK/home" <<'PY'
import pathlib
import sys
import tomllib

config = tomllib.loads(pathlib.Path(sys.argv[1]).read_text())
expected = str(pathlib.Path(sys.argv[2]) / ".local/share/bob/nvim-bin")
assert config == {"add_neovim_binary_to_path": False, "installation_location": expected}, config
PY
  for source_only in README.md docs packages research scripts tests; do
    [[ ! -e "$rendered/$source_only" ]] || fail "source-only path leaked into $platform home: $source_only"
  done
  for skill in verify-this create-verification-skill maintain-verification-skill blast-radius control-cli; do
    for required in SKILL.md UPSTREAM.md UPSTREAM-SKILL.md; do
      [[ -f "$rendered/.agents/skills/$skill/$required" ]] || \
        fail "$platform render is missing Phase 1 verification skill provenance: $skill/$required"
    done
    grep -Fq 'Commit: `889ec4b68fa5aab0e867dad71ec3fdf386ae48f3`' \
      "$rendered/.agents/skills/$skill/UPSTREAM.md" || \
      fail "$platform Phase 1 verification skill lost its pinned commit: $skill"
    grep -Fq 'License: MIT' "$rendered/.agents/skills/$skill/UPSTREAM.md" || \
      fail "$platform Phase 1 verification skill lost its license: $skill"
    grep -Fq '## Local deviations' "$rendered/.agents/skills/$skill/UPSTREAM.md" || \
      fail "$platform Phase 1 verification skill lost its deviations: $skill"
  done
  for required in LICENSE SKILL.md UPSTREAM.md UPSTREAM-SKILL.md references/review-document.md scripts/review-document.mjs scripts/glimpse-adapter.mjs; do
    [[ -f "$rendered/.agents/skills/pr-review-canvas/$required" ]] || \
      fail "$platform render is missing PR review canvas file: $required"
  done
  grep -Fq 'Commit: `889ec4b68fa5aab0e867dad71ec3fdf386ae48f3`' \
    "$rendered/.agents/skills/pr-review-canvas/UPSTREAM.md" || \
    fail "$platform PR review canvas lost its pinned provenance"
  grep -Fq 'License: MIT' "$rendered/.agents/skills/pr-review-canvas/UPSTREAM.md" || \
    fail "$platform PR review canvas lost its MIT license"
  [[ $(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' \
    "$rendered/.agents/skills/pr-review-canvas/UPSTREAM-SKILL.md") == 88a07a2459197acba3c5e06b7d695e35ad618a998442b72d05cdba4efc117ac6 ]] || \
    fail "$platform PR review canvas upstream skill is not byte-identical"
  [[ $(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' \
    "$rendered/.agents/skills/pr-review-canvas/LICENSE") == 702f5f331b56aff0e33d8c7826df5202559f894145eb70355c6477b55b5bb8a0 ]] || \
    fail "$platform PR review canvas MIT notice changed"
  ! grep -Fq -- '--slurp' "$rendered/.agents/skills/pr-review-canvas/SKILL.md" || \
    fail "$platform PR review canvas collection forwards unbounded slurped pages"
  [[ $(grep -c -- 'jq -cn --argjson max' "$rendered/.agents/skills/pr-review-canvas/SKILL.md") == 5 ]] || \
    fail "$platform PR review canvas collection is missing bounded streaming reducers"
  [[ $(grep -Fc -- '--repo "$REPO"' "$rendered/.agents/skills/pr-review-canvas/SKILL.md") == 2 ]] || \
    fail "$platform PR review canvas gh commands are not explicitly repository-bound"
  for feedback_contract in '/issues/$NUMBER/comments' '/pulls/$NUMBER/reviews' 'reviewThreads(first:100' 'comments(first:100){totalCount' 'commentPageInfo:pageInfo' '.comments.commentPageInfo.hasNextPage' 'nestedOmitted' 'gh pr checks "$NUMBER" --repo "$REPO" --json name,state,link,bucket --jq '\''.[]'\''' 'reduce inputs as' '.body // "")[0:8000]' 'originalLine' 'normalizeFeedbackSources' 'PRRC_…' 'CHANGES_REQUESTED' 'one shared 200-item cap'; do
    grep -Fq "$feedback_contract" "$rendered/.agents/skills/pr-review-canvas/SKILL.md" || \
      fail "$platform PR review canvas is missing feedback contract: $feedback_contract"
  done
  ! grep -Fq 'repos/$REPO/pulls/$NUMBER/comments' "$rendered/.agents/skills/pr-review-canvas/SKILL.md" || \
    fail "$platform PR review canvas still treats REST inline comments as authoritative"
  ! grep -Fq 'sha256''sum' "$PUBLIC_SOURCE/scripts/check-portability.sh" "$PUBLIC_SOURCE"/scripts/portability/*.sh || \
    fail "portability checks require a non-portable digest utility"
  grep -Fq 'normalizeIterationReport' "$rendered/.agents/skills/pr-review-canvas/scripts/review-document.mjs" || \
    fail "$platform PR review canvas is missing iterate-pr normalization"
  for advisor_rule in 'user-invoked only' 'read-only' 'current session' 'roughly four consultations' 'Never forward transcript bodies' 'automatic triggers' 'persistent log' 'Durable writes require a separate explicit user request'; do
    grep -Fq "$advisor_rule" "$rendered/.pi/agent/AGENTS.md" || \
      fail "$platform rendered AGENTS.md is missing Advisor constraint: $advisor_rule"
  done
  ! grep -RqE 'http\.server|127\.0\.0\.1|8432|playwright|agent/sessions|tmux|wf\.report' \
    "$rendered/.agents/skills/pr-review-canvas/SKILL.md" \
    "$rendered/.agents/skills/pr-review-canvas/scripts" || \
    fail "$platform PR review canvas contains a forbidden server, browser, transcript, or lifecycle integration"
  [[ -f "$rendered/.pi/agent/skills/session-reader/SKILL.md" ]] || \
    fail "$platform render is missing canonical session reader"
  [[ -f "$rendered/.pi/agent/skills/session-pickup/SKILL.md" ]] || \
    fail "$platform render is missing session pickup skill"
  [[ -f "$rendered/.pi/agent/skills/session-pickup/scripts/pickup.py" ]] || \
    fail "$platform render is missing session pickup renderer"
  ! grep -RqE 'agent/sessions|find .*session|glob' "$rendered/.pi/agent/skills/session-pickup/scripts" || \
    fail "$platform session pickup renderer contains session discovery logic"
  [[ -f "$rendered/.agents/skills/why/SKILL.md" ]] || \
    fail "$platform render is missing repository rationale skill: why/SKILL.md"
  [[ -f "$rendered/.agents/skills/why/UPSTREAM.md" ]] || \
    fail "$platform render is missing why provenance"
  [[ -f "$rendered/.agents/skills/why/scripts/analyze-why.mjs" ]] || \
    fail "$platform render is missing why repository analyzer"
  [[ -f "$rendered/.agents/skills/why/scripts/validate-why.mjs" ]] || \
    fail "$platform render is missing why report validator"
  [[ -f "$rendered/.agents/skills/why/scripts/why-core.mjs" ]] || \
    fail "$platform render is missing why shared runtime"
  grep -Fq 'Commit: `889ec4b68fa5aab0e867dad71ec3fdf386ae48f3`' \
    "$rendered/.agents/skills/why/UPSTREAM.md" || \
    fail "$platform why skill lost its pinned provenance"
  if [[ "$profile" == work ]]; then
    jq -e '(.mcpServers | keys) == ["datadog", "kusto", "workiq"]' \
      "$rendered/.copilot/mcp-config.json" >/dev/null || fail "$target lost shared work MCP servers"
  else
    [[ ! -e "$rendered/.copilot/mcp-config.json" && ! -L "$rendered/.copilot/mcp-config.json" ]] || \
      fail "$target renders shared work MCP servers"
  fi
  local legacy_path
  [[ -f "$rendered/.pi/agent/extensions/session-title/index.ts" ]] || fail "$target lost Pi session titles"
  for legacy_path in .local/bin/install-herdr-jj-workbench .config/herdr-app/jj-workbench-release.json \
      .pi/agent/extensions/tuner/index.ts \
      .pi/agent/extensions/herdr-session-title/index.ts .pi/agent/test/herdr-session-title.test.mjs \
      .local/bin/herdr-codespace .local/bin/pi-restart-all .pi/agent/extensions/reload-all/index.ts \
      .pi/agent/extensions/reload-all/agents.ts .pi/agent/test/reload-all.test.mjs; do
    [[ ! -e "$rendered/$legacy_path" && ! -L "$rendered/$legacy_path" ]] || fail "$target still deploys $legacy_path"
    grep -Fxq "$legacy_path" "$PUBLIC_SOURCE/.chezmoiremove" || fail "missing retirement path: $legacy_path"
  done
  [[ -x "$rendered/.local/bin/rex-pi-inventory" ]] || fail "$target lost read-only Rex inventory"
  local palette
  for palette in hyrule-dawn hyrule-twilight; do
    cmp -s "$PUBLIC_SOURCE/dot_config/ghostty/themes/$palette" "$rendered/.config/ghostty/themes/$palette" || \
      fail "$target did not preserve the $palette terminal palette"
  done
  for legacy_path in .config/herdr .config/herdr-app .local/bin/herdr-project \
      .local/bin/install-herdr-spin-picker; do
    [[ ! -e "$rendered/$legacy_path" && ! -L "$rendered/$legacy_path" ]] || fail "$target still deploys $legacy_path"
  done
  [[ -f "$rendered/.config/rex/init.lua" ]] || fail "$target is missing Rex configuration"
  ! grep -Fiq 'herdr' "$rendered/.config/mise/config.toml" || fail "$target still provisions Herdr via mise"
  local bootstrap_hook
  for bootstrap_hook in "$PUBLIC_SOURCE"/.chezmoiscripts/*.sh.tmpl; do
    render_source_template "$platform" "$architecture" "$os_release" 44 "${bootstrap_hook#"$PUBLIC_SOURCE/"}" "$WORK/bootstrap-hook.sh"
    ! grep -Fiq 'herdr' "$WORK/bootstrap-hook.sh" || fail "$target still references Herdr in ${bootstrap_hook##*/}"
  done
  if [[ "$platform" == darwin && "$profile" == work ]]; then
    for skill in dd-apm dd-audit dd-docs dd-pup; do
      [[ -f "$rendered/.agents/skills/$skill/SKILL.md" ]] || \
        fail "macOS render is missing Datadog skill: $skill"
    done
    if find "$rendered/.agents/skills/dd-apm" "$rendered/.agents/skills/dd-audit" \
        -mindepth 2 -name SKILL.md -print -quit | grep -q .; then
      fail "nested Datadog workflows are exposed as independently discoverable skills"
    fi
    [[ $(find "$rendered/.agents/skills/dd-apm" "$rendered/.agents/skills/dd-audit" \
        -name WORKFLOW.md | wc -l | tr -d '[:space:]') == 16 ]] || \
      fail "macOS render is missing pinned Datadog reference workflows"
    for skill in dd-apm dd-audit dd-docs dd-pup; do
      grep -Fq '69cca0e752d3a703d0b16ce7eaeaa787f2f90fd4' \
        "$rendered/.agents/skills/$skill/UPSTREAM.md" || \
        fail "Datadog skill lost its pinned provenance: $skill"
    done
    [[ -f "$rendered/.config/pup/config.yaml" ]] || \
      fail "macOS render is missing Pup configuration"
    grep -Fxq 'read_only: false' "$rendered/.config/pup/config.yaml" || \
      fail "macOS Pup configuration blocks requested incident notebook writes"
    [[ $(python3 -c 'import os,stat,sys; print(f"{stat.S_IMODE(os.stat(sys.argv[1]).st_mode):o}")' \
        "$rendered/.config/pup") == 700 ]] || \
      fail "macOS Pup configuration directory is not mode 0700"
    [[ $(python3 -c 'import os,stat,sys; print(f"{stat.S_IMODE(os.stat(sys.argv[1]).st_mode):o}")' \
        "$rendered/.config/pup/config.yaml") == 600 ]] || \
      fail "macOS Pup configuration is not mode 0600"
  else
    for datadog_path in \
      "$rendered/.agents/skills/dd-apm" \
      "$rendered/.agents/skills/dd-audit" \
      "$rendered/.agents/skills/dd-docs" \
      "$rendered/.agents/skills/dd-pup" \
      "$rendered/.config/pup"; do
      [[ ! -e "$datadog_path" && ! -L "$datadog_path" ]] || \
        fail "Datadog configuration leaked into $platform render: $datadog_path"
    done
  fi
  for private_file in "$rendered/.pi/agent/mcp.json" "$rendered/.config/opencode/opencode.jsonc" \
      "$rendered/.pi/agent/agents/reviewer.md" "$rendered/.pi/agent/agents/validator.md"; do
    [[ $(python3 -c 'import os,stat,sys; print(f"{stat.S_IMODE(os.stat(sys.argv[1]).st_mode):o}")' \
        "$private_file") == 600 ]] || \
      fail "$platform rendered private file is not mode 0600: $private_file"
  done
  printf 'ok: %s public configuration renders\n' "$target"
  check_json_files "$rendered" "$target rendered"
  check_shell_files "$rendered" "$target"
  check_git_config "$rendered" "$target"
}

render_platform darwin arm64 ''
render_platform linux amd64 fedora
mkdir -p "$PUBLIC_SOURCE/.data-private"
printf '%s\n' personal >"$PUBLIC_SOURCE/.data-private/workstation-profile"
render_platform darwin arm64 '' personal
render_platform linux amd64 fedora personal
rm -- "$PUBLIC_SOURCE/.data-private/workstation-profile"
check_darwin_shell_startup
check_fedora_shell_startup
