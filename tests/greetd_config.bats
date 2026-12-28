#!/usr/bin/env bats

# wlgreet aborts on the pixel formats Sway 1.12 announces with a GPU renderer, which leaves no login screen
@test "every host's greeter runs sway with the pixman renderer" {
    local config found=""
    for config in "${BATS_TEST_DIRNAME}"/../configs/system/*/etc/greetd/config.toml; do
        grep -q 'sway-config' "${config}" || continue
        found="yes"
        echo "checking ${config}"
        grep -qE '^command = "env WLR_RENDERER=pixman sway ' "${config}"
    done
    [ -n "${found}" ]
}
