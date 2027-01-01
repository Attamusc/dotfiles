# Machine-local overlays

`.data-private/` is gitignored and mirrors selected paths under committed
`.data/`. It holds structured configuration that must remain on one machine,
including work MCP servers and unpublished local Pi resources. Public rendering
must continue to work when the directory is absent.

Nothing in `.data-private/`, `.local-skills/`, `~/.gitconfig.local`, or
`~/.localrc` is synchronized or backed up by this repository. Keep an
independent encrypted backup when these values are required to rebuild a host.

## Workstation profile

Put `personal` or `work` on one line in `.data-private/workstation-profile`.
With no selector, `work` retains the existing setup. An invalid value stops
rendering rather than enabling work integrations.

`personal` keeps the shared packages and leaves the shared Copilot MCP
configuration (Datadog, Kusto, and WorkIQ) unmanaged. On macOS it also skips
the Datadog Homebrew tap and trust grant, Pup, and the Datadog configuration and
skills. The profile does not copy or provision private credentials. Switching
an existing host to `personal` does not uninstall packages, revoke trust, or
remove previously applied files; inspect those separately before removing them.

## Pi settings

Private `packages` and `extensions` append to public arrays in public-first
order. Exact duplicates appear once. Other private top-level scalar values
override public scalars; nested objects are not promised whole-value replacement.
Pi owns `lastChangelogVersion`: rendering preserves the destination's existing
value, or leaves it absent on a fresh install.

```json
{
  "packages": ["/machine/local/pi-package"],
  "extensions": ["/machine/local/extension.ts"]
}
```

To substitute a machine-local build for a public package, use
`packageSourceOverrides` in `.data-private/pi/agent/settings.json` instead of
appending the build to `packages`. Pi treats a local path and a Git URL as
different package identities and would otherwise load both.

```json
{
  "packageSourceOverrides": {
    "git:github.com/example/pi-package@v1.2.3": "./local-packages/pi-package-dev"
  }
}
```

Each key must match a full source string in the merged `packages` array. The
replacement takes that entry's place; the override map isn't passed to Pi.
Relative paths resolve from `~/.pi/agent/`. The local package and its dependencies
must already exist. When the old pin changes, rendering fails until the override
is reviewed or removed. Removing it and applying Pi's settings restores the
managed package selection.

### Pi model providers

`.data/pi/agent/model-providers.json` maps GPT and Claude model families to
providers. Override either family for one machine in
`.data-private/pi/agent/model-providers.json`; agent definitions (including all
Atta phase roles), utility extensions and saved Atta alternative-model selections
render from this map. Visible launches and ordinary saved phases inherit their
agent's configured model rather than forcing a provider.

```json
{
  "gpt": "openai-codex",
  "claude": "anthropic"
}
```

When a machine does not use GitHub Copilot, its private Pi settings should also
set the matching `defaultProvider` and exclude the Copilot discovery extension:

```json
{
  "defaultProvider": "openai-codex",
  "defaultModel": "gpt-6.2-sol",
  "extensions": ["-extensions/github-copilot-dynamic/index.ts"]
}
```

Provider authentication remains in Pi's mode-0600 `auth.json`, not in chezmoi
source data.

The Copilot extension uses Pi's OAuth model IDs before startup selection. It
fetches capabilities in the background and saves only supplemental model
metadata in `copilot-model-metadata.json` in Pi's agent directory. The cache
cannot grant access. A newly authorized model can start with conservative
limits until discovery completes; reselect it or restart to use its full limits.
If Copilot lists a model that Pi's OAuth snapshot omits, use `/login github-copilot`
then `/reload` and check `/model` before relying on a default. `pi update --models`
refreshes the catalog, not that account snapshot.

For supported Copilot models the footer labels usage-based USD estimates `est.`
and keeps recorded charges separate. These are [list prices](https://docs.github.com/en/copilot/reference/copilot-billing/models-and-pricing),
not an invoice or a measure of remaining credits. Rates live in
`dot_pi/agent/extensions/status-footer/state.ts`. Unpriced usage without billing
provenance can display `cost unknown`, including interrupted requests.

### Review runner

Public `reviewer` and `validator` definitions explicitly use Pi and retain the
Claude provider mapping above. To select native Claude for these ordinary role
names on one machine, create `.data-private/pi/agent/review-runner.json`:

```json
{ "runner": "claude" }
```

Set `runner` to `pi` or `claude`. Absent configuration means Pi; invalid
configuration fails rendering rather than falling back. Optional
`"reviewerPermissions": "harness"` with `"runner": "claude"` opts only the
reviewer into Claude's configured permissions and effort. The review-only
instructions are then guidance, not enforced restrictions. Validator remains
restricted; use it when the job depends on the read-only tool allowlist. This selector is
independent of model providers. It also selects the Atta judge and prose-checker.
Both remain restricted even with reviewer harness permissions. Enable these names
only in an approved personal Conductor nativeRoles list. A local execution pilot
can select a staged sibling of the pinned runtime with a 16-hex
`piConductorLocalBuild` suffix in private Pi settings. Remove the suffix to
return to the pinned package; this does not change the installer or trust.
`workflow-reviewer` always uses Pi with the existing reviewer capabilities and
provider mapping. Only `mine-workflows` keeps that Pi-only synthesis role; do not
route history through a different provider implicitly. `deep-review`, `investigate`
and `jungle-book` use the restricted `judge` without Pi overrides. `resume-status`
uses a tool-free Pi scout. Keep the Pi runner guard intact.

Claude review profiles pin runner version `2.1.325` and model `opus`.
Without the reviewer opt-in they pin high thinking and use autonomous,
noninteractive, existing-trust-only profiles with
`dontAsk` permissions, Read/Glob/Grep tools and allowlist, Bash/Edit/Write/Agent
denied, and no MCP by default. Validator selects the trusted `verify-integration`
skill through the existing skill mechanism, applying its methodology within the
evidence-only policy. The parent supplies bounded diffs, resolved todos/contracts,
and test argv/status/output; children inspect source and return findings inline.
They do not run tests, write reports, access todo backends, or delegate.

Generic review launches inherit profile policy without tools/model/skills/thinking/
fork overrides. Pi profiles retain normal tools; an evidence-only prompt is not
hard isolation. Native controls are cooperative CLI policy, not an OS or path
sandbox or proof about global plugins. Rendering tests verify configuration, not
live CLI enforcement or skill loading; deployment must verify those separately.

### Planner model

The planner, worker, evidence, maker, and checker default to GPT-6.2 Sol
through the configured GPT provider. The planner runs at high effort.
Override only its model on one machine in `.data-private/pi/agent/planner.json`:

```json
{
  "model": "gpt-6.2-astra"
}
```

Use a model ID without a provider prefix; the planner still uses the GPT
provider mapping above. This does not change the main assistant, other agents,
effort, or ordinary `/plan` routing. It affects newly spawned planner subagents
unless the spawn explicitly overrides the model; existing sessions are unchanged.
Project-local planner definitions still take precedence over this global one.

Preview and apply only the planner file, without running chezmoi scripts:

```sh
chezmoi diff ~/.pi/agent/agents/planner.md
chezmoi apply --include=files ~/.pi/agent/agents/planner.md
```

The override is gitignored and not synchronized. Machines without it retain
Sol. To end the trial, remove the local file and apply the planner again. Keep
private files mode `0600` where practical.

## MCP settings

MCP maps merge by server key. A private key adds a server or replaces the
complete public server value with the same key. Put machine-local servers in
`.data-private/pi/agent/mcp.json`; chezmoi renders that shared registry into
Pi's native format and OpenCode V2's `mcp.servers` format. Both rendered configs are
mode `0600` because server entries may contain credentials. The template omits
the published `$schema` URL because it still describes V1; native settings are
validated against the V2 loader and release schema instead.

Use Pi's built-in MCP schema for this registry: `enabled: false` disables a
server, `exposure: "direct"` exposes its tools directly, and `timeout` is in
seconds. OpenCode rendering converts that timeout to milliseconds for both
`timeout.catalog` and `timeout.execution`. It inverts `enabled` into `disabled`
and sets `codemode: false` to retain V1's direct MCP tool exposure. HTTP OAuth
uses `callbackUrl` or `callbackPort`; OpenCode receives the corresponding
`redirect_uri`. For a shared HTTP server, put the explicit port in `callbackUrl`
when also setting `callbackPort`; the converter does not add a missing URL port.
It also does not translate Pi's `${NAME}` or `!command` credential interpolation
into OpenCode's syntax. Keep those Pi-only forms out of the shared registry.
Adapter-specific fields such as `directTools`, `disabled`, and
`requestTimeoutMs` are not part of this registry. Put servers intended only for
Pi in `.data-private/pi/agent/mcp-pi-only.json`, using the same `mcpServers`
shape. Pi merges this file after the shared registry; OpenCode does not read it.

Pi loads `builtin:mcp` by default. Do not also configure `pi-mcp-adapter`.
Built-in server management uses `/mcp` or `pi mcp list`; default tool exposure
uses codemode, with tool search available for deferred tools. Existing server
credentials stay in machine-local configuration or the server's own auth store,
not in the public source.

```json
{
  "mcpServers": {
    "private-example": {
      "command": "example-command",
      "env": {
        "API_KEY": "stored-locally"
      }
    }
  }
}
```

Do not put real private values in documentation, fixtures, todo records, session
logs, or commits.

## Optional mise runtimes

Keep optional runtime versions in `~/.config/mise/config.local.toml`, which is
machine-owned rather than synchronized by chezmoi. Bootstrap runs mise from
`$HOME` with `MISE_CONFIG_DIR="$HOME/.config/mise"`, so normal global configuration
loads both the shared `config.toml` and machine-local `config.local.toml`.
For example, an LSP can require Ruby 4.0.1 while the ordinary Ruby default
remains latest:

```toml
[tools]
ruby = ["latest", "4.0.1"]
```

All declared versions are installed; the first entry supplies the ordinary
executable. A `latest` request alone does not retain an older version. Add
optional Ruby, Python, Bun, or Deno here only when needed; none is part of the
shared auto-install baseline. This file is not synchronized or backed up by
the repository.

The shared `[settings.upgrade] auto_prune = false` setting prevents future
upgrades from scheduling removal of replaced versions. It does not cancel
removals already recorded by earlier upgrades: mise can process those receipts
before an ordinary command, including `install` or `settings get`. Declare
required older versions before restoring them. Inspect pending candidates
without processing deferred removals using `mise --dry-run ls --prunable`.
See the [mise upgrade settings](https://mise.jdx.dev/configuration/settings.html#upgrade.auto_prune)
and [multiple-version rules](https://mise.jdx.dev/dev-tools/versions.html#multiple-versions).

## Other local seams

- `.data-private/copilot/settings.json` overrides shared Copilot settings on one
  machine, for example `{ "autoUpdatesChannel": "stable" }`.
- `.local-skills/` links untracked skills into active skill roots.
- `~/.gitconfig.local` owns credentials, signing, and work-host Git settings.
- `~/.localrc` owns private shell configuration.

Use mode `0600` for private files and `0700` for private directories where
practical.
