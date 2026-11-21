# Pi in Herdr App on GitHub Codespaces

Keep the normal dotfiles bootstrap and GitHub's automatic dotfiles install out
of this workflow. The helper is installed **locally**, not in the Codespace.
It accepts any named GitHub Codespace and an explicit remote checkout path; it
has no defaults for a repository, branch, organization, or account.

## Connect

1. Create or resume the Codespace in GitHub. If a prebuild is available, choose
   it there. Wait until the Codespace is `Available`; find its exact name with
   `gh codespace list` (not the display name).
2. Open Herdr App locally. The helper needs Python 3, OpenSSH, `gh` signed in
   with the `codespace` scope, and `herdr-core` and `herdr-app` on `PATH`. The
   pilot used GitHub CLI 2.102.0, Core 0.1.23, and App 0.1.18.
3. Run this locally, substituting your Codespace name and remote checkout:

   ```sh
   herdr-codespace connect <codespace-name> --cwd /workspaces/<checkout>
   ```

4. In the remote Pi tab, use `/login` and `/model` for an approved provider if
   needed. Sign in there yourself. Nothing copies a token, local Pi settings,
   sessions, extensions, or other configuration from the Mac.

`connect` uses the GitHub CLI's SSH tunnel, with a separate SSH configuration
and trust-on-first-use known-hosts file under
`~/.local/state/herdr-codespace/<codespace-name>/`. A changed SSH host key is
an error. If you have verified that the key change is expected, run
`ssh-keygen -R <machine-label> -f <known-hosts-file>` using the label and path in
the error, then retry. The helper does not edit your regular SSH configuration
or enable agent forwarding. `gh` may create its usual Codespaces SSH key if
one does not exist.

The command registers a regular Core machine (the App hides `--temp`
registrations). It authorizes Core's native remote install if Core is missing
or incompatible, and verifies the SHA-256 of the pinned Pi 1.3.0 binary
release before staging it. Linux x86-64 and ARM64 are supported by the pins; the
pilot used x86-64. Pi uses the remote user's
`~/.local/share/herdr-codespace/profile` for local-to-that-Codespace settings,
login, and sessions. Pi still reads repository instructions; its project trust
and extension flags are not a sandbox. No remote system packages, shell setup,
or full dotfiles are installed.

Run `connect` again with the same checkout path to select the matching space
and live Pi tab. If Pi is no longer running, the helper starts a new Pi tab in
that space without closing the old one. The JSON result identifies the Core
machine, App space, terminal, and resolved remote checkout; `reused` describes
the space. Success means the App accepted the request, not that Pi has
authenticated or completed a turn.

## Disconnect before stopping

```sh
herdr-codespace disconnect <codespace-name>
```

This forgets the helper's machine registration, not its remote terminals,
Pi profile, SSH host key, or working tree. Close or preserve work as appropriate
before stopping or deleting the Codespace in GitHub. While registered, Core
can retry lost SSH connections and GitHub CLI can wake a stopped Codespace.
The helper checks `Available` before connecting, but that cannot prevent a
state change between the check and SSH. There is no provisioner, watchdog,
automatic stop, or delete command. If `connect` fails after registering Core,
use `disconnect` when you no longer want it to reconnect.

Run the local CLI fixtures with `python3 tests/herdr/test-codespace.py`. They do
not create, connect to, or stop a real Codespace.
