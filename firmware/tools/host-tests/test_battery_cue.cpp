// Host regression for battery_cue.h: when a beacon with a cell plays its low-battery warning and
// when it turns itself off at empty. Each case walks a sequence of status ticks through the real
// rule and counts what it asked for.
#include <cstdio>
#include "battery_cue.h"

static int failures = 0;

static void check(const char* label, bool ok) {
    std::printf("  %-72s %s\n", label, ok ? "PASS" : "**FAIL**");
    if (!ok) failures++;
}

struct Tick { int pct; bool charging; };

// Run ticks through a fresh state; count LOW and EMPTY answers.
static void run(const Tick* t, int n, bool warmBoot, int* lows, int* empties) {
    AcabBatteryCueState s;
    *lows = *empties = 0;
    for (int i = 0; i < n; i++) {
        AcabBatteryCue c = acabBatteryCueStep(s, t[i].pct, t[i].charging, warmBoot);
        if (c == ACAB_BAT_CUE_LOW) ++*lows;
        if (c == ACAB_BAT_CUE_EMPTY) ++*empties;
    }
}
#define RUN(arr, warm) run(arr, (int)(sizeof(arr) / sizeof(arr[0])), warm, &lows, &empties)

int main() {
    std::printf("\n=== battery cue (low-battery warning, battery-empty shutdown) ===\n");
    int lows, empties;

    const Tick noCell[] = {{-1, false}, {-1, true}, {-1, false}};
    RUN(noCell, false);
    check("no cell (percent -1): never a warning, never a shutdown", lows == 0 && empties == 0);

    const Tick drain[] = {{40, false}, {11, false}, {10, false}, {10, false}, {9, false},
                          {6, false}, {5, false}, {4, false}, {1, false}};
    RUN(drain, false);
    check("a drain sounds once at 10% and once at 5%, not every tick", lows == 2 && empties == 0);

    const Tick wobble[] = {{10, false}, {11, false}, {10, false}, {12, false}, {9, false},
                           {16, false}, {10, false}};
    RUN(wobble, false);
    check("a reading wobbling up to 16% around 10% sounds once", lows == 1);

    const Tick recharge[] = {{10, false}, {17, false}, {10, false}};
    RUN(recharge, false);
    check("10% re-arms at 17% (level + margin) and sounds again", lows == 2);

    const Tick rearm5[] = {{5, false}, {11, false}, {5, false}, {12, false}, {5, false}};
    RUN(rearm5, false);
    // 5: both levels. 11: neither re-arms. 5: quiet. 12: 5% re-arms. 5: sounds.
    check("5% re-arms at 12%, not at 11%", lows == 2);

    const Tick skip[] = {{12, false}, {4, false}, {3, false}};
    RUN(skip, false);
    check("a drop past both levels in one tick sounds once", lows == 1);

    const Tick usb[] = {{8, true}, {4, true}, {0, true}, {0, true}};
    RUN(usb, false);
    check("charging: no warning and no shutdown, even at 0%", lows == 0 && empties == 0);

    const Tick unplug[] = {{8, true}, {8, false}};
    RUN(unplug, false);
    check("unplugged at 8%: the warning it never gave sounds then", lows == 1);

    const Tick empty[] = {{3, false}, {0, false}};
    RUN(empty, false);
    check("0% on battery asks for the shutdown", empties == 1);

    const Tick warmLow[] = {{8, false}, {8, false}, {5, false}};
    RUN(warmLow, true);
    check("warm boot at 8%: quiet for 10%, still warns at 5%", lows == 1);

    const Tick physLow[] = {{8, false}};
    RUN(physLow, false);
    check("physical start at 8% warns at once", lows == 1);

    const Tick warmEmpty[] = {{0, false}};
    RUN(warmEmpty, true);
    check("warm boot at 0% still shuts down", empties == 1);

    const Tick warmUsb[] = {{8, true}, {8, false}};
    RUN(warmUsb, true);
    check("warm boot on USB, then unplugged at 8%: the seed tick was the USB one",
          lows == 1);

    std::printf("\n%d failure(s)\n", failures);
    return failures ? 1 : 0;
}
