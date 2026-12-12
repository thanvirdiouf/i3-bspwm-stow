#
# ~/.bashrc
#

# Non-interactive shells: bail out
[[ $- != *i* ]] && return

# History
HISTCONTROL=ignoreboth
HISTSIZE=10000
HISTFILESIZE=20000
shopt -s histappend
shopt -s checkwinsize
# Lightweight cross-terminal history sharing
PROMPT_COMMAND="history -a; history -n${PROMPT_COMMAND:+; $PROMPT_COMMAND}"

# Aliases
alias grep='grep --color=auto'
command -v eza >/dev/null 2>&1 && alias ls='eza'
alias fanmax='sudo nbfc set --speed 100'
alias fanauto='sudo nbfc set --auto'

# Prompt — pick ONE
if command -v starship >/dev/null 2>&1; then
  eval "$(starship init bash)"
else
  PS1="\[\e[32m\]\u@\h \[\e[34m\]\w \$ \[\e[0m\]"
fi

export NVM_DIR="$HOME/.nvm"

# Resolve a simple default when exactly one installed Node version matches it.
# Leave inherited versions, aliases, and .nvmrc handling to nvm's usual startup.
__kitty_nvm_default() {
  [[ :$PATH: != *":$NVM_DIR/"* && -r $NVM_DIR/alias/default ]] || return 1

  local selector version
  local -a installs
  selector=$(< "$NVM_DIR/alias/default")
  [[ $selector =~ ^v?[1-9][0-9]*(\.[0-9]+){0,2}$ ]] || return 1
  version=v${selector#v}
  [[ ! -f $NVM_DIR/alias/$selector && ! -f $NVM_DIR/alias/$version ]] || return 1

  shopt -u failglob
  shopt -s nullglob
  case $version in
    *.*.*) installs=("$NVM_DIR/versions/node/$version") ;;
    *) installs=("$NVM_DIR/versions/node/$version".*) ;;
  esac
  [[ ${#installs[@]} == 1 && -x ${installs[0]}/bin/node ]] || return 1
  version=${installs[0]##*/}
  [[ $version =~ ^v[1-9][0-9]*(\.[0-9]+){2}$ && ! -f $NVM_DIR/alias/$version ]] || return 1
  printf '%s\n' "$version"
}

if [[ -s $NVM_DIR/nvm.sh ]]; then
  if [[ -n ${KITTY_WINDOW_ID:-} ]] && kitty_node_version=$(__kitty_nvm_default); then
    \. "$NVM_DIR/nvm.sh" --no-use
    nvm use --silent "$kitty_node_version" >/dev/null
    unset kitty_node_version
  else
    \. "$NVM_DIR/nvm.sh"
  fi
fi
unset -f __kitty_nvm_default
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"

export PATH="$HOME/.local/opt/ast-grep:$PATH"
. "$HOME/.cargo/env"

alias uud="sudo apt update"
alias uug="sudo apt upgrade"

# Pi
export PATH="$HOME/.local/bin:$PATH"

# Local Laya System-One server for Pi Jev-compatible decisions
export PI_JEV_BASE_URL=http://127.0.0.1:8000
alias xxx='xrandr --output HDMI-1-0 --mode 1920x1080 --primary --output eDP-1 --off'

# Android development environment
[ -f "$HOME/.config/android-development/env.sh" ] && . "$HOME/.config/android-development/env.sh"

gh_as() (
  set +x
  account=$1
  shift
  token=$(env -u GH_TOKEN -u GITHUB_TOKEN \
    gh auth token -h github.com -u "$account") || exit
  GH_TOKEN="$token" gh "$@"
)
