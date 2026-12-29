# Personal Pi Conductor setup

Only the `personal` workstation profile selects Conductor. The default and `work` profiles use the existing delegation package. Do not run the standalone installer as well.

On a personal machine, set the private workstation selector (`.data-private/workstation-profile` containing `personal`) before rendering settings. Check GitHub access to the private Attamusc/pi-conductor repository and ensure mise, Node, npm, Claude Code (`claude`), Antigravity (`agy`) and Rex are available. The normal chezmoi setup reconciles GitHub access in step 30. Step 31 installs the pinned checkout and Claude ACP adapter, then seeds missing files under `~/.config/pi-conductor`. Applying only settings skips setup. If setup fails, fix the dependency and rerun before starting Pi.

Profiles are machine-local. Review the resolved commands in `project-profiles.json` after upgrading or moving tools. Claude requests edit approval; Antigravity uses native permissions and may edit without asking Pi. Sign in and manage trust on each machine. The native role list selects existing definitions; it does not install personal definitions, accounts or approvals. Do not copy state, tokens or trust files across machines.

For a release, update the full Git revision in `.chezmoitemplates/pi-conductor-pin`. The runtime directory name includes that revision and a hash of the machine-independent wrapper. Installed directories are reused, never overwritten. Keep the previous runtime for rollback. Run `bash scripts/check-pi-conductor.sh` and preview settings before applying. Restart Pi and check `/conductor` after setup.
