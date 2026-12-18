# Set up a personal Mac

Use this for a new Apple silicon or Intel Mac that will run local projects and
connect to an existing Rex workstation. The laptop does not need to run a fleet
server. Keep worker inventory, access rules and private skills on the coordinator.

## 1. Start clean

Set up as a new Mac, not a migration from an employer machine. Choose the
personal account and short username during Setup Assistant. Set the computer
name in System Settings → General → About and check the local hostname in
General → Sharing. Install updates, enable FileVault, save recovery information
and configure a personal backup. Use personal browser and password-manager profiles.

Install [Tailscale](https://tailscale.com/download/mac) and join the personal
tailnet. Install [Rex](https://www.superlogical.com/rex/docs/installation),
including its CLI. In Rex, add the existing coordinator using its verified private
endpoint. Confirm its identity before granting trust. Don't enable sharing with
the entire tailnet or install another server. A direct worker connection is optional.

## 2. Prepare a native local Rex terminal

Run `xcode-select --install` and finish the installer. Install [Homebrew](https://brew.sh/)
using its official instructions. Run its printed `brew shellenv` command in this
shell. On Apple silicon that's `eval "$(/opt/homebrew/bin/brew shellenv)"`.

```sh
xcode-select -p
python3 --version
rex version
brew install gh chezmoi
gh auth login --hostname github.com --git-protocol https --web
gh auth setup-git
gh api user --jq .login
git ls-remote https://github.com/Attamusc/pi-lsp.git HEAD
gh release view v0.1.0 -R Attamusc/agent-tasks --json assets --jq '.assets[].name'
```

Stop if the identity isn't personal, the private extension has no accessible HEAD,
or the task archive `attamusc-agent-tasks-0.1.0.tgz` isn't listed. The task
release follows [the package pin](../dot_pi/agent/extensions/todos/package-pin.json).
Don't borrow an employer token. Full Xcode and GUI automation permissions aren't
required for this baseline.

## 3. Select personal before the first apply

Use the canonical checkout location. If it already exists, inspect it rather
than replacing it. Run each block only after the preceding one succeeds.

```sh
git clone https://github.com/Attamusc/dotfiles.git ~/.local/share/chezmoi
cd ~/.local/share/chezmoi
mkdir -p .data-private/pi/agent
printf '%s\n' personal > .data-private/workstation-profile
git check-ignore .data-private/workstation-profile
```

**Missing selector means work.** Personal excludes the shared work Copilot MCP
file and the Mac Datadog bundle and skills. It does not remove existing software,
change AI providers or exclude the shared Copilot and OpenCode CLIs.

### Choose personal AI providers

For personal GitHub Copilot with access to the configured models, skip this block.
For personal OpenAI Codex and Anthropic accounts, create both ignored files below
on the fresh checkout. The first sets agent families; the second sets the main
session and disables Copilot model discovery. Don't put credentials here.

```sh
printf '%s\n' '{"gpt":"openai-codex","claude":"anthropic"}' \
  > .data-private/pi/agent/model-providers.json
printf '%s\n' '{"defaultProvider":"openai-codex","defaultModel":"gpt-6.2-sol","extensions":["-extensions/github-copilot-dynamic/index.ts"]}' \
  > .data-private/pi/agent/settings.json
```

Check actual model access after login. See [private overlays](private-overlays.md)
for other mappings. Never copy another machine's auth directory or private overlays.

## 4. Install

```sh
cd ~/.local/share/chezmoi &&
  grep -qx personal .data-private/workstation-profile &&
  ./install.sh
```

Review any conflicts, especially an existing `~/.gitconfig` from GitHub CLI.
The Pi setup hook configures the GitHub credential helper in `~/.gitconfig.local`.
Keep signing settings there and enroll a personal key. The installer provisions
standalone Pi before reconciling its extensions. No separate Pi download is needed.
If a stage fails, address that error and rerun the guarded command. Don't bypass
checksum errors or remove an existing installation to silence a conflict.

## 5. Smoke checks and cutover

Open a **fresh local** Rex terminal. Run:

```sh
cd ~/.local/share/chezmoi
python3 -I -S -B scripts/workstation-readiness.py
chezmoi status
git config --get user.email
gh api user --jq .login
git ls-remote https://github.com/Attamusc/pi-lsp.git HEAD
~/.local/bin/pi --version
command -v pi rex nvim jj spin
rex version
jq '.mcpServers | keys' ~/.pi/agent/mcp.json
test ! -e ~/.copilot/mcp-config.json && echo 'No shared Copilot MCP file'
brew list --formula | grep -iE 'datadog|^pup$' || true
```

Expect readiness exit 0, the intended identity, no unexpected drift, an empty
Pi MCP list on a clean profile, no shared Copilot MCP file and no Datadog matches.
Readiness checks presence, not credentials or execution. Verify those separately:

- [ ] Start `pi` locally. Use `/login` for personal providers and `/model` to
  confirm access. Check a small prompt and a visible child in Rex. If a model is
  unavailable, change the private selection rather than using a work account.
- [ ] Open a personal checkout with **Ctrl+B, F**. Edit in Neovim and inspect a
  disposable change in jj. Check signing if used. **Ctrl+B, P** opens Spin.
- [ ] Connect to the coordinator in Rex. Check `hostname` and `whoami`. In a new
  remote terminal run `printf 'before: %s\n' "$$"; sleep 60; printf 'after: %s\n' "$$"`.
  Disconnect the client without closing the session. Reconnect after a minute,
  preferably via a hotspot. Confirm both lines in the same session with the same PID.
- [ ] From the coordinator, verify a bounded read-only job on the intended worker
  using the private fleet instructions. Check the returned hostname and exit status.
- [ ] With the work laptop offline, complete a personal development session.
  Re-clone personal repos; review unpublished changes individually for ownership
  and transfer policy. Leave employer data, certificates and session histories behind.
  Only retire old personal access after verifying the replacement.
