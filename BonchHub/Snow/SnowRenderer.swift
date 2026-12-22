import Metal
import QuartzCore

nonisolated final class SnowRenderer: @unchecked Sendable {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let flakes: MTLRenderPipelineState
    private let ground: MTLRenderPipelineState

    @MainActor
    static let shared: SnowRenderer? = ProfileCardRenderer.shared.flatMap {
        SnowRenderer(device: $0.device, queue: $0.queue, library: $0.library)
    }

    private init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) {
        func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        do {
            flakes = try pipeline("snowFlakeVertex", "snowFlakeFragment")
            ground = try pipeline("snowGroundVertex", "snowGroundFragment")
        } catch {
            assertionFailure("SnowRenderer: \(error)")
            return nil
        }
        self.device = device
        self.queue = queue
    }

    @MainActor
    func configure(_ layer: CAMetalLayer) {
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.isOpaque = false
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.presentsWithTransaction = false
    }

    func draw(_ frame: SnowFrame, size: CGSize, isDark: Bool, in layer: CAMetalLayer) {
        guard let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        let screen: [Float] = [Float(size.width), Float(size.height), isDark ? 1 : 0, 0]
        let screenLength = screen.count * MemoryLayout<Float>.stride
        encoder.setVertexBytes(screen, length: screenLength, index: 1)
        encoder.setFragmentBytes(screen, length: screenLength, index: 1)

        if let points = makeBuffer(frame.flakes) {
            encoder.setRenderPipelineState(flakes)
            encoder.setVertexBuffer(points, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: frame.flakeCount)
        }
        if let points = makeBuffer(frame.ground) {
            encoder.setRenderPipelineState(ground)
            encoder.setVertexBuffer(points, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: frame.groundVertexCount)
        }
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    private func makeBuffer(_ values: [Float]) -> MTLBuffer? {
        guard !values.isEmpty else { return nil }
        return device.makeBuffer(
            bytes: values,
            length: values.count * MemoryLayout<Float>.stride,
            options: .storageModeShared
        )
    }
}
