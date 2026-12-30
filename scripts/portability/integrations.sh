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

check_terminal_host_contract
check_pi_lsp_runtime_contract
