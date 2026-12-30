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

check_mise_contract
check_bob_contract
check_pi_install_contract
check_neovim_contract
check_shell_contract
python3 "$ROOT/tests/portability/test-zsh-bob-completion.py"
