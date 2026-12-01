import Testing
import AppAccess

struct AccessPolicyTests {
    @Test func openAllowsEverything() {
        #expect(AccessPolicy.for(.open) == AccessPolicy(loadsWhatsApp: true, showsLockCard: false,
                                                        blursContent: false, deliversAlerts: true,
                                                        allowsChatActions: true))
    }

    @Test func notStartedLoadsNothingAndShowsTheCard() {
        let p = AccessPolicy.for(.notStarted)
        #expect(!p.loadsWhatsApp && p.showsLockCard && !p.blursContent && !p.deliversAlerts)
    }

    @Test func endedKeepsTheSessionButBlursAndSilences() {
        let p = AccessPolicy.for(.ended)
        #expect(p.loadsWhatsApp && p.showsLockCard && p.blursContent && !p.deliversAlerts)
    }

    @Test func lockedStatesBlockChatAccess() {
        for s in [AccessState.notStarted, .ended] {
            #expect(!AccessPolicy.for(s).allowsChatActions)
        }
    }

    @MainActor @Test func openAccessIsAlwaysOpen() {
        let a = OpenAccess()
        a.activate()
        #expect(a.state == .open)
    }

    @MainActor @Test func openAccessHasNoSettingsRow() {
        #expect(OpenAccess().providerPage() == nil)
    }
}
