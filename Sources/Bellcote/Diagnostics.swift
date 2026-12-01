import AppKit
import Darwin

/// Collects `DiagnosticsReport` from the running app. Local only: nothing is sent.
@MainActor enum Diagnostics {
    static func report(state: AppState) -> DiagnosticsReport {
        let info = Bundle.main.infoDictionary ?? [:]
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return DiagnosticsReport(
            appVersion: info["CFBundleShortVersionString"] as? String ?? "?",
            build: info["CFBundleVersion"] as? String ?? "?",
            osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            architecture: architecture,
            memoryMB: memoryFootprintMB(),
            loggedIn: state.loggedIn,
            loadingStage: String(describing: state.loading.stage),
            missingParts: state.webChangedParts.map(\.rawValue),
            lastChatList: state.lastChatListAt,
            chatListStalls: state.chatListStalls,
            settings: [
                ("notificationMode", state.notificationMode.rawValue),
                ("reduceMotion", NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? "on" : "off"),
                ("language", Locale.preferredLanguages.first ?? "?"),
            ],
            crashReports: crashReports())
    }

    static func copyToPasteboard(state: AppState) {
        let text = report(state: state).text(now: .now)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static var architecture: String {
        #if arch(arm64)
        return "Apple silicon"
        #else
        return "Intel"
        #endif
    }

    /// The figure Activity Monitor shows as Memory for this process. WebKit's own processes
    /// (WhatsApp Web itself) are counted separately by macOS and are not included.
    private static func memoryFootprintMB() -> Int? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int(info.phys_footprint / 1_048_576)
    }

    private static func crashReports() -> [DiagnosticsReport.CrashReport] {
        let fm = FileManager.default
        let folder = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
        guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return [] }
        return files.compactMap { url in
            guard DiagnosticsReport.isOwnCrashReport(url.lastPathComponent),
                  let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            else { return nil }
            return DiagnosticsReport.CrashReport(name: url.lastPathComponent, date: date)
        }
    }
}
