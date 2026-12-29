# ~/.bashrc: executed by bash(1) for non-login shells
# see /usr/share/doc/bash/examples/startup-files (in thm package bash-doc)
# for examples

# If not running interactively, don't do anything
case $- in
    *i*) ;;
      *) return;;
esac

# If loading bashrc from VSCode, don't do anything
case $TERM in
  dumb) return;;
esac

# don't put duplicate lines or lines starting with space in the history.
# See bash(1) for more options
HISTCONTROL=ignoreboth

# append to the history file, don't overwrite it
shopt -s histappend

# for setting history length see HISTSIZE and HISTFILESIZE in bash(1)
HISTSIZE=1000
HISTFILESIZE=2000

# check the window size after each command and, if necessary,
# update the values of LINES and COLUMNS.
shopt -s checkwinsize

# If set, the pattern "**" used in a pathname expansion context will
# match all files and zero or more directories and subdirectories.
#shopt -s globstar

# make less more friendly for non-text input files, see lesspipe(1)
#[ -x /usr/bin/lesspipe ] && eval "$(SHELL=/bin/sh lesspipe)"

# set variable identifying the chroot you work in (used in the prompt below)
if [ -z "${debian_chroot:-}" ] && [ -r /etc/debian_chroot ]; then
    debian_chroot=$(cat /etc/debian_chroot)
fi

# set a fancy prompt (non-color, unless we know we "want" color)
case "$TERM" in
    xterm-color) color_prompt=yes;;
    xterm-256color) color_prompt=yes;;
    screen-256color) color_prompt=yes;;
esac

# uncomment for a colored prompt, if the terminal has the capability; turned
# off by default to not distract the user: the focus in a terminal window
# should be on the output of commands, not on the prompt
#force_color_prompt=yes

if [ -n "$force_color_prompt" ]; then
    if [ -x /usr/bin/tput ] && tput setaf 1 >&/dev/null; then
	# We have color support; assume it's compliant with Ecma-48
	# (ISO/IEC-6429). (Lack of such support is extremely rare, and such
	# a case would tend to support setf rather than setaf.)
	color_prompt=yes
    else
	color_prompt=
    fi
fi

if [ "$color_prompt" = yes ]; then
    export PS1="${debian_chroot:+($debian_chroot)}\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\$(date "+%H.%M")\[\033[00m\]:\[\033[01;31m\]\w\[\033[01;33m\]\$(__git_ps1)\[\033[00m\]\012\$ "
else
    export PS1="${debian_chroot:+($debian_chroot)}\u@\h:\$(date "+%H.%M"):\w\$(__git_ps1)\012\$ "
fi

unset color_prompt force_color_prompt

# If this is an xterm set the title to user@host:dir
case "$TERM" in
xterm*|rxvt*)
    PS1="\[\e]0;${debian_chroot:+($debian_chroot)}\u@\h: \w\a\]$PS1"
    ;;
*)
    ;;
esac

# Termux has its programs under $PREFIX
usr=/usr
[ -n "$TERMUX_VERSION" ] && usr=$PREFIX
if [ -f "$usr/share/powerline/bindings/bash/powerline.sh" ]; then
  if which powerline-daemon  >/dev/null 2>&1; then
    powerline-daemon -q
    POWERLINE_BASH_CONTINUATION=1
    POWERLINE_BASH_SELECT=1
      . "$usr/share/powerline/bindings/bash/powerline.sh"
  fi
fi

# enable color support of ls and also add handy aliases
if [ -x "$usr/bin/dircolors" ]; then
    test -r ~/.dircolors && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
    alias ls='ls --color=auto'
    #alias dir='dir --color=auto'
    #alias vdir='vdir --color=auto'

    #alias grep='grep --color=auto'
    #alias fgrep='fgrep --color=auto'
    #alias egrep='egrep --color=auto'
fi
unset usr

# some more ls aliases
#alias ll='ls -l'
#alias la='ls -A'
#alias l='ls -CF'

# Alias definitions.
# You may want to put all your additions into a separate file like
# ~/.bash_aliases, instead of adding them here directly.
# See /usr/share/doc/bash-doc/examples in the bash-doc package.

if [ -f ~/.bash_aliases ]; then
    . ~/.bash_aliases
fi

# enable programmable completion features (you don't need to enable
# this, if it's already enabled in /etc/bash.bashrc and /etc/profile
# sources /etc/bash.bashrc).
if ! shopt -oq posix; then
  if [ -f /usr/share/bash-completion/bash_completion ]; then
    . /usr/share/bash-completion/bash_completion
  fi
  if [ -f /etc/bash_completion ]; then
    . /etc/bash_completion
  fi
fi

function cs {
	cd $1
	ls
}

alias incognito="set +o history;clear"
alias uncognito="set -o history;clear"

alias vi="nvim"
alias vim="nvim"
export EDITOR="nvim"
export VISUAL="nvim"

stty -ixon

# record terminal sessions
#if [ "$(ps -ocommand= -p $PPID | awk '{print $1}')" != "script" ]; then
#	filename="$(date +"%Y-%m-%d_%H-%M-%S")_$(printf "%05d" ${RANDOM})_shell"
#	script -t 2>$HOME/.shell_logs/$filename.time $HOME/.shell_logs/$filename.script
#	exit
#fi

shopt -s globstar

# handled by environment.d now
# ssh-agent configuration
#if [[ -z "$(pgrep ssh-agent)" ]]; then
#  rm -rf /tmp/ssh-*
#  eval $(ssh-agent -s) > /dev/null
#else
#  export SSH_AGENT_PID=$(pgrep ssh-agent | head -n 1)
  #export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/gcr/ssh"
  #export SSH_AUTH_SOCK=$(find /run/user -name agent.* 2>&1 | grep -vi "Permission Denied" | head -n 1)
#fi

#export SSH_AUTH_SOCK="${XDG_RUNTIME_DIR}/ssh-agent.socket"

#if [[ ! -z $SSH_AGENT_PID ]]; then ssh-add -L > /dev/null || ssh-add; fi


# PATH and the Go/Java/Android/Rust variables live in ~/.profile, shared with
# the graphical sessions; read it here if the session didn't (a login bash has:
# ~/.profile reads this file)
if [ -z "$DOTFILES_PROFILE" ] && [ -f ~/.profile ]; then
  . ~/.profile
fi

# Not in ~/.profile: it would reach the whole graphical session, Nix apps included
export LD_LIBRARY_PATH="/usr/local/lib"

# fzf's key bindings, from fzf itself (0.48+), else from Ubuntu's package (0.44)
if fzf --bash >/dev/null 2>&1; then
  eval "$(fzf --bash)"
elif [ -f /usr/share/doc/fzf/examples/key-bindings.bash ]; then
  source /usr/share/doc/fzf/examples/key-bindings.bash
fi

source ~/.systemspecificrc

# TMUX
if which tmux >/dev/null 2>&1; then
	if [[ -z "$TMUX" ]] ;then
		ID="$(tmux ls 2>/dev/null | grep -vm1 attached | cut -d: -f1)" # get the id of a deattached session
		if [[ -z "$ID" ]] ;then # if not available create a new one
			tmux new-session
			exit
		else
			tmux attach-session -t "$ID" # if available attach to it
			exit
		fi
	fi
fi
