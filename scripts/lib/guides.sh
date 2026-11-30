#!/usr/bin/bash
#
# encamp guides: browse and read the Markdown guides in docs/guides/
#
# Usage:
#   encamp guides           Browse the guides (fzf list, glow preview)
#   encamp guides list      Print the guide names
#   encamp guides <name>    Read one guide in the pager
#

GUIDES_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")/../../docs/guides"
GLOW_STYLE="${GLOW_STYLE:-dark}"

guides_list() {
    local f
    for f in "${GUIDES_DIR}"/*.md; do
        [[ -e "$f" ]] || continue
        basename "$f" .md
    done
}

# Render a guide to the pager (or plain, if glow is missing)
guides_view() {
    local file="${GUIDES_DIR}/${1}.md"
    if [[ ! -f "$file" ]]; then
        echo "Error: no such guide '${1}'. Run 'encamp guides list'." >&2
        return 1
    fi
    if command -v glow &>/dev/null; then
        glow -p -s "$GLOW_STYLE" "$file"
    else
        "${PAGER:-less}" "$file"
    fi
}

guides_browse() {
    if ! command -v fzf &>/dev/null || ! command -v glow &>/dev/null; then
        echo "Error: 'encamp guides' needs fzf and glow. Run 'encamp apply base packages'." >&2
        return 1
    fi

    local name
    name=$(guides_list | fzf \
        --prompt="guide > " \
        --header="enter: read  esc: quit  ctrl-/: toggle preview" \
        --layout=reverse --border=rounded --info=inline \
        --preview="glow -s ${GLOW_STYLE} -w \$FZF_PREVIEW_COLUMNS '${GUIDES_DIR}/{}.md'" \
        --preview-window="right,70%,border-left" \
        --bind="ctrl-/:toggle-preview,ctrl-d:preview-half-page-down,ctrl-u:preview-half-page-up") || return 0
    [[ -n "$name" ]] && guides_view "$name"
}

guides_main() {
    case "${1:-}" in
        "")         guides_browse ;;
        list)       guides_list ;;
        -h|--help|help)
            echo "Usage: encamp guides [list|<name>]"
            ;;
        *)          guides_view "$1" ;;
    esac
}
