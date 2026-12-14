# Pi extension audit

## Date: 2026-12-13

**Resume here:** 6 tasks complete; 2 follow-ups need input. Audit closed. Subscription improvements deployed to this machine; LSP permissions and the Television experiment remain inactive. Local plan: `.pi/plans/2026-12-13-pi-extension-audit/plan.md` (ignored). No profile activation, publish, install, account access or private history inspection authorized by this note.

Independent source review: PASS, no blockers for Tuner retirement, tracker wording, six LSP profiles and the offline Television spike. The validator ran extra read-only commands beyond the supplied packet, not an independent test run. Live integration remains unverified.

### Inventory and decisions

18 → **11 installed** on the audited machine (7 local entrypoints + 4 package extensions). Excludes Pi built-ins and skills-only Glimpse. Check `pi list` plus `~/.pi/agent/extensions/`.

- [x] Removed `orca-agent-status`, `orca-prefill`, `orca-titlebar-spinner`, `cost`, `pi-autoresearch` and `pi-nvim`. Removed both sides of the Neovim bridge, not Neovim. Package declarations, portability expectations and Fedora smoke instructions updated locally. Local-only removals are not enforced on other machines.
- **Keep unchanged:** `answer`, `command-safety`, `github-copilot-dynamic`, `session-title`, `pi-interactive-subagents`.

### 1. Finish cleanup

- [x] TODO-7821a6ac: Retired Tuner's Pi entrypoint locally and via `.chezmoiremove`; Spin (`Ctrl+B`, then `P`) replaces it. Standalone CLI remains.
- [x] Corrected `dot_pi/agent/skills/todo-tracker.md`: `todos` is the Pi adapter for `@attamusc/agent-tasks/core`.
- [x] Removed empty runtime directories with `rmdir`; preserved source removal markers.
- [x] `bash scripts/check-portability.sh` passed. At audit time five packages rendered and were installed. Rebasing onto main added Pi Goals to the source manifest and updated the public subagent pin; live configuration was not reapplied. Scoped diff checks passed. Glimpse pinning optional.

### 2. Give `pi-lsp` a fair trial

- [x] TODO-fa44bf69: Rendered scout, worker, maker, evidence, checker and researcher with `lsp` added. Added trusted-workspace navigation guidance; restricted review profiles unchanged. Source only.
- [ ] TODO-3b58c17b: Source and installation now pin `9d26e33` (lazy loading), merged into upstream `main` in [pi-lsp #1](https://github.com/Attamusc/pi-lsp/pull/1). Confirm grants before applying. Test `composeFooterRuntime` lookup from a child and reassess after a few weeks.

### 3. Assess `pi-workflows` before deciding whether to retire it

- [x] TODO-d46853b1: [Assessment of all 11 recipes](pi-workflows-assessment.md). Keep the package for now; consider individual retirements. Codemode alone doesn't replace trust controls, named commands and background completion.

### 4. Television experiment — keep `pi-television` installed

- [x] TODO-c97bc6e2: Local opt-in spike under `.pi/plans/2026-12-13-pi-extension-audit/television/` (ignored). Five offline fixtures and Lua syntax passed. A disposable PTY with Television 0.15.9 returned `note space.txt:2` on Enter and no selection on Escape. Existing `/tv` and Rex bindings unchanged.
- [x] Spike defaults to file references or `path:line`; `--content` is explicit. Native Pi paste or escaped shell preview. No terminal input injection.
- [ ] TODO-6c1b0ead: Follow spike README for an opt-in trial from Pi and shell. Check actual focus, draft preservation, Enter and cancellation before choosing invocation owner or binding.

### 5. Subscription dashboard — committed locally (7ebb69d)

- [x] TODO-cfe33b1e: Read-only reconciliation of the separate agent's shared session cost and dashboard changes. Confirmed list-price attribution separate from recorded zero, unknown prices and Claude/Codex quota handling in source/tests. No live account validation.
- [x] TODO-1852ee73: Standalone `agy usage --json` on demand. Fixture tests cover model groups, missing CLI, failed refresh and malformed output. No live account check. Historical aggregation remains optional; account for forks, resumes and subagents first.
- [x] `cd dot_pi/agent && node --test test/status-footer.test.mjs test/subscription-usage*.test.mjs` passed 54 tests (baseline 46). Targeted chezmoi apply verified byte-for-byte for both extensions, `shared/session-cost.ts` and the tracker documentation. Reload running Pi sessions to pick up the changes.
