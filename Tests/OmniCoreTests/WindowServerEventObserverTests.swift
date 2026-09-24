import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

@Suite("OmniCore Gen6: WindowServer SLS Event Observer & Mailbox Tests")
struct WindowServerEventObserverTests {

    @Test("Notification Mapping: Translates SLS event IDs to typed events")
    func testNotificationMapping() {
        #expect(WindowServerEvent.from(slsEvent: 806, wid: 10) == .moved(wid: 10))
        #expect(WindowServerEvent.from(slsEvent: 807, wid: 20) == .resized(wid: 20))
        #expect(WindowServerEvent.from(slsEvent: 808, wid: 30) == .ordered(wid: 30))
        #expect(WindowServerEvent.from(slsEvent: 1508, wid: 0) == .spaceChanged)
        #expect(WindowServerEvent.from(slsEvent: 1508, wid: 40) == .focusOrSpaceChanged(wid: 40))
        #expect(WindowServerEvent.from(slsEvent: 9999, wid: 50) == nil)
    }

    @Test("Mailbox Coalescing: Rapid redundant events coalesce to latest event per window")
    func testMailboxCoalescing() {
        let mailbox = WindowServerEventMailbox()
        for i in 0..<50 {
            mailbox.post(.moved(wid: 100, frame: CGRect(x: CGFloat(i * 2), y: 0, width: 400, height: 300)))
        }

        let coalesced = mailbox.drain()
        #expect(coalesced.count == 1)
        if case .moved(let wid, let frame) = coalesced[0] {
            #expect(wid == 100)
            #expect(frame.origin.x == 98.0) // Latest event preserved
        } else {
            Issue.record("Expected .moved event")
        }
    }

    @Test("Multi-Window Independence: Distinct windows coalesce into distinct entries")
    func testMultiWindowCoalescing() {
        let mailbox = WindowServerEventMailbox()
        mailbox.post(.moved(wid: 1, frame: .zero))
        mailbox.post(.moved(wid: 2, frame: .zero))
        mailbox.post(.moved(wid: 1, frame: CGRect(x: 10, y: 10, width: 10, height: 10)))

        let coalesced = mailbox.drain()
        #expect(coalesced.count == 2)
        #expect(coalesced[0].wid == 1) // First-seen insertion order preserved
        #expect(coalesced[1].wid == 2)
    }

    @Test("Thread Safety: Concurrent event ingestion maintains mailbox integrity")
    func testConcurrentMailboxIngestion() async {
        let mailbox = WindowServerEventMailbox()
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<10 {
                group.addTask {
                    for j in 0..<100 {
                        let wid = UInt32(i * 100 + j)
                        mailbox.post(.resized(wid: wid, frame: CGRect(x: 0, y: 0, width: 100, height: 100)))
                    }
                }
            }
        }
        let events = mailbox.drain()
        #expect(!events.isEmpty)
        #expect(mailbox.drain().isEmpty) // Subsequent drain is empty
    }

    @Test("Observer Lifecycle: Start and Stop Idempotency")
    func testObserverLifecycle() {
        let cid = WindowServerConnection.current.connectionID
        let observer = WindowServerEventObserver(connectionID: cid)
        observer.start()
        observer.start() // Idempotent start
        #expect(observer.mailbox.isEmpty)
        observer.stop()
        observer.stop() // Idempotent stop
    }

    @Test("Tracked Windows Update: Registration does not throw or crash")
    func testTrackedWindowsUpdate() {
        let cid = WindowServerConnection.current.connectionID
        let observer = WindowServerEventObserver(connectionID: cid)
        observer.updateTrackedWindows([101, 102, 103])
        observer.updateTrackedWindows([101, 104])
        #expect(observer.mailbox.isEmpty)
    }
}
