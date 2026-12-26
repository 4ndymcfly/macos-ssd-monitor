#!/bin/bash
# Full analysis, with an optional speed test.
#   ./check-datos-ssd.sh [--disk=NAME|all] [--speed-test | --fio] [--size=GB] [--yes]
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
require_tools
detect_disks

SPEED="" SIZE_MB=1024 YES=false
FIO_RUNTIME="${FIO_RUNTIME:-10}"   # seconds per timed fio test
for arg in "$@"; do
    case "$arg" in
        --speed-test|-s) SPEED="${SPEED:-dd}" ;;
        --fio) SPEED=fio ;;
        --yes|-y) YES=true ;;
        --size=*)
            [[ "${arg#*=}" =~ ^[1-9][0-9]{0,3}$ ]] || die "$(t "--size needs a whole number of GB, e.g. --size=8" "--size necesita un número entero de GB, p. ej. --size=8")"
            SIZE_MB=$((${arg#*=} * 1024)); SPEED="${SPEED:-dd}" ;;
        *) parse_disk_arg "$arg" || die "$(t "unknown option" "opción desconocida"): $arg" ;;
    esac
done
default_selection

show_disk() {
    print_section "$(t Disk Disco)"
    print_info "$(t Model Modelo)" "$MODEL"
    print_info "$(t Device Dispositivo)" "$DEV"
    print_info "$(t Connection Conexión)" "$(bus_label "$BUS")$(l=$(nvme_field spnvme_linkspeed); [ -n "$l" ] && printf ', PCIe %s %s' "$l" "$(nvme_field spnvme_linkwidth)")"
    if load_smart; then
        print_info Firmware "$SMART_FIRMWARE"
        [ "$SHOW_SERIAL" = true ] && print_info "$(t "Serial number" "Número de serie")" "$SMART_SERIAL"
    fi
    return 0
}

show_health() {
    print_section "$(t Health Salud)"
    if [ "$SMART_STATUS" = PASSED ]; then print_ok "$(t "SMART status" "Estado SMART")" "$SMART_STATUS"; else print_error "$(t "SMART status" "Estado SMART")" "${SMART_STATUS:-?}"; fi
    print_level "$(t "Critical warnings" "Avisos críticos")" "${SMART_CRITICAL_WARNING:-0}" "$(printf '0x%02x' "${SMART_CRITICAL_WARNING:-0}")" 0 0
    print_level "$(t "Wear" "Desgaste")" "${SMART_WEAR:-0}" "${SMART_WEAR:-0}%" 10 50
    [ -n "$SMART_SPARE" ] && print_level "$(t "Spare capacity" "Capacidad de reserva")" $((100 - SMART_SPARE)) "$SMART_SPARE% ($(t minimum mínimo) ${SMART_SPARE_MIN:-?}%)" 10 50
    print_level "$(t "Integrity errors" "Errores de integridad")" "${SMART_ERRORS:-0}" "${SMART_ERRORS:-0}" 0 0
    [ -n "$SMART_ERROR_LOG" ] && print_info "$(t "Error log entries" "Entradas en el registro de errores")" "$SMART_ERROR_LOG"

    print_section "$(t Temperature Temperatura)"
    [ -n "$SMART_TEMP" ] && print_level "$(t Now Ahora)" "$SMART_TEMP" "${SMART_TEMP}°C" 49 69
    [ -n "$SMART_TEMP1" ] && print_info "$(t "Sensors" "Sensores")" "${SMART_TEMP1}°C${SMART_TEMP2:+, ${SMART_TEMP2}°C}"
    [ -n "$SMART_TEMP_WARN" ] && print_info "$(t "Limits" "Límites")" "$(t warning aviso) ${SMART_TEMP_WARN}°C${SMART_TEMP_CRIT:+, $(t critical crítico) ${SMART_TEMP_CRIT}°C}"
    [ -n "$SMART_WARN_MIN" ] && print_level "$(t "Time above the limits" "Tiempo por encima de los límites")" "$SMART_WARN_MIN" "${SMART_WARN_MIN} + ${SMART_CRIT_MIN:-0} min" 0 60

    print_section "$(t Usage Uso)"
    [ -n "$SMART_HOURS" ] && print_info "$(t "Powered on" "Encendido")" "$SMART_HOURS h ($(LC_ALL=C awk -v h="$SMART_HOURS" 'BEGIN { printf "%.1f", h / 24 }') $(t days días))"
    [ -n "$SMART_CYCLES" ] && print_info "$(t "Power cycles" "Ciclos de encendido")" "$SMART_CYCLES"
    [ -n "$SMART_UNSAFE" ] && print_level "$(t "Unsafe shutdowns" "Apagados inseguros")" "$SMART_UNSAFE" "$SMART_UNSAFE" 5 20
    print_info "$(t "Written" "Escritos")" "$(format_gb "$SMART_WRITTEN_GB")"
    print_info "$(t "Read" "Leídos")" "$(format_gb "$SMART_READ_GB")"
}

show_volume() {
    print_section "$(t Volume Volumen)"
    local trim; trim=$(nvme_field spnvme_trim_support)
    if [ "$trim" = Yes ]; then print_ok TRIM "$(t enabled activado)"; else print_info TRIM "${trim:-$(t "not reported" "sin datos")}"; fi
    load_space || { print_warning "$(t Space Espacio)" "$(t "volume not mounted" "volumen no montado")"; return; }
    print_info "$(t "Mounted at" "Montado en")" "$VOLUME"
    print_info "$(t Free Libre)" "$(format_gb "$SPACE_FREE") $(t of de) $(format_gb "$SPACE_TOTAL")"
    print_level "$(t Used Usado)" "$SPACE_PCT" "$SPACE_PCT%" 79 89
}

show_advice() {
    print_section "$(t Summary Resumen)"
    print_score
    echo
    local any=false
    [ "${SMART_ERRORS:-0}" -gt 0 ] && any=true && print_error "$(t "Integrity errors" "Errores de integridad")" "$(t "back up your data now" "haz una copia de tus datos ya")"
    [ "${SMART_TEMP:-0}" -gt 60 ] && any=true && print_warning "$(t Temperature Temperatura)" "$(t "check the ventilation" "revisa la ventilación")"
    [ "${SMART_WEAR:-0}" -gt 50 ] && any=true && print_warning "$(t Wear Desgaste)" "$(t "plan a replacement" "ve pensando en un reemplazo")"
    [ "${SMART_UNSAFE:-0}" -gt 20 ] && [ "$INTERNAL" != true ] && any=true && print_warning "$(t "Unsafe shutdowns" "Apagados inseguros")" "$(t "eject the disk before unplugging it" "expulsa el disco antes de desconectarlo")"
    $any || print_ok "$(t Advice Consejo)" "$(t "nothing to do" "nada que hacer")"
}

# --- Speed -------------------------------------------------------------------

# Reference figures for a sequential test, by type of connection
rate_speed() { # rate_speed <label> <MB/s>
    local good=3000 fair=1500 mbs=${2%.*}
    [ "$INTERNAL" = true ] && good=2000 fair=1000
    [ "$BUS" = USB ] && good=800 fair=350
    if [ "$mbs" -ge "$good" ]; then print_ok "$1" "$(t excellent excelente)"
    elif [ "$mbs" -ge "$fair" ]; then print_warning "$1" "$(t good bueno)"
    else print_error "$1" "$(t "low, check the connection" "bajo, revisa la conexión")"; fi
}

TEST_FILE=""
cleanup() { [ -n "$TEST_FILE" ] && rm -f "$TEST_FILE"; TEST_FILE=""; }
trap cleanup EXIT
trap 'exit 130' INT TERM

now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
mbs_since() { LC_ALL=C awk -v mb="$SIZE_MB" -v a="$1" -v b="$(now)" 'BEGIN { d = b - a; if (d < .001) d = .001; printf "%.0f", mb * 1.048576 / d }'; }

speed_dd() {
    local start write read
    start=$(now)
    dd if=/dev/zero of="$TEST_FILE" bs=1m count="$SIZE_MB" 2>/dev/null && sync || { print_error dd "$(t "write failed" "ha fallado la escritura")"; return 1; }
    write=$(mbs_since "$start")
    print_ok "$(t "Sequential write" "Escritura secuencial")" "$write MB/s"
    printf '  %s%s%s\n' "$DIM" "$(t "Emptying the system cache (needs sudo)…" "Vaciando la caché del sistema (necesita sudo)…")" "$NC"
    local cached=false
    sudo purge || { cached=true; print_warning "$(t Cache Caché)" "$(t "not emptied: the read figure will be too high" "sin vaciar: la lectura saldrá demasiado alta")"; }
    start=$(now)
    dd if="$TEST_FILE" of=/dev/null bs=1m 2>/dev/null
    read=$(mbs_since "$start")
    print_ok "$(t "Sequential read" "Lectura secuencial")" "$read MB/s"
    echo
    rate_speed "$(t Write Escritura)" "$write"
    $cached || rate_speed "$(t Read Lectura)" "$read"
}

fio_job() { # fio_job <label> <rw> <block size> <queue depth> <read|write> [timed]
    local extra=() out mbs iops avg p99
    [ -n "$6" ] && extra=(--time_based --runtime="$FIO_RUNTIME")
    out=$(fio --name="$2" --filename="$TEST_FILE" --size="${SIZE_MB}m" --rw="$2" --bs="$3" --iodepth="$4" \
        --ioengine=posixaio --direct=1 --numjobs=1 ${extra[@]+"${extra[@]}"} --output-format=json 2>/dev/null |
        jq -r --arg d "$5" '.jobs[0] | select(.error == 0) | .[$d]
            | "\(.bw * 1024 / 1e6 | round) \(.iops | round) \(.clat_ns.mean / 1000 | round) \((.clat_ns.percentile["99.000000"] // 0) / 1000 | round)"' 2>/dev/null)
    [ -n "$out" ] || { print_error "$1" "$(t "fio failed" "fio ha fallado")"; FIO_MBS=""; return 1; }
    read -r mbs iops avg p99 <<< "$out"
    print_ok "$1" "$mbs MB/s  ·  $iops IOPS  ·  $avg µs, p99 $p99 µs"
    FIO_MBS=$mbs
}

speed_fio() {
    local write read
    fio_job "$(t "Sequential write" "Escritura secuencial")" write 1m 8 write || return 1
    write=$FIO_MBS
    fio_job "$(t "Sequential read" "Lectura secuencial")" read 1m 8 read timed; read=$FIO_MBS
    fio_job "$(t "Random read, 4K" "Lectura aleatoria, 4K")" randread 4k 32 read timed
    fio_job "$(t "Random write, 4K" "Escritura aleatoria, 4K")" randwrite 4k 32 write timed
    echo
    rate_speed "$(t Write Escritura)" "$write"
    [ -n "$read" ] && rate_speed "$(t Read Lectura)" "$read"
}

speed_test() {
    print_section "$(t "Speed test" "Test de velocidad") ($SPEED)"
    local folder="$VOLUME" free_mb
    [ "$INTERNAL" = true ] && folder="${TMPDIR:-/tmp}"
    [ "$IS_TM" = true ] && { print_warning "$(t Skipped Omitido)" "$(t "nothing is written to a Time Machine disk" "en un disco de Time Machine no se escribe nada")"; return; }
    [ -n "$folder" ] && [ -w "$folder" ] || { print_warning "$(t Skipped Omitido)" "$(t "no writable volume" "no hay un volumen en el que escribir")"; return; }
    [ "$SPEED" = fio ] && ! command -v fio >/dev/null && { print_error fio "$(t "not installed: brew install fio" "no está instalado: brew install fio")"; return; }
    free_mb=$(($(df -Pk "$folder" | awk 'NR == 2 { print $4 }') / 1024))
    [ "$free_mb" -ge $((SIZE_MB + 5120)) ] || { print_error "$(t Space Espacio)" "$(t "not enough free space" "no hay espacio libre suficiente")"; return; }
    if ! $YES; then
        local reply
        read -r -p "  $(t "This writes $((SIZE_MB / 1024)) GB to $NAME. Continue? [y/N]" "Se escribirán $((SIZE_MB / 1024)) GB en $NAME. ¿Continuar? [s/N]") " reply
        [[ "$reply" =~ ^[YySs]$ ]] || return
    fi
    TEST_FILE=$(mktemp "${folder%/}/.ssd-monitor.XXXXXX") || { TEST_FILE=""; return 1; }
    "speed_$SPEED"
    cleanup
}

for i in "${SELECTED[@]}"; do
    use_disk "$i"
    print_header "$NAME"
    show_disk
    if [ -n "$SMART_STATUS" ]; then show_health; else print_warning SMART "$(no_smart_note)"; fi
    show_volume
    [ "$IS_TM" = true ] && { print_section "Time Machine"; print_time_machine; }
    [ -n "$SPEED" ] && speed_test
    [ -n "$SMART_STATUS" ] && show_advice
done
echo
