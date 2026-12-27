// Test-only screen capture. Only these two processes may appear in either
// stream. Only one stream includes the actual WindowServer cursor.
import AppKit
import ScreenCaptureKit

final class Sensor: NSObject, SCStreamOutput, SCStreamDelegate {
    let w: Int
    let h: Int
    var latest: Data?
    var frames = 0
    var failed = false
    init(_ rect: CGRect) {
        w = Int(rect.width)
        h = Int(rect.height)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.failed = true }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let image = sampleBuffer.imageBuffer, CVPixelBufferGetWidth(image) == w,
              CVPixelBufferGetHeight(image) == h,
              CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA
        else { return }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(image) else { return }
        let stride = CVPixelBufferGetBytesPerRow(image)
        var data = Data(count: w * h * 4)
        data.withUnsafeMutableBytes { buffer in
            for row in 0..<h {
                memcpy(buffer.baseAddress! + 4 * w * row, start + stride * row, w * 4)
            }
        }
        latest = data
        frames += 1
    }
}

@MainActor final class RealCapture {
    private let region: CGRect
    private let directory: URL
    private let front: Sensor
    private let clean: Sensor
    private var streams: [SCStream] = []
    private var initial: Data?
    private var stage: Data?
    private var lastFrameCounts = (0, 0)
    private var samples = [(Double, Data)]()
    private var savedFront = 0
    private var recording = false
    var ready: Bool { streams.count == 2 && front.frames > 0 && clean.frames > 0 && !front.failed && !clean.failed }

    init(_ region: CGRect, directory: String) {
        self.region = region
        self.directory = URL(fileURLWithPath: directory)
        front = Sensor(region)
        clean = Sensor(region)
    }

    func start(host: pid_t) async throws {
        guard CGPreflightScreenCaptureAccess() else { throw CocoaError(.fileReadNoPermission) }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        let ids = [getpid(): "local.dogcursor.balllab.WhiteBoard", host: "local.dogcursor.balllab.DoudouBallLab"]
        let apps = content.applications.filter { ids[$0.processID] == $0.bundleIdentifier }
        tell("FILTER \(apps.count) controlled apps")
        guard apps.count == 2, let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() })
        else { throw CocoaError(.fileReadNoSuchFile) }
        let filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
        if #available(macOS 14.2, *) { filter.includeMenuBar = false }
        for (receiver, cursor) in [(front, true), (clean, false)] {
            let config = SCStreamConfiguration()
            config.showsCursor = cursor
            config.capturesAudio = false
            config.ignoreShadowsDisplay = true
            config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.colorSpaceName = CGColorSpace.sRGB
            config.sourceRect = region
            config.width = Int(region.width)
            config.height = Int(region.height)
            config.queueDepth = 3
            let stream = SCStream(filter: filter, configuration: config, delegate: receiver)
            try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: .main)
            try await stream.startCapture()
            tell("ACTIVE cursor=\(cursor)")
            streams.append(stream)
        }
    }

    func detectStage() {
        if recording, front.frames != savedFront, let frame = front.latest, samples.count < 270 {
            samples.append((CACurrentMediaTime(), frame))
            savedFront = front.frames
        }
        guard let initial, stage == nil, let latest = front.latest, initial != latest else { return }
        stage = latest
    }

    func snapshot(_ name: String) throws {
        guard ready, let a = front.latest, let b = clean.latest else { throw CocoaError(.fileReadUnknown) }
        func write(_ frame: Data, _ name: String) throws {
            try frame.write(to: directory.appendingPathComponent(name + ".bgra"), options: .atomic)
        }
        if name == "before" {
            initial = a
            samples = [(CACurrentMediaTime(), a)]
            recording = true
        }
        if name == "during", let stage { try write(stage, "staged") }
        if name == "during" || name == "after" {
            guard front.frames > lastFrameCounts.0, clean.frames > lastFrameCounts.1 else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        try write(a, name)
        try write(b, name + "-clean")
        if name == "after" {
            recording = false
            samples.append((CACurrentMediaTime(), a))
        }
        lastFrameCounts = (front.frames, clean.frames)
        tell("PAIR \(name) cursor=true/\(front.frames) cursor=false/\(clean.frames)")
    }

    func stop() async {
        for stream in streams { try? await stream.stopCapture() }
        streams.removeAll()
        guard !recording, let first = samples.first, samples.count > 2 else { return }
        let frames = directory.appendingPathComponent("frames.raw")
        FileManager.default.createFile(atPath: frames.path, contents: nil)
        do {
            let stream = try FileHandle(forWritingTo: frames)
            for (_, frame) in samples { try stream.write(contentsOf: frame) }
            try stream.close()
            try JSONEncoder().encode(samples.map { $0.0 - first.0 })
                .write(to: directory.appendingPathComponent("times.json"))
        } catch { tell("Video export skipped") }
    }
}
