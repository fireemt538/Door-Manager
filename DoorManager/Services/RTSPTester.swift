import Foundation
import Network
import CommonCrypto

struct RTSPTestResult {
    let lines: [String]
}

/// Talks to a camera directly over RTSP (no video) and reports what it says.
enum RTSPTester {
    private struct Parsed {
        var status = 0
        var statusLine = ""
        var authenticate: [String] = []
        var body = ""
    }

    static func run(url: URL) async -> RTSPTestResult {
        guard let host = url.host else {
            return RTSPTestResult(lines: ["That address has no host."])
        }
        let port = UInt16(url.port ?? 554)
        var lines = ["Address: \(Door.maskedDescription(of: url))"]

        let user = url.user.map { $0.removingPercentEncoding ?? $0 }
        let pass = url.password.map { $0.removingPercentEncoding ?? $0 }

        var bare = URLComponents(url: url, resolvingAgainstBaseURL: false)
        bare?.user = nil
        bare?.password = nil
        let uri = bare?.string ?? url.absoluteString

        func describe(auth: String?) -> String {
            var request = "DESCRIBE \(uri) RTSP/1.0\r\nCSeq: 2\r\nAccept: application/sdp\r\nUser-Agent: DoorManager\r\n"
            if let auth { request += "Authorization: \(auth)\r\n" }
            return request + "\r\n"
        }

        guard let firstText = await exchange(host: host, port: port, request: describe(auth: nil)) else {
            lines.append("No answer from \(host):\(port) within 5 seconds.")
            lines.append("This phone can't reach the camera on that port. Check Local Network permission for Door Manager, that the phone is on the same Wi-Fi network, and that RTSP is turned on at the camera.")
            return RTSPTestResult(lines: lines)
        }
        lines.append("Camera answered on \(host):\(port).")
        var response = parse(firstText)

        if response.status == 401 {
            guard let user, let pass else {
                lines.append("The camera wants a login (401). Put username:password@ in the address, like rtsp://user:password@\(host):\(port)/path.")
                return RTSPTestResult(lines: lines)
            }
            guard let header = authHeader(for: response.authenticate, user: user, pass: pass, uri: uri) else {
                lines.append("The camera wants a login (401) in a form this test doesn't understand.")
                return RTSPTestResult(lines: lines)
            }
            guard let secondText = await exchange(host: host, port: port, request: describe(auth: header)) else {
                lines.append("The camera stopped answering after the login was sent.")
                return RTSPTestResult(lines: lines)
            }
            response = parse(secondText)
            if response.status == 401 {
                lines.append("Login rejected (401). Check the username and password.")
                return RTSPTestResult(lines: lines)
            }
        }

        switch response.status {
        case 200:
            lines.append("Stream found ✓")
            let codecs = codecSummary(response.body)
            if !codecs.isEmpty { lines.append(codecs) }
            lines.append("The camera is reachable from this app and accepts this address. If video still won't play, the problem is inside the video player.")
        case 404:
            lines.append("Stream path not found (404). The path at the end of the address isn't right for this camera.")
        default:
            lines.append("Camera replied: \(response.statusLine.isEmpty ? "status \(response.status)" : response.statusLine)")
        }
        return RTSPTestResult(lines: lines)
    }

    // MARK: Parsing

    private static func parse(_ text: String) -> Parsed {
        var parsed = Parsed()
        let parts = text.components(separatedBy: "\r\n\r\n")
        let head = parts.first ?? ""
        parsed.body = parts.dropFirst().joined(separator: "\r\n\r\n")

        let headLines = head.components(separatedBy: "\r\n")
        if let first = headLines.first {
            parsed.statusLine = first
            let pieces = first.split(separator: " ")
            if pieces.count >= 2 { parsed.status = Int(pieces[1]) ?? 0 }
        }
        for line in headLines.dropFirst() where line.lowercased().hasPrefix("www-authenticate:") {
            parsed.authenticate.append(line.dropFirst("www-authenticate:".count).trimmingCharacters(in: .whitespaces))
        }
        return parsed
    }

    private static func codecSummary(_ sdp: String) -> String {
        var current = ""
        var found: [String] = []
        var seen = Set<String>()
        for line in sdp.components(separatedBy: CharacterSet.newlines) {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("m=") {
                current = String(l.dropFirst(2).split(separator: " ").first ?? "")
            } else if l.hasPrefix("a=rtpmap:"), !current.isEmpty, !seen.contains(current) {
                let afterSpace = l.split(separator: " ", maxSplits: 1).dropFirst().first ?? ""
                let name = afterSpace.split(separator: "/").first.map(String.init) ?? ""
                if !name.isEmpty {
                    seen.insert(current)
                    found.append("\(current.capitalized): \(name)")
                }
            }
        }
        return found.joined(separator: ", ")
    }

    // MARK: Authentication

    private static func authHeader(for challenges: [String], user: String, pass: String, uri: String) -> String? {
        if let digest = challenges.first(where: { $0.lowercased().hasPrefix("digest") }) {
            guard let realm = param("realm", in: digest), let nonce = param("nonce", in: digest) else { return nil }
            let ha1 = md5("\(user):\(realm):\(pass)")
            let ha2 = md5("DESCRIBE:\(uri)")
            if let qop = param("qop", in: digest), qop.contains("auth") {
                let nc = "00000001"
                let cnonce = String(UUID().uuidString.prefix(8)).lowercased()
                let response = md5("\(ha1):\(nonce):\(nc):\(cnonce):auth:\(ha2)")
                return "Digest username=\"\(user)\", realm=\"\(realm)\", nonce=\"\(nonce)\", uri=\"\(uri)\", response=\"\(response)\", qop=auth, nc=\(nc), cnonce=\"\(cnonce)\""
            }
            let response = md5("\(ha1):\(nonce):\(ha2)")
            return "Digest username=\"\(user)\", realm=\"\(realm)\", nonce=\"\(nonce)\", uri=\"\(uri)\", response=\"\(response)\""
        }
        if challenges.contains(where: { $0.lowercased().hasPrefix("basic") }) {
            let token = Data("\(user):\(pass)".utf8).base64EncodedString()
            return "Basic \(token)"
        }
        return nil
    }

    private static func param(_ name: String, in text: String) -> String? {
        guard let start = text.range(of: "\(name)=\"") else { return nil }
        let tail = text[start.upperBound...]
        guard let end = tail.firstIndex(of: "\"") else { return nil }
        return String(tail[..<end])
    }

    private static func md5(_ text: String) -> String {
        let data = Data(text.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        data.withUnsafeBytes { buffer in
            _ = CC_MD5(buffer.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Network

    /// Sends one RTSP request and returns the whole reply (headers and body), or nil if nothing came back.
    private static func exchange(host: String, port: UInt16, request: String) async -> String? {
        await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                cont.resume(returning: nil)
                return
            }
            let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let lock = NSLock()
            var finished = false
            var buffer = Data()

            func finish(_ result: String?) {
                lock.lock()
                if finished { lock.unlock(); return }
                finished = true
                lock.unlock()
                conn.cancel()
                cont.resume(returning: result)
            }

            func receiveMore() {
                conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, isComplete, error in
                    if let data { buffer.append(data) }
                    let text = String(data: buffer, encoding: .utf8)
                    if let text, let split = text.range(of: "\r\n\r\n") {
                        var needed = 0
                        for line in text[..<split.lowerBound].components(separatedBy: "\r\n")
                        where line.lowercased().hasPrefix("content-length:") {
                            needed = Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
                        }
                        if text[split.upperBound...].utf8.count >= needed {
                            finish(text)
                            return
                        }
                    }
                    if isComplete || error != nil {
                        finish(text)
                        return
                    }
                    receiveMore()
                }
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    conn.send(content: request.data(using: .utf8), completion: .contentProcessed { _ in })
                    receiveMore()
                case .failed, .waiting:
                    finish(nil)
                default:
                    break
                }
            }
            conn.start(queue: .global(qos: .utility))
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                finish(buffer.isEmpty ? nil : String(data: buffer, encoding: .utf8))
            }
        }
    }
}
