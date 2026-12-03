import SwiftUI
import UIKit
import VLCKitSPM

/// Owns one VLC player for the life of a stream pop-up.
@MainActor
final class StreamController: ObservableObject {
    @Published private(set) var isPlaying = false

    let player = VLCMediaPlayer()
    private var timer: Timer?

    func start(url: URL, in view: UIView) {
        player.drawable = view
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=300")
        media.addOption(":rtsp-tcp")
        player.media = media
        player.play()

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let playing = self.player.isPlaying
                if playing != self.isPlaying { self.isPlaying = playing }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player.stop()
        player.drawable = nil
    }
}

struct VLCVideoView: UIViewRepresentable {
    let url: URL
    @ObservedObject var controller: StreamController

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        controller.start(url: url, in: view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// A live camera pop-up that closes itself after `seconds`.
struct StreamPanel: View {
    let title: String
    let url: URL
    let seconds: Int
    let onClose: () -> Void

    @StateObject private var controller = StreamController()
    @State private var remaining: Int
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(title: String, url: URL, seconds: Int, onClose: @escaping () -> Void) {
        self.title = title
        self.url = url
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
                VLCVideoView(url: url, controller: controller)
                if !controller.isPlaying {
                    VStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text("Connecting to camera…")
                            .font(.footnote)
                            .foregroundColor(.white.opacity(0.8))
                    }
                }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .background(Color.black)

            HStack(spacing: 8) {
                Image(systemName: "clock")
                Text("Closing stream in \(remaining) s")
                    .monospacedDigit()
                ProgressView(value: Double(remaining), total: Double(seconds))
                    .tint(.accentColor)
            }
            .font(.system(size: 12))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .background(Color(red: 0.11, green: 0.11, blue: 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .onReceive(tick) { _ in
            if remaining > 1 {
                remaining -= 1
            } else {
                close()
            }
        }
        .onDisappear { controller.stop() }
    }

    private func close() {
        controller.stop()
        onClose()
    }
}
