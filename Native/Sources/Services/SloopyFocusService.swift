import Foundation
import FamilyControls
import ManagedSettings
import DeviceActivity

enum SloopyFocusError: LocalizedError {
    case authorizationRequired
    case noSelection
    case tooManyAllowedApps

    var errorDescription: String? {
        switch self {
        case .authorizationRequired:
            "Family Controls permission is not active."
        case .noSelection:
            "Choose at least one app, category, or website to pause."
        case .tooManyAllowedApps:
            "Get Ready can keep up to 50 apps available. Remove a few apps and try again."
        }
    }
}

@MainActor
final class SloopyFocusService {
    static let shared = SloopyFocusService()
    static let getReadyDuration: TimeInterval = 20 * 60
    static let maximumAllowedApps = 50

    private let store = ManagedSettingsStore()
    private let activityCenter = DeviceActivityCenter()
    private let getReadyActivity = DeviceActivityName("sloopy.get-ready.session")
    private let legacyWorkSelectionKey = "sloopy-focus-family-activity-selection"
    private let getReadyAllowedAppsKey = "sloopy-get-ready-allowed-apps"

    private init() {}

    var isAuthorized: Bool {
        AuthorizationCenter.shared.authorizationStatus == .approved
    }

    func requestAuthorization() async throws {
        try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        guard isAuthorized else {
            throw SloopyFocusError.authorizationRequired
        }
    }

    func loadSelection(for mode: SloopyFocusMode) -> FamilyActivitySelection {
        let key = mode == .getReady ? getReadyAllowedAppsKey : legacyWorkSelectionKey
        guard let data = UserDefaults.standard.data(forKey: key),
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return FamilyActivitySelection()
        }
        return selection
    }

    func saveSelection(_ selection: FamilyActivitySelection, for mode: SloopyFocusMode) {
        let key = mode == .getReady ? getReadyAllowedAppsKey : legacyWorkSelectionKey
        guard let data = try? JSONEncoder().encode(selection) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Work Mode keeps the original behavior: shield the selected apps and sites.
    func applySelection(_ selection: FamilyActivitySelection) throws {
        guard isAuthorized else {
            throw SloopyFocusError.authorizationRequired
        }

        let hasSelection = !selection.applicationTokens.isEmpty
            || !selection.webDomainTokens.isEmpty
            || !selection.categoryTokens.isEmpty

        guard hasSelection else {
            throw SloopyFocusError.noSelection
        }

        store.clearAllSettings()
        store.shield.applications = selection.applicationTokens.isEmpty
            ? nil : selection.applicationTokens
        store.shield.webDomains = selection.webDomainTokens.isEmpty
            ? nil : selection.webDomainTokens
        store.shield.applicationCategories = selection.categoryTokens.isEmpty
            ? nil : .specific(selection.categoryTokens)
        store.shield.webDomainCategories = selection.categoryTokens.isEmpty
            ? nil : .specific(selection.categoryTokens)
    }

    /// Get Ready keeps only the selected apps available. Sloopy itself is exempt
    /// from the all-apps policy by the system.
    func applyGetReadyAllowlist(_ selection: FamilyActivitySelection) throws {
        guard isAuthorized else {
            throw SloopyFocusError.authorizationRequired
        }
        guard selection.applicationTokens.count <= Self.maximumAllowedApps else {
            throw SloopyFocusError.tooManyAllowedApps
        }

        store.clearAllSettings()
        store.shield.applications = nil
        store.shield.webDomains = nil
        store.shield.applicationCategories = .all(except: selection.applicationTokens)
        store.shield.webDomainCategories = .none
    }

    /// Starts the one-shot 20-minute schedule before enabling the shields. If
    /// monitoring cannot be scheduled, Get Ready fails safely without locking apps.
    func startGetReadySession(
        allowing selection: FamilyActivitySelection,
        startedAt: Date = Date()
    ) throws {
        guard isAuthorized else {
            throw SloopyFocusError.authorizationRequired
        }
        guard selection.applicationTokens.count <= Self.maximumAllowedApps else {
            throw SloopyFocusError.tooManyAllowedApps
        }

        let calendar = Calendar.current
        let endDate = startedAt.addingTimeInterval(Self.getReadyDuration)
        let components: Set<Calendar.Component> = [
            .era, .year, .month, .day, .hour, .minute, .second
        ]

        var startComponents = calendar.dateComponents(components, from: startedAt)
        startComponents.calendar = calendar
        startComponents.timeZone = calendar.timeZone

        var endComponents = calendar.dateComponents(components, from: endDate)
        endComponents.calendar = calendar
        endComponents.timeZone = calendar.timeZone

        let schedule = DeviceActivitySchedule(
            intervalStart: startComponents,
            intervalEnd: endComponents,
            repeats: false
        )

        activityCenter.stopMonitoring([getReadyActivity])
        try activityCenter.startMonitoring(
            getReadyActivity,
            during: schedule,
            events: [:]
        )

        do {
            try applyGetReadyAllowlist(selection)
        } catch {
            activityCenter.stopMonitoring([getReadyActivity])
            store.clearAllSettings()
            throw error
        }
    }

    func clearShields() {
        activityCenter.stopMonitoring([getReadyActivity])
        store.clearAllSettings()
    }
}
