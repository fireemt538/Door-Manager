import SwiftUI

struct ControllerEditView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var controller: Controller
    let onDelete: () -> Void
    @State private var confirmDelete = false

    private func doorSummary(_ door: Door) -> String {
        var text = "status \(door.statusPin) · relay \(door.relayPin)"
        if door.streamEnabled { text += " · camera" }
        return text
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $controller.name)
                TextField("IP address", text: $controller.host)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack {
                    Text("Port")
                    NumberField(title: "8090", value: $controller.port)
                        .multilineTextAlignment(.trailing)
                }
                SecureField("App password", text: $controller.password)
            } header: {
                Text("Controller")
            } footer: {
                Text("The app password must match PASSWORD in the Arduino sketch.")
            }

            Section {
                ForEach($controller.doors) { $door in
                    NavigationLink {
                        DoorEditView(door: $door)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(door.label.isEmpty ? "Unnamed door" : door.label)
                            Text(doorSummary(door))
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .onDelete { controller.doors.remove(atOffsets: $0) }
                .onMove { controller.doors.move(fromOffsets: $0, toOffset: $1) }

                Button {
                    controller.doors.append(
                        Door(label: "Door \(controller.doors.count + 1)", statusPin: 3, relayPin: 6))
                } label: {
                    Label("Add door", systemImage: "plus")
                }
            } header: {
                Text("Doors")
            }

            Section {
                Button("Delete controller", role: .destructive) { confirmDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(store.backgroundColor.ignoresSafeArea())
        .navigationTitle(controller.name.isEmpty ? "Controller" : controller.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .confirmationDialog("Delete this controller?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete controller", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        }
    }
}
