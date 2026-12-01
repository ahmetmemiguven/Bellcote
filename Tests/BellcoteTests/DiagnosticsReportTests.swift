import Foundation
import Testing
@testable import Bellcote

struct DiagnosticsReportTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func report(crashes: [DiagnosticsReport.CrashReport] = [], missing: [String] = []) -> DiagnosticsReport {
        DiagnosticsReport(appVersion: "1.2.3", build: "42", osVersion: "26.1.0", architecture: "Apple silicon",
                          memoryMB: 180, loggedIn: true, loadingStage: "chats", missingParts: missing,
                          settings: [("notificationMode", "badge")], crashReports: crashes)
    }

    @Test func textHasVersionsAndState() {
        let text = report(missing: ["composer"]).text(now: now)
        #expect(text.contains("Bellcote 1.2.3 (42)"))
        #expect(text.contains("macOS 26.1.0, Apple silicon"))
        #expect(text.contains("Memory: 180 MB"))
        #expect(text.contains("signed in"))
        #expect(text.contains("Missing parts of WhatsApp Web: composer"))
        #expect(text.contains("notificationMode=badge"))
        #expect(text.contains("Crash reports (last 30 days): none"))
    }

    @Test func reportsWhenTheChatListLastArrived() {
        #expect(report().text(now: now).contains("Chat list last received: never, stuck passes: 0"))
        var r = report()
        r.lastChatList = now - 12
        r.chatListStalls = 2
        #expect(r.text(now: now).contains("Chat list last received: 12 s ago, stuck passes: 2"))
    }

    @Test func listsOnlyRecentCrashesNewestFirst() {
        let day: TimeInterval = 24 * 3600
        let crashes = (0..<8).map { DiagnosticsReport.CrashReport(name: "Bellcote-\($0).ips", date: now - Double($0) * day) }
            + [DiagnosticsReport.CrashReport(name: "Bellcote-old.ips", date: now - 40 * day)]
        let recent = DiagnosticsReport.recentCrashes(crashes, now: now)
        #expect(recent.count == DiagnosticsReport.maxCrashReports)
        #expect(recent.first?.name == "Bellcote-0.ips")
        #expect(!recent.contains { $0.name == "Bellcote-old.ips" })
        #expect(report(crashes: crashes).text(now: now).contains("Crash reports (last 30 days): 8"))
    }

    @Test func recognizesOwnCrashReports() {
        #expect(DiagnosticsReport.isOwnCrashReport("Bellcote-2026-11-29-061512.ips"))
        #expect(DiagnosticsReport.isOwnCrashReport("Bellcote_2026.crash") == false)
        #expect(!DiagnosticsReport.isOwnCrashReport("Safari-2026-11-29-061512.ips"))
        #expect(!DiagnosticsReport.isOwnCrashReport("Bellcote-2026.diag"))
    }
}
