#!/usr/bin/env bash
# Host regression tests for the detection classifiers.
#
# WHY THIS EXISTS: the classifiers are pure functions over an advert buffer, so they can be tested
# on a laptop in under a second, with no board and no drive. That matters because a classifier
# regression COMPILES FINE and only shows up in the field as "it stopped detecting things" - which
# is the one failure this product cannot afford and the one you are least likely to notice.
#
# Added 2026-07-31 after glassesClassifyBLE was restructured from return-on-first-match to
# score-and-keep. That change was invisible to the compiler and to five rounds of code review.
#
#   ./run.sh             # build + run every test
#   ./run.sh --sanitize  # the same suites under AddressSanitizer + UndefinedBehaviorSanitizer
set -euo pipefail
cd "$(dirname "$0")"
CORE="../../lib/acab_core"
fail=0
# Per-run binary dir: a fixed /tmp/test_<name> was shared by every run and checkout, so two
# overlapping runs could execute each other's binary and report a false result.
out="$(mktemp -d)"; trap 'rm -rf "$out"' EXIT
san=""
if [ "${1:-}" = "--sanitize" ]; then
    # The classifiers and line parsers these suites drive take bytes straight off the air, and a
    # memory error or undefined behaviour there passes the plain build silently. Leaks are not the
    # target, and Linux ASan reports them by default while macOS does not, so leak checks stay off.
    san="-fsanitize=address,undefined -fno-sanitize-recover=undefined -fno-omit-frame-pointer -g -O1"
    export ASAN_OPTIONS=detect_leaks=0
fi
# Print acab_scanner.cpp (or the core file named in $3) from the line starting with $1 up to the
# line starting with $2, or fail.
cut_scanner() {
    awk -v from="$1" -v to="$2" 'index($0, from) == 1 { on = 1 }
        on && index($0, to) == 1 { found = 1; exit }
        on { print }
        END { exit !found }' "${CORE}/${3:-acab_scanner.cpp}"
}
for t in test_*.cpp; do
    stem="${t#test_}"; stem="${stem%.cpp}"
    src="${CORE}/${stem}_detect.cpp"
    extra_flags=""
    if [ "$stem" = "det_log" ]; then
        # det_log is a full subsystem rather than a classifier, but the host flash,
        # Preferences, crypto, BLE, and FreeRTOS stubs let us compile its real source.
        src="${CORE}/det_log.cpp"
        extra_flags="-DACAB_HOST_TEST -pthread"
    fi
    if [ "$stem" = "acab_scanner" ]; then
        # The scanner needs the radios, so this suite compiles only its dedup, gate, sink and
        # owner-session text, cut from the live source here: never a committed copy.
        src="${CORE}/det_log.cpp"
        extra_flags="-DACAB_HOST_TEST -pthread -Wno-unused -I$out"
        if ! { cut_scanner 'static AcabScannerConfig  gCfg;' 'static const char* const SELF_BLE_NAMES[]' &&
               cut_scanner 'bool acabScannerBlockCaptureForOwnerSession() {' 'static SemaphoreHandle_t gCmdSinkMux'
             } > "$out/acab_scanner_cut.inc"; then
            echo "!! $t: a marker cut_scanner cuts by is gone from acab_scanner.cpp"; fail=1; continue
        fi
    fi
    if [ "$stem" = "link_action_lease" ]; then
        # Deterministically blocks a simulated disconnect boundary behind an in-flight physical
        # action callback, so the real check->action lease is exercised across two host threads.
        extra_flags="-pthread"
    fi
    if [ "$stem" = "coredump_report" ]; then
        # Compile the real IDF-facing state machine against deterministic esp_core_dump seams.
        src="${CORE}/coredump_report.cpp"
        extra_flags="-DACAB_HOST_TEST"
    fi
    if [ "$stem" = "alerts" ]; then
        # The test includes the real beacon-board alerts.cpp directly so it can exercise the
        # file-private tone helpers with host PWM/GPIO spies. Do not compile a second source copy.
        src=""
        extra_flags="-DACAB_HOST_TEST"
    elif [ "$stem" = "live_notify" ]; then
        # The real notifyCap, serializeDetection and acabBleNotifyDetection, cut from the live
        # source, with the real ArduinoJson: the row sizes are the whole point. The library is the
        # copy PlatformIO fetched for the build, so build (or `pio pkg install`) once first.
        src=""
        aj="$(ls -d ../../.pio/libdeps/*/ArduinoJson/src 2>/dev/null | head -1 || true)"
        if [ -z "$aj" ]; then
            echo "!! $t: no ArduinoJson under firmware/.pio/libdeps (run pio run, or pio pkg install -e beacon-board, in firmware/)"; fail=1; continue
        fi
        extra_flags="-Wno-unused -I$out -I$aj"
        if ! { cut_scanner 'static size_t notifyCap() {' '// Queue one Detection-characteristic notification' acab_ble_service.cpp &&
               cut_scanner 'static size_t serializeDetection(' '// Drive the offline-buffer replay' acab_ble_service.cpp &&
               cut_scanner 'void acabBleNotifyDetection(' 'void acabBleStartAdvertising() {' acab_ble_service.cpp
             } > "$out/live_notify_cut.inc"; then
            echo "!! $t: a marker the live-notify cut uses is gone from acab_ble_service.cpp"; fail=1; continue
        fi
    elif [ "$stem" = "mesh_link" ]; then
        # Same shape for the mesh-detect uplink: the test includes the real mesh_link.cpp so it
        # can drive the file-private buildText and read a host UART spy. No second source copy.
        src=""
    elif [ ! -f "$src" ]; then
        # HEADER-ONLY SUITE. Not every testable unit is a classifier with a matching
        # <name>_detect.cpp: sink_claim.h is a pure decision extracted from acab_scanner.cpp
        # precisely so it can be tested without Arduino or FreeRTOS. Compile the test alone when
        # the unit under test is a header. Anything else is still a hard error - a typo'd suite
        # name silently compiling nothing is exactly the "the suite is smaller than I thought"
        # failure this script's header warns about.
        if [ -f "${CORE}/${stem}.h" ]; then
            src=""
        else
            echo "!! no source for $t (looked for $src and ${CORE}/${stem}.h)"; fail=1; continue
        fi
    fi
    echo ">> $t"
    # A COMPILE failure must be recorded and skipped, not fatal. Under `set -e` a bare g++ here
    # aborted the whole script on the first broken file, so the remaining tests never ran and the
    # log just stopped. That was survivable while this was one file run by hand; it is not now
    # that the suite has grown (ls test_*.cpp for the current count) and CI invokes this script,
    # where a truncated log reads as "the suite
    # is smaller than I thought" rather than "it died early". A failing test RUN already used
    # `|| fail=1` and continued, so this only makes the two paths behave the same way.
    g++ -std=c++17 -Wall ${san:+$san} ${extra_flags:+$extra_flags} -I"$CORE" -Istubs -o "$out/${t%.cpp}" "$t" ${src:+"$src"} \
        || { echo "!! COMPILE FAILED: $t"; fail=1; continue; }
    "$out/${t%.cpp}" || fail=1
done
exit $fail
