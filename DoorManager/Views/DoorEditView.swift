import SwiftUI
import PhotosUI
import UIKit

struct DoorEditView: View {
    @Binding var door: Door
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false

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
        }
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
    }

    private func apply(data: Data) {
        if let name = ImageStore.save(imageData: data) {
            door.imageName = name
        }
    }
}
