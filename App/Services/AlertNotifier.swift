// AlertNotifier.swift (WP6). Local notifications + foreground sound on alert raise / escalate.
import Foundation
import UIKit
import UserNotifications
import AVFoundation
import PIDDecoding
import VehicleState

@MainActor final class AlertNotifier: SnapshotSink {
    static let categoryID = "alert"

    private var gate = RenotifyGate(cooldown: AlertSettings.defaults.renotifyAfter)
    private var player: AVAudioPlayer?

    init() {}

    /// Called on first session start.
    func requestAuthorization() async {
        let center = UNUserNotificationCenter.current()
        #if CARPLAY_DRIVING_TASK
        let category = UNNotificationCategory(identifier: Self.categoryID, actions: [], intentIdentifiers: [],
                                              options: [.allowInCarPlay])
        let options: UNAuthorizationOptions = [.alert, .sound, .carPlay]
        #else
        let category = UNNotificationCategory(identifier: Self.categoryID, actions: [], intentIdentifiers: [], options: [])
        let options: UNAuthorizationOptions = [.alert, .sound]
        #endif
        center.setNotificationCategories([category])
        _ = try? await center.requestAuthorization(options: options)
    }

    /// Re-creates the cooldown gate when the user edits the re-notify interval.
    func configure(cooldown: Duration) {
        gate = RenotifyGate(cooldown: cooldown)
    }

    func publish(_ snapshot: VehicleSnapshot, transitions: [AlertTransition]) {
        let now = Date.now
        for t in transitions {
            guard gate.shouldNotify(t, now: now) else { continue }
            let alert: ActiveAlert
            switch t {
            case .raised(let a), .escalated(let a): alert = a
            case .cleared: continue
            }
            post(alert)
            if UIApplication.shared.applicationState == .active {
                playSound(critical: alert.level == .critical)
            }
        }
    }

    // MARK: Notification

    private func post(_ a: ActiveAlert) {
        let content = UNMutableNotificationContent()
        let level = a.level == .critical ? "CRITICAL" : "Warning"
        content.title = "\(level): \(Self.label(a.metric))"
        content.body = "\(Self.label(a.metric)) \(Self.valueText(a.metric, a.value))"
        content.categoryIdentifier = Self.categoryID
        // The foreground beep is played by playSound; the delegate suppresses the system sound while active.
        content.sound = .default
        let request = UNNotificationRequest(identifier: "alert-\(a.id.uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    static func label(_ key: MetricKey) -> String {
        guard case .standard(let id) = key else { return "Custom PID" }
        switch id {
        case .rpm: return "RPM"
        case .coolant: return "Coolant"
        case .speed: return "Speed"
        case .voltage: return "Voltage"
        case .load: return "Engine load"
        case .intakeTemp: return "Intake air"
        case .throttle: return "Throttle"
        case .maf: return "MAF"
        case .timing: return "Timing"
        case .stft1: return "Short fuel trim"
        case .ltft1: return "Long fuel trim"
        case .oilTemp: return "Oil temperature"
        case .boost: return "Boost"
        case .baro: return "Barometric pressure"
        }
    }

    static func valueText(_ key: MetricKey, _ v: Double) -> String {
        guard case .standard(let id) = key else { return String(format: "%.1f", v) }
        switch id {
        case .rpm: return String(format: "%.0f rpm", v)
        case .coolant, .intakeTemp, .oilTemp: return String(format: "%.0f °C", v)
        case .speed: return String(format: "%.0f km/h", v)
        case .voltage: return String(format: "%.1f V", v)
        case .load, .throttle, .stft1, .ltft1: return String(format: "%.0f %%", v)
        case .maf: return String(format: "%.1f g/s", v)
        case .timing: return String(format: "%.1f °", v)
        case .boost: return String(format: "%.2f bar", v)
        case .baro: return String(format: "%.0f kPa", v)
        }
    }

    // MARK: Sound (synthesized, no resource file)

    private func playSound(critical: Bool) {
        let data = Self.beepWAV(critical: critical)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: [.duckOthers])
            try session.setActive(true)
            let p = try AVAudioPlayer(data: data)
            p.volume = 1.0
            p.prepareToPlay()
            p.play()
            player = p
            let duration = p.duration
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(duration + 0.2))
                self?.player = nil
                try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            }
        } catch {
            // Sound is best effort; the notification still shows.
        }
    }

    /// 16-bit mono PCM WAV. Warning = 1 beep, critical = 3 higher beeps.
    static func beepWAV(critical: Bool) -> Data {
        let rate = 22_050
        let freq = critical ? 1_320.0 : 880.0
        let beeps = critical ? 3 : 1
        let beepLen = Int(0.18 * Double(rate))
        let gapLen = Int(0.12 * Double(rate))
        var samples: [Int16] = []
        for b in 0 ..< beeps {
            for i in 0 ..< beepLen {
                let t = Double(i) / Double(rate)
                // 10 ms attack/release to avoid clicks.
                let env = min(1.0, min(Double(i), Double(beepLen - i)) / (0.010 * Double(rate)))
                samples.append(Int16(sin(2 * .pi * freq * t) * env * 0.8 * Double(Int16.max)))
            }
            if b < beeps - 1 { samples.append(contentsOf: [Int16](repeating: 0, count: gapLen)) }
        }
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let dataSize = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataSize)
        for s in samples { u16(UInt16(bitPattern: s)) }
        return d
    }
}
