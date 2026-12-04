import CoreGraphics
import Foundation
import QuartzCore
import simd

final class SpatialScene {
    private(set) var nodes: [SpatialWindowNode] = []
    private var nodesByID: [CGWindowID: SpatialWindowNode] = [:]
    private var poses: [CGWindowID: SpatialPose] = [:]
    private(set) var selectedIndex = 0

    var isActive = false
    var focusedWindowID: CGWindowID?
    var screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private var lastUpdate = CACurrentMediaTime()

    var selectedNode: SpatialWindowNode? {
        guard nodes.indices.contains(selectedIndex) else { return nil }
        return nodes[selectedIndex]
    }

    func synchronize(descriptors: [WindowDescriptor]) {
        let validIDs = Set(descriptors.map(\.id))
        let previousOrder = nodes.map(\.id).filter { validIDs.contains($0) }
        let previousIDs = Set(previousOrder)
        nodesByID = nodesByID.filter { validIDs.contains($0.key) }
        poses = poses.filter { validIDs.contains($0.key) }

        for descriptor in descriptors {
            if let node = nodesByID[descriptor.id] {
                node.title = descriptor.title
                node.originalQuartzFrame = descriptor.frame
            } else {
                let node = SpatialWindowNode(descriptor: descriptor)
                nodesByID[descriptor.id] = node
                configureFlatPose(for: node)
                node.position = node.flatPosition
                node.targetPosition = node.flatPosition
                node.width = node.flatWidth
                node.height = node.flatHeight
                node.targetWidth = node.flatWidth
                node.targetHeight = node.flatHeight
            }
        }
        let descriptorsByID = Dictionary(uniqueKeysWithValues: descriptors.map { ($0.id, $0) })
        let orderedDescriptors = previousOrder.compactMap { descriptorsByID[$0] } +
            descriptors.filter { !previousIDs.contains($0.id) }
        nodes = orderedDescriptors.compactMap { nodesByID[$0.id] }
        selectedIndex = min(selectedIndex, max(nodes.count - 1, 0))
        applyLayout()
    }

    func activate(screenFrame: CGRect) {
        self.screenFrame = screenFrame
        isActive = true
        selectedIndex = min(selectedIndex, max(nodes.count - 1, 0))
        lastUpdate = CACurrentMediaTime()
        for node in nodes {
            configureFlatPose(for: node)
            node.position = node.flatPosition
            node.positionVelocity = .zero
            node.quaternion = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0))
            node.width = node.flatWidth
            node.height = node.flatHeight
            node.opacity = 1
            node.targetOpacity = 1
        }
        applyLayout()
    }

    func deactivate() {
        isActive = false
        focusedWindowID = nil
        for node in nodes {
            configureFlatPose(for: node)
            node.targetPosition = node.flatPosition
            node.targetQuaternion = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0))
            node.targetScale = 1
            node.targetWidth = node.flatWidth
            node.targetHeight = node.flatHeight
            node.targetOpacity = 1
            node.isFocused = false
            node.isHovered = false
            node.showsReticle = false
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
                node.isFocused = true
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
                node.isFocused = false
            }
        }
    }

    func applyLayout() {
        for (index, node) in nodes.enumerated() {
            let aspect = Float(node.originalQuartzFrame.width / max(node.originalQuartzFrame.height, 1))
            let pose = LayoutEngine.pose(at: index, selectedIndex: selectedIndex, aspect: aspect)
            poses[node.id] = pose
            if isActive {
                node.targetPosition = pose.position
                node.targetQuaternion = pose.quaternion
                node.targetScale = pose.scale
                node.targetWidth = pose.width
                node.targetHeight = pose.height
            }
            node.isFocused = index == selectedIndex
        }
        focusedWindowID = selectedNode?.id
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
        nodes.forEach {
            $0.isHovered = false
            $0.showsReticle = false
        }
    }

    func hover(id: CGWindowID?, uv: SIMD2<Float>) {
        clearHover()
        guard let id, let node = nodesByID[id] else { return }
        node.isHovered = true
        node.reticleUV = uv
        node.showsReticle = true
    }

    func focus(id: CGWindowID) {
        focusedWindowID = id
        nodes.forEach { $0.isFocused = $0.id == id }
    }

    private func configureFlatPose(for node: SpatialWindowNode) {
        let height: Float = 10
        let width = height * Float(screenFrame.width / max(screenFrame.height, 1))
        let frame = node.originalQuartzFrame
        let midX = (frame.midX - screenFrame.minX) / max(screenFrame.width, 1)
        let midY = (frame.midY - screenFrame.minY) / max(screenFrame.height, 1)
        node.flatPosition = simd_float3(
            (Float(midX) - 0.5) * width,
            (0.5 - Float(midY)) * height,
            0
        )
        node.flatWidth = Float(frame.width / max(screenFrame.width, 1)) * width
        node.flatHeight = Float(frame.height / max(screenFrame.height, 1)) * height
    }
}
