import CoreGraphics
import Metal
import Foundation
import simd
import os

struct WindowDescriptor {
    let id: CGWindowID
    let title: String
    let processID: pid_t
    let frame: CGRect
}

final class SpatialWindowNode: Identifiable {
    let id: CGWindowID
    var title: String
    let processID: pid_t
    var originalQuartzFrame: CGRect

    var position = simd_float3.zero
    var targetPosition = simd_float3.zero
    var positionVelocity = simd_float3.zero
    var quaternion = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var targetQuaternion = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var scale: Float = 1
    var targetScale: Float = 1
    var width: Float = 3
    var height: Float = 2
    var targetWidth: Float = 3
    var targetHeight: Float = 2
    var opacity: Float = 1
    var targetOpacity: Float = 1
    var reticleUV: SIMD2<Float>?
    var labelTexture: MTLTexture?
    var labelSignature: String?

    private let textureStorage = OSAllocatedUnfairLock<MTLTexture?>(initialState: nil)

    init(descriptor: WindowDescriptor) {
        id = descriptor.id
        title = descriptor.title
        processID = descriptor.processID
        originalQuartzFrame = descriptor.frame
    }

    var texture: MTLTexture? {
        get { textureStorage.withLock { $0 } }
        set { textureStorage.withLock { $0 = newValue } }
    }

    var modelMatrix: simd_float4x4 {
        let rotation = simd_float4x4(quaternion)
        return simd_float4x4(columns: (
            rotation.columns.0 * scale,
            rotation.columns.1 * scale,
            rotation.columns.2 * scale,
            SIMD4<Float>(position, 1)
        ))
    }

    func update(deltaTime: Float) {
        let dt = min(max(deltaTime, 0), 1.0 / 20.0)
        let positionOmega: Float = 14
        let rotationOmega: Float = 30
        let displacement = position - targetPosition
        let temporary = (positionVelocity + displacement * positionOmega) * dt
        let positionDecay = exp(-positionOmega * dt)
        position = targetPosition + (displacement + temporary) * positionDecay
        positionVelocity = (positionVelocity - temporary * positionOmega) * positionDecay
        let rotationDecay = exp(-rotationOmega * dt)
        let rotationProgress = 1 - (1 + rotationOmega * dt) * rotationDecay
        quaternion = simd_normalize(simd_slerp(quaternion, targetQuaternion, rotationProgress))
        scale += (targetScale - scale) * rotationProgress
        width += (targetWidth - width) * rotationProgress
        height += (targetHeight - height) * rotationProgress
        opacity += (targetOpacity - opacity) * rotationProgress
    }
}
