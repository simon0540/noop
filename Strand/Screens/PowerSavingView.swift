import SwiftUI
import StrandDesign

// MARK: - Power saving (#477)
//
// Lifted out of Settings into its own screen: on iPhone it is a first-class More row (between Test
// Centre and Settings) and on macOS its own sidebar item, so the strap-battery levers are one tap away
// instead of buried in the middle of the Settings scroll. The controls, their prefs and their wiring are
// UNCHANGED — `AppModel.applyPowerSaving()` still reads every value from `PuffinExperiment`, so moving
// the surface cannot alter behaviour.
//
// The master gates the sub-options: the threshold slider, "Pause HRV capture" and "Low refresh" only
// appear (and only apply) while Power saving is on — `applyPowerSaving` ANDs each one with the master.
struct PowerSavingView: View {
    @EnvironmentObject var model: AppModel

    @AppStorage(PuffinExperiment.powerSavingKey) private var powerSavingEnabled = false
    @AppStorage(PuffinExperiment.powerSavingBatteryPctKey) private var powerSavingPct = 20
    /// Stored INVERTED so the default (absent = false) reads as "HRV pause on". The toggle shows `!this`.
    @AppStorage(PuffinExperiment.pauseHrvDisabledKey) private var pauseHrvDisabled = false
    @AppStorage(PuffinExperiment.lowRefreshKey) private var lowRefreshEnabled = false

    @AppStorage(LinkSavingSettings.intervalKey) private var syncIntervalHours = 0
    @AppStorage(LinkSavingSettings.pausedKey) private var dataPaused = false
    @AppStorage(LinkSavingSettings.bluetoothOffKey) private var bluetoothOff = false

    var body: some View {
        ScreenScaffold(title: "Power saving",
                       subtitle: "Ease the load on your strap when its battery is running low.") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                linkCard
                NoopCard {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Power saving").strandOverline()
                        Text("The strap keeps banking data on its own, so nothing is lost — NOOP just talks to it less often to help it last until you can charge it.")
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)

                        rowDivider
                        Toggle(isOn: $powerSavingEnabled) {
                            Text("Power saving mode")
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.textPrimary)
                        }
                        .toggleStyle(.switch)
                        .tint(StrandPalette.accent)
                        .onChangeCompat(of: powerSavingEnabled) { _ in model.applyPowerSaving() }
                        Text("Slows background strap-sync (every 45 min instead of 15) while your strap's battery is low. No data loss — the strap banks everything, so sync just batches into larger, less frequent pulls.")
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)

                        if powerSavingEnabled {
                            rowDivider
                            HStack {
                                Text("Kick in at (strap battery)")
                                    .font(StrandFont.subhead)
                                    .foregroundStyle(StrandPalette.textPrimary)
                                Spacer()
                                Text(verbatim: "\(powerSavingPct)%")
                                    .font(StrandFont.subhead)
                                    .foregroundStyle(StrandPalette.accent)
                            }
                            // 10…35 in 5s. 35 buys one more step of strap life than the old 30 ceiling:
                            // the levers engage ~5% earlier in the discharge, at the cost of a slightly
                            // longer stretch of quieter syncing.
                            Slider(
                                value: Binding(get: { Double(powerSavingPct) }, set: { powerSavingPct = Int($0) }),
                                in: 10...35, step: 5,
                                onEditingChanged: { editing in if !editing { model.applyPowerSaving() } }
                            )
                            .tint(StrandPalette.accent)

                            rowDivider
                            // HRV pause: a sub-option, ON by default when the master is on (stored inverted).
                            Toggle(isOn: Binding(get: { !pauseHrvDisabled }, set: { pauseHrvDisabled = !$0 })) {
                                Text("Pause HRV capture")
                                    .font(StrandFont.subhead)
                                    .foregroundStyle(StrandPalette.textPrimary)
                            }
                            .toggleStyle(.switch)
                            .tint(StrandPalette.accent)
                            .onChangeCompat(of: pauseHrvDisabled) { _ in model.applyPowerSaving() }
                            Text("While your strap's battery is low, stop the always-on background HRV stream — the biggest continuous drain on the strap. A Live screen still shows heart rate, and it re-arms automatically once the strap is charged.")
                                .font(StrandFont.caption)
                                .foregroundStyle(StrandPalette.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)

                            // Low refresh: a sub-option that applies at ANY charge, not just below the threshold.
                            // Hidden once a sync interval is chosen above, which replaces it.
                            if syncIntervalHours == 0 {
                                rowDivider
                                Toggle(isOn: $lowRefreshEnabled) {
                                    Text("Low refresh")
                                        .font(StrandFont.subhead)
                                        .foregroundStyle(StrandPalette.textPrimary)
                                }
                                .toggleStyle(.switch)
                                .tint(StrandPalette.accent)
                                .onChangeCompat(of: lowRefreshEnabled) { _ in model.applyPowerSaving() }
                                Text("Sync in the background every hour instead of every 15 minutes, whatever the strap's charge — fewer reconnections is the biggest saving on a WHOOP 4.0. Nothing is lost: the strap banks everything and hands it over in larger batches. Pull to sync still runs straight away, and live heart rate is untouched.")
                                    .font(StrandFont.caption)
                                    .foregroundStyle(StrandPalette.textTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    /// The phone-battery settings: how often NOOP syncs, whether anything flows, whether there is a link.
    private var linkCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 16) {
                Text("Strap connection").strandOverline()

                HStack {
                    Text("Sync interval")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Spacer()
                    Picker("Sync interval", selection: $syncIntervalHours) {
                        ForEach(LinkSavingSettings.intervalChoices, id: \.self) { hours in
                            Text(intervalLabel(hours)).tag(hours)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(StrandPalette.accent)
                    .onChangeCompat(of: syncIntervalHours) { _ in model.applyLinkSaving() }
                }
                caption("With an interval set, NOOP syncs about that often and live heart rate stays off in between. iOS can delay a sync. Sleep and recovery appear after the next sync, or right away when you tap Sync now.")

                rowDivider
                linkToggle("Pause data transfer", isOn: $dataPaused)
                caption("The strap stays connected, but live heart rate and automatic syncs stop. Sync now still works.")

                rowDivider
                linkToggle("Turn off strap Bluetooth", isOn: $bluetoothOff)
                caption("NOOP disconnects your WHOOP and does not reconnect until you switch this off again. An alarm already set on the strap stays there, but changes to it do not reach the strap.")

                rowDivider
                caption("The strap keeps about 14 days on its own, so do not leave it paused or disconnected for longer. While the strap is connected, starting a workout turns live heart rate on until it ends.")
            }
        }
    }

    private func linkToggle(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textPrimary)
        }
        .toggleStyle(.switch)
        .tint(StrandPalette.accent)
        .onChangeCompat(of: isOn.wrappedValue) { _ in model.applyLinkSaving() }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(StrandFont.caption)
            .foregroundStyle(StrandPalette.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func intervalLabel(_ hours: Int) -> String {
        switch hours {
        case 0: return String(localized: "Standard")
        case 1: return String(localized: "Every hour")
        default: return String(localized: "Every \(hours) hours")
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(StrandPalette.hairline)
            .frame(height: 1)
            .padding(.vertical, 4)
    }
}
