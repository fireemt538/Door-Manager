import Foundation
import Network
import CommonCrypto

struct RTSPTestResult {
    let lines: [String]
}

/// One RTSP conversation over a single TCP connection, like a real player does.
private final class RTSPSession {
    private let conn: NWConnection
    private let queue = DispatchQueue(label: "doormanager.rtsp-test")
    private var buffer = Data()

    init?(host: String, port: UInt16) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
    }

    func open(timeout: TimeInterval = 5) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let lock = NSLock()
            var done = false
            func finish(_ ok: Bool) {
                lock.lock()
                if done { lock.unlock(); return }
                done = true
                lock.unlock()
                cont.resume(returning: ok)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting, .cancelled: finish(false)
                default: break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }

    /// Sends one request on the open connection and returns the full reply, or nil on timeout or close.
    func send(_ request: String, timeout: TimeInterval = 5) async -> String? {
        await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            let lock = NSLock()
            var done = false
            func finish(_ text: String?) {
                lock.lock()
                if done { lock.unlock(); return }
                done = true
                lock.unlock()
                cont.resume(returning: text)
            }
            conn.send(content: request.data(using: .utf8), completion: .contentProcessed { error in
                if error != nil { finish(nil) }
            })
            readResponse(finish)
            queue.asyncAfter(deadline: .now() + timeout) { finish(nil) }
        }
    }

    func close() {
        conn.cancel()
    }

    private func readResponse(_ finish: @escaping (String?) -> Void) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { finish(nil); return }
            if let data { self.buffer.append(data) }
            if let text = self.takeCompleteResponse() {
                finish(text)
                return
            }
            if isComplete || error != nil {
                finish(nil)
                return
            }
            self.readResponse(finish)
        }
    }

    /// Pulls one whole reply (headers plus body) out of the buffer, if it has fully arrived.
    private func takeCompleteResponse() -> String? {
        let separator = Data([13, 10, 13, 10])
        guard let split = buffer.range(of: separator) else { return nil }

        let head = String(decoding: buffer[..<split.lowerBound], as: UTF8.self)
        var needed = 0
        for line in head.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("content-length:") {
            needed = Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
        }
        let total = split.upperBound + needed
        guard buffer.count >= total else { return nil }

        let reply = String(decoding: buffer.prefix(total), as: UTF8.self)
        buffer = Data(buffer.dropFirst(total))
        return reply
    }
}

/// Talks to a camera directly over RTSP (no video) and reports what it says.
enum RTSPTester {
    private struct Parsed {
        var status = 0
        var statusLine = ""
        var authenticate: [String] = []
        var body = ""
    }

    static func run(url: URL, username: String? = nil, password: String? = nil) async -> RTSPTestResult {
        guard let host = url.host else {
            return RTSPTestResult(lines: ["That address has no host."])
        }
        let port = UInt16(url.port ?? 554)
        var lines = ["Address: \(Door.maskedDescription(of: url))"]

        let user = username ?? url.user.map { $0.removingPercentEncoding ?? $0 }
        let pass = password ?? url.password.map { $0.removingPercentEncoding ?? $0 }
        if let user, let pass {
            lines.append("Using username \"\(user)\" and a \(pass.count)-character password.")
        }

        var bare = URLComponents(url: url, resolvingAgainstBaseURL: false)
        bare?.user = nil
        bare?.password = nil
        let uri = bare?.string ?? url.absoluteString

        guard let session = RTSPSession(host: host, port: port), await session.open() else {
            lines.append("No answer from \(host):\(port) within 5 seconds.")
            lines.append("This phone can't reach the camera on that port. Check Local Network permission for Door Manager, that the phone is on the same Wi-Fi network, and that RTSP is turned on at the camera.")
            return RTSPTestResult(lines: lines)
        }
        let result = await converse(session: session, uri: uri, host: host, port: port, user: user, pass: pass, lines: lines)
        session.close()
        return result
    }

    private static func converse(session: RTSPSession, uri: String, host: String, port: UInt16,
                                 user: String?, pass: String?, lines startLines: [String]) async -> RTSPTestResult {
        var lines = startLines
        var cseq = 1

        func describe(auth: String?) -> String {
            cseq += 1
            var request = "DESCRIBE \(uri) RTSP/1.0\r\nCSeq: \(cseq)\r\nAccept: application/sdp\r\nUser-Agent: DoorManager\r\n"
            if let auth { request += "Authorization: \(auth)\r\n" }
            return request + "\r\n"
        }

        guard let firstText = await session.send(describe(auth: nil)) else {
            lines.append("Connected to \(host):\(port), but the camera didn't reply to the stream request within 5 seconds.")
            return RTSPTestResult(lines: lines)
        }
        lines.append("Camera answered on \(host):\(port).")
        var response = parse(firstText)

        if response.status == 401 {
            lines.append("It asked for a login: \(challengeSummary(response.authenticate)).")
            guard let user, let pass else {
                lines.append("Put username:password@ in the address, like rtsp://user:password@\(host):\(port)/path.")
                return RTSPTestResult(lines: lines)
            }
            let headers = authHeaders(for: response.authenticate, user: user, pass: pass, uri: uri)
            guard !headers.isEmpty else {
                lines.append("This test can't answer that kind of login (it supports Digest with MD5, and Basic).")
                return RTSPTestResult(lines: lines)
            }

            var accepted = false
            for header in headers {
                guard let text = await session.send(describe(auth: header)) else {
                    lines.append("The camera stopped answering after the login was sent.")
                    return RTSPTestResult(lines: lines)
                }
                response = parse(text)
                if response.status != 401 {
                    accepted = true
                    break
                }
            }
            if !accepted {
                lines.append("Login rejected (401). Check the username and password. If they work in the camera's web page, tell me whether the password has special characters.")
                return RTSPTestResult(lines: lines)
            }
            lines.append("Login accepted ✓")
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

    /// Plain-language summary of what the camera asked for. Contains no secrets.
    private static func challengeSummary(_ challenges: [String]) -> String {
        guard !challenges.isEmpty else { return "no details given" }
        return challenges.map { challenge in
            let scheme = challenge.split(separator: " ").first.map(String.init) ?? challenge
            var text = scheme
            if let realm = param("realm", in: challenge) { text += " (realm \"\(realm)\")" }
            if let algorithm = param("algorithm", in: challenge) { text += " algorithm \(algorithm)" }
            return text
        }.joined(separator: ", ")
    }

    /// Login headers to try, best first.
    private static func authHeaders(for challenges: [String], user: String, pass: String, uri: String) -> [String] {
        var headers: [String] = []

        let digest = challenges.first { challenge in
            guard challenge.lowercased().hasPrefix("digest") else { return false }
            let algorithm = param("algorithm", in: challenge)?.uppercased()
            return algorithm == nil || algorithm == "MD5"
        }
        if let digest, let realm = param("realm", in: digest), let nonce = param("nonce", in: digest) {
            let ha1 = md5("\(user):\(realm):\(pass)")
            let ha2 = md5("DESCRIBE:\(uri)")
            if let qop = param("qop", in: digest), qop.contains("auth") {
                let nc = "00000001"
                let cnonce = String(UUID().uuidString.prefix(8)).lowercased()
                let response = md5("\(ha1):\(nonce):\(nc):\(cnonce):auth:\(ha2)")
                headers.append("Digest username=\"\(user)\", realm=\"\(realm)\", nonce=\"\(nonce)\", uri=\"\(uri)\", response=\"\(response)\", qop=auth, nc=\(nc), cnonce=\"\(cnonce)\"")
            } else {
                let response = md5("\(ha1):\(nonce):\(ha2)")
                headers.append("Digest username=\"\(user)\", realm=\"\(realm)\", nonce=\"\(nonce)\", uri=\"\(uri)\", response=\"\(response)\"")
            }
        }
        if challenges.contains(where: { $0.lowercased().hasPrefix("basic") }) {
            let token = Data("\(user):\(pass)".utf8).base64EncodedString()
            headers.append("Basic \(token)")
        }
        return headers
    }

    /// Reads a value like realm="x" or algorithm=MD5 from a challenge header.
    private static func param(_ name: String, in text: String) -> String? {
        guard let start = text.range(of: "\(name)=", options: .caseInsensitive) else { return nil }
        let tail = text[start.upperBound...]
        if tail.first == "\"" {
            let inner = tail.dropFirst()
            guard let end = inner.firstIndex(of: "\"") else { return nil }
            return String(inner[..<end])
        }
        let end = tail.firstIndex(where: { $0 == "," || $0 == " " }) ?? tail.endIndex
        let value = String(tail[..<end])
        return value.isEmpty ? nil : value
    }

    private static func md5(_ text: String) -> String {
        let data = Data(text.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        data.withUnsafeBytes { buffer in
            _ = CC_MD5(buffer.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
