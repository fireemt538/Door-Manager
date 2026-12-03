import Foundation
import Network
import Darwin

struct FoundCamera: Identifiable, Hashable {
    let host: String
    let port: Int
    let server: String?
    var id: String { "\(host):\(port)" }
}

/// Looks for RTSP servers (cameras, NVRs) on the phone's own Wi-Fi subnet.
@MainActor
final class CameraScanner: ObservableObject {
    @Published private(set) var found: [FoundCamera] = []
    @Published private(set) var scanning = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var subnetText: String?
    @Published private(set) var finished = false
    @Published private(set) var noWifi = false

    private var task: Task<Void, Never>?
    private let ports = [554, 8554]

    func start() {
        guard !scanning else { return }
        found = []
        progress = 0
        finished = false
        noWifi = false

        guard let prefix = Self.localPrefix() else {
            noWifi = true
            finished = true
            return
        }
        subnetText = "\(prefix).1–254"
        scanning = true

        task = Task { [weak self] in
            guard let self else { return }
            let hosts = (1...254).map { "\(prefix).\($0)" }
            let ports = self.ports
            var checked = 0

            for chunk in stride(from: 0, to: hosts.count, by: 40).map({ Array(hosts[$0..<min($0 + 40, hosts.count)]) }) {
                if Task.isCancelled { break }
                let results = await withTaskGroup(of: FoundCamera?.self) { group -> [FoundCamera] in
                    for host in chunk {
                        group.addTask {
                            for port in ports {
                                if let server = await Self.probe(host: host, port: UInt16(port)) {
                                    return FoundCamera(host: host, port: port, server: server.isEmpty ? nil : server)
                                }
                            }
                            return nil
                        }
                    }
                    var out: [FoundCamera] = []
                    for await item in group { if let item { out.append(item) } }
                    return out
                }
                checked += chunk.count
                self.found.append(contentsOf: results)
                self.found.sort { Self.ipOrder($0.host) < Self.ipOrder($1.host) }
                self.progress = Double(checked) / Double(hosts.count)
            }
            self.scanning = false
            self.finished = true
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        scanning = false
    }

    // MARK: Probing

    /// Sends an RTSP OPTIONS request. Returns the Server header (maybe empty) if the host speaks RTSP.
    nonisolated private static func probe(host: String, port: UInt16) async -> String? {
        await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                cont.resume(returning: nil)
                return
            }
            let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let lock = NSLock()
            var finished = false

            func finish(_ result: String?) {
                lock.lock()
                if finished { lock.unlock(); return }
                finished = true
                lock.unlock()
                conn.cancel()
                cont.resume(returning: result)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let request = "OPTIONS rtsp://\(host):\(port)/ RTSP/1.0\r\nCSeq: 1\r\nUser-Agent: DoorManager\r\n\r\n"
                    conn.send(content: request.data(using: .utf8), completion: .contentProcessed { _ in })
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 1024) { data, _, _, _ in
                        guard let data, let text = String(data: data, encoding: .utf8), text.hasPrefix("RTSP/") else {
                            finish(nil)
                            return
                        }
                        var server = ""
                        for line in text.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("server:") {
                            server = line.dropFirst(7).trimmingCharacters(in: .whitespaces)
                        }
                        finish(server)
                    }
                case .failed, .waiting:
                    finish(nil)
                default:
                    break
                }
            }
            conn.start(queue: .global(qos: .utility))
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.2) { finish(nil) }
        }
    }

    // MARK: Network helpers

    /// First three octets of the Wi-Fi address, like "192.168.0".
    nonisolated static func localPrefix() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let entry = current.pointee
            if let addr = entry.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET),
               String(cString: entry.ifa_name) == "en0" {
                var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buffer, socklen_t(buffer.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let parts = String(cString: buffer).split(separator: ".")
                    if parts.count == 4 { return parts[0...2].joined(separator: ".") }
                }
            }
            cursor = entry.ifa_next
        }
        return nil
    }

    nonisolated private static func ipOrder(_ host: String) -> Int {
        Int(host.split(separator: ".").last ?? "0") ?? 0
    }
}
