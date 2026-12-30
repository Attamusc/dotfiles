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

check_merge_json_fixtures
check_package_manifests
