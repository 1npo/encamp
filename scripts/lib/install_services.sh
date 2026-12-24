#!/usr/bin/bash
#
# Defines functions for enabling systemd user and system services
#

_import() {
    local script_dir=$(dirname $(realpath "${BASH_SOURCE[0]}"))

    source "${script_dir}/../settings.sh"
    source "${script_dir}/utils.sh"
}
_import; unset -f _import

install_user_services() {
    local services=("$@")
    if [ ${#services[@]} -eq 0 ]; then
        log "No user services to enable."
        return 0
    fi
    local service_dir="${HOME}/.config/systemd/user"
    for svc in "${services[@]}"; do
        if [ ! -f "${service_dir}/${svc}" ]; then
            log "Error: service definition not found: ${service_dir}/${svc}"
            return 1
        fi
    done
    # systemd won't read the unit files if they're symlinks. We need to provide the actual
    # path to the configs in the encamp repository.
    export SYSTEMD_UNIT_PATH="${SHARE_DIR}/configs/user/systemd/.config/systemd:$SYSTEMD_UNIT_PATH"
    systemctl --user daemon-reload

    for svc in "${services[@]}"; do
        # Also true for static units, which have no [Install] section to enable.
        if systemctl --user is-enabled --quiet "${svc}"; then
            continue
        fi
        log "Enabling service '${svc}'..."
        systemctl --user enable "${svc}"
    done

    for svc in "${services[@]}"; do
        if systemctl --user is-active --quiet "${svc}"; then
            log "'${svc}' is already running"
            continue
        fi
        # Starting a timer's service would run the job now, so only the timer is offered.
        if [[ "${svc}" == *.service && " ${services[*]} " == *" ${svc%.service}.timer "* ]]; then
            continue
        fi
        log "Asking user for permission to start service '${svc}'..."
        if whiptail --title " WARNING | STARTING SYSTEMD SERVICE " --yesno "Start systemd service '${svc}'?" 10 50; then
            log "Starting service '${svc}'..."
            systemctl --user start "${svc}"
        else
            log "User declined to start service '${svc}'"
        fi
    done

    local linger_status="$(loginctl show-user $USER --property=Linger)"
    if [[ "$linger_status" == "Linger=no" ]]; then
        log "Enabling systemd user lingering..."
        sudo loginctl enable-linger $USER
    else
        log "Lingering already enabled for user '$USER'"
    fi
}

install_system_services() {
    local host=$(hostname -s)
    local service_dir="${SHARE_DIR}/configs/system/${host}/etc/systemd/system"
    if [ ! -d "${service_dir}" ]; then
        log "No system services found for host '$(hostname -s)', skipping."
        return 0
    fi
    local services=()
    while IFS= read -r f; do
        services+=("$(basename "${f}")")
    done < <(find "${service_dir}" -name "*.service" -type f)
    if [ ${#services[@]} -eq 0 ]; then
        log "No system services to enable."
        return 0
    fi
    sudo systemctl daemon-reload
    sudo systemctl enable "${services[@]}"
}