import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import QuartzCore
import Vision

@MainActor
final class HandGestureController {
    var onEvent: ((GestureEvent) -> Void)?
    var onStatus: ((String) -> Void)?

    private let engine = CameraGestureEngine()

    init() {
        engine.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.onEvent?(event)
            }
        }
        engine.onStatus = { [weak self] status in
            Task { @MainActor [weak self] in
                self?.onStatus?(status)
            }
        }
    }

    func start() {
        engine.start()
    }

    func stop() {
        engine.stop()
    }

    func setSpatialActive(_ active: Bool) {
        engine.setSpatialActive(active)
    }
}

private final class CameraGestureEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onEvent: ((GestureEvent) -> Void)?
    var onStatus: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.spatialdesk.gestures.camera", qos: .userInteractive)
    private let videoOutput = AVCaptureVideoDataOutput()
    private var classifier: MLXHandClassifier?
    private var stateMachine = GestureStateMachine()
    private var configured = false
    private var lastFrameTime = CFTimeInterval(0)
    private var lastHandTime = CFTimeInterval(0)
    private var lastErrorTime = CFTimeInterval(0)
    private var lastStatus = ""

    func start() {
        sessionQueue.async { [self] in
            guard !session.isRunning else { return }
            guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
                publishStatus("Camera permission required")
                return
            }
            do {
                if !configured {
                    try configureSession()
                    configured = true
                }
                if classifier == nil {
                    classifier = try MLXHandClassifier()
                }
                stateMachine.reset()
                session.startRunning()
                publishStatus("Searching for a hand · MLX GPU")
            } catch {
                NSLog("SpatialDesk gesture capture failed: \(error.localizedDescription)")
                publishStatus("Gesture camera unavailable")
            }
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            if session.isRunning {
                session.stopRunning()
            }
            stateMachine.reset()
        }
    }

    func setSpatialActive(_ active: Bool) {
        sessionQueue.async { [self] in
            stateMachine.setSpatialActive(active, timestamp: CACurrentMediaTime())
            publishStatus(active ? "Swipe left or right" : "Raise an open palm to enter")
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        autoreleasepool {
            let now = CACurrentMediaTime()
            guard now - lastFrameTime >= 1.0 / 20.0 else { return }
            lastFrameTime = now
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer), let classifier else { return }
            do {
                let request = VNDetectHumanHandPoseRequest()
                request.maximumHandCount = 1
                let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
                try handler.perform([request])
                let observation = try request.results?.first.flatMap {
                    try makeObservation(from: $0, timestamp: now, classifier: classifier)
                }
                if observation != nil {
                    lastHandTime = now
                } else if now - lastHandTime < 0.28 {
                    return
                } else {
                    _ = stateMachine.process(nil)
                }
                if let event = stateMachine.process(observation) {
                    handle(event)
                } else {
                    publishTrackingStatus(observation)
                }
            } catch {
                if now - lastErrorTime > 2 {
                    NSLog("SpatialDesk hand recognition failed: \(error.localizedDescription)")
                    publishStatus("Hand recognition paused")
                    lastErrorTime = now
                }
            }
        }
    }

    private func configureSession() throws {
        enum CameraError: LocalizedError {
            case unavailable
            case inputFailed
            case outputFailed

            var errorDescription: String? {
                switch self {
                case .unavailable: "No video camera is available."
                case .inputFailed: "The camera input could not be attached."
                case .outputFailed: "The camera output could not be attached."
                }
            }
        }

        guard let camera = AVCaptureDevice.default(for: .video) else { throw CameraError.unavailable }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .vga640x480
        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else { throw CameraError.inputFailed }
        session.addInput(input)
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        videoOutput.setSampleBufferDelegate(self, queue: sessionQueue)
        guard session.canAddOutput(videoOutput) else { throw CameraError.outputFailed }
        session.addOutput(videoOutput)
        if let connection = videoOutput.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }

    private func makeObservation(
        from observation: VNHumanHandPoseObservation,
        timestamp: CFTimeInterval,
        classifier: MLXHandClassifier
    ) throws -> HandObservation? {
        let jointNames: [VNHumanHandPoseObservation.JointName] = [
            .wrist,
            .thumbCMC, .thumbMP, .thumbIP, .thumbTip,
            .indexMCP, .indexPIP, .indexDIP, .indexTip,
            .middleMCP, .middlePIP, .middleDIP, .middleTip,
            .ringMCP, .ringPIP, .ringDIP, .ringTip,
            .littleMCP, .littlePIP, .littleDIP, .littleTip
        ]
        let points = try jointNames.map { try observation.recognizedPoint($0) }
        guard points.allSatisfy({ $0.confidence >= 0.25 }) else { return nil }
        let locations = points.map(\.location)
        let wrist = locations[0]
        let middleMCP = locations[9]
        let handScale = distance(wrist, middleMCP)
        guard handScale > 0.025 else { return nil }

        let mcpIndices = [5, 9, 13, 17]
        let tipIndices = [8, 12, 16, 20]
        var extensions: [CGFloat] = []
        var alignments: [CGFloat] = []
        for (mcpIndex, tipIndex) in zip(mcpIndices, tipIndices) {
            let mcp = locations[mcpIndex]
            let tip = locations[tipIndex]
            let extensionRatio = distance(tip, wrist) / max(distance(mcp, wrist), 0.001)
            extensions.append((extensionRatio - 1.35) / 0.65)
            alignments.append(alignment(tip - mcp, mcp - wrist))
        }

        let thumbRatio = distance(locations[4], wrist) / handScale
        let fingersUp = tipIndices.reduce(CGFloat(0)) { $0 + locations[$1].y - wrist.y } / (4 * handScale)
        let spread = zip(tipIndices, tipIndices.dropFirst()).reduce(CGFloat(0)) {
            $0 + distance(locations[$1.0], locations[$1.1])
        } / (3 * handScale)
        let center = locations.reduce(CGPoint.zero) { $0 + $1 } / CGFloat(locations.count)
        let features = (extensions + alignments + [
            (thumbRatio - 1.2) / 0.7,
            fingersUp / 2.5,
            spread / 1.2,
            center.y * 2 - 1,
            center.x * 2 - 1,
            handScale * 4
        ]).map(Float.init)
        return HandObservation(center: center, probabilities: try classifier.classify(features: features), timestamp: timestamp)
    }

    private func handle(_ event: GestureEvent) {
        switch event {
        case .enter:
            publishStatus("Raised palm detected")
        case .swipe(let direction):
            publishStatus(direction > 0 ? "Window left · Select right" : "Window right · Select left")
        case .select:
            publishStatus("Fist detected · Select window")
        }
        onEvent?(event)
    }

    private func publishTrackingStatus(_ observation: HandObservation?) {
        guard let observation else {
            publishStatus("Searching for a hand · MLX GPU")
            return
        }
        if stateMachine.isSpatialActive {
            if observation.probabilities.fist > 0.72 {
                publishStatus("Hold fist to select")
            } else {
                publishStatus(observation.probabilities.usablePalm > 0.72 ? "Swipe to browse · Fist to select" : "Show an open palm or fist")
            }
        } else {
            publishStatus(observation.probabilities.raisedPalm > 0.58 ? "Hold to enter Cover Flow" : "Raise an open palm to enter")
        }
    }

    private func publishStatus(_ status: String) {
        guard status != lastStatus else { return }
        lastStatus = status
        onStatus?(status)
    }
}

private func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
    hypot(lhs.x - rhs.x, lhs.y - rhs.y)
}

private func alignment(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
    let denominator = max(hypot(lhs.x, lhs.y) * hypot(rhs.x, rhs.y), 0.0001)
    return (lhs.x * rhs.x + lhs.y * rhs.y) / denominator
}

private func + (lhs: CGPoint, rhs: CGPoint) -> CGPoint {
    CGPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
}

private func - (lhs: CGPoint, rhs: CGPoint) -> CGPoint {
    CGPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
}

private func / (lhs: CGPoint, rhs: CGFloat) -> CGPoint {
    CGPoint(x: lhs.x / rhs, y: lhs.y / rhs)
}
