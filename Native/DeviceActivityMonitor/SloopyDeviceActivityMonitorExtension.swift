import DeviceActivity
import ManagedSettings

final class SloopyDeviceActivityMonitorExtension: DeviceActivityMonitor {
    private let settingsStore = ManagedSettingsStore()
    private let getReadyActivity = DeviceActivityName("sloopy.get-ready.session")

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)

        guard activity == getReadyActivity else { return }

        // DeviceActivity runs this extension independently of the main app.
        // Clearing the same default store restores access after the one-shot
        // Get Ready interval, even if Sloopy is no longer in the foreground.
        settingsStore.clearAllSettings()
    }
}
