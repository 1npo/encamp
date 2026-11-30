export GPG_TTY=$(tty)

# Oh-my-ZSH
ZSH_THEME="galnet"
plugins=(git)
export ZSH="$HOME/.zsh/oh-my-zsh"
source "$ZSH/oh-my-zsh.sh"

# Personal (after Oh-my-ZSH, so these override its defaults)
# Only *.zsh, so leftover files such as an old prompt.sh are never loaded
for file in $HOME/.zsh/config/*.zsh ; do source "$file"; done
