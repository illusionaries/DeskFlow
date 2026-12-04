import AppKit
import ApplicationServices
import Carbon
import Combine
import Metal
import MetalKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private(set) var screenRecordingGranted = false
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var isSpatialActive = false
    @Published var layout = LayoutKind.curvedArc {
        didSet {
            scene.layout = layout
            scene.applyLayout()
        }
    }
    @Published var reflectionsEnabled = true {
        didSet { renderer?.reflectionsEnabled = reflectionsEnabled }
    }
    @Published var bloomEnabled = true {
        didSet { renderer?.bloomEnabled = bloomEnabled }
    }
    @Published var interactionEnabled = true

    var permissionsGranted: Bool {
        screenRecordingGranted && accessibilityGranted
    }

    private let scene = SpatialScene()
    private let passthrough = EventPassthrough()
    private var renderer: MetalRenderer?
    private var captureManager: CaptureManager?
    private var overlayWindow: NSWindow?
    private var inputView: SpatialInputView?
    private var permissionsWindow: NSWindow?
    private var hotKey: GlobalHotKey?
    private var captureRefreshTimer: Timer?
    private var permissionRefreshTimer: Timer?
    private var transitionIdentifier = 0
    private var lastMouseHit: RayHit?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        refreshPermissions()
        do {
            guard let device = MTLCreateSystemDefaultDevice() else { throw RendererError.metalUnavailable }
            let renderer = try MetalRenderer(device: device, scene: scene)
            self.renderer = renderer
            captureManager = CaptureManager(device: device, scene: scene)
            setupOverlay(device: device, renderer: renderer)
            hotKey = GlobalHotKey { [weak self] in
                self?.toggleSpatialMode()
            }
            startTimers()
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }

        if !permissionsGranted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.showPermissions()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        captureRefreshTimer?.invalidate()
        permissionRefreshTimer?.invalidate()
        captureManager?.stop()
        hotKey = nil
    }

    func toggleSpatialMode() {
        if isSpatialActive {
            leaveSpatialMode()
        } else if permissionsGranted {
            enterSpatialMode()
        } else {
            showPermissions()
        }
    }

    func refreshPermissions() {
        screenRecordingGranted = CGPreflightScreenCaptureAccess()
        accessibilityGranted = AXIsProcessTrusted()
    }

    func requestScreenRecording() {
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        refreshPermissions()
        if !screenRecordingGranted {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshPermissions()
    }

    func showPermissions() {
        if let permissionsWindow {
            permissionsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "SpatialDesk Permissions"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PermissionsView().environmentObject(self))
        window.center()
        permissionsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func enterSpatialMode() {
        guard let overlayWindow, let inputView else { return }
        transitionIdentifier += 1
        isSpatialActive = true
        lastMouseHit = nil
        passthrough.clearFocus()
        renderer?.camera.reset()
        let screenFrame = NSScreen.main?.frame ?? overlayWindow.frame
        scene.activate(screenFrame: screenFrame)
        overlayWindow.setFrame(screenFrame, display: true)
        overlayWindow.ignoresMouseEvents = false
        overlayWindow.orderFrontRegardless()
        overlayWindow.makeKey()
        inputView.isPaused = false
        NSApp.activate(ignoringOtherApps: true)
        overlayWindow.makeKey()
        Task { [weak self] in
            await self?.captureManager?.refresh()
        }
    }

    private func leaveSpatialMode() {
        transitionIdentifier += 1
        let identifier = transitionIdentifier
        isSpatialActive = false
        lastMouseHit = nil
        scene.deactivate()
        passthrough.clearFocus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) { [weak self] in
            guard let self, self.transitionIdentifier == identifier, !self.isSpatialActive else { return }
            self.captureManager?.stop()
            self.inputView?.isPaused = true
            self.overlayWindow?.ignoresMouseEvents = true
            self.overlayWindow?.orderOut(nil)
        }
    }

    private func setupOverlay(device: MTLDevice, renderer: MetalRenderer) {
        let frame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = OverlayWindow(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.level = .screenSaver
        window.backgroundColor = .black
        window.hasShadow = false
        window.isOpaque = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.ignoresMouseEvents = true

        let container = NSView(frame: frame)
        let inputView = SpatialInputView(frame: frame, device: device)
        inputView.delegate = renderer
        inputView.colorPixelFormat = .bgra8Unorm
        inputView.preferredFramesPerSecond = 120
        inputView.isPaused = true
        inputView.enableSetNeedsDisplay = false
        inputView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(inputView)
        NSLayoutConstraint.activate([
            inputView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            inputView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            inputView.topAnchor.constraint(equalTo: container.topAnchor),
            inputView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        let hud = NSHostingView(rootView: SpatialHUDView().environmentObject(self))
        hud.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hud)
        NSLayoutConstraint.activate([
            hud.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            hud.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -22)
        ])
        window.contentView = container
        overlayWindow = window
        self.inputView = inputView
        passthrough.overlayWindow = window
        setupInput(inputView)
    }

    private func setupInput(_ view: SpatialInputView) {
        view.onHover = { [weak self] point in
            guard let self else { return }
            guard let point, let hit = self.hit(at: point) else {
                self.scene.clearHover()
                return
            }
            self.scene.hover(id: hit.node.id, uv: hit.uv)
        }
        view.onLeftDown = { [weak self] point, clickCount in
            guard let self, let hit = self.hit(at: point) else { return }
            self.scene.focus(id: hit.node.id)
            if clickCount >= 2 {
                self.renderer?.camera.fly(to: hit.node)
                return
            }
            self.lastMouseHit = hit
            if self.interactionEnabled {
                self.passthrough.mouseDown(hit, clickCount: clickCount)
            }
        }
        view.onLeftUp = { [weak self] point, clickCount in
            guard let self else { return }
            defer { self.lastMouseHit = nil }
            guard self.interactionEnabled, let hit = self.hit(at: point) ?? self.lastMouseHit else { return }
            self.passthrough.mouseUp(hit, clickCount: clickCount)
        }
        view.onOrbit = { [weak self] x, y in
            self?.renderer?.camera.orbit(deltaX: x, deltaY: y)
        }
        view.onPan = { [weak self] x, y in
            self?.renderer?.camera.pan(deltaX: x, deltaY: y)
        }
        view.onZoom = { [weak self] delta in
            self?.renderer?.camera.zoom(delta: delta)
        }
        view.onScroll = { [weak self] point, event in
            guard let self else { return }
            if self.interactionEnabled, let hit = self.hit(at: point) {
                self.passthrough.scroll(event, hit: hit)
            } else {
                self.renderer?.camera.zoom(delta: Float(event.scrollingDeltaY) * 0.06)
            }
        }
        view.onKey = { [weak self] event, down in
            guard let self, self.interactionEnabled else { return }
            self.passthrough.key(event, down: down)
        }
        view.onEscape = { [weak self] in
            self?.leaveSpatialMode()
        }
    }

    private func hit(at point: CGPoint) -> RayHit? {
        guard let inputView, let ray = Raycaster.ray(at: point, viewSize: inputView.bounds.size, camera: renderer!.camera) else { return nil }
        return Raycaster.hitTest(ray: ray, nodes: scene.nodes)
    }

    private func startTimers() {
        captureRefreshTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isSpatialActive else { return }
                await self.captureManager?.refresh()
            }
        }
        permissionRefreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissions()
            }
        }
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class GlobalHotKey {
    private let handler: () -> Void
    private var hotKeyReference: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    init(handler: @escaping () -> Void) {
        self.handler = handler
        var eventType = EventTypeSpec(
            eventClass: OSType(0x63617262),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return OSStatus(noErr) }
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    hotKey.handler()
                }
                return OSStatus(noErr)
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
        let hotKeyID = EventHotKeyID(signature: OSType(0x53444B31), id: 1)
        RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyReference
        )
    }

    deinit {
        if let hotKeyReference {
            UnregisterEventHotKey(hotKeyReference)
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
    }
}
