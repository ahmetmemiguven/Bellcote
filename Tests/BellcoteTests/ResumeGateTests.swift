import Testing
@testable import Bellcote

import Foundation

struct ResumeGateTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func openGateAdmitsEverything() {
        var g = ResumeGate()
        let r1 = g.admit(.unreadTitle(0))
        #expect(r1)
        let r2 = g.admit(.login(loggedIn: false, qr: false))
        #expect(r2)
        let r3 = g.admit(.state(loggedIn: false, chatCount: 0))
        #expect(r3)
        let r4 = g.admit(.notify)
        #expect(r4)
    }

    @Test func closedGateHidesTheReloadDip() {
        var g = ResumeGate()
        g.close(at: t0)
        let r5 = g.admit(.unreadTitle(0))
        #expect(!r5)
        let r6 = g.admit(.state(loggedIn: false, chatCount: 0))
        #expect(!r6)
        let r7 = g.admit(.state(loggedIn: true, chatCount: 0))
        #expect(!r7)
        let r8 = g.admit(.login(loggedIn: false, qr: false))
        #expect(!r8)
        let r9 = g.admit(.notify)
        #expect(!r9)
        #expect(g.isClosed)
    }

    @Test func signedInWithoutChatsKeepsItClosed() {
        var g = ResumeGate()
        g.close(at: t0)
        let r10 = g.admit(.login(loggedIn: true, qr: false))
        #expect(r10)
        #expect(g.isClosed)
    }

    @Test func chatListOpensTheGate() {
        var g = ResumeGate()
        g.close(at: t0)
        let r11 = g.admit(.state(loggedIn: true, chatCount: 5))
        #expect(r11)
        #expect(!g.isClosed)
        let r12 = g.admit(.notify)
        #expect(r12)
    }

    @Test func qrEndsTheGate() {
        var g = ResumeGate()
        g.close(at: t0)
        let r13 = g.admit(.login(loggedIn: false, qr: true))
        #expect(r13)
        let r14 = g.admit(.unreadTitle(0))
        #expect(r14)
    }

    @Test func bridgeMessagesMapToGateEvents() {
        let state = WebController.gateEvent(["type": "state", "loggedIn": true, "chats": [["title": "A"], ["title": "B"]]])
        #expect(state == .state(loggedIn: true, chatCount: 2))
        #expect(WebController.gateEvent(["type": "state"]) == .state(loggedIn: false, chatCount: 0))
        #expect(WebController.gateEvent(["type": "login", "loggedIn": false, "qr": true]) == .login(loggedIn: false, qr: true))
        #expect(WebController.gateEvent(["type": "notify", "id": "x"]) == .notify)
        #expect(WebController.gateEvent(["type": "messages"]) == nil)
    }

    @Test func pageNeedsAWindowUntilTheChatListIsIn() {
        func needs(page: Bool = true, resuming: Bool = false, loggedIn: Bool, chats: Bool, qr: Bool = false) -> Bool {
            WebController.needsOnScreenWindow(hasPage: page, resuming: resuming, loggedIn: loggedIn,
                                              hasChats: chats, showsQR: qr)
        }
        #expect(needs(loggedIn: false, chats: false))
        #expect(needs(loggedIn: true, chats: false))
        #expect(!needs(loggedIn: true, chats: true))
        // A rebuilt page keeps the old chat list; it still needs the window until the gate opens.
        #expect(needs(resuming: true, loggedIn: true, chats: true))
        #expect(!needs(loggedIn: false, chats: false, qr: true))
        #expect(!needs(page: false, loggedIn: false, chats: false))
    }

    // The title count is dropped while closed; the controller replays it once, when the gate opens.
    @Test func reportsTheAdmitThatOpenedIt() {
        var g = ResumeGate()
        g.close(at: t0)
        let r1 = g.admit(.login(loggedIn: true, qr: false))
        #expect(r1 && !g.openedOnLastAdmit)
        let r2 = g.admit(.state(loggedIn: true, chatCount: 3))
        #expect(r2 && g.openedOnLastAdmit)
        let r3 = g.admit(.state(loggedIn: true, chatCount: 3))
        #expect(r3 && !g.openedOnLastAdmit)
    }

    // A page stuck on neither chats nor QR ("Use here", no chats, a stall) must not drop alerts forever.
    @Test func opensAfterTheTimeout() {
        var g = ResumeGate()
        g.close(at: t0)
        let early = g.expire(now: t0 + ResumeGate.timeout - 1)
        #expect(!early && g.isClosed)
        let late = g.expire(now: t0 + ResumeGate.timeout)
        #expect(late && !g.isClosed)
        let again = g.expire(now: t0 + ResumeGate.timeout + 5)
        #expect(!again)
    }

    // A clock set back while closed must not keep alerts silent for the size of the jump.
    @Test func clockSetBackStillExpires() {
        var g = ResumeGate()
        g.close(at: t0)
        let opened = g.expire(now: t0 - 3_600)
        #expect(opened && !g.isClosed)
    }

    // While a resumed page signs back in, the top bar shows the loading row (with Retry), not the old strip.
    @Test @MainActor func resumingShowsTheLoadingRow() {
        let state = AppState(defaults: UserDefaults(suiteName: "ResumeGateTests-\(UUID().uuidString)")!)
        state.setLoggedIn(true)
        #expect(state.showsChatStrip)
        state.resuming = true
        #expect(!state.showsChatStrip)
    }

    // User scripts run again on every load of the same web view, so the mute must be a separate script
    // that is dropped once the gate opens; otherwise any later reload would silence the chime for good.
    @Test func quietIsOnlyInTheResumeScripts() {
        let resuming = WebController.userScriptSources(startQuiet: true)
        let normal = WebController.userScriptSources(startQuiet: false)
        #expect(resuming.first == WebController.startQuietScript)
        #expect(!normal.contains(WebController.startQuietScript))
        #expect(Array(resuming.dropFirst()) == normal)
    }

    // A file or video upload is work in flight: pausing mid-upload would lose the send.
    @Test func fileSendCountsAsBusy() {
        #expect(MediaStore.UploadStatus.sending(count: 2).isSending)
        #expect(!MediaStore.UploadStatus.idle.isSending)
        #expect(!MediaStore.UploadStatus.failed("x").isSending)
    }

    // WhatsApp's own chime plays inside the page while the popover is closed; a resumed page starts muted.
    @Test func bridgeCanStartQuiet() {
        #expect(Bridge.script.contains("window.__wbStartQuiet"))
        #expect(Bridge.script.contains("setQuiet: (on) =>"))
        #expect(WebController.startQuietScript.contains("window.__wbStartQuiet = true"))
    }
}
