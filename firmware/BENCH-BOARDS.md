# Bench boards

State of the boards on the desk, so it does not live only in a chat log. A board flashed with
a non-shipping build looks identical to a shipping one and will waste an afternoon otherwise.

Boards are identified by the USB port they are plugged into on the hub, because that is how
they get addressed day to day. **The port does not identify the board.** It has been swapped
mid-session before and cost a wrong-board flash. Confirm against the public address the board
prints at boot before you trust a row here. A USB serial number in a row does identify the
board (it is the chip's MAC, not its BLE address); `pio device list` shows it as `SER=` without
opening the port.

This file is public, and released firmware advertises from the public address. So a row names a
board by a label (`board-07`, and `board-07/usb` for its USB serial), never by an address or part
of one: someone who hears a board on the air could match even its last two bytes. The table from
label to address is `hardware/bench-board-addresses.md` in the private repo. Give a new board the
next label there first, then use the label here.

| port | public address | flashed with | safe to hand to a phone? |
|---|---|---|---|
| usb1101 until 2026-10-02 (not plugged in that day) | `board-01` | working tree as of 2026-08-02, `ACAB_BLE_PRIVACY 0` | yes, and it holds a live iOS bond |
| usb101, first board on 2026-10-02 | `board-02` | working tree as of 2026-10-02 (2.1.0, `beacon-board` env, USB upload, no erase); pre-fix for the coredump defect below | yes, it is a rev-A board and it holds one bond (`bonds=1` in the boot diag) |
| usb1101 for part of 2026-10-02 (usb101 earlier that day, unplugged later) | `board-03` | working tree as of 2026-10-02 with the coredump fix (2.1.0, `beacon-board-revb` env, USB upload, no erase); it ran 2.0.9 rev-B before | yes, it is a rev-B battery board; `bonds=0` in the boot diag after the fix flash |
| usb101, third board on 2026-10-02 | `board-04` | working tree as of 2026-10-02 with the coredump fix (2.1.0, `beacon-board` env, USB upload, no erase); it ran the pre-fix 2.1.0 tree before | yes, a rev-A board per the owner; paired to the owner's phone on 2026-10-02 (`bonds=1`) |
| usb1101, from late 2026-10-02 | `board-05` | released 2.0.9 (`beacon board` label), not reflashed; kept as the pre-fix control for the coredump comparison | yes, a rev-A board per the owner; `bonds=0` in the boot diag |
| usb101 on 2026-10-05, USB serial `board-06/usb` | `board-06` | working tree as of about 10:30 on 2026-10-05 (2.1.0, `beacon-c5` env: one XIAO ESP32-C5, no nRF); not released | yes, and a bonded phone reconnected by itself after each reset. Opening its USB serial port resets it. Only a real power-on (unplug and replug) opens the pairing window; a flash, an RTS reset or a port open is a warm start and leaves it closed |
| usb2101 on 2026-10-05, USB serial `board-07/usb` | `board-07` (USB serial + 1, the S3 rule; seen in an Android scan 2026-10-05) | not recorded; the owner's test rev-B board (a second rev-B, not the `board-03` one above) | ask the owner |
| usb1101 on 2026-10-04, USB serial `board-08/usb` | not recorded | released 2.1.0 `oui-spy` image (`ACAB-ouispy` label); an OUI-Spy, one XIAO ESP32-S3 | yes, it runs a released image |
| usb101 on 2026-12-12, USB serial `board-08/usb` | `board-08` (USB serial + 1, printed at boot) | the 2.3.0 source, `oui-spy` env, USB upload over the released 2.1.0 with no erase; both bonds and the settings survived. New BLE and Wi-Fi devices kept arriving, no restart. The owner's iPhone took the 4 s link timeout (reported 4000 ms) and the link held 38 min beside the board with no drop; earlier drops that day were the owner walking out of range. Owner heard the buzzer, and after a replug the startup sound, and the phone reconnected by itself. Not tried: an in-app update. 2026-12-13: the 2.3.0 source plus the find sound (8748fe1), USB upload, no erase. The bench Pixel 2 paired after a replug; opening Find beacon played the five notes (heard by the owner, "sounds good"), its signal read -33 to -39 dBm beside the board, and a forced board restart showed the page out of range, then live again within about 3 s. The sound while muted or at volume 0 is checked by the host tests only. | yes, the OUI-Spy from 2026-10-04, single-radio XIAO ESP32-S3 |
| usb101 on 2026-10-28, USB serial `board-07/usb` (the usb2101 board above) | `board-07` | working tree as of 2026-10-28 (2.2.3 with the 2026-10-28 review fixes, `beacon-board-revb` env, USB upload, no erase); it ran 2.2.2 rev-B before | yes, a rev-B battery board with a cell (`bat_mv` about 4090); `bonds=1`, offline buffer on. NVS `acab-buf/pboot` = 2 after flashes and warm resets |
| usb1101 on 2026-10-28, USB serial `board-09/usb` | `board-09` | working tree as of 2026-10-28 (2.2.3 with the 2026-10-28 review fixes, `beacon-board` env, USB upload, no erase); it ran 2.2.1 before | yes, a rev-A board per the owner, USB only (`bat_mv` about 12); `bonds=1`. NVS `acab-buf/pboot` = 2 after flashes and warm resets |
| usb101 on 2026-11-30, USB serial `board-12/usb` | not recorded (the boot banner was not captured, and no reset was spent on it) | commit 1bfe81b of `soyboi/beacons-review-implement-3a7542` (2.2.4 plus the 2026-11-30 review fixes: shared category gate, mutes and stars by id, capture-table changes compiled out; `beacon-board` env, USB upload, no erase); not a released image, and it still reports 2.2.4 | yes, a rev-A board per the owner, USB only (`bat_mv` in single digits, no cell); `bonds=2` in the diag line before and after the flash. After the flash it ran 80 s with both radios counting (`rej=0 ovf=0 sinkdrop=0/0`) and no reset; nothing was tested through a phone |
| usb101 on 2026-12-09, USB serial `board-05/usb` (the `board-05` board above) | `board-05` (USB serial + 1) | working tree of `soyboi/dreamy-jang-dd9034` on 2026-12-09: 2.2.5 plus the battery cues, with the low-battery sound of two soft chime notes (0.7 s at D, then 0.4 s at A sagging toward G) and the battery-empty chime of four soft falling notes, the last sagging from 880 to 700 Hz. Demo images played the battery-empty chime on it as it changed (falling, then softer, then sadder, then with the deeper sag), then the chime warning with it and a buzzer range demo (100 Hz would not set at 8-bit; 200 Hz to 20 kHz did), each followed by the normal build. It stopped answering on USB once that day (port present, no serial, no esptool sync) until the owner reset it; `beacon-board` env, USB upload, no erase; not released, still reports 2.2.5. Earlier that day, demo images of the same tree walked the reported battery from 12% to 0% (warnings heard, then the battery-empty power-off) and from 12% to 3% (warnings only, three times as the sound changed), and before them an unrecorded image newer than 2.0.9 (its diag printed `sinkdrop=`) | yes, rev-A (`[board] revision: rev-A`), no cell read: `bat_mv` 2 to 8 on USB, 243 once right after a wake; `bonds=3` before and after. A quick unplug and replug did not wake it from the demo's deep sleep; the owner woke it by hand |
| usb101 on 2026-12-12, USB serial `board-13/usb` | USB serial + 1 (printed at boot) | the 2.3.0 source, `beacon-board-revb` env, USB upload, no erase (it came in on released 2.2.5). Before that, a demo image that counts the shown battery down from 12% with USB out: the owner heard every low-battery sound and the board shut itself off, and it then needed the button held to start. On the normal build it then ran 62 s from its cell and held through five quick cable pulls with no restart (the `[diag]` counters carried on). One pull of about a second before that, on the demo image, did restart it as if power had been cut; not reproduced and not explained. Later that day it got the build that drains the battery input before each reading: `bat_mv` 4081 before the flash, 4084 to 4087 after, so a board with the divider reads the same | yes. A rev-B battery board with a cell (`bat_mv` about 4110 on USB); `bonds=1` before and after |
| usb101 later on 2026-12-12, USB serial `board-10/usb` | `board-10` (USB serial + 1, printed at boot) | the 2.3.0 source with the battery input drained before each reading (`beacon-board` env, USB upload, no erase); it came in on 2.0.7. Before that fix it ran 2.3.0 for 10 min with no restart and `rej=0 ovf=0`, `bat_mv` wandering 109 to 222 (429 on 2.0.7); after it, a steady 5 to 7. A bench build that charged the floating pin to 3.3 V read 3460 the old way and 250 the new way | yes, a rev-A slim: no cell, no R1/R2, nRF app v2. Came in with `bonds=0`, since paired with the owner's iPhone; the owner then ran it on a wall charger for 5 min and it stayed on. Paired with an iPhone it chirped a reconnect about every 10 min beside the phone: two drops logged in 6 min, both reason 0x08 on the phone's 720 ms supervision timeout, RSSI about -35. With the board asking for 4 s the link held 63 min with no drop |
| usb101 on 2026-12-13, USB serial `board-11/usb` | `board-11` (USB serial + 1, printed at boot) | commit 733d8ef of local main: the 2.3.0 source with the find sound and the recorded battery curve, not published (`beacon-board-revb` env, USB upload, no erase); it ran released 2.2.5 before. 4 min after the flash: no restart, nRF app v3, `rej=0 ovf=0`. It came in with a nearly empty cell, `bat_mv` 2852 and climbing on USB (3063 six minutes later). 2026-12-14: charged overnight (`bat_mv` 4048 at rest on USB, against 4052 on the `board-13` board), the app says 100% after a restart on the cable, and the owner heard the find sound played from the Pixel 2 with Alerts on silent. Not tried: running from the cell | yes. The owner's own test board, in use for a while: a rev-B battery board (`[board] revision: rev-B`); `bonds=2` before and after the flash, 3 with the Pixel 2 |
| usb1101 then usb101 on 2026-12-14, USB serial `board-13/usb` (the board above) | USB serial + 1 (printed at boot) | commit f5f0fa8 of local main: the 2.3.0 source with the find sound and the recorded battery curve, not published (`beacon-board-revb` env, USB upload, no erase). Before that, a bench build of the same source that records the battery: a full discharge took 506 min, and an overnight charge from 13% peaked at 4110 mV after 493 min and first said 100% at 496 min. Switched off and on again afterwards, its first reading on USB was 100%, not the 99% a charge in progress is held to. On the normal build: the paired phone came back in 3 s, no restart in 4 min, nRF app v3, `rej=0 ovf=0`, `bat_mv` about 4108. Not tried: the find sound | yes. A rev-B battery board with a cell; `bonds=1` before and after |
| usb2101 on 2026-12-14, USB serial `board-10/usb` (a slim, also listed under 2026-12-12) | `board-10` (USB serial + 1, printed at boot) | commit f5f0fa8 of local main: the 2.3.0 source with the find sound and the recorded battery curve, not published (`beacon-board` env, USB upload, no erase). More than 5 min with no restart or error, nRF app v3, `rej=0 ovf=0`; the Pixel 2 paired and connected. Not tried: the find sound on this board | yes, a rev-A board; `bonds=0` before, 1 with the Pixel 2 |
| usb2101 on 2026-12-14, USB serial `board-11/usb` (the owner's test board above) | `board-11` (USB serial + 1, printed at boot) | published 2.3.0, installed over Bluetooth from the owner's iPhone (app 2.3.2) at about 22:00, the first update from 2.2.5 to 2.3.0 through the app. Before it, the published 2.2.5 battery files (all four parts) written over USB with no erase. Read back afterwards: it boots from app1, which holds 2.3.0 and is marked valid; app0 still holds 2.2.5. It stayed on 2.3.0 through a restart by hand. After the update's restart, and after a reset from USB, it printed nothing on USB serial while it ran and the iPhone stayed connected; after a restart by hand it printed again. Not explained, and not new in 2.3.0: a 2.0.9 board went quiet the same way after an esptool reset the same evening | yes. A rev-B battery board; `bonds=3` before and after |
| usb2101 later on 2026-12-14, USB serial `board-12/usb` (the 2026-11-30 board above) | not recorded | read back from flash, not flashed: it boots from app0, an unpublished 2.2.5 build (`beacon board`, 1,036,400 bytes, not the released image), and app1 holds 2.2.4. Neither matches a build output left on this Mac | yes, a rev-A board, USB only; `bonds=2` |
| usb2101 later on 2026-12-14, USB serial `board-14/usb` | USB serial + 1 | read back from flash, not flashed: released 2.0.9 (`beacon board`), byte for byte; app1 is empty, so it has never taken an update over Bluetooth. Then the owner updated it in the app, co-processor included, straight to published 2.3.0: about 3 min 55 s in all. Read back afterwards: it boots from app1, the released 2.3.0 image byte for byte, marked valid; app0 keeps 2.0.9. On 2.3.0 the diag line shows the new fields and `bat_mv=0` | yes, a rev-A board per the owner, USB only; `bonds=0` before, 1 after the update |

Every image recorded above with a version below 2.2.0 predates the pairing-window fix (the 2.2.0
entry in `lib/acab_core/acab_version.h`). On those images, a board with a bond that stays powered with no
connection attempt for about 25 days after its window closes reads the window as open again for
about the next 25 days, and a stranger in range can then pair. Reflash a board before you leave it
powered on the hub that long.

A board that ran Stationary capture (Config `{"bufall":true}`, removed in 2.2.0): sync it with the
app, or update it by OTA from the app, before a USB flash to 2.2.0. Otherwise the 6-boot auto-wipe
can erase its undrained log on its first 2.2.0 boot (2.1.0 waited 64 boots on such a board).

## usb101 history

On 2026-08-01 the board on usb101 held a build with address privacy forced on
(`-DACAB_BLE_PRIVACY=1`), and its address was not recorded. Such a board shows up in the iOS
picker, sounds its connect chirp when tapped, and then nothing happens. That is the known
failure documented in `../docs/ble-protocol.md` (section "Peripheral address, bonding and
privacy"), not a new bug and not a bad board. The build option is removed now.

The board found on usb101 on 2026-10-02 ran 2.0.0 and printed `revision: rev-A`. It is not
recorded whether it is the same board. It now runs the normal build:

```
pio run -e beacon-board -t upload --upload-port /dev/cu.usbmodem<port>
```

Both 2026-10-02 boards print this line on every boot of the pre-fix 2.1.0 working tree, and the
rev-B board printed it on 2.0.9 too (the rev-A board came off 2.0.0, which has no coredump probe):
`[coredump] retained dump state UNREADABLE/INVALID (0 B reported); erase required`.
The firmware then reports that it erased the dump, and the next boot prints the line again. The
partition read back blank after the erase. This was a firmware defect, not a bad board: on the
pinned IDF 4.4 a blank partition reads as `ESP_ERR_INVALID_SIZE`, and the 2.0.6 to 2.1.0 probe
treated only `ESP_ERR_NOT_FOUND` as empty. Fixed in the 2.1.0 working tree on 2026-10-02
(`coredumpPartitionBlank` in `lib/acab_core/coredump_report.cpp`). Flashed with the fix the same
day, the rev-B board and the third (rev-A) board both boot with no `[coredump]` line over a blank
partition (esptool read: all 0xFF). The `14:c1:9f` board still runs a pre-fix image.

## Boards that are not in the fleet

The flipped-batch board (`14:c1:9f:...`) was an Android bond test only and is retired. No
flipped-batch boards are in the field. The usb101 board above has the same `14:c1:9f` prefix.
That prefix is the module maker's address block, so it does not identify a board.
