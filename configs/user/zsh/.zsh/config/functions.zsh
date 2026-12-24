# function mount-smb-share() {
# 	case $# in 
# 		'all')
# 			mount-smb('//apothiki/Backup', '/mnt/net/apothiki/backup')
# 			mount-smb('//apothiki/Media', '/mnt/net/apothiki/media')
# 			mount-smb('//diatom/nick', '/mnt/net/diatom/nick')
# 			mount-smb('//globule/nick', '/mnt/net/globule/nick')
# 			;;
# 		'apothik-backup')
# 			mount-smb('//apothiki/Backup', '/mnt/net/apothiki/backup')
# 			;;
# 		'apothiki-media')
# 			mount-smb('//apothiki/Media', '/mnt/net/apothiki/media')
# 			;;
# 		'diatom')
# 			mount-smb('//diatom/nick', '/mnt/net/diatom/nick')
# 			;;
# 		'globule')
# 			mount-smb('//globule/nick/', '/mnt/net/globule/nick')	
# 			;;
# 	esac
# }

function mount-smb() {
	sudo mount -t cifs -o rw,credentials=$HOME/.smbcredentials,uid=1000,gid=1000 $1 $2
}

function csv() {
	eval $(column -s, -t < $1 | less -#2 -N -S)
}

function export-api-keys() {
    # These exports are defined in a function because the invoke `pass`, which requires
    # gpg-agent to be unlocked. If it's not, the shell/connection will hang on pinentry.
    #
    # So if we need to use API keys, we can just export them with a command after we
    # log in and confirm gpg-agent is running and unlocked.
    export PLAID_CLIENT_ID=`pass plaid/client_id`
    export PLAID_SECRET=`pass plaid/secret`
    export PLAID_SECRET_SANDBOX=`pass plaid/secret_sandbox`
    export TYPESAFE_API_KEY=`pass typesafe-api`
    export GCP_HOME_KEY=`pass gcp/home-key.json`
    export SMTP_PASSWORD=`pass proton-bridge-smtp`
}

function load-ssh-keys() {
    # Usage: load-ssh-keys [group]
    #
    # Adds the keys in ~/.ssh to ssh-agent. With no group, loads every group.
    # Groups: local, github
    local -a local_keys=(id_diatom id_globule)
    local -a github_keys=(id_github_1npo id_github_oswaldisaacs)
    local -a keys

    if (( $# > 1 )); then
        print -u2 "usage: load-ssh-keys [local|github]"
        return 2
    fi

    case ${1:-all} in
        all)    keys=($local_keys $github_keys) ;;
        local)  keys=($local_keys) ;;
        github) keys=($github_keys) ;;
        *)
            print -u2 "load-ssh-keys: unknown group '$1' (expected: local, github)"
            return 2
            ;;
    esac

    local key rc=0
    for key in $keys; do
        if [[ ! -f $HOME/.ssh/$key ]]; then
            print -u2 "load-ssh-keys: $HOME/.ssh/$key not found, skipping"
            rc=1
            continue
        fi
        ssh-add $HOME/.ssh/$key || rc=1
    done
    return $rc
}

function ssh-run-all() {
    # Usage: ssh-run-all <command>
    #
    # Runs a command on each machine in `machines`, over ssh except on this one.
    # Quote pipes, redirects and variables so they're evaluated on each machine:
    #   ssh-run-all 'df -h / | tail -1'
    local -a machines=(diatom globule)
    local -a tty

    if (( $# == 0 )); then
        print -u2 "usage: ssh-run-all <command>"
        return 2
    fi

    # Give remote commands a terminal, so that sudo can ask for a password
    [[ -t 0 && -t 1 ]] && tty=(-t)

    # A shell started by ssh skips .zshrc, so load env.zsh for PATH (~/.local/bin) and SSH_AUTH_SOCK
    local script="source ~/.zsh/config/env.zsh"$'\n'"$*"

    local machine rc=0
    for machine in $machines; do
        print -r -- "==> $machine"
        if [[ $machine == ${HOST%%.*} ]]; then
            zsh -c "$script" || { print -u2 "ssh-run-all: failed on $machine (exit $?)"; rc=1 }
        else
            ssh $tty $machine "zsh -c ${(qq)script}" || { print -u2 "ssh-run-all: failed on $machine (exit $?)"; rc=1 }
        fi
    done
    return $rc
}
