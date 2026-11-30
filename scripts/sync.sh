#!/usr/bin/bash
#
# Compatibility shim: `encamp-sync <args>` is `encamp sync <args>`
#

exec "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/main.sh" sync "$@"
