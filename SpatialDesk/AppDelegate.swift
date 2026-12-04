import AppKit
import ApplicationServices
import AVFoundation
import Carbon
import Combine
import Metal
import MetalKit
import QuartzCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private(set) var screenRecordingGranted = false
    @Published private(set) var isSpatialActive = false
    @Published private(set) var hotKeyDisplay = "Option–Space"
    @Published private(set) var cameraGranted = false
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var gestureStatus = "Off"
    @Published var gesturesEnabled = UserDefaults.standard.object(forKey: "gesturesEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(gesturesEnabled, forKey: "gesturesEnabled")
            if gesturesEnabled {
                requestCamera()
            } else {
                gestureController?.stop()
                gestureStatus = "Off"
            }
        }
    }
    @Published var reflectionsEnabled = true {
        didSet { renderer?.reflectionsEnabled = reflectionsEnabled }
    }
    @Published var bloomEnabled = true {
        didSet { renderer?.bloomEnabled = bloomEnabled }
    }

    var permissionsGranted: Bool {
        screenRecordingGranted && accessibilityGranted
    }

    private let scene = SpatialScene()
    private var renderer: MetalRenderer?
    private var captureManager: CaptureManager?
    private var overlayWindow: NSWindow?
    private var inputView: SpatialInputView?
    private var permissionsWindow: NSWindow?
    private var hotKey: GlobalHotKey?
    private var gestureController: HandGestureController?
    private var captureRefreshTimer: Timer?
    private var permissionRefreshTimer: Timer?
    private var transitionIdentifier = 0
    private var lastCoverFlowScroll = CFTimeInterval(0)
    private var lastHotKeyActivation = CFTimeInterval(0)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        refreshPermissions()
        do {
            guard let device = MTLCreateSystemDefaultDevice() else { throw RendererError.metalUnavailable }
            let renderer = try MetalRenderer(device: device, scene: scene)
            self.renderer = renderer
            captureManager = CaptureManager(device: device, scene: scene)
            setupOverlay(device: device, renderer: renderer)
            let hotKey = GlobalHotKey { [weak self] in
                self?.handleHotKey()
            }
            self.hotKey = hotKey
            hotKeyDisplay = hotKey.displayShortcut
            let gestureController = HandGestureController()
            gestureController.onEvent = { [weak self] event in
                self?.handleGesture(event)
            }
            gestureController.onStatus = { [weak self] status in
                self?.gestureStatus = status
            }
            self.gestureController = gestureController
            if gesturesEnabled {
                requestCamera()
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
        gestureController?.stop()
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
        cameraGranted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        accessibilityGranted = AXIsProcessTrusted()
        if gesturesEnabled, cameraGranted {
            gestureController?.start()
        }
    }

    func requestCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraGranted = true
            gestureController?.start()
        case .notDetermined:
            gestureStatus = "Requesting camera access…"
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.cameraGranted = granted
                    if granted, self.gesturesEnabled {
                        self.gestureController?.start()
                    } else {
                        self.gestureStatus = "Camera permission required"
                    }
                }
            }
        default:
            cameraGranted = false
            gestureStatus = "Camera permission required"
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
        }
    }

    func requestAccessibility() {
        accessibilityGranted = AXIsProcessTrustedWithOptions([
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as CFString: true
        ] as CFDictionary)
        if !accessibilityGranted {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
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

    func showPermissions() {
        if let permissionsWindow {
            permissionsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 550),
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
        gestureController?.setSpatialActive(true)
        renderer?.resetFloor()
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

    private func leaveSpatialMode(selecting node: SpatialWindowNode? = nil) {
        transitionIdentifier += 1
        let identifier = transitionIdentifier
        isSpatialActive = false
        gestureController?.setSpatialActive(false)
        if let node {
            renderer?.lowerFloorForExit()
            renderer?.camera.faceFront()
            scene.prepareForActivation(
                id: node.id,
                screenFrame: overlayWindow?.frame ?? NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            )
        } else {
            scene.deactivate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) { [weak self] in
            guard let self, self.transitionIdentifier == identifier, !self.isSpatialActive else { return }
            if node != nil {
                self.scene.deactivate()
            }
            self.captureManager?.stop()
            self.inputView?.isPaused = true
            self.overlayWindow?.ignoresMouseEvents = true
            self.overlayWindow?.orderOut(nil)
        }
    }

    private func switchToWindow(_ node: SpatialWindowNode) {
        scene.focus(id: node.id)
        leaveSpatialMode(selecting: node)
        WindowActivator.activate(node)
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
        view.onLeftDown = { [weak self] point in
            guard let self, let hit = self.hit(at: point) else { return }
            self.switchToWindow(hit.node)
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
        view.onCycle = { [weak self] delta in
            guard let self, abs(delta) > 0.1 else { return }
            let now = CACurrentMediaTime()
            guard now - self.lastCoverFlowScroll > 0.16 else { return }
            self.lastCoverFlowScroll = now
            self.scene.selectNext(direction: delta > 0 ? 1 : -1)
        }
        view.onMoveSelection = { [weak self] direction in
            self?.scene.selectNext(direction: direction)
        }
        view.onActivateSelection = { [weak self] in
            guard let self, let node = self.scene.selectedNode else { return }
            self.switchToWindow(node)
        }
        view.onEscape = { [weak self] in
            self?.leaveSpatialMode()
        }
    }

    private func hit(at point: CGPoint) -> RayHit? {
        guard let inputView, let ray = Raycaster.ray(at: point, viewSize: inputView.bounds.size, camera: renderer!.camera) else { return nil }
        return Raycaster.hitTest(ray: ray, nodes: scene.nodes)
    }

    private func handleGesture(_ event: GestureEvent) {
        switch event {
        case .enter:
            guard !isSpatialActive else { return }
            toggleSpatialMode()
        case .swipe(let direction):
            guard isSpatialActive else { return }
            scene.selectNext(direction: direction)
        case .select:
            guard isSpatialActive, let node = scene.selectedNode else { return }
            switchToWindow(node)
        }
    }

    private func handleHotKey() {
        let now = CACurrentMediaTime()
        guard now - lastHotKeyActivation > 0.35 else { return }
        lastHotKeyActivation = now
        toggleSpatialMode()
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
    private var hotKeyReferences: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private var eventMonitors: [Any] = []
    private(set) var displayShortcut = "Option–Space"

    init(handler: @escaping () -> Void) {
        self.handler = handler
        var eventType = EventTypeSpec(
            eventClass: OSType(0x63617262),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return OSStatus(noErr) }
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                hotKey.handle(source: "Carbon")
                return OSStatus(noErr)
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
        if handlerStatus != noErr {
            NSLog("SpatialDesk hotkey handler registration failed: \(handlerStatus)")
        }
        let primaryStatus = register(modifiers: UInt32(optionKey), id: 1)
        let fallbackStatus = register(modifiers: UInt32(optionKey | controlKey), id: 2)
        if primaryStatus != noErr {
            displayShortcut = "Control–Option–Space"
            NSLog("SpatialDesk Option-Space registration failed: \(primaryStatus)")
        }
        if fallbackStatus != noErr {
            NSLog("SpatialDesk Control-Option-Space registration failed: \(fallbackStatus)")
        }
        installEventMonitors()
    }

    deinit {
        hotKeyReferences.forEach { UnregisterEventHotKey($0) }
        eventMonitors.forEach(NSEvent.removeMonitor)
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
    }

    private func installEventMonitors() {
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, Self.matchesHotKey(event) else { return }
            self.handle(source: "NSEvent global")
        }) {
            eventMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, Self.matchesHotKey(event) else { return event }
            self.handle(source: "NSEvent local")
            return nil
        }) {
            eventMonitors.append(monitor)
        }
    }

    private func handle(source: String) {
        DispatchQueue.main.async { [self] in
            NSLog("SpatialDesk hotkey received via \(source)")
            handler()
        }
    }

    private static func matchesHotKey(_ event: NSEvent) -> Bool {
        guard event.keyCode == 49, !event.isARepeat else { return false }
        let modifiers = event.modifierFlags.intersection([.option, .control, .command, .shift])
        return modifiers == [.option] || modifiers == [.option, .control]
    }

    private func register(modifiers: UInt32, id: UInt32) -> OSStatus {
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            modifiers,
            EventHotKeyID(signature: OSType(0x53444B31), id: id),
            GetApplicationEventTarget(),
            0,
            &reference
        )
        if status == noErr, let reference {
            hotKeyReferences.append(reference)
        }
        return status
    }
}
