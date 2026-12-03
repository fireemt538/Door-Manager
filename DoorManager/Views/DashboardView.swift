import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var hub = MonitorHub()
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var settingsPath: [UUID] = []
    @State private var pending: PendingAction?
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                if store.controllers.isEmpty { emptyState }
                ForEach(store.controllers) { controller in
                    if let monitor = hub.monitors[controller.id] {
                        ControllerCard(monitor: monitor) { door in
                            handleTap(monitor, door)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .refreshable { await hub.refreshAll() }
        .overlay {
            if let pending {
                ConfirmDialog(
                    pending: pending,
                    onCancel: { self.pending = nil },
                    onConfirm: {
                        let action = pending
                        self.pending = nil
                        perform(action)
                    })
            }
        }
        .overlay(alignment: .bottom) { toastView }
        .animation(.easeInOut(duration: 0.15), value: pending?.id)
        .sheet(isPresented: $showSettings, onDismiss: { settingsPath = [] }) {
            SettingsView(path: $settingsPath)
                .environmentObject(store)
        }
        .onAppear {
            hub.sync(store.controllers)
            hub.setActive(true)
        }
        .onChange(of: store.controllers) { hub.sync($0) }
        .onChange(of: scenePhase) { hub.setActive($0 == .active) }
    }

    // MARK: Pieces

    private var header: some View {
        HStack {
            Text("Door Manager")
                .font(.system(size: 30, weight: .bold))
                .foregroundColor(.accentColor)
            Spacer()
            circleButton("plus") {
                let controller = store.addController()
                settingsPath = [controller.id]
                showSettings = true
            }
            circleButton("gearshape") {
                settingsPath = []
                showSettings = true
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 4)
    }

    private func circleButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.primary)
                .frame(width: 36, height: 36)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("Add your first controller")
                .font(.headline)
            Text("Enter the address of your Arduino door controller to see and operate its doors.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button("Add controller") {
                let controller = store.addController()
                settingsPath = [controller.id]
                showSettings = true
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            Text(toast)
                .font(.footnote)
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.black.opacity(0.85))
                .clipShape(Capsule())
                .padding(.bottom, 24)
                .transition(.opacity)
        }
    }

    // MARK: Actions

    private func handleTap(_ monitor: ControllerMonitor, _ door: Door) {
        let isOpen = monitor.doorOpen[door.id] == true
        let action = PendingAction(monitor: monitor, door: door, isOpen: isOpen)
        if store.confirmBeforeAction {
            pending = action
        } else {
            perform(action)
        }
    }

    private func perform(_ action: PendingAction) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task { @MainActor in
            if let message = await action.monitor.operate(action.door) {
                showToast(message)
            }
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toast == text { withAnimation { toast = nil } }
        }
    }
}
