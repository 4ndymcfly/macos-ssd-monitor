#!/bin/bash
# Runs every script against made-up disks, in both languages. Touches no real disk.
cd "$(dirname "$0")/.." || exit 1
fail=0 n=0
ROOT=$(mktemp -d); trap 'find "$ROOT" -delete' EXIT
export MOCK_ROOT="$ROOT/vol" PATH="$PWD/tests/mock:$PATH"
mkdir -p "$MOCK_ROOT/Photos" "$MOCK_ROOT/Backup"

new() { SSD_MONITOR_DATA=$(mktemp -d "$ROOT/data.XXXX") MOCK_CALLS=$(mktemp "$ROOT/calls.XXXX"); export SSD_MONITOR_DATA MOCK_CALLS SCENE="$1"; }
has()  { n=$((n + 1)); grep -qE -- "$1" <<< "$out" || { fail=1; printf 'FAIL [%s/%s] missing: %s\n%s\n' "$SSD_MONITOR_LANG" "$SCENE" "$1" "$out"; }; }
hasnt() { n=$((n + 1)); ! grep -qE -- "$1" <<< "$out" || { fail=1; printf 'FAIL [%s/%s] unexpected: %s\n%s\n' "$SSD_MONITOR_LANG" "$SCENE" "$1" "$out"; }; }
ok()   { n=$((n + 1)); "$@" || { fail=1; printf 'FAIL [%s/%s] %s\n' "$SSD_MONITOR_LANG" "$SCENE" "$*"; }; }
r()    { out=$("$@" 2>&1 | sed $'s/\033\\[[0-9;]*m//g; s/\033c//g'); }
w()    { [ "$SSD_MONITOR_LANG" = es ] && echo "$2" || echo "$1"; }

if [ -z "$1" ]; then   # both languages at once
    "$0" en & "$0" es & wait %1; a=$?; wait %2 && exit $a; exit 1
fi
for f in *.sh; do ok /bin/bash -n "$f"; done
for SSD_MONITOR_LANG in "$1"; do
    MOCK_SLEEP=$([ "$1" = en ] && echo 301 || echo 302); export MOCK_SLEEP
    export SSD_MONITOR_LANG
    new normal
    r ./quick-check.sh;                 has INTERNAL; has 'PHOTOS .*NVMe'; has 'BACKUP .*USB, Time Machine'; has "$(w wear desgaste | tr wd WD): 2%"; has '100/100'; has '\(3 h|hace 3 h'
    ok [ "$(grep -c '/100' <<< "$out")" -eq 2 ]   # the USB disk must not inherit the previous one's SMART data
    r ./quick-check.sh --disk=photos;   has PHOTOS; hasnt INTERNAL
    r ./quick-check.sh --disk=disk6;    has BACKUP; hasnt '/100'
    r ./quick-check.sh --disk=2;        has PHOTOS; hasnt BACKUP
    r ./quick-check.sh --disk=nope;     has "$(w 'not connected' 'no conectado')"
    r ./check-datos-ssd.sh;             has 'PCIe 16.0 GT/s x4'; has '9.92 TB|4.97 TB'; hasnt SECRET; hasnt 'mock:'
    ./track-ssd-history.sh >/dev/null; ./track-ssd-history.sh > /dev/null
    ok [ "$(wc -l < "$SSD_MONITOR_DATA/logs/ssd-history.csv")" -eq 5 ]
    ok [ "$(awk -F, 'NF != 16' "$SSD_MONITOR_DATA/logs/ssd-history.csv" | wc -l)" -eq 0 ]
    r ./view-history.sh;                has 'PHOTOS +[0-9-]{10}'; has "$(w 'nothing to worry' 'nada preocupante')"; hasnt 'not found'
    r ./view-history.sh --disk=photos;  hasnt INTERNAL
    r ./check-datos-ssd.sh --disk=photos --speed-test --yes; has "$(w 'Sequential read' 'Lectura secuencial'): [0-9]+ MB/s"
    r ./check-datos-ssd.sh --disk=photos --fio --size=2 --yes; has '6850 MB/s  ·  6533 IOPS'
    r ./check-datos-ssd.sh --disk=backup --fio --yes; has "$(w 'nothing is written' 'no se escribe nada')"
    r ./check-datos-ssd.sh --size=1x;   has '--size'
    r ./check-datos-ssd.sh --disk=photos --speed-test < /dev/null; hasnt 'MB/s'
    ok [ -z "$(ls -A "$MOCK_ROOT/Photos")" ]
    new failing;   r ./check-datos-ssd.sh --disk=photos; has FAILED; has '0/100'; has "$(w 'back up your data' 'haz una copia')"
    new unmounted; r ./quick-check.sh; has PHOTOS; has "$(w 'not mounted' 'no montado')"
    new twins;     r ./quick-check.sh; has 'BACKUP '; has 'BACKUP-2 '
    new oddname;   ./track-ssd-history.sh > /dev/null; r ./quick-check.sh --disk=disk4; has 'MY-ODD-DISK'; ok [ ! -e "$MOCK_ROOT/pwned" ]
    ok [ "$(awk -F, 'NF != 16' "$SSD_MONITOR_DATA/logs/ssd-history.csv" | wc -l)" -eq 0 ]
    new internal;  r ./quick-check.sh; has INTERNAL; hasnt PHOTOS
    new none;      r ./quick-check.sh; has "$(w 'no disks' 'no se han encontrado')"
    new interrupt; r ./check-datos-ssd.sh --disk=photos --speed-test --yes; ok [ -z "$(ls -A "$MOCK_ROOT/Photos")" ]
    new normal;    r ./view-history.sh; has track-ssd-history

    # Dashboard: every option, by keyboard
    new normal
    r ./ssd-dashboard.sh <<< $'4\n1\n\n2\n\n4\n\n5\n\n7\n\n8\n\n0'
    has PHOTOS; has "$(w 'Nothing|nothing' nada)"; hasnt 'mock:'; hasnt SECRET
    ok [ "$(ls "$SSD_MONITOR_DATA/reports" | wc -l)" -eq 3 ]
    ok [ -z "$(grep -l SECRET "$SSD_MONITOR_DATA"/reports/*)" ]
    r ./ssd-dashboard.sh <<< $'2\n9\ny\n\n0'; ok grep -q 'diskutil eject disk4' "$MOCK_CALLS"; ok [ "$(grep -c 'diskutil eject' "$MOCK_CALLS")" -eq 1 ]
    r ./ssd-dashboard.sh <<< $'1\n9\n0';      ok [ "$(grep -c 'diskutil eject' "$MOCK_CALLS")" -eq 1 ]
    new copying; r ./ssd-dashboard.sh <<< $'3\n9\n\n0'; ok [ "$(grep -c 'diskutil eject' "$MOCK_CALLS")" -eq 0 ]
    new normal; before=$(pgrep -f "sleep $MOCK_SLEEP" | wc -l)
    { printf '2\nm\n'; sleep 1; printf '\n0\n'; } | ./ssd-dashboard.sh > /dev/null 2>&1; sleep 0.3
    ok [ "$(pgrep -f "sleep $MOCK_SLEEP" | wc -l)" -eq "$before" ]
    ok grep -q 'disk4s1 terminated' "$SSD_MONITOR_DATA"/logs/*_disconnect.log
    ok [ "$(grep -c disk44 "$SSD_MONITOR_DATA"/logs/*_disconnect.log)" -eq 0 ]

    # Aliases: right file, no duplicates, clean removal
    H="$ROOT/home $SSD_MONITOR_LANG"; mkdir -p "$H"; printf 'export A=1\n' > "$H/.zshrc"
    for _ in 1 2; do env -u ZDOTDIR HOME="$H" SHELL=/bin/zsh ./setup-aliases.sh > /dev/null; done
    ok [ "$(grep -c '^alias ssd=' "$H/.zshrc")" -eq 1 ]
    ok zsh -n "$H/.zshrc"
    out=$(zsh -fc "source '$H/.zshrc'; eval 'ssd-quick --disk=photos'" 2>&1); has PHOTOS
    sleep 1; env -u ZDOTDIR HOME="$H" SHELL=/bin/zsh ./setup-aliases.sh --remove > /dev/null; ok [ "$(cat "$H/.zshrc")" = 'export A=1' ]
done
[ "$fail" -eq 0 ] && echo "OK ($1): $n checks" || exit 1
