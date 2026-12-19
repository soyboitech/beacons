/*
 * ACAB - cell voltage to the battery percent a beacon reports.
 *
 * The curve is one recorded full discharge of a rev-B board under its normal scan load (2026-12-13,
 * 506 minutes from a full charge to the power-off at 0%, one reading a minute). Each point is the
 * voltage at which that share of the run was left, so the percent falls evenly with time: about
 * 1 point per 5 minutes from top to bottom. The charge before it was recorded the same way, and from
 * 20% up the charger held the rail 82 to 105 mV above the discharge curve, so one fixed offset turns
 * a charging reading into the same scale.
 *
 * ponytail: one cell on one board. A board that reads 30 mV off shows up to about 15 points off in
 * the flat middle of the curve. If returned readings show that spread, learn each board's own
 * voltage at the end of a charge and scale by it.
 */
#ifndef ACAB_BATTERY_GAUGE_H
#define ACAB_BATTERY_GAUGE_H

#include <stdint.h>

static constexpr int kAcabBatChargePushMv = 90;

// When the charger has finished. Voltage alone cannot say: the rail sits at 4.00 to 4.01 V for an
// hour while the cell is only about three quarters full (the rule before this one called that 100%).
// What does mark the end is the charger letting go, a drop of about 40 mV within a minute, where the
// biggest dip during the charge was 2 mV. A board that starts up with the charge already finished
// never sees that drop, so a rail that has stopped climbing for 30 minutes counts too. In the
// recorded charge a board started at the worst moment would have waited 18 for the next climb.
static constexpr int      kAcabBatFullDropPeakMv = 4040;
static constexpr int      kAcabBatFullDropMv     = 25;
static constexpr int      kAcabBatFullFlatPeakMv = 4000;
static constexpr uint32_t kAcabBatFullFlatMs     = 30UL * 60UL * 1000UL;
static constexpr int      kAcabBatNotFullMv      = 3980;   // a charging rail below this is not full
// Only a charger holds the rail this high: a finished one reads about 4040 mV, and the full cell read
// 4004 a minute after the cable came out. A rev-A board on a wall charger needs this. It takes the
// charger letting go for an unplug, so its charging flag goes off in the very tick that means "full".
static constexpr int      kAcabBatHeldMv         = 4020;
// No cell gets here: one is full at about 4200 mV, and the recorded charge peaked at 4106. A faulty
// board with no cell read about 5120 and showed as full and charging.
static constexpr int      kAcabBatFaultMv        = 4300;

struct AcabBatteryGauge {
    bool     full   = false;   // the charger has finished; the caller may carry it over a restart
    int      shown  = -1;
    int      peakMv = 0;
    uint32_t peakMs = 0;
    int      ticks  = 0;       // ticks in a row the reading has been above (+) or below (-) the shown percent
};

// Percent for an unplugged cell's voltage. Whole numbers, rounded down, so 0 means under 3.1 V.
inline int acabBatteryCurve(int mv) {
    static const int curve[][2] = {
        {3975, 100}, {3954, 95}, {3947, 90}, {3934, 85}, {3913, 75}, {3896, 70}, {3866, 65},
        {3793, 55},  {3756, 45}, {3725, 35}, {3702, 30}, {3668, 25}, {3608, 20}, {3508, 15},
        {3418, 10},  {3350, 5},  {3100, 1},  {3000, 0}};
    if (mv >= curve[0][0]) return 100;
    for (unsigned i = 1; i < sizeof(curve) / sizeof(curve[0]); i++)
        if (mv >= curve[i][0])
            return curve[i][1] + (mv - curve[i][0]) * (curve[i - 1][1] - curve[i][1]) /
                                     (curve[i - 1][0] - curve[i][0]);
    return 0;
}

// One 5 s status tick: the smoothed cell voltage in, the percent to report out, or -1 for a reading
// that is a fault and not a cell.
inline int acabBatteryGaugeStep(AcabBatteryGauge& g, int mv, bool charging, uint32_t nowMs) {
    if (mv > kAcabBatFaultMv) return -1;
    if (mv < (charging ? kAcabBatNotFullMv : kAcabBatHeldMv)) {
        g.full = false;
        g.peakMv = mv;
        g.peakMs = nowMs;
    } else {
        if (mv > g.peakMv + 3) { g.peakMv = mv; g.peakMs = nowMs; }
        // Without the flag the same drop is also the start of an unplug, so it has to hold a minute.
        if ((g.peakMv >= kAcabBatFullDropPeakMv && g.peakMv - mv >= kAcabBatFullDropMv &&
             (charging || nowMs - g.peakMs >= 60000UL)) ||
            (g.peakMv >= kAcabBatFullFlatPeakMv && nowMs - g.peakMs >= kAcabBatFullFlatMs))
            g.full = true;
    }
    int pct = acabBatteryCurve(charging ? mv - kAcabBatChargePushMv : mv);
    if (g.full) pct = 100;
    else if (charging && pct > 99) pct = 99;   // 100% on the cable means finished

    // The first reading shows as it is. So does the first one above 0, because the board turns itself
    // off at 0 and one low reading at power-on must not be what decides it.
    if (g.shown < 1) { g.shown = pct; g.ticks = 0; return g.shown; }
    const int diff = pct - g.shown;
    if (diff == 0) g.ticks = 0;
    else if (diff > 0) g.ticks = g.ticks > 0 ? g.ticks + 1 : 1;
    else               g.ticks = g.ticks < 0 ? g.ticks - 1 : -1;
    if (diff > 0 && (charging || g.full)) {
        g.shown += diff > 2 ? 2 : diff;
    } else if (diff > 0) {
        // A battery in use does not gain charge. A higher reading is noise, or the charger's push
        // wearing off after an unplug, so it climbs no faster than a real discharge falls.
        if (g.ticks >= 60) { g.shown++; g.ticks = 0; }
    } else if (g.ticks <= -6 && !(charging && diff > -3)) {
        // 2 points a minute, ten times a normal discharge. On the charger 1 or 2 points is noise.
        g.shown--;
        g.ticks = 0;
    }
    return g.shown;
}

#endif // ACAB_BATTERY_GAUGE_H
