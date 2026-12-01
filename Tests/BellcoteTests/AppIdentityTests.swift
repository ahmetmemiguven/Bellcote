import Testing
@testable import Bellcote

struct AppIdentityTests {
    @Test func usesTheBundleIdentifierWhenPresent() {
        #expect(AppIdentity.resolve("io.github.example.test") == "io.github.example.test")
    }

    @Test func fallsBackWithoutABundle() {
        #expect(AppIdentity.resolve(nil) == "io.github.ahmetmemiguven.bellcote")
        #expect(AppIdentity.resolve("") == "io.github.ahmetmemiguven.bellcote")
    }
}
