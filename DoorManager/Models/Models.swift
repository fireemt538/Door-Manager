import Foundation

struct Door: Identifiable, Codable, Equatable {
    var id = UUID()
    var label: String
    /// Status pin number as reported in the Arduino XML (A3 -> 3).
    var statusPin: Int
    /// Digital pin that pulses the relay (D6 -> 6).
    var relayPin: Int
    /// File name inside the DoorImages folder.
    var imageName: String?
}

struct Controller: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var host: String
    var port: Int = 8090
    var password: String = ""
    var doors: [Door]
}

enum DoorState {
    case open, closed, unknown
}

// MARK: - Export / import

struct ExportDoor: Codable {
    var label: String
    var statusPin: Int
    var relayPin: Int
    var imageBase64: String?
}

struct ExportController: Codable {
    var name: String
    var host: String
    var port: Int
    var password: String
    var doors: [ExportDoor]
}

struct ExportFile: Codable {
    var format: String = "DoorManager"
    var version: Int = 1
    var confirmBeforeAction: Bool
    var controllers: [ExportController]
}
