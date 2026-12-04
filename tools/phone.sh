#!/bin/bash
# Drives Griha on the jailbroken iPhone over SSH (host alias "iphone-root", TrollStore installed).
#
#   phone.sh install <Griha.ipa>   copy the IPA over and install it with TrollStore's helper
#   phone.sh container             print the app's data container
#   phone.sh open [where]          open Griha (building | bills | notes | setup | floor/f3 | year)
#   phone.sh enable | disable      create / remove the test-hook marker (Library/Caches/griha-diag)
#   phone.sh selftest              run the self-test (phone unlocked, hooks enabled) and print its log
#   phone.sh pull <file> <dest>    copy a file from the app's Library/Caches (e.g. selftest-flat.jpg)
#   phone.sh pass [seconds] [bill id ...]
#                                  ONE go for a locked phone: waits (default 300 s) until someone unlocks it, opens
#                                  Griha, runs the self-test with the hooks on, then switches them off again;
#                                  the log and the flattened test page land in ./shots (GRIHA_OUT to change).
#                                  Bill ids: those saved bills are read again with this build's reader; their logs
#                                  hold the bills' text, so they go to GRIHA_PRIVATE (a folder OUTSIDE the repo).
set -u
SSH="${GRIHA_SSH:-ssh -o BatchMode=yes -o ConnectTimeout=12 -o ServerAliveInterval=15 ${GRIHA_PHONE:-iphone-root}}"
BID=com.cobradarsh.griha
ROOT="${GRIHA_ROOT-/rootfs}"

container() {
    $SSH "grep -l -a $BID $ROOT/var/mobile/Containers/Data/Application/*/.com.apple.mobile_container_manager.metadata.plist 2>/dev/null | head -1 | sed 's#/\.com\.apple\.mobile_container_manager\.metadata\.plist##'"
}

case "${1:-}" in
    install)
        [ -f "${2:-}" ] || { echo "usage: phone.sh install <Griha.ipa>"; exit 2; }
        $SSH "cat > $ROOT/var/tmp/Griha.ipa" < "$2" || exit 1
        $SSH "HELPER=\$(ls -d $ROOT/var/containers/Bundle/Application/*/TrollStore.app/trollstorehelper | head -1); \
              \"\$HELPER\" install /var/tmp/Griha.ipa 2>&1 | tail -2; echo helper-exit=\$?; \
              rm -f $ROOT/var/tmp/Griha.ipa; ls -d $ROOT/var/containers/Bundle/Application/*/Griha.app"
        ;;
    container) container ;;
    open)
        $SSH "uiopen 'griha://${2:-building}'; echo uiopen-exit=\$?"
        ;;
    enable|disable)
        C=$(container)
        [ -n "$C" ] || { echo "Griha has no data container yet: open it once first"; exit 1; }
        if [ "$1" = enable ]; then $SSH "touch '$C/Library/Caches/griha-diag' && chown mobile:mobile '$C/Library/Caches/griha-diag' && echo enabled"
        else $SSH "rm -f '$C/Library/Caches/griha-diag'; echo disabled"; fi
        ;;
    selftest)
        C=$(container)
        [ -n "$C" ] || { echo "no container"; exit 1; }
        $SSH "rm -f '$C/Library/Caches/griha-selftest.log'; uiopen 'griha://_diag/selftest'; echo uiopen-exit=\$?"
        for i in $(seq 1 20); do
            sleep 3
            if $SSH "grep -q 'SELFTEST DONE' '$C/Library/Caches/griha-selftest.log' 2>/dev/null"; then break; fi
        done
        $SSH "cat '$C/Library/Caches/griha-selftest.log' 2>/dev/null || echo 'no log: was the phone unlocked and the marker enabled?'"
        ;;
    pull)
        C=$(container)
        $SSH "cat '$C/Library/Caches/$2'" > "$3" && ls -la "$3"
        ;;
    pass)
        shift
        WAITS="${1:-300}"; [ $# -gt 0 ] && shift
        IDS="$*"
        if [ -n "$IDS" ] && [ -z "${GRIHA_PRIVATE:-}" ]; then
            echo "reading saved bills: set GRIHA_PRIVATE to a folder outside the repo (the logs hold the bills' text)"; exit 2
        fi
        OUT="${GRIHA_OUT:-shots}"; mkdir -p "$OUT"
        tr -d '\r' < "$(dirname "$0")/phone_pass.sh" | $SSH "cat > $ROOT/var/tmp/griha-pass.sh" || exit 1
        $SSH "bash $ROOT/var/tmp/griha-pass.sh '$ROOT' '$WAITS' $IDS"
        R=$?
        C=$(container)
        if [ -n "$C" ]; then
            $SSH "cat '$C/Library/Caches/griha-selftest.log'" > "$OUT/phone-selftest.log" 2>/dev/null
            $SSH "cat '$C/Library/Caches/selftest-flat.jpg'" > "$OUT/phone-selftest-flat.jpg" 2>/dev/null
            for name in $($SSH "ls '$C/Library/Caches/' | grep '^griha-snap-.*[.]png\$'"); do
                $SSH "cat '$C/Library/Caches/$name'" > "$OUT/phone-${name#griha-snap-}" && $SSH "rm -f '$C/Library/Caches/$name'"
            done
            for id in $IDS; do
                case "$id" in *[!A-Za-z0-9-]*) continue ;; esac
                $SSH "cat '$C/Library/Caches/griha-read-$id.log'" > "$GRIHA_PRIVATE/read-$id.log" 2>/dev/null
                $SSH "rm -f '$C/Library/Caches/griha-read-$id.log'"
            done
            $SSH "cd '$C/Library/Caches' && rm -f griha-diag selftest-flat.jpg griha-snap.log state.log"
            cat "$OUT/phone-selftest.log" 2>/dev/null
        fi
        $SSH "rm -f $ROOT/var/tmp/griha-pass.sh"
        echo "pass-exit=$R"
        exit $R
        ;;
    *) sed -n '2,16p' "$0"; exit 2 ;;
esac
