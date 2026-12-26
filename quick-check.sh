#!/bin/bash
# Quick health check.  ./quick-check.sh [--disk=NAME|all]
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
require_tools
detect_disks
for arg in "$@"; do parse_disk_arg "$arg" || die "$(t "unknown option" "opción desconocida"): $arg"; done
default_selection

quick_check() {
    printf '\n%s%s%s\n' "$CYAN" "$RULE" "$NC"
    printf '  %s%s%s  %s%s%s\n' "$BOLD$WHITE" "$NAME" "$NC" "$DIM" "$(disk_desc "$CUR")" "$NC"
    printf '%s%s%s\n\n' "$CYAN" "$RULE" "$NC"

    if load_smart; then
        if [ "$SMART_STATUS" = PASSED ]; then print_ok SMART "$SMART_STATUS"; else print_error SMART "${SMART_STATUS:-?}"; fi
        local c="" s=""
        if [ -n "$SMART_TEMP" ]; then
            c=$(temp_color "$SMART_TEMP")
            [ -n "$SMART_TEMP1" ] && s=" ($(t sensors sensores): ${SMART_TEMP1}°C${SMART_TEMP2:+, ${SMART_TEMP2}°C})"
            printf '  %s•%s %s: %s%s°C%s%s\n' "$CYAN" "$NC" "$(t Temperature Temperatura)" "$c" "$SMART_TEMP" "$NC" "$s"
        fi
        print_info "$(t Wear Desgaste)" "${SMART_WEAR:-?}%  ·  $(t spare reserva) ${SMART_SPARE:-?}%  ·  $(t errors errores) ${SMART_ERRORS:-?}"
        print_info "$(t Usage Uso)" "$(t "${SMART_HOURS:-?} h on" "${SMART_HOURS:-?} h encendido")  ·  $(format_gb "$SMART_WRITTEN_GB") $(t written escritos)  ·  $(t "${SMART_UNSAFE:-?} unsafe shutdowns" "${SMART_UNSAFE:-?} apagados inseguros")"
    else
        print_warning SMART "$(no_smart_note)"
    fi
    local trim; trim=$(nvme_field spnvme_trim_support)
    [ "$trim" = Yes ] && print_ok TRIM "$(t enabled activado)"
    [ -n "$trim" ] && [ "$trim" != Yes ] && print_warning TRIM "$trim"
    if load_space; then
        print_info "$(t Space Espacio)" "$(format_gb "$SPACE_USED") $(t of de) $(format_gb "$SPACE_TOTAL") ($SPACE_PCT%)  ·  $(format_gb "$SPACE_FREE") $(t free libres)"
    else
        print_info "$(t Space Espacio)" "$(t "volume not mounted" "volumen no montado")"
    fi
    [ "$IS_TM" = true ] && print_time_machine
    [ -n "$SMART_STATUS" ] && { echo; print_score; }
    return 0
}

for i in "${SELECTED[@]}"; do use_disk "$i"; quick_check; done
echo
