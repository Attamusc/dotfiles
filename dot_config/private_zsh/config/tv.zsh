# Setup tv (television)
if (( $+commands[tv] )); then
  eval "$(tv init zsh)"
  if [[ $REX_SERVER == unix:///* && $REX_BLOCK == block:* ]]; then
    export PI_TV_REX_SCRIPT="$HOME/.config/rex/television.lua"
    export PI_TV_REX_SHORTCUTS=1

    _rex_tv_pick() {
      emulate -L zsh
      local request result file value root=${PWD:A} fd count
      local -A info
      request=$(jq -cn --arg cwd "$PWD" --arg block "$REX_BLOCK" \
        '{channel:"files",cwd:$cwd,block:$block}') || return 1
      result=$(command rex -S "$REX_SERVER" --autostart=false --timeout 3s do \
        -s "$REX_BLOCK" -b "$REX_BLOCK" "$PI_TV_REX_SCRIPT" --json --args "$request") || return 1
      [[ $(jq -r '.status' <<< "$result") == cancelled ]] && return 0
      value=$(jq -er 'select(.status == "selected") | .path |
        select(type == "string" and length > 0 and (test("[\u0000\r\n]") | not))' <<< "$result") || return 1
      [[ $value != /* && /$value/ != */../* ]] || return 1
      if [[ $WIDGET == rex-tv-reference ]]; then
        LBUFFER+=${(q)value}
        return
      fi

      file=${value:A}
      [[ $file == ${root%/}/* && -f $file ]] || return 1
      zmodload zsh/system && zmodload zsh/stat || return 1
      sysopen -r -o nofollow,nonblock -u fd "$file" || return 1
      {
        zstat -H info -f $fd || return 1
        (( (info[mode] & 8#170000) == 8#100000 && info[size] <= 65536 )) || return 1
        value=''
        if (( info[size] )); then
          sysread -i $fd -s 65537 -c count value || return 1
          (( count == info[size] )) || return 1
        fi
      } always {
        exec {fd}<&-
      }
      [[ $value != *$'\0'* ]] || return 1
      print -rn -- "$value" | iconv -f UTF-8 -t UTF-8 >/dev/null || return 1
      LBUFFER+=${(qqqq)value}
    }

    _rex_tv_widget() {
      # Shell-quoted words aren't safe inside a pending quote or substitution.
      # Ask Zsh's lexer whether a space would actually start a new word.
      local probe="$PREBUFFER$LBUFFER _tv_boundary_"
      local -a tokens=( ${(z)probe} )
      if [[ $tokens[-1] != _tv_boundary_ || $LBUFFER == *'$' ]]; then
        zle -M 'Television: move outside the quote or expansion first'
        return
      fi
      _rex_tv_pick || zle -M 'Television: pick a valid file (contents: UTF-8, inside cwd, max 64 KiB)'
      zle redisplay
    }
    zle -N rex-tv-reference _rex_tv_widget
    zle -N rex-tv-content _rex_tv_widget

    # Rex only distinguishes Ctrl+Shift+F in extended keyboard mode. Scope it
    # to line editing and translate common modified keys back for ZLE.
    autoload -Uz add-zle-hook-widget
    _rex_tv_keys_on() {
      [[ -n $_rex_tv_keys_active ]] && return 0
      print -rn -- $'\e[>1u' > /dev/tty
      typeset -g _rex_tv_keys_active=1
    }
    _rex_tv_keys_off() {
      [[ -n $_rex_tv_keys_active ]] || return 0
      print -rn -- $'\e[<u' > /dev/tty
      unset _rex_tv_keys_active
    }
    # send-break can skip line-finish. Unwind before starting a new prompt.
    autoload -Uz add-zsh-hook
    add-zsh-hook precmd _rex_tv_keys_off
    _rex_tv_keymap() {
      case $KEYMAP in
        main|viins|emacs) _rex_tv_keys_on ;;
        *) _rex_tv_keys_off ;;
      esac
    }
    add-zle-hook-widget line-init _rex_tv_keymap
    add-zle-hook-widget keymap-select _rex_tv_keymap
    add-zle-hook-widget line-finish _rex_tv_keys_off
    () {
      local letter n hex
      for n in {32..126}; do
        printf -v hex '%02x' "$n"
        bindkey -s "\e[$n;3u" "\e\x$hex"
      done
      for letter in {a..z}; do
        printf -v n '%d' "'$letter"
        bindkey -s "\e[$n;5u" "^$letter"
        bindkey -s "\e[$n;7u" "\e^$letter"
        bindkey -s "\e[$n;4u" "\e$letter"
      done
      bindkey -s '\e[13;3u' '^[^M'
      bindkey -s '\e[91;5u' '^['
      bindkey -s '\e[92;5u' '\x1c'
      bindkey -s '\e[93;5u' '^]'
      bindkey -s '\e[47;5u' '^_'
      bindkey -s '\e[45;6u' '^_'
      bindkey -s '\e[127;5u' '^H'
      bindkey -s '\e[127;3u' '^[^?'
      bindkey -s '\e[32;5u' '^@'
      bindkey -s '\e[27u' '^['
      bindkey '\e[99;5u' send-break
      bindkey '^F' rex-tv-reference
      bindkey '\e[102;6u' rex-tv-content
    }
  fi
fi
