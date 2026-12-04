import CoreMedia
import CoreVideo
import Metal
import ScreenCaptureKit

final class WindowStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate {
    private let device: MTLDevice
    private let onTexture: (MTLTexture) -> Void
    private let onError: (Error) -> Void

    init(device: MTLDevice, onTexture: @escaping (MTLTexture) -> Void, onError: @escaping (Error) -> Void) {
        self.device = device
        self.onTexture = onTexture
        self.onError = onError
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              sampleBuffer.isValid,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surface = CVPixelBufferGetIOSurface(pixelBuffer) else { return }

        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2D
        descriptor.pixelFormat = .bgra8Unorm_srgb
        descriptor.width = CVPixelBufferGetWidth(pixelBuffer)
        descriptor.height = CVPixelBufferGetHeight(pixelBuffer)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor, iosurface: surface.takeUnretainedValue(), plane: 0) else { return }
        texture.label = "SpatialDesk live window"
        onTexture(texture)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onError(error)
    }
}
