import XCTest
@testable import Strand

/// The Power saving → Strap connection settings. The invariants: with everything off nothing changes, a pause
/// stops every automatic sync, an interval lets exactly one through per window, and the user's own sync always
/// runs.
final class LinkSavingPolicyTests: XCTestCase {

    private let now: TimeInterval = 1_800_000_000
    private let automatic: [BackfillTrigger] = [.periodic, .strap, .connect, .foreground]

    private func allows(_ s: LinkSavingSettings, _ t: BackfillTrigger, syncedAgo: TimeInterval?,
                        attemptedAgo: TimeInterval? = nil, manualChain: Bool = false) -> Bool {
        s.allows(t, now: now, lastSyncAt: syncedAgo.map { now - $0 },
                 lastAttemptAt: attemptedAgo.map { now - $0 }, continuesManualSync: manualChain)
    }

    func testDefaultsChangeNothing() {
        let off = LinkSavingSettings()
        XCTAssertFalse(off.isActive)
        XCTAssertFalse(off.holdsStreamsOff(workoutActive: false))
        for t in automatic + [.manual, .autoContinue] {
            XCTAssertTrue(allows(off, t, syncedAgo: 1, attemptedAgo: 1))
        }
    }

    func testEveryIntervalOpensOnlyOnceItHasPassed() {
        for hours in LinkSavingSettings.intervalChoices where hours > 0 {
            let s = LinkSavingSettings(intervalHours: hours)
            let window = TimeInterval(hours) * 3600
            for t in automatic {
                XCTAssertFalse(allows(s, t, syncedAgo: window - 1, attemptedAgo: window - 1), "\(hours) h \(t)")
                XCTAssertTrue(allows(s, t, syncedAgo: window, attemptedAgo: window), "\(hours) h \(t)")
            }
            XCTAssertEqual(s.secondsUntilDue(now: now, lastSyncAt: now - 60), window - 60)
        }
    }

    func testNeverSyncedIsDue() {
        for t in automatic { XCTAssertTrue(allows(LinkSavingSettings(intervalHours: 24), t, syncedAgo: nil)) }
    }

    /// A sync that broke off leaves the interval open, but strap events must not retry it every few seconds.
    func testUnfinishedSyncIsRetriedAfterAGap() {
        let s = LinkSavingSettings(intervalHours: 1)
        XCTAssertFalse(allows(s, .strap, syncedAgo: 7200, attemptedAgo: 899))
        XCTAssertFalse(allows(s, .periodic, syncedAgo: 7200, attemptedAgo: 899))
        XCTAssertTrue(allows(s, .strap, syncedAgo: 7200, attemptedAgo: 900))
        XCTAssertTrue(allows(s, .connect, syncedAgo: 7200, attemptedAgo: 10))
    }

    func testPauseStopsAutomaticSyncsButNotTheUsersOwn() {
        let s = LinkSavingSettings(intervalHours: 1, paused: true)
        for t in automatic { XCTAssertFalse(allows(s, t, syncedAgo: nil)) }
        XCTAssertTrue(allows(s, .manual, syncedAgo: 1))
        XCTAssertTrue(allows(s, .autoContinue, syncedAgo: 1, manualChain: true))
        XCTAssertFalse(allows(s, .autoContinue, syncedAgo: 1))
    }

    /// A deep backlog arrives in several passes; the interval must not cut it after the first.
    func testIntervalLetsARunningSyncFinish() {
        XCTAssertTrue(allows(LinkSavingSettings(intervalHours: 24), .autoContinue, syncedAgo: 1))
    }

    func testClockMovedBackDoesNotLockSyncingOut() {
        XCTAssertTrue(allows(LinkSavingSettings(intervalHours: 24), .periodic, syncedAgo: -86_400, attemptedAgo: -86_400))
    }

    func testWorkoutLiftsTheStreamHold() {
        for s in [LinkSavingSettings(intervalHours: 1), LinkSavingSettings(paused: true)] {
            XCTAssertTrue(s.holdsStreamsOff(workoutActive: false))
            XCTAssertFalse(s.holdsStreamsOff(workoutActive: true))
        }
    }

    func testLoadReadsStoredValuesAndRejectsAnUnknownInterval() throws {
        let name = "LinkSavingPolicyTests"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        d.removePersistentDomain(forName: name)
        XCTAssertEqual(LinkSavingSettings.load(d), LinkSavingSettings())
        d.set(5, forKey: LinkSavingSettings.intervalKey)
        d.set(true, forKey: LinkSavingSettings.pausedKey)
        d.set(true, forKey: LinkSavingSettings.bluetoothOffKey)
        XCTAssertEqual(LinkSavingSettings.load(d),
                       LinkSavingSettings(intervalHours: 5, paused: true, bluetoothOff: true))
        d.set(3, forKey: LinkSavingSettings.intervalKey)
        XCTAssertEqual(LinkSavingSettings.load(d).intervalHours, 0)
    }
}
