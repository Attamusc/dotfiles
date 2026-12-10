export BOB_CONFIG="$HOME/.config/bob/config.toml"
export PATH="$HOME/.local/share/bob/nvim-bin:$PATH"

if (( $+commands[bob] )); then
  # Load the registered completion from the selected Homebrew keg before PATH or fpath can change.
  if (( ! $+aliases[bob] && ! $+galiases[bob] && ! $+functions[bob] )) &&
     [[ -n ${HOMEBREW_CELLAR:-} && ${commands[bob]:A} == */bin/bob &&
        ${commands[bob]:A:h:h:h} == "${HOMEBREW_CELLAR:A}/bob" && ${_comps[bob]} == _bob ]] &&
     builtin autoload -Uz -r _bob &&
     [[ -n ${functions_source[_bob]} &&
        ${functions_source[_bob]:A} == "${commands[bob]:A:h:h}/share/zsh/site-functions/_bob" ]] &&
     builtin autoload -Uz +X "${functions_source[_bob]:A}"; then
    return
  fi
  eval "$(bob complete zsh)"
fi
