#!/usr/bin/env python3
"""Verify Bob completion keeps the startup selection across PATH and fpath changes."""

import contextlib
import fcntl
import os
from pathlib import Path
import pty
import select
import shutil
import signal
import struct
import subprocess
import tempfile
import termios
import time


CONFIG = Path(__file__).resolve().parents[2] / 'dot_config/private_zsh/config/zz-bob.zsh'
RC = r'''
bindkey -e
fpath=("$HOME/completions" $fpath)
autoload -Uz compinit
compinit -C
source "$BOB_FIXTURE_CONFIG"
[[ $path[1] == "$HOME/.local/share/bob/nvim-bin" && $BOB_CONFIG == "$HOME/.config/bob/config.toml" ]] || exit 7
fixture_switch_paths() {
    path=("$HOME/replacement" /usr/bin /bin)
    fpath=("$HOME/replacement" $fpath)
}
fixture_report() { zle -M "RESULT|$BUFFER|"; }
zle -N fixture_switch_paths
zle -N fixture_report
bindkey '^X^P' fixture_switch_paths
bindkey '^X^B' fixture_report
PROMPT='bob fixture> '
'''


def generator(path, name):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f'''#!/bin/sh
[ "$*" = 'complete zsh' ] || exit 2
printf '%s\\n' '{name}' >> "$HOME/calls"
printf '%s\\n' '_bob() {{ compadd -- fixture-{name}; }}' 'compdef _bob bob'
''')
    path.chmod(0o700)


def check_completion(layout):
    with tempfile.TemporaryDirectory() as directory:
        home = Path(directory)
        (home / '.zshrc').write_text(RC)
        bob_cellar = home / 'Cellar/bob'
        keg = bob_cellar / ('scratch/local' if layout == 'nested' else '4.2.0')
        installed = home / 'bin/bob' if layout == 'standalone' else keg / 'bin/bob'
        generator(installed, 'startup')
        generator(home / 'replacement/bob', 'replacement')
        (home / 'replacement/_bob').write_text('#compdef bob\ncompadd -- fixture-shadow\n')
        (home / 'completions').mkdir()
        if layout != 'standalone':
            owner = bob_cellar / '4.1.0' if layout == 'mismatched' else keg
            completion = owner / 'share/zsh/site-functions/_bob'
            completion.parent.mkdir(parents=True)
            completion.write_text('''#compdef bob
_bob() { compadd -- fixture-packaged; }
if [[ $funcstack[1] == _bob ]]; then
    _bob "$@"
else
    compdef _bob bob
fi
''')
            (home / 'completions/_bob').symlink_to(completion)
        calls = home / 'calls'
        zsh = shutil.which('zsh')
        assert zsh, 'requires zsh'
        env = {
            'HOME': directory, 'ZDOTDIR': directory, 'TERM': 'xterm-256color', 'LC_ALL': 'en_US.UTF-8',
            'PATH': f'{installed.parent}:/usr/bin:/bin', 'HOMEBREW_CELLAR': str(home / 'Cellar'),
            'BOB_FIXTURE_CONFIG': str(CONFIG),
        }
        # Warm compinit's normal dump; the next shell must still resolve the registered function's file.
        subprocess.run([zsh, '-dfc', 'fpath=("$HOME/completions" $fpath); autoload -Uz compinit; compinit -i'],
                       env=env, check=True, timeout=10)
        pid, terminal = pty.fork()
        if pid == 0:
            fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack('HHHH', 30, 120, 0, 0))
            os.execve(zsh, [zsh, '-di'], env)

        def until(markers):
            data = b''
            deadline = time.monotonic() + 10
            while not any(m in data for m in markers) and time.monotonic() < deadline:
                if select.select([terminal], [], [], 0.1)[0]:
                    data += os.read(terminal, 65536)
            return data

        try:
            assert b'\x1b[?2004h' in until([b'\x1b[?2004h']), 'ZLE did not start'
            expected_calls = [] if layout == 'matched' else ['startup']
            invoked = calls.read_text().splitlines() if calls.exists() else []
            assert invoked == expected_calls, (layout, invoked)

            os.write(terminal, b'\x18\x10bob fi\t\x18\x02')
            result = until([b'RESULT|bob fixture-packaged |', b'RESULT|bob fixture-startup |',
                            b'RESULT|bob fixture-shadow |', b'RESULT|bob fixture-replacement |', b'RESULT|bob fi|'])
            expected = b'fixture-packaged' if layout == 'matched' else b'fixture-startup'
            assert b'RESULT|bob ' + expected + b' |' in result, (layout, result)
            invoked = calls.read_text().splitlines() if calls.exists() else []
            assert invoked == expected_calls, (layout, invoked)
        finally:
            with contextlib.suppress(ProcessLookupError):
                os.killpg(pid, signal.SIGKILL)
            os.close(terminal)
            os.waitpid(pid, 0)


os.umask(0o022)
for layout in ('matched', 'nested', 'mismatched', 'standalone'):
    check_completion(layout)
print('ok: Bob completion preserves the startup selection after PATH and fpath changes')
