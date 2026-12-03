import SwiftUI

struct PendingAction: Identifiable {
    let id = UUID()
    let monitor: ControllerMonitor
    let door: Door
    let isOpen: Bool
}

struct ConfirmDialog: View {
    let pending: PendingAction
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private var verb: String { pending.isOpen ? "Close" : "Open" }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(spacing: 12) {
                if pending.door.imageName != nil {
                    DoorPhoto(imageName: pending.door.imageName, height: 80)
                }
                Text("\(verb) \(pending.door.label)?")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text("\(pending.monitor.controller.name) · currently \(pending.isOpen ? "open" : "closed")")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    Button(action: onCancel) {
                        Text("Cancel")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(Color(.tertiarySystemFill))
                            .foregroundColor(.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                    }
                    Button(action: onConfirm) {
                        Text(verb)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(Color.primary)
                            .foregroundColor(Color(.systemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .padding(16)
            .frame(width: 280)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .transition(.opacity)
    }
}
