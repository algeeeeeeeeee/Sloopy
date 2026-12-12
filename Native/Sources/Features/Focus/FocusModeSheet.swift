import SwiftUI
import FamilyControls

enum SloopyFocusMode: String, Identifiable {
    case getReady = "get-ready"
    case work = "work"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .getReady: "Get Ready"
        case .work: "Work Mode"
        }
    }

    var subtitle: String {
        switch self {
        case .getReady: "Keep only the apps you need for the next 20 minutes."
        case .work: "Keep distractions paused until your task is done."
        }
    }

    var symbol: String {
        switch self {
        case .getReady: "sunrise.fill"
        case .work: "briefcase.fill"
        }
    }
}

struct FocusModeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let mode: SloopyFocusMode

    @AppStorage("sloopy-focus-active-mode")
    private var activeMode = ""

    @AppStorage("sloopy-native-routine-start")
    private var routineStartedAt = 0.0

    @AppStorage("sloopy-native-routine-last-minutes")
    private var lastRoutineMinutes = 0

    @AppStorage("sloopy-work-mode-goal")
    private var workGoal = ""

    @AppStorage("sloopy-work-mode-goal-complete")
    private var workGoalComplete = false

    @AppStorage("sloopy-work-mode-started-at")
    private var workStartedAt = 0.0

    @State private var selection = FamilyActivitySelection()
    @State private var isPickerPresented = false
    @State private var isWorking = false
    @State private var errorMessage: String?

    private let focusService = SloopyFocusService.shared

    private var isModeActive: Bool {
        activeMode == mode.rawValue
    }

    private var anotherModeIsActive: Bool {
        !activeMode.isEmpty && activeMode != mode.rawValue
    }

    private var selectionCount: Int {
        selection.applicationTokens.count
            + selection.webDomainTokens.count
            + selection.categoryTokens.count
    }

    private var allowedAppCount: Int {
        selection.applicationTokens.count
    }

    private var getReadySelectionIsValid: Bool {
        allowedAppCount <= SloopyFocusService.maximumAllowedApps
    }

    private var getReadySessionExpired: Bool {
        guard routineStartedAt > 0 else { return true }
        return Date().timeIntervalSince1970 - routineStartedAt
            >= SloopyFocusService.getReadyDuration
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    introCard

                    if mode == .work {
                        workGoalCard
                    }

                    selectionCard

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                    }

                    if isModeActive {
                        activeControls
                    } else if anotherModeIsActive {
                        Label("Another focus session is already active. Finish it before starting this one.",
                              systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        startButton
                    }

                    Text(mode == .getReady
                         ? "During Get Ready, Sloopy and the apps you allow remain available. Other apps are shielded for 20 minutes."
                         : "Sloopy pauses only the apps and websites you select. Your phone remains usable for everything else.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .sheet(isPresented: $isPickerPresented) {
                NavigationStack {
                    FamilyActivityPicker(selection: $selection)
                        .navigationTitle(mode == .getReady ? "Keep available" : "Choose distractions")
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { isPickerPresented = false }
                            }
                        }
                }
            }
            .onAppear {
                selection = focusService.loadSelection(for: mode)
                guard isModeActive else { return }

                if mode == .getReady && getReadySessionExpired {
                    finishExpiredGetReadySession()
                } else {
                    do {
                        if mode == .getReady {
                            try focusService.applyGetReadyAllowlist(selection)
                        } else {
                            try focusService.applySelection(selection)
                        }
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
            .onChange(of: selection) { _, newSelection in
                var normalizedSelection = newSelection

                if mode == .getReady {
                    let selectedUnsupportedItems =
                        !normalizedSelection.webDomainTokens.isEmpty
                        || !normalizedSelection.categoryTokens.isEmpty

                    normalizedSelection.webDomainTokens = []
                    normalizedSelection.categoryTokens = []

                    if selectedUnsupportedItems {
                        errorMessage = "Get Ready uses individual apps for its allowlist. Website and category selections were removed."
                        selection = normalizedSelection
                        return
                    }
                }

                focusService.saveSelection(normalizedSelection, for: mode)

                guard isModeActive else { return }

                do {
                    if mode == .getReady {
                        try focusService.applyGetReadyAllowlist(normalizedSelection)
                    } else {
                        try focusService.applySelection(normalizedSelection)
                    }
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private var introCard: some View {
        HStack(spacing: 13) {
            Image(systemName: mode.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 48, height: 48)
                .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))

            VStack(alignment: .leading, spacing: 4) {
                Text(mode.title)
                    .font(.headline)
                Text(mode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            if isModeActive {
                Circle()
                    .fill(.green)
                    .frame(width: 9, height: 9)
            }
        }
        .padding(15)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
    }

    private var workGoalCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("YOUR MAIN TASK")
                .font(.system(size: 9, weight: .bold))
                .tracking(1)
                .foregroundStyle(.secondary)

            TextField("What must be finished today?", text: $workGoal, axis: .vertical)
                .lineLimit(2...4)
                .padding(12)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                .disabled(isModeActive)

            if isModeActive {
                Toggle("I have completed this task", isOn: $workGoalComplete)
                    .font(.subheadline.weight(.medium))
                    .tint(.accentColor)
            } else {
                Text("You’ll mark this task complete before ending Work Mode.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(15)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
    }

    private var selectionCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(mode == .getReady ? "APPS TO KEEP AVAILABLE" : "DISTRACTION LIST")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(.secondary)

                    if mode == .getReady {
                        Text(allowedAppCount == 0
                             ? "Only Sloopy stays available"
                             : "\(allowedAppCount) apps will stay available")
                            .font(.subheadline.weight(.semibold))
                    } else {
                        Text(selectionCount == 0
                             ? "No apps or websites selected"
                             : "\(selectionCount) selections saved")
                            .font(.subheadline.weight(.semibold))
                    }
                }

                Spacer()

                Image(systemName: mode == .getReady ? "checkmark.shield.fill" : "hand.raised.slash.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
            }

            Button {
                requestAccessAndChoose()
            } label: {
                Label(
                    mode == .getReady ? "Choose allowed apps" : "Choose apps & websites",
                    systemImage: "square.grid.2x2"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(isWorking || isModeActive)

            Text(mode == .getReady
                 ? "Select individual apps that must remain usable. Every other app is paused. Sloopy is always exempt. You can keep up to 50 apps available."
                 : "Use the Apple picker to select the social apps, categories, or sites you want Sloopy to pause.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if mode == .getReady && !getReadySelectionIsValid {
                Text("Too many apps selected. Remove some apps to continue.")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }
        }
        .padding(15)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
    }

    private var startButton: some View {
        Button {
            Task { await startSession() }
        } label: {
            HStack {
                if isWorking {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "play.fill")
                }
                Text(mode == .work ? "Start Work Mode" : "Start Get Ready")
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(
            isWorking
            || (mode == .work && selectionCount == 0)
            || (mode == .getReady && !getReadySelectionIsValid)
            || (mode == .work && workGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        )
        .opacity(
            ((mode == .work && selectionCount == 0)
             || (mode == .getReady && !getReadySelectionIsValid)
             || (mode == .work && workGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                ? 0.55 : 1
        )
    }

    @ViewBuilder
    private var activeControls: some View {
        if mode == .work {
            VStack(alignment: .leading, spacing: 10) {
                Label("Work Mode is active. Selected distractions are paused.", systemImage: "checkmark.shield.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)

                Button {
                    finishSession()
                } label: {
                    Label("Finish task & end Work Mode", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(13)
                        .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)
                .disabled(!workGoalComplete)
                .opacity(workGoalComplete ? 1 : 0.5)

                if !workGoalComplete {
                    Text("Tick “I have completed this task” above to restore the selected apps.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Label("Get Ready is active. Other apps are paused.", systemImage: "checkmark.shield.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)

                if routineStartedAt > 0 {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let elapsed = max(0, Int(context.date.timeIntervalSince1970 - routineStartedAt))
                        let remaining = max(
                            0,
                            Int(SloopyFocusService.getReadyDuration) - elapsed
                        )
                        Text(remaining > 0
                             ? "Remaining · \(remaining / 60) min \(remaining % 60) sec"
                             : "20-minute session complete")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    finishSession()
                } label: {
                    Label("Finish Get Ready", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(13)
                        .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func requestAccessAndChoose() {
        Task {
            isWorking = true
            errorMessage = nil
            defer { isWorking = false }

            do {
                try await focusService.requestAuthorization()
                isPickerPresented = true
            } catch {
                errorMessage = "Sloopy needs Family Controls permission. Check that the app and Device Activity extension have the Family Controls capability enabled."
                let nsError = error as NSError
                errorMessage = (errorMessage ?? "Authorization error") + "\n\nDetail: \(nsError.domain) · code \(nsError.code) · \(error.localizedDescription)"
            }
        }
    }

    @MainActor
    private func startSession() async {
        guard mode == .getReady || selectionCount > 0 else { return }
        guard !anotherModeIsActive else { return }

        isWorking = true
        errorMessage = nil
        defer { isWorking = false }

        do {
            try await focusService.requestAuthorization()

            if mode == .getReady {
                let startDate = Date()
                try focusService.startGetReadySession(
                    allowing: selection,
                    startedAt: startDate
                )
                routineStartedAt = startDate.timeIntervalSince1970
                lastRoutineMinutes = 0
            } else {
                try focusService.applySelection(selection)
                workStartedAt = Date().timeIntervalSince1970
                workGoalComplete = false
            }

            activeMode = mode.rawValue
            dismiss()
        } catch {
            errorMessage = "Sloopy couldn’t activate this focus session. Check Family Controls permission for both the app and its Device Activity extension."
            let nsError = error as NSError
            errorMessage = (errorMessage ?? "Focus session error") + "\n\nDetail: \(nsError.domain) · code \(nsError.code) · \(error.localizedDescription)"
        }
    }

    private func finishExpiredGetReadySession() {
        let elapsed = max(0, Date().timeIntervalSince1970 - routineStartedAt)
        lastRoutineMinutes = min(
            20,
            max(1, Int(ceil(elapsed / 60)))
        )
        routineStartedAt = 0
        activeMode = ""
        focusService.clearShields()
    }

    private func finishSession() {
        focusService.clearShields()

        if mode == .getReady, routineStartedAt > 0 {
            let elapsed = max(0, Date().timeIntervalSince1970 - routineStartedAt)
            lastRoutineMinutes = max(1, Int(ceil(elapsed / 60)))
            routineStartedAt = 0
        } else if mode == .work {
            workStartedAt = 0
            workGoalComplete = false
        }

        activeMode = ""
        dismiss()
    }
}
