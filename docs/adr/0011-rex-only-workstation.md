# ADR-0011: Rex is the only target for Pi workstation workflows

**Status:** Accepted
**Date:** 2026-12-12
**Amends:** [ADR-0009](0009-rex-primary-pi-terminal-on-macos.md) (host support policy)
**Related:** [ADR-0007](0007-herdr-managed-pi-integration.md), [Rex workstation pilot](../rex-workstation-pilot.md)

Build new Pi workstation workflows for **Rex only**. We are moving from two supported terminal hosts to one. New features do not need a Herdr implementation. Keeping both as permanent targets would require separate implementations and verification for pane focus, session identity, agent lifecycle, and cleanup.

Rex owns its sessions, tabs, panes, and agent processes. Use its native controls for visible Pi children, interactive collaboration, workspace pickers, and review handoffs. If Rex lacks a required capability, report the gap. Do not silently reroute work to Herdr or tmux, or build a second lifecycle manager.

## Migration boundary

The target is Rex-only; the rollout is incomplete. [ADR-0009](0009-rex-primary-pi-terminal-on-macos.md) still governs host detection and ownership during migration. Existing Herdr sessions stay in Herdr, with [ADR-0007](0007-herdr-managed-pi-integration.md) governing their Pi integration. Do not force a global backend to make an existing session appear to run in Rex.

### Fedora workstation and server — amendment, 2026-12-12

Fedora 44 is both a primary interactive workstation and a persistent Rex Server host driven from the Mac. Use Rex for both roles. Remove Herdr provisioning from the managed bootstrap on both platforms. Keep Rex installation and service ownership separate from dotfiles; a normal apply must not reconfigure a running server or its Mac connection.

This changes the previous sequencing: source retirement does not require a live Fedora cutover first. Before deployment and machine cleanup, verify fresh local startup, a real Pi child, Mac reconnect to the same Fedora session, and current-session reload using the [Fedora checklist](../fedora-smoke-checks.html). Existing sessions and development of the Rex Codespaces replacement are outside this change. Retire the local Herdr Codespaces connector independently; no remote cleanup is implied.

## Fleet controls — amendment, 2026-12-12

Retire bulk Pi reload and restart on both hosts without a replacement. Neither is a cutover requirement. Rex API 31 targets a pane, not the foreground Pi process and conversation at the instant of delivery. A preflight check cannot close that gap. Keep Pi's native `/reload` for the current session and read-only Rex inventory. Restart individual sessions manually when needed. See the [cutover plan](../rex-cutover.md) for the two-pane experiment.
