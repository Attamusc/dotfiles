#!/usr/bin/env bash

set -euo pipefail

ROOT=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
BASELINE="$ROOT/tests/portability/known-user-paths.txt"
MERGE_JSON_FIXTURES="$ROOT/tests/portability/fixtures/merge-json"

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

contracts=(inputs bootstrap tools agents integrations docs packages platforms)
if (( $# > 1 )); then
  fail "usage: scripts/check-portability.sh [--list|CONTRACT]"
fi
if (( $# )); then
  if [[ $1 == --list ]]; then
    printf '%s\n' "${contracts[@]}"
    exit 0
  fi
  selected=
  for name in "${contracts[@]}"; do
    if [[ $1 == "$name" ]]; then selected=$name; break; fi
  done
  [[ -n $selected ]] || fail "unknown portability contract; use --list"
  contracts=("$selected")
fi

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

for contract in "${contracts[@]}"; do
  if [[ $contract != inputs && ! -f "$WORK/config/chezmoi.toml" ]]; then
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
  fi
  if [[ $contract == packages || $contract == platforms ]]; then
    rm -f -- "$PUBLIC_SOURCE/.chezmoi.toml.tmpl"
  fi
  source "$ROOT/scripts/portability/$contract.sh"
done

if (( $# )); then
  printf 'ok: portability contract passed: %s\n' "$1"
else
  printf 'ok: portability checks passed\n'
fi
