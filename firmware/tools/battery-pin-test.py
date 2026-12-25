#!/usr/bin/env python3
"""Find the bad joint on a rev-B board that shows no battery %, or one that is too low.

WHEN TO USE IT. The board runs from its battery, but the app shows no battery %, or `bat_mv=` on the
[diag] line is 0 or well under what a meter says. Do not start with a new battery. The board reads its
battery through two 100k resistors (R1 from the battery line, R2 to ground, the S3's D9 pin between
them), and a joint going bad there makes the reading drop first and then vanish. First used 2026-12-22
on board-11 (BENCH-BOARDS.md), which showed a low %, then none after a new battery: R1 was open, and
resoldering it brought the reading back.

Rule out the firmware first if you can: load the same image on a second rev-B. If that one reads its
battery, the fault is the board.

    ./battery-pin-test.py                 # list the boards on USB, change nothing
    ./battery-pin-test.py <USB serial>    # test that board (its port works too, but ports get swapped)

Switch the board on first, battery in: a rev-B that is off is not on USB. It takes about half a minute.

WHAT IT DOES
  1. Reads `bat_mv` from the firmware that is on the board.
  2. Copies the part of the flash it is about to overwrite.
  3. Loads the small program in battery-pin-test/, which reads D9 with no pull, with the chip's weak
     pull-up and with its weak pull-down. It reads the USB pin (D0) the same way: R3 and R4 are an
     identical pair, so that pin shows what healthy looks like on this very chip.
  4. Puts the copy back, checks that the firmware runs again, and names the fault.
Pairings and settings are never touched. The board restarts, though, and a board that was switched on
six times without the app erases its saved detections at the next start: connect the app first if
they matter.

READING THE NUMBERS (mV, battery at 3.95 V; the script does this for you)

    what is wrong                      no pull   pull-up   pull-down
    nothing                               1980      2850         550
    R1 open                                  0      2600           0
    no battery voltage gets to R1            0      2180           0
    R2 open                              3100+     3100+         640
    the S3's D9 joint open              drifts     3100+           0
    D9 shorted to ground                     0         0           0

AFTER A REPAIR
  - `bat_mv` should agree with a meter across the battery to a few percent, and hold still for half a
    minute. Then unplug USB and check that the app still shows the %.
  - Compare how fast `wifi_seen` climbs with another board beside it. The antenna plug comes off easily
    during rework, the board then hears almost no Wi-Fi, and nothing else looks wrong. It happened to
    both boards on the bench that day.

rev-B only: a rev-A board has no USB pair (R3 and R4) to compare with, so the script gives no result there.
"""

import argparse
import os
from pathlib import Path
import re
import shutil
import signal
import statistics
import struct
import subprocess
import sys
import tempfile
import time

PROJECT = Path(__file__).resolve().parent / "battery-pin-test"
PIO_HOME = Path.home() / ".platformio"
PY = str(PIO_HOME / "penv/bin/python")
OTADATA, APP0 = 0xE000, 0x10000
START_APP0 = (struct.pack("<I", 1) + b"\xff" * 24 + bytes.fromhex("9a984347")).ljust(0x2000, b"\xff")
SOLDER = "Battery and USB out first."

LISTEN = """
import os, re, sys, time, serial
s = serial.Serial(sys.argv[1], 115200, timeout=0.5)   # the default DTR and RTS do not reset an S3
end, left = time.time() + float(sys.argv[4]), int(sys.argv[3])
while left and time.time() < end:
    line = s.readline().decode("utf-8", "replace")
    if re.search(sys.argv[2], line): print(line.strip(), flush=True); left -= 1
os._exit(0)                                           # no close(): closing can reset the board
"""


def diagnose(d9, usb):
    """(what is wrong, what to do) from the (no pull, pull-up, pull-down) readings of both pins, in mV."""
    none, up, down = d9
    usb_none, usb_up, usb_down = usb
    if not (2100 < usb_none < 2900 and usb_up > usb_none + 50 and 0 < usb_down < usb_none - 500):
        return "no result", "The USB pin does not read like a healthy pair, so there is nothing to compare with. " \
                            "Is this a rev-B on USB power?"
    # The healthy pair looks like 50k to the chip, which gives the strength of its pulls in kilohms.
    pull_up = 50 * (3300 - usb_up) / (usb_up - usb_none)
    pull_down = 50 * usb_down / (usb_none - usb_down)
    if down < 100:                                     # nothing feeds the pin: what is left hanging on it?
        def held_up(to_ground):
            return 3300 * to_ground / (to_ground + pull_up)
        faults = {
            "R1 is open": (held_up(100), "Resolder both ends of R1. No change: fit a new 100k 0805."),
            "no battery voltage gets to R1": (held_up(50), "R1 and R2 are fine. Check the battery, its plug and the BAT+ joint."),
            "D9 is shorted to ground": (0, "Look for a solder bridge at the S3's D9 pin and across R2."),
            "the S3's D9 joint is open": (3300, "Resolder the S3's D9 pin. No change: R1 and R2 are both open."),
        }
        name = min(faults, key=lambda f: abs(faults[f][0] - up))
        return name, faults[name][1] + " " + SOLDER
    if none > 2900:
        return "R2 is open", "Resolder both ends of R2. No change: fit a new 100k 0805. " + SOLDER
    feed = pull_down * (none / down - 1)               # 50k when R1, R2 and the D9 joint are all good
    if feed > 65:
        return f"a joint is going bad ({feed:.0f}k where 50k is right)", \
            f"Meter the battery. Over {2 * none + 100} mV: resolder R1. About {2 * none} mV: resolder the S3's D9 pin. " + SOLDER
    return "nothing is wrong", f"The board reads its battery line correctly, {2 * none} mV."


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("board", nargs="?", help="USB serial number, or port; leave it out to list the boards")
    args = ap.parse_args()
    try:
        from serial.tools import list_ports
    except ImportError:
        os.execv(PY, [PY, __file__, *sys.argv[1:]])

    def boards():
        return [p for p in list_ports.comports() if (p.vid, p.pid) == (0x303A, 0x1001)]

    if not args.board:
        for p in boards():
            print(p.device, "USB serial", p.serial_number)
        sys.exit(0 if boards() else "No board on USB. A rev-B that is switched off does not show up.")
    hits = [p.serial_number for p in boards() if args.board.lower() in (p.device.lower(), p.serial_number.lower())]
    if len(hits) != 1:
        sys.exit(f"{args.board} is not on USB. Run this without a board to list them.")

    def port():
        for _ in range(60):
            for p in boards():
                if p.serial_number == hits[0]:
                    return p.device
            time.sleep(0.2)
        raise RuntimeError("the board went off USB")

    def esp(after, *cmd):
        r = subprocess.run([PY, str(PIO_HOME / "packages/tool-esptoolpy/esptool.py"), "--chip", "esp32s3", "--port", port(),
                            "--baud", "921600", "--after", after, *map(str, cmd)], capture_output=True, text=True)
        if r.returncode:
            raise RuntimeError("esptool: " + (r.stdout + r.stderr).strip().splitlines()[-1])

    def listen(pattern, count, seconds):
        return subprocess.run([PY, "-c", LISTEN, port(), pattern, str(count), str(seconds)],
                              capture_output=True, text=True).stdout.splitlines()

    def battery(lines):
        found = re.findall(r"bat_mv=(-?\d+)", " ".join(lines))
        return f"bat_mv={found[-1]}" if found else "no [diag] line"

    build = subprocess.run([PY, "-m", "platformio", "run", "-d", str(PROJECT)], capture_output=True, text=True)
    if build.returncode:
        sys.exit("the test program does not build:\n" + build.stderr[-1500:])
    out = PROJECT / ".pio/build/battery-pin-test"
    image, table = out / "firmware.bin", (out / "partitions.bin").read_bytes()
    size = -(-image.stat().st_size // 0x10000) * 0x10000

    print("1. now:", battery(listen("bat_mv=", 1, 12)))
    tmp = Path(tempfile.mkdtemp(prefix="battery-pin-test-"))
    start, app, layout, select = (tmp / n for n in ("otadata.bin", "app0.bin", "table.bin", "start-app0.bin"))
    select.write_bytes(START_APP0)
    written, lines = False, []
    print("   copies go to", tmp)

    def say(*words):                                   # a closed terminal must not stop the restore
        try:
            print(*words, flush=True)
        except OSError:
            pass
    for s in (signal.SIGTERM, signal.SIGHUP):          # a stop from outside ends in the finally block too
        signal.signal(s, lambda *_: sys.exit(1))
    try:
        print("2. copying what gets overwritten")
        esp("no_reset", "read_flash", 0x8000, 0xC00, layout)
        if layout.read_bytes()[:len(table)] != table:
            raise RuntimeError("this board has another flash layout, so it was left alone")
        esp("no_reset", "read_flash", OTADATA, 0x2000, start)
        esp("no_reset", "read_flash", APP0, size, app)
        if (start.stat().st_size, app.stat().st_size) != (0x2000, size):
            raise RuntimeError("the copy is incomplete, so nothing was written")
        print("3. reading the pins")
        written = True
        esp("hard_reset", "write_flash", OTADATA, select, APP0, image)
        lines = listen("PINTEST", 5, 12)
    except RuntimeError as e:
        print("   stopped:", e)
    finally:
        for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):   # nothing may leave the test program on the board
            signal.signal(s, signal.SIG_IGN)
        say("4. putting it back" if written else "4. restarting the board")
        for attempt in range(3):
            try:
                esp("hard_reset", *(("write_flash", OTADATA, start, APP0, app) if written else ("flash_id",)))
                break
            except RuntimeError as e:
                say("   failed:", e)
                time.sleep(1)
        else:
            sys.exit(f"The board still holds the test program. Its own data is in {tmp}: write otadata.bin to "
                     f"{OTADATA:#x} and app0.bin to {APP0:#x} with esptool." if written else
                     "Nothing on the board was changed, but it did not restart. Close any program that holds "
                     "its port, switch the board off and on, then run this again.")
    print("   running again:", battery(listen("bat_mv=", 2, 30)))
    shutil.rmtree(tmp)
    rows = [[int(n) for n in re.findall(r"=(-?\d+)", line)] for line in lines]
    rows = [r for r in rows if len(r) == 6]
    if not rows:
        sys.exit("No readings came back, so there is no result.")
    v = [round(statistics.median(c)) for c in zip(*rows)]
    print("\n                 no pull  pull-up  pull-down   (mV)")
    print("battery pin D9   {:7} {:8} {:10}\nUSB pin D0       {:7} {:8} {:10}\n".format(*v))
    print("RESULT: {}. {}".format(*diagnose(v[:3], v[3:])))


if __name__ == "__main__":
    main()
