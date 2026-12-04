import CoreGraphics
import Foundation
import QuartzCore
import simd

final class SpatialScene {
    private(set) var nodes: [SpatialWindowNode] = []
    private var nodesByID: [CGWindowID: SpatialWindowNode] = [:]
    private var selectedIndex = 0
    private var isActive = false
    private(set) var focusedWindowID: CGWindowID?
    private var screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private var lastUpdate = CACurrentMediaTime()

    var selectedNode: SpatialWindowNode? {
        guard nodes.indices.contains(selectedIndex) else { return nil }
        return nodes[selectedIndex]
    }

    func synchronize(descriptors: [WindowDescriptor]) {
        let validIDs = Set(descriptors.map(\.id))
        nodes.removeAll { !validIDs.contains($0.id) }
        nodesByID = nodesByID.filter { validIDs.contains($0.key) }

        for descriptor in descriptors {
            if let node = nodesByID[descriptor.id] {
                node.title = descriptor.title
                node.originalQuartzFrame = descriptor.frame
            } else {
                let node = SpatialWindowNode(descriptor: descriptor)
                let flat = flatGeometry(for: node)
                node.position = flat.position
                node.targetPosition = flat.position
                node.width = flat.width
                node.height = flat.height
                node.targetWidth = flat.width
                node.targetHeight = flat.height
                nodes.append(node)
                nodesByID[node.id] = node
            }
        }
        selectedIndex = min(selectedIndex, max(nodes.count - 1, 0))
        applyLayout()
    }

    func activate(screenFrame: CGRect) {
        self.screenFrame = screenFrame
        isActive = true
        selectedIndex = min(selectedIndex, max(nodes.count - 1, 0))
        lastUpdate = CACurrentMediaTime()
        for node in nodes {
            let flat = flatGeometry(for: node)
            node.position = flat.position
            node.positionVelocity = .zero
            node.quaternion = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0))
            node.width = flat.width
            node.height = flat.height
            node.opacity = 1
            node.targetOpacity = 1
        }
        applyLayout()
    }

    func deactivate() {
        isActive = false
        focusedWindowID = nil
        for node in nodes {
            let flat = flatGeometry(for: node)
            node.targetPosition = flat.position
            node.targetQuaternion = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0))
            node.targetScale = 1
            node.targetWidth = flat.width
            node.targetHeight = flat.height
            node.targetOpacity = 1
            node.reticleUV = nil
        }
    }

    func prepareForActivation(id: CGWindowID, screenFrame: CGRect) {
        guard let selected = nodesByID[id] else { return }
        focusedWindowID = id
        let selectedIndex = nodes.firstIndex { $0.id == id } ?? 0
        let fullHeight: Float = 10
        let fullWidth = fullHeight * Float(screenFrame.width / max(screenFrame.height, 1))
        let aspect = Float(selected.originalQuartzFrame.width / max(selected.originalQuartzFrame.height, 1))
        var width = fullWidth
        var height = width / max(aspect, 0.01)
        if height > fullHeight {
            height = fullHeight
            width = height * aspect
        }
        for (index, node) in nodes.enumerated() {
            if node.id == id {
                node.targetPosition = .zero
                node.targetQuaternion = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0))
                node.targetScale = 1
                node.targetWidth = width
                node.targetHeight = height
                node.targetOpacity = 1
            } else {
                var offset = node.position - selected.position
                offset.z = 0
                if simd_length_squared(offset) < 0.01 {
                    offset = simd_float3(index < selectedIndex ? -1 : 1, 0.2, 0)
                }
                let direction = simd_normalize(offset)
                node.targetPosition = node.position + direction * 9 + simd_float3(0, 0, -3)
                node.targetScale *= 0.75
                node.targetOpacity = 0
            }
        }
    }

    private func applyLayout() {
        focusedWindowID = selectedNode?.id
        guard isActive else { return }
        for (index, node) in nodes.enumerated() {
            let aspect = Float(node.originalQuartzFrame.width / max(node.originalQuartzFrame.height, 1))
            let pose = LayoutEngine.pose(at: index, selectedIndex: selectedIndex, aspect: aspect)
            node.targetPosition = pose.position
            node.targetQuaternion = pose.quaternion
            node.targetScale = pose.scale
            node.targetWidth = pose.width
            node.targetHeight = pose.height
        }
    }

    func selectNext(direction: Int) {
        guard !nodes.isEmpty, direction != 0 else { return }
        let nextIndex = (selectedIndex + direction + nodes.count) % nodes.count
        guard nextIndex != selectedIndex else { return }
        selectedIndex = nextIndex
        applyLayout()
    }

    func update() {
        let now = CACurrentMediaTime()
        let deltaTime = Float(min(max(now - lastUpdate, 0), 0.05))
        lastUpdate = now
        nodes.forEach { $0.update(deltaTime: deltaTime) }
    }

    func node(with id: CGWindowID) -> SpatialWindowNode? {
        nodesByID[id]
    }

    func clearHover() {
        nodes.forEach { $0.reticleUV = nil }
    }

    func hover(id: CGWindowID, uv: SIMD2<Float>) {
        clearHover()
        nodesByID[id]?.reticleUV = uv
    }

    private func flatGeometry(for node: SpatialWindowNode) -> (position: simd_float3, width: Float, height: Float) {
        let height: Float = 10
        let width = height * Float(screenFrame.width / max(screenFrame.height, 1))
        let frame = node.originalQuartzFrame
        let midX = (frame.midX - screenFrame.minX) / max(screenFrame.width, 1)
        let midY = (frame.midY - screenFrame.minY) / max(screenFrame.height, 1)
        return (
            position: simd_float3((Float(midX) - 0.5) * width, (0.5 - Float(midY)) * height, 0),
            width: Float(frame.width / max(screenFrame.width, 1)) * width,
            height: Float(frame.height / max(screenFrame.height, 1)) * height
        )
    }
}
