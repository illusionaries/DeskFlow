import CoreGraphics
import simd

struct SpatialRay {
    var origin: simd_float3
    var direction: simd_float3
}

struct RayHit {
    var node: SpatialWindowNode
    var uv: SIMD2<Float>
    var localPoint: simd_float3
    var distance: Float

    var quartzPoint: CGPoint {
        CGPoint(
            x: node.originalQuartzFrame.origin.x + CGFloat(uv.x) * node.originalQuartzFrame.width,
            y: node.originalQuartzFrame.origin.y + CGFloat(uv.y) * node.originalQuartzFrame.height
        )
    }
}

private extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3<Float>(x, y, z) }
}

enum Raycaster {
    static func ray(at point: CGPoint, viewSize: CGSize, camera: CameraController) -> SpatialRay? {
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        let ndcX = Float(point.x / viewSize.width) * 2 - 1
        let ndcY = Float(point.y / viewSize.height) * 2 - 1
        let aspect = Float(viewSize.width / viewSize.height)
        let inverseViewProjection = (camera.projectionMatrix(aspect: aspect) * camera.viewMatrix).inverse
        var near = inverseViewProjection * SIMD4<Float>(ndcX, ndcY, 0, 1)
        var far = inverseViewProjection * SIMD4<Float>(ndcX, ndcY, 1, 1)
        near /= near.w
        far /= far.w
        let direction = far.xyz - near.xyz
        guard simd_length_squared(direction) > 0.000001 else { return nil }
        return SpatialRay(origin: near.xyz, direction: simd_normalize(direction))
    }

    static func hitTest(ray: SpatialRay, nodes: [SpatialWindowNode]) -> RayHit? {
        var closest: RayHit?
        for node in nodes {
            let inverseModel = node.modelMatrix.inverse
            let localOrigin4 = inverseModel * SIMD4<Float>(ray.origin, 1)
            let localDirection4 = inverseModel * SIMD4<Float>(ray.direction, 0)
            let localOrigin = localOrigin4.xyz
            let localDirection = localDirection4.xyz
            guard abs(localDirection.z) > 0.000001 else { continue }
            let t = -localOrigin.z / localDirection.z
            guard t > 0 else { continue }
            let localPoint = localOrigin + localDirection * t
            guard abs(localPoint.x) <= node.width * 0.5,
                  abs(localPoint.y) <= node.height * 0.5 else { continue }
            let worldPoint4 = node.modelMatrix * SIMD4<Float>(localPoint, 1)
            let distance = simd_distance(ray.origin, worldPoint4.xyz)
            guard distance < (closest?.distance ?? .greatestFiniteMagnitude) else { continue }
            closest = RayHit(
                node: node,
                uv: SIMD2<Float>(
                    localPoint.x / node.width + 0.5,
                    0.5 - localPoint.y / node.height
                ),
                localPoint: localPoint,
                distance: distance
            )
        }
        return closest
    }
}
