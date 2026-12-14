/*
 * ACAB - when a beacon with a cell speaks up about its own charge.
 *
 * Fed once per 5 s status tick with the percent the status JSON carries ("bat", readBatteryPct in
 * src/beacon-board/main.cpp) and the charging flag beside it ("chg"), so the board and the app
 * read one number. Two warnings, at 10% and at 5%, then a shutdown at empty. Nothing while
 * charging, and nothing on a board with no cell: readBatteryPct returns -1 there (the slim
 * board, a bench board at a few mV), the same value that makes the apps hide the gauge. A board
 * with no cell on USB that reads high (about 4000 mV with BAT+ connected) maps to roughly 70% or
 * more, charging or not, so it stays quiet too.
 *
 * The warning levels and the re-arm margin are the apps' charge-suggestion numbers: TWIN iOS
 * DeviceStatus.swift batteryAdviceSoonPercent, batteryAdviceNowPercent and
 * batteryAdviceRearmMargin, android Models.kt BATTERY_ADVICE_SOON_PERCENT,
 * BATTERY_ADVICE_NOW_PERCENT and BATTERY_ADVICE_REARM_MARGIN. The board beeps when the app's
 * notice turns to "charge soon" and to "plug it in now", and a warning re-arms where that notice
 * eases. Change them together.
 */
#ifndef ACAB_BATTERY_CUE_H
#define ACAB_BATTERY_CUE_H

static constexpr int kAcabBatWarnPct[2]  = {10, 5};
static constexpr int kAcabBatRearmMargin = 7;
// The board turns itself off at or under this percent, on battery only. battery_gauge.h
// reads 0% for a loaded rail under 3.1 V. Past a boot's first reading, which snaps, the shown
// percent reaches 0 only after the raw reading has sat under 1% for six ticks (its -1 per six ticks
// slew), so one load sag cannot trip it. On the recorded discharge the 10% warning comes about 50
// minutes before this power-off and the 5% one a little under 30. The knob if a board browns out before it reads 0%: that board still dies without its
// cue, as every board did before this rule.
static constexpr int kAcabBatEmptyPct = 0;

enum AcabBatteryCue { ACAB_BAT_CUE_NONE, ACAB_BAT_CUE_LOW, ACAB_BAT_CUE_EMPTY };

struct AcabBatteryCueState {
    bool warned[2] = {false, false};   // per kAcabBatWarnPct level: already sounded, not re-armed
    bool seeded = false;               // a valid reading has been seen this boot
};

// One status tick. LOW = play the low-battery warning, EMPTY = play the battery-empty cue and
// power off. Each warning sounds once when the percent reaches its level and stays quiet until
// the percent is kAcabBatRearmMargin above that level (a charge), so a reading that wobbles
// around 10% never chatters. A drop past both levels in one tick sounds once.
//
// warmBoot: the boot was not a physical start (OTA restart, panic, watchdog, brownout; the
// acabPhysicalStart decision the boot jingle reads). Its first reading then records the levels
// the battery is already under without sounding, so a crash loop on a low cell, which anything
// able to crash the board from radio range could drive, cannot make it beep on every boot. A
// level still above the battery keeps its warning. EMPTY is not held back: it ends in a power-off,
// so it cannot repeat.
inline AcabBatteryCue acabBatteryCueStep(AcabBatteryCueState& s, int pct, bool charging,
                                         bool warmBoot) {
    if (pct < 0) return ACAB_BAT_CUE_NONE;
    const bool quiet = warmBoot && !s.seeded;
    s.seeded = true;
    for (int i = 0; i < 2; i++)
        if (pct >= kAcabBatWarnPct[i] + kAcabBatRearmMargin) s.warned[i] = false;
    if (charging) return ACAB_BAT_CUE_NONE;
    if (pct <= kAcabBatEmptyPct) return ACAB_BAT_CUE_EMPTY;
    bool cue = false;
    for (int i = 0; i < 2; i++)
        if (pct <= kAcabBatWarnPct[i] && !s.warned[i]) { s.warned[i] = true; cue = true; }
    return (cue && !quiet) ? ACAB_BAT_CUE_LOW : ACAB_BAT_CUE_NONE;
}

#endif // ACAB_BATTERY_CUE_H
