import Metal
import MetalKit
import QuartzCore
import simd

private struct WindowRenderUniforms {
    var viewProjection: simd_float4x4
    var model: simd_float4x4
    var size: SIMD2<Float>
    var opacity: Float
    var hovered: Float
    var focused: Float
    var reflection: Float
    var reticleUV: SIMD2<Float>
    var reticleVisible: Float
    var cornerRadius: Float
}

private struct LabelRenderUniforms {
    var viewProjection: simd_float4x4
    var model: simd_float4x4
    var size: SIMD2<Float>
    var opacity: Float
    var reflection: Float
}

private struct FloorRenderUniforms {
    var viewProjection: simd_float4x4
    var cameraAndTime: SIMD4<Float>
    var parameters: SIMD4<Float>
    var viewportSize: SIMD2<Float>
}

final class MetalRenderer: NSObject, MTKViewDelegate {
    let camera = CameraController()
    var reflectionsEnabled = true
    var bloomEnabled = true

    private let device: MTLDevice
    private let scene: SpatialScene
    private let commandQueue: MTLCommandQueue
    private let windowPipeline: MTLRenderPipelineState
    private let floorPipeline: MTLRenderPipelineState
    private let labelPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let labelDepthState: MTLDepthStencilState
    private let postProcess: PostProcessPipeline
    private let placeholderTexture: MTLTexture
    private var sceneTexture: MTLTexture?
    private var reflectionTexture: MTLTexture?
    private var depthTexture: MTLTexture?
    private var renderSize = SIMD2<Int>(0, 0)
    private var floorOffset: Float = 0
    private var targetFloorOffset: Float = 0

    init(device: MTLDevice, scene: SpatialScene) throws {
        self.device = device
        self.scene = scene
        guard let commandQueue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let windowFunction = library.makeFunction(name: "windowVertex"),
              let windowFragment = library.makeFunction(name: "windowFragment"),
              let labelFunction = library.makeFunction(name: "labelVertex"),
              let labelFragment = library.makeFunction(name: "labelFragment") else {
            throw RendererError.metalUnavailable
        }
        self.commandQueue = commandQueue

        let windowDescriptor = MTLRenderPipelineDescriptor()
        windowDescriptor.label = "Spatial windows"
        windowDescriptor.vertexFunction = windowFunction
        windowDescriptor.fragmentFunction = windowFragment
        windowDescriptor.colorAttachments[0].pixelFormat = .rgba16Float
        windowDescriptor.depthAttachmentPixelFormat = .depth32Float
        let colorAttachment = windowDescriptor.colorAttachments[0]!
        colorAttachment.isBlendingEnabled = true
        colorAttachment.sourceRGBBlendFactor = .sourceAlpha
        colorAttachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        colorAttachment.sourceAlphaBlendFactor = .one
        colorAttachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        windowPipeline = try device.makeRenderPipelineState(descriptor: windowDescriptor)

        let labelDescriptor = MTLRenderPipelineDescriptor()
        labelDescriptor.label = "Projected window labels"
        labelDescriptor.vertexFunction = labelFunction
        labelDescriptor.fragmentFunction = labelFragment
        labelDescriptor.colorAttachments[0].pixelFormat = .rgba16Float
        labelDescriptor.depthAttachmentPixelFormat = .depth32Float
        let labelColorAttachment = labelDescriptor.colorAttachments[0]!
        labelColorAttachment.isBlendingEnabled = true
        labelColorAttachment.sourceRGBBlendFactor = .one
        labelColorAttachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        labelColorAttachment.sourceAlphaBlendFactor = .one
        labelColorAttachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        labelPipeline = try device.makeRenderPipelineState(descriptor: labelDescriptor)

        let floorDescriptor = MTLRenderPipelineDescriptor()
        floorDescriptor.label = "Reflective floor"
        floorDescriptor.vertexFunction = library.makeFunction(name: "floorVertex")
        floorDescriptor.fragmentFunction = library.makeFunction(name: "floorFragment")
        floorDescriptor.colorAttachments[0].pixelFormat = .rgba16Float
        floorDescriptor.depthAttachmentPixelFormat = .depth32Float
        floorPipeline = try device.makeRenderPipelineState(descriptor: floorDescriptor)

        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        let labelDepthDescriptor = MTLDepthStencilDescriptor()
        labelDepthDescriptor.depthCompareFunction = .lessEqual
        labelDepthDescriptor.isDepthWriteEnabled = false
        guard let depthState = device.makeDepthStencilState(descriptor: depthDescriptor),
              let labelDepthState = device.makeDepthStencilState(descriptor: labelDepthDescriptor),
              let placeholderTexture = MetalRenderer.makePlaceholderTexture(device: device) else {
            throw RendererError.metalUnavailable
        }
        self.depthState = depthState
        self.labelDepthState = labelDepthState
        self.placeholderTexture = placeholderTexture
        postProcess = try PostProcessPipeline(device: device, library: library, outputPixelFormat: .bgra8Unorm)
        super.init()
    }

    func lowerFloorForExit() {
        targetFloorOffset = -6
    }

    func resetFloor() {
        targetFloorOffset = 0
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        resize(width: Int(size.width), height: Int(size.height))
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        resize(width: Int(view.drawableSize.width), height: Int(view.drawableSize.height))
        guard let sceneTexture, let reflectionTexture, let depthTexture else { return }

        scene.update()
        let deltaTime = 1.0 / Float(max(view.preferredFramesPerSecond, 60))
        camera.update(deltaTime: deltaTime)
        floorOffset += (targetFloorOffset - floorOffset) * (1 - exp(-deltaTime * 12))
        let aspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1))
        let viewProjection = camera.projectionMatrix(aspect: aspect) * camera.viewMatrix

        if reflectionsEnabled {
            encodeReflection(commandBuffer: commandBuffer, target: reflectionTexture,
                             depth: depthTexture, viewProjection: viewProjection)
        }
        encodeMainScene(commandBuffer: commandBuffer, target: sceneTexture,
                        reflection: reflectionTexture, depth: depthTexture, viewProjection: viewProjection)
        postProcess.encode(commandBuffer: commandBuffer, scene: sceneTexture,
                           output: drawable.texture, bloomEnabled: bloomEnabled)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func encodeReflection(commandBuffer: MTLCommandBuffer,
                                  target: MTLTexture,
                                  depth: MTLTexture,
                                  viewProjection: simd_float4x4) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        descriptor.depthAttachment.texture = depth
        descriptor.depthAttachment.loadAction = .clear
        descriptor.depthAttachment.storeAction = .dontCare
        descriptor.depthAttachment.clearDepth = 1
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.label = "Planar reflection"
        encoder.setRenderPipelineState(windowPipeline)
        encoder.setDepthStencilState(depthState)
        encoder.setCullMode(.none)
        var mirror = matrix_identity_float4x4
        mirror.columns.1.y = -1
        mirror.columns.3.y = -4.5 + floorOffset * 2
        for node in scene.nodes {
            var uniforms = windowUniforms(for: node, viewProjection: viewProjection, reflection: true)
            uniforms.model = mirror * uniforms.model
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<WindowRenderUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<WindowRenderUniforms>.stride, index: 0)
            encoder.setFragmentTexture(node.texture ?? placeholderTexture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
        encoder.setRenderPipelineState(labelPipeline)
        encoder.setDepthStencilState(labelDepthState)
        for node in scene.nodes {
            guard let labelTexture = node.labelTexture else { continue }
            var uniforms = labelUniforms(for: node, viewProjection: viewProjection, reflection: true)
            uniforms.model = mirror * uniforms.model
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<LabelRenderUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LabelRenderUniforms>.stride, index: 0)
            encoder.setFragmentTexture(labelTexture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
        encoder.endEncoding()
    }

    private func encodeMainScene(commandBuffer: MTLCommandBuffer,
                                 target: MTLTexture,
                                 reflection: MTLTexture,
                                 depth: MTLTexture,
                                 viewProjection: simd_float4x4) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColorMake(0.004, 0.007, 0.016, 1)
        descriptor.depthAttachment.texture = depth
        descriptor.depthAttachment.loadAction = .clear
        descriptor.depthAttachment.storeAction = .dontCare
        descriptor.depthAttachment.clearDepth = 1
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.label = "Main spatial scene"
        encoder.setDepthStencilState(depthState)
        encoder.setCullMode(.none)

        encoder.setRenderPipelineState(floorPipeline)
        var floorUniforms = FloorRenderUniforms(
            viewProjection: viewProjection,
            cameraAndTime: SIMD4<Float>(camera.position, Float(CACurrentMediaTime())),
            parameters: SIMD4<Float>(reflectionsEnabled ? 1 : 0, floorOffset, 0, 0),
            viewportSize: SIMD2<Float>(Float(target.width), Float(target.height))
        )
        encoder.setVertexBytes(&floorUniforms, length: MemoryLayout<FloorRenderUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&floorUniforms, length: MemoryLayout<FloorRenderUniforms>.stride, index: 0)
        encoder.setFragmentTexture(reflection, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)

        encoder.setRenderPipelineState(windowPipeline)
        let sortedNodes = scene.nodes.sorted {
            simd_distance($0.position, camera.position) > simd_distance($1.position, camera.position)
        }
        for node in sortedNodes {
            var uniforms = windowUniforms(for: node, viewProjection: viewProjection, reflection: false)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<WindowRenderUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<WindowRenderUniforms>.stride, index: 0)
            encoder.setFragmentTexture(node.texture ?? placeholderTexture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
        encoder.setRenderPipelineState(labelPipeline)
        encoder.setDepthStencilState(labelDepthState)
        for node in sortedNodes {
            guard let labelTexture = node.labelTexture else { continue }
            var uniforms = labelUniforms(for: node, viewProjection: viewProjection, reflection: false)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<LabelRenderUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LabelRenderUniforms>.stride, index: 0)
            encoder.setFragmentTexture(labelTexture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
        encoder.endEncoding()
    }

    private func labelUniforms(for node: SpatialWindowNode, viewProjection: simd_float4x4, reflection: Bool) -> LabelRenderUniforms {
        let width = min(max(node.width * 0.42, 1.15), 1.9)
        let height = width * WindowLabelTexture.aspectRatio
        let down = node.quaternion.act(simd_float3(0, -1, 0))
        let normal = node.quaternion.act(simd_float3(0, 0, 1))
        let distance = (node.height - height * 0.35) * node.scale * 0.5
        let center = node.position + down * distance + normal * 0.025
        var model = node.modelMatrix
        model.columns.3 = SIMD4<Float>(center, 1)
        return LabelRenderUniforms(
            viewProjection: viewProjection,
            model: model,
            size: SIMD2<Float>(width, height),
            opacity: node.opacity,
            reflection: reflection ? 1 : 0
        )
    }

    private func windowUniforms(for node: SpatialWindowNode,
                                viewProjection: simd_float4x4,
                                reflection: Bool) -> WindowRenderUniforms {
        let focused = scene.focusedWindowID == nil || node.isFocused
        return WindowRenderUniforms(
            viewProjection: viewProjection,
            model: node.modelMatrix,
            size: SIMD2<Float>(node.width, node.height),
            opacity: node.opacity,
            hovered: node.isHovered && !reflection ? 1 : 0,
            focused: focused ? 1 : 0,
            reflection: reflection ? 1 : 0,
            reticleUV: node.reticleUV,
            reticleVisible: node.showsReticle && !reflection ? 1 : 0,
            cornerRadius: 0.035
        )
    }

    private func resize(width: Int, height: Int) {
        let newSize = SIMD2<Int>(max(width, 1), max(height, 1))
        guard newSize != renderSize else { return }
        renderSize = newSize
        sceneTexture = makeRenderTexture(width: newSize.x, height: newSize.y, format: .rgba16Float, label: "HDR scene")
        reflectionTexture = makeRenderTexture(width: newSize.x, height: newSize.y, format: .rgba16Float, label: "Planar reflection")
        depthTexture = makeRenderTexture(width: newSize.x, height: newSize.y, format: .depth32Float, label: "Scene depth")
        postProcess.resize(width: newSize.x, height: newSize.y)
    }

    private func makeRenderTexture(width: Int, height: Int, format: MTLPixelFormat, label: String) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.label = label
        return texture
    }

    private static func makePlaceholderTexture(device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 1, height: 1, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var pixel: [UInt8] = [32, 38, 52, 255]
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
        return texture
    }
}

enum RendererError: LocalizedError {
    case metalUnavailable

    var errorDescription: String? {
        "SpatialDesk requires a Mac with Metal support."
    }
}
