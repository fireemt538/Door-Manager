import SwiftUI

struct ControllerCard: View {
    @ObservedObject var monitor: ControllerMonitor
    var compact: Bool = false
    let onTap: (Door) -> Void

    /// Always 3 columns, so every door tile is the same size on every controller.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            HStack {
                Text(monitor.controller.name)
                    .font(compact ? .subheadline.weight(.semibold) : .headline)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: monitor.isOnline ? "wifi" : "wifi.slash")
                    Text(monitor.isOnline ? "Online" : "Offline")
                }
                .font(.caption)
                .foregroundColor(monitor.isOnline ? Theme.closedText : .secondary)
            }
            .padding(.horizontal, 2)

            if monitor.controller.doors.isEmpty {
                Text("No doors yet. Add one in Settings.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(monitor.controller.doors) { door in
                        DoorTile(
                            door: door,
                            state: monitor.state(for: door),
                            statusText: monitor.statusText(for: door),
                            isBusy: monitor.operating.contains(door.id),
                            compact: compact,
                            action: { onTap(door) })
                    }
                }
            }
        }
        .padding(compact ? 8 : 10)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct DoorTile: View {
    let door: Door
    let state: DoorState
    let statusText: String
    let isBusy: Bool
    var compact: Bool = false
    let action: () -> Void

    private var textColor: Color {
        switch state {
        case .open: return Theme.openText
        case .closed: return Theme.closedText
        case .unknown: return .secondary
        }
    }

    private var fill: Color {
        switch state {
        case .open: return Theme.openFill
        case .closed: return Theme.closedFill
        case .unknown: return Theme.unknownFill
        }
    }

    private var border: Color {
        switch state {
        case .open: return Theme.openBorder
        case .closed: return Theme.closedBorder
        case .unknown: return Theme.unknownBorder
        }
    }

    private var buttonTitle: String {
        state == .open ? "Close" : "Open"
    }

    var body: some View {
        VStack(spacing: compact ? 2 : 4) {
            if !compact {
                DoorPhoto(imageName: door.imageName, height: 54)
            }

            Text(door.label)
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .foregroundColor(textColor)
                .frame(height: compact ? 28 : 32)

            Text(statusText)
                .font(.system(size: 11))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundColor(textColor)

            Spacer(minLength: 2)

            // Pinned to the bottom of the tile.
            Button(action: action) {
                ZStack {
                    if isBusy {
                        ProgressView().tint(Color(.systemBackground))
                    } else {
                        Text(buttonTitle)
                    }
                }
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: compact ? 28 : 32)
                .background(Color.primary)
                .foregroundColor(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .disabled(isBusy || state == .unknown)
            .opacity(state == .unknown ? 0.45 : 1)
        }
        .padding(compact ? 5 : 6)
        .frame(maxWidth: .infinity)
        .frame(height: compact ? 100 : 168)
        .background(fill)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1))
    }
}

struct DoorPhoto: View {
    let imageName: String?
    var height: CGFloat = 54

    var body: some View {
        Color(.systemBackground)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                if let name = imageName, let image = ImageStore.image(named: name) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9))
    }
}
