import Foundation

struct StatusResponse {
    let statuses: [Int: Bool]   // statusPin -> isOpen
    let token: String
}

enum DoorClientError: LocalizedError {
    case invalidAddress, badResponse, missingToken, encryptionFailed

    var errorDescription: String? {
        switch self {
        case .invalidAddress: return "That controller address isn't valid."
        case .badResponse: return "The controller sent an unexpected reply."
        case .missingToken: return "The controller didn't send a challenge token."
        case .encryptionFailed: return "Couldn't encrypt the password."
        }
    }
}

struct DoorClient {
    let host: String
    let port: Int

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 8
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 1
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func fetchStatus() async throws -> StatusResponse {
        let data = try await request(query: nil)
        return try StatusParser.parse(data)
    }

    /// Fetches a fresh challenge token, then sends the encrypted password with the relay pin.
    func trigger(relayPin: Int, password: String) async throws -> StatusResponse {
        let current = try await fetchStatus()
        guard !current.token.isEmpty else { throw DoorClientError.missingToken }
        guard let encrypted = AESHelper.encryptPassword(password, token: current.token) else {
            throw DoorClientError.encryptionFailed
        }
        let query = [
            URLQueryItem(name: "relayPin", value: String(relayPin)),
            URLQueryItem(name: "password", value: encrypted)
        ]
        let data = try await request(query: query)
        return try StatusParser.parse(data)
    }

    private func cleanedHost() -> String {
        var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["http://", "https://"] where h.lowercased().hasPrefix(prefix) {
            h = String(h.dropFirst(prefix.count))
        }
        while h.hasSuffix("/") { h.removeLast() }
        return h
    }

    private func request(query: [URLQueryItem]?) async throws -> Data {
        var comps = URLComponents()
        comps.scheme = "http"
        comps.host = cleanedHost()
        comps.port = port
        comps.path = "/"
        comps.queryItems = query
        guard !cleanedHost().isEmpty, let url = comps.url else { throw DoorClientError.invalidAddress }

        let (data, response) = try await Self.session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw DoorClientError.badResponse
        }
        return data
    }
}

// MARK: - XML

final class StatusParser: NSObject, XMLParserDelegate {
    private var statuses: [Int: Bool] = [:]
    private var token = ""
    private var currentPin: Int?
    private var buffer = ""

    static func parse(_ data: Data) throws -> StatusResponse {
        let handler = StatusParser()
        let parser = XMLParser(data: data)
        parser.delegate = handler
        _ = parser.parse()
        guard !handler.statuses.isEmpty || !handler.token.isEmpty else {
            throw DoorClientError.badResponse
        }
        return StatusResponse(statuses: handler.statuses, token: handler.token)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        buffer = ""
        if elementName == "status" {
            currentPin = Int(attributeDict["statusPin"] ?? "")
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if elementName == "status", let pin = currentPin {
            statuses[pin] = (text == "Opened")
            currentPin = nil
        } else if elementName == "challengeToken" {
            token = text
        }
        buffer = ""
    }
}
