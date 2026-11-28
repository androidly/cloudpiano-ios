import SwiftUI
import AVKit
import AVFoundation
import CoreMedia
import CoreVideo
import Combine

/// 画中画（PiP）迷你悬浮播控窗管理器（非越狱 iOS 官方合法方案）：
/// - 切到钢琴 App 后，屏幕上浮着可自由拖动/缩放的液态毛玻璃迷你小窗；
/// - 实时渲染当前曲名、进度条、速度、MIDI 状态与当前 8 套主题配色；
/// - 映射画中画原生「播放/暂停、快退(上一首)、快进(下一首)」按钮到 PlayerEngine。
final class PiPController: NSObject, ObservableObject {
    static let shared = PiPController()

    @Published var isSupported: Bool = AVPictureInPictureController.isPictureInPictureSupported()
    @Published var isActive: Bool = false
    @Published var autoStartWhenBackground: Bool = true {
        didSet {
            pipController?.canStartPictureInPictureAutomaticallyFromInline = autoStartWhenBackground
        }
    }
    @Published var statusMessage: String? = nil

    fileprivate let displayLayer = AVSampleBufferDisplayLayer()
    private var pipController: AVPictureInPictureController?
    private var renderTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var isSetup = false

    private let renderWidth = 480
    private let renderHeight = 196

    private override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspectFill
        bindObservers()
    }

    func attachIfNeeded() {
        guard !isSetup else { return }
        isSetup = true
        isSupported = AVPictureInPictureController.isPictureInPictureSupported()
        guard isSupported else { return }

        // 先推送一帧初始化画布，确保 AVPictureInPictureController 判定可启动
        pushCurrentFrame()

        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self
        )
        let pip = AVPictureInPictureController(contentSource: source)
        pip.delegate = self
        pip.canStartPictureInPictureAutomaticallyFromInline = autoStartWhenBackground
        self.pipController = pip
    }

    func toggle() {
        if isActive {
            stop()
        } else {
            start()
        }
    }

    func start() {
        attachIfNeeded()
        guard isSupported, let pip = pipController else {
            statusMessage = "当前设备不支持画中画"
            return
        }
        // 画中画需要活跃的 playback 音频会话（与钢琴 App 混音，不抢声）
        MidiEngine.shared.ensureBackgroundAudioActive()
        pushCurrentFrame()
        startRenderLoop()

        if pip.isPictureInPictureActive {
            isActive = true
            return
        }
        // 稍微延迟一帧，确保 displayLayer 已有帧可渲染
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.pushCurrentFrame()
            self?.pipController?.startPictureInPicture()
        }
    }

    func stop() {
        pipController?.stopPictureInPicture()
        stopRenderLoop()
        isActive = false
    }

    private func bindObservers() {
        let player = PlayerEngine.shared
        let theme = ThemeController.shared

        Publishers.Merge4(
            player.$song.map { _ in () },
            player.$playing.map { _ in () },
            player.$state.map { _ in () },
            theme.$themeIndex.map { _ in () }
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            guard let self = self else { return }
            self.pipController?.invalidatePlaybackState()
            if self.isActive || self.autoStartWhenBackground {
                self.pushCurrentFrame()
            }
        }
        .store(in: &cancellables)
    }

    private func startRenderLoop() {
        stopRenderLoop()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.pushCurrentFrame()
        }
        if let t = renderTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    private func stopRenderLoop() {
        renderTimer?.invalidate()
        renderTimer = nil
    }

    // MARK: - 离屏绘制液态毛玻璃播控卡片并推送到 AVSampleBufferDisplayLayer

    func pushCurrentFrame() {
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        guard let pb = makePixelBuffer() else { return }
        guard let sb = makeSampleBuffer(from: pb) else { return }
        displayLayer.enqueue(sb)
    }

    private func makePixelBuffer() -> CVPixelBuffer? {
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        var pbOut: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            renderWidth,
            renderHeight,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pbOut
        )
        guard status == kCVReturnSuccess, let pb = pbOut else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: base,
            width: renderWidth,
            height: renderHeight,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: cs,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        // 翻转坐标系以使用 UIKit 左上角原点绘制文本
        ctx.translateBy(x: 0, y: CGFloat(renderHeight))
        ctx.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(ctx)
        drawMiniCard(in: CGRect(x: 0, y: 0, width: renderWidth, height: renderHeight))
        UIGraphicsPopContext()

        return pb
    }

    private func drawMiniCard(in rect: CGRect) {
        let pal = ThemeController.shared.palette
        let player = PlayerEngine.shared
        let cfg = AppConfig.shared

        let topUI = UIColor(pal.bgTop)
        let botUI = UIColor(pal.bgBottom)
        let accentUI = UIColor(pal.accent)
        let primaryUI = UIColor(pal.textPrimary)
        let secondaryUI = UIColor(pal.textSecondary)

        // 1. 渐变背景
        if let ctx = UIGraphicsGetCurrentContext(),
           let grad = CGGradient(
               colorsSpace: CGColorSpaceCreateDeviceRGB(),
               colors: [topUI.cgColor, botUI.cgColor] as CFArray,
               locations: [0.0, 1.0]
           ) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: rect.width, y: rect.height),
                options: []
            )
        }

        // 2. 顶部微光细边
        let borderPath = UIBezierPath(roundedRect: rect.insetBy(dx: 3, dy: 3), cornerRadius: 22)
        accentUI.withAlphaComponent(0.32).setStroke()
        borderPath.lineWidth = 2
        borderPath.stroke()

        // 3. 顶部状态行：圆点 + MIDI 状态 + 速度与模式
        let dotColor = player.playing ? accentUI : secondaryUI
        dotColor.setFill()
        UIBezierPath(ovalIn: CGRect(x: 24, y: 24, width: 12, height: 12)).fill()

        let stateLabel: String
        if player.state == .countdown {
            stateLabel = "倒计时 \(player.countdownSec)s"
        } else if player.playing {
            stateLabel = "MIDI 演奏中"
        } else {
            stateLabel = "MIDI 已就绪"
        }

        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: player.playing ? accentUI : secondaryUI
        ]
        (stateLabel as NSString).draw(at: CGPoint(x: 44, y: 19), withAttributes: badgeAttrs)

        let rightInfo = String(format: "%.2fx · %@", cfg.speed, PlayerEngine.playModeLabel(cfg.playMode))
        let rightStyle = NSMutableParagraphStyle()
        rightStyle.alignment = .right
        let rightAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .medium),
            .foregroundColor: secondaryUI,
            .paragraphStyle: rightStyle
        ]
        (rightInfo as NSString).draw(in: CGRect(x: 200, y: 20, width: rect.width - 224, height: 24), withAttributes: rightAttrs)

        // 4. 曲名（大号清晰显示）
        let title = player.song?.name ?? "未选择曲目（点此返回选歌）"
        let titleStyle = NSMutableParagraphStyle()
        titleStyle.lineBreakMode = .byTruncatingTail
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 27, weight: .bold),
            .foregroundColor: primaryUI,
            .paragraphStyle: titleStyle
        ]
        (title as NSString).draw(in: CGRect(x: 24, y: 64, width: rect.width - 48, height: 38), withAttributes: titleAttrs)

        // 5. 进度条
        let barRect = CGRect(x: 24, y: 126, width: rect.width - 48, height: 10)
        secondaryUI.withAlphaComponent(0.25).setFill()
        UIBezierPath(roundedRect: barRect, cornerRadius: 5).fill()

        let frac = CGFloat(min(max(player.progress, 0), 1))
        let fillW = max(10, barRect.width * frac)
        accentUI.setFill()
        UIBezierPath(roundedRect: CGRect(x: barRect.minX, y: barRect.minY, width: fillW, height: barRect.height), cornerRadius: 5).fill()

        // 6. 时间与操作提示
        let curStr = PlayerEngine.formatMs(player.currentMs)
        let totStr = PlayerEngine.formatMs(player.totalMs)
        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .medium),
            .foregroundColor: secondaryUI
        ]
        ("\(curStr) / \(totStr)" as NSString).draw(at: CGPoint(x: 24, y: 148), withAttributes: timeAttrs)

        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: secondaryUI.withAlphaComponent(0.85),
            .paragraphStyle: rightStyle
        ]
        ("快退/快进 = 上/下一首" as NSString).draw(in: CGRect(x: 200, y: 148, width: rect.width - 224, height: 22), withAttributes: hintAttrs)
    }

    private func makeSampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var fmt: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &fmt
        ) == noErr, let formatDesc = fmt else { return nil }

        let now = CMClockGetTime(CMClockGetHostTimeClock())
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 3),
            presentationTimeStamp: now,
            decodeTimeStamp: .invalid
        )

        var sb: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDesc,
            sampleTiming: &timing,
            sampleBufferOut: &sb
        ) == noErr, let sampleBuffer = sb else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return sampleBuffer
    }
}

// MARK: - AVPictureInPictureControllerDelegate

extension PiPController: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.isActive = true
            self.startRenderLoop()
            self.pushCurrentFrame()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.isActive = false
            self.stopRenderLoop()
        }
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        DispatchQueue.main.async {
            self.isActive = false
            self.statusMessage = "画中画启动失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

extension PiPController: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        DispatchQueue.main.async {
            if playing {
                PlayerEngine.shared.play()
            } else {
                PlayerEngine.shared.pause()
            }
            self.pushCurrentFrame()
        }
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: CMTime(seconds: 1000, preferredTimescale: 600))
    }

    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        !PlayerEngine.shared.playing
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        DispatchQueue.main.async {
            self.pushCurrentFrame()
        }
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            if skipInterval.seconds > 0 {
                PlayerEngine.shared.next(autoPlay: true)
            } else if skipInterval.seconds < 0 {
                PlayerEngine.shared.prev(autoPlay: true)
            }
            self.pushCurrentFrame()
            completionHandler()
        }
    }
}

// MARK: - 隐藏挂载视图（将 AVSampleBufferDisplayLayer 绑定到活跃窗口层级）

struct PiPHostView: UIViewRepresentable {
    func makeUIView(context: Context) -> PiPLayerContainerView {
        let v = PiPLayerContainerView()
        v.attach(layer: PiPController.shared.displayLayer)
        PiPController.shared.attachIfNeeded()
        return v
    }

    func updateUIView(_ uiView: PiPLayerContainerView, context: Context) {}
}

final class PiPLayerContainerView: UIView {
    private var attachedLayer: AVSampleBufferDisplayLayer?

    func attach(layer displayLayer: AVSampleBufferDisplayLayer) {
        if displayLayer.superlayer !== self.layer {
            displayLayer.removeFromSuperlayer()
            self.layer.addSublayer(displayLayer)
        }
        attachedLayer = displayLayer
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attachedLayer?.frame = bounds
    }
}
