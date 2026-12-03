import Foundation

enum ImportError: LocalizedError {
    case notDoorManagerFile
    var errorDescription: String? {
        "That file isn't a Door Manager export."
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var controllers: [Controller] { didSet { persist() } }
    @Published var confirmBeforeAction: Bool { didSet { persist() } }

    private struct Persisted: Codable {
        var controllers: [Controller]
        var confirmBeforeAction: Bool
    }

    private static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("door-manager-config.json")
    }()

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? JSONDecoder().decode(Persisted.self, from: data) {
            controllers = saved.controllers
            confirmBeforeAction = saved.confirmBeforeAction
        } else {
            controllers = [Self.defaultController()]
            confirmBeforeAction = true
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
        let payload = Persisted(controllers: controllers, confirmBeforeAction: confirmBeforeAction)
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
            controllers: controllers.map { c in
                ExportController(
                    name: c.name, host: c.host, port: c.port, password: c.password,
                    doors: c.doors.map { d in
                        ExportDoor(
                            label: d.label, statusPin: d.statusPin, relayPin: d.relayPin,
                            imageBase64: d.imageName.flatMap { ImageStore.data(named: $0)?.base64EncodedString() })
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
                    return Door(label: d.label, statusPin: d.statusPin, relayPin: d.relayPin, imageName: image)
                })
        }
        if replace {
            controllers = imported
            confirmBeforeAction = file.confirmBeforeAction
        } else {
            controllers.append(contentsOf: imported)
        }
        return imported.count
    }
}
