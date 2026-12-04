import Metal
import simd

private struct PostProcessUniforms {
    var parameters: SIMD4<Float>
}

final class PostProcessPipeline {
    private let device: MTLDevice
    private let brightPipeline: MTLRenderPipelineState
    private let blurPipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    private var bloomA: MTLTexture?
    private var bloomB: MTLTexture?
    private(set) var size = SIMD2<Int>(0, 0)

    init(device: MTLDevice, library: MTLLibrary, outputPixelFormat: MTLPixelFormat) throws {
        self.device = device
        brightPipeline = try PostProcessPipeline.makePipeline(
            device: device,
            library: library,
            fragment: "brightPassFragment",
            outputPixelFormat: .rgba16Float
        )
        blurPipeline = try PostProcessPipeline.makePipeline(
            device: device,
            library: library,
            fragment: "kawaseBlurFragment",
            outputPixelFormat: .rgba16Float
        )
        compositePipeline = try PostProcessPipeline.makePipeline(
            device: device,
            library: library,
            fragment: "compositeFragment",
            outputPixelFormat: outputPixelFormat
        )
    }

    func resize(width: Int, height: Int) {
        let newSize = SIMD2<Int>(max(width / 2, 1), max(height / 2, 1))
        guard newSize != size else { return }
        size = newSize
        bloomA = makeTexture(width: newSize.x, height: newSize.y, label: "Bloom A")
        bloomB = makeTexture(width: newSize.x, height: newSize.y, label: "Bloom B")
    }

    func encode(commandBuffer: MTLCommandBuffer, scene: MTLTexture, output: MTLTexture, bloomEnabled: Bool) {
        guard let bloomA, let bloomB else { return }
        if bloomEnabled {
            encodePass(commandBuffer: commandBuffer, target: bloomA, pipeline: brightPipeline,
                       sources: [scene], parameters: SIMD4<Float>(0, 1.05, 0, 0), label: "Bright pass")
            encodePass(commandBuffer: commandBuffer, target: bloomB, pipeline: blurPipeline,
                       sources: [bloomA], parameters: SIMD4<Float>(1, 0, 0, 0), label: "Kawase blur 1")
            encodePass(commandBuffer: commandBuffer, target: bloomA, pipeline: blurPipeline,
                       sources: [bloomB], parameters: SIMD4<Float>(2, 0, 0, 0), label: "Kawase blur 2")
            encodePass(commandBuffer: commandBuffer, target: bloomB, pipeline: blurPipeline,
                       sources: [bloomA], parameters: SIMD4<Float>(3, 0, 0, 0), label: "Kawase blur 3")
        }
        encodePass(commandBuffer: commandBuffer, target: output, pipeline: compositePipeline,
                   sources: [scene, bloomB], parameters: SIMD4<Float>(0, 0, bloomEnabled ? 1 : 0, 1.05),
                   label: "ACES composite")
    }

    private func encodePass(commandBuffer: MTLCommandBuffer,
                            target: MTLTexture,
                            pipeline: MTLRenderPipelineState,
                            sources: [MTLTexture],
                            parameters: SIMD4<Float>,
                            label: String) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.label = label
        encoder.setRenderPipelineState(pipeline)
        var uniforms = PostProcessUniforms(parameters: parameters)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PostProcessUniforms>.stride, index: 0)
        for (index, texture) in sources.enumerated() {
            encoder.setFragmentTexture(texture, index: index)
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func makeTexture(width: Int, height: Int, label: String) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.label = label
        return texture
    }

    private static func makePipeline(device: MTLDevice,
                                     library: MTLLibrary,
                                     fragment: String,
                                     outputPixelFormat: MTLPixelFormat) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = fragment
        descriptor.vertexFunction = library.makeFunction(name: "postVertex")
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        descriptor.colorAttachments[0].pixelFormat = outputPixelFormat
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }
}
