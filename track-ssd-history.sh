#!/bin/bash
# Saves today's figures to logs/ssd-history.csv.  ./track-ssd-history.sh [--disk=NAME|all]
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
require_tools
detect_disks
for arg in "$@"; do parse_disk_arg "$arg" || die "$(t "unknown option" "opción desconocida"): $arg"; done
default_selection

# Same columns as earlier versions
mkdir -p "$LOG_DIR" || exit 1
[ -f "$LOG_FILE" ] || echo "disk_name,timestamp,date,power_on_hours,power_cycles,unsafe_shutdowns,temperature,temp_sensor1,temp_sensor2,percentage_used,available_spare,data_written_gb,data_read_gb,media_errors,error_log_entries,smart_status" > "$LOG_FILE"

echo
for i in "${SELECTED[@]}"; do
    use_disk "$i"
    if ! load_smart; then
        print_warning "$NAME" "$(t "not recorded" "no se registra"): $(no_smart_note)"
        continue
    fi
    echo "$NAME,$(date +%s),$(date '+%Y-%m-%d %H:%M:%S'),$SMART_HOURS,$SMART_CYCLES,$SMART_UNSAFE,$SMART_TEMP,$SMART_TEMP1,$SMART_TEMP2,$SMART_WEAR,$SMART_SPARE,$SMART_WRITTEN_GB,$SMART_READ_GB,$SMART_ERRORS,$SMART_ERROR_LOG,$SMART_STATUS" >> "$LOG_FILE" || exit 1
    print_ok "$NAME" "${SMART_TEMP}°C  ·  $(t wear desgaste) ${SMART_WEAR}%  ·  $(format_gb "$SMART_WRITTEN_GB") $(t written escritos)"
done
printf '\n  %s%s%s\n\n' "$DIM" "$LOG_FILE" "$NC"
