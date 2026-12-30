#!/usr/bin/env bash
set -euo pipefail

version=2.75.1
sha256=f7bd1fc238c8d5d21f7f1e9de4b9c81408f45f4b7856e001fa5185b19cf5ef26
stage=$(mktemp -d "${RUNNER_TEMP:?}/chezmoi.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
curl -fsSL --retry 3 -o "$stage/archive" \
  "https://github.com/twpayne/chezmoi/releases/download/v$version/chezmoi_${version}_linux_amd64.tar.gz"
echo "$sha256  $stage/archive" | sha256sum --check
tar -xzf "$stage/archive" -C "$stage" chezmoi
install -Dm755 "$stage/chezmoi" "$HOME/.local/bin/chezmoi"
echo "$HOME/.local/bin" >>"${GITHUB_PATH:?}"
