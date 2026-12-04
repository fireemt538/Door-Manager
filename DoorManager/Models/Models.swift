import Foundation

enum StreamKind: String, Codable, CaseIterable, Identifiable {
    case rtsp
    case snapshot
    var id: String { rawValue }
}

/// Where a door's camera picture comes from, ready to use.
enum StreamSource {
    case rtsp(url: URL, username: String?, password: String?)
    case snapshot(SnapshotSource)
}

/// A camera that serves still pictures over HTTP. Reolink cameras get the Reolink snapshot address built for them.
struct SnapshotSource {
    let base: URL
    let username: String?
    let password: String?
    let isReolink: Bool
    /// Camera number on an NVR, starting at 0.
    let channel: Int

    /// A fresh address for each picture (the random part stops caching).
    func makeURL() -> URL {
        guard isReolink, var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return base }
        let unreserved = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        func encode(_ text: String) -> String {
            text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
        }
        var items = [
            URLQueryItem(name: "cmd", value: "Snap"),
            URLQueryItem(name: "channel", value: String(channel)),
            URLQueryItem(name: "rs", value: String(UUID().uuidString.prefix(8)))
        ]
        if let username, !username.isEmpty { items.append(URLQueryItem(name: "user", value: encode(username))) }
        if let password, !password.isEmpty { items.append(URLQueryItem(name: "password", value: encode(password))) }
        parts.path = "/cgi-bin/api.cgi"
        parts.percentEncodedQueryItems = items
        return parts.url ?? base
    }
}

struct Door: Identifiable, Codable, Equatable {
    var id = UUID()
    var label: String
    /// Status pin number as reported in the Arduino XML (A3 -> 3).
    var statusPin: Int
    /// Digital pin that pulses the relay (D6 -> 6).
    var relayPin: Int
    /// File name inside the DoorImages folder.
    var imageName: String?
    /// Show the camera after tapping Close on this door.
    var streamEnabled: Bool = false
    /// Camera address: an rtsp:// address, or for snapshots the camera's IP address or full picture address.
    var streamURL: String = ""
    var streamKind: StreamKind = .rtsp
    /// Optional separate login, so it doesn't have to be part of the address.
    var streamUsername: String = ""
    var streamPassword: String = ""
    /// NVR camera number for snapshots, starting at 0.
    var streamChannel: Int = 0

    init(id: UUID = UUID(), label: String, statusPin: Int, relayPin: Int,
         imageName: String? = nil, streamEnabled: Bool = false, streamURL: String = "",
         streamKind: StreamKind = .rtsp, streamUsername: String = "", streamPassword: String = "",
         streamChannel: Int = 0) {
        self.id = id
        self.label = label
        self.statusPin = statusPin
        self.relayPin = relayPin
        self.imageName = imageName
        self.streamEnabled = streamEnabled
        self.streamURL = streamURL
        self.streamKind = streamKind
        self.streamUsername = streamUsername
        self.streamPassword = streamPassword
        self.streamChannel = streamChannel
    }

    enum CodingKeys: String, CodingKey {
        case id, label, statusPin, relayPin, imageName, streamEnabled, streamURL
        case streamKind, streamUsername, streamPassword, streamChannel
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
        streamKind = try c.decodeIfPresent(StreamKind.self, forKey: .streamKind) ?? .rtsp
        streamUsername = try c.decodeIfPresent(String.self, forKey: .streamUsername) ?? ""
        streamPassword = try c.decodeIfPresent(String.self, forKey: .streamPassword) ?? ""
        streamChannel = try c.decodeIfPresent(Int.self, forKey: .streamChannel) ?? 0
    }

    /// A usable RTSP address, or nil. Usernames and passwords in it are encoded only where needed.
    var validStreamURL: URL? {
        Door.normalizedStreamURL(streamURL)
    }

    /// The camera source to use for this door, or nil when it isn't set up.
    var streamSource: StreamSource? {
        let user = streamUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let username: String? = user.isEmpty ? nil : user
        let password: String? = streamPassword.isEmpty ? nil : streamPassword

        switch streamKind {
        case .rtsp:
            guard let url = validStreamURL else { return nil }
            if username != nil || password != nil {
                var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
                parts?.user = nil
                parts?.password = nil
                return .rtsp(url: parts?.url ?? url, username: username, password: password)
            }
            return .rtsp(url: url, username: nil, password: nil)
        case .snapshot:
            return Door.snapshotSource(raw: streamURL, username: username, password: password, channel: streamChannel).map { .snapshot($0) }
        }
    }

    static func snapshotSource(raw: String, username: String?, password: String?, channel: Int) -> SnapshotSource? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let text = trimmed.contains("://") ? trimmed : "http://" + trimmed
        guard let url = normalizedStreamURL(text),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }

        let user = username ?? parts.user
        let pass = password ?? parts.password
        let isBareAddress = (parts.path.isEmpty || parts.path == "/") && parts.query == nil
        if isBareAddress {
            parts.user = nil
            parts.password = nil
            parts.path = ""
            return SnapshotSource(base: parts.url ?? url, username: user, password: pass, isReolink: true, channel: channel)
        }
        return SnapshotSource(base: url, username: user, password: pass, isReolink: false, channel: channel)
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
    var streamKind: String?
    var streamUsername: String?
    var streamPassword: String?
    var streamChannel: Int?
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
