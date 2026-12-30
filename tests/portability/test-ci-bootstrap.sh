#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export HOME="$work/home" RUNNER_TEMP="$work" GITHUB_PATH="$work/path"
mkdir -p "$HOME/.local/bin" "$work/stub"
printf 'previous\n' > "$HOME/.local/bin/chezmoi"
cat > "$work/stub/curl" <<'STUB'
#!/usr/bin/env bash
set -eu
while [[ $1 != -o ]]; do shift; done
printf 'incorrect download' > "$2"
STUB
chmod +x "$work/stub/curl"
if PATH="$work/stub:$PATH" bash "$root/.github/scripts/install-chezmoi.sh" >"$work/log" 2>&1; then
  echo "accepted corrupt chezmoi archive" >&2
  exit 1
fi
grep -q 'FAILED' "$work/log"
grep -Fxq previous "$HOME/.local/bin/chezmoi"
test ! -e "$GITHUB_PATH"
test -z "$(find "$work" -name 'chezmoi.*' -print -quit)"
