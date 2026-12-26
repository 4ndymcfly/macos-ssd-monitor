#!/bin/bash
# Shows the recorded history.  ./view-history.sh [--disk=NAME|all]
# It reads the CSV only, so disks do not need to be connected.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

FILTER=""
for arg in "$@"; do
    case "$arg" in
        --disk=all|-d=all|--disk=todos) ;;
        --disk=*|-d=*) FILTER=$(printf '%s' "${arg#*=}" | tr '[:lower:]' '[:upper:]') ;;
        *) die "$(t "unknown option" "opción desconocida"): $arg" ;;
    esac
done
[ -f "$LOG_FILE" ] || die "$(t "no history yet. Run ./track-ssd-history.sh first" "todavía no hay histórico. Ejecuta antes ./track-ssd-history.sh")"

rows() { awk -F, -v d="${1:-$FILTER}" 'NR > 1 && NF >= 16 && (d == "" || $1 == d)' "$LOG_FILE"; }
[ -n "$(rows)" ] || die "$(t "no records for" "no hay registros de") ${FILTER:-CSV}"

print_header "$(t "SSD history" "Histórico de los SSD")"
printf '  %s%-13s %-17s %6s %7s %8s %8s  %s%s\n' "$BOLD" "$(t DISK DISCO)" "$(t DATE FECHA)" TEMP "$(t WEAR DESG.)" "$(t HOURS HORAS)" "$(t UNSAFE INSEG.)" SMART "$NC"
rows | tail -15 | tail -r | while IFS=, read -r name _ date hours _ unsafe temp _ _ wear _ _ _ _ _ status; do
    color=$GREEN; [ "$status" = PASSED ] || color=$RED
    printf '  %s%-13s%s %-17s %s%5s°%s %6s%% %8s %8s  %s%s%s\n' "$CYAN" "${name:0:13}" "$NC" "${date%:*}" "$(temp_color "${temp:-0}")" "${temp:-–}" "$NC" "${wear:-–}" "${hours:-–}" "${unsafe:-–}" "$color" "$status" "$NC"
done

print_section "$(t "Temperature, °C" "Temperatura, °C")"
rows | tail -20 | while IFS=, read -r name _ date _ _ _ temp _; do
    [ -n "$temp" ] || continue
    bar=""; for ((i = 0; i < temp / 2; i++)); do bar="${bar}█"; done
    printf '  %s%-13s%s %s  %s%s%s %s\n' "$CYAN" "${name:0:13}" "$NC" "${date:5:5}" "$(temp_color "$temp")" "$bar" "$NC" "$temp"
done

alerts=0
while read -r disk; do
    print_section "$disk"
    IFS='|' read -r n from to hours unsafe wear wear_now written avg min max errors <<< "$(rows "$disk" | LC_ALL=C awk -F, '
        NR == 1 { from = $3; h = $4; u = $6; w = $10 }
        $7 != "" { s += $7; c++; if (c == 1 || $7 < lo) lo = $7; if (c == 1 || $7 > hi) hi = $7 }
        $12 != "" { if (!g) { g = 1; first = $12 } last = $12 }
        END { printf "%d|%s|%s|%d|%d|%d|%d|%.1f|%.0f|%d|%d|%d", NR, substr(from, 1, 10), substr($3, 1, 10), $4 - h, $6 - u, $10 - w, $10, last - first, c ? s / c : 0, lo, hi, $14 }')"
    print_info "$(t Records Registros)" "$n  ($from → $to)"
    print_info "$(t Temperature Temperatura)" "$(t average media) ${avg}°C, ${min}–${max}°C"
    print_info "$(t "Since the first record" "Desde el primer registro")" "+$hours h  ·  +$(format_gb "$written") $(t written escritos)  ·  $(t wear desgaste) +$wear%  ·  +$unsafe $(t "unsafe shutdowns" "apagados inseguros")"
    [ "$errors" -gt 0 ] && alerts=1 && print_error "$(t "Integrity errors" "Errores de integridad")" "$errors. $(t "Back up your data now" "Haz una copia de tus datos ya")"
    [ "$unsafe" -gt 5 ] && alerts=1 && print_warning "$(t "Unsafe shutdowns" "Apagados inseguros")" "$(t "eject the disk before unplugging it" "expulsa el disco antes de desconectarlo")"
    [ "$avg" -gt 60 ] && alerts=1 && print_warning "$(t Temperature Temperatura)" "$(t "check the ventilation" "revisa la ventilación")"
    [ "$wear_now" -gt 50 ] && alerts=1 && print_warning "$(t Wear Desgaste)" "$wear_now%. $(t "Plan a replacement" "Ve pensando en un reemplazo")"
done < <(rows | cut -d, -f1 | sort -u)
echo
[ "$alerts" -eq 0 ] && print_ok "$(t Trends Tendencias)" "$(t "nothing to worry about" "nada preocupante")"
echo
