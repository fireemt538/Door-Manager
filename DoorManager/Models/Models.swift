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
    /// Show the camera stream after tapping Close on this door.
    var streamEnabled: Bool = false
    /// RTSP address of the camera watching this door.
    var streamURL: String = ""

    init(id: UUID = UUID(), label: String, statusPin: Int, relayPin: Int,
         imageName: String? = nil, streamEnabled: Bool = false, streamURL: String = "") {
        self.id = id
        self.label = label
        self.statusPin = statusPin
        self.relayPin = relayPin
        self.imageName = imageName
        self.streamEnabled = streamEnabled
        self.streamURL = streamURL
    }

    enum CodingKeys: String, CodingKey {
        case id, label, statusPin, relayPin, imageName, streamEnabled, streamURL
    }

    // Tolerant decoding so settings saved by older versions still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        label = try c.decode(String.self, forKey: .label)
        statusPin = try c.decode(Int.self, forKey: .statusPin)
        relayPin = try c.decode(Int.self, forKey: .relayPin)
        imageName = try c.decodeIfPresent(String.self, forKey: .imageName)
        streamEnabled = try c.decodeIfPresent(Bool.self, forKey: .streamEnabled) ?? false
        streamURL = try c.decodeIfPresent(String.self, forKey: .streamURL) ?? ""
    }

    /// A usable stream address, or nil when streaming isn't set up for this door.
    /// Usernames and passwords containing characters like @ # / ? : are encoded automatically.
    var validStreamURL: URL? {
        Door.normalizedStreamURL(streamURL)
    }

    static func normalizedStreamURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let schemeRange = trimmed.range(of: "://") else { return nil }

        let scheme = String(trimmed[..<schemeRange.lowerBound])
        var rest = String(trimmed[schemeRange.upperBound...])
        guard !scheme.isEmpty, !rest.isEmpty else { return nil }

        if let at = rest.lastIndex(of: "@") {
            let userInfo = String(rest[..<at])
            let hostAndPath = String(rest[rest.index(after: at)...])
            // Leave characters that are legal in a login exactly as typed (including ! $ & ' ( ) * + , ; =).
            // Only encode the ones that would break the address, like @ / ? # and spaces.
            let userAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~!$&'()*+,;="))
            let passwordAllowed = userAllowed.union(CharacterSet(charactersIn: ":"))

            func encode(_ text: String, allowed: CharacterSet) -> String {
                let plain = text.removingPercentEncoding ?? text
                return plain.addingPercentEncoding(withAllowedCharacters: allowed) ?? plain
            }

            if let colon = userInfo.firstIndex(of: ":") {
                let user = String(userInfo[..<colon])
                let password = String(userInfo[userInfo.index(after: colon)...])
                rest = "\(encode(user, allowed: userAllowed)):\(encode(password, allowed: passwordAllowed))@\(hostAndPath)"
            } else {
                rest = "\(encode(userInfo, allowed: userAllowed))@\(hostAndPath)"
            }
        }

        guard let url = URL(string: "\(scheme)://\(rest)"), url.host != nil else { return nil }
        return url
    }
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
    var streamEnabled: Bool?
    var streamURL: String?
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
    var darkModeEnabled: Bool?
    var showCameraOnClose: Bool?
    var streamSeconds: Int?
    var backgroundHex: String?
    var appTitle: String?
    var controllers: [ExportController]
}

extension Door {
    /// The stream address with the password hidden, safe to show on screen.
    static func maskedDescription(of url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        if parts.password != nil { parts.password = "****" }
        return parts.string ?? url.absoluteString
    }
}
