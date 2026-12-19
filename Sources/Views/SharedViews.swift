import AVKit
import SwiftUI


struct LocalPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

private struct GridCardContentKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var gridCardContent: Bool {
        get { self[GridCardContentKey.self] }
        set { self[GridCardContentKey.self] = newValue }
    }
}

struct Card: ViewModifier {
    @Environment(\.gridCardContent) private var gridCardContent
    private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    func body(content: Content) -> some View {
        if gridCardContent {
            content
        } else {
            content.modifier(GlassSurface(shape: shape)).clipShape(shape)
        }
    }
}
