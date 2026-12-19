import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI

@MainActor
final class WindowPreview: NSObject, ObservableObject {
    @Published private(set) var isShowing = false
    @Published private(set) var error: String?
    let frames = PreviewFrames()

    private var stream: SCStream?
    private var observing = false

    func chooseWindow() {
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = .singleWindow
        configuration.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "io.github.xujk0217.daydeck"]
        configuration.allowsChangingSelectedContent = false
        picker.defaultConfiguration = configuration
        if !observing {
            picker.add(self)
            observing = true
        }
        picker.isActive = true
        error = nil
        picker.present(using: .window)
    }

    func stop() {
        let old = stream
        stream = nil
        isShowing = false
        error = nil
        frames.layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        if let old {
            Task { try? await old.stopCapture() }
        }
    }

    func dismissError() { error = nil }

    private func start(_ filter: SCContentFilter) async {
        stop()
        let size = filter.contentRect.size
        let scale = min(1, 1280 / max(1, size.width, size.height))
        let configuration = SCStreamConfiguration()
        configuration.width = max(2, Int(size.width * scale) / 2 * 2)
        configuration.height = max(2, Int(size.height * scale) / 2 * 2)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.capturesAudio = false
        configuration.preservesAspectRatio = true
        let next = SCStream(filter: filter, configuration: configuration, delegate: self)
        do {
            try next.addStreamOutput(frames, type: .screen, sampleHandlerQueue: frames.queue)
            stream = next
            isShowing = true
            try await next.startCapture()
        } catch {
            if stream === next {
                stop()
                self.error = L("無法開始分享視窗。請確認視窗仍開著，再試一次。")
            }
        }
    }
}

extension WindowPreview: SCContentSharingPickerObserver, SCStreamDelegate {
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {}

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor in await self.start(filter) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in self.error = L("無法開啟 macOS 視窗選擇器，請再試一次。") }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard self.stream === stream else { return }
            self.stop()
        }
    }
}

final class PreviewFrames: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "local.daydeck.window-preview")
    let layer: AVSampleBufferDisplayLayer = {
        let layer = AVSampleBufferDisplayLayer()
        layer.videoGravity = .resizeAspect
        return layer
    }()

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid, CMSampleBufferGetImageBuffer(buffer) != nil else { return }
        let renderer = layer.sampleBufferRenderer
        if renderer.requiresFlushToResumeDecoding {
            renderer.flush(removingDisplayedImage: false, completionHandler: nil)
        }
        if renderer.isReadyForMoreMediaData { renderer.enqueue(buffer) }
    }
}

struct SharedWindowView: NSViewRepresentable {
    let frames: PreviewFrames

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer = frames.layer
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

