#!/bin/bash
# Adds (or removes, with --remove) the ssd aliases to your shell settings.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

# $SHELL is the user's shell; this script itself always runs in bash
case "${SHELL##*/}" in
    zsh)  RC="${ZDOTDIR:-$HOME}/.zshrc" ;;
    bash) RC="$HOME/.bash_profile" ;;
    *) die "$(t "unsupported shell" "shell no compatible"): $SHELL" ;;
esac
START="# SSD Monitor Aliases" END="# End SSD Monitor Aliases"

if [ -f "$RC" ]; then
    BACKUP="$RC.backup.$(date +%Y%m%d_%H%M%S)"
    cp -p "$RC" "$BACKUP" || exit 1
    print_ok "$(t Backup "Copia de seguridad")" "$BACKUP"
    if grep -qxF "$START" "$RC"; then
        grep -qxF "$END" "$RC" || die "$(t "the alias block has no end mark; edit it by hand" "el bloque de alias no tiene marca final; edítalo a mano"): $RC"
        # Written in place, to respect a symbolic link
        awk -v s="$START" -v e="$END" '$0 == s { skip = 1 } !skip; $0 == e { skip = 0 }' "$BACKUP" > "$RC"
    fi
fi
[ "$1" = --remove ] && { print_ok "$(t Removed Eliminados)" "$RC"; exit 0; }

{
    echo "$START"
    while read -r name command; do printf "alias %s='\"%s\"/%s'\n" "$name" "$SCRIPT_DIR" "$command"; done <<'LIST'
ssd ssd-dashboard.sh
ssd-quick quick-check.sh
ssd-check check-datos-ssd.sh
ssd-speed check-datos-ssd.sh --speed-test
ssd-fio check-datos-ssd.sh --fio
ssd-track track-ssd-history.sh
ssd-history view-history.sh
LIST
    echo "$END"
} >> "$RC"
print_ok "$(t "Aliases added" "Alias añadidos")" "$RC"
print_info "$(t "Open a new terminal or run" "Abre un terminal nuevo o ejecuta")" "source $RC"
