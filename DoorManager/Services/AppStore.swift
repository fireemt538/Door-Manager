import SwiftUI

enum ImportError: LocalizedError {
    case notDoorManagerFile
    var errorDescription: String? {
        "That file isn't a Door Manager export."
    }
}

private struct PersistedConfig: Codable {
    var controllers: [Controller]
    var confirmBeforeAction: Bool
    var darkModeEnabled: Bool
    var showCameraOnClose: Bool
    var streamSeconds: Int
    var backgroundHex: String?
    var appTitle: String?

    init(controllers: [Controller], confirmBeforeAction: Bool, darkModeEnabled: Bool,
         showCameraOnClose: Bool, streamSeconds: Int, backgroundHex: String?, appTitle: String?) {
        self.controllers = controllers
        self.confirmBeforeAction = confirmBeforeAction
        self.darkModeEnabled = darkModeEnabled
        self.showCameraOnClose = showCameraOnClose
        self.streamSeconds = streamSeconds
        self.backgroundHex = backgroundHex
        self.appTitle = appTitle
    }

    enum CodingKeys: String, CodingKey {
        case controllers, confirmBeforeAction, darkModeEnabled, showCameraOnClose, streamSeconds, backgroundHex, appTitle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        controllers = try c.decode([Controller].self, forKey: .controllers)
        confirmBeforeAction = try c.decodeIfPresent(Bool.self, forKey: .confirmBeforeAction) ?? true
        darkModeEnabled = try c.decodeIfPresent(Bool.self, forKey: .darkModeEnabled) ?? false
        showCameraOnClose = try c.decodeIfPresent(Bool.self, forKey: .showCameraOnClose) ?? true
        streamSeconds = try c.decodeIfPresent(Int.self, forKey: .streamSeconds) ?? 15
        backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex)
        appTitle = try c.decodeIfPresent(String.self, forKey: .appTitle)
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var controllers: [Controller] { didSet { persist() } }
    @Published var confirmBeforeAction: Bool { didSet { persist() } }
    @Published var darkModeEnabled: Bool { didSet { persist() } }
    @Published var showCameraOnClose: Bool { didSet { persist() } }
    @Published var streamSeconds: Int { didSet { persist() } }
    /// Custom background color as RRGGBB; nil means the default light blue (dark navy in dark mode).
    @Published var backgroundHex: String? { didSet { persist() } }
    /// Title shown at the top of the main page.
    @Published var appTitle: String { didSet { persist() } }

    static let defaultTitle = "Door Manager"

    /// The title to show; falls back to the default if left blank.
    var displayTitle: String {
        let t = appTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? Self.defaultTitle : t
    }

    var backgroundColor: Color {
        backgroundHex.flatMap { Color(hex: $0) } ?? Theme.background
    }

    private static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("door-manager-config.json")
    }()

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? JSONDecoder().decode(PersistedConfig.self, from: data) {
            controllers = saved.controllers
            confirmBeforeAction = saved.confirmBeforeAction
            darkModeEnabled = saved.darkModeEnabled
            showCameraOnClose = saved.showCameraOnClose
            streamSeconds = saved.streamSeconds
            backgroundHex = saved.backgroundHex
            appTitle = saved.appTitle ?? Self.defaultTitle
        } else {
            controllers = [Self.defaultController()]
            confirmBeforeAction = true
            darkModeEnabled = false
            showCameraOnClose = true
            streamSeconds = 15
            backgroundHex = nil
            appTitle = Self.defaultTitle
        }
    }

    static func defaultController() -> Controller {
        Controller(name: "Default Name", host: "192.168.0.102", doors: [
            Door(label: "Overhead Door", statusPin: 3, relayPin: 6),
            Door(label: "Walk-In Door", statusPin: 2, relayPin: 9),
            Door(label: "East Door", statusPin: 1, relayPin: 7)
        ])
    }

    @discardableResult
    func addController() -> Controller {
        let controller = Controller(
            name: "Controller \(controllers.count + 1)",
            host: "",
            doors: [Door(label: "Door 1", statusPin: 3, relayPin: 6)])
        controllers.append(controller)
        return controller
    }

    private func persist() {
        let payload = PersistedConfig(
            controllers: controllers,
            confirmBeforeAction: confirmBeforeAction,
            darkModeEnabled: darkModeEnabled,
            showCameraOnClose: showCameraOnClose,
            streamSeconds: streamSeconds,
            backgroundHex: backgroundHex,
            appTitle: appTitle)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
        let used = Set(controllers.flatMap { $0.doors.compactMap { $0.imageName } })
        ImageStore.cleanup(keeping: used)
    }

    // MARK: Export / import

    func exportData() throws -> Data {
        let file = ExportFile(
            confirmBeforeAction: confirmBeforeAction,
            darkModeEnabled: darkModeEnabled,
            showCameraOnClose: showCameraOnClose,
            streamSeconds: streamSeconds,
            backgroundHex: backgroundHex,
            appTitle: appTitle,
            controllers: controllers.map { c in
                ExportController(
                    name: c.name, host: c.host, port: c.port, password: c.password,
                    doors: c.doors.map { d in
                        ExportDoor(
                            label: d.label, statusPin: d.statusPin, relayPin: d.relayPin,
                            imageBase64: d.imageName.flatMap { ImageStore.data(named: $0)?.base64EncodedString() },
                            streamEnabled: d.streamEnabled,
                            streamURL: d.streamURL,
                            streamKind: d.streamKind.rawValue,
                            streamUsername: d.streamUsername,
                            streamPassword: d.streamPassword,
                            streamChannel: d.streamChannel)
                    })
            })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    /// Returns how many controllers were imported.
    func importData(_ data: Data, replace: Bool) throws -> Int {
        guard let file = try? JSONDecoder().decode(ExportFile.self, from: data),
              file.format == "DoorManager" else {
            throw ImportError.notDoorManagerFile
        }
        let imported: [Controller] = file.controllers.map { c in
            Controller(
                name: c.name, host: c.host, port: c.port, password: c.password,
                doors: c.doors.map { d in
                    let image = d.imageBase64
                        .flatMap { Data(base64Encoded: $0) }
                        .flatMap { ImageStore.save(imageData: $0) }
                    return Door(
                        label: d.label, statusPin: d.statusPin, relayPin: d.relayPin,
                        imageName: image,
                        streamEnabled: d.streamEnabled ?? false,
                        streamURL: d.streamURL ?? "",
                        streamKind: d.streamKind.flatMap { StreamKind(rawValue: $0) } ?? .rtsp,
                        streamUsername: d.streamUsername ?? "",
                        streamPassword: d.streamPassword ?? "",
                        streamChannel: d.streamChannel ?? 0)
                })
        }
        if replace {
            controllers = imported
            confirmBeforeAction = file.confirmBeforeAction
            if let v = file.darkModeEnabled { darkModeEnabled = v }
            if let v = file.showCameraOnClose { showCameraOnClose = v }
            if let v = file.streamSeconds { streamSeconds = v }
            if let v = file.backgroundHex { backgroundHex = v }
            if let v = file.appTitle { appTitle = v }
        } else {
            controllers.append(contentsOf: imported)
        }
        return imported.count
    }
}
