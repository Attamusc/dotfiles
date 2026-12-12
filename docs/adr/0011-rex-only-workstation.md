# ADR-0011: Rex is the only target for Pi workstation workflows

**Status:** Accepted
**Date:** 2026-12-12
**Amends:** [ADR-0009](0009-rex-primary-pi-terminal-on-macos.md) (host support policy)
**Related:** [ADR-0007](0007-herdr-managed-pi-integration.md), [Rex workstation pilot](../rex-workstation-pilot.md)

Build new Pi workstation workflows for **Rex only**. We are moving from two supported terminal hosts to one. New features do not need a Herdr implementation. Keeping both as permanent targets would require separate implementations and verification for pane focus, session identity, agent lifecycle, and cleanup.

Rex owns its sessions, tabs, panes, and agent processes. Use its native controls for visible Pi children, interactive collaboration, workspace pickers, and review handoffs. If Rex lacks a required capability, report the gap. Do not silently reroute work to Herdr or tmux, or build a second lifecycle manager.

## Migration boundary

The target is Rex-only; the rollout is incomplete. [ADR-0009](0009-rex-primary-pi-terminal-on-macos.md) still governs host detection and ownership during migration. Existing Herdr sessions stay in Herdr, with [ADR-0007](0007-herdr-managed-pi-integration.md) governing their Pi integration. Do not force a global backend to make an existing session appear to run in Rex.

Retire the remaining Herdr bootstrap and fleet controls only after verifying their replacements on the affected hosts. In particular, the macOS pilot did not establish Fedora readiness. Verify fresh startup, a real Pi child, detach and reattach, and targeted reload and restart without disturbing unrelated sessions before removing those paths.
