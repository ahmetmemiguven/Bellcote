import Foundation

/// The text behind "Copy Diagnostic Info": what a bug report needs, and nothing from the WhatsApp
/// account (no chat names, messages, phone numbers or counts). It is only copied to the clipboard;
/// Bellcote never sends it anywhere. The text stays in English so maintainers can read every report.
struct DiagnosticsReport {
    struct CrashReport: Equatable {
        var name: String
        var date: Date
    }

    var appVersion: String
    var build: String
    var osVersion: String
    var architecture: String
    var memoryMB: Int?
    var loggedIn: Bool
    var loadingStage: String
    var missingParts: [String]
    /// When the hidden page last sent the chat list, and how many of its passes hung.
    var lastChatList: Date? = nil
    var chatListStalls = 0
    var settings: [(String, String)]
    var crashReports: [CrashReport]

    /// Crash reports older than this are left out.
    static let crashWindow: TimeInterval = 30 * 24 * 3600
    static let maxCrashReports = 5

    func text(now: Date) -> String {
        let f = ISO8601DateFormatter()
        var lines = [
            "Bellcote \(appVersion) (\(build))",
            "macOS \(osVersion), \(architecture)",
            "Memory: \(memoryMB.map { "\($0) MB" } ?? "unknown")",
            "WhatsApp Web: \(loggedIn ? "signed in" : "not signed in"), loading stage: \(loadingStage)",
            "Missing parts of WhatsApp Web: \(missingParts.isEmpty ? "none" : missingParts.joined(separator: ", "))",
            "Chat list last received: \(lastChatList.map { "\(Int(now.timeIntervalSince($0).rounded())) s ago" } ?? "never"), stuck passes: \(chatListStalls)",
        ]
        if !settings.isEmpty {
            lines.append("Settings: " + settings.map { "\($0.0)=\($0.1)" }.joined(separator: ", "))
        }
        let recent = Self.recentCrashes(crashReports, now: now)
        if recent.isEmpty {
            lines.append("Crash reports (last 30 days): none")
        } else {
            let total = crashReports.filter { now.timeIntervalSince($0.date) < Self.crashWindow }.count
            lines.append("Crash reports (last 30 days): \(total)")
            lines += recent.map { "  \(f.string(from: $0.date))  \($0.name)" }
        }
        return lines.joined(separator: "\n")
    }

    static func recentCrashes(_ reports: [CrashReport], now: Date) -> [CrashReport] {
        Array(reports.filter { now.timeIntervalSince($0.date) < crashWindow }
            .sorted { $0.date > $1.date }
            .prefix(maxCrashReports))
    }

    /// macOS writes a crash report for every app to ~/Library/Logs/DiagnosticReports, named after the
    /// executable ("Bellcote-2026-11-29-061512.ips").
    static func isOwnCrashReport(_ fileName: String) -> Bool {
        fileName.hasPrefix("Bellcote-") && (fileName.hasSuffix(".ips") || fileName.hasSuffix(".crash"))
    }
}
