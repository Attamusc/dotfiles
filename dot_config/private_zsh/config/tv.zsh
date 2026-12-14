# Setup tv (television)
if (( $+commands[tv] )); then
  eval "$(tv init zsh)"
  if [[ $REX_SERVER == unix:///* && $REX_BLOCK == block:* ]]; then
    export PI_TV_REX_SCRIPT="$HOME/.config/rex/television.lua"
    export PI_TV_REX_SHORTCUTS=1
  fi
fi
