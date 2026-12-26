#!/bin/bash
# Shared code: settings, language, disk detection, SMART and output helpers.
# Works with the bash 3.2 that ships with macOS.

VERSION="2.4"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Settings (config.local.sh overrides them; see config.example.sh) --------

UI_LANG=""                       # "en", "es" or empty to follow the Mac
DATA_DIR="$SCRIPT_DIR"           # logs/ and reports/ are created here
DISK_NAMES=()                    # "part of the model=NAME"
SHOW_SERIAL=false                # serial numbers stay hidden by default
[ -f "$SCRIPT_DIR/config.local.sh" ] && source "$SCRIPT_DIR/config.local.sh"

[ -n "$SSD_MONITOR_DATA" ] && DATA_DIR="$SSD_MONITOR_DATA"
LOG_DIR="$DATA_DIR/logs"
LOG_FILE="$LOG_DIR/ssd-history.csv"
REPORTS_DIR="$DATA_DIR/reports"

# --- Language ----------------------------------------------------------------

UI_LANG="${SSD_MONITOR_LANG:-$UI_LANG}"
if [ -z "$UI_LANG" ]; then
    UI_LANG=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2s/[^a-z]*\([a-z]*\).*/\1/p')
fi
[ "$UI_LANG" = "es" ] || UI_LANG="en"

# t "English" "Español" -> the text in the current language
t() { if [ "$UI_LANG" = "es" ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

# --- Output ------------------------------------------------------------------

RED=$'\033[0;31m' GREEN=$'\033[0;32m' YELLOW=$'\033[1;33m' BLUE=$'\033[0;34m'
MAGENTA=$'\033[0;35m' CYAN=$'\033[0;36m' WHITE=$'\033[1;37m' BOLD=$'\033[1m' DIM=$'\033[2m' NC=$'\033[0m'

RULE="──────────────────────────────────────────────────────────────────────"

print_header() { printf '\n%s╭%s╮%s\n' "$CYAN" "$RULE" "$NC"
    # Pad by characters, not bytes: printf counts bytes in the C locale
    local pad=$(( ${#RULE} - ${#1} - 2 )); [ "$pad" -lt 0 ] && pad=0
    printf '%s│%s  %s%*s%s│%s\n' "$CYAN" "$BOLD" "$1$NC" "$pad" "" "$CYAN" "$NC"
    printf '%s╰%s╯%s\n\n' "$CYAN" "$RULE" "$NC"; }
print_section() { printf '\n%s▶ %s%s\n%s%s%s\n' "$BOLD$BLUE" "$1" "$NC" "$BLUE" "$RULE" "$NC"; }
print_info()    { printf '  %s•%s %s: %s%s%s\n' "$CYAN" "$NC" "$1" "$WHITE" "$2" "$NC"; }
print_ok()      { printf '  %s✓%s %s: %s%s%s\n' "$GREEN" "$NC" "$1" "$GREEN" "$2" "$NC"; }
print_warning() { printf '  %s⚠%s %s: %s%s%s\n' "$YELLOW" "$NC" "$1" "$YELLOW" "$2" "$NC"; }
print_error()   { printf '  %s✗%s %s: %s%s%s\n' "$RED" "$NC" "$1" "$RED" "$2" "$NC"; }

# print_level <label> <value> <text> <good up to> <fair up to>
print_level() {
    if [ "$2" -le "$4" ]; then print_ok "$1" "$3"
    elif [ "$2" -le "$5" ]; then print_warning "$1" "$3"
    else print_error "$1" "$3"; fi
}

temp_color() { if [ "$1" -lt 50 ]; then printf '%s' "$GREEN"; elif [ "$1" -lt 70 ]; then printf '%s' "$YELLOW"; else printf '%s' "$RED"; fi; }

clear_screen() { [ -t 1 ] && printf '\033c'; }

die() { print_error "$(t Error Error)" "$1" >&2; exit 1; }

# --- Requirements ------------------------------------------------------------

require_tools() {
    command -v jq >/dev/null || die "$(t "jq is missing. Install it with: brew install jq" "falta jq. Instálalo con: brew install jq")"
    command -v smartctl >/dev/null || die "$(t "smartctl is missing. Install it with: brew install smartmontools" "falta smartctl. Instálalo con: brew install smartmontools")"
}

# --- Disk detection ----------------------------------------------------------
# diskN identifiers change with the order in which disks are connected, so
# everything is detected on every run. Parallel arrays, one entry per disk.

plist_json() { plutil -convert json -o - - 2>/dev/null; }

detect_disks() {
    DISK_DEV=() DISK_NAME=() DISK_MODEL=() DISK_BUS=() DISK_SIZE=() DISK_INTERNAL=() DISK_VOLUME=() DISK_TM=()
    local all roles dev row
    all=$(diskutil list -plist 2>/dev/null | plist_json)
    roles=$(diskutil apfs list -plist 2>/dev/null | plist_json)
    [ -n "$roles" ] || roles='{}'
    for dev in $(diskutil list -plist physical 2>/dev/null | plist_json | jq -r '.WholeDisks[]?'); do
        # model, bus, internal, size
        row=$(diskutil info -plist "$dev" 2>/dev/null | plist_json |
            jq -r '[.MediaName, .BusProtocol, (.Internal|tostring), (.Size|tostring)] | map(if . == null or . == "" then "?" else . end) | join("|")')
        [ -n "$row" ] || continue
        local model bus internal size
        IFS='|' read -r model bus internal size <<< "$row"
        [ "$bus" = "Secure Digital" ] && continue

        # First user volume of the disk (mounted ones first), and whether it is a Time Machine one
        local volume name="" mount="" backup=false
        volume=$(jq -r --arg d "$dev" --argjson roles "$roles" '
            def on_disk: test("^" + $d + "s[0-9]+$");
            [ $roles.Containers[]?.Volumes[]? | select((.Roles // []) | index("Backup")) | .DeviceIdentifier ] as $tm
            | [ .AllDisksAndPartitions[]
                | if any(.APFSPhysicalStores[]?; .DeviceIdentifier | on_disk) then .APFSVolumes[]? else empty end ]
              + [ .AllDisksAndPartitions[] | select(.DeviceIdentifier == $d) | .Partitions[]?
                  | select((.Content // "") | test("^(EFI|Apple_APFS.*)$") | not) ]
            | map(select((.OSInternal // false | not) and (.VolumeName // "") != ""
                  and ((.VolumeName | IN("Preboot", "Recovery", "VM", "Update", "EFI")) | not)))
            | sort_by((.MountPoint // "") == "") | .[0] // empty
            | [.VolumeName, (.MountPoint // ""), (.DeviceIdentifier as $v | any($tm[]; . == $v) | tostring)] | join("\u001f")
        ' <<< "$all")
        [ -n "$volume" ] && IFS=$'\037' read -r name mount backup <<< "$volume"

        if [ "$internal" = true ]; then name="INTERNAL" mount="/"; fi
        [ -n "$name" ] || name="$model"
        local pair
        for pair in ${DISK_NAMES[@]+"${DISK_NAMES[@]}"}; do
            case "$model" in *"${pair%=*}"*) name="${pair##*=}" ;; esac
        done
        # A short name that is safe for the CSV and for --disk=
        name=$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]' | LC_ALL=C sed 's/[^A-Z0-9_-]\{1,\}/-/g; s/^-*//; s/-*$//')
        [ -n "$name" ] || name=$(printf '%s' "$dev" | tr '[:lower:]' '[:upper:]')
        local base="$name" n=2
        while disk_index "$name" >/dev/null; do name="$base-$n"; n=$((n + 1)); done

        DISK_DEV+=("$dev") DISK_NAME+=("$name") DISK_MODEL+=("$model") DISK_BUS+=("$bus")
        DISK_SIZE+=("$size") DISK_INTERNAL+=("$internal") DISK_VOLUME+=("$mount") DISK_TM+=("$backup")
    done
    [ ${#DISK_DEV[@]} -gt 0 ] || die "$(t "no disks found" "no se han encontrado discos")"
}

disk_index() {
    local i
    for i in ${DISK_NAME[@]+"${!DISK_NAME[@]}"}; do
        [ "${DISK_NAME[$i]}" = "$1" ] && { echo "$i"; return 0; }
    done
    return 1
}

bus_label() {
    case "$1" in
        "Apple Fabric") t "internal" "interno" ;;
        "PCI-Express")  printf 'NVMe' ;;
        *)              printf '%s' "$1" ;;
    esac
}

disk_desc() {
    local i="$1"
    printf '%s, %s (%s%s)' "${DISK_MODEL[$i]}" "$(format_gb "$(bytes_to_gb "${DISK_SIZE[$i]}")")" "$(bus_label "${DISK_BUS[$i]}")" \
        "$([ "${DISK_TM[$i]}" = true ] && printf ', Time Machine')"
}

# Makes a disk the current one: use_disk <index>
use_disk() {
    CUR="$1" DEV="${DISK_DEV[$1]}" NAME="${DISK_NAME[$1]}" MODEL="${DISK_MODEL[$1]}" BUS="${DISK_BUS[$1]}"
    INTERNAL="${DISK_INTERNAL[$1]}" VOLUME="${DISK_VOLUME[$1]}" IS_TM="${DISK_TM[$1]}"
}

# --- Selection ---------------------------------------------------------------

SELECTED=()   # indexes of the chosen disks

# parse_disk_arg --disk=NAME|N|diskN|internal|external|all. Returns 1 if it is another argument.
parse_disk_arg() {
    case "$1" in --disk=*|-d=*) ;; *) return 1 ;; esac
    local value i
    value=$(printf '%s' "${1#*=}" | tr '[:lower:]' '[:upper:]')
    SELECTED=()
    for i in "${!DISK_DEV[@]}"; do
        case "$value" in
            ALL|TODOS) SELECTED+=("$i") ;;
            INTERNAL|INTERNO) [ "${DISK_INTERNAL[$i]}" = true ] && SELECTED+=("$i") ;;
            EXTERNAL|EXTERNO) [ "${DISK_INTERNAL[$i]}" != true ] && SELECTED+=("$i") ;;
            "${DISK_NAME[$i]}"|"$((i + 1))"|"$(printf '%s' "${DISK_DEV[$i]}" | tr '[:lower:]' '[:upper:]')") SELECTED+=("$i") ;;
        esac
    done
    [ ${#SELECTED[@]} -gt 0 ] || die "$(t "disk not connected" "disco no conectado"): ${1#*=}  ($(t "available" "disponibles"): ${DISK_NAME[*]})"
}

# Without --disk= every connected disk is checked
default_selection() { [ ${#SELECTED[@]} -gt 0 ] || SELECTED=("${!DISK_DEV[@]}"); }

select_disk() {
    local i choice all=$(( ${#DISK_DEV[@]} + 1 ))
    print_header "$(t "Choose a disk" "Elige un disco")"
    for i in "${!DISK_DEV[@]}"; do
        printf '  %s%d%s) %s%s%s  %s%s%s\n' "$GREEN" $((i + 1)) "$NC" "$WHITE" "${DISK_NAME[$i]}" "$NC" "$DIM" "$(disk_desc "$i")" "$NC"
    done
    [ "$all" -gt 2 ] && printf '  %s%d%s) %s%s%s\n' "$GREEN" "$all" "$NC" "$WHITE" "$(t "All of them" "Todos")" "$NC"
    printf '  %s0%s) %s\n\n' "$RED" "$NC" "$(t Quit Salir)"
    while true; do
        read -r -p "$(t "Option" "Opción"): " choice || exit 0
        case "$choice" in
            0|q|s) exit 0 ;;
            ''|*[!0-9]*) ;;
            *) if [ "$choice" -le ${#DISK_DEV[@]} ]; then SELECTED=($((choice - 1))); return
               elif [ "$choice" -eq "$all" ]; then SELECTED=("${!DISK_DEV[@]}"); return; fi ;;
        esac
        printf '%s%s%s\n' "$RED" "$(t "Not a valid option" "Opción no válida")" "$NC"
    done
}

# --- SMART -------------------------------------------------------------------
# Read as JSON: the text output follows the system's number format and breaks
# parsing. The internal Apple SSD exits with status 4, which is not fatal.

load_smart() {
    local json
    # Forget the previous disk, or its values would survive a failed read
    unset ${!SMART_@}
    json=$(smartctl -j -a "$DEV" 2>/dev/null)
    jq -e '.nvme_smart_health_information_log' >/dev/null 2>&1 <<< "$json" || return 1
    eval "$(jq -r '
        .nvme_smart_health_information_log as $h
        | def gb(u): if u == null then null else (u * 512000 / 1e7 | round / 100) end;
        { SMART_MODEL: .model_name, SMART_SERIAL: .serial_number, SMART_FIRMWARE: .firmware_version,
          SMART_NVME_VERSION: .nvme_version.string,
          SMART_STATUS: (if .smart_status.passed == true then "PASSED" elif .smart_status.passed == false then "FAILED" else null end),
          SMART_CRITICAL_WARNING: $h.critical_warning, SMART_TEMP: .temperature.current,
          SMART_TEMP_WARN: .temperature.op_limit_max, SMART_TEMP_CRIT: .temperature.critical_limit_max,
          SMART_TEMP1: $h.temperature_sensors[0], SMART_TEMP2: $h.temperature_sensors[1],
          SMART_SPARE: $h.available_spare, SMART_SPARE_MIN: $h.available_spare_threshold,
          SMART_WEAR: $h.percentage_used, SMART_ERRORS: $h.media_errors, SMART_ERROR_LOG: $h.num_err_log_entries,
          SMART_HOURS: $h.power_on_hours, SMART_CYCLES: $h.power_cycles, SMART_UNSAFE: $h.unsafe_shutdowns,
          SMART_WARN_MIN: $h.warning_temp_time, SMART_CRIT_MIN: $h.critical_comp_time,
          SMART_READ_GB: gb($h.data_units_read), SMART_WRITTEN_GB: gb($h.data_units_written)
        } | to_entries[] | "\(.key)=\(.value // "" | tostring | @sh)"' <<< "$json")"
}

no_smart_note() {
    if [ "$BUS" = USB ]; then t "not available over USB on macOS" "no disponible por USB en macOS"
    else t "this disk does not report NVMe SMART data" "este disco no da datos SMART de NVMe"; fi
}

# 0-100, from the loaded SMART data
health_score() {
    local s=100
    [ "$SMART_STATUS" = PASSED ] || s=$((s - 50))
    if [ "${SMART_WEAR:-0}" -gt 80 ]; then s=$((s - 30)); elif [ "${SMART_WEAR:-0}" -gt 50 ]; then s=$((s - 15)); elif [ "${SMART_WEAR:-0}" -gt 20 ]; then s=$((s - 5)); fi
    if [ "${SMART_TEMP:-0}" -gt 70 ]; then s=$((s - 20)); elif [ "${SMART_TEMP:-0}" -gt 60 ]; then s=$((s - 10)); fi
    [ "${SMART_ERRORS:-0}" -gt 0 ] && s=$((s - 40))
    if [ "${SMART_SPARE:-100}" -lt 50 ]; then s=$((s - 30)); elif [ "${SMART_SPARE:-100}" -lt 90 ]; then s=$((s - 10)); fi
    [ "$s" -lt 0 ] && s=0
    echo "$s"
}

print_score() {
    local s color word bar="" i
    s=$(health_score)
    if [ "$s" -ge 90 ]; then color=$GREEN word=$(t EXCELLENT EXCELENTE)
    elif [ "$s" -ge 70 ]; then color=$YELLOW word=$(t GOOD BUENO)
    elif [ "$s" -ge 50 ]; then color=$YELLOW word=$(t FAIR REGULAR)
    else color=$RED word=$(t CRITICAL CRÍTICO); fi
    for ((i = 0; i < 20; i++)); do if [ $((i * 5)) -lt "$s" ]; then bar="${bar}█"; else bar="${bar}░"; fi; done
    printf '  %s%s  %s/100 · %s%s\n' "$color$BOLD" "$bar" "$s" "$word" "$NC"
}

# --- Numbers, space, TRIM and Time Machine -----------------------------------

bytes_to_gb() { LC_ALL=C awk -v b="$1" 'BEGIN { printf "%.2f", b / 1e9 }'; }

format_gb() {
    [ -n "$1" ] || { printf 'N/A'; return; }
    LC_ALL=C awk -v g="$1" 'BEGIN { if (g >= 1000) printf "%.2f TB", g / 1000; else printf "%.0f GB", g }'
}

# Total, used and free GB plus % used. In APFS the figures are the container's:
# df on "/" only sees the sealed system volume.
load_space() {
    SPACE_TOTAL="" SPACE_USED="" SPACE_FREE="" SPACE_PCT=""
    [ -n "$VOLUME" ] && [ -d "$VOLUME" ] || return 1
    read -r SPACE_TOTAL SPACE_USED SPACE_FREE SPACE_PCT <<< "$(diskutil info -plist "$VOLUME" 2>/dev/null | plist_json | jq -r '
        (.APFSContainerSize // .TotalSize) as $t | (.APFSContainerFree // .FreeSpace) as $f
        | select(($t // 0) > 0) | "\($t / 1e9) \(($t - $f) / 1e9) \($f / 1e9) \(($t - $f) * 100 / $t | round)"')"
    [ -n "$SPACE_PCT" ]
}

nvme_field() { # nvme_field <key>: from system_profiler, for the current disk
    [ -n "$NVME_JSON" ] || NVME_JSON=$(system_profiler -json SPNVMeDataType 2>/dev/null)
    jq -r --arg d "$DEV" --arg k "$1" '[.. | objects | select(.bsd_name? == $d) | .[$k] // empty][0] // empty' <<< "$NVME_JSON"
}

load_time_machine() {
    TM_LATEST=$(tmutil latestbackup 2>/dev/null | sed -nE 's|.*/([0-9-]{10})-([0-9]{2})([0-9]{2})([0-9]{2})\.backup.*|\1 \2:\3:\4|p')
    TM_COUNT=$(tmutil listbackups 2>/dev/null | grep -c '\.backup')
    TM_HOURS=""
    [ -n "$TM_LATEST" ] && TM_HOURS=$(( ($(date +%s) - $(date -j -f "%Y-%m-%d %H:%M:%S" "$TM_LATEST" +%s)) / 3600 ))
}

tm_running() { tmutil status 2>/dev/null | grep -q 'Running = 1'; }

print_time_machine() {
    load_time_machine
    if [ -n "$TM_LATEST" ]; then
        print_level "$(t "Last backup" "Última copia")" "$TM_HOURS" "$TM_LATEST ($(t "${TM_HOURS} h ago" "hace ${TM_HOURS} h"))" 24 168
        print_info "$(t "Backups on the disk" "Copias en el disco")" "$TM_COUNT"
    else
        print_warning "$(t "Last backup" "Última copia")" "$(t "unknown (the terminal may need Full Disk Access)" "desconocida (el terminal puede necesitar Acceso total al disco)")"
    fi
    tm_running && print_info "$(t Status Estado)" "$(t "backup in progress" "copia en curso")"
    return 0
}
