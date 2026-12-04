import Foundation
import simd

struct SpatialPose {
    var position: simd_float3
    var quaternion: simd_quatf
    var scale: Float
    var width: Float
    var height: Float
}

enum LayoutEngine {
    static func pose(at index: Int, selectedIndex: Int, aspect: Float) -> SpatialPose {
        let offset = index - selectedIndex
        let distance = abs(offset)
        let direction: Float = offset == 0 ? 0 : (offset > 0 ? 1 : -1)
        let height: Float = 2.8
        let width = height * max(aspect, 0.2)
        let baseScale = min(1, 4.8 / max(width, 0.1))
        let sideScale = baseScale * max(0.72, 0.9 - Float(max(distance - 1, 0)) * 0.035)
        let x = direction * (distance == 0 ? 0 : 3.15 + Float(distance - 1) * 1.45)
        let z = distance == 0 ? 1.8 : 0.2 - Float(distance - 1) * 0.28
        let angle = -direction * (distance == 1 ? 52 : 60) * .pi / 180
        return SpatialPose(
            position: simd_float3(x, 0.35, z),
            quaternion: simd_quatf(angle: angle, axis: simd_float3(0, 1, 0)),
            scale: distance == 0 ? baseScale * 1.06 : sideScale,
            width: width,
            height: height
        )
    }
}
