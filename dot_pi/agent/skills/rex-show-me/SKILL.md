---
name: rex-show-me
description: Show the user a diff in jjui, let them explore a change in Neovim, or take them to an existing run or failure in Rex. Use for explicit handoffs like “show me the diff”, “show me the change”, “let me explore it”, and “take me to the run”.
---

# Show me in Rex

Use these routes on request, not automatically when work finishes. The current conversation identifies the checkout, change or run; don't guess a global “last result.” Load the installed `rex` skill and follow `rex __internal skill`. Use the intended Rex server, session and app client, not a Herdr fallback. If a target is ambiguous, ask which one before opening or switching anything. Default to a tab; **beside Pi** means a split anchored to that conversation's exact Rex block.

## Diff → jjui

Resolve the requested revision in the exact checkout. Use `jj --ignore-working-copy log --no-graph -r REV -T 'commit_id ++ "\n"'` to resolve a named revision to one commit for the `jjui -r COMMIT_ID` revset. For current working-copy edits use `@` directly, so jjui can include work that hasn't been snapshotted yet. `jjui` may snapshot on startup and is interactive; it is not a read-only viewer. Don't run any jjui write actions. For a Git-only checkout, report that jjui needs jj; don't initialize jj.

Open `Review · <repo>` in the checkout with `jjui --period 0 -r REVSET CHECKOUT`. Reuse an existing review tab only if its exact checkout and revision are known from this task. Open the diff with `d` only after checking that the newly created block is running jjui and shows the intended revision, with no prompt in the way; otherwise tell the user to press `d`. Don't send keys to a reused tab whose current UI state isn't known.

## Explore → Neovim

Open the live checkout, not the historical revision's contents. Use the relevant file and positive line number if known, and populate quickfix with the other changed files that still exist. Discover paths from the selected change or use the task's verified file list. For stored jj state, `jj --ignore-working-copy diff -r REV -T 'json(path) ++ "\n"'` yields JSON strings, one per path; decode them instead of splitting filenames on whitespace. This can miss unsnapshotted edits, so use known edited files as well. Don't recreate deleted files. Resolve paths inside the checkout and pass absolute filenames as separate argv entries; never interpolate filenames into an Ex command.

For a file plus changes, pass the relevant file first, followed by the other files (deduplicated), as in this shell example:

```sh
nvim -c 'lua local q = {}; for _, p in ipairs(vim.fn.argv()) do q[#q+1] = {filename=p, lnum=1} end; vim.fn.setqflist(q, "r")' \
  -c "$LINE" -- "$FILE" "${OTHER_FILES[@]}"
```

Use the normal Neovim config for the handoff. Omit the line command if unknown. If there is no relevant file, open the checkout with Neovim and don't invent one. Label the tab `Explore · <repo>`.

## Run or failure → existing evidence

Use the exact server/session/block IDs recorded for this run. If the run's pane still exists (even a completed `--keep-open` pane), focus it with `rex focus -s SESSION BLOCK` and show its owning window in the app. Don't create a second tab or rerun the command. If the pane is gone but an existing log was retained as part of the task, open that file read-only with `nvim -R` at the first relevant failure (if known), in a tab labeled `Run log`. For an explicitly requested watchable run, start it with `--keep-open` so its output remains available after exit. If neither remains, say so. Don't scrape unrelated panes or session histories for a replacement.

## Open and show the exact tab

Use absolute tool paths with `--shell=none` when launching. Resolve them on the terminal host; a Neovim version-manager shim may require that host's normal HOME and data directory. For a new tab, `rex window new -s SESSION -c CHECKOUT --shell=none --json LABEL -- PROGRAM ARGS...`; for a split, `rex split -s SESSION -b ANCHOR --split=right -c CHECKOUT --shell=none --json -- PROGRAM ARGS...`. Save the returned block and window IDs. If the split reply doesn't have a window ID, get it from `rex block inspect -s SESSION BLOCK --json`. For a reused pane, also get its owning window by block ID, never by title or tab index.

Confirm the exact app's `session.select` action supports `window_id`, then run `rex -C CLIENT do session.select session_id=SESSION window_id=WINDOW`. This needs Remote Control in that app. Check the Rex session's active window and focused block; don't equate a successful server focus with proof of what the Mac renders. If the client refuses or times out, report that the tab exists but app focus wasn't confirmed; don't retry blindly or switch devices. No new keybindings, session store, pane manager or global focus hook are needed.
