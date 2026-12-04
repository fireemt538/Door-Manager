import SwiftUI
import UIKit
import VLCKitSPM

/// Owns one VLC player for the life of a stream pop-up, and reports whether it is connecting, playing, or failed.
@MainActor
final class StreamController: ObservableObject {
    enum Phase: Equatable {
        case connecting
        case playing
        case failed(String)
    }

    @Published private(set) var phase: Phase = .connecting

    let player = VLCMediaPlayer()
    private var timer: Timer?
    private var url: URL?
    private var username: String?
    private var password: String?
    private var started = false
    private var triedUDP = false
    private var attemptStarted = Date()
    private var lastStateName = "unknown"

    private static func stateName(_ state: VLCMediaPlayerState) -> String {
        let names = ["stopped", "opening", "buffering", "ended", "error", "playing", "paused", "starting"]
        let index = Int(state.rawValue)
        return names.indices.contains(index) ? names[index] : "state \(index)"
    }

    func start(url: URL, username: String?, password: String?, in view: UIView) {
        guard !started else { return }
        started = true
        self.url = url
        self.username = username
        self.password = password
        player.drawable = view
        begin(tcp: true)

        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player.stop()
        player.drawable = nil
    }

    private func begin(tcp: Bool) {
        guard let url else { return }
        player.stop()
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=500")
        if tcp { media.addOption(":rtsp-tcp") }
        // A separate login is handed to VLC directly, so nothing in it needs encoding.
        if let username, !username.isEmpty { media.addOption(":rtsp-user=\(username)") }
        if let password, !password.isEmpty { media.addOption(":rtsp-pwd=\(password)") }
        player.media = media
        player.play()
        attemptStarted = Date()
    }

    private func poll() {
        if case .failed = phase { return }

        if player.isPlaying {
            if phase != .playing { phase = .playing }
            return
        }

        let state = player.state
        let errored = (state == .error)

        if phase == .playing {
            if errored || state == .ended || state == .stopped {
                fail("The camera stopped sending video.")
            }
            return
        }

        let waited = Date().timeIntervalSince(attemptStarted)
        if errored || waited > 8 {
            lastStateName = Self.stateName(state)
            if !triedUDP {
                // Some cameras only work over one transport. Try the other.
                triedUDP = true
                begin(tcp: false)
            } else {
                fail((errored
                      ? "The camera refused the connection. Check the address, username, and password."
                      : "No video received.") + " (Player state: \(lastStateName).)")
            }
        }
    }

    private func fail(_ message: String) {
        phase = .failed(message)
        timer?.invalidate()
        timer = nil
        player.stop()
    }
}

/// Starts playback only once the view is actually on screen, so VLC has a real surface to draw into.
final class PlayerHostView: UIView {
    var onAttach: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        startIfReady()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        startIfReady()
    }

    /// VLC draws into this view, so wait until it is on screen and has a real (non-zero) size.
    private func startIfReady() {
        guard window != nil, bounds.width > 1, bounds.height > 1, let callback = onAttach else { return }
        onAttach = nil
        callback()
    }
}

struct VLCVideoView: UIViewRepresentable {
    let url: URL
    var username: String?
    var password: String?
    let controller: StreamController

    func makeUIView(context: Context) -> PlayerHostView {
        let view = PlayerHostView()
        view.backgroundColor = .black
        view.onAttach = { [weak view, controller, url, username, password] in
            guard let view else { return }
            Task { @MainActor in
                controller.start(url: url, username: username, password: password, in: view)
            }
        }
        return view
    }

    func updateUIView(_ uiView: PlayerHostView, context: Context) {}
}

/// A live camera pop-up. The countdown starts when video appears, then it closes itself after `seconds`.
struct StreamPanel: View {
    let title: String
    let url: URL
    var username: String? = nil
    var password: String? = nil
    let seconds: Int
    let onClose: () -> Void

    @StateObject private var controller = StreamController()
    @State private var remaining: Int
    @State private var failedTicks = 0
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(title: String, url: URL, username: String? = nil, password: String? = nil,
         seconds: Int, onClose: @escaping () -> Void) {
        self.title = title
        self.url = url
        self.username = username
        self.password = password
        self.seconds = max(1, seconds)
        self.onClose = onClose
        _remaining = State(initialValue: max(1, seconds))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(Color.red).frame(width: 8, height: 8)
                Text("Live · \(title)")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.18))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Close stream")
            }
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            ZStack {
                VLCVideoView(url: url, username: username, password: password, controller: controller)
                overlay
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .background(Color.black)

            footer
                .font(.system(size: 12))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
        }
        .background(Color(red: 0.11, green: 0.11, blue: 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .onReceive(tick) { _ in
            switch controller.phase {
            case .connecting:
                break
            case .playing:
                if remaining > 1 { remaining -= 1 } else { close() }
            case .failed:
                failedTicks += 1
                if failedTicks >= 12 { close() }
            }
        }
        .onDisappear { controller.stop() }
    }

    @ViewBuilder
    private var overlay: some View {
        switch controller.phase {
        case .connecting:
            VStack(spacing: 8) {
                ProgressView().tint(.white)
                Text("Connecting to \(url.host ?? "camera")…")
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.8))
            }
        case .playing:
            EmptyView()
        case .failed(let message):
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 24))
                Text("Couldn't connect to \(url.host ?? "camera")")
                    .font(.footnote.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.8))
                Text(Door.maskedDescription(of: url))
                    .font(.system(size: 10, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.6))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch controller.phase {
        case .connecting:
            HStack(spacing: 8) {
                Image(systemName: "clock")
                Text("Waiting for video. The timer starts when it appears.")
            }
        case .playing:
            HStack(spacing: 8) {
                Image(systemName: "clock")
                Text("Closing stream in \(remaining) s")
                    .monospacedDigit()
                ProgressView(value: Double(remaining), total: Double(seconds))
                    .tint(.accentColor)
            }
        case .failed:
            HStack(spacing: 8) {
                Image(systemName: "xmark.octagon")
                Text("This window closes shortly. Tap X to close it now.")
            }
        }
    }

    private func close() {
        controller.stop()
        onClose()
    }
}


// MARK: - Snapshots (no video player)

enum SnapshotFetcher {
    struct Problem: Error { let message: String }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    static func fetch(_ url: URL) async -> Result<UIImage, Problem> {
        do {
            let (data, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                return .failure(Problem(message: "The camera replied with HTTP \(http.statusCode)."))
            }
            if let image = UIImage(data: data) { return .success(image) }
            let snippet = String(decoding: data.prefix(140), as: UTF8.self)
                .replacingOccurrences(of: "\n", with: " ")
            return .failure(Problem(message: "The camera sent something that isn't a picture. Check the username and password. (\(snippet))"))
        } catch {
            return .failure(Problem(message: "Couldn't reach the camera over HTTP. Check the address, and that HTTP is turned on at the camera."))
        }
    }
}

@MainActor
final class SnapshotController: ObservableObject {
    @Published private(set) var phase: StreamController.Phase = .connecting
    @Published private(set) var image: UIImage?

    private var task: Task<Void, Never>?

    func start(_ source: SnapshotSource) {
        guard task == nil else { return }
        task = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self else { return }
                switch await SnapshotFetcher.fetch(source.makeURL()) {
                case .success(let picture):
                    failures = 0
                    self.image = picture
                    if self.phase != .playing { self.phase = .playing }
                case .failure(let problem):
                    failures += 1
                    if failures >= (self.image == nil ? 3 : 8) {
                        self.phase = .failed(problem.message)
                        self.task = nil
                        return
                    }
                }
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}

/// Shows a picture from the camera about once a second. The countdown starts with the first picture.
struct SnapshotPanel: View {
    let title: String
    let source: SnapshotSource
    let seconds: Int
    let onClose: () -> Void

    @StateObject private var controller = SnapshotController()
    @State private var remaining: Int
    @State private var failedTicks = 0
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(title: String, source: SnapshotSource, seconds: Int, onClose: @escaping () -> Void) {
        self.title = title
        self.source = source
        self.seconds = max(1, seconds)
        self.onClose = onClose
        _remaining = State(initialValue: max(1, seconds))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(Color.red).frame(width: 8, height: 8)
                Text("Live (snapshots) · \(title)")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.18))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Close stream")
            }
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            ZStack {
                Color.black
                if let image = controller.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                }
                overlay
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .clipped()

            footer
                .font(.system(size: 12))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
        }
        .background(Color(red: 0.11, green: 0.11, blue: 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .onAppear { controller.start(source) }
        .onReceive(tick) { _ in
            switch controller.phase {
            case .connecting:
                break
            case .playing:
                if remaining > 1 { remaining -= 1 } else { close() }
            case .failed:
                failedTicks += 1
                if failedTicks >= 12 { close() }
            }
        }
        .onDisappear { controller.stop() }
    }

    @ViewBuilder
    private var overlay: some View {
        switch controller.phase {
        case .connecting:
            VStack(spacing: 8) {
                ProgressView().tint(.white)
                Text("Getting a picture from \(source.base.host ?? "camera")…")
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.8))
            }
        case .playing:
            EmptyView()
        case .failed(let message):
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 24))
                Text("Couldn't get a picture from \(source.base.host ?? "camera")")
                    .font(.footnote.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.8))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch controller.phase {
        case .connecting:
            HStack(spacing: 8) {
                Image(systemName: "clock")
                Text("Waiting for the first picture. The timer starts when it appears.")
            }
        case .playing:
            HStack(spacing: 8) {
                Image(systemName: "clock")
                Text("Closing in \(remaining) s")
                    .monospacedDigit()
                ProgressView(value: Double(remaining), total: Double(seconds))
                    .tint(.accentColor)
            }
        case .failed:
            HStack(spacing: 8) {
                Image(systemName: "xmark.octagon")
                Text("This window closes shortly. Tap X to close it now.")
            }
        }
    }

    private func close() {
        controller.stop()
        onClose()
    }
}

/// Picks the right pop-up for the door's camera type.
struct StreamHost: View {
    let stream: ActiveStream
    let seconds: Int
    let onClose: () -> Void

    var body: some View {
        switch stream.source {
        case .rtsp(let url, let username, let password):
            StreamPanel(title: stream.title, url: url, username: username, password: password,
                        seconds: seconds, onClose: onClose)
        case .snapshot(let source):
            SnapshotPanel(title: stream.title, source: source, seconds: seconds, onClose: onClose)
        }
    }
}
