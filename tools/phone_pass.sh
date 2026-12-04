#!/usr/bin/bash
# Runs ON the phone; `tools/phone.sh pass` copies it there and starts it.
#
# Nothing can be opened on a locked phone, nothing over SSH tells locked from unlocked, and the phone locks itself
# again within a minute. So the check is one go: keep asking the phone to open Griha until it does (someone
# unlocked it), switch the test hooks on, run the self-test, switch the hooks off. Only Library/Caches is touched;
# the owner's records (Documents) are never read out or changed.
#
#   phone_pass.sh <root prefix, e.g. /rootfs> [seconds to wait for the unlock, default 300] [bill id ...]
ROOT="${1-/rootfs}"; WAIT="${2:-300}"
shift 2 2>/dev/null
BILLS="$*"      # saved bills to read again with this build's reader (their logs hold the bills' text)
BID=com.cobradarsh.griha

running() { launchctl list 2>/dev/null | grep -q "UIKitApplication:$BID"; }
container() {
    grep -l -a "$BID" "$ROOT"/var/mobile/Containers/Data/Application/*/.com.apple.mobile_container_manager.metadata.plist 2>/dev/null \
        | head -1 | sed 's#/\.com\.apple\.mobile_container_manager\.metadata\.plist##'
}

killall -9 Griha 2>/dev/null
sleep 0.5
opened=0
while [ $SECONDS -lt "$WAIT" ]; do
    uiopen griha://building >/dev/null 2>&1
    i=0
    while [ $i -lt 8 ]; do
        if running; then opened=1; break; fi
        sleep 0.5; i=$((i + 1))
    done
    [ $opened -eq 1 ] && break
    sleep 3
done
[ $opened -eq 1 ] || { echo "NOT-OPENED in ${WAIT}s: the phone stayed locked"; exit 4; }
echo "OPENED after ${SECONDS}s of waiting"

C="$(container)"
[ -n "$C" ] && [ -d "$C/Library/Caches" ] || { echo "STOP: Griha has no data container"; exit 2; }
K="$C/Library/Caches"
rm -f "$K/griha-selftest.log" "$K/selftest-flat.jpg"
touch "$K/griha-diag" && chown mobile:mobile "$K/griha-diag"
sleep 1
uiopen griha://_diag/selftest >/dev/null 2>&1
i=0
while [ $i -lt 90 ]; do
    grep -q 'SELFTEST DONE' "$K/griha-selftest.log" 2>/dev/null && break
    sleep 1; i=$((i + 1))
done
grep -q 'SELFTEST DONE' "$K/griha-selftest.log" 2>/dev/null || { rm -f "$K/griha-diag"; echo "NO-RESULT: the self-test did not finish (did the phone lock again?)"; exit 6; }
echo "SELFTEST finished after $((SECONDS))s"

# What the app holds, as counts only (never names or amounts), to see that an update kept the records.
rm -f "$K/state.log"
uiopen griha://_diag/state >/dev/null 2>&1
i=0
while [ $i -lt 20 ] && [ ! -s "$K/state.log" ]; do sleep 0.5; i=$((i + 1)); done
echo "STATE $(cat "$K/state.log" 2>/dev/null || echo 'no answer')"

# Saved bills read again: what the recogniser sees and what the reader makes of it.
for id in $BILLS; do
    case "$id" in *[!A-Za-z0-9-]*) echo "skipping a bad id"; continue ;; esac
    rm -f "$K/griha-read-$id.log"
    uiopen "griha://_diag/readbill/$id" >/dev/null 2>&1
    i=0
    while [ $i -lt 60 ]; do
        grep -q 'READ DONE' "$K/griha-read-$id.log" 2>/dev/null && break
        sleep 1; i=$((i + 1))
    done
    if grep -q 'READ DONE' "$K/griha-read-$id.log" 2>/dev/null; then echo "read $id: done"; else echo "read $id: no answer"; fi
done

# Pictures of a few screens as iOS draws them on this phone. The app refuses (see griha-snap.log) once it holds
# the owner's records, so these only ever show an empty building.
rm -f "$K/griha-snap.log"
for step in building:building floor/f3:floor-3rd bills:bills notes:notes setup:setup; do
    where="${step%%:*}"; name="${step##*:}"
    uiopen "griha://$where" >/dev/null 2>&1
    sleep 1.2
    uiopen "griha://_diag/snapshot/$name" >/dev/null 2>&1
    i=0
    while [ $i -lt 16 ]; do
        grep -q "^$name " "$K/griha-snap.log" 2>/dev/null && break
        sleep 0.5; i=$((i + 1))
    done
    grep "^$name " "$K/griha-snap.log" 2>/dev/null || echo "$name: no answer"
done
uiopen griha://building >/dev/null 2>&1
rm -f "$K/griha-diag" "$K/state.log"
exit 0
