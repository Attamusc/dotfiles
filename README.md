# Dotfiles

Shared terminal configuration for macOS and Fedora 44, managed with
[chezmoi](https://www.chezmoi.io/).

The repository keeps the same shell, editor, version-control, and Pi workflow
on both systems. Package versions and install paths may differ by platform.
GUI applications and desktop-environment configuration are not part of the
shared contract.

## Supported platforms

- macOS on Apple silicon or Intel (the private Blood CLIs `pi-session` and `surely` require macOS 15+ on Apple silicon; no Intel builds)
- Fedora 44 on x86_64

Other Linux distributions, older Fedora releases, Windows bootstrap,
Codespaces, and Linuxbrew are unsupported. Bootstrap stops before applying
files on an unsupported platform.

New Pi workflows target [Rex only](docs/adr/0011-rex-only-workstation.md).
Both macOS and Fedora 44 use Rex. Fedora is a local workstation and a
Rex Server host for the Mac. The [cutover](docs/rex-cutover.md) no longer
provisions Herdr or its Pi integration. Existing sessions
remain with their [native host](docs/adr/0009-rex-primary-pi-terminal-on-macos.md).
tmux is an interactive terminal tool, not an agent fallback.

## Before bootstrap

Install Rex separately on both hosts. Open a native Rex terminal on macOS.
On Fedora, keep the existing Rex Server installation and connection if already
configured. For a new machine see the [Fedora setup and verification steps](docs/rex-cutover.md#4-fedora-workstation-and-rex-server).
Check `command -v rex` on each machine. Bootstrap deploys the shared Lua
configuration, not the Rex binary, server service, credentials or Mac host entry.

The `Attamusc/pi-lsp` repository is private. Authenticate Git and GitHub CLI
before running the dotfiles installer on a new host, using an account that can
clone the repository.

```sh
gh auth login
gh auth setup-git
gh auth status --hostname github.com
```

Install both Git and `gh` manually first when the new host lacks them. Fedora
can use `sudo dnf install gh git`. On macOS, install the Command Line Tools for
Git (`xcode-select --install`) and install `gh` through Homebrew when available
or GitHub's supported binary distribution. The bootstrap deliberately fails
rather than embedding or prompting for a token.

## Bootstrap

Setting up a new Mac? Start with the [personal Mac guide](docs/personal-macos-bootstrap.md)
for prerequisites, personal AI providers and local and remote smoke checks.
The installer provisions standalone Pi on fresh Macs and Fedora.

Clone the repository and enter it. For a personal machine, select the local
profile before the first install:

```sh
mkdir -p .data-private
printf '%s\n' personal > .data-private/workstation-profile
```

Then run:

```sh
./install.sh
```

Both profiles use the same shared tools, including OpenCode. The `personal`
profile skips the shared Copilot work MCP config and, on macOS, the Datadog tap,
Pup, and Datadog skills. Without a selector, `work` preserves the previous
behavior. The selection is independent of the OS and stays off Git.

`install.sh` verifies the platform, bootstraps chezmoi, and runs the ordered
lifecycle:

1. Install Homebrew when it is missing on macOS.
2. Install native packages from `packages/Brewfile` or `packages/fedora.txt`.
   Work Macs also use `packages/Brewfile.work`. Personal Macs use
   `packages/Brewfile.personal` alongside the shared manifest. Sign in to
   Setapp to install CleanShot X separately.
3. Configure Fedora's login shell and install TPM.
4. Apply managed files.
5. Install the mise-managed language toolchain and Spin.
6. Activate Bob's stable Neovim and install the pinned standalone Pi release.
7. Reconcile pinned Pi packages independently of the terminal host.

Package-manager, download, checksum, and command-verification failures stop the
responsible stage. Re-running `./install.sh` resumes the idempotent stages.

### Optional Fedora keyboard remap

The `keyd` config makes Caps Lock send Escape on tap and act as Ctrl when
held with another key. Chezmoi manages `~/.config/keyd/default.conf`; it does
not install the package or change system keyboard settings during bootstrap.

On a Fedora workstation with `keyd` available in DNF, run:

```sh
sudo dnf install keyd
chezmoi apply --exclude=scripts --refresh-externals=never --error-on-conflict ~/.config/keyd
keyd check ~/.config/keyd/default.conf
sudo install -m 0644 ~/.config/keyd/default.conf /etc/keyd/default.conf
sudo systemctl enable --now keyd.service
```

The `install` command replaces `/etc/keyd/default.conf`; check for existing
mappings first. After copying a later config update, run `sudo keyd reload`.
To disable the remap, run `sudo systemctl disable --now keyd.service`.

## Shared command baseline

The shared workflow includes:

- Shell: `zsh`, Sheldon, Starship, zoxide
- Core CLI: bat, eza, fd, fzf, ripgrep, jq, just, tree, curl, wget, Spin
- Terminal/editor: Rex, tmux, TPM, Bob-managed Neovim, Helix
- Version control: Git, gh, jj, delta, tig, ghq, git-filter-repo, lazygit, jjui
- Agents: Pi, OpenCode, Copilot CLI
- Runtime: mise-managed Go, Node, npm, npx, Rust, Cargo, and rustc
- Remote shell: mosh

### Project launchers

In Rex, **Ctrl+B, then F** opens or switches to a checkout, **Ctrl+B, then P**
opens the Spin picker, and **Ctrl+B, then O** starts a workspace. See the
[Rex workstation guide](docs/rex-workstation-pilot.md) for layouts and shortcuts.

### Package authority

| Capability | macOS | Fedora 44 |
|---|---|---|
| Pi terminal host | Rex app (separate install) | Rex CLI and Server (separate install) |
| Native terminal tools | Homebrew | DNF |
| Go, Node, and Rust | mise | mise |
| Blood 0.0.19 | SHA-256-pinned kit on Apple silicon, Xcode Command Line Tools | SHA-256-pinned kit, DNF clang/lld/make |
| Spin | mise Go backend | mise Go backend |
| Fedora package gaps | — | mise/Aqua |
| Pi | Checksum-pinned standalone release at `~/.local/bin/pi` on new Macs | Checksum-pinned standalone release at the same path |
| OpenCode V2 | Homebrew `anomalyco/tap/opencode-v2` | mise npm `@opencode/cli@2.4.0` |
| Copilot CLI | Homebrew cask | mise npm backend |
| Datadog Pup CLI and product skills | Work profile only: Homebrew + `~/.agents/skills/` | — |
| Neovim | Bob stable | Bob stable |
| Neovim parser toolchain | Xcode compiler + Homebrew tree-sitter CLI | DNF GCC + tree-sitter CLI |

The [Pi install hook](.chezmoiscripts/run_onchange_after_25-install-pi.sh.tmpl)
pins the [official release](https://github.com/earendil-works/pi/releases)
and SHA-256 for each architecture. Update the version and all three digests
and reapply to upgrade managed installs. Previous versions remain on disk.
Existing manual Mac executables at `~/.local/bin/pi` stay user-managed;
verify and update those separately. Pi extension package pins are
separate and reconcile through the per-package setup hook.

The shared mise configuration sets `upgrade.auto_prune = false` to disable
removal scheduling by `mise upgrade`. Machine-local settings or environment
variables can override that default. Deferred removals created by earlier
upgrades can still run during ordinary mise commands.
Declare required older versions in machine-owned `~/.config/mise/config.local.toml`
before restoring them. Optional runtimes are not part of the shared auto-install
baseline; see [Machine-local overlays](docs/private-overlays.md) for retention
and default-selection rules.

Bob keeps previously installed Neovim versions as the rollback lane. Removing a
package from a manifest does not uninstall it from an existing host.

## Machine-local configuration

Ignored local files extend the public baseline without publishing work or
machine-specific values:

- `.data-private/` — workstation profile and private Pi/MCP settings
- `.local-skills/` — untracked skills linked into the active skill roots
- `~/.gitconfig.local` — credentials, signing, and work-host Git settings
- `~/.localrc` — shell additions loaded after shared zsh configuration

These files are not synchronized or backed up by this repository. Back them up
separately if they are needed to rebuild a machine. See
[Machine-local overlays](docs/private-overlays.md) for merge semantics and safe
examples.

Specialist packages are also machine-owned: cloud/Kubernetes CLIs, container
engines, additional language toolchains and language servers, QMK, Ollama, and
OCR/media tooling are outside the automatic shared install baseline. Language-server-backed Pi
packages follow the same policy: installing a capability does not guarantee its
server executables. See [ADR-0008](docs/adr/0008-semantic-intelligence-as-a-pi-package.md)
for the standalone LSP package boundary and optional-server decision.

The pinned `pi-lsp` 0.4.0 package supports TypeScript/JavaScript, Rust, Ruby and Go
through one tool (contract v4): definitions, references, hover, workspace symbols,
and explicit diagnostics where the selected backend supports them. Diagnostics
do not run automatically after edits. Go requires the supported Linux gopls profile.
Go and Rust diagnostics are partial native
snapshots, not cargo-check results; Ruby diagnostics are syntax-only and its
references are best-effort.

All server runtimes remain optional and machine-owned. TS/JS need
`typescript-language-server` plus TypeScript. Rust needs the tested standalone
analyzer and a compatible toolchain/rust-src; Ruby needs an absolute Ruby executable
and a dedicated preinstalled gem environment. Ruby's normal Bundler launcher and
workspace add-ons are not used. See the package README for exact versions, setup,
limits, and `PI_LSP_RUST_*` / `PI_LSP_RUBY_*` settings. None are installed by the
shared bootstrap. Slow starts can use `PI_LSP_TIMEOUT_MS=30000 pi` (default
10,000 ms; maximum 120,000 ms).

On work-profile Macs, the official Pup CLI and pinned `dd-docs`, `dd-pup`,
`dd-audit`, and `dd-apm` skills are available to Pi and OpenCode. Use
`pup --read-only` for evidence collection and reviews. Direct Pi and OpenCode
work may create or edit incident notebooks when requested. See the [local Pup
notebook guidance](dot_agents/skills/dd-pup/UPSTREAM.md) for commands and scoped
OAuth setup. Credentials remain in Pup's secure machine-local storage. Personal
Macs and Fedora do not install Pup or its skills and config.

### Claude Code shared todos and status line

`dot_claude/skills/shared-todos` is a Claude Code plugin that serves Pi's todo list for
the current repository, using Pi's task package, store and locks. Claude cannot delete a
todo, or claim or release one that another session holds. The package does not stop it from
updating or closing one, so the skill tells it to ask first. After `claude --continue`,
Claude may be unable to release a claim it made earlier; release it in Pi's `/todos`. The
plugin needs the private package that the `17-install-pi-agent-tasks` hook installs.

`dot_claude/statusline.mjs` shows how much of the 5-hour and weekly Claude limits is left,
when they reset, and how full the context is.

### Claude Code language servers

`dot_claude/skills/language-servers` is a Claude Code plugin that gives it diagnostics
and code navigation for Go, Rust, TypeScript, JavaScript and Python. Claude Code loads
it from `~/.claude/skills/` without a marketplace install.

The `18-install-claude-language-servers` hook installs the pinned servers into
`~/.local/share/claude-lsp/`, separate from Pi's runtimes below. It also adds the
`rust-analyzer` and `rust-src` components to the mise-managed Rust toolchain. A project
pinned to another toolchain still gets diagnostics, but navigating into the standard
library needs `rustup component add rust-src` for that toolchain.

### Optional native LSP setup through chezmoi

Native runtime setup is defined here, not by edits to generated home files:

- `dot_config/pi-lsp/runtimes.json` pins versions, artifact URLs, and SHA-256 hashes.
- `dot_local/bin/executable_pi-lsp-setup` installs verified runtime artifacts on
  explicit invocation; no bootstrap hook invokes it.
- `dot_local/bin/executable_pi-lsp-rust-analyzer.tmpl` selects Rust 1.97.1 only for
  the analyzer and its children, without changing the shell's toolchain choice.
- `dot_config/private_zsh/config/pi-lsp.zsh.tmpl` configures Pi's runtime paths and
  a 30-second LSP deadline through the existing zsh loader.

The setup command requires already-installed Rust 1.97.1, mise-managed Ruby 4.0.1,
`curl`, Python 3, `make`, and a C compiler for the RBS gem. It does not install toolchains
or change their global selection. If needed, provision them explicitly first:

```sh
rustup toolchain install 1.97.1 --profile minimal --no-self-update
mise install ruby@4.0.1
```

Preview and apply only these managed files, then run the opt-in installer:

```sh
chezmoi diff --exclude=scripts ~/.config/pi-lsp \
  ~/.config/zsh/config/pi-lsp.zsh ~/.local/bin/pi-lsp-rust-analyzer ~/.local/bin/pi-lsp-setup
chezmoi apply --exclude=scripts ~/.config/pi-lsp \
  ~/.config/zsh/config/pi-lsp.zsh ~/.local/bin/pi-lsp-rust-analyzer ~/.local/bin/pi-lsp-setup
pi-lsp-setup
```

Artifacts are stored in versioned directories under `~/.local/share/pi-lsp/`.
The installer verifies downloads before use, isolates Ruby gems from project and
user Bundler state, and verifies installed files on reruns. It refuses corrupt or
unowned existing targets rather than overwriting them. A pin change that retains
the same version-directory name also requires moving that directory aside
explicitly before rerunning setup. Source changes belong in this repository;
installed artifacts are outputs, not configuration to edit.

Open a fresh shell and start a new Pi process after setup. `/reload` refreshes
extensions but cannot import environment changes into an existing process.
Neither the global Ruby gem set nor the ordinary Rust default is changed.

## Codespaces

The Herdr helper is retired. The [Rex transport pilot](docs/rex-workstation-pilot.md#codespaces-transport-accepted-app-health-out-of-scope) documents what was verified, not a replacement launcher. Do not apply workstation dotfiles inside a Codespace.

## Reload Pi in the current session

Run `/reload` in the Pi session you want to update. If a change requires a
restart, finish or save your work and restart that session individually.
On macOS, [Rex Pi inventory](dot_local/bin/executable_rex-pi-inventory) is
read-only. It cannot tell you whether another session has an unsent draft.

The [Rex cutover](docs/rex-cutover.md) retires `/reload-all` and `pi-restart-all`
on both platforms. Review the four retired files in `.chezmoiremove` before
applying, especially if you customized your installed copies. Running Pi
sessions keep already-loaded extensions until you reload or restart them.

## Preview and apply

Run the non-mutating repository contract check first:

```sh
scripts/check-portability.sh
```

For a focused check, run `scripts/check-portability.sh --list` and pass one
name, for example `scripts/check-portability.sh packages`. Each contract uses
an isolated public source. Run the command without arguments for the complete
CI suite, including both platforms and fresh shell startup. After changing
the runner, use `python3 -B tests/portability/test-contract-selection.py`
to compare focused and aggregate output and check failure handling.

Then inspect managed host changes:

```sh
chezmoi status
chezmoi diff
```

Apply only after reviewing the diff:

```sh
chezmoi apply
```

The portability check renders isolated macOS and Fedora configurations. It does
not install packages or apply home-directory state. Negative tests run only in
temporary repositories, and protected ignored state is compared before and
after mutation-capable phases.

## Blood CLI development

The Blood installer checks the release archive before unpacking the complete kit
under `~/.local/share/blood-kit` and links `~/.local/bin/blood` to its launcher.
Use `install-blood --verify` to check the active link and local file checksums.
Use the managed installer rather than `blood update`. On Fedora, native builds
need Clang 16+ and LLD. On macOS install Xcode Command Line Tools. Intel Macs
do not get the compiler. An existing unmanaged `blood` command at the target
is not replaced.

## Pi verification and workflows

On Fedora 44 x86-64 and Apple silicon Macs, the private release installers for `pi-session` and `surely` require `gh` access to both repositories on first install and upgrades. They verify version-specific checksums before activation. See [Surely capture](docs/pi-verification.md#receipt-pilot).

The managed Phase 1 verification bundle provides five shared actions for scoped
verification, project check definitions, maintenance, impact analysis, and live
CLI control. See [Pi verification bundle](docs/pi-verification.md) for action
selection, evidence semantics, privacy, ownership, unsupported capabilities,
and provenance.

The exact `pi-workflows` package pin and all ten saved workflow dispositions are
documented in [Pi workflows](docs/pi-workflows.md). The pin remains unapplied
until independent gates pass; activation and live smoke are user-only steps.

## Observational workstation readiness

From this repository, run the filesystem-only report without installing a helper:

```sh
python3 -I -S -B scripts/workstation-readiness.py
python3 -I -S -B scripts/workstation-readiness.py --json
```

It checks executable candidates and supported-platform metadata without running
commands, reading private settings, or changing files. Exit 0 means the required
observations are clear; exit 1 means missing/unsupported; exit 2 means inconclusive
or an input/internal error. Optional LSP gaps do not fail the baseline.

Presence does not prove compatible versions, configured pins, authentication,
package activation, server readiness, or working editors and terminal hosts. Those checks remain
manual. See [the readiness contract](docs/workstation-readiness-contract.md) for
privacy boundaries, fixed output fields, and limits. Isolated Python startup
ignores environment/site hooks; a trusted interpreter remains a prerequisite.

## Focused smoke checks

After apply, open a fresh terminal or reconnect over SSH, then run these in that
new login shell:

```sh
command -v rex nvim hx pi opencode copilot gh jj just tv mosh spin go cargo rustc node npm npx
command -v nvim
nvim --headless '+qa'
pi list
gh auth status --hostname github.com
if [[ $(uname -s) == Darwin ]]; then command -v pup; fi
```

Start Pi in a native Rex terminal on each host and open a real child. On Fedora,
verify local use first, then reconnect from the Mac to the same session and
conversation. Run the [Fedora smoke checks](docs/fedora-smoke-checks.html);
static portability checks do not test terminal lifecycles.

## Rollback

Configuration rollback is version-control-based: revert the relevant commit and
review `chezmoi diff` before applying it. Do not keep fallback package entries or
runtime compatibility shims in the public configuration.

For Neovim, select a previous Bob-managed version with `bob use <version>`.
Package removal and credential changes remain explicit manual operations.
