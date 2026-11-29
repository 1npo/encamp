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

