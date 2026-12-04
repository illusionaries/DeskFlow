import CoreGraphics
import Foundation
import simd

final class CameraController {
    var target = simd_float3.zero
    var yaw: Float = 0
    var pitch: Float = 0.08
    var distance: Float = 12

    private var desiredTarget = simd_float3.zero
    private var desiredYaw: Float = 0
    private var desiredPitch: Float = 0.08
    private var desiredDistance: Float = 12

    let fieldOfView: Float = 50 * .pi / 180
    let nearPlane: Float = 0.05
    let farPlane: Float = 180

    var position: simd_float3 {
        target + simd_float3(
            sin(yaw) * cos(pitch),
            sin(pitch),
            cos(yaw) * cos(pitch)
        ) * distance
    }

    var viewMatrix: simd_float4x4 {
        .lookAt(eye: position, center: target, up: simd_float3(0, 1, 0))
    }

    func projectionMatrix(aspect: Float) -> simd_float4x4 {
        .perspective(fovY: fieldOfView, aspect: max(aspect, 0.01), near: nearPlane, far: farPlane)
    }

    func orbit(deltaX: Float, deltaY: Float) {
        desiredYaw -= deltaX * 0.006
        desiredPitch = min(max(desiredPitch + deltaY * 0.005, -1.15), 1.15)
    }

    func pan(deltaX: Float, deltaY: Float) {
        let right = simd_normalize(simd_float3(cos(yaw), 0, -sin(yaw)))
        let amount = desiredDistance * 0.0014
        desiredTarget += right * (-deltaX * amount)
        desiredTarget.y += deltaY * amount
    }

    func zoom(delta: Float) {
        desiredDistance = min(max(desiredDistance * exp(delta * 0.08), 2.2), 40)
    }

    func fly(to node: SpatialWindowNode) {
        desiredTarget = node.targetPosition
        desiredYaw = atan2(node.targetQuaternion.act(simd_float3(0, 0, 1)).x,
                           node.targetQuaternion.act(simd_float3(0, 0, 1)).z)
        desiredPitch = 0
        let visibleHeight = node.height * node.targetScale / 0.82
        desiredDistance = visibleHeight / (2 * tan(fieldOfView * 0.5))
    }

    func reset() {
        desiredTarget = .zero
        desiredYaw = 0
        desiredPitch = 0.08
        desiredDistance = 12
    }

    func faceFront() {
        desiredTarget = .zero
        desiredYaw = 0
        desiredPitch = 0
        desiredDistance = 12
    }

    func update(deltaTime: Float) {
        let progress = 1 - exp(-min(deltaTime, 0.05) * 12)
        target += (desiredTarget - target) * progress
        yaw += (desiredYaw - yaw) * progress
        pitch += (desiredPitch - pitch) * progress
        distance += (desiredDistance - distance) * progress
    }
}

extension simd_float4x4 {
    static func lookAt(eye: simd_float3, center: simd_float3, up: simd_float3) -> simd_float4x4 {
        let forward = simd_normalize(center - eye)
        let side = simd_normalize(simd_cross(forward, up))
        let correctedUp = simd_cross(side, forward)
        return simd_float4x4(columns: (
            SIMD4<Float>(side.x, correctedUp.x, -forward.x, 0),
            SIMD4<Float>(side.y, correctedUp.y, -forward.y, 0),
            SIMD4<Float>(side.z, correctedUp.z, -forward.z, 0),
            SIMD4<Float>(-simd_dot(side, eye), -simd_dot(correctedUp, eye), simd_dot(forward, eye), 1)
        ))
    }

    static func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> simd_float4x4 {
        let y = 1 / tan(fovY * 0.5)
        let x = y / aspect
        let z = far / (near - far)
        return simd_float4x4(columns: (
            SIMD4<Float>(x, 0, 0, 0),
            SIMD4<Float>(0, y, 0, 0),
            SIMD4<Float>(0, 0, z, -1),
            SIMD4<Float>(0, 0, z * near, 0)
        ))
    }
}
