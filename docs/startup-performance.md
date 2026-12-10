# Zsh startup: packaged Bob completion and Starship

Zsh loads the registered Homebrew completion at startup only if the resolved `bob` executable is in a direct child of Homebrew's `Cellar/bob` and the completion file resolves to the same keg. That path does not run Bob or look up a completion at first Tab. Other layouts and shell wrappers keep the original eager generator. There is no generated-code cache. Starship checks for a Git repository before running the custom Git-branch command and still renders synchronously.

The comparison measured both changes together against `732eac60`. Seven alternating warm pairs per directory followed one warm-up pair. `/bin/zsh -il` ran in a 150-column PTY with the rendered public config, all four configured Sheldon plugins and local tools including Homebrew Bob 4.2.0. No private startup settings were loaded. Input readiness means a typed marker was repainted; full prompt means markers in both Starship prompts appeared. Both milestones improved in all 14 pairs.

| Milestone | Baseline median (range), ms | Candidate median (range), ms | Median wait reduction |
| --- | ---: | ---: | ---: |
| Typed input, jj workspace | 571.1 (559.3–589.5) | 370.0 (363.1–393.2) | 35% |
| Full Starship prompt, jj workspace | 481.9 (472.3–499.8) | 281.0 (275.6–306.0) | 42% |
| Typed input, plain directory | 558.7 (542.9–580.0) | 316.7 (300.6–330.4) | 43% |
| Full Starship prompt, plain directory | 476.1 (457.4–502.8) | 251.2 (245.2–262.3) | 47% |

`tests/portability/test-zsh-bob-completion.py` warms `compinit`'s dump and switches both `PATH` and `fpath` before the first Tab. It checks which completion runs and how many times the generator is called in matching, nested, mismatched and standalone layouts. It passed on system and Homebrew Zsh. Starship output matched byte-for-byte, with no warnings, in plain, Git, colocated jj, nested jj and secondary jj directories. `bash scripts/check-portability.sh` passed, including Darwin and Fedora renders; the timing results are macOS-only.
