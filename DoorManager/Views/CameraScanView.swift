import SwiftUI
import UIKit

private struct PathChoice: Hashable {
    let name: String
    let path: String
}

private let commonPaths: [PathChoice] = [
    PathChoice(name: "/stream1 (Tapo and many others)", path: "/stream1"),
    PathChoice(name: "/live", path: "/live"),
    PathChoice(name: "Hikvision main stream", path: "/Streaming/Channels/101"),
    PathChoice(name: "Dahua and Amcrest", path: "/cam/realmonitor?channel=1&subtype=0"),
    PathChoice(name: "Reolink main stream", path: "/h264Preview_01_main"),
    PathChoice(name: "Foscam", path: "/videoMain"),
    PathChoice(name: "Axis", path: "/axis-media/media.amp"),
    PathChoice(name: "Address only (no path)", path: "/")
]

/// Scans the local network for RTSP servers. If `onSelect` is set, picking one fills in a stream address;
/// otherwise the address is copied to the clipboard.
struct CameraScanView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var scanner = CameraScanner()

    var onSelect: ((String) -> Void)?
    @State private var copied: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if scanner.scanning {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                ProgressView()
                                Text("Scanning \(scanner.subnetText ?? "your network")…")
                                    .font(.subheadline)
                            }
                            ProgressView(value: scanner.progress)
                        }
                        .padding(.vertical, 4)
                    } else {
                        Button {
                            scanner.start()
                        } label: {
                            Label(scanner.finished ? "Scan again" : "Start scan", systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                } footer: {
                    Text("Looks for devices on your Wi-Fi that answer on RTSP ports 554 and 8554. Your phone must be on the same network as the cameras.")
                }

                if !scanner.found.isEmpty {
                    Section {
                        ForEach(scanner.found) { camera in
                            Menu {
                                ForEach(commonPaths, id: \.self) { choice in
                                    Button(choice.name) { select(camera, choice) }
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(camera.host):\(camera.port)")
                                            .foregroundColor(.primary)
                                        if let server = camera.server {
                                            Text(server)
                                                .font(.footnote)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    } header: {
                        Text("Found \(scanner.found.count)")
                    } footer: {
                        Text(onSelect != nil
                             ? "Tap a camera, then pick its brand's stream path. Many cameras also need a username and password in the address, like rtsp://user:password@host:554/path."
                             : "Tap a camera and pick a stream path to copy the address. Many cameras also need a username and password in the address.")
                    }
                } else if scanner.finished {
                    Section {
                        Text(scanner.noWifi
                             ? "Connect to Wi-Fi to scan for cameras."
                             : "No RTSP cameras found. Make sure Door Manager is allowed under Settings > Privacy & Security > Local Network, and that the camera has RTSP turned on.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.backgroundColor.ignoresSafeArea())
            .navigationTitle("Find cameras")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Copied", isPresented: Binding(
                get: { copied != nil },
                set: { if !$0 { copied = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(copied ?? "")
            }
        }
        .onAppear { scanner.start() }
        .onDisappear { scanner.stop() }
    }

    private func select(_ camera: FoundCamera, _ choice: PathChoice) {
        let url = "rtsp://\(camera.host):\(camera.port)\(choice.path)"
        if let onSelect {
            onSelect(url)
        } else {
            UIPasteboard.general.string = url
            copied = url
        }
    }
}
