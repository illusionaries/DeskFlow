import AppKit
import CoreGraphics
import CoreVideo
import Metal
import MetalKit
import ScreenCaptureKit

@MainActor
final class CaptureManager: NSObject {
    private let device: MTLDevice
    private let scene: SpatialScene
    private var streams: [CGWindowID: SCStream] = [:]
    private var outputs: [CGWindowID: WindowStreamOutput] = [:]
    private let captureQueue = DispatchQueue(label: "com.spatialdesk.capture", qos: .userInteractive)
    private let activeStreamLimit = 16
    private var isRefreshing = false

    init(device: MTLDevice, scene: SpatialScene) {
        self.device = device
        self.scene = scene
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let ownProcessID = getpid()
            let windows = content.windows.filter {
                $0.owningApplication?.processID != ownProcessID &&
                $0.windowLayer == 0 &&
                $0.frame.width >= 100 &&
                $0.frame.height >= 100 &&
                $0.owningApplication != nil
            }
            let descriptors = windows.map {
                WindowDescriptor(
                    id: $0.windowID,
                    title: $0.title?.isEmpty == false ? $0.title! : ($0.owningApplication?.applicationName ?? "Window"),
                    processID: $0.owningApplication?.processID ?? 0,
                    frame: $0.frame
                )
            }
            scene.synchronize(descriptors: descriptors)
            let validIDs = Set(windows.map(\.windowID))
            for id in streams.keys where !validIDs.contains(id) {
                stopStream(id: id)
            }
            for (index, window) in windows.enumerated() {
                if index < activeStreamLimit {
                    if streams[window.windowID] == nil {
                        startStream(for: window)
                    }
                } else {
                    stopStream(id: window.windowID)
                    await captureSnapshot(for: window)
                }
            }
        } catch {
            NSLog("SpatialDesk capture refresh failed: \(error.localizedDescription)")
        }
    }

    func stop() {
        for id in Array(streams.keys) {
            stopStream(id: id)
        }
    }

    private func startStream(for window: SCWindow) {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = streamConfiguration(for: window)
        let id = window.windowID
        let output = WindowStreamOutput(device: device, onTexture: { [weak self] texture in
            Task { @MainActor [weak self] in
                self?.scene.node(with: id)?.texture = texture
            }
        }, onError: { error in
            NSLog("SpatialDesk window stream stopped: \(error.localizedDescription)")
        })
        let stream = SCStream(filter: filter, configuration: configuration, delegate: output)
        do {
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: captureQueue)
            streams[id] = stream
            outputs[id] = output
            Task {
                do {
                    try await stream.startCapture()
                } catch {
                    NSLog("SpatialDesk stream start failed: \(error.localizedDescription)")
                    await MainActor.run { self.stopStream(id: id) }
                }
            }
        } catch {
            NSLog("SpatialDesk could not attach stream output: \(error.localizedDescription)")
        }
    }

    private func stopStream(id: CGWindowID) {
        guard let stream = streams.removeValue(forKey: id) else { return }
        outputs.removeValue(forKey: id)
        Task {
            try? await stream.stopCapture()
        }
    }

    private func streamConfiguration(for window: SCWindow) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        let maximumDimension: CGFloat = 2560
        let scale = min(2, maximumDimension / max(window.frame.width, window.frame.height))
        configuration.width = max(1, Int(window.frame.width * scale))
        configuration.height = max(1, Int(window.frame.height * scale))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.queueDepth = 4
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        return configuration
    }

    private func captureSnapshot(for window: SCWindow) async {
        do {
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: window),
                configuration: streamConfiguration(for: window)
            )
            let texture = try await MTKTextureLoader(device: device).newTexture(cgImage: image, options: [
                .SRGB: true,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue,
                .textureStorageMode: MTLStorageMode.shared.rawValue
            ])
            scene.node(with: window.windowID)?.texture = texture
        } catch {
            NSLog("SpatialDesk snapshot failed: \(error.localizedDescription)")
        }
    }
}
