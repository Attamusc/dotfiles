#!/usr/bin/env bash

set -euo pipefail

ROOT=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
BASELINE="$ROOT/tests/portability/known-user-paths.txt"
MERGE_JSON_FIXTURES="$ROOT/tests/portability/fixtures/merge-json"

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

for command in awk bash cat chezmoi comm cp diff find git grep jq mktemp python3 sh sort tar zsh; do
  command -v "$command" >/dev/null 2>&1 || fail "required command not found: $command"
done

[[ -f "$BASELINE" ]] || fail "missing user-path baseline: $BASELINE"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/check-portability.XXXXXX")
WORK=$(cd -P -- "$WORK" && pwd -P)
cleanup() {
  rm -rf -- "$WORK"
}
trap cleanup EXIT HUP INT TERM

PUBLIC_SOURCE="$WORK/source"
mkdir -p "$PUBLIC_SOURCE"

# Build an isolated source tree so ignored machine-local overlays cannot affect
# rendering. Runtime/cache directories are omitted for speed.
while IFS= read -r -d '' source_path; do
  relative_path=${source_path#"$ROOT/"}
  destination_path="$PUBLIC_SOURCE/$relative_path"
  mkdir -p "$(dirname -- "$destination_path")"
  cp -Pp -- "$source_path" "$destination_path"
done < <(
  find "$ROOT" \
    \( -path "$ROOT/.git" \
       -o -path "$ROOT/.jj" \
       -o -path "$ROOT/.opencode" \
       -o -path "$ROOT/.pi" \
       -o -path "$ROOT/.artifacts" \
       -o -path "$ROOT/.ruff_cache" \
       -o -name '__pycache__' \
       -o -path "$ROOT/.local-skills" \
       -o -path "$ROOT/.data-private" \) -prune \
    -o \( -type f -o -type l \) -print0
)

check_json_files() {
  local directory=$1
  local label=$2
  local count=0
  local file error relative_path

  while IFS= read -r -d '' file; do
    relative_path=${file#"$directory/"}
    if ! error=$(jq empty "$file" 2>&1); then
      printf 'error: invalid JSON in %s (%s):\n%s\n' "$relative_path" "$label" "$error" >&2
      return 1
    fi
    count=$((count + 1))
  done < <(find "$directory" -type f -name '*.json' -print0)

  printf 'ok: %s JSON syntax (%d files)\n' "$label" "$count"
}

is_runtime_source() {
  case "$1" in
    .chezmoi*|.data/*|dot_*|install.sh|packages/*|run_*|tuna/*)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

check_user_paths() {
  local actual="$WORK/user-paths.actual"
  local expected="$WORK/user-paths.expected"
  local unexpected="$WORK/user-paths.unexpected"
  local missing="$WORK/user-paths.missing"
  local pattern='/(Users|home)/[A-Za-z0-9][A-Za-z0-9._-]*(/[A-Za-z0-9._@%+=:,~-]+)*'
  local file relative_path matches user_path count

  : >"$actual"
  while IFS= read -r -d '' file; do
    relative_path=${file#"$PUBLIC_SOURCE/"}
    is_runtime_source "$relative_path" || continue

    if matches=$(LC_ALL=C grep -Eo "$pattern" "$file"); then
      while IFS= read -r user_path; do
        printf '%s\t%s\n' "$relative_path" "$user_path" >>"$actual"
      done <<<"$matches"
    fi
  done < <(find "$PUBLIC_SOURCE" -type f -print0)

  LC_ALL=C sort -u "$actual" -o "$actual"
  LC_ALL=C awk '!/^[[:space:]]*(#|$)/' "$BASELINE" | LC_ALL=C sort -u >"$expected"
  comm -13 "$expected" "$actual" >"$unexpected"
  comm -23 "$expected" "$actual" >"$missing"

  if [[ -s "$unexpected" || -s "$missing" ]]; then
    if [[ -s "$unexpected" ]]; then
      printf 'error: unexpected public user-specific absolute paths:\n' >&2
      while IFS= read -r user_path; do
        printf '  + %s\n' "$user_path" >&2
      done <"$unexpected"
    fi
    if [[ -s "$missing" ]]; then
      printf 'error: stale entries in %s:\n' "${BASELINE#"$ROOT/"}" >&2
      while IFS= read -r user_path; do
        printf '  - %s\n' "$user_path" >&2
      done <"$missing"
    fi
    return 1
  fi

  count=$(wc -l <"$actual")
  count=${count//[[:space:]]/}
  printf 'ok: public user-specific paths match migration baseline (%d entries)\n' "$count"
}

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

check_merge_json_fixture() {
  local name=$1
  local status=$2
  local wrap_key=${3:-}
  local relative_fixture="tests/portability/fixtures/merge-json/$name"
  local fixture="$PUBLIC_SOURCE/$relative_fixture"
  local template="$WORK/merge-json-$name.tmpl"
  local actual="$WORK/merge-json-$name.actual.json"
  local expected="$WORK/merge-json-$name.expected.json"
  local normalized_actual="$WORK/merge-json-$name.actual.normalized.json"
  local normalized_expected="$WORK/merge-json-$name.expected.normalized.json"
  local difference="$WORK/merge-json-$name.diff"
  local invocation

  [[ -f "$fixture/public.json" ]] || fail "missing merge-json fixture input: $relative_fixture/public.json"
  [[ -f "$fixture/expected.json" ]] || fail "missing merge-json fixture output: $relative_fixture/expected.json"

  if [[ -n "$wrap_key" ]]; then
    printf -v invocation \
      '{{ template "merge-json" (dict "public" "%s/public.json" "private" "%s/private.json" "sourceDir" .chezmoi.sourceDir "wrapKey" "%s") }}' \
      "$relative_fixture" "$relative_fixture" "$wrap_key"
  else
    printf -v invocation \
      '{{ template "merge-json" (dict "public" "%s/public.json" "private" "%s/private.json" "sourceDir" .chezmoi.sourceDir) }}' \
      "$relative_fixture" "$relative_fixture"
  fi
  [[ -f "$PUBLIC_SOURCE/.chezmoitemplates/merge-json" ]] || fail "missing merge-json template"
  {
    printf '{{ define "merge-json" }}\n'
    cat "$PUBLIC_SOURCE/.chezmoitemplates/merge-json"
    printf '\n{{ end }}\n%s\n' "$invocation"
  } >"$template"

  HOME="$WORK/home" \
  XDG_CACHE_HOME="$WORK/cache" \
  XDG_CONFIG_HOME="$WORK/config" \
  XDG_DATA_HOME="$WORK/data" \
    chezmoi \
      --source "$PUBLIC_SOURCE" \
      --destination "$WORK/home" \
      --cache "$WORK/cache/chezmoi" \
      --config "$WORK/config/chezmoi.toml" \
      --no-tty \
      --refresh-externals=never \
      execute-template --init --file "$template" \
      >"$actual"

  jq -S . "$fixture/expected.json" >"$normalized_expected"
  if ! jq -S . "$actual" >"$normalized_actual"; then
    printf 'error: merge-json fixture rendered invalid JSON: %s\n' "$name" >&2
    return 1
  fi

  if diff -u "$normalized_expected" "$normalized_actual" >"$difference"; then
    if [[ "$status" == pending ]]; then
      printf 'error: pending merge-json fixture now passes; activate it: %s\n' "$name" >&2
      return 1
    fi
    printf 'ok: merge-json fixture: %s\n' "$name"
    return 0
  fi

  if [[ "$status" == pending ]]; then
    printf 'pending: merge-json fixture: %s (additive array contract not implemented)\n' "$name"
    return 0
  fi

  printf 'error: merge-json fixture mismatch: %s\n' "$name" >&2
  cat "$difference" >&2
  return 1
}

check_merge_json_fixtures() {
  [[ -d "$MERGE_JSON_FIXTURES" ]] || fail "missing merge-json fixtures: $MERGE_JSON_FIXTURES"

  check_merge_json_fixture public-only active
  check_merge_json_fixture scalar-override active
  check_merge_json_fixture mcp-map active mcpServers
  check_merge_json_fixture additive-arrays active
}

check_package_contract() {
  local platform=$1
  local manifest_entries=$2
  local contract=$3
  local required_commands=$4
  local contract_packages="$WORK/$platform-contract-packages"
  local contract_commands="$WORK/$platform-contract-commands"
  local sorted="$WORK/$platform-sorted"

  [[ -f "$contract" ]] || fail "missing $platform package contract: ${contract#"$PUBLIC_SOURCE/"}"
  awk -F '\t' 'NF != 2 || $1 == "" || $2 == "" { exit 1 }' "$contract" || \
    fail "invalid $platform package contract row"

  cut -f1 "$contract" >"$contract_packages"
  cut -f2 "$contract" >"$contract_commands"
  LC_ALL=C sort -u "$contract_packages" >"$sorted"
  diff -u "$sorted" "$contract_packages" >/dev/null || \
    fail "$platform package contract entries must be sorted and unique"
  LC_ALL=C sort -u "$contract_commands" >"$sorted"
  [[ $(wc -l <"$contract_commands") -eq $(wc -l <"$sorted") ]] || \
    fail "$platform baseline commands must each have exactly one package owner"

  diff -u "$contract_packages" "$manifest_entries" >/dev/null || \
    fail "$platform manifest does not match its package-to-command contract"
  diff -u "$required_commands" "$sorted" >/dev/null || \
    fail "$platform package contract does not match the required command baseline"
}

check_package_manifests() {
  local fedora_manifest="$PUBLIC_SOURCE/packages/fedora.txt"
  local brew_manifest="$PUBLIC_SOURCE/packages/Brewfile"
  local package_fixtures="$PUBLIC_SOURCE/tests/portability/fixtures/packages"
  local fedora_entries="$WORK/fedora-manifest-entries"
  local brew_work_manifest="$PUBLIC_SOURCE/packages/Brewfile.work"
  local brew_entries="$WORK/brew-manifest-entries"
  local brew_formulae="$WORK/brew-formulae"
  local brew_casks="$WORK/brew-casks"
  local sorted="$WORK/package-sorted"
  local fedora_commands="$WORK/fedora-required-commands"
  local brew_commands="$WORK/brew-required-commands"

  [[ -f "$fedora_manifest" ]] || fail "missing Fedora package manifest"
  [[ -f "$brew_manifest" ]] || fail "missing macOS Brew manifest"

  awk 'NF && $1 !~ /^#/ {
    if (NF != 1 || $1 !~ /^[A-Za-z0-9@+._\/-]+$/) exit 1
    print $1
  }' "$fedora_manifest" >"$fedora_entries" || fail "invalid Fedora package manifest entry"
  LC_ALL=C sort -u "$fedora_entries" >"$sorted"
  diff -u "$sorted" "$fedora_entries" >/dev/null || \
    fail "Fedora package manifest entries must be sorted and unique"

  awk '
    NF == 0 { next }
    $0 ~ /^(tap|brew|cask) "[A-Za-z0-9@+._\/-]+"$/ { next }
    { exit 1 }
  ' "$brew_manifest" || fail "invalid Brew manifest entry"
  awk '$1 == "brew" { value=$0; sub(/^[^"]*"/, "", value); sub(/"$/, "", value); print value }' \
    "$brew_manifest" >"$brew_formulae"
  awk '$1 == "cask" { value=$0; sub(/^[^"]*"/, "", value); sub(/"$/, "", value); print value }' \
    "$brew_manifest" >"$brew_casks"
  LC_ALL=C sort -u "$brew_formulae" >"$sorted"
  diff -u "$sorted" "$brew_formulae" >/dev/null || \
    fail "Brew formula entries must be sorted and unique"
  [[ $(<"$brew_casks") == $'antigravity-cli\nclaude-code\ncopilot-cli' ]] || \
    fail "shared casks must be antigravity-cli, claude-code and copilot-cli"
  [[ $(awk '$1 == "tap" { print }' "$brew_manifest") == 'tap "anomalyco/tap"' ]] || \
    fail "the shared macOS manifest must tap only OpenCode"
  [[ $(<"$brew_work_manifest") == $'tap "datadog-labs/pack"\nbrew "datadog-labs/pack/pup"' ]] || \
    fail "the work-only macOS manifest must contain the Datadog tap and Pup"
  {
    cat "$brew_formulae" "$brew_casks"
    awk '$1 == "brew" { value=$0; sub(/^[^"]*"/, "", value); sub(/"$/, "", value); print value }' "$brew_work_manifest"
  } | LC_ALL=C sort >"$brew_entries"

  cat >"$fedora_commands" <<'EOF'
bat
cc
chezmoi
chsh
clang
claude
curl
delta
eza
fd
file
fzf
gh
git
git filter-repo
gpg
hx
jq
just
ld.lld
make
mosh
ps
rg
tig
tmux
tree
tree-sitter
wget
wl-copy
xdg-open
zoxide
zsh
EOF
  cat >"$brew_commands" <<'EOF'
agy
bat
bob
chezmoi
claude
copilot
curl
delta
eza
fd
fzf
gh
ghq
git
git filter-repo
hx
jj
jjui
jq
just
lazygit
lua
mise
mosh
opencode
pup
python3.14
rg
sheldon
starship
tig
tmux
tree
tree-sitter
tv
wget
zoxide
zsh
EOF

  check_package_contract fedora "$fedora_entries" "$package_fixtures/fedora.tsv" "$fedora_commands"
  check_package_contract brew "$brew_entries" "$package_fixtures/brew.tsv" "$brew_commands"

  printf 'ok: Fedora and macOS package authority manifests\n'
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

render_source_template() {
  local platform=$1
  local architecture=$2
  local os_release=$3
  local version=$4
  local template=$5
  local output=$6
  local override

  override=$(jq -cn \
    --arg os "$platform" \
    --arg arch "$architecture" \
    --arg home "$WORK/home" \
    --arg os_release "$os_release" \
    --arg version "$version" \
    '{chezmoi: {os: $os, arch: $arch, username: "portability", hostname: "portability", homeDir: $home}}
     | if $os_release == "" then . else .chezmoi.osRelease = {id: $os_release, versionID: $version} end')

  HOME="$WORK/home" \
  XDG_CACHE_HOME="$WORK/cache" \
  XDG_CONFIG_HOME="$WORK/config" \
  XDG_DATA_HOME="$WORK/data" \
    chezmoi \
      --source "$PUBLIC_SOURCE" \
      --destination "$WORK/home" \
      --cache "$WORK/cache/chezmoi" \
      --config "$WORK/config/chezmoi.toml" \
      --no-tty \
      --refresh-externals=never \
      --override-data "$override" \
      execute-template --init --file "$PUBLIC_SOURCE/$template" \
      >"$output"
}

assert_platform_gate_rejects() {
  local name=$1
  local script=$2
  local output

  if output=$(sh "$script" 2>&1); then
    fail "$name platform gate unexpectedly succeeded"
  fi
  grep -Fq 'Supported targets: macOS and Fedora 44' <<<"$output" || \
    fail "$name platform rejection omitted the supported targets"
}

check_bootstrap_contract() {
  local hooks="$PUBLIC_SOURCE/.chezmoiscripts"
  local guard=run_before_00-check-supported-platform.sh.tmpl
  local mac_hook=run_onchange_before_10-install-macos-packages.sh.tmpl
  local fedora_hook=run_onchange_before_10-install-fedora-packages.sh.tmpl
  local shell_hook=run_once_before_20-configure-fedora-login-shell.sh.tmpl
  local tpm_hook=run_once_before_30-install-tpm.sh.tmpl
  local darwin_guard="$WORK/darwin-platform-guard.sh"
  local fedora_guard="$WORK/fedora-platform-guard.sh"
  local ubuntu_guard="$WORK/ubuntu-platform-guard.sh"
  local old_fedora_guard="$WORK/fedora43-platform-guard.sh"
  local arm_fedora_guard="$WORK/fedora44-arm-platform-guard.sh"
  local mac_before="$WORK/mac-packages-before.sh"
  local mac_after="$WORK/mac-packages-after.sh"
  local fedora_before="$WORK/fedora-packages-before.sh"
  local fedora_after="$WORK/fedora-packages-after.sh"
  local other_before="$WORK/other-packages-before.sh"
  local other_after="$WORK/other-packages-after.sh"
  local homebrew_installer="$WORK/homebrew-installer.sh"
  local fedora_login_shell="$WORK/fedora-login-shell.sh"
  local tpm_installer="$WORK/tpm-installer.sh"
  local manifest_backup="$WORK/manifest-backup"
  local bootstrap_files="$WORK/bootstrap-files"
  local profile_file="$PUBLIC_SOURCE/.data-private/workstation-profile"
  local mac_personal="$WORK/mac-packages-personal.sh"
  local relative_path rendered_hook runtime_file secure_line trust_line datadog_trust_line bundle_line work_bundle_line output

  for file in "$guard" "$mac_hook" "$fedora_hook" "$shell_hook" "$tpm_hook"; do
    [[ -f "$hooks/$file" ]] || fail "missing ordered bootstrap hook: $file"
  done
  for removed in \
    run_once_after_00-config-linux.sh.tmpl \
    run_once_after_10-install-homebrew-deps.sh.tmpl \
    run_once_before_02-install-tpm.sh.tmpl; do
    [[ ! -e "$hooks/$removed" ]] || fail "obsolete bootstrap hook remains: $removed"
  done
  [[ ! -e "$PUBLIC_SOURCE/.github/workflows/linuxbrew-cache.yml" ]] || \
    fail "obsolete Linuxbrew cache workflow remains"

  : >"$bootstrap_files"
  while IFS= read -r -d '' runtime_file; do
    relative_path=${runtime_file#"$PUBLIC_SOURCE/"}
    is_runtime_source "$relative_path" || continue
    printf '%s\n' "$runtime_file" >>"$bootstrap_files"
  done < <(find "$PUBLIC_SOURCE" -type f -print0)
  if [[ -d "$PUBLIC_SOURCE/.github/workflows" ]]; then
    find "$PUBLIC_SOURCE/.github/workflows" -type f -print >>"$bootstrap_files"
  fi
  if xargs grep -E '/home/linuxbrew|linuxbrew-cache|ghcr\.io/attamusc/linuxbrew-cache|CODESPACES' \
      <"$bootstrap_files" >/dev/null 2>&1; then
    fail "retired Linuxbrew or Codespaces bootstrap behavior remains"
  fi

  grep -Fq "supported_targets='macOS and Fedora 44'" "$PUBLIC_SOURCE/install.sh" || \
    fail "install.sh does not declare the supported platforms"
  grep -Fq 'Supported targets: $supported_targets' "$PUBLIC_SOURCE/install.sh" || \
    fail "install.sh rejection does not name the supported platforms"
  grep -Fq 'sudo dnf install -y chezmoi' "$PUBLIC_SOURCE/install.sh" || \
    fail "Fedora bootstrap does not install chezmoi through DNF"
  grep -Fq '"$machine" != x86_64' "$PUBLIC_SOURCE/install.sh" || \
    fail "install.sh does not reject unsupported Fedora architectures"
  grep -Fq 'https://get.chezmoi.io' "$PUBLIC_SOURCE/install.sh" || \
    fail "macOS bootstrap does not use the current chezmoi installer"

  grep -Fq '# Brewfile SHA-256:' "$hooks/$mac_hook" || \
    fail "macOS package hook is not content-addressed to Brewfile"
  grep -Fq 'install -d -m 700 "$trust_dir"' "$hooks/$mac_hook" || \
    fail "macOS package hook does not secure the Homebrew trust directory"
  grep -Fq 'trust --tap anomalyco/tap' "$hooks/$mac_hook" || \
    fail "macOS package hook does not trust the declared OpenCode tap"
  grep -Fq 'trust --tap datadog-labs/pack' "$hooks/$mac_hook" || \
    fail "macOS package hook does not trust the declared Datadog tap"
  grep -Fq 'bundle --file=' "$hooks/$mac_hook" || fail "macOS package hook omits brew bundle"
  secure_line=$(grep -n 'install -d -m 700 "$trust_dir"' "$hooks/$mac_hook" | cut -d: -f1)
  trust_line=$(grep -n 'trust --tap anomalyco/tap' "$hooks/$mac_hook" | cut -d: -f1)
  datadog_trust_line=$(grep -n 'trust --tap datadog-labs/pack' "$hooks/$mac_hook" | cut -d: -f1)
  bundle_line=$(grep -n 'bundle --file=.*/packages/Brewfile"$' "$hooks/$mac_hook" | cut -d: -f1)
  work_bundle_line=$(grep -n 'bundle --file=.*/packages/Brewfile.work"$' "$hooks/$mac_hook" | cut -d: -f1)
  (( secure_line < trust_line && trust_line < bundle_line && bundle_line < datadog_trust_line && datadog_trust_line < work_bundle_line )) || \
    fail "macOS package hook must secure the trust directory and trust each tap before its bundle"
  grep -Fq '# Fedora manifest SHA-256:' "$hooks/$fedora_hook" || \
    fail "Fedora package hook is not content-addressed to its manifest"
  grep -Fq 'sudo dnf install -y' "$hooks/$fedora_hook" || fail "Fedora package hook omits DNF install"
  grep -Fq '31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE' "$hooks/$fedora_hook" || \
    fail "Fedora package hook omits Claude Code signing key verification"
  grep -Fq 'baseurl=https://downloads.claude.ai/claude-code/rpm/latest' "$hooks/$fedora_hook" || \
    fail "Fedora package hook omits Claude Code RPM repository"
  grep -Fq 'gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-claude-code' "$hooks/$fedora_hook" || \
    fail "Fedora package hook omits the verified signing key"
  if grep -Eq '\|\|[[:space:]]*(:|true)' "$hooks/$mac_hook" "$hooks/$fedora_hook"; then
    fail "native package hook suppresses package-manager failures"
  fi

  [[ "${mac_hook#*_before_}" < "${shell_hook#*_before_}" \
    && "${fedora_hook#*_before_}" < "${shell_hook#*_before_}" \
    && "${shell_hook#*_before_}" < "${tpm_hook#*_before_}" ]] || \
    fail "native package, login-shell, and TPM hooks are ordered incorrectly"

  render_source_template darwin arm64 '' '' ".chezmoiscripts/$guard" "$darwin_guard"
  render_source_template linux amd64 fedora 44 ".chezmoiscripts/$guard" "$fedora_guard"
  render_source_template linux amd64 ubuntu 24.04 ".chezmoiscripts/$guard" "$ubuntu_guard"
  render_source_template linux amd64 fedora 43 ".chezmoiscripts/$guard" "$old_fedora_guard"
  render_source_template linux arm64 fedora 44 ".chezmoiscripts/$guard" "$arm_fedora_guard"
  sh "$darwin_guard"
  sh "$fedora_guard"
  assert_platform_gate_rejects Ubuntu "$ubuntu_guard"
  assert_platform_gate_rejects 'Fedora 43' "$old_fedora_guard"
  assert_platform_gate_rejects 'Fedora 44 arm64' "$arm_fedora_guard"

  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_before"
  render_source_template linux amd64 fedora 44 ".chezmoiscripts/$fedora_hook" "$fedora_before"
  render_source_template darwin arm64 '' '' \
    '.chezmoiscripts/run_once_before_01-install-homebrew.sh.tmpl' "$homebrew_installer"
  render_source_template linux amd64 fedora 44 ".chezmoiscripts/$shell_hook" "$fedora_login_shell"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$tpm_hook" "$tpm_installer"
  [[ -s "$mac_before" && -s "$fedora_before" ]] || fail "native package hook rendered empty"
  for rendered_hook in \
    "$homebrew_installer" \
    "$mac_before" \
    "$fedora_before" \
    "$fedora_login_shell" \
    "$tpm_installer"; do
    bash -n "$rendered_hook"
  done
  render_source_template linux amd64 fedora 44 ".chezmoiscripts/$mac_hook" "$other_before"
  [[ ! -s "$other_before" ]] || fail "macOS package hook rendered on Fedora"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$fedora_hook" "$other_before"
  [[ ! -s "$other_before" ]] || fail "Fedora package hook rendered on macOS"

  cp "$PUBLIC_SOURCE/packages/Brewfile" "$manifest_backup"
  printf '\n# portability digest probe\n' >>"$PUBLIC_SOURCE/packages/Brewfile"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_after"
  render_source_template linux amd64 fedora 44 ".chezmoiscripts/$fedora_hook" "$other_after"
  cp "$manifest_backup" "$PUBLIC_SOURCE/packages/Brewfile"
  cmp -s "$mac_before" "$mac_after" && fail "Brewfile changes do not change the run_onchange hook"
  cmp -s "$fedora_before" "$other_after" || fail "Brewfile changes altered the Fedora package hook"

  cp "$PUBLIC_SOURCE/packages/fedora.txt" "$manifest_backup"
  printf '\n# portability digest probe\n' >>"$PUBLIC_SOURCE/packages/fedora.txt"
  render_source_template linux amd64 fedora 44 ".chezmoiscripts/$fedora_hook" "$fedora_after"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$other_after"
  cp "$manifest_backup" "$PUBLIC_SOURCE/packages/fedora.txt"
  cmp -s "$fedora_before" "$fedora_after" && fail "Fedora manifest changes do not change the run_onchange hook"
  cmp -s "$mac_before" "$other_after" || fail "Fedora manifest changes altered the macOS package hook"

  mkdir -p "${profile_file%/*}"
  printf '%s\n' work >"$profile_file"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_after"
  cmp -s "$mac_before" "$mac_after" || fail "explicit work differs from the default profile"
  printf '%s\n' personal >"$profile_file"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_personal"
  bash -n "$mac_personal"
  grep -Fq 'trust --tap anomalyco/tap' "$mac_personal" || fail "personal macOS lost OpenCode trust"
  grep -Eq 'bundle --file=.*/packages/Brewfile"$' "$mac_personal" || fail "personal macOS lost the shared bundle"
  ! grep -Eiq 'datadog|pup|Brewfile\.work' "$mac_personal" || fail "personal macOS rendered the work bundle"
  grep -Fq '/packages/Brewfile.personal"' "$mac_personal" || fail "personal macOS lost the personal bundle"
  ! grep -Fq 'Brewfile.personal' "$mac_before" || fail "work macOS rendered the personal bundle"
  cp "$PUBLIC_SOURCE/packages/Brewfile.personal" "$manifest_backup"
  printf '\n# personal manifest digest probe\n' >>"$PUBLIC_SOURCE/packages/Brewfile.personal"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_after"
  cmp -s "$mac_personal" "$mac_after" && fail "personal manifest changes do not change the personal hook"
  printf '%s\n' work >"$profile_file"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_after"
  cmp -s "$mac_before" "$mac_after" || fail "personal manifest changes altered the work hook"
  cp "$manifest_backup" "$PUBLIC_SOURCE/packages/Brewfile.personal"
  printf '%s\n' personal >"$profile_file"
  cp "$PUBLIC_SOURCE/packages/Brewfile.work" "$manifest_backup"
  printf '\n# work manifest digest probe\n' >>"$PUBLIC_SOURCE/packages/Brewfile.work"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_after"
  cmp -s "$mac_personal" "$mac_after" || fail "work manifest changes altered the personal hook"
  printf '%s\n' work >"$profile_file"
  render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_after"
  cmp -s "$mac_before" "$mac_after" && fail "work manifest changes do not change the work hook"
  cp "$manifest_backup" "$PUBLIC_SOURCE/packages/Brewfile.work"
  printf '%s\n' invalid >"$profile_file"
  if output=$(render_source_template darwin arm64 '' '' ".chezmoiscripts/$mac_hook" "$mac_after" 2>&1); then
    fail "invalid workstation profile rendered a macOS setup hook"
  fi
  grep -Fq 'workstation-profile must contain personal or work' <<<"$output" || fail "invalid profile error is unclear"
  rm -- "$profile_file"

  printf 'ok: native macOS and Fedora bootstrap and workstation profile contracts\n'
}

check_mise_contract() {
  local config_template=dot_config/mise/config.toml.tmpl
  local hook_template=.chezmoiscripts/run_onchange_after_10-install-mise-tools.sh.tmpl
  local fixtures="$PUBLIC_SOURCE/tests/portability/fixtures/mise"
  local darwin_config="$WORK/mise-darwin.toml"
  local fedora_config="$WORK/mise-fedora.toml"
  local darwin_hook="$WORK/mise-darwin-hook.sh"
  local fedora_hook="$WORK/mise-fedora-hook.sh"
  local darwin_changed="$WORK/mise-darwin-hook-changed.sh"
  local fedora_changed="$WORK/mise-fedora-hook-changed.sh"
  local template_backup="$WORK/mise-config-template-backup"
  local hook_name=${hook_template##*/}

  [[ -f "$PUBLIC_SOURCE/$config_template" ]] || fail "missing rendered mise configuration"
  [[ -f "$PUBLIC_SOURCE/$hook_template" ]] || fail "missing mise installation hook"
  [[ "${hook_name#*_after_}" < 20-setup-neovim.sh.tmpl ]] || \
    fail "mise tools must install before Neovim setup"

  render_source_template darwin arm64 '' '' "$config_template" "$darwin_config"
  render_source_template linux amd64 fedora 44 "$config_template" "$fedora_config"
  diff -u "$fixtures/darwin.toml" "$darwin_config" >/dev/null || \
    fail "Darwin mise configuration does not match its authority contract"
  diff -u "$fixtures/fedora.toml" "$fedora_config" >/dev/null || \
    fail "Fedora mise configuration does not match its authority contract"

  python3 - "$darwin_config" "$fedora_config" <<'PY'
import pathlib
import sys
import tomllib

darwin_config = tomllib.loads(pathlib.Path(sys.argv[1]).read_text())
fedora_config = tomllib.loads(pathlib.Path(sys.argv[2]).read_text())
for config in (darwin_config, fedora_config):
    assert config["settings"] == {"upgrade": {"auto_prune": False}}
assert set(darwin_config) == {"tools", "settings", "env"}
assert darwin_config["env"] == {"PI_WORKFLOWS_MAX_CONCURRENT": "2"}
assert set(fedora_config) == {"tools", "settings", "env"}
assert fedora_config["env"] == {
    "PI_WORKFLOWS_MAX_CONCURRENT": "2",
    "PI_LSP_GOPLS": "{{ env.HOME }}/.local/share/pi-lsp/go/bin/gopls",
    "PI_LSP_GO_ROOT": "{{ env.HOME }}/.local/share/mise/installs/go/1.26.5",
    "PI_LSP_GO_PROFILE": "{{ env.HOME }}/.local/share/pi-lsp/go/profile",
}
darwin = darwin_config["tools"]
fedora = fedora_config["tools"]
shared = {
    "go": "1.27",
    "go:github.com/attamusc/spin": {
        "version": "0.1.0",
        "depends": "go",
    },
    "node": "26.13.1",
    "rust": "1.100",
}
assert darwin == shared
assert fedora == {
    **shared,
    "bob": "4",
    "ghq": "1",
    "jj": "0.47.1",
    "jjui": "0.10.13",
    "lazygit": "0.66.3",
    "npm:@github/copilot": "1",
    "npm:@opencode/cli": {
        "version": "2.4.0",
        "allow_builds": ["@opencode/cli"],
    },
    "sheldon": "0.8.5",
    "starship": "1",
    "television": "0.15.9",
}
PY

  render_source_template darwin arm64 '' '' "$hook_template" "$darwin_hook"
  render_source_template linux amd64 fedora 44 "$hook_template" "$fedora_hook"
  bash -n "$darwin_hook"
  bash -n "$fedora_hook"
  grep -Fq '# Rendered mise config SHA-256:' "$PUBLIC_SOURCE/$hook_template" || \
    fail "mise hook is not content-addressed to its rendered configuration"
  grep -Fq 'MISE_YES=1' "$PUBLIC_SOURCE/$hook_template" || fail "mise hook is not noninteractive"
  python3 - "$darwin_hook" "$fedora_hook" <<'PY'
import pathlib
import sys

for hook in sys.argv[1:]:
    lines = pathlib.Path(hook).read_text().splitlines()
    exports = [i for i, line in enumerate(lines) if line.strip() == "export MISE_UPGRADE_AUTO_PRUNE=false"]
    invocations = [i for i, line in enumerate(lines) if '"$mise_bin"' in line and not line.lstrip().startswith('#')]
    assert len(exports) == 1 and invocations and exports[0] < invocations[0], hook
PY
  grep -Fq '"$mise_bin" install --verbose' "$PUBLIC_SOURCE/$hook_template" || \
    fail "mise hook does not expose install failures"
  grep -Fq '"$mise_bin" which "$command_name"' "$PUBLIC_SOURCE/$hook_template" || \
    fail "mise hook does not verify command ownership"
  if grep -Eq '\|\|[[:space:]]*(:|true)|--yes' "$PUBLIC_SOURCE/$hook_template"; then
    fail "mise hook suppresses failure or uses an unsupported --yes flag"
  fi
  grep -Fq 'https://mise.run' "$fedora_hook" || fail "Fedora hook does not bootstrap mise"
  ! grep -Fq 'https://mise.run' "$darwin_hook" || fail "macOS hook bypasses Homebrew mise ownership"
  grep -Fq 'mise_prefix=$("$brew" --prefix mise)' "$darwin_hook" || \
    fail "macOS hook does not resolve mise through Homebrew ownership"
  grep -Fq 'commands=(node npm npx go rustc cargo spin)' "$darwin_hook" || \
    fail "macOS mise command baseline is incorrect"
  ! grep -Fq 'commands+=' "$darwin_hook" || fail "macOS mise config claims Fedora tool ownership"
  grep -Fq 'commands+=(sheldon starship jj ghq tv lazygit jjui bob opencode copilot)' "$fedora_hook" || \
    fail "Fedora mise command baseline is incomplete"

  cp "$PUBLIC_SOURCE/$config_template" "$template_backup"
  printf '\n# portability digest probe\n' >>"$PUBLIC_SOURCE/$config_template"
  render_source_template darwin arm64 '' '' "$hook_template" "$darwin_changed"
  render_source_template linux amd64 fedora 44 "$hook_template" "$fedora_changed"
  cp "$template_backup" "$PUBLIC_SOURCE/$config_template"
  cmp -s "$darwin_hook" "$darwin_changed" && fail "Darwin mise config changes do not rerun the hook"
  cmp -s "$fedora_hook" "$fedora_changed" && fail "Fedora mise config changes do not rerun the hook"

  printf 'ok: shared mise toolchain contract\n'
}

check_bob_contract() {
  local hook=.chezmoiscripts/run_onchange_after_20-setup-neovim.sh.tmpl
  local mise_hook=run_onchange_after_10-install-mise-tools.sh.tmpl
  local bob_hook=${hook##*/}
  local native_pi_hook=run_onchange_after_25-install-pi.sh.tmpl
  local pi_hook=run_onchange_after_30-setup-pi.sh.tmpl
  local old_hook="$PUBLIC_SOURCE/.chezmoiscripts/run_once_after_20-setup-neovim.sh.tmpl"
  local shell_config="$PUBLIC_SOURCE/dot_config/private_zsh/config/zz-bob.zsh"
  local bob_config="$PUBLIC_SOURCE/dot_config/bob/config.toml.tmpl"
  local darwin_hook="$WORK/bob-darwin-hook.sh"
  local fedora_hook="$WORK/bob-fedora-hook.sh"
  local installation_surfaces="$WORK/neovim-installation-surfaces"
  local competing_probe="$WORK/competing-neovim-probe.sh"
  local repair_line use_line
  local competing_pattern='^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]+[[:space:]]+)*(([^[:space:]]*/)?brew|"\$brew")[[:space:]]+install[[:space:]].*neovim|^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]+[[:space:]]+)*(sudo[[:space:]]+)?dnf[[:space:]]+install[[:space:]].*neovim|^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]+[[:space:]]+)*(mise|"\$mise"|"\$mise_bin")[[:space:]]+(install|use)[[:space:]].*neovim'

  [[ -f "$PUBLIC_SOURCE/$hook" ]] || fail "missing Bob-managed Neovim hook"
  [[ -f "$PUBLIC_SOURCE/.chezmoiscripts/$mise_hook" ]] || fail "missing mise toolchain hook"
  [[ -f "$PUBLIC_SOURCE/.chezmoiscripts/$native_pi_hook" ]] || fail "missing Pi install hook"
  [[ -f "$PUBLIC_SOURCE/.chezmoiscripts/$pi_hook" ]] || fail "missing Pi setup hook"
  [[ ! -e "$old_hook" ]] || fail "legacy Neovim installation hook remains"
  [[ -f "$shell_config" && -f "$bob_config" ]] || fail "missing Bob configuration"
  grep -Fq '# Bob configuration SHA-256:' "$PUBLIC_SOURCE/$hook" || \
    fail "Bob hook is not content-addressed to its configuration"
  [[ "${mise_hook#*_after_}" < "${bob_hook#*_after_}" \
    && "${bob_hook#*_after_}" < "${native_pi_hook#*_after_}" \
    && "${native_pi_hook#*_after_}" < "${pi_hook#*_after_}" ]] || \
    fail "mise, Bob, and Pi after-hooks are ordered incorrectly"

  render_source_template darwin arm64 '' '' "$hook" "$darwin_hook"
  render_source_template linux amd64 fedora 44 "$hook" "$fedora_hook"
  bash -n "$darwin_hook"
  bash -n "$fedora_hook"

  grep -Fq 'channel=stable' "$PUBLIC_SOURCE/$hook" || fail "Bob channel is not declared stable"
  grep -Fq 'export BOB_CONFIG="$HOME/.config/bob/config.toml"' "$PUBLIC_SOURCE/$hook" || \
    fail "Bob hook does not use the noninteractive managed config"
  grep -Fq 'chmod u+w "$nvim_bin"' "$PUBLIC_SOURCE/$hook" || \
    fail "Bob hook does not repair a legacy read-only Neovim proxy"
  grep -Fq '"$bob_bin" use "$channel"' "$PUBLIC_SOURCE/$hook" || \
    fail "Bob hook does not idempotently install/use its channel"
  repair_line=$(grep -n 'chmod u+w "$nvim_bin"' "$PUBLIC_SOURCE/$hook" | cut -d: -f1)
  use_line=$(grep -n '"$bob_bin" use "$channel"' "$PUBLIC_SOURCE/$hook" | cut -d: -f1)
  (( repair_line < use_line )) || fail "Bob proxy repair must precede channel activation"
  grep -Fq '$HOME/.local/share/bob/nvim-bin/nvim' "$PUBLIC_SOURCE/$hook" || \
    fail "Bob hook does not verify the managed Neovim path"
  grep -Fq '"$nvim_bin" --clean --headless '\''+qa'\''' "$PUBLIC_SOURCE/$hook" || \
    fail "Bob hook does not run a terminating managed Neovim smoke"
  grep -Fq 'bob_prefix=$("$brew" --prefix bob)' "$darwin_hook" || \
    fail "macOS Bob ownership is not Homebrew-derived"
  grep -Fq '"$mise_bin" which bob' "$fedora_hook" || \
    fail "Fedora Bob ownership is not mise-derived"
  if grep -Eq 'bob (uninstall|erase)' "$PUBLIC_SOURCE/$hook"; then
    fail "destructive Bob rollback behavior remains"
  fi
  find "$PUBLIC_SOURCE/.chezmoiscripts" -type f -print >"$installation_surfaces"
  find "$PUBLIC_SOURCE" -maxdepth 1 -type f -name 'run_*' -print >>"$installation_surfaces"
  printf '%s\n' "$PUBLIC_SOURCE/install.sh" >>"$installation_surfaces"
  if xargs grep -E "$competing_pattern" <"$installation_surfaces" >/dev/null 2>&1; then
    fail "competing direct Neovim installer remains"
  fi
  printf '%s\n' 'MISE_GLOBAL_CONFIG_FILE="$config" "$mise_bin" use neovim@stable' >"$competing_probe"
  grep -Eq "$competing_pattern" "$competing_probe" || \
    fail "competing Neovim scanner misses environment-prefixed mise commands"

  grep -Fq 'export BOB_CONFIG="$HOME/.config/bob/config.toml"' "$shell_config" || \
    fail "interactive Bob commands do not use the managed config"
  grep -Fq 'export PATH="$HOME/.local/share/bob/nvim-bin:$PATH"' "$shell_config" || \
    fail "Bob Neovim path does not precede native package paths"
  if grep -Fq 'neovim' "$PUBLIC_SOURCE/packages/Brewfile" \
    || grep -Fq 'neovim' "$PUBLIC_SOURCE/packages/fedora.txt"; then
    fail "native package manifest competes with Bob for Neovim"
  fi

  printf 'ok: Bob-managed Neovim authority contract\n'
}

check_neovim_contract() {
  local tooling="$PUBLIC_SOURCE/dot_config/nvim/lua/plugins/tooling.lua"

  [[ -f "$tooling" ]] || fail "missing headless Neovim tooling policy"
  grep -Fq 'local headless = #vim.api.nvim_list_uis() == 0' "$tooling" || \
    fail "Neovim tooling policy does not detect headless startup"
  grep -Fq '"mason-org/mason.nvim"' "$tooling" || \
    fail "headless Neovim policy does not cover Mason installs"
  grep -Fq '"nvim-treesitter/nvim-treesitter"' "$tooling" || \
    fail "headless Neovim policy does not cover Treesitter installs"
  [[ $(grep -Fc 'if headless then' "$tooling") -eq 2 ]] || \
    fail "headless Neovim policy does not guard both asynchronous installers"
  [[ $(grep -Fc 'opts.ensure_installed = {}' "$tooling") -eq 2 ]] || \
    fail "headless Neovim startup still schedules asynchronous installs"
  grep -Fxq gcc "$PUBLIC_SOURCE/packages/fedora.txt" || \
    fail "Fedora lacks the nvim-treesitter C compiler prerequisite"
  grep -Fxq tree-sitter-cli "$PUBLIC_SOURCE/packages/fedora.txt" || \
    fail "Fedora lacks the nvim-treesitter CLI prerequisite"
  grep -Fq 'brew "tree-sitter-cli"' "$PUBLIC_SOURCE/packages/Brewfile" || \
    fail "macOS lacks the nvim-treesitter CLI prerequisite"

  printf 'ok: headless Neovim tooling contract\n'
}

check_shell_contract() {
  local aliases_template=dot_config/private_zsh/aliases.zsh.tmpl
  local path_template=dot_config/private_zsh/path.zsh.tmpl
  local darwin_aliases="$WORK/aliases-darwin.zsh"
  local fedora_aliases="$WORK/aliases-fedora.zsh"
  local darwin_path="$WORK/path-darwin.zsh"
  local fedora_path="$WORK/path-fedora.zsh"
  local rendered_shell_file

  [[ -f "$PUBLIC_SOURCE/$aliases_template" ]] || fail "missing platform-rendered shell aliases"
  [[ ! -e "$PUBLIC_SOURCE/dot_config/private_zsh/aliases.zsh" ]] || \
    fail "untemplated platform aliases remain"

  render_source_template darwin arm64 '' '' "$aliases_template" "$darwin_aliases"
  render_source_template linux amd64 fedora 44 "$aliases_template" "$fedora_aliases"
  render_source_template darwin arm64 '' '' "$path_template" "$darwin_path"
  render_source_template linux amd64 fedora 44 "$path_template" "$fedora_path"
  for rendered_shell_file in "$darwin_aliases" "$fedora_aliases" "$darwin_path" "$fedora_path"; do
    zsh -n "$rendered_shell_file"
  done

  grep -Fq 'alias copy="pbcopy"' "$darwin_aliases" || fail "macOS copy alias is not native"
  grep -Fq 'alias o="open"' "$darwin_aliases" || fail "macOS open alias is not native"
  grep -Fq 'alias copy="wl-copy"' "$fedora_aliases" || fail "Fedora copy alias is not Wayland-native"
  grep -Fq 'alias o="xdg-open"' "$fedora_aliases" || fail "Fedora open alias is not native"
  ! grep -Eq 'mvim|VDCAssistant|pbcopy|alias o="open"' "$fedora_aliases" || \
    fail "macOS-only alias leaked into Fedora"
  ! grep -Eq 'CMUX_HOME|OBSIDIAN_HOME|/Applications|linuxbrew' "$fedora_path" || \
    fail "macOS/Linuxbrew runtime path leaked into Fedora"
  ! grep -Fq 'CMUX_HOME' "$darwin_path" || fail "cmux remains in shared shell runtime"
  [[ ! -e "$PUBLIC_SOURCE/dot_config/private_zsh/config/bob.zsh" ]] || \
    fail "Bob path still loads before mise activation"
  grep -Fq 'export PATH="$HOME/.local/share/bob/nvim-bin:$PATH"' \
    "$PUBLIC_SOURCE/dot_config/private_zsh/config/zz-bob.zsh" || \
    fail "Bob path precedence was lost"
  grep -Fq 'if (( $+commands[mise] ));' \
    "$PUBLIC_SOURCE/dot_config/private_zsh/config/mise-en-place.zsh" || \
    fail "mise shell activation is not guarded"
  grep -Fq 'if (( $+commands[spin] ));' \
    "$PUBLIC_SOURCE/dot_config/private_zsh/config/spin.zsh" || \
    fail "Spin shell activation is not guarded"
  grep -Fq 'sg() {' \
    "$PUBLIC_SOURCE/dot_config/private_zsh/config/spin-aliases.zsh" || \
    fail "sg project-navigation function is missing"
  grep -Fq 'command -v tv' \
    "$PUBLIC_SOURCE/dot_config/private_zsh/config/spin-aliases.zsh" || \
    fail "sg project picker is not backed by television"
  grep -Fq 'path=("$HOME/.local/bin" ${path:#"$HOME/.local/bin"})' \
    "$PUBLIC_SOURCE/dot_config/private_zsh/config/rust.zsh" || \
    fail "Cargo activation can shadow release-installed user binaries"
  [[ mise-en-place.zsh < zz-bob.zsh ]] || fail "Bob path must load after mise activation"

  printf 'ok: platform-correct shared shell contract\n'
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
    "git:github.com/Attamusc/pi-workflows@193c9edf7f2104704877588cf40c4460b45c7e48",
    "git:github.com/Attamusc/pi-goals@0113bc279af42074584d02b6263dfeb8dd1d71d3",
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
    assert f'opus: "{claude_provider}/claude-opus-5.5"' in task
    assert f'luna: "{gpt_provider}/gpt-6-luna"' in task

    answer = (root / "answer.ts").read_text()
    assert f'const PROVIDER_ID = "{gpt_provider}";' in answer

    settings = json.loads((root / "settings.json").read_text())
    assert settings["defaultProvider"] == gpt_provider
    assert settings["defaultModel"] == sol_model
    assert settings["compaction"]["modelOverrides"] == {
        "github-copilot/gpt-6.2-sol": {"reserveTokens": 65536},
    }
    assert settings["extensions"] == expected_extensions
    managed = "git:github.com/Attamusc/pi-workflows@193c9edf7f2104704877588cf40c4460b45c7e48"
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

check_terminal_host_contract() {
  local adr1="$PUBLIC_SOURCE/docs/adr/0001-additive-migration-cmux-herdr.md"
  local adr2="$PUBLIC_SOURCE/docs/adr/0002-fork-strategy-pi-interactive-subagents.md"
  local adr6="$PUBLIC_SOURCE/docs/adr/0006-herdr-is-the-sole-supported-multiplexer.md"
  local adr7="$PUBLIC_SOURCE/docs/adr/0007-herdr-managed-pi-integration.md"
  local adr9="$PUBLIC_SOURCE/docs/adr/0009-rex-primary-pi-terminal-on-macos.md"
  local adr11="$PUBLIC_SOURCE/docs/adr/0011-rex-only-workstation.md"
  local agents="$PUBLIC_SOURCE/dot_pi/agent/AGENTS.md"
  local lifecycle_files="$WORK/herdr-lifecycle-files"
  local lifecycle_probe="$WORK/herdr-lifecycle-probe.sh"
  local lifecycle_pattern='systemctl([^#]*)(enable|start)([^#]*)herdr|(^|[;&|[:space:]])herdr[[:space:]]+(serve|server|daemon|start-server)([;&|[:space:]]|$)'
  local relative_path runtime_file

  [[ -f "$adr1" && -f "$adr2" && -f "$adr6" && -f "$adr7" && -f "$adr9" && -f "$adr11" && -f "$agents" ]] || \
    fail "terminal architecture decision set is incomplete"
  grep -Fq '**Status:** Superseded' "$adr1" || fail "ADR-0001 still claims the active mux contract"
  grep -Fq '**Superseded by:** ADR-0006' "$adr1" || fail "ADR-0001 lacks its terminal ownership forward reference"
  grep -Fq '**Superseded by:** ADR-0006 (cmux preservation and runtime rollback only)' "$adr2" || \
    fail "ADR-0002 does not delimit its superseded runtime contract"
  grep -Fq '**Status:** Superseded' "$adr6" || fail "ADR-0006 still claims the active host contract"
  grep -Fq "**Superseded by:** [ADR-0009](${adr9##*/})" "$adr6" || fail "ADR-0006 lacks its successor link"
  grep -Fq '**Status:** Accepted' "$adr11" || fail "Rex-only workstation ADR is not accepted"
  grep -Fq "**Amended by:** [ADR-0011](${adr11##*/})" "$adr9" || fail "ADR-0009 lacks its Rex-only amendment"
  grep -Fq '**Status:** Accepted' "$adr9" || fail "terminal ownership ADR is not accepted"
  grep -Fq "**Supersedes:** [ADR-0006](${adr6##*/})" "$adr9" || fail "ADR-0009 lacks its predecessor link"
  grep -Fq 'Rex owns Pi and visible Pi children in a native Rex terminal' "$adr9" || \
    fail "terminal ownership ADR does not name Rex as the native Rex host"
  grep -Fq 'Herdr owns' "$adr9" || fail "terminal ownership ADR drops the Herdr path"
  grep -Fq 'Rollback is version-control-based' "$adr9" || \
    fail "terminal ownership ADR lacks the version-control rollback boundary"
  grep -Fq '**Status:** Accepted' "$adr7" || fail "Herdr-managed Pi integration ADR is not accepted"
  grep -Fq 'does not install the external `Attamusc/pi-herdr` package' "$adr7" || \
    fail "Pi integration ADR does not retire the external reporter"
  grep -Fq "**Superseded by:** [ADR-0011](${adr11##*/})" "$adr7" || \
    fail "ADR-0007 lacks the Rex bootstrap decision"
  grep -Fq 'Use Rex first for work in Rex.' "$agents" || \
    fail "active agent guidance does not prefer Rex in Rex"
  grep -Fq 'Use Rex for new Pi workstation workflows on macOS and Fedora' "$agents" || \
    fail "active agent guidance does not cover both Rex hosts"
  grep -Fq 'tmux as a supported fallback' "$agents" || \
    fail "active agent guidance does not delimit tmux ownership"
  : >"$lifecycle_files"
  while IFS= read -r -d '' runtime_file; do
    relative_path=${runtime_file#"$PUBLIC_SOURCE/"}
    is_runtime_source "$relative_path" || continue
    printf '%s\n' "$runtime_file" >>"$lifecycle_files"
  done < <(find "$PUBLIC_SOURCE" \( -type f -o -type l \) -print0)
  if grep -Ei 'systemd([^/]*|/).*herdr|herdr.*\.service' "$lifecycle_files" >/dev/null 2>&1 \
    || xargs grep -Ei "$lifecycle_pattern" <"$lifecycle_files" >/dev/null 2>&1; then
    fail "a second managed Herdr lifecycle path remains"
  fi
  printf '%s\n' 'systemctl --user enable --now herdr.service' >"$lifecycle_probe"
  grep -Eiq "$lifecycle_pattern" "$lifecycle_probe" || \
    fail "Herdr lifecycle scanner misses managed systemd startup"

  printf 'ok: Rex-only target and migration host ownership contract\n'
}

check_pi_lsp_runtime_contract() {
  local platform architecture release version label env_script launcher
  for label in darwin-arm64 darwin-amd64 linux-amd64; do
    platform=${label%-*}
    architecture=${label#*-}
    release=''
    version=''
    if [[ "$platform" == linux ]]; then release=fedora; version=44; fi
    env_script="$WORK/pi-lsp-$label.zsh"
    launcher="$WORK/pi-lsp-$label.sh"
    render_source_template "$platform" "$architecture" "$release" "$version" \
      dot_config/private_zsh/config/pi-lsp.zsh.tmpl "$env_script"
    render_source_template "$platform" "$architecture" "$release" "$version" \
      dot_local/bin/executable_pi-lsp-rust-analyzer.tmpl "$launcher"
    zsh -n "$env_script"
    sh -n "$launcher"
  done

  python3 - "$PUBLIC_SOURCE" "$WORK" <<'PY'
import json
import os
import pathlib
import subprocess
import sys

source, work = map(pathlib.Path, sys.argv[1:])
manifest = json.loads((source / 'dot_config/pi-lsp/runtimes.json').read_text())
assert manifest['schema_version'] == 1
assert manifest['rust']['toolchain'] == '1.97.1'
assert manifest['ruby']['version'] == '4.0.1'
assert manifest['ruby']['lsp_version'] == '0.26.11'
assert manifest['rust']['analyzer']['release'] == '2026-09-07'
assert set(manifest['rust']['analyzer']['assets']) == {'darwin-arm64', 'darwin-amd64', 'linux-amd64'}
assert [(gem['name'], gem['version']) for gem in manifest['ruby']['gems']] == [
    ('language_server-protocol', '3.17.0.6'), ('logger', '1.7.0'), ('rbs', '4.2.0'), ('ruby-lsp', '0.26.11'),
]
for hook in (source / '.chezmoiscripts').iterdir():
    assert 'pi-lsp-setup' not in hook.read_text(), 'native LSP setup must stay opt-in'

home = work / 'pi-lsp-runtime-home'
home.mkdir()
binary = home / '.local/share/pi-lsp/rust-analyzer-2026-09-07/rust-analyzer'
binary.parent.mkdir(parents=True)
binary.write_text('#!/bin/sh\nprintf "%s\\n" "$RUSTUP_TOOLCHAIN" "$CARGO_NET_OFFLINE" "$RUSTUP_AUTO_INSTALL" "$@"\n')
binary.chmod(0o755)
env = {'HOME': str(home), 'PATH': os.environ['PATH'], 'RUSTUP_TOOLCHAIN': 'application-choice', 'GEM_HOME': 'application-gems'}
for label in ['darwin-arm64', 'darwin-amd64', 'linux-amd64']:
    command = 'source "$1"; printf "%s\\n" "$PI_LSP_RUST_ANALYZER" "$PI_LSP_RUST_SYSROOT_SRC" "$PI_LSP_RUBY_EXECUTABLE" "$PI_LSP_RUBY_GEM_HOME" "$PI_LSP_TIMEOUT_MS" "$RUSTUP_TOOLCHAIN" "$GEM_HOME"'
    values = subprocess.check_output(['zsh', '-dfc', command, '_', str(work / f'pi-lsp-{label}.zsh')], env=env, text=True, timeout=10).splitlines()
    assert values == [
        str(home / '.local/bin/pi-lsp-rust-analyzer'),
        str(home / '.local/share/pi-lsp/rust-src-1.97.1/library'),
        str(home / '.local/share/mise/installs/ruby/4.0.1/bin/ruby'),
        str(home / '.local/share/pi-lsp/ruby-lsp-0.26.11-ruby-4.0.1'),
        '30000', 'application-choice', 'application-gems',
    ], (label, values)
    output = subprocess.check_output(['sh', str(work / f'pi-lsp-{label}.sh'), '--probe', 'two words'], env=env, text=True, timeout=10).splitlines()
    assert output == ['1.97.1', 'true', '0', '--probe', 'two words'], (label, output)
installer = source / 'dot_local/bin/executable_pi-lsp-setup'
compile(installer.read_text(), str(installer), 'exec')
PY
  python3 "$PUBLIC_SOURCE/tests/portability/test-pi-lsp-setup.py"
  printf 'ok: source-owned optional Pi LSP runtimes and isolated installer tests\n'
}

check_documentation_contract() {
  local readme="$PUBLIC_SOURCE/README.md"
  local overlays="$PUBLIC_SOURCE/docs/private-overlays.md"
  local smoke="$PUBLIC_SOURCE/docs/fedora-smoke-checks.html"
  local instructions="$PUBLIC_SOURCE/.github/copilot-instructions.md"
  local workflows="$PUBLIC_SOURCE/docs/pi-workflows.md"

  [[ -f "$readme" && -f "$overlays" && -f "$smoke" && -f "$instructions" && -f "$workflows" ]] || \
    fail "supported-platform documentation is incomplete"
  for required in \
    '## Supported platforms' \
    '## Before bootstrap' \
    '## Bootstrap' \
    '### Package authority' \
    '## Machine-local configuration' \
    '## Preview and apply' \
    '## Focused smoke checks' \
    '## Rollback' \
    'macOS on Apple silicon or Intel' \
    'Fedora 44 on x86_64' \
    'Attamusc/pi-lsp' \
    'gh auth status --hostname github.com' \
    'scripts/check-portability.sh' \
    'chezmoi diff' \
    'chezmoi apply' \
    'docs/adr/0009-rex-primary-pi-terminal-on-macos.md' \
    'docs/adr/0011-rex-only-workstation.md' \
    'docs/private-overlays.md'; do
    grep -Fq "$required" "$readme" || fail "README is missing required documentation anchor: $required"
  done
  grep -Fq 'Private `packages` and `extensions` append to public arrays' "$overlays" || \
    fail "private overlay array semantics are undocumented"
  grep -Fq '.data-private/pi/agent/model-providers.json' "$overlays" || \
    fail "private Pi model-provider routing is undocumented"
  grep -Fq 'MCP maps merge by server key' "$overlays" || \
    fail "private MCP merge semantics are undocumented"
  grep -Fq 'Authenticate Git and `gh`' "$instructions" || \
    fail "agent bootstrap guidance omits private package authentication"
  if grep -Eiq '(Ubuntu|Codespaces|Linuxbrew).*(is|are)[[:space:]]+supported([[:space:].,]|$)' "$readme"; then
    fail "README advertises a retired platform or mux fallback"
  fi
  if grep -Fq 'zsh -lic' "$readme" "$smoke"; then
    fail "smoke guidance starts a nested login shell that Fedora clears on exit"
  fi
  for required in \
    'git:github.com/Attamusc/pi-workflows@193c9edf7f2104704877588cf40c4460b45c7e48' \
    'trusted in-process' \
    'Dynamic source alone' \
    'Node 24' \
    'is the original tool-free automatic validator:' \
    '`atta-investigate` is additionally automatic-eligible only after native exact-source' \
    'Eleven saved workflows are managed' \
    'Pi-only workflow guard' \
    'never emitted into discovery' \
    '`diagnose-and-fix` | deferred' \
    '`portability-phase` | deferred' \
    'audit and reconstruction' \
    'fresh terminal'; do
    grep -Fq "$required" "$workflows" || fail "pi-workflows documentation is missing: $required"
  done
  ! grep -Eiq 'saved workflows? (is|are) sandboxed|resume execution' "$workflows" || \
    fail "pi-workflows documentation overclaims sandboxing or execution resume"

  printf 'ok: supported-platform and local-ownership documentation\n'
}

ci_contract_matches() {
  local workflow=$1

  jq -e '
    (keys | sort) == ["concurrency", "jobs", "name", "on", "permissions"] and
    .name == "Portability contracts" and
    (.on | keys | sort) == ["pull_request", "push", "workflow_dispatch"] and
    .on.pull_request == {} and
    .on.push == {"branches": ["main"]} and
    .on.workflow_dispatch == {} and
    .permissions == {"contents": "read"} and
    .concurrency == {
      "group": "portability-${{ github.ref }}",
      "cancel-in-progress": true
    } and
    (.jobs | keys) == ["check"] and
    (.jobs.check | keys | sort) == ["name", "runs-on", "steps", "timeout-minutes"] and
    .jobs.check.name == "Check repository contracts" and
    .jobs.check["runs-on"] == "ubuntu-latest" and
    .jobs.check["timeout-minutes"] == 10 and
    (.jobs.check.steps | length) == 3 and
    .jobs.check.steps[0] == {
      "name": "Check out repository",
      "uses": "actions/checkout@11d5960a326750d5838078e36cf38b85af677262"
    } and
    .jobs.check.steps[1].name == "Install checker dependencies" and
    (.jobs.check.steps[1].run | split("\n")) == [
      "sudo apt-get update",
      "sudo apt-get install --yes zsh",
      "sh -c \"$(curl -fsLS https://get.chezmoi.io)\" -- -b \"$HOME/.local/bin\"",
      "echo \"$HOME/.local/bin\" >>\"$GITHUB_PATH\""
    ] and
    .jobs.check.steps[2] == {
      "name": "Check portability contracts",
      "run": "scripts/check-portability.sh"
    }
  ' "$workflow" >/dev/null
}

check_ci_contract() {
  local workflow="$PUBLIC_SOURCE/.github/workflows/portability.yml"
  local probe="$WORK/portability-ci-probe.json"

  [[ -f "$workflow" ]] || fail "missing focused portability CI workflow"
  ci_contract_matches "$workflow" || fail "focused portability CI structure violates its exact contract"

  jq '.on.pull_request_target = {}' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits pull_request_target"
  jq '.permissions.issues = "write"' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits write permissions"
  jq 'del(.jobs.check["timeout-minutes"])' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits a missing timeout"
  jq '.concurrency["cancel-in-progress"] = false' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits disabled cancellation"
  jq '.jobs.check.steps[2].run = "# scripts/check-portability.sh"' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract accepts a commented-out checker"
  jq '.jobs.check.steps[2].run = "bash ./install.sh"' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits bootstrap execution"
  jq '.jobs.check.steps[2].run = "chezmoi --source . apply"' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits alternate apply syntax"

  printf 'ok: focused portability CI contract\n'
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
  ! grep -Fq 'sha256''sum' "$PUBLIC_SOURCE/scripts/check-portability.sh" || \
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

check_pi_install_contract() {
  local hook=.chezmoiscripts/run_onchange_after_25-install-pi.sh.tmpl
  local script="$WORK/native-pi.sh" target os arch distro release asset
  for target in 'linux amd64 fedora 44 linux-x64' 'darwin arm64 - - darwin-arm64' 'darwin amd64 - - darwin-x64'; do
    read -r os arch distro release asset <<< "$target"
    render_source_template "$os" "$arch" "${distro#-}" "${release#-}" "$hook" "$script"
    bash -n "$script"
    python3 "$PUBLIC_SOURCE/tests/portability/test-pi-install.py" "$script" "$asset"
  done
  printf 'ok: standalone Pi installer contract (Fedora x64, macOS arm64 and x64)\n'
}

check_workstation_readiness_contract() {
  mkdir -p "$WORK/readiness-home" "$WORK/readiness-tmp"
  (
    cd "$PUBLIC_SOURCE"
    HOME="$WORK/readiness-home" TMPDIR="$WORK/readiness-tmp" \
      python3 -I -S -B -m unittest discover -s tests -p 'test_workstation_readiness.py'
  )
  printf 'ok: filesystem-only readiness contract fixtures\n'
}

check_json_files "$PUBLIC_SOURCE" 'public source'
check_workstation_readiness_contract
check_user_paths
"$ROOT/tests/portability/test-protected-local-state.sh" "$ROOT"

mkdir -p "$WORK/home" "$WORK/cache" "$WORK/config" "$WORK/data"
HOME="$WORK/home" \
XDG_CACHE_HOME="$WORK/cache" \
XDG_CONFIG_HOME="$WORK/config" \
XDG_DATA_HOME="$WORK/data" \
  chezmoi \
    --source "$PUBLIC_SOURCE" \
    --destination "$WORK/home" \
    --cache "$WORK/cache/chezmoi" \
    --no-tty \
    --refresh-externals=never \
    execute-template --init --file "$PUBLIC_SOURCE/.chezmoi.toml.tmpl" \
    >"$WORK/config/chezmoi.toml"

check_bootstrap_contract
check_mise_contract
check_bob_contract
check_pi_install_contract
check_neovim_contract
check_shell_contract
python3 "$ROOT/tests/portability/test-zsh-bob-completion.py"
check_agent_contract
check_machine_local_rendering
check_terminal_host_contract
check_pi_lsp_runtime_contract
check_documentation_contract
check_ci_contract
rm -- "$PUBLIC_SOURCE/.chezmoi.toml.tmpl"
check_merge_json_fixtures
check_package_manifests
render_platform darwin arm64 ''
render_platform linux amd64 fedora
mkdir -p "$PUBLIC_SOURCE/.data-private"
printf '%s\n' personal >"$PUBLIC_SOURCE/.data-private/workstation-profile"
render_platform darwin arm64 '' personal
render_platform linux amd64 fedora personal
rm -- "$PUBLIC_SOURCE/.data-private/workstation-profile"
check_darwin_shell_startup
check_fedora_shell_startup

printf 'ok: portability checks passed\n'
