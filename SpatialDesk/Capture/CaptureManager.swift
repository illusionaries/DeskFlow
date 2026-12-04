import AppKit
import ApplicationServices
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
    private var knownVisibleWindowIDs: Set<CGWindowID> = []
    private var suppressedWindowIDs: Set<CGWindowID> = []

    init(device: MTLDevice, scene: SpatialScene) {
        self.device = device
        self.scene = scene
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            let ownProcessID = getpid()
            let runningApplications = Dictionary(
                uniqueKeysWithValues: NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) }
            )
            let canInspectWindows = AXIsProcessTrusted()
            let visibleSpaceIdentifiers = WindowSpaces.visibleIdentifiers()
            let windowTags = WindowSpaces.tags(for: content.windows.map(\.windowID))
            let fullScreenSizes = content.displays.map(\.frame.size) + NSScreen.screens.map(\.visibleFrame.size)
            let availableWindowIDs = Set(content.windows.map(\.windowID))
            knownVisibleWindowIDs.formIntersection(availableWindowIDs)
            suppressedWindowIDs.formIntersection(availableWindowIDs)
            for window in content.windows {
                if window.isOnScreen {
                    knownVisibleWindowIDs.insert(window.windowID)
                    suppressedWindowIDs.remove(window.windowID)
                    continue
                }
                let tags = windowTags[window.windowID] ?? 0
                let minimizedTag: UInt64 = 1 << 60
                let hiddenTag: UInt64 = 1 << 39
                let isInvisibleOnVisibleSpace = !Set(WindowSpaces.identifiers(for: window.windowID))
                    .intersection(visibleSpaceIdentifiers).isEmpty
                if tags & (minimizedTag | hiddenTag) != 0 || isInvisibleOnVisibleSpace {
                    suppressedWindowIDs.insert(window.windowID)
                }
            }
            let windows = content.windows.filter { window in
                guard let application = window.owningApplication,
                      application.processID != ownProcessID,
                      runningApplications[application.processID]?.isHidden == false,
                      window.windowLayer == 0,
                      window.frame.width >= 100,
                      window.frame.height >= 100 else { return false }
                if suppressedWindowIDs.contains(window.windowID) {
                    return false
                }
                let tags = windowTags[window.windowID] ?? 0
                let minimizedTag: UInt64 = 1 << 60
                let hiddenTag: UInt64 = 1 << 39
                if tags & (minimizedTag | hiddenTag) != 0 {
                    return false
                }
                if window.isOnScreen || window.isActive {
                    return true
                }
                let fillsDisplay = fullScreenSizes.contains { size in
                    abs(window.frame.width - size.width) < 2 &&
                    abs(window.frame.height - size.height) < 2
                }
                let spaceIdentifiers = WindowSpaces.identifiers(for: window.windowID)
                if !Set(spaceIdentifiers).intersection(visibleSpaceIdentifiers).isEmpty {
                    return false
                }
                if fillsDisplay || knownVisibleWindowIDs.contains(window.windowID) {
                    return true
                }
                if canInspectWindows {
                    return WindowActivator.windowExists(
                        title: window.title ?? "",
                        processID: application.processID,
                        frame: window.frame
                    )
                }
                return false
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
            for node in scene.nodes {
                let signature = "\(node.processID):\(node.title)"
                guard node.labelSignature != signature else { continue }
                let icon = NSRunningApplication(processIdentifier: node.processID)?.icon
                node.labelTexture = WindowLabelTexture.make(device: device, title: node.title, icon: icon)
                node.labelSignature = signature
            }
            let validIDs = Set(windows.map(\.windowID))
            for id in streams.keys where !validIDs.contains(id) {
                stopStream(id: id)
            }
            let liveStreamWindowIDs = Set(windows.filter { window in
                window.isOnScreen || WindowSpaces.contains(window.windowID) || fullScreenSizes.contains { size in
                    abs(window.frame.width - size.width) < 2 &&
                    abs(window.frame.height - size.height) < 2
                }
            }.prefix(activeStreamLimit).map(\.windowID))
            for window in windows {
                if liveStreamWindowIDs.contains(window.windowID) {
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
