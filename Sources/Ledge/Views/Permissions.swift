import AppKit
import CoreBluetooth
import SwiftUI

/// The system permissions Ledge can use, each optional: without one, only its feature goes quiet.
enum Permission: CaseIterable, Identifiable {
    case accessibility, systemAudio, bluetooth

    var id: Self { self }

    var title: String {
        switch self {
        case .accessibility: tr("辅助功能", "Accessibility")
        case .systemAudio: tr("系统录音", "System Audio Recording")
        case .bluetooth: tr("蓝牙", "Bluetooth")
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        case .systemAudio: "waveform"
        case .bluetooth: "dot.radiowaves.left.and.right"
        }
    }

    /// What it's for, and what happens without it.
    var detail: String {
        switch self {
        case .accessibility:
            tr("接管音量、亮度键，用灵动岛替换系统提示。不授权时两者会同时出现",
               "Takes over the volume and brightness keys so the island replaces the system HUD. Without it, both appear")
        case .systemAudio:
            tr("可选，仅「波形跟随音乐」需要。只读取音量起伏，不录制、不上传",
               "Optional, only for the waveform that follows the music. Reads loudness only; nothing is recorded or sent")
        case .bluetooth:
            tr("显示 AirPods 等设备的连接与电量，首次连接设备时系统会询问",
               "Shows when AirPods and other devices connect, with their battery. macOS asks the first time")
        }
    }

    fileprivate var settingsURL: URL? {
        let anchor = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .systemAudio: "Privacy_AudioCapture"
        case .bluetooth: "Privacy_Bluetooth"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }

    func openSettings() {
        if self == .accessibility { Accessibility.requestAccess() }
        if let url = settingsURL { NSWorkspace.shared.open(url) }
    }
}

enum PermissionState: Equatable {
    case granted, denied, notAsked
    /// macOS offers no way to ask; it shows once the feature runs.
    case unknown
}

extension Permission {
    /// Read fresh each time; the user can change any of these in System Settings at any moment.
    @MainActor func state(spectrum: AudioSpectrumTap?) -> PermissionState {
        switch self {
        case .accessibility:
            return Accessibility.isTrusted ? .granted : .denied
        case .systemAudio:
            return spectrum?.isReceivingRealAudio == true ? .granted : .unknown
        case .bluetooth:
            switch CBManager.authorization {
            case .allowedAlways: return .granted
            case .denied, .restricted: return .denied
            case .notDetermined: return .notAsked
            @unknown default: return .unknown
            }
        }
    }
}

/// One permission with its live status, and a way to System Settings when it's missing.
struct PermissionRow: View {
    let permission: Permission
    @Environment(AudioSpectrumTap.self) private var spectrum: AudioSpectrumTap?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.5)) { _ in
            let state = permission.state(spectrum: spectrum)
            LabeledContent {
                switch state {
                case .granted:
                    Label(tr("已允许", "Allowed"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .labelStyle(.titleAndIcon)
                case .denied:
                    Button(tr("去允许…", "Allow…"), action: permission.openSettings)
                case .notAsked:
                    Text(tr("尚未询问", "Not asked yet")).foregroundStyle(.secondary)
                case .unknown:
                    Button(tr("打开设置…", "Open Settings…"), action: permission.openSettings)
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: permission.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(permission.title)
                        Text(permission.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
