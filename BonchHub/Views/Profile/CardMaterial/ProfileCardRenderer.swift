import Metal
import QuartzCore

final class ProfileCardRenderer {
    static let finish = ProfileCardRenderer(
        fragment: "profileCardFinishFragment",
        statics: "profileCardFinishStaticsFragment",
        textureSlots: ProfileCardFinishUniforms.TextureSlot.allCases.count
    )
    static let edge = ProfileCardRenderer(fragment: "profileCardEdgeFragment", statics: nil, textureSlots: 0)

    let device: MTLDevice
    private let textureSlots: Int
    private let pipeline: MTLRenderPipelineState
    private let staticsPipeline: MTLRenderPipelineState?

    static let shared: (device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary)? = {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary()
        else { return nil }
        return (device, queue, library)
    }()

    private static var functionConstants: MTLFunctionConstantValues {
        let values = MTLFunctionConstantValues()
        var lampCount = Int32(ProfileCardTilt.lampCount)
        var lampStride = Int32(ProfileCardFinishUniforms.lampStride)
        values.setConstantValue(&lampCount, type: .int, index: 0)
        values.setConstantValue(&lampStride, type: .int, index: 1)
        return values
    }

    private init?(fragment: String, statics: String?, textureSlots: Int) {
        guard let shared = Self.shared else { return nil }
        do {
            let library = shared.library
            guard let vertex = library.makeFunction(name: "profileCardFinishVertex") else {
                throw ProfileCardRendererError.missingFunction("profileCardFinishVertex")
            }
            let constants = Self.functionConstants
            let fragmentFunction = try library.makeFunction(name: fragment, constantValues: constants)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragmentFunction
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try shared.device.makeRenderPipelineState(descriptor: descriptor)

            if let statics {
                let staticsDescriptor = MTLRenderPipelineDescriptor()
                staticsDescriptor.vertexFunction = vertex
                staticsDescriptor.fragmentFunction = try library.makeFunction(name: statics, constantValues: constants)
                staticsDescriptor.colorAttachments[0].pixelFormat = ProfileCardFinishUniforms.Statics.surfaceFormat
                staticsDescriptor.colorAttachments[1].pixelFormat = ProfileCardFinishUniforms.Statics.wearFormat
                staticsPipeline = try shared.device.makeRenderPipelineState(descriptor: staticsDescriptor)
            } else {
                staticsPipeline = nil
            }
        } catch {
            assertionFailure("ProfileCardRenderer(\(fragment)): \(error)")
            return nil
        }
        self.device = shared.device
        self.textureSlots = textureSlots
    }

    func configure(_ layer: CAMetalLayer) {
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.isOpaque = false
        layer.presentsWithTransaction = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    }

    private lazy var emptyTexture: MTLTexture? = {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        descriptor.usage = .shaderRead
        let texture = device.makeTexture(descriptor: descriptor)
        var zero: UInt32 = 0
        texture?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 4)
        return texture
    }()

    func draw(_ uniforms: [Float], textures: [MTLTexture?] = [], in layer: CAMetalLayer, frame: Frame) -> Bool {
        guard let buffer = frame.commandBuffer(), let drawable = layer.nextDrawable() else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(pipeline)
        for index in 0..<textureSlots {
            if let texture = (index < textures.count ? textures[index] : nil) ?? emptyTexture {
                encoder.setFragmentTexture(texture, index: index)
            }
        }
        uniforms.withUnsafeBytes { bytes in
            encoder.setFragmentBytes(bytes.baseAddress!, length: bytes.count, index: 0)
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        frame.add(drawable)
        return true
    }

    final class Statics {
        let surface: MTLTexture
        let wear: MTLTexture
        fileprivate init(surface: MTLTexture, wear: MTLTexture) {
            self.surface = surface
            self.wear = wear
        }
    }

    private let staticsCache = NSMapTable<NSString, Statics>.strongToWeakObjects()

    func statics(width: Int, height: Int, uniforms: [Float], frame: Frame) -> Statics? {
        guard let staticsPipeline, width > 0, height > 0 else { return nil }
        let key = ProfileCardFinishUniforms.Statics.key(uniforms, width: width, height: height) as NSString
        if let cached = staticsCache.object(forKey: key) { return cached }

        func target(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let buffer = frame.commandBuffer(),
              let surface = target(ProfileCardFinishUniforms.Statics.surfaceFormat),
              let wear = target(ProfileCardFinishUniforms.Statics.wearFormat)
        else { return nil }
        let pass = MTLRenderPassDescriptor()
        for (index, texture) in [surface, wear].enumerated() {
            pass.colorAttachments[index].texture = texture
            pass.colorAttachments[index].loadAction = .dontCare
            pass.colorAttachments[index].storeAction = .store
        }
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(staticsPipeline)
        uniforms.withUnsafeBytes { bytes in
            encoder.setFragmentBytes(bytes.baseAddress!, length: bytes.count, index: 0)
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        let statics = Statics(surface: surface, wear: wear)
        staticsCache.setObject(statics, forKey: key)
        return statics
    }

    final class Frame {
        private var buffer: MTLCommandBuffer?
        private var drawables: [CAMetalDrawable] = []

        init() {}

        fileprivate func commandBuffer() -> MTLCommandBuffer? {
            if buffer == nil { buffer = ProfileCardRenderer.shared?.queue.makeCommandBuffer() }
            return buffer
        }

        fileprivate func add(_ drawable: CAMetalDrawable) {
            drawables.append(drawable)
        }

        func commit() {
            guard let buffer else { return }
            self.buffer = nil
            buffer.commit()
            guard !drawables.isEmpty else { return }
            buffer.waitUntilScheduled()
            for drawable in drawables { drawable.present() }
            drawables = []
        }
    }
}

private enum ProfileCardRendererError: Error {
    case missingFunction(String)
}
