import SwiftUI
import PhotosUI
import UIKit

struct DoorEditView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var door: Door
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var testStream: ActiveStream?
    @State private var streamMessage: String?
    @State private var showScanner = false
    @State private var testingConnection = false

    private func pinText(_ pin: Int, analog: Bool) -> String {
        analog ? "\(pin) (A\(pin))" : "\(pin) (D\(pin))"
    }

    private var addressPlaceholder: String {
        door.streamKind == .rtsp
            ? "rtsp://192.168.0.50:554/stream1"
            : "192.168.0.50"
    }

    private var emptyAddressMessage: String {
        door.streamKind == .rtsp
            ? "Enter a full stream address first, like rtsp://192.168.0.50:554/stream1."
            : "Enter the camera's address first, like 192.168.0.50."
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    DoorPhoto(imageName: door.imageName, height: 72)
                        .frame(width: 96)

                    VStack(alignment: .leading, spacing: 10) {
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Label("Choose photo", systemImage: "photo.on.rectangle")
                        }
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button {
                                showCamera = true
                            } label: {
                                Label("Take photo", systemImage: "camera")
                            }
                            .buttonStyle(.borderless)
                        }
                        if door.imageName != nil {
                            Button(role: .destructive) {
                                door.imageName = nil
                            } label: {
                                Label("Remove photo", systemImage: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text("Photo")
            }

            Section {
                TextField("Label", text: $door.label)
                Stepper(value: $door.statusPin, in: 0...19) {
                    HStack {
                        Text("Status pin")
                        Spacer()
                        Text(pinText(door.statusPin, analog: true)).foregroundColor(.secondary)
                    }
                }
                Stepper(value: $door.relayPin, in: 0...19) {
                    HStack {
                        Text("Relay pin")
                        Spacer()
                        Text(pinText(door.relayPin, analog: false)).foregroundColor(.secondary)
                    }
                }
            } header: {
                Text("Door")
            } footer: {
                Text("Status pin is the number the Arduino reports in its XML (A3 is 3). Relay pin is the digital pin that triggers the door (D6 is 6).")
            }

            Section {
                Toggle("Enable camera on this door", isOn: $door.streamEnabled)

                Picker("Camera type", selection: $door.streamKind) {
                    Text("Live video (RTSP)").tag(StreamKind.rtsp)
                    Text("Snapshots (HTTP)").tag(StreamKind.snapshot)
                }

                TextField(addressPlaceholder, text: $door.streamURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 14))
                TextField("Username (optional)", text: $door.streamUsername)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password (optional)", text: $door.streamPassword)

                if door.streamKind == .snapshot {
                    Stepper(value: Binding(
                        get: { door.streamChannel + 1 },
                        set: { door.streamChannel = max(0, $0 - 1) }), in: 1...32) {
                        HStack {
                            Text("NVR camera number")
                            Spacer()
                            Text("\(door.streamChannel + 1)").foregroundColor(.secondary)
                        }
                    }
                }

                if door.streamKind == .rtsp {
                    Button {
                        showScanner = true
                    } label: {
                        Label("Find cameras on network", systemImage: "dot.radiowaves.left.and.right")
                    }
                }

                Button {
                    if let source = door.streamSource {
                        testStream = ActiveStream(title: door.label, source: source)
                    } else {
                        streamMessage = emptyAddressMessage
                    }
                } label: {
                    Label("Test stream", systemImage: "play.circle")
                }

                if door.streamKind == .rtsp {
                    Button {
                        guard let source = door.streamSource, case .rtsp(let url, let user, let pass) = source else {
                            streamMessage = emptyAddressMessage
                            return
                        }
                        testingConnection = true
                        Task { @MainActor in
                            let result = await RTSPTester.run(url: url, username: user, password: pass)
                            testingConnection = false
                            streamMessage = result.lines.joined(separator: "\n\n")
                        }
                    } label: {
                        if testingConnection {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Testing connection…")
                            }
                        } else {
                            Label("Test connection (no video)", systemImage: "network")
                        }
                    }
                    .disabled(testingConnection)
                }
            } header: {
                Text("Camera")
            } footer: {
                Text(footerText)
            }
        }
        .scrollContentBackground(.hidden)
        .background(store.backgroundColor.ignoresSafeArea())
        .navigationTitle(door.label.isEmpty ? "Door" : door.label)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self) {
                    apply(data: data)
                }
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                if let name = ImageStore.save(image: image) { door.imageName = name }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $testStream) { stream in
            ZStack {
                store.backgroundColor.ignoresSafeArea()
                VStack {
                    StreamHost(
                        stream: stream,
                        seconds: store.streamSeconds,
                        onClose: { testStream = nil })
                        .padding(14)
                    Spacer()
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showScanner) {
            CameraScanView(onSelect: { url in
                door.streamKind = .rtsp
                door.streamURL = url
                door.streamEnabled = true
                showScanner = false
            })
            .environmentObject(store)
        }
        .alert("Camera", isPresented: Binding(
            get: { streamMessage != nil },
            set: { if !$0 { streamMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(streamMessage ?? "")
        }
    }

    private var footerText: String {
        let when = store.showCameraOnClose
            ? "When this is on, tapping Close on this door shows the camera for \(store.streamSeconds) seconds."
            : "Cameras are switched off in Settings. Turn on \"Show camera after Close\" to use this."
        switch door.streamKind {
        case .rtsp:
            return "\(when) Enter the login in the Username and Password boxes, or in the address. Boxes are the safer choice if the password has special characters."
        case .snapshot:
            return "\(when) Snapshots show a new picture about once a second and don't use the video player. For a Reolink camera, enter just its IP address, like 192.168.0.100, plus the username and password. On an NVR, set the NVR camera number (1 is the first camera). Leave it at 1 for a single camera."
        }
    }

    private func apply(data: Data) {
        if let name = ImageStore.save(imageData: data) {
            door.imageName = name
        }
    }
}
