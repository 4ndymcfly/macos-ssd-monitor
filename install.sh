#!/bin/bash
# Checks the requirements and offers to add the aliases.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
print_header "macOS SSD Monitor $VERSION"

missing=()
command -v smartctl >/dev/null || missing+=(smartmontools)
command -v jq >/dev/null || missing+=(jq)
if [ ${#missing[@]} -gt 0 ]; then
    command -v brew >/dev/null || die "$(t "install Homebrew first" "instala antes Homebrew"): https://brew.sh"
    read -r -p "  $(t "Install ${missing[*]} with Homebrew? [y/N]" "¿Instalar ${missing[*]} con Homebrew? [s/N]") " reply
    [[ "$reply" =~ ^[YySs]$ ]] || exit 1
    brew install "${missing[@]}" || exit 1
fi
print_ok "$(t Requirements Requisitos)" "smartctl, jq"
command -v fio >/dev/null || print_info "$(t Optional Opcional)" "brew install fio"

detect_disks
for i in "${!DISK_DEV[@]}"; do print_ok "${DISK_NAME[$i]}" "$(disk_desc "$i")"; done
echo
read -r -p "  $(t "Add the ssd, ssd-quick, ssd-check… aliases to your shell? [y/N]" "¿Añadir los alias ssd, ssd-quick, ssd-check… a tu shell? [s/N]") " reply
[[ "$reply" =~ ^[YySs]$ ]] && "$SCRIPT_DIR/setup-aliases.sh"
printf '\n  %s: %s./ssd-dashboard.sh%s\n\n' "$(t "Start with" "Empieza con")" "$WHITE" "$NC"
