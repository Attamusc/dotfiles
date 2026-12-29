#!/bin/bash
# Render only public inputs with synthetic profile selectors. Never run the installer.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/src/.data-private" "$tmp/home"
cp -R .data .chezmoitemplates "$tmp/src/"
render() {
  chezmoi -S "$tmp/src" -D "$tmp/home" execute-template < "$1"
}
for profile in default work personal; do
  if [[ $profile != default ]]; then
    echo "$profile" > "$tmp/src/.data-private/workstation-profile"
  fi
  render dot_pi/agent/settings.json.tmpl > "$tmp/settings"
  render .chezmoiscripts/run_onchange_after_31-install-pi-conductor.sh.tmpl > "$tmp/setup"
  bash -n "$tmp/setup"
  if [[ $profile == personal ]]; then
    runtime=$(render .chezmoitemplates/pi-conductor-runtime)
    grep -Fq "target=\"\$base/$runtime\"" "$tmp/setup"
    jq -e --arg target "$tmp/home/.local/share/pi-conductor/$runtime" '
      (.packages | map(select(test("pi-conductor|pi-interactive-subagents"))) == [$target]) and
      (.piConductor.nativeRoles | length == 6)' "$tmp/settings" >/dev/null
    grep -Fq "revision=$(jq -r .revision .chezmoitemplates/pi-conductor-pin)" "$tmp/setup"
  else
    [[ ! -s "$tmp/setup" ]]
    jq -e --slurpfile public .data/pi/agent/settings.json '
      .packages == $public[0].packages and (has("piConductor") | not)' "$tmp/settings" >/dev/null
  fi
  echo "$profile: OK"
done
