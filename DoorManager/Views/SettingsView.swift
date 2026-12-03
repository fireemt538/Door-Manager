import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Binding var path: [UUID]

    @State private var exportDocument: ConfigDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: Data?
    @State private var showImportChoice = false
    @State private var alertMessage: String?
    @State private var showScanner = false

    private static let swatches: [(name: String, hex: String)] = [
        ("Light blue", "D6E8FA"),
        ("Mint", "D8F0E0"),
        ("Lavender", "E6DDF7"),
        ("Sand", "F5E9D3"),
        ("Gray", "E5E5EA"),
        ("Navy", "0D1726")
    ]

    private var backgroundBinding: Binding<Color> {
        Binding(
            get: { store.backgroundColor },
            set: { store.backgroundHex = $0.hexString() })
    }

    private var versionText: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "Version \(v)"
    }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    HStack {
                        Text("Page title")
                        TextField(AppStore.defaultTitle, text: $store.appTitle)
                            .multilineTextAlignment(.trailing)
                            .submitLabel(.done)
                    }
                    Toggle(isOn: $store.darkModeEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Dark mode")
                            Text("Off uses the light theme.")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Background color")
                            Spacer()
                            ColorPicker("Background color", selection: backgroundBinding, supportsOpacity: false)
                                .labelsHidden()
                        }
                        HStack(spacing: 12) {
                            ForEach(Self.swatches, id: \.hex) { swatch in
                                Button {
                                    store.backgroundHex = swatch.hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: swatch.hex) ?? .gray)
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().stroke(
                                            store.backgroundHex == swatch.hex ? Color.accentColor : Color.primary.opacity(0.2),
                                            lineWidth: store.backgroundHex == swatch.hex ? 3 : 1))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(swatch.name)
                            }
                        }
                        if store.backgroundHex != nil {
                            Button("Reset to default") { store.backgroundHex = nil }
                                .buttonStyle(.borderless)
                                .font(.footnote)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Appearance")
                }

                Section {
                    Toggle(isOn: $store.confirmBeforeAction) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Confirm before opening or closing")
                            Text("Show a pop-up when you tap a door button.")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                } header: {
                    Text("General")
                }

                Section {
                    Toggle(isOn: $store.showCameraOnClose) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show camera after Close")
                            Text("Opens the door's stream, then closes it automatically.")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                    Stepper(value: $store.streamSeconds, in: 5...120, step: 5) {
                        HStack {
                            Text("Stream length")
                            Spacer()
                            Text("\(store.streamSeconds) seconds")
                                .foregroundColor(.secondary)
                        }
                    }
                    Button {
                        showScanner = true
                    } label: {
                        Label("Scan network for RTSP streams", systemImage: "dot.radiowaves.left.and.right")
                    }
                } header: {
                    Text("Camera streams")
                } footer: {
                    Text("Turn on the stream for each door in its own settings, and enter that door's RTSP address.")
                }

                Section {
                    ForEach(store.controllers) { controller in
                        NavigationLink(value: controller.id) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(controller.name.isEmpty ? "Unnamed controller" : controller.name)
                                Text("\(controller.host.isEmpty ? "No address" : controller.host):\(controller.port) · \(controller.doors.count) door\(controller.doors.count == 1 ? "" : "s")")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    Button {
                        let controller = store.addController()
                        path.append(controller.id)
                    } label: {
                        Label("Add controller", systemImage: "plus")
                    }
                } header: {
                    Text("Controllers")
                }

                Section {
                    Button {
                        do {
                            exportDocument = ConfigDocument(data: try store.exportData())
                            showExporter = true
                        } catch {
                            alertMessage = "Couldn't create the export file."
                        }
                    } label: {
                        Label("Export settings", systemImage: "square.and.arrow.up")
                    }
                    .fileExporter(
                        isPresented: $showExporter,
                        document: exportDocument,
                        contentType: .json,
                        defaultFilename: "DoorManager-Settings"
                    ) { result in
                        if case .failure = result { alertMessage = "Couldn't save the export file." }
                    }

                    Button {
                        showImporter = true
                    } label: {
                        Label("Import settings", systemImage: "square.and.arrow.down")
                    }
                    .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                        handleImporter(result)
                    }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Exports controllers, doors, photos, stream addresses, and app passwords to a JSON file. Keep that file private.")
                }

                Section {
                    HStack(spacing: 12) {
                        Image("AppLogo")
                            .resizable()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Door Manager").fontWeight(.semibold)
                            Text(versionText).font(.footnote).foregroundColor(.secondary)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.backgroundColor.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                ControllerEditView(controller: binding(for: id), onDelete: { delete(id) })
            }
            .sheet(isPresented: $showScanner) {
                CameraScanView()
                    .environmentObject(store)
                    .preferredColorScheme(store.darkModeEnabled ? .dark : .light)
            }
            .confirmationDialog("Import settings", isPresented: $showImportChoice, titleVisibility: .visible) {
                Button("Replace everything", role: .destructive) { runImport(replace: true) }
                Button("Add to existing") { runImport(replace: false) }
                Button("Cancel", role: .cancel) { pendingImport = nil }
            } message: {
                Text("Replace your current controllers, or add the imported ones to them?")
            }
            .alert("Door Manager", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    // MARK: Helpers

    private func binding(for id: UUID) -> Binding<Controller> {
        Binding(
            get: { store.controllers.first(where: { $0.id == id }) ?? Controller(name: "", host: "", doors: []) },
            set: { newValue in
                if let index = store.controllers.firstIndex(where: { $0.id == id }) {
                    store.controllers[index] = newValue
                }
            })
    }

    private func delete(_ id: UUID) {
        path.removeAll()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            store.controllers.removeAll { $0.id == id }
        }
    }

    private func handleImporter(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                pendingImport = data
                showImportChoice = true
            } else {
                alertMessage = "Couldn't read that file."
            }
        case .failure:
            alertMessage = "Couldn't open that file."
        }
    }

    private func runImport(replace: Bool) {
        guard let data = pendingImport else { return }
        pendingImport = nil
        do {
            let count = try store.importData(data, replace: replace)
            alertMessage = "Imported \(count) controller\(count == 1 ? "" : "s")."
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
