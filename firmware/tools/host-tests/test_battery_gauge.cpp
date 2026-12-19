// Host regression for battery_gauge.h: the percent a beacon shows for its cell. It replays a real
// charge and the full discharge that followed it (beacon battery, 2026-12-13, one sample in five of
// a reading a minute) through the real rule, and checks the percent moves evenly with time.
#include <cstdio>
#include <cstdlib>
#include "battery_cue.h"
#include "battery_gauge.h"

static int failures = 0;

static void check(const char* label, bool ok) {
    std::printf("  %-72s %s\n", label, ok ? "PASS" : "**FAIL**");
    if (!ok) failures++;
}

static const int kMinutes = 5;   // between samples
static const int kCharge[] = {
    3496, 3521, 3542, 3569, 3584, 3599, 3619, 3634, 3653, 3675, 3693, 3704, 3719, 3731, 3741, 3752,
    3758, 3765, 3773, 3781, 3786, 3792, 3794, 3801, 3804, 3806, 3810, 3811, 3814, 3817, 3819, 3822,
    3826, 3828, 3834, 3837, 3839, 3841, 3843, 3845, 3848, 3850, 3854, 3856, 3860, 3864, 3867, 3871,
    3876, 3881, 3889, 3896, 3903, 3913, 3919, 3929, 3936, 3944, 3949, 3955, 3962, 3970, 3973, 3978,
    3982, 3985, 3990, 3991, 3995, 3999, 4000, 4002, 4004, 4004, 4006, 4008, 4011, 4010, 4015, 4018,
    4021, 4023, 4024, 4026, 4028, 4028, 4031, 4031, 4034, 4036, 4039, 4042, 4045, 4049, 4055, 4059,
    4067, 4075, 4085, 4101, 4106, 4056, 4051, 4049, 4046, 4044, 4043, 4042, 4042, 4042, 4040};
static const int kDischarge[] = {
    4004, 3983, 3972, 3966, 3961, 3954, 3953, 3951, 3949, 3948, 3947, 3945, 3944, 3942, 3940, 3936,
    3930, 3929, 3928, 3928, 3925, 3921, 3919, 3917, 3916, 3913, 3909, 3907, 3902, 3901, 3897, 3894,
    3887, 3882, 3876, 3868, 3859, 3852, 3846, 3839, 3832, 3820, 3816, 3809, 3804, 3796, 3790, 3786,
    3780, 3773, 3771, 3769, 3765, 3762, 3760, 3757, 3756, 3752, 3750, 3746, 3742, 3740, 3736, 3734,
    3730, 3728, 3724, 3721, 3717, 3710, 3705, 3700, 3696, 3690, 3682, 3676, 3664, 3654, 3645, 3631,
    3618, 3605, 3589, 3576, 3545, 3526, 3508, 3489, 3474, 3458, 3440, 3416, 3406, 3390, 3381, 3364,
    3351, 3328, 3293, 3241, 3168, 3093};
static const int kChargeN = sizeof(kCharge) / sizeof(kCharge[0]);
static const int kDischargeN = sizeof(kDischarge) / sizeof(kDischarge[0]);

static uint32_t now = 0;

// The gauge behind the same smoothing readBatteryPct puts in front of it.
struct Board {
    AcabBatteryGauge g;
    int mv = 0;
    int tick(int raw, bool charging) {
        mv = mv ? (mv * 3 + raw) / 4 : raw;
        return acabBatteryGaugeStep(g, mv, charging, now += 5000);
    }
    int hold(int raw, bool charging, int minutes) {
        int pct = 0;
        for (int i = 0; i < minutes * 12; i++) pct = tick(raw, charging);
        return pct;
    }
};

// Hold one voltage for some minutes of 5 s ticks; returns the last percent.
static int hold(AcabBatteryGauge& g, int mv, bool charging, int minutes) {
    int pct = 0;
    for (int i = 0; i < minutes * 12; i++) pct = acabBatteryGaugeStep(g, mv, charging, now += 5000);
    return pct;
}

int main() {
    std::printf("\n=== battery gauge (cell voltage to percent) ===\n");

    {
        AcabBatteryGauge g;
        int worst = 0, ups = 0, last = 101, at10 = -1, at5 = -1, at0 = -1;
        for (int i = 0; i < kDischargeN; i++) {
            const int pct = hold(g, kDischarge[i], false, kMinutes);
            const int even = 100 - 100 * i / (kDischargeN - 1);
            if (std::abs(pct - even) > worst) worst = std::abs(pct - even);
            if (pct > last) ups++;
            if (pct <= 10 && at10 < 0) at10 = i;
            if (pct <= 5 && at5 < 0) at5 = i;
            if (pct <= 0 && at0 < 0) at0 = i;
            last = pct;
        }
        std::printf("  (discharge: at most %d points from an even fall)\n", worst);
        check("a full discharge falls evenly with time, within 4 points", worst <= 4);
        check("it never climbs on battery", ups == 0);
        check("10% comes 40 to 60 minutes before 0%, and 5% 15 to 35", at0 > 0 &&
              (at0 - at10) * kMinutes >= 40 && (at0 - at10) * kMinutes <= 60 &&
              (at0 - at5) * kMinutes >= 15 && (at0 - at5) * kMinutes <= 35);
        check("0% is only reached at the end of the run", at0 == kDischargeN - 1);
    }

    {
        AcabBatteryGauge g;
        int worst = 0, downs = 0, last = -1, fullAt = -1, peak = 0;
        for (int i = 0; i < kChargeN; i++) if (kCharge[i] > kCharge[peak]) peak = i;
        for (int i = 0; i < kChargeN; i++) {
            const int pct = hold(g, kCharge[i], true, kMinutes);
            const int even = 11 + 89 * i / peak;   // it was plugged in at 11% of the discharge scale
            if (i <= peak && std::abs(pct - even) > worst) worst = std::abs(pct - even);
            if (pct < last) downs++;
            if (pct == 100 && fullAt < 0) fullAt = i;
            last = pct;
        }
        std::printf("  (charge: at most %d points from an even climb)\n", worst);
        check("a full charge climbs evenly with time, within 5 points", worst <= 5);
        check("it drops at most once on the charger, in the first minutes", downs <= 1);
        check("100% shows once the charger lets go, not before", fullAt == peak + 1);
        check("and stays there while plugged in", last == 100);

        // The same board, restarted on the cable by the button, an update or a crash.
        AcabBatteryGauge kept; kept.full = g.full;
        check("a restart on the cable keeps 100%", hold(kept, 4040, true, 1) == 100);
        AcabBatteryGauge lost;
        check("with the memory lost it starts in the 90s",
              hold(lost, 4040, true, 1) >= 90 && hold(lost, 4040, true, 25) < 100);
        check("and is back at 100% after 30 minutes of a flat rail", hold(lost, 4040, true, 8) == 100);
        AcabBatteryGauge stale; stale.full = true;
        check("a kept 'finished' is dropped when the rail says otherwise", hold(stale, 3850, true, 1) < 60);

        const int unplugged = hold(g, 4004, false, 1);
        check("unplugging a full cell still shows 100%", unplugged == 100 && !g.full);
    }

    {
        // A rev-A board on a wall charger: its own rule takes the charger letting go for an unplug, so
        // the charging flag goes off in the tick that means "finished".
        Board b;
        b.hold(4106, true, 10);
        check("close to the end of a charge it shows 99%, not 100%", b.g.shown == 99);
        check("100% also comes when the charging flag drops with the voltage",
              b.hold(4060, false, 2) == 100 && b.hold(4040, false, 60) == 100);
        check("and stays when the flag comes back (a laptop waking up)", b.hold(4040, true, 5) == 100);
    }
    {
        Board b;
        b.hold(4028, true, 20);
        b.hold(3950, true, 15);
        check("a pause in charging is not the end of it", b.hold(4028, true, 20) < 100);
    }
    static const int kRest[] = {3600, 3766, 3866, 3913, 3940};
    for (int rest : kRest) {
        Board b;
        const int before = b.hold(rest + 90, true, 10);
        int lo = before, hi = before;
        for (int i = 0; i < 120; i++) {
            const int pct = b.tick(rest, false);
            if (pct < lo) lo = pct;
            if (pct > hi) hi = pct;
        }
        char label[80];
        std::snprintf(label, sizeof(label), "unplugging at %d%% moves it 2 points at most", before);
        check(label, hi - lo <= 2);
    }
    {
        Board b;
        const int start = b.hold(3950, false, 1);
        bool still = true;
        for (int i = 0; i < 60; i++) if (b.hold(i % 2 ? 3950 : 3954, false, 1) > start) still = false;
        check("a reading that wobbles by 4 mV does not lift the percent", still);
        AcabBatteryGauge g;
        const int on = hold(g, 3950 + 90, true, 1);
        still = true;
        for (int i = 0; i < 20; i++) if (hold(g, 3949 + 90, true, 1) != on) still = false;
        check("nor does 1 point of noise lower it on the charger",
              still && acabBatteryCurve(3949) == acabBatteryCurve(3950) - 1);
    }
    {
        AcabBatteryGauge g;
        AcabBatteryCueState cue;
        const int before = hold(g, 3380, false, 2);
        int pct = before;
        for (int i = 0; i < 5; i++) pct = acabBatteryGaugeStep(g, 3090, false, now += 5000);
        check("25 seconds of sag moves nothing, the next tick 1 point", before == 7 && pct == 7 &&
              acabBatteryGaugeStep(g, 3090, false, now += 5000) == 6);
        Board b;
        acabBatteryCueStep(cue, b.tick(3095, false), false, false);   // the boot reading, not acted on
        bool off = false;
        for (int i = 0; i < 60; i++)
            if (acabBatteryCueStep(cue, b.tick(3190, false), false, false) == ACAB_BAT_CUE_EMPTY) off = true;
        check("one low reading at power-on does not turn the board off", !off);
    }

    {
        // A faulty board with no cell, 2026-12: it read about 5120 mV and showed as full and charging.
        Board b;
        check("5120 mV is a fault: no percent, charging or not",
              b.tick(5120, true) == -1 && b.tick(5120, false) == -1);
        AcabBatteryGauge g;
        const bool real = acabBatteryGaugeStep(g, 4110, true, now) == 99;
        const bool fault = acabBatteryGaugeStep(g, 4301, true, now) == -1;
        check("the top of a real charge is not, and comes back after one",
              real && fault && acabBatteryGaugeStep(g, 4110, true, now) == 99);
    }

    check("0% means under 3.1 V", acabBatteryCurve(3100) == 1 && acabBatteryCurve(3099) == 0);
    bool falls = true;
    for (int mv = 2900; mv < 4300; mv++) if (acabBatteryCurve(mv + 1) < acabBatteryCurve(mv)) falls = false;
    check("a higher voltage never shows a lower percent", falls);

    std::printf("%s (%d failure%s)\n", failures ? "FAILED" : "ALL PASS", failures, failures == 1 ? "" : "s");
    return failures ? 1 : 0;
}
