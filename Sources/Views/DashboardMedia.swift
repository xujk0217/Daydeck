import AVKit
import SwiftUI

extension DashboardView {
    func quickPanel(shape: CardShape) -> some View {
        let header = Label("音量與螢幕", systemImage: "slider.horizontal.3")
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
        return VStack(alignment: .leading, spacing: shape == .wide ? 5 : 10) {
            header
            if shape == .wide {
                HStack(spacing: 7) { volumeControl(showLabel: false); awakeControl(iconOnly: true) }
            } else {
                volumeControl(showLabel: true)
                awakeControl(iconOnly: false)
            }
            if let error = quick.error { Text(error).font(.caption2).foregroundStyle(warning) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(Card())
    }

    func volumeControl(showLabel: Bool) -> some View {
        HStack(spacing: 6) {
            if let level = quick.volume {
                Button { quick.toggleMute() } label: {
                    Image(systemName: quick.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .buttonStyle(.plain).disabled(!quick.canMute)
                .help(quick.muted == true ? "取消靜音" : "靜音")
                .accessibilityLabel(quick.muted == true ? "取消靜音" : "靜音")
                if showLabel { Text("音量").font(.caption).lineLimit(1) }
                Slider(value: Binding(get: { quick.volume ?? level }, set: quick.setVolume), in: 0...1)
                    .disabled(!quick.canAdjustVolume)
                    .tint(accent)
                    .accessibilityLabel("輸出音量")
                Text(level, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
            } else {
                Text("此裝置不提供音量控制").font(.caption2).foregroundStyle(subdued)
            }
        }
        .foregroundStyle(subdued)
    }

    func awakeControl(iconOnly: Bool) -> some View {
        let label = quick.awake ? L("螢幕常亮：開") : L("螢幕常亮：關")
        return Button { quick.toggleAwake() } label: {
            if iconOnly {
                Image(systemName: quick.awake ? "sun.max.fill" : "sun.max").font(.system(size: 15))
                    .frame(width: 24)
            } else {
                Label(label, systemImage: quick.awake ? "sun.max.fill" : "sun.max").font(.caption.weight(.medium))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(quick.awake ? warning : subdued)
        .help(quick.awake ? "恢復 macOS 原有的螢幕休眠設定" : "讓螢幕在閒置時保持亮著")
        .accessibilityLabel(label)
    }


    func videoPanel(_ video: LocalVideo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(video.title, systemImage: "film")
                    .font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Spacer()
                Button("關閉影片") {
                    video.player.pause()
                    localVideo = nil
                }
                .buttonStyle(.bordered)
            }
            LocalPlayerView(player: video.player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("本機影片播放器")
        }
        .padding(12)
        .modifier(Card())
    }

    var sharedWindowPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Label("視窗直播", systemImage: "rectangle.on.rectangle")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(accent)
                Spacer()
                Button("停止分享") {
                    preview.stop()
                    localVideo?.player.pause()
                    localVideo = nil
                }
                .buttonStyle(.bordered)
            }
            SharedWindowView(frames: preview.frames)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("共享視窗畫面")
        }
        .padding(12)
        .modifier(Card())
    }

    @MainActor
    func openVideo(_ url: URL) async {
        loadingVideo = true
        defer { loadingVideo = false }
        let asset = AVURLAsset(url: url)
        guard (try? await asset.load(.isPlayable)) == true else {
            videoError = true
            return
        }
        preview.stop()
        localVideo?.player.pause()
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        localVideo = LocalVideo(title: url.lastPathComponent, player: player)
        player.play()
    }



    var mediaPanel: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(accent.opacity(0.12))
                if let image = model.artwork {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "music.note").font(.system(size: 20)).foregroundStyle(accent)
                }
            }
            .frame(width: 49, height: 49)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 5) {
                Text(model.media?.title ?? (model.mediaAvailable ? L("沒有播放中的媒體") : L("媒體狀態暫時無法讀取")))
                    .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    .help(model.media?.title ?? "")
                if let media = model.media {
                    Text(model.mediaError ?? media.artist ?? media.album ?? mediaAppName(media))
                        .font(.system(size: 10)).foregroundStyle(model.mediaError == nil ? subdued : warning)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let media = model.media {
                HStack(spacing: 2) {
                    mediaButton(5, "backward.end.fill", L("上一首"), media)
                    mediaButton(2, media.playing == true ? "pause.fill" : "play.fill",
                                media.playing == true ? L("暫停媒體") : L("播放媒體"), media, prominent: true)
                    mediaButton(4, "forward.end.fill", L("下一首"), media)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(Card())
    }

    func stackedMediaPanel(_ size: CGSize) -> some View {
        HStack(spacing: 10) {
            if size.width >= 210 {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(accent.opacity(0.12))
                    if let image = model.artwork {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 20)).foregroundStyle(accent)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(model.media.map { $0.title ?? mediaAppName($0) }
                     ?? (model.mediaAvailable ? L("沒有播放中的媒體") : L("媒體狀態暫時無法讀取")))
                    .font(.system(size: 13, weight: .semibold)).lineLimit(size.height < 100 ? 1 : 2)
                    .help(model.media?.title ?? "")
                if let media = model.media {
                    if size.height >= 100 || model.mediaError != nil {
                        Text(model.mediaError ?? media.artist ?? media.album ?? mediaAppName(media))
                            .font(.system(size: 10)).foregroundStyle(model.mediaError == nil ? subdued : warning)
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        mediaButton(5, "backward.end.fill", L("上一首"), media)
                        mediaButton(2, media.playing == true ? "pause.fill" : "play.fill",
                                    media.playing == true ? L("暫停媒體") : L("播放媒體"), media, prominent: true)
                        mediaButton(4, "forward.end.fill", L("下一首"), media)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(Card())
    }

    var portraitMediaPanel: some View {
        VStack(spacing: 7) {
            Label("媒體遙控", systemImage: "music.note").font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
            if let media = model.media {
                if let image = model.artwork {
                    Image(nsImage: image).resizable().aspectRatio(1, contentMode: .fit)
                        .frame(maxHeight: 84).clipShape(RoundedRectangle(cornerRadius: 7))
                }
                Text(media.title ?? mediaAppName(media)).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                if let subtitle = media.artist ?? media.album {
                    Text(subtitle).font(.caption2).foregroundStyle(subdued).lineLimit(1)
                }
                HStack(spacing: 4) {
                    mediaButton(5, "backward.end.fill", L("上一首"), media)
                    mediaButton(2, media.playing == true ? "pause.fill" : "play.fill",
                                media.playing == true ? L("暫停媒體") : L("播放媒體"), media, prominent: true)
                    mediaButton(4, "forward.end.fill", L("下一首"), media)
                }
            } else {
                Text("沒有播放中的媒體").font(.caption).foregroundStyle(subdued)
            }
        }
        .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity).modifier(Card())
    }

    func mediaAppName(_ media: NowPlaying) -> String {
        guard let id = media.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return L("系統媒體") }
        return url.deletingPathExtension().lastPathComponent
    }

    func mediaButton(_ command: Int, _ symbol: String, _ label: String, _ media: NowPlaying,
                             prominent: Bool = false) -> some View {
        let available = prominent || (media.supportedCommands?.contains { $0.id == command && $0.enabled != false } ?? true)
        return Button {
            Task { await model.controlMedia(command) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 14 : 10, weight: .semibold))
                .frame(width: prominent ? 32 : 23, height: 32)
                .background(prominent ? Color.white.opacity(0.10) : .clear, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(available ? label : L("目前媒體未提供\(label)"))
        .opacity(available ? 1 : 0.32)
        .disabled(!available)
    }
}
