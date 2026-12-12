# ADR-0009: Rex is the primary Pi terminal on macOS

**Status:** Accepted
**Date:** 2026-12-06
**Amended by:** [ADR-0011](0011-rex-only-workstation.md) (Rex on macOS and Fedora; the Herdr bootstrap below is historical, but existing sessions retain their owner)
**Supersedes:** [ADR-0006](0006-herdr-is-the-sole-supported-multiplexer.md)
**Related:** [ADR-0007](0007-herdr-managed-pi-integration.md), [Rex workstation pilot](../rex-workstation-pilot.md)

The macOS workstation now uses Rex for Pi, workspace pickers, and review handoffs. Keeping Herdr as the only supported host would route native Rex work away from the terminal that owns its panes and sessions. Replacing Herdr everywhere would discard the existing Fedora bootstrap path without equivalent Fedora Rex evidence.

- Rex owns Pi and visible Pi children in a native Rex terminal. Use Rex's CLI and native lifecycle for explicit Rex collaboration; do not route it through Herdr.
- Herdr owns Pi and its children in Herdr terminals and remains the shared bootstrap path, including Fedora. ADR-0007 still governs Herdr's managed Pi integration.
- Keep the pinned `pi-interactive-subagents` package's host detection. Do not force a global backend; an inner Herdr terminal retains precedence over an inherited outer Rex marker. The current pin accepts local Rex API 31 and newer, including API 32.
- Neither host is a silent fallback for the other. Do not restore retired multiplexer paths or add a second lifecycle manager or status reporter. Rollback is version-control-based.

Verify each host separately: launch a real Pi child in native Rex and verify Rex owns its block and lifecycle; in Herdr, verify a real child and detach/reattach. Neither check certifies the other host.
