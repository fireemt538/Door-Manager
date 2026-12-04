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
                Toggle("Enable RTSP stream on this door", isOn: $door.streamEnabled)
                TextField("rtsp://user:password@192.168.0.50:554/stream1", text: $door.streamURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 14))
                Button {
                    showScanner = true
                } label: {
                    Label("Find cameras on network", systemImage: "dot.radiowaves.left.and.right")
                }
                Button {
                    if let url = door.validStreamURL {
                        testStream = ActiveStream(title: door.label, url: url)
                    } else {
                        streamMessage = "Enter a full stream address first, like rtsp://192.168.0.50:554/stream1."
                    }
                } label: {
                    Label("Test stream", systemImage: "play.circle")
                }
                Button {
                    guard let url = door.validStreamURL else {
                        streamMessage = "Enter a full stream address first, like rtsp://192.168.0.50:554/stream1."
                        return
                    }
                    testingConnection = true
                    Task { @MainActor in
                        let result = await RTSPTester.run(url: url)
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
            } header: {
                Text("Camera stream")
            } footer: {
                Text(store.showCameraOnClose
                     ? "When this is on, tapping Close on this door opens the live stream for \(store.streamSeconds) seconds. Stream addresses often include the camera's password."
                     : "Camera streams are switched off in Settings. Turn on \"Show camera after Close\" to use this.")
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
                    StreamPanel(
                        title: stream.title,
                        url: stream.url,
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
                door.streamURL = url
                door.streamEnabled = true
                showScanner = false
            })
            .environmentObject(store)
        }
        .alert("Camera stream", isPresented: Binding(
            get: { streamMessage != nil },
            set: { if !$0 { streamMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(streamMessage ?? "")
        }
    }

    private func apply(data: Data) {
        if let name = ImageStore.save(imageData: data) {
            door.imageName = name
        }
    }
}
