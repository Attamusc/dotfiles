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

check_bootstrap_contract
