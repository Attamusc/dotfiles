# Surely capture (opt-in)

Only for an explicit pilot using the standalone binary and its matching trusted
`capture.bash`. For the local v0.2.0 pilot, use the pair under
`~/.local/share/surely/v0.2.0/` after verifying both pins via the managed
`~/.local/bin/install-surely --verify` command (do not perform a new installation without approval). Do not fetch, install, grant trust, source scripts from the target,
or assume a binary on PATH supports capture. If unavailable, mark the requested
capture unsupported. Never omit required checks to make a packet green.

1. Apply the canonical definition validator, blast-radius analysis and closed
   manifest first. Require a complete match against `"$bin" plan "$root" "$spec"
   "$base" "$versions"`: every ID, argv, expected exit and timeout. Only use
   audited foreground external leaf commands with no nested tool activity,
   no caller cleanup, no sensitive output and no persistent effects. Shell
   interpreters running strings, opaque wrappers, credentialed checks, arbitrary
   untrusted code and background jobs are outside this pilot.
2. Use absolute paths to an isolated public export (never a live checkout),
   selected definition, freshly measured versions JSON, trusted binary and
   adapter, and a **new** capture directory under a private parent outside
   the export. Use a full base commit and a stable, trusted, absolute PATH.
   Keep the toolchain fixed; remeasure at the end. Stop if it changed.
3. Preflight with `control-cli`. Only Pi bash + command-safety owns the live
   shell here. Declare every literal command and its effects separately,
   including capture creation. Require authorization for the underlying
   commands as if run directly. Never use the adapter to bypass a refusal.
   The host must bound the whole foreground shell by the shortest required
   check timeout; the adapter only measures elapsed time. Stop if host policy
   cannot enforce the bound or inspect the underlying commands.
4. Run a dedicated Bash session with the following shape. These are examples
   for the synthetic demo only. Supply individually authorized literal argv,
   never evaluate or generate commands from plan JSON, Markdown or history.

```bash
source "$adapter" &&
surely_begin "$bin" "$root" "$spec" "$base" "$versions" "$capture" &&
surely_leaf CHECK-1 python3 test.py &&
surely_leaf CHECK-2 grep forbidden test.py &&
surely_finish
```

5. Require host exit evidence, packet JSON and replay via
   `"$bin" packet "$root" "$spec" "$base" "$versions" "$capture"`.
   The replay must match byte for byte. Verify coverage, actual argv,
   duration and exit in `run.json` against the manifest. Logs contain only
   a combined output digest, not an excerpt. If a check needs text or a
   cleanup observation, obtain that separately through its existing owner.
   No valid receipt on timeout, cancellation, missing capture or unknown
   nesting. Discard partial attempts from consideration and retry only in
   a fresh directory. Never patch a receipt after edits.
6. Preserve actual failures. Exit 0 indicates current evidence only, exit 1
   indicates gaps or failures, and exit 2 rejects the capture. Reconcile
   missing, stale and failed entries in the ordinary results and limitations.
   Keep independent review separate. Render and validate the canonical
   verification report; neither Surely's packet nor its Markdown receipt
   replaces it. Keep private captures only as long as the task requires.
