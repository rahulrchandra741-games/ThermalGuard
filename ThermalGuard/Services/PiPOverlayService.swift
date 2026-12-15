import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import Foundation
import UIKit

/// Renders a crisp Apple-style floating thermal & battery pill inside Picture-in-Picture
/// using dirty-checked rendering and a minimal in-memory silent audio loop to preserve battery.
@MainActor
final class PiPOverlayService: NSObject, ObservableObject {
    @Published private(set) var isSupported: Bool = AVPictureInPictureController.isPictureInPictureSupported()
    @Published private(set) var isPiPActive: Bool = false
    @Published private(set) var isKeepAliveRunning: Bool = false
    @Published private(set) var lastError: String?

    let displayLayer = AVSampleBufferDisplayLayer()

    private var pipController: AVPictureInPictureController?
    private var audioPlayer: AVAudioPlayer?
    private var lastRenderedSignature: RenderSignature?
    private var lastLevel: AppThermalLevel = .normal
    private var lastBattery = BatterySnapshot(levelPercent: 100, isCharging: false, isFull: false)
    private var sessionStart: Date?
    private var shouldKeepBackgroundAlive: Bool = false
    private let renderSize = CGSize(width: 340, height: 112)

    private struct RenderSignature: Equatable {
        let level: AppThermalLevel
        let batteryPercent: Int
        let isCharging: Bool
        let elapsedMinutes: Int
    }

    override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.clear.cgColor
        setupPiPIfNeeded()
    }

    func setupPiPIfNeeded() {
        guard AVPictureInPictureController.isPictureInPictureSupported(), pipController == nil else {
            return
        }
        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: contentSource)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.requiresLinearPlayback = true
        pipController = controller
        renderFrameIfNeeded(force: true)
    }

    func startGamingOverlay(sessionStart: Date, showPiP: Bool) {
        lastError = nil
        self.sessionStart = sessionStart
        shouldKeepBackgroundAlive = true
        setupPiPIfNeeded()
        startSilentKeepAliveIfNeeded()
        setFloatingPiPEnabled(showPiP)
    }

    func setFloatingPiPEnabled(_ enabled: Bool) {
        pipController?.canStartPictureInPictureAutomaticallyFromInline = enabled
        renderFrameIfNeeded(force: true)
        pipController?.invalidatePlaybackState()

        if enabled {
            if let pipController, !pipController.isPictureInPictureActive {
                pipController.startPictureInPicture()
            }
        } else {
            if let pipController, pipController.isPictureInPictureActive {
                pipController.stopPictureInPicture()
            }
        }
    }

    func stopGamingOverlay() {
        shouldKeepBackgroundAlive = false
        pipController?.canStartPictureInPictureAutomaticallyFromInline = false
        if let pipController, pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        }
        stopSilentKeepAlive()
        sessionStart = nil
        renderFrameIfNeeded(force: true)
        pipController?.invalidatePlaybackState()
    }

    func updateContent(level: AppThermalLevel, battery: BatterySnapshot, sessionStart: Date?) {
        lastLevel = level
        lastBattery = battery
        if let sessionStart {
            self.sessionStart = sessionStart
        }
        renderFrameIfNeeded(force: false)
    }

    // MARK: - Low-Overhead Silent Audio Keep-Alive (.mixWithOthers)

    private func startSilentKeepAliveIfNeeded() {
        guard audioPlayer == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let wavData = Self.makeSilentWavData(durationSeconds: 1, sampleRate: 8_000)
            let player = try AVAudioPlayer(data: wavData, fileTypeHint: AVFileType.wav.rawValue)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            player.play()

            audioPlayer = player
            isKeepAliveRunning = true
        } catch {
            lastError = "Audio session error: \(error.localizedDescription)"
            isKeepAliveRunning = false
        }
    }

    private func stopSilentKeepAlive() {
        audioPlayer?.stop()
        audioPlayer = nil
        isKeepAliveRunning = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func makeSilentWavData(durationSeconds: Int, sampleRate: UInt32) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(durationSeconds) * byteRate
        let chunkSize = 36 + dataSize

        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.appendLittleEndian(chunkSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.appendLittleEndian(UInt32(16))
        data.appendLittleEndian(UInt16(1))
        data.appendLittleEndian(numChannels)
        data.appendLittleEndian(sampleRate)
        data.appendLittleEndian(byteRate)
        data.appendLittleEndian(blockAlign)
        data.appendLittleEndian(bitsPerSample)
        data.append(contentsOf: "data".utf8)
        data.appendLittleEndian(dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }

    // MARK: - Dirty-Checked Sample Buffer Rendering

    private func renderFrameIfNeeded(force: Bool) {
        let elapsedMin: Int
        if let start = sessionStart {
            elapsedMin = max(0, Int(Date().timeIntervalSince(start) / 60))
        } else {
            elapsedMin = -1
        }

        let signature = RenderSignature(
            level: lastLevel,
            batteryPercent: lastBattery.levelPercent,
            isCharging: lastBattery.isCharging,
            elapsedMinutes: elapsedMin
        )

        if !force, signature == lastRenderedSignature {
            return
        }
        lastRenderedSignature = signature

        guard let pixelBuffer = makePixelBuffer(
            level: lastLevel,
            battery: lastBattery,
            elapsedMinutes: elapsedMin
        ), let sampleBuffer = makeSampleBuffer(from: pixelBuffer) else {
            return
        }

        if #available(iOS 17.0, *) {
            if displayLayer.sampleBufferRenderer.status == .failed {
                displayLayer.sampleBufferRenderer.flush()
            }
            displayLayer.sampleBufferRenderer.enqueue(sampleBuffer)
        } else {
            if displayLayer.status == .failed {
                displayLayer.flush()
            }
            displayLayer.enqueue(sampleBuffer)
        }
    }

    private func makePixelBuffer(
        level: AppThermalLevel,
        battery: BatterySnapshot,
        elapsedMinutes: Int
    ) -> CVPixelBuffer? {
        let width = Int(renderSize.width)
        let height = Int(renderSize.height)

        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]

        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBuffer
        )

        guard status == kCVReturnSuccess, let buffer = pixelBuffer else {
            return nil
        }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else {
            return nil
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(context)
        drawApplePill(
            in: CGRect(origin: .zero, size: renderSize),
            level: level,
            battery: battery,
            elapsedMinutes: elapsedMinutes
        )
        UIGraphicsPopContext()

        return buffer
    }

    private func drawApplePill(
        in rect: CGRect,
        level: AppThermalLevel,
        battery: BatterySnapshot,
        elapsedMinutes: Int
    ) {
        let accent: UIColor
        switch level {
        case .normal: accent = UIColor.systemGreen
        case .warm: accent = UIColor.systemOrange
        case .critical: accent = UIColor.systemRed
        }

        UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0).setFill()
        UIRectFill(rect)

        let cardRect = rect.insetBy(dx: 6, dy: 6)
        let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 24)
        UIColor(red: 0.12, green: 0.13, blue: 0.17, alpha: 1.0).setFill()
        cardPath.fill()

        accent.withAlphaComponent(0.55).setStroke()
        cardPath.lineWidth = 2.0
        cardPath.stroke()

        // Left glowing badge ring
        let ringRect = CGRect(x: 22, y: (rect.height - 46) / 2, width: 46, height: 46)
        accent.withAlphaComponent(0.18).setFill()
        UIBezierPath(ovalIn: ringRect).fill()
        accent.setStroke()
        let ringStroke = UIBezierPath(ovalIn: ringRect.insetBy(dx: 2, dy: 2))
        ringStroke.lineWidth = 3.0
        ringStroke.stroke()

        let dotRect = ringRect.insetBy(dx: 15, dy: 15)
        accent.setFill()
        UIBezierPath(ovalIn: dotRect).fill()

        // Thermal Title
        let titleFont = roundedFont(size: 21, weight: .bold)
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: UIColor.white
        ]
        (level.title.uppercased() as NSString).draw(at: CGPoint(x: 82, y: 22), withAttributes: titleAttrs)

        // Elapsed Session Pill (top right)
        if elapsedMinutes >= 0 {
            let timerText = "\(elapsedMinutes)m"
            let timerAttrs: [NSAttributedString.Key: Any] = [
                .font: roundedFont(size: 13, weight: .semibold),
                .foregroundColor: UIColor(white: 0.85, alpha: 1.0)
            ]
            let timerSize = (timerText as NSString).size(withAttributes: timerAttrs)
            let pillRect = CGRect(
                x: rect.width - timerSize.width - 36,
                y: 23,
                width: timerSize.width + 16,
                height: 22
            )
            UIColor.white.withAlphaComponent(0.10).setFill()
            UIBezierPath(roundedRect: pillRect, cornerRadius: 11).fill()
            (timerText as NSString).draw(at: CGPoint(x: pillRect.minX + 8, y: pillRect.minY + 3), withAttributes: timerAttrs)
        }

        // Bottom Battery + Charging line + Mini Bar
        let bolt = battery.isCharging ? "⚡ " : ""
        let subtitle = "\(bolt)\(battery.displayText) • \(battery.chargingLabel)"
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: 14, weight: .medium),
            .foregroundColor: battery.isCharging && level >= .warm ? UIColor.systemOrange : UIColor(white: 0.78, alpha: 1.0)
        ]
        (subtitle as NSString).draw(at: CGPoint(x: 82, y: 51), withAttributes: subAttrs)

        // Mini segmented thermal bar at bottom right
        let barY: CGFloat = 78
        let barStartX: CGFloat = 82
        let segmentWidth: CGFloat = 68
        let colors: [UIColor] = [.systemGreen, .systemOrange, .systemRed]
        for idx in 0..<3 {
            let segRect = CGRect(x: barStartX + CGFloat(idx) * (segmentWidth + 6), y: barY, width: segmentWidth, height: 6)
            let isLit = idx <= level.severity
            (isLit ? colors[idx] : UIColor.white.withAlphaComponent(0.14)).setFill()
            UIBezierPath(roundedRect: segRect, cornerRadius: 3).fill()
        }
    }

    private func roundedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let desc = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: desc, size: size)
        }
        return base
    }

    private func makeSampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var formatDesc: CMVideoFormatDescription?
        let descStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDesc
        )
        guard descStatus == noErr, let formatDesc else {
            return nil
        }

        let now = CMClockGetTime(CMClockGetHostTimeClock())
        var timing = CMSampleTimingInfo(
            duration: CMTime(seconds: 2, preferredTimescale: 600),
            presentationTimeStamp: now,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let sampleStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDesc,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr, let sampleBuffer else {
            return nil
        }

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

extension PiPOverlayService: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isPiPActive = true
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isPiPActive = true
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isPiPActive = false
            if !self.shouldKeepBackgroundAlive {
                self.stopSilentKeepAlive()
            }
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.isPiPActive = false
            self.lastError = error.localizedDescription
        }
    }
}

extension PiPOverlayService: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        Task { @MainActor in
            if !playing {
                self.stopSilentKeepAlive()
            } else {
                self.startSilentKeepAliveIfNeeded()
            }
            pictureInPictureController.invalidatePlaybackState()
        }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
        Task { @MainActor in
            self.renderFrameIfNeeded(force: true)
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) {
            append(contentsOf: $0)
        }
    }
}
