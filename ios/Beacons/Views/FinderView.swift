import Combine
import SwiftUI

/// Who needs the screen to stay on. iOS has one flag for all of them, so it is cleared only when the
/// last one is done. MAIN THREAD.
enum ScreenHold {
    case finder, findBeacon, update
    private static var held: Set<ScreenHold> = []

    func set(_ on: Bool) {
        if on { Self.held.insert(self) } else { Self.held.remove(self) }
        UIApplication.shared.isIdleTimerDisabled = !Self.held.isEmpty
    }
}

/// Full-screen hot/cold view for walking a tracker or a network camera down, opened from the
/// dossier's SIGNAL panel ("Find it"). The live dBm is big enough to read at arm's length, the dial
/// pulls the dot toward the middle as the signal strengthens, the history line is the dossier's
/// own fixed-scale Sparkline, and the screen stays awake while it is open (auto-lock mid-search was
/// the reason to leave the dossier for this). Signal strength only: nothing here claims a direction.
///
/// The board delivers every tracker sighting, so a tracker's number moves as you walk. A network
/// camera is a firehose row whose repeats the board drops, so for a camera this view holds the
/// board's finder focus ({"focus"}, ble-protocol.md *Finder focus*) while it is open, and the
/// SIGNAL panel offers it only on a board that reports one (BLEManager.finderFocusSupported). For
/// its first ~12 s a camera's number moves in bursts while the board's Wi-Fi hop learns its
/// channel; then the board holds Wi-Fi on that channel and the number steadies. finderCameraNote
/// tells the user what that hold costs.
/// TWIN: android DetailScreen.kt `FinderScreen`.
struct FinderView: View {
    let detection: Detection
    @EnvironmentObject var ble: BLEManager
    @Environment(\.dismiss) private var dismiss
    /// Same 1 s clock as the dossier's staleTick, so LIVE turns STALE when the tag goes quiet.
    @State private var now = Date()
    @State private var tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// The live row, as in the dossier: the captured copy can never update.
    private var d: Detection { ble.detection(for: detection.id) ?? detection }

    var body: some View {
        let stale = dossierSignalIsStale(isDemoMode: ble.demoMode,
                                         storeIsStale: ble.isStale(for: d.id, asOf: now))
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Circle().fill(d.type.tint).frame(width: 12, height: 12).accessibilityHidden(true)
                    Text(d.type.inlineCategory)
                        .font(ACABTheme.font(.title2, weight: .semibold)).foregroundStyle(ACABTheme.text)
                    Spacer(minLength: 8)
                    Text(d.source.label)
                        .font(ACABTheme.telemetry(.subheadline, weight: .regular)).foregroundStyle(ACABTheme.dim)
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(ACABTheme.font(.body, weight: .semibold)).foregroundStyle(ACABTheme.text)
                            .frame(width: ACABTheme.hit, height: ACABTheme.hit)
                            .background(ACABTheme.bg2, in: Circle())
                    }
                    .macCancelShortcut()
                    .macHelp("Close")
                    .accessibilityLabel("Close")
                }
                Text("\(d.titleName) · \(dossierHeroSubtitle(node: d.nodeName, makerOrVendor: d.maker ?? d.vendor, headline: d.titleName))")
                    .font(ACABTheme.telemetry(.subheadline, weight: .regular)).foregroundStyle(ACABTheme.dim)
                    .fixedSize(horizontal: false, vertical: true)

                FinderReadout(rssi: d.rssi, trend: ble.rssiTrend(for: d.id), tint: d.type.tint, stale: stale)

                Kicker(DashboardView.noDirectionCaptionText)
                Text(finderHint)
                    .font(ACABTheme.font(.callout)).foregroundStyle(ACABTheme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                if d.type == .networkCamera {
                    Text(finderCameraNote)
                        .font(ACABTheme.font(.callout)).foregroundStyle(ACABTheme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
        }
        .background(ACABTheme.bg.ignoresSafeArea())
        .onReceive(tick) { now = $0 }
        .onAppear { ScreenHold.finder.set(true) }
        .onDisappear { ScreenHold.finder.set(false) }
        // A camera's focus: re-sent every 10 s because the board forgets it 30 s after the last
        // write, and cleared by the same task as it ends, so no late re-send can follow the clear.
        .task {
            guard detection.type == .networkCamera else { return }
            defer { ble.setFinderFocus(nil) }
            while !Task.isCancelled {
                ble.setFinderFocus(detection.mac)
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }
}

/// The finder's one instruction. The beacon, not the phone, measures the signal, so walking the
/// phone around on its own changes nothing. TWIN: android DetailScreen.kt `FINDER_HINT`.
#if targetEnvironment(macCatalyst)
let finderHint = "Carry the beacon as you walk. It hears the signal, not this Mac. The number climbs toward 0 as you get closer."
#else
let finderHint = "Carry the beacon as you walk. It hears the signal, not your phone. The number climbs toward 0 as you get closer."
#endif

/// A camera hunt holds the beacon's Wi-Fi on that camera's channel (ble-protocol.md *Finder focus*),
/// so it hears no other Wi-Fi meanwhile. TWIN: android DetailScreen.kt `FINDER_CAMERA_NOTE`.
let finderCameraNote = "After a few seconds the beacon listens only to the Wi-Fi channel this camera uses, until you close this. Bluetooth detection carries on."

/// The finder's live readout: the dBm big enough to read at arm's length, the dial, LIVE or STALE,
/// and the signal graph. Shared by FinderView and the Find beacon page. Its parts are siblings, so
/// the caller's stack spaces them. TWIN: android DetailScreen.kt `FinderReadout`.
struct FinderReadout: View {
    let rssi: Int?
    let trend: [Int]
    let tint: Color
    let stale: Bool
    @EnvironmentObject var ble: BLEManager
    @ScaledMetric(relativeTo: .largeTitle) private var readoutSize: CGFloat = 88

    var body: some View {
        let tone = stale ? ACABTheme.dim : tint
        Group {
            HStack(alignment: .center, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(rssi.map(String.init) ?? "--")
                        .font(ACABTheme.telemetryFixed(min(readoutSize, 132), weight: .bold))
                        .foregroundStyle(stale ? ACABTheme.dim : ACABTheme.text)
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text("dBm").font(ACABTheme.telemetry(.title3, weight: .regular)).foregroundStyle(ACABTheme.dim)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(rssi.map { "Signal strength \($0) decibels relative to one milliwatt" } ?? "No signal reading yet")
                .accessibilityAddTraits(.updatesFrequently)
                Spacer(minLength: 0)
                FinderDial(rssi: rssi ?? signalGraphFloorDbm, tint: tone).frame(width: 96, height: 96)
            }
            Text(dossierSignalWord(isDemoMode: ble.demoMode, stale: stale))
                .font(ACABTheme.telemetry(.footnote, weight: .semibold))
                .tracking(ACABTheme.telemetryTracking)
                .foregroundStyle(stale ? ACABTheme.dim : ACABTheme.text)

            // The dossier's graph, edge words and all, just taller.
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("STRONG")
                    Spacer(minLength: 0)
                    Text("WEAK")
                }
                .font(ACABTheme.telemetry(.caption2)).foregroundStyle(ACABTheme.dim)
                .tracking(ACABTheme.telemetryTracking)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityHidden(true)
                Sparkline(values: trend, tint: tone)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Signal history")
                    .accessibilityValue("Strong at the top, weak at the bottom")
            }
            .frame(height: 140)
            .padding(14)
            .background(ACABTheme.bg2, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

/// The phone's own reading of the link to the beacon, newest last. Its own object, so a reading a
/// second redraws the Find beacon page and nothing else that watches BLEManager.
/// TWIN: Android AcabBleManager.linkRssi.
final class LinkSignal: ObservableObject {
    @Published private(set) var trend: [Int] = []
    /// 127 is Bluetooth's "no reading". TWIN: Android `withLinkRssi`.
    func add(_ rssi: Int) {
        guard (-126 ... -1).contains(rssi) else { return }
        trend = Array((trend + [rssi]).suffix(60))
    }
    func clear() { trend = [] }
}

/// The Find beacon page: opening it plays the board's find sound once, and the readout shows how
/// strongly THIS device hears the beacon. The other way round from FinderView, where the beacon
/// hears a tag. The page stays open when the link drops, because walking back into range is how the
/// search goes on. TWIN: android DeviceScreen.kt `FindBeaconContent`.
struct FindBeaconCard: View {
    @EnvironmentObject var ble: BLEManager
    @ObservedObject var signal: LinkSignal
    /// Once per push. onAppear also runs when the user comes back to this tab.
    @State private var opened = false

    private var connected: Bool { ble.demoMode || ble.sessionReady }
    /// False once the search is over (disconnected, Bluetooth off, sample data left). The connect
    /// screen then covers this page without removing it, so onDisappear never comes. Not
    /// `isReconnecting`: that ends when the link is up, before the session is ready, and the gap
    /// would clear the trend the user is walking back along.
    private var searching: Bool { connected || ble.connectionState == .connecting }
    private var playsSound: Bool { ble.demoMode || ble.status?.playsFindSound == true }
    private var trend: [Int] { ble.demoMode ? findBeaconSampleTrend : signal.trend }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            FinderReadout(rssi: trend.last, trend: trend, tint: ACABTheme.tint,
                          stale: !connected || trend.isEmpty)
            if playsSound {
                Button { ble.playFindSound() } label: {
                    Label("Play Sound", systemImage: "speaker.wave.3")
                        .font(ACABTheme.font(.body, weight: .semibold))
                        // onAccent on a tint capsule, not .borderedProminent (white on tint fails contrast).
                        .foregroundStyle(ble.hardwareControlsEnabled ? ACABTheme.onAccent : ACABTheme.faint)
                        .frame(maxWidth: .infinity, minHeight: ACABTheme.hit)
                        .background(ble.hardwareControlsEnabled ? ACABTheme.tint : ACABTheme.bg2, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!ble.hardwareControlsEnabled)
            } else if connected, let status = ble.status {   // nil for a moment after a reconnect
                note(status.isMeshDetect ? findBeaconNoBuzzer : findBeaconNeedsFirmware)
            }
            if !connected { note(findBeaconOutOfRange) }
            Kicker(DashboardView.noDirectionCaptionText)
            note(playsSound ? "\(findBeaconHint) \(findBeaconSoundHint)" : findBeaconHint)
        }
        .onAppear {
            guard !opened else { return }
            opened = true
            if ble.status?.playsFindSound == true { ble.playFindSound() }
        }
        .task(id: searching) {
            guard searching else { return }
            signal.clear()
            ScreenHold.findBeacon.set(true)
            defer { ScreenHold.findBeacon.set(false) }
            while !Task.isCancelled {
                ble.readLinkRssi()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(ACABTheme.font(.callout)).foregroundStyle(ACABTheme.dim)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// TWINS: android DeviceScreen.kt FIND_BEACON_HINT, FIND_BEACON_SOUND_HINT, FIND_BEACON_OUT_OF_RANGE,
/// FIND_BEACON_NO_BUZZER, FIND_BEACON_NEEDS_FIRMWARE and FIND_BEACON_SAMPLE_TREND.
#if targetEnvironment(macCatalyst)
let findBeaconHint = "Walk around with this Mac. The number climbs toward 0 as you get closer."
#else
let findBeaconHint = "Walk around with your phone. The number climbs toward 0 as you get closer."
#endif
let findBeaconSoundHint = "The sound plays at full volume, even when alerts are muted."
let findBeaconOutOfRange = "The beacon is out of range or off. Walk back to where the number was highest, and it picks up again when the beacon reconnects."
let findBeaconNoBuzzer = "This board has no buzzer, so follow the signal."
let findBeaconNeedsFirmware = "Playing a sound needs beacon firmware 2.3.0 or later. The signal works on any version."
let findBeaconSampleTrend = [-84, -82, -83, -78, -75, -76, -71, -66, -67, -62, -58]

/// Rings with the device's dot nearer the middle the stronger it reads, on the dossier graph's
/// fixed scale (signalGraphFraction). The dot's angle is fixed: the beacon hears strength only,
/// so no angle on this dial means anything. TWIN: android DetailScreen.kt `FinderDial`.
private struct FinderDial: View {
    let rssi: Int
    let tint: Color
    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            for f in [1.0, 0.66, 0.33] as [CGFloat] {
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r * f, y: c.y - r * f, width: 2 * r * f, height: 2 * r * f)),
                           with: .color(ACABTheme.line), lineWidth: 1)
            }
            let dist = r * 0.85 * CGFloat(1 - signalGraphFraction(rssi: rssi))
            let p = CGPoint(x: c.x + dist * 0.7071, y: c.y - dist * 0.7071)   // fixed 45 degrees
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(tint))
        }
        .accessibilityHidden(true)
    }
}
