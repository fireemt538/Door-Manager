import Foundation

/// Polls one controller and performs door actions.
@MainActor
final class ControllerMonitor: ObservableObject, Identifiable {
    var id: UUID { controller.id }

    @Published private(set) var controller: Controller
    @Published private(set) var isOnline = false
    @Published private(set) var hasResponded = false
    @Published private(set) var doorOpen: [UUID: Bool] = [:]
    @Published private(set) var openSince: [UUID: Date] = [:]
    @Published private(set) var operating: Set<UUID> = []

    private var pollTask: Task<Void, Never>?
    private var busy = false
    private var failures = 0

    init(controller: Controller) {
        self.controller = controller
    }

    // MARK: Lifecycle

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    func update(_ new: Controller) {
        guard new != controller else { return }
        let connectionChanged = new.host != controller.host || new.port != controller.port
        controller = new

        let ids = Set(new.doors.map { $0.id })
        doorOpen = doorOpen.filter { ids.contains($0.key) }
        openSince = openSince.filter { ids.contains($0.key) }

        if connectionChanged {
            isOnline = false
            hasResponded = false
            doorOpen = [:]
            openSince = [:]
            failures = 0
            Task { await refresh() }
        }
    }

    // MARK: Status

    func state(for door: Door) -> DoorState {
        guard isOnline, let open = doorOpen[door.id] else { return .unknown }
        return open ? .open : .closed
    }

    func statusText(for door: Door) -> String {
        switch state(for: door) {
        case .unknown:
            return hasResponded ? "Offline" : "Checking…"
        case .closed:
            return "Closed"
        case .open:
            if let since = openSince[door.id] {
                let minutes = Int(Date().timeIntervalSince(since) / 60)
                if minutes >= 1 { return "Open · \(minutes) min" }
            }
            return "Open"
        }
    }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }

        let c = controller
        guard !c.host.trimmingCharacters(in: .whitespaces).isEmpty else {
            isOnline = false
            return
        }
        do {
            let response = try await DoorClient(host: c.host, port: c.port).fetchStatus()
            apply(response)
        } catch {
            failures += 1
            if failures >= 2 { isOnline = false }
        }
    }

    private func apply(_ response: StatusResponse) {
        failures = 0
        isOnline = true
        hasResponded = true
        for door in controller.doors {
            guard let open = response.statuses[door.statusPin] else { continue }
            if doorOpen[door.id] != open { doorOpen[door.id] = open }
            if open {
                if openSince[door.id] == nil { openSince[door.id] = Date() }
            } else {
                openSince[door.id] = nil
            }
        }
    }

    // MARK: Actions

    /// Pulses the door's relay. Returns nil on success, or an error message.
    func operate(_ door: Door) async -> String? {
        let c = controller
        if c.password.isEmpty { return "Enter the app password in Settings first." }

        var waited = 0
        while busy && waited < 50 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
        guard !busy else { return "Controller is busy. Try again." }

        busy = true
        operating.insert(door.id)
        defer {
            busy = false
            operating.remove(door.id)
        }

        do {
            let response = try await DoorClient(host: c.host, port: c.port)
                .trigger(relayPin: door.relayPin, password: c.password)
            apply(response)
            scheduleFollowUps()
            return nil
        } catch {
            failures += 1
            return "Couldn't reach \(c.name)."
        }
    }

    private func scheduleFollowUps() {
        Task { [weak self] in
            for delay: UInt64 in [1_500_000_000, 2_000_000_000, 3_000_000_000] {
                try? await Task.sleep(nanoseconds: delay)
                await self?.refresh()
            }
        }
    }
}

/// Keeps one monitor per controller in the store.
@MainActor
final class MonitorHub: ObservableObject {
    @Published private(set) var monitors: [UUID: ControllerMonitor] = [:]
    private var active = false

    func sync(_ controllers: [Controller]) {
        var updated: [UUID: ControllerMonitor] = [:]
        for c in controllers {
            if let existing = monitors[c.id] {
                existing.update(c)
                updated[c.id] = existing
            } else {
                let monitor = ControllerMonitor(controller: c)
                if active { monitor.start() }
                updated[c.id] = monitor
            }
        }
        for (id, monitor) in monitors where updated[id] == nil {
            monitor.stop()
        }
        monitors = updated
    }

    func setActive(_ on: Bool) {
        active = on
        for monitor in monitors.values {
            if on { monitor.start() } else { monitor.stop() }
        }
    }

    func refreshAll() async {
        for monitor in monitors.values {
            await monitor.refresh()
        }
    }
}
