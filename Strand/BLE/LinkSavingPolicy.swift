import Foundation

/// The user's phone-battery choices for the WHOOP link (Power saving → Strap connection).
///
/// Three independent settings, strongest first: `bluetoothOff` (no link at all), `paused` (link up, nothing
/// streams, nothing syncs on its own) and `intervalHours` (link up, nothing streams, one automatic sync per
/// interval). All default to off, which leaves every existing path exactly as it was.
///
/// A pure value with no CoreBluetooth, so every decision `BLEManager` takes from it is unit-testable.
struct LinkSavingSettings: Equatable {
    /// Hours between automatic history syncs. 0 = the standard cadence.
    var intervalHours = 0
    var paused = false
    var bluetoothOff = false

    static let intervalKey = "noopLinkSyncIntervalHours"
    static let pausedKey = "noopLinkDataPaused"
    static let bluetoothOffKey = "noopLinkBluetoothOff"

    /// The choices offered in the picker, 0 being the standard cadence.
    static let intervalChoices = [0, 1, 2, 5, 12, 24]

    /// How long an automatic strap/timer sync that did not finish waits before the next try, so a strap that
    /// keeps failing is not re-asked on every event it sends.
    static let retrySeconds: TimeInterval = 900

    static func load(_ defaults: UserDefaults = .standard) -> LinkSavingSettings {
        let hours = defaults.integer(forKey: intervalKey)
        return LinkSavingSettings(intervalHours: intervalChoices.contains(hours) ? hours : 0,
                                  paused: defaults.bool(forKey: pausedKey),
                                  bluetoothOff: defaults.bool(forKey: bluetoothOffKey))
    }

    var isActive: Bool { bluetoothOff || paused || intervalHours > 0 }

    /// Whether the live streams stay off. A running workout is the one thing that lifts this.
    func holdsStreamsOff(workoutActive: Bool) -> Bool { isActive && !workoutActive }

    /// Seconds until the next automatic sync is due, 0 when it is due now. A last sync in the future (the
    /// phone's clock was moved back) reads as due, so it can never lock syncing out.
    func secondsUntilDue(now: TimeInterval, lastSyncAt: TimeInterval?) -> TimeInterval {
        guard intervalHours > 0, let last = lastSyncAt, last <= now else { return 0 }
        return max(0, last + TimeInterval(intervalHours) * 3600 - now)
    }

    /// Whether `trigger` may start a sync. Runs BEFORE `BackfillPolicy`, whose floors still apply, so this can
    /// only ever make syncing quieter.
    ///
    /// - Parameters:
    ///   - lastSyncAt: the last sync that finished on this strap.
    ///   - lastAttemptAt: the last sync that was started, finished or not.
    ///   - continuesManualSync: for `.autoContinue`, whether the chain began with the user's own request.
    func allows(_ trigger: BackfillTrigger, now: TimeInterval, lastSyncAt: TimeInterval?,
                lastAttemptAt: TimeInterval?, continuesManualSync: Bool) -> Bool {
        switch trigger {
        case .manual:
            return true
        case .autoContinue:
            // The rest of a sync that already started. A pause set meanwhile ends an automatic chain.
            return !paused || continuesManualSync
        case .periodic, .strap, .connect, .foreground:
            guard !paused else { return false }
            guard intervalHours > 0 else { return true }
            guard secondsUntilDue(now: now, lastSyncAt: lastSyncAt) == 0 else { return false }
            guard trigger == .periodic || trigger == .strap, let attempt = lastAttemptAt, attempt <= now
            else { return true }
            return now - attempt >= Self.retrySeconds
        }
    }
}
