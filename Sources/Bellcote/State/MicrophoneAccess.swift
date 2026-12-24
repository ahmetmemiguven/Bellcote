import AVFoundation
import Foundation

/// Whether Bellcote may use the microphone, for the Welcome window and Customization. Recording asks by itself
/// too (`WebController.askForMicrophone`), so nobody has to answer here first.
enum MicrophoneAccess: Equatable {
    case notAsked
    case allowed
    case denied

    init(_ status: AVAuthorizationStatus) {
        switch status {
        case .authorized: self = .allowed
        case .notDetermined: self = .notAsked
        default: self = .denied // refused, or a device profile forbids it
        }
    }

    static var current: MicrophoneAccess { MicrophoneAccess(AVCaptureDevice.authorizationStatus(for: .audio)) }

    static let systemSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
}
