<h1 align="center">
  <a href="https://soyboi.tech"><picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/img/logo-dark.svg">
    <img src="docs/img/logo-light.svg" width="420" alt="beacons">
  </picture></a>
</h1>

<p align="center">
  a pocket-sized detector that listens for surveillance devices nearby, and a free app that shows what it heard.<br>
  <b>drones · body cams · license-plate readers · smart glasses · trackers</b>
</p>

<p align="center">
  <a href="https://apps.apple.com/us/app/beacons-surveillance-scanner/id6781841861"><img src="https://img.shields.io/badge/App_Store-iPhone_%C2%B7_iPad_%C2%B7_Mac-EE4034?style=for-the-badge&labelColor=000000" alt="get the app on the App Store, for iPhone, iPad, and Mac"></a>
  <a href="https://play.google.com/store/apps/details?id=tech.soyboi.beacons"><img src="https://img.shields.io/badge/Google_Play-Android-EE4034?style=for-the-badge&labelColor=000000" alt="get the app on Google Play, for Android"></a>
  <a href="https://soyboi.tech/#the-beacon"><img src="https://img.shields.io/badge/buy-a_beacon-EE4034?style=for-the-badge&labelColor=000000" alt="buy a beacon at soyboi.tech"></a>
  <a href="#flashing"><img src="https://img.shields.io/badge/firmware-flash_a_board-EE4034?style=for-the-badge&labelColor=000000" alt="flash the firmware onto a board"></a>
</p>

## what it is

many surveillance devices broadcast over Wi-Fi or Bluetooth. a small [board](#supported-hardware) listens for those broadcasts, and the app shows what it heard, when, and why it matched.

- **detection only listens.** the firmware we ship never probes, jams, spoofs, or controls nearby devices. the board does send its own Bluetooth signal, so your phone can find it.
- **what it hears stays with you.** no account, no analytics, and nothing uploaded automatically. the one exception is a Mesh-Detect board, which sends its alerts over a mesh. see [privacy](#privacy).
- **you can read the code.** the apps and the ESP32 firmware are [Apache-2.0](#license). the beacon's Bluetooth scanner firmware and its hardware design are not published.
- **it has limits.** it can't hear wired or cellular-only gear, and many installed Flock cameras no longer broadcast anything it can hear. an empty screen does not mean you are unwatched. read [limits](#limits) first.

<a id="getting-started"></a>

## get it

| what | where |
|---|---|
| **the app**, free ([requirements](#the-apps)) | [App Store](https://apps.apple.com/us/app/beacons-surveillance-scanner/id6781841861) (iPhone, iPad, Mac) · [Google Play](https://play.google.com/store/apps/details?id=tech.soyboi.beacons) (Android) · [APK](https://github.com/soyboitech/beacons/releases) |
| **beacon slim**, no battery, runs on USB-C power | [**buy direct**](https://buy.stripe.com/dRm4gzcrTbfe4VdgCQ8g000?prefilled_promo_code=HOLIDAY20) (US only) · [Tindie](https://www.tindie.com/products/soyboitech/beacon-slim-pocket-counter-surveillance-detector/) · [Etsy](https://www.etsy.com/listing/4587255406/airtag-and-bluetooth-tracker-detector) |
| **beacon battery**, about 4 to 8 hours on a charge | [**buy direct**](https://buy.stripe.com/7sY5kDajLabaafx5Yc8g001?prefilled_promo_code=HOLIDAY20) (US only) · [Tindie](https://www.tindie.com/products/soyboitech/beacon-battery-pocket-counter-surveillance/) · [Etsy](https://www.etsy.com/listing/4587261765/rechargeable-airtag-and-bluetooth) |
| **your own board**: OUI-Spy, Mesh-Detect, or ESP32-C5 | [DIY flasher](https://soyboitech.github.io/beacons/) · [how to flash it](#diy-oui-spy-mesh-detect-and-esp32-c5) |
| **firmware for a beacon** | updates in the app. for USB recovery: [slim flasher](https://soyboi.tech/flash.html) · [battery flasher](https://soyboi.tech/flash-revb.html) |
| **help** | [getting started](https://soyboi.tech/getting-started) · [app guide](docs/app-guide.md) · [FAQ](https://soyboi.tech/faq) · [open an issue](https://github.com/soyboitech/beacons/issues) · support@soyboi.tech |

**no board yet?** in the app, tap **See How It Works** for a tour with made-up detections, or **Known ALPR Map** for the real license-plate cameras that volunteers have mapped. the [ALPR tracker](https://soyboi.tech/alpr-tracker) shows those cameras on the web, for North America and Europe, with what was added and removed.

## what it looks like

<!-- two tables side by side: four pictures in a row on a computer, two by two on a phone. Safari needs the width on both rows, or the pictures come out unequal -->
<table align="left">
  <tr>
    <td width="205"><img src="docs/img/app-status.webp" alt="the Status tab: a radar with six dots, a count for each kind of device, and the strongest match"></td>
    <td width="205"><img src="docs/img/app-map.webp" alt="the Map tab: five round pins, the drone pilot's marker, and several small red camera markers on a street map"></td>
  </tr>
  <tr>
    <td width="205" valign="top"><b>Status</b><br>what was heard in the last 45 seconds. the dots show signal strength, not direction.</td>
    <td width="205" valign="top"><b>Map</b><br>most pins show where you were, not the device. the person is a drone's pilot, small red markers are mapped cameras.</td>
  </tr>
</table>
<table align="left">
  <tr>
    <td width="205"><img src="docs/img/app-detection.webp" alt="a detection's page: what it matched on, the confidence, a signal graph, and the number of sightings"></td>
    <td width="205"><img src="docs/img/app-log.webp" alt="the Log tab: a list of detections with their type, matching evidence, confidence, and signal"></td>
  </tr>
  <tr>
    <td width="205" valign="top"><b>a detection</b><br>what matched, how specific that evidence is, how strong the signal is, how often it was heard, and where you were.</td>
    <td width="205" valign="top"><b>Log</b><br>detections are saved on your phone, so it works without the board. search it, filter it, export it.</td>
  </tr>
</table>
<br clear="all">

these are the iPhone app's sample detections, not real ones, and the percentages are only examples. Android has the same four tabs. mapped cameras © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).

## details

[connect a board](#connect-a-board) · [supported hardware](#supported-hardware) · [what it detects](#what-it-detects) · [limits](#limits) · [the apps](#the-apps) · [privacy](#privacy) · [flashing](#flashing) · [for developers](#developer-documentation) · [project status](#project-status) · [license](#license) · [credits](#credits)

## connect a board

1. **turn the board on.** plug it in. the beacon battery has a side button instead: hold it about a second for on, and a second and a half for off.
2. **connect.** tap **Continue** in the app and allow the access it asks for (after the first time, the button reads **Scan for Beacons**). pick your board and approve the pairing request. the app then takes you through setup, where location and notifications are optional.
   - do the first pairing somewhere you trust: a board that has never been paired accepts the first device that asks.
   - a board connects to one device at a time. to add another device, or to pair again after one forgets the board, turn off Bluetooth on any other device that uses it, turn the board off and on, and pair within two minutes. the [pairing guide](docs/app-guide.md#try-it-or-connect-a-board) has more.

<a id="the-beacon"></a>
<a id="firmware-targets"></a>

## supported hardware

every board is built from the same detector engine and has the same detector switches. they differ in radios, in where alerts go, and in how they update. all of them can keep an optional encrypted offline buffer while your phone is away.

| hardware | radios | alerts | updates |
|---|---|---|---|
| **the beacon** (beacon slim and beacon battery) | nRF52840 only for Bluetooth scanning; ESP32-S3 for Wi-Fi and the app link | app and buzzer | in the app |
| **OUI-Spy** | Seeed XIAO ESP32-S3; one radio shared between Wi-Fi and Bluetooth | app and buzzer | in the app |
| **Mesh-Detect** | the same XIAO ESP32-S3, wired to a Heltec V3 running Meshtastic | app and mesh messages | in the app, up to 2.2.3 |
| **ESP32-C5** (DIY) | Seeed XIAO ESP32-C5 or Espressif ESP32-C5-DevKitC-1 (8 MB kits only); one radio shared between Bluetooth and 2.4 and 5 GHz Wi-Fi | app, and a passive piezo if you wire one | over USB, from the DIY flasher |

**the beacon** is about the size of an AirPods case and comes ready to use. the battery model charges over USB-C.

**Mesh-Detect** sends its alerts to everyone on the mesh's public channel unless you set up a private one. read [privacy](#privacy) first, then [mesh setup](docs/mesh-setup.md) for the wiring and the channels. the apps keep working with its 2.2.3 firmware.

<details>
<summary>ESP32-C5: flash size, piezo wiring, and pairing</summary>

- the DevKitC-1 needs 8 MB of flash (N8R4 or N8R8). the 4 MB kits cannot hold the firmware's layout. a community member tested firmware 2.2.0 on an N8R8 in [issue #2](https://github.com/soyboitech/beacons/issues/2); we do not have that board ourselves.
- wire the piezo between D2 and GND on the XIAO, or between GPIO23 and GND on the DevKitC-1.
- its Bluetooth name is `c5-ACAB` (`beacon` before firmware 2.3.1). apps up to 2.3.3 list it as "beacon" either way.
- up to firmware 2.3.1, the board remembers one phone. pairing another one removes the first, which then has to forget the board and pair again.

</details>

## what it detects

[confidence](#confidence) explains what strong and weak matches mean.

| category | radio | default | notes |
|---|---|---|---|
| **Flock cameras** (license-plate readers) | Bluetooth + Wi-Fi | on | a camera's own Flock- network name or the FS Ext Battery name is strong evidence; most other matches need confirming. many installed cameras no longer broadcast anything the beacon can hear |
| **Flock Raven** audio sensors | Bluetooth | on | matches services that only Raven units were seen to use in field captures |
| **Remote ID drones** | Bluetooth + Wi-Fi | on | a broadcast can include where the drone is, and where its pilot is. a separate, opt-in vendor match flags drones without Remote ID, but it may be a controller or other gear from that maker |
| **body cams** (Axon and Utility BodyWorn) | Bluetooth + Wi-Fi | on | Axon's device tag is the strongest match; other Axon matches can be a dock or other Axon gear. a separate, opt-in match for Motorola Solutions and WatchGuard Video is broad and weak |
| **smart or recording glasses** | Bluetooth | on | a maker's ID alone (Meta, Luxottica, Snap, or Vuzix) is a weak match, and Meta's can also be a headset |
| **item trackers** | Bluetooth | off | Find My, Find Hub, Tile, and SmartTag. Find My and Find Hub count only once separated from their owner, and a Find My match can also be an offline iPhone, iPad, Mac, or AirPods. the board never beeps for trackers |
| **network cameras** | Wi-Fi | off | matches the maker, so it may be a camera, recorder, doorbell, or hub |
| **nearby devices** (desert mode) | Bluetooth + Wi-Fi | off | lists ordinary devices too, such as phones, earbuds, and TVs, with a guess at what each one is. a guess is not a match |

you can also watch one exact device, even if it matches nothing above.

the [signature reference](docs/signatures.md) has the evidence behind the matches, how confidence is set, and the matches we rejected. there are also [Axon notes](docs/axon.md) and [glasses research](docs/glasses.md).

## limits

an empty screen means no supported match reached the app. **it does not mean you are unwatched.**

### confidence

**confidence describes how specific the evidence is.** it is not signal strength, and it is not the chance that a camera is there. the apps call 80 and up a strong match, 50 to 79 partial, and anything lower weak.

a decoded Remote ID broadcast or a signature that only one device uses is strong evidence. a match on the first part of a radio address (the OUI) is weaker: it names the registered maker, not the product. chip makers' prefixes are left out because ordinary gear would match them too, except four from Liteon that were caught near a mapped Flock camera. a laptop can trigger those.

open a detection to see how it matched. treat weak matches as leads to check.

### what it can hear

- **range:** usually tens of meters, and up to about 100 meters outdoors with a clear view. walls, vehicles, and bags can cut that to a few meters.
- **never:** gear that is wired, purely optical, or cellular-only. that covers most other brands of license-plate reader and cellular GPS car trackers. drones that send Remote ID only over Bluetooth long range are not heard either.
- **Wi-Fi bands:** the beacon, OUI-Spy, and Mesh-Detect hear 2.4 GHz only. the ESP32-C5 also visits nine 5 GHz channels, which costs 2.4 GHz about 30% of its listening time (the app has a switch for it).
- **timing:** Wi-Fi is checked one channel at a time, so a short transmission can be missed, and Wi-Fi Eco adds more gaps. the beacon's Bluetooth scanner runs the whole time; the other boards share one radio between Wi-Fi and Bluetooth.

[radio coverage](docs/radio-coverage.md) has the channel schedule and the measured numbers.

<a id="the-phone-apps"></a>

## the apps

| platform | requires | build from source |
|---|---|---|
| iPhone and iPad | iOS or iPadOS 18 or newer | [iOS README](ios/README.md) |
| Mac | macOS 27.2 or newer, Apple M1 or later | [iOS README](ios/README.md#on-the-mac) |
| Android | Android 8 or newer | [Android README](android/README.md) |

every app has the same four tabs. **Status**, **Map**, and **Log** are [pictured above](#what-it-looks-like). **Beacon** has the board's detectors, alerts, radios, offline buffer, and firmware updates, plus this device's notifications, Live Mode, and display settings.

- the **Map** shows sightings that have a location, from the last 45 seconds, the last 15 minutes, or all history, plus the community-mapped cameras.
- the **Log** exports CSV or GPX. it holds 10,000 detections (5,000 before app 2.3.3), so export what you need to keep.

a drone that broadcasts its own position is pinned where it is; most other pins show where you were when the board heard the signal. the mapped cameras are reference data, so a missing one does not mean there is no camera.

<details>
<summary>what else the apps do</summary>

- **watch or mute a device.** permanent mutes also work on the board. timed and place mutes work only in the app, so the board can still beep for that device.
- **notify you** per category. every category starts off.
- **find a misplaced beacon.** **Find beacon** shows how strongly your phone hears it. on the beacon, the OUI-Spy, and an ESP32-C5 with a piezo, from firmware 2.3.0, it also plays loud beeps, even when alerts are muted.
- **warn you about a low battery.** the app suggests charging the beacon battery from 20% down, but sends no notification. from firmware 2.3.0 the board also chimes at 10% and 5%, and turns itself off at 0%.
- **show counts at a glance** with Live Mode and home-screen widgets (not on the Mac).
- **CarPlay** (iPhone, from app 2.4.0; see [project status](#project-status)): the board's state, recent alerts, a button for its sound, and a map of the nearest ALPR cameras.
- **accessibility:** screen readers, higher contrast, and larger text (not on the Mac). the apps are English-only for now.

on the Mac, the tabs are a sidebar, the menu bar has shortcuts for the tabs, export, and settings, and the Dock badge counts new detections once you allow notifications.

</details>

the [app guide](docs/app-guide.md) explains every tab and setting.

## privacy

- the apps have no accounts, analytics, or third-party trackers, and nothing is uploaded automatically. detections stay on your board and your own devices unless you export or share them.
- the board talks to the app over bonded, encrypted Bluetooth.
- the apps go online for map images, firmware files, and the mapped-camera data (on by default; **Map options** turns it off). those requests never include your detections, but each server sees your IP address, and the map provider sees the area you look at.
- if you allow location access, the app adds your position to sightings and sends it to the board over the encrypted link, where the offline buffer can keep it. an export can show where you, a drone, or its pilot were, so check it before you share it.

**Mesh-Detect is the exception.** it sends detections out over the mesh, and the default build uses the public channel, which anyone on the mesh can read.

- your location goes out only on a private channel, while the app is connected. firmware 2.2.0 and older also sent it on the public channel, so update an older board first.
- leave desert mode off: with it on, firmware 2.2.3 can also send out devices from categories you switched off.

three things these protections do not cover:

- **the board can be tracked.** it advertises a fixed factory Bluetooth address, because iPhones could not connect to a rotating one in testing.
- **the offline buffer's encryption does not stop forensic access to a seized board.** the key is on the board while the buffer is on, and turning the buffer off neither erases the stored records nor reliably wipes the key.
- **the board's copy of your watchlist and permanent mutes is not encrypted.** someone who takes the board can read which devices you watch or mute.

read the [privacy policy](https://soyboitech.github.io/beacons/privacy.html) and the [Bluetooth privacy details](docs/ble-protocol.md#peripheral-address-bonding-and-privacy) before you rely on any of this.

## flashing

use Chrome or Edge on a computer, and a USB-C cable that carries data. Safari cannot flash a board. a flash keeps the pairing unless you choose to erase the board; after an erase, forget the board in your phone's Bluetooth settings and pair again.

### production beacon

you normally update in the app. if a beacon needs recovery over USB, use the page for its model:

- [beacon slim flasher](https://soyboi.tech/flash.html), for the model with no power button
- [beacon battery flasher](https://soyboi.tech/flash-revb.html), for the model with a side button. it is usually off after a flash: hold the button for about a second.

**never flash one model's image onto the other, or a DIY image onto a production beacon.** the wrong image can leave the board needing USB recovery. these pages flash the main chip only; the Bluetooth scanner is updated in the app.

### DIY OUI-Spy, Mesh-Detect, and ESP32-C5

1. connect the board to your computer. **on Mesh-Detect, unplug the Heltec and connect the XIAO:** flashing the Heltec by mistake wipes Meshtastic.
2. open the [DIY flasher](https://soyboitech.github.io/beacons/) and pick the firmware for your board.
3. select the board when prompted and wait for flashing to finish.

the app cannot update an ESP32-C5 and does not tell you when newer firmware is out: check the same page and flash it again from there. the [web flasher docs](web/README.md) cover hosting it yourself and rebuilding the images.

### updating an older board

a board on firmware 2.0.6 or older cannot update in the app, because it trusts only a retired signing key. update it once over USB from its own flasher, and later updates work in the app. the [key-rotation guide](firmware/tools/RELEASE.md#ota-key-rotation) explains why.

<a id="how-the-project-is-organized"></a>

## developer documentation

| location | contents |
|---|---|
| [firmware/](firmware/) | shared detector engine, board entry points, tests, and release tools |
| [ios/](ios/) and [android/](android/) | native apps and system widgets; ios/ also builds the Mac app |
| [web/](web/) | the DIY browser flasher and its release manifests |
| [docs/](docs/) | app guide, radio coverage, signature evidence, protocol, mesh setup, and [map performance checks](docs/map-performance.md) |

the companion nRF firmware and the beacon's hardware design files are not in this repository.

good places to start:

- the [BLE protocol](docs/ble-protocol.md), for app integration
- the [signature reference](docs/signatures.md), for detector work, and the [false-positive log](docs/false-positives.md), for vendor matches that turned out to be other hardware
- the [firmware release guide](firmware/tools/RELEASE.md), for signing and publishing

these checks need no board:

```bash
firmware/tools/host-tests/run.sh                  # the detectors (build the firmware once first)
python3 firmware/tools/check-signature-drift.py   # what the firmware and both apps must agree on
(cd android && ./gradlew :app:testDebugUnitTest)  # the Android app
```

### flashing from the command line

<details>
<summary>PlatformIO commands, and notes for each board</summary>

for firmware development, use PlatformIO:

```bash
cd firmware
pio run -e oui-spy -t upload
pio device monitor -b 115200
```

[platformio.ini](firmware/platformio.ini) defines the shipping, capture, and bench environments. a build from this tree can be newer than any released firmware, and a board does not go back to an older version in the app.

- **Mesh-Detect:** use the DIY flasher, which installs 2.2.3. [mesh setup](docs/mesh-setup.md) covers local builds for other channels.
- **ESP32-C5:** the builds are `beacon-c5` (XIAO) and `beacon-c5-devkitc` (DevKitC-1, 8 MB kits only). a plain `pio run` skips them. build them from `firmware/` in their own PlatformIO folder, because their platform deletes files the other builds need: `PLATFORMIO_CORE_DIR=~/.platformio-c5 pio run -e beacon-c5 -t upload`. on the DevKitC-1 either USB-C port flashes, and serial output is on the port marked UART. [radio coverage](docs/radio-coverage.md#the-esp32-c5-builds-usb-only) has more.
- **capture builds** log nearby identifiers, raw payloads, and [capture candidates](docs/signatures.md#capture-only-alpr-vendor-prefix-candidates-206) that never reach the apps. keep those logs private, and flash shipping firmware when you are done. `odid-sim` is a Remote ID simulator for bench use only.

</details>

## project status

the source here is usually ahead of what is published. the store listings, the app's firmware screen (not for an ESP32-C5), and the DIY flasher show what you can install today. app 2.4.0, the first with CarPlay, is in the source but not in the stores yet.

new firmware goes to the beacon, the OUI-Spy, and the ESP32-C5. the published Mesh-Detect firmware stays at 2.2.3, without the security fix of 2.3.1.

versions are set in `firmware/lib/acab_core/acab_version.h`, `firmware/platformio.ini` (the beacon), `android/app/build.gradle.kts`, and `ios/project.yml`.

## license

the project's own **application and ESP32 firmware code** (the ESP32-S3 and ESP32-C5 builds) in this repository is licensed under [Apache-2.0](LICENSE). bundled third-party components keep their own licenses; see [CREDITS.md](CREDITS.md) and their license files. keep the applicable [LICENSE](LICENSE), [NOTICE](NOTICE), and third-party notices with any distribution.

the **companion nRF firmware, hardware design, PCB layout, enclosure, manufacturing files, product name, and trademarks are not covered** by that license unless explicitly stated otherwise.

## credits

- the **Colonel Panic OUI-Spy** ecosystem, for compatible hardware and earlier work
- [OpenDroneID](https://github.com/opendroneid/opendroneid-core-c), for Remote ID decoding
- [DeFlock](https://deflock.org) and the independent researchers cited in the [signature reference](docs/signatures.md)

beacons is an independent project and is not affiliated with, endorsed by, or sponsored by Colonel Panic. "OUI-Spy" and "Mesh-Detect" are Colonel Panic's product names, used here only to identify compatible hardware.
