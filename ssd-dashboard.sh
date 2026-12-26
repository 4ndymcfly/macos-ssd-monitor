#!/bin/bash
# Interactive dashboard.  ./ssd-dashboard.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
require_tools
detect_disks

pause_screen() { printf '\n%s%s%s' "$CYAN" "$(t "Press Enter to continue…" "Pulsa Intro para continuar…")" "$NC"; read -r _; }
item() { printf '  %s%s%s) %s%s%s  %s%s%s\n' "$1" "$2" "$NC" "$WHITE" "$3" "$NC" "$DIM" "$4" "$NC"; }

run() { # run <script> [options]: once per selected disk
    local script="$1" i; shift
    for i in "${SELECTED[@]}"; do "$SCRIPT_DIR/$script" --disk="${DISK_DEV[$i]}" "$@"; done
}

external_selected() {
    local i
    for i in "${SELECTED[@]}"; do [ "${DISK_INTERNAL[$i]}" != true ] && return 0; done
    return 1
}

show_menu() {
    clear_screen
    print_header "macOS SSD Monitor $VERSION"
    local i
    for i in "${SELECTED[@]}"; do printf '  %s●%s %s%s%s  %s%s%s\n' "$GREEN" "$NC" "$WHITE" "${DISK_NAME[$i]}" "$NC" "$DIM" "$(disk_desc "$i")" "$NC"; done
    echo
    item "$GREEN" 1 "$(t "Quick check" "Verificación rápida")" "$(t "status at a glance" "el estado de un vistazo")"
    item "$GREEN" 2 "$(t "Full analysis" "Análisis completo")" "$(t "everything SMART reports" "todo lo que dice SMART")"
    item "$GREEN" 3 "$(t "Speed test (dd)" "Test de velocidad (dd)")" "$(t "sequential read and write" "lectura y escritura secuencial")"
    item "$GREEN" f "$(t "Speed test (fio)" "Test de velocidad (fio)")" "$(if command -v fio >/dev/null; then t "sequential and random 4K, no cache" "secuencial y aleatorio 4K, sin caché"; else t "needs: brew install fio" "necesita: brew install fio"; fi)"
    item "$GREEN" 4 "$(t "Record" "Registrar")" "$(t "save today's figures to the history" "guarda los datos de hoy en el histórico")"
    item "$GREEN" 5 "$(t "History" "Histórico")" "$(t "trends since the first record" "tendencias desde el primer registro")"
    item "$GREEN" 6 "$(t "Live temperature" "Temperatura en directo")" "$(t "refreshed every 2 seconds" "se actualiza cada 2 segundos")"
    item "$GREEN" 7 "$(t "Export report" "Exportar informe")" "$(t "to a text file" "a un archivo de texto")"
    item "$GREEN" 8 "$(t "Disk details" "Detalles del disco")" "diskutil"
    if external_selected; then
        item "$GREEN" 9 "$(t "Eject" "Expulsar")" "$(t "safely, external disks only" "de forma segura, solo discos externos")"
        item "$MAGENTA" m "$(t "Disconnect monitor" "Monitor de desconexiones")" "$(if [ -n "$MONITOR_PID" ]; then t "RUNNING" "EN MARCHA"; else t "logs kernel events in the background" "registra los eventos del kernel en segundo plano"; fi)"
    fi
    item "$YELLOW" c "$(t "Change disk" "Cambiar de disco")" "$(t "and detect them again" "y volver a detectarlos")"
    item "$RED" 0 "$(t Quit Salir)" ""
    echo
}

live_temperature() {
    local i stop=""
    while [ -z "$stop" ]; do
        clear_screen
        print_header "$(t "Live temperature" "Temperatura en directo")"
        for i in "${SELECTED[@]}"; do
            use_disk "$i"
            if load_smart && [ -n "$SMART_TEMP" ]; then
                local bar="" n
                for ((n = 0; n < SMART_TEMP / 2; n++)); do bar="${bar}█"; done
                printf '  %s%-13s%s %s%s %s°C%s\n' "$WHITE" "${NAME:0:13}" "$NC" "$(temp_color "$SMART_TEMP")" "$bar" "$SMART_TEMP" "$NC"
            else
                printf '  %s%-13s%s %s%s%s\n' "$WHITE" "${NAME:0:13}" "$NC" "$YELLOW" "$(no_smart_note)" "$NC"
            fi
        done
        printf '\n  %s<50%s  %s50-69%s  %s≥70%s     %s\n' "$GREEN" "$NC" "$YELLOW" "$NC" "$RED" "$NC" "$(t "Press any key to go back" "Pulsa una tecla para volver")"
        read -r -s -n 1 -t 2 && stop=1
    done
}

export_report() {
    local i file
    mkdir -p "$REPORTS_DIR" || return
    for i in "${SELECTED[@]}"; do
        file="$REPORTS_DIR/ssd-report-${DISK_NAME[$i]}-$(date +%Y%m%d_%H%M%S).txt"
        {
            echo "macOS SSD Monitor $VERSION  ·  $(date '+%Y-%m-%d %H:%M:%S')"
            "$SCRIPT_DIR/check-datos-ssd.sh" --disk="${DISK_DEV[$i]}" | sed $'s/\033\\[[0-9;]*m//g'
            echo "── smartctl ──"
            if [ "$SHOW_SERIAL" = true ]; then smartctl -a "${DISK_DEV[$i]}"
            else smartctl -a "${DISK_DEV[$i]}" | grep -viE 'serial number|EUI-64|namespace.*identifier'; fi
        } > "$file"
        print_ok "${DISK_NAME[$i]}" "$file"
    done
}

eject_disks() {
    local i reply
    for i in "${SELECTED[@]}"; do
        use_disk "$i"
        [ "$INTERNAL" = true ] && continue
        [ "$IS_TM" = true ] && tm_running && { print_error "$NAME" "$(t "a Time Machine backup is running" "hay una copia de Time Machine en curso")"; continue; }
        read -r -p "  $(t "Eject $NAME? [y/N]" "¿Expulsar $NAME? [s/N]") " reply
        [[ "$reply" =~ ^[YySs]$ ]] || continue
        if diskutil eject "$DEV"; then print_ok "$NAME" "$(t "you can unplug it" "ya puedes desconectarlo")"; else print_error "$NAME" "$(t "could not be ejected" "no se ha podido expulsar")"; fi
    done
}

MONITOR_PID="" MONITOR_LOG=""
stop_monitor() {
    [ -n "$MONITOR_PID" ] || return 0
    pkill -P "$MONITOR_PID" 2>/dev/null; kill "$MONITOR_PID" 2>/dev/null
    wait "$MONITOR_PID" 2>/dev/null
    MONITOR_PID=""
}
trap stop_monitor EXIT

disconnect_monitor() {
    local i devs="" reply
    if [ -n "$MONITOR_PID" ]; then
        print_info Log "$MONITOR_LOG"
        tail -15 "$MONITOR_LOG"
        read -r -p "  $(t "Stop it? [y/N]" "¿Detenerlo? [s/N]") " reply
        [[ "$reply" =~ ^[YySs]$ ]] && stop_monitor
        return
    fi
    for i in "${SELECTED[@]}"; do [ "${DISK_INTERNAL[$i]}" != true ] && devs="$devs|${DISK_DEV[$i]}"; done
    mkdir -p "$LOG_DIR" || return
    MONITOR_LOG="$LOG_DIR/$(date +%Y%m%d_%H%M%S)_disconnect.log"
    echo "$(date '+%Y-%m-%d %H:%M:%S')  ${devs#|}" > "$MONITOR_LOG"
    (
        log stream --process kernel --style compact 2>/dev/null |
            grep --line-buffered -iE "(${devs#|})(s[0-9]+)?[^0-9]|nvme|thunderbolt|terminat|eject|unmount|disconnect" >> "$MONITOR_LOG"
    ) &
    MONITOR_PID=$!
    print_ok "$(t "Monitor started" "Monitor en marcha")" "$MONITOR_LOG"
    print_info "$(t Note Nota)" "$(t "it stops when you quit the dashboard" "se detiene al salir del panel")"
}

clear_screen
select_disk
while true; do
    show_menu
    read -r -p "  $(t Option Opción): " choice || exit 0
    case "$choice" in 1|2|3|4|5|7|8|9|f|F|m|M) clear_screen ;; esac
    case "$choice" in
        1) run quick-check.sh ;;
        2) run check-datos-ssd.sh ;;
        3) run check-datos-ssd.sh --speed-test ;;
        f|F) run check-datos-ssd.sh --fio ;;
        4) run track-ssd-history.sh ;;
        5) "$SCRIPT_DIR/view-history.sh" ;;
        6) live_temperature; continue ;;
        7) export_report ;;
        8) for i in "${SELECTED[@]}"; do print_section "${DISK_NAME[$i]}"; diskutil info "${DISK_DEV[$i]}"; done ;;
        9) external_selected || continue; eject_disks; detect_disks; SELECTED=("${!DISK_DEV[@]}") ;;
        m|M) external_selected || continue; disconnect_monitor ;;
        c|C) detect_disks; clear_screen; select_disk; continue ;;
        0|q|s) exit 0 ;;
        *) continue ;;
    esac
    pause_screen
done
