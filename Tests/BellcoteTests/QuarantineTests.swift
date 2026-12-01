import CoreServices
import Foundation
import Testing
@testable import Bellcote

struct QuarantineTests {
    @Test func propertiesRecordNoOriginURL() {
        let p = Quarantine.properties(agentName: "Bellcote", agentBundleID: "io.github.ahmetmemiguven.bellcote",
                                      date: Date(timeIntervalSince1970: 0))
        #expect(p[kLSQuarantineAgentNameKey as String] as? String == "Bellcote")
        #expect(p[kLSQuarantineTypeKey as String] as? String == kLSQuarantineTypeWebDownload as String)
        #expect(p[kLSQuarantineDataURLKey as String] == nil)
        #expect(p[kLSQuarantineOriginURLKey as String] == nil)
    }

    @Test func marksAFileOnce() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Installer.dmg")
        try Data("x".utf8).write(to: file)

        #expect(!Quarantine.isQuarantined(file))
        #expect(Quarantine.mark(file))
        #expect(Quarantine.isQuarantined(file))
        #expect(Quarantine.mark(file)) // already flagged: left as it is

        // Copies (Save, drag to Finder) keep the flag.
        let copy = dir.appendingPathComponent("Copy.dmg")
        try FileManager.default.copyItem(at: file, to: copy)
        #expect(Quarantine.isQuarantined(copy))
    }
}
