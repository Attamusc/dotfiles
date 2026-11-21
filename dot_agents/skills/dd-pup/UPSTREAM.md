# Upstream

This skill is vendored from Datadog's agent-skills repository. Keep the
upstream Markdown files byte-identical; local integration belongs in this file
or higher-priority agent instructions.

- Source: https://github.com/datadog-labs/agent-skills
- Path: `dd-pup/`
- Commit: `69cca0e752d3a703d0b16ce7eaeaa787f2f90fd4` (2026-07-23)
- Skill version: `1.0.1`
- License: MIT, © Datadog

## Re-sync

Copy the complete `dd-pup/` directory from the pinned commit, preserve the
root repository `LICENSE` in this directory, and confirm only the expected
upstream update changed `SKILL.md`.

## Local integration

- Chezmoi deploys this skill only on macOS.
- Pi and OpenCode discover it through `~/.agents/skills/`.
- Pup is installed separately through the official `datadog-labs/pack`
  Homebrew tap; agents do not use Pup to install skills.
- The managed config removes the blanket CLI write block. Datadog still
  enforces the active credentials’ permissions; the config is not a notebook-only
  filter. Use `pup --read-only` for evidence collection and review.

## Incident notebooks (Pup 2.0)

When the user requests an incident notebook, use
`pup notebooks create --file notebook.json`. For requested additions to an existing notebook, prefer
`pup notebooks edit <notebook-id> --file cells.json` with an array of cells;
`update` replaces the whole notebook. Verify the result with
`pup --read-only notebooks get <notebook-id>` and return the notebook link.
Use `notebooks search` rather than the pinned skill's old `notebooks list` command.

For evidence-only OAuth setup, use `pup auth login --read-only`. If the
existing OAuth session lacks `notebooks_write`, have the user run
`pup auth login --read-only --extra-scopes notebooks_write` against the intended
site and org. This adds notebook write access to the read scopes without
requesting other default write scopes. Do not log the user in automatically.
